// Metric Hamburg models in the same camera and depth buffer as native map geometry.
// CustomLayerHost headers from maplibre-native android-v13.8.0 (BSD-2-Clause,
// see src/libre/assets/landmarks/maplibre-LICENSE.md). Keep in sync with Gradle.
#include <GLES3/gl3.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include "jni_thread.hpp"
#include "gl_program.hpp"
#include "town_flags_gl.hpp"
#include "tour_pack.hpp"
#include "district.hpp"
#include <mln/style/layers/custom_layer_host.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <chrono>
#include <memory>
#include <vector>

namespace {
using Camera = mln::style::CustomLayerRenderParameters;
constexpr char vertex[] = R"(#version 300 es
layout(location=0) in vec3 locationCm;
layout(location=1) in vec4 paint;
layout(location=2) in vec3 oppositeCm;
uniform bool panel;
uniform mat4 clip;
uniform vec2 spark;
out vec3 local;
flat out vec4 surface;
void main(){
    local = locationCm * 0.01;
    if (panel) {
        if ((gl_VertexID & 1) != 0) local.xy = oppositeCm.xy * .01;
        if ((gl_VertexID & 2) != 0) local.z = oppositeCm.z * .01;
    }
    surface = vec4(paint.rgb / 255.0, paint.a);
    gl_Position = clip * vec4(local, 1.);
    gl_PointSize = spark.x;
    if (spark.x > 0.) gl_Position.z -= .00006 * gl_Position.w;
})";
constexpr char fragment[] = R"(#version 300 es
precision highp float;
in vec3 local;
flat in vec4 surface;
uniform vec3 lighting;
uniform vec4 daylight[3];
uniform vec2 spark;
uniform vec3 eye;
out vec4 result;
void main(){
    if (spark.x > 0.) {
        float a = spark.y * (1.-smoothstep(.05,.5,length(gl_PointCoord-.5)));
        result = vec4(vec3(1.,.75,.41)*a,a);
        return;
    }
    vec3 n = normalize(cross(dFdx(local),dFdy(local)));
    vec3 sunRay = daylight[0].xyz;
    float sun = max(0.,dot(n,sunRay));
    float sky = smoothstep(0.,10.,local.z);
    vec3 c = surface.rgb * (daylight[1].rgb + daylight[2].rgb*sun + .06*n.z);
    c *= .86 + .14 * sky;
    float glass = smoothstep(.055,.18,surface.b-surface.r)*(1.-abs(n.z));
    vec3 reflected = reflect(-eye,n);
    float edge = pow(1.-clamp(dot(eye,n),0.,1.),3.);
    float specular = pow(max(dot(reflected,sunRay),0.),26.) * daylight[0].w;
    float sheen = 1. - .20 * daylight[1].w + .07 * daylight[2].w;
    c += vec3(.12,.17,.19) * (edge * sheen + specular) * glass;
    if (lighting.x > .5) {
        c *= vec3(.39,.48,.65);
        // Warm light from below on masonry, cooler light from the sky on glass.
        float wash = (1.-smoothstep(3.,34.,local.z))*(1.-abs(n.z));
        c += vec3(.105,.058,.022) * wash * (1.-glass) * surface.r;
        c += vec3(.02,.04,.07)*glass*sky*(.25+.75*edge);
        if (surface.a > 1.5) c = mix(c,vec3(1.,.24,.14),lighting.y);
        else if (surface.a > .5) c = vec3(1.,.79,.51) * lighting.z;
    }
    result = vec4(c,1.);
})";

// Reject the cloth separately. A tall spire can leave the viewport
// while most of the facade remains visible, and vice versa.
bool flagVisible(const float* m, const town::Mount& flag) {
    auto c = flag.hoist + flag.wind*(flag.length*.46f);
    c.z -= flag.length*.31f;
    const auto at = [&](int i) {
        return m[i]*c.x+m[4+i]*c.y+m[8+i]*c.z+m[12+i];
    };
    float w = at(3);
    for (int i=0; i<3; ++i) for (float sign : {-1.f,1.f}) {
        float a=m[3]+sign*m[i], b=m[7]+sign*m[4+i], z=m[11]+sign*m[8+i];
        float support = .56f*std::abs(a*flag.wind.x+b*flag.wind.y) +
                        .43f*std::abs(a*flag.wind.y-b*flag.wind.x) + .43f*std::abs(z);
        if (w+sign*at(i)+flag.length*support < 0) return false;
    }
    return true;
}

// Validate the tour before masking the standard buildings. Keep this same
// read-only buffer for all views so a later asset open cannot invalidate
// the decision. Only the initialising thread calls the AAsset API.
struct Tour {
    AAsset* asset = nullptr;
    const uint8_t* data = nullptr;
    std::vector<tour::Entry> entries;

