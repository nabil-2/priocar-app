// Metric Hamburg models in the same camera and depth buffer as native map geometry.
// CustomLayerHost headers from maplibre-native android-v13.8.0 (BSD-2-Clause,
// see src/libre/assets/landmarks/maplibre-LICENSE.md). Keep in sync with Gradle.
#include <GLES3/gl3.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include "jni_thread.hpp"
#include "gl_program.hpp"
#include "town_flags_gl.hpp"
#include <mln/style/layers/custom_layer_host.hpp>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <chrono>
#include <vector>

namespace {
using Camera = mln::style::CustomLayerRenderParameters;
constexpr char vertex[] = R"(#version 300 es
layout(location=0) in vec3 locationCm;
layout(location=1) in vec4 paint;
uniform mat4 clip;
uniform vec2 spark;
out vec3 local;
flat out vec4 surface;
void main(){
    local = locationCm * 0.01;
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
    float sun = max(0.,dot(n,normalize(vec3(-.65,-.50,.82))));
    float sky = smoothstep(0.,10.,local.z);
    vec3 c = surface.rgb * (vec3(.69,.74,.80) + vec3(.39,.34,.30)*sun + .06*n.z);
    c *= .86 + .14 * sky;
    float glass = smoothstep(.055,.18,surface.b-surface.r)*(1.-abs(n.z));
    vec3 reflected = reflect(-eye,n);
    float edge = pow(1.-clamp(dot(eye,n),0.,1.),3.);
    vec3 sunRay = normalize(vec3(-.65,-.50,.82));
    float specular = pow(max(dot(reflected,sunRay),0.),26.);
    c += vec3(.12,.17,.19) * (edge + specular) * glass;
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

// Packed little-endian data in tools/landmarks/export.py. All Android ABIs
// supported by Flutter use IEEE754 and little-endian order.
struct Entry {
    double lon, lat;
    float east, north, height, bottom;
    uint32_t vertices, coarse, total, offset;
};
static_assert(sizeof(Entry) == 48);

struct Batch {
    Entry entry{};
    const town::Mount* flag = nullptr;
    GLuint vao{}, vbo{}, ebo{};
    uint32_t seen{}, lights{};
    double x{}, y{}, unit{};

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

    bool project(float* m, const Camera& camera, double scale, double rise) const {
        // Translate before converting to float: two world coordinates near
        // 30 million pixels lose several metres if subtracted on the GPU.
        const auto& p = camera.nearClippedProjectionMatrix;
        for (int i = 0; i < 4; ++i) {
            m[i] = p[i] * scale * unit;
            m[i+4] = -p[i+4] * scale * unit;
            m[i+8] = p[i+8] * rise; // MapLibre native z is already metres.
            m[i+12] = (p[i] * x + p[i+4] * y) * scale + p[i+12];
        }
        // Reject a local AABB against all six clip planes before uploading it.
        for (int i = 0; i < 3; ++i) {
            for (float sign : {-1.f, 1.f}) {
                const float end = m[11] + sign * m[8+i];
                float support = m[15] + sign * m[12+i]
                    + std::abs(m[3] + sign * m[i]) * entry.east
                    + std::abs(m[7] + sign * m[4+i]) * entry.north
                    + std::max(end * entry.height, end * entry.bottom);
                if (support < 0) return false;
            }
        }
        return true;
    }
};

class City final : public mln::style::CustomLayerHost {
    bool night;
    town::FlagPass flags;
    JavaVM* vm;
    jweak frames;
    jmethodID request;

    void nextFrame() const {
        Env thread(vm);
        auto env = thread.env;
        if (!env || env->ExceptionCheck()) return;
        if (jobject owner = env->NewLocalRef(frames)) {
            env->CallVoidMethod(owner, request);
            env->DeleteLocalRef(owner);
        }
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            __android_log_print(ANDROID_LOG_WARN, "PrioCity", "Could not request flag frame");
        }
    }

    AAsset* asset = nullptr;
    const uint8_t* data = nullptr;
    std::vector<Batch> batches;
    GLuint program = 0;
    GLint matrix = -1, light = -1, eye = -1, spark = -1;
    uint32_t frame = 0;
    bool attempted = false, inRange = false;
    double west = 180, east = -180, south = 90, north = -90;
public:
    City(bool dark, JavaVM* java, jweak callback, jmethodID run)
        : night(dark), vm(java), frames(callback), request(run) {}
    ~City() override {
        if (asset) AAsset_close(asset);
        Env thread(vm);
        if (thread.env) thread.env->DeleteWeakGlobalRef(frames);
    }

    bool read(AAssetManager* manager) {
        if (!manager) return false;
        asset = AAssetManager_open(manager, "landmarks/hamburg.pc3", AASSET_MODE_BUFFER);
        if (!asset || AAsset_getLength64(asset) < 16) return false;
        data = static_cast<const uint8_t*>(AAsset_getBuffer(asset));
        if (!data || memcmp(data,"PRIOHH01",8)) return false;
        uint32_t count, bytes;
        memcpy(&count, data+8, 4);
        memcpy(&bytes, data+12, 4);
        if (bytes != AAsset_getLength64(asset) || !count || count > 4096 ||
            16 + count*sizeof(Entry) > bytes) return false;
        batches.resize(count);
        for (uint32_t i=0; i<count; ++i) {
            auto& batch = batches[i];
            auto& e = batch.entry;
            memcpy(&e, data+16+i*sizeof(Entry), sizeof(Entry));
            if (e.vertices > 65535 || e.coarse > e.total || e.total > 2000000 ||
                e.offset + e.vertices*10ULL + e.total*2ULL > bytes) return false;
            batch.flag = town::find(e.lon,e.lat);
            if (batch.flag) e.height = std::max(e.height,batch.flag->hoist.z+1.f);
            west = std::min(west, e.lon);
            east = std::max(east, e.lon);
            south = std::min(south, e.lat);
            north = std::max(north, e.lat);
            double lat = e.lat * M_PI / 180.;
            batch.x = (180. + e.lon) / 360.;
            batch.y = (1. - std::asinh(std::tan(lat)) / M_PI) / 2.;
            batch.unit = 1. / (40075016.68557849 * std::cos(lat));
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
        eye = glGetUniformLocation(program, "eye");
        spark = glGetUniformLocation(program, "spark");
    }

    void render(const Camera& camera) override {
        // The catalogue spans the entire city. Allow room for the visible
        // horizon when the map is tilted and the camera is outside its bounds.
        const bool near = camera.zoom > 13 && camera.latitude >= south - .18 &&
            camera.latitude <= north + .18 && camera.longitude >= west - .30 &&
            camera.longitude <= east + .30;
        if (!near) {
            if (inRange) for (auto& b : batches) b.reset(false);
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
        for (auto& b : batches) {
            float m[16];
            if (!b.project(m, camera, scale, rise)) {
                if (b.vao && frame - b.seen > 90) b.reset(false);
                continue;
            }
            // Only pay for the shader on a visible landmark. The data file is
            // memory mapped; only visible buffers are copied to the GPU.
            if (!attempted) prepare();
            if (!program) return;
            if (!bound) {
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
                glUniform2f(spark,0,0);
                if (glints) {
                    GLint viewport[4];
                    glGetIntegerv(GL_VIEWPORT,viewport);
                    const float density = std::clamp(float(viewport[2]/std::max(1.,camera.width)),1.f,4.f);
                    diameter = std::max(1.7f, density * (1.25f + .27f*float(camera.zoom-13.)));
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
            }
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
        if (waving) nextFrame();
    }

    void contextLost() override {
        flags.reset(true);
        for (auto& b : batches) b.reset(true);
        program = 0;
        attempted = false;
    }

    void deinitialize() override {
        flags.reset(false);
        for (auto& b : batches) b.reset(false);
        if (program) glDeleteProgram(program);
        program = 0;
        attempted = false;
    }
};
}

extern "C" JNIEXPORT jlong JNICALL
Java_de_nabil_priocar_CityLandmarks_create(JNIEnv* env, jobject, jobject assets, jboolean night, jobject callback) {
    JavaVM* vm = nullptr;
    if (env->GetJavaVM(&vm) != JNI_OK) return 0;
    auto cls = env->GetObjectClass(callback);
    if (!cls) return 0;
    auto run = env->GetMethodID(cls,"run","()V");
    if (!run) return 0;
    auto frames = env->NewWeakGlobalRef(callback);
    if (!frames) return 0;
    auto city = std::make_unique<City>(night,vm,frames,run);
    if (!city->read(AAssetManager_fromJava(env, assets))) return 0;
    // The SDK takes ownership in CustomLayer's constructor.
    return reinterpret_cast<jlong>(city.release());
}