    ~Tour() { if (asset) AAsset_close(asset); }
    bool open(AAssetManager* manager) {
        asset = AAssetManager_open(manager, "landmarks/hamburg.pc3", AASSET_MODE_BUFFER);
        if (!asset) return false;
        const auto bytes = AAsset_getLength64(asset);
        if (bytes < 16 || bytes > 128 * 1024 * 1024) return false;
        data = static_cast<const uint8_t*>(AAsset_getBuffer(asset));
        return tour::index(data, bytes, entries);
    }
};

const Tour* catalogue(AAssetManager* manager) {
    if (!manager) return nullptr;
    static const auto shared = [manager] {
        auto result = std::make_unique<Tour>();
        if (!result->open(manager)) result.reset();
        return result;
    }();
    return shared.get();
}

struct Batch {
    tour::Entry entry{};
    const town::Mount* flag = nullptr;
    GLuint vao{}, vbo{}, ebo{};
    uint32_t seen{}, lights{};
    city::Origin origin;

    void upload(const uint8_t* data, bool night) {
        glGenVertexArrays(1, &vao);
        glBindVertexArray(vao);
        glGenBuffers(1, &vbo);
        glBindBuffer(GL_ARRAY_BUFFER, vbo);
        glBufferData(GL_ARRAY_BUFFER, entry.vertices * 10, data + entry.offset, GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 3, GL_SHORT, GL_FALSE, 10, nullptr);
        glEnableVertexAttribArray(1);
        glVertexAttribPointer(1, 4, GL_UNSIGNED_BYTE, GL_FALSE, 10, reinterpret_cast<void*>(6));
        glGenBuffers(1, &ebo);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, ebo);
        // Below facade scale reuse an actual lit vertex per window. Append
        // just its 16-bit index, leaving the full-detail mesh untouched.
        std::vector<uint16_t> points;
        if (night) {
            uint32_t seenLit = 0;
            for (uint32_t i = 0; i < entry.vertices; ++i) {
                if (data[entry.offset + 10*i + 9] == 1 && (seenLit++ & 3) == 0)
                    points.push_back(static_cast<uint16_t>(i));
            }
        }
        lights = points.size();
        const auto* indices = data + entry.offset + entry.vertices * 10;
        glBufferData(GL_ELEMENT_ARRAY_BUFFER, (entry.total + lights) * 2,
                     lights ? nullptr : indices, GL_STATIC_DRAW);
        if (lights) {
            glBufferSubData(GL_ELEMENT_ARRAY_BUFFER, 0, entry.total * 2, indices);
            glBufferSubData(GL_ELEMENT_ARRAY_BUFFER, entry.total * 2, lights * 2, points.data());
        }
    }

    void reset(bool lost) {
        if (vao && !lost) {
            glDeleteBuffers(1, &vbo);
            glDeleteBuffers(1, &ebo);
            glDeleteVertexArrays(1, &vao);
        }
        vao = vbo = ebo = 0;
    }
};

class City final : public mln::style::CustomLayerHost {
    bool night;
    town::FlagPass flags;
    JavaVM* vm;
    jweak frames;
    jmethodID request, requestTiles;
    jfieldID daylight;
    district::Layer districts;

    void nextFrame(bool pending) const {
        Env thread(vm);
        auto env = thread.env;
        if (!env || env->ExceptionCheck()) return;
        if (jobject owner = env->NewLocalRef(frames)) {
            env->CallVoidMethod(owner, pending ? requestTiles : request);
            env->DeleteLocalRef(owner);
        }
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            __android_log_print(ANDROID_LOG_WARN, "PrioCity", "Could not request city frame");
        }
    }

    // Snapshot one immutable Kotlin array only on a visible draw. The
    // renderer never exports a raw host pointer back to the UI for updates.
    void bindDaylight() const {
        // Both the legacy key light and BuildingLight supply unit vectors.
        // Do not renormalize the same direction in every fragment.
        const float k = 1.f / std::sqrt(.65f*.65f + .50f*.50f + .82f*.82f);
        std::array<jfloat, 12> values = {
            -.65f*k, -.50f*k, .82f*k, 1.f,
            .69f, .74f, .80f, 0.f,
            .39f, .34f, .30f, 0.f
        };
        Env thread(vm);
        auto env = thread.env;
        if (env && !env->ExceptionCheck()) {
            if (jobject owner = env->NewLocalRef(frames)) {
                auto sample = static_cast<jfloatArray>(env->GetObjectField(owner, daylight));
                if (sample) {
                    if (env->GetArrayLength(sample) == static_cast<jsize>(values.size()))
                        env->GetFloatArrayRegion(sample, 0, values.size(), values.data());
                    env->DeleteLocalRef(sample);
                }
                env->DeleteLocalRef(owner);
            }
            if (env->ExceptionCheck()) env->ExceptionClear();
        }
        glUniform4fv(daylightLocation, 3, values.data());
    }

    const uint8_t* data = nullptr;
    std::vector<Batch> batches;
    GLuint program = 0;
    GLint matrix = -1, light = -1, eye = -1, spark = -1, panel = -1, daylightLocation = -1;
    uint32_t frame = 0;
    bool attempted = false, inRange = false;
    double west = 180, east = -180, south = 90, north = -90;
public:
    City(bool dark, JavaVM* java, jweak callback, jmethodID run, jmethodID tiles, jfieldID field)
        : night(dark), vm(java), frames(callback), request(run), requestTiles(tiles), daylight(field) {}
    ~City() override {
        Env thread(vm);
        if (thread.env) thread.env->DeleteWeakGlobalRef(frames);
    }

    bool read(AAssetManager* manager, bool extended) {
        const auto* source = catalogue(manager);
        if (!source) return false;
        data = source->data;
        batches.resize(source->entries.size());
        for (size_t i=0; i<batches.size(); ++i) {
            auto& batch = batches[i];
            auto& e = batch.entry;
            e = source->entries[i];
            batch.flag = town::find(e.lon,e.lat);
            if (batch.flag) e.height = std::max(e.height,batch.flag->hoist.z+1.f);
            west = std::min(west, e.lon);
            east = std::max(east, e.lon);
            south = std::min(south, e.lat);
            north = std::max(north, e.lat);
            batch.origin = city::Origin(e.lon, e.lat);
        }
        if (extended) {
            districts.open(manager);
            west = std::min(west, 9.6);
            east = std::max(east, 10.4);
            south = std::min(south, 53.38);
            north = std::max(north, 53.8);
        }
        return true;
    }

    void initialize(const mln::style::CustomLayerInitParameters&) override {}

    void prepare() {
        attempted = true;
        program = linkShaders(vertex, fragment);
        if (!program) return;
        matrix = glGetUniformLocation(program, "clip");
        light = glGetUniformLocation(program, "lighting");
        daylightLocation = glGetUniformLocation(program, "daylight[0]");
        eye = glGetUniformLocation(program, "eye");
        spark = glGetUniformLocation(program, "spark");
        panel = glGetUniformLocation(program, "panel");
    }

    void render(const Camera& camera) override {
        // The catalogue spans the entire city. Allow room for the visible
        // horizon when the map is tilted and the camera is outside its bounds.
        const bool near = camera.zoom > 13 && camera.latitude >= south - .18 &&
            camera.latitude <= north + .18 && camera.longitude >= west - .30 &&
            camera.longitude <= east + .30;
        if (!near) {
            if (inRange) {
                for (auto& b : batches) b.reset(false);
                districts.reset(false);
            }
            inRange = false;
            return;
        }
        inRange = true;
        ++frame;
        const double scale = 512. * std::exp2(camera.zoom);
        const double t = std::clamp((camera.zoom - 13.) / 1.1, 0., 1.);
        const double rise = t*t*(3.-2.*t);
        bool bound = false, waving = false;
        double seconds = 0;
        const auto glints = night && camera.zoom < 15.85;
        float diameter = 0.f;
        const float strength = .87f * std::clamp(float((15.85-camera.zoom)*1.3),0.f,1.f)
                                    * std::clamp(float(rise*1.35),0.f,1.f);
        GLint previousVao = 0, previousBuffer = 0, previousProgram = 0;
        const auto bind = [&]() {
            if (bound) return true;
            // Only pay for the shader on a visible landmark. The data file is
            // memory mapped; only visible buffers are copied to the GPU.
            if (!attempted) prepare();
            if (!program) return false;
            glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &previousVao);
            glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &previousBuffer);
            glGetIntegerv(GL_CURRENT_PROGRAM, &previousProgram);
            glDisable(GL_CULL_FACE);
            glDisable(GL_BLEND);
            glDisable(GL_STENCIL_TEST);
            glEnable(GL_DEPTH_TEST);
            glDepthFunc(GL_LEQUAL);
            glDepthMask(GL_TRUE);
            // Use MapLibre's near-clipped depth on every camera. Pulling
            // landmarks forward to show them through intervening blocks
            // breaks occlusion, especially on the sides of stepped roofs.
            // In 13.8 the SDK reserves three depth slots per active
            // layer group, plus two guard groups (about 31 groups
            // here). The custom-layer ABI does not expose that count.
            glDepthRangef(0, .9985f);
            glUseProgram(program);
            bindDaylight();
            glUniform2f(spark,0,0);
            if (night) {
                GLint viewport[4];
                glGetIntegerv(GL_VIEWPORT,viewport);
                const float density = std::clamp(float(viewport[2]/std::max(1.,camera.width)),1.f,4.f);
                diameter = std::max(1.7f, density * (1.25f + .27f*std::min(3.f,float(camera.zoom-13.))));
            }
            const double yaw = camera.bearing*M_PI/180.;
            glUniform3f(eye, -sin(yaw)*sin(camera.pitch), -cos(yaw)*sin(camera.pitch),
                        cos(camera.pitch));
            const auto now = std::chrono::steady_clock::now().time_since_epoch();
            seconds = std::chrono::duration<double>(now).count();
            float flash = std::pow(.5+.5*std::cos(seconds*3.14), 6.);
            glUniform3f(light, night ? 1.f : 0.f, flash,
                        .69f+.31f*std::clamp(float(camera.zoom-15),0.f,1.f));
            bound = true;
            return true;
        };
        bool pending = false;
        if (districts.project(camera, scale, rise)) {
            if (!bind()) return;
            float glow = night ? std::max(strength, .6f*float(rise)) : 0.f;
            pending = districts.draw(matrix, panel, spark, diameter, glow);
        }
        for (auto& b : batches) {
            float m[16];
            if (!b.origin.project(m, b.entry, camera, scale, rise)) {
                if (b.vao && frame - b.seen > 90) b.reset(false);
                continue;
            }
            if (!bind()) return;
            b.seen = frame;
            if (!b.vao) b.upload(data,night);
            else glBindVertexArray(b.vao);
            glUniformMatrix4fv(matrix, 1, GL_FALSE, m);
            glDrawElements(GL_TRIANGLES, camera.zoom >= 15.4 ? b.entry.total : b.entry.coarse,
                           GL_UNSIGNED_SHORT, nullptr);
            if (glints && b.lights) {
                glDepthMask(GL_FALSE);
                glEnable(GL_BLEND);
                glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
                glUniform2f(spark,diameter,strength);
                glDrawElements(GL_POINTS,b.lights,GL_UNSIGNED_SHORT,
                               reinterpret_cast<void*>(uintptr_t(b.entry.total)*2));
                glUniform2f(spark,0,0);
                glDisable(GL_BLEND);
                glDepthMask(GL_TRUE);
            }
            if (b.flag && camera.zoom >= 14.1 && flagVisible(m,*b.flag)) {
                if (!flags.attempted) flags.init(linkShaders(town::flagVertex,town::flagFragment));
                if (flags.program) {
                    flags.draw(*b.flag,m,seconds,night);
                    glUseProgram(program);
                    waving = true;
                }
            }
        }
        if (bound) {
            glBindVertexArray(previousVao);
            glBindBuffer(GL_ARRAY_BUFFER, previousBuffer);
            glUseProgram(previousProgram);
            // The SDK marks the render state dirty after CustomLayerHost::render.
        }
        if (pending || waving) nextFrame(pending);
    }

    void contextLost() override {
        districts.reset(true);
        flags.reset(true);
        for (auto& b : batches) b.reset(true);
        program = 0;
        attempted = false;
    }

    void deinitialize() override {
        districts.reset(false);
        flags.reset(false);
        for (auto& b : batches) b.reset(false);
        if (program) glDeleteProgram(program);
        program = 0;
        attempted = false;
    }
};
}

extern "C" JNIEXPORT jboolean JNICALL
Java_de_nabil_priocar_CityLandmarks_hasTour(JNIEnv* env, jobject, jobject assets) {
    return catalogue(AAssetManager_fromJava(env, assets)) != nullptr;
}

extern "C" JNIEXPORT jlong JNICALL
Java_de_nabil_priocar_CityLandmarks_create(JNIEnv* env, jobject, jobject assets, jboolean night,
                                          jobject callback, jboolean extended) {
    JavaVM* vm = nullptr;
    if (env->GetJavaVM(&vm) != JNI_OK) return 0;
    auto cls = env->GetObjectClass(callback);
    if (!cls) return 0;
    auto run = env->GetMethodID(cls,"run","()V");
    if (!run) return 0;
    auto tiles = env->GetMethodID(cls,"requestTiles","()V");
    if (!tiles) return 0;
    auto daylight = env->GetFieldID(cls,"daylight","[F");
    if (!daylight) return 0;
    auto frames = env->NewWeakGlobalRef(callback);
    if (!frames) return 0;
    auto city = std::make_unique<City>(night,vm,frames,run,tiles,daylight);
    if (!city->read(AAssetManager_fromJava(env, assets),extended)) return 0;
    // The SDK takes ownership in CustomLayer's constructor.
    return reinterpret_cast<jlong>(city.release());
}
