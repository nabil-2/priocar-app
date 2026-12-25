// At world scale a ray hits a real sphere. As the user approaches the map,
// interpolate to the map's own inverse projection to keep the centre fixed.
#include "jni_thread.hpp"
#include "gl_program.hpp"
#include <mln/style/layers/custom_layer_host.hpp>
#include <algorithm>
#include <cmath>

namespace {
using Camera = mln::style::CustomLayerRenderParameters;
constexpr char vertex[] = R"(#version 300 es
uniform mat3 projection;
out vec2 screen;
out vec3 mercator;
void main() {
    vec2 p = vec2(gl_VertexID == 1 ? 3. : -1., gl_VertexID == 2 ? 3. : -1.);
    gl_Position = vec4(p, 0., 1.);
    screen = p;
    mercator = inverse(projection) * vec3(p, 1.);
})";

constexpr char fragment[] = R"(#version 300 es
precision highp float;
in vec2 screen;
in vec3 mercator;
uniform vec2 size;
uniform vec4 eye; // longitude, latitude, rotation, zoom above world view
uniform vec2 mode; // night, native zoom
uniform sampler2D atlas;
out vec4 result;
const float pi = 3.14159265359;
const float tau = 6.28318530718;

float stars(vec2 p) {
    vec2 cells = floor(p / 7.);
    vec3 n = fract(cells.xyx * vec3(.1031,.1030,.0973));
    n += dot(n, n.yzx + 33.33);
    vec3 seed = fract((n.xxy + n.yxx) * n.zyx);
    vec2 d = mod(p,7.) - 1. - 5.*seed.xy;
    return smoothstep(.971, 1., seed.z) * exp(-dot(d,d)*1.6);
}

// Only the luminous component remains over the regional vector map.
// Preserve dim suburbs and distinguish a bright core from its outskirts.
vec4 cities(float red, float y) {
    float town = clamp((red - .095) / .905, 0., 1.);
    float lit = mode.x * pow(town, .82) * (1.-smoothstep(4.4,7.85,mode.y));
    if (y < 0. || y > 1. || mercator.z <= 0.) lit = 0.;
    vec3 lamps = mix(vec3(1.,.61,.26), vec3(1.,.94,.76), town*town);
    return vec4(lamps, 1.) * (.72*lit);
}

void main() {
    vec2 plane = mercator.xy / max(.00001, mercator.z);
    float flatLat = atan(sinh(clamp(pi * (1. - 2.*plane.y), -pi, pi)));
    float flatLon = tau*(plane.x - .5);
    float z = eye.w;
    if (z >= 2.85) {
        // Most views of cities don't need spherical math, stars or sky.
        result = cities(texture(atlas, vec2(plane.x,.5-flatLat/pi)).r, plane.y);
        return;
    }
    float blend = smoothstep(.60, 1.70, z);
    float fade = smoothstep(1.70, 2.85, z);
    vec2 pixels = .5*size*screen;
    float radius = .43*min(size.x, size.y)*exp2(z*1.28);
    float cs = cos(eye.z), sn = sin(eye.z);
    vec2 xy = mat2(cs,-sn,sn,cs)*pixels/radius;
    float r2 = dot(xy,xy);
    float r = sqrt(r2);
    vec3 normal = vec3(xy/max(1.,r), sqrt(max(0.,1.-r2)));
    float latitude = asin(clamp(normal.y*cos(eye.y)+normal.z*sin(eye.y), -1., 1.));
    float longitude = eye.x + atan(normal.x, normal.z*cos(eye.y)-normal.y*sin(eye.y));
    // Keep interpolation on the same side of the date line.
    longitude += tau*floor((flatLon - longitude)/tau + .5);
    vec2 angles = mix(vec2(longitude,latitude), vec2(flatLon,flatLat),blend);
    vec2 uv = vec2(.5 + angles.x/tau, .5 - angles.y/pi);
    vec3 land = texture(atlas,uv).rgb;
    float night = mode.x;
    float sun = max(0.,dot(vec3(pixels/radius,normal.z), normalize(vec3(-.43,.56,.82))));
    float rim = pow(1.-normal.z, 3.);
    vec3 day = land * (.62 + .60*sun) + vec3(.055,.20,.42)*rim;
    float light = smoothstep(.20,.80,land.r);
    vec3 dark = land*vec3(.86,.95,1.15) + vec3(.003,.012,.038) +
        vec3(.19,.095,.03)*light + vec3(.018,.083,.22)*rim;
    vec3 globe = mix(day, dark, night);
    vec3 space = vec3(.009,.021,.054) + vec3(.08,.27,.54)*exp(-23.*max(0.,r-1.));
    space += vec3(.46,.60,.83)*stars(gl_FragCoord.xy)*(1.-blend);
    float edge = 1.4 / radius;
    float coverage = mix(1.-smoothstep(1.-edge,1.+edge,r),1.,blend);
    vec3 earth = mix(space, globe, coverage);
    // Interpolate premultiplied colours. Otherwise the sky and day map
    // briefly turn yellow while the regional light layer is transparent.
    result = mix(vec4(earth, 1.), cities(land.r, plane.y), fade);
})";

class Earth final : public mln::style::CustomLayerHost {
    JavaVM* vm;
    jweak owner;
    jmethodID upload, projectionChanged;
    bool night, loaded = false, failed = false, spherical = false;
    GLuint program = 0, texture = 0;
    GLint projection{}, size{}, eye{}, mode{};

    void markProjection(bool active) {
        if (active == spherical) return;
        Env thread(vm);
        auto env = thread.env;
        if (!env || env->ExceptionCheck()) return;
        jobject layer = env->NewLocalRef(owner);
        if (!layer) return;
        spherical = active;
        env->CallVoidMethod(layer, projectionChanged, jboolean(active));
        env->DeleteLocalRef(layer);
    }

    bool prepare() {
        if (loaded) return true;
        if (!texture) glGenTextures(1, &texture);
        glBindTexture(GL_TEXTURE_2D, texture);
        Env thread(vm);
        auto env = thread.env;
        if (!env || env->ExceptionCheck()) return false;
        jobject layer = env->NewLocalRef(owner);
        if (!layer) return false;
        const bool ok = env->CallBooleanMethod(layer, upload);
        env->DeleteLocalRef(layer);
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            failed = true;
            return false;
        }
        if (!ok) return false;
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_REPEAT);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
        glGenerateMipmap(GL_TEXTURE_2D);
        if (!program) {
            program = linkShaders(vertex,fragment);
            if (!program) { failed = true; return false; }
            projection = glGetUniformLocation(program, "projection");
            size = glGetUniformLocation(program, "size");
            eye = glGetUniformLocation(program, "eye");
            mode = glGetUniformLocation(program, "mode");
        }
        loaded = true;
        return true;
    }

public:
    Earth(JavaVM* java, jweak weak, jmethodID method, jmethodID projectionMethod, bool dark)
        : vm(java), owner(weak), upload(method), projectionChanged(projectionMethod), night(dark) {}
    ~Earth() override {
        Env thread(vm);
        if (thread.env) thread.env->DeleteWeakGlobalRef(owner);
    }
    void initialize(const mln::style::CustomLayerInitParameters&) override {}

    void render(const Camera& c) override {
        if (failed || c.height <= 0 || c.width <= 0) return;
        const double minimum = std::max(0., std::log2(c.height/512.));
        const double z = std::max(0., c.zoom - minimum);
        if (z >= 2.85) markProjection(false);
        if (z > 2.85 && (!night || c.zoom > 8.)) {
            if (texture && z > (night ? 9. : 4.)) {
                glDeleteTextures(1, &texture);
                texture = 0;
                loaded = false;
            }
            return;
        }
        GLint unit = 0, oldTexture = 0, oldProgram = 0;
        glGetIntegerv(GL_ACTIVE_TEXTURE,&unit);
        glActiveTexture(GL_TEXTURE0);
        glGetIntegerv(GL_TEXTURE_BINDING_2D,&oldTexture);
        if (prepare()) {
            glGetIntegerv(GL_CURRENT_PROGRAM,&oldProgram);
            glBindTexture(GL_TEXTURE_2D,texture);
            glUseProgram(program);
            glDisable(GL_CULL_FACE);
            glDisable(GL_STENCIL_TEST);
            glDisable(GL_DEPTH_TEST);
            glDepthMask(GL_FALSE);
            glEnable(GL_BLEND);
            glBlendEquation(GL_FUNC_ADD);
            glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            const auto& p = c.projectionMatrix;
            const double scale = 512.*std::exp2(c.zoom);
            float matrix[9];
            for (int i = 0; i < 3; ++i) {
                const int row = i == 2 ? 3 : i;
                matrix[i] = p[row];
                matrix[i + 3] = p[row+4];
                matrix[i + 6] = p[row+12]/scale;
            }
            glUniformMatrix3fv(projection, 1, GL_FALSE, matrix);
            glUniform2f(size, c.width, c.height);
            glUniform4f(eye, c.longitude*M_PI/180., c.latitude*M_PI/180., c.bearing*M_PI/180., z);
            glUniform2f(mode, night ? 1.f : 0.f, c.zoom);
            glDrawArrays(GL_TRIANGLES, 0, 3);
            glUseProgram(oldProgram);
            markProjection(z < 2.85);
        }
        glBindTexture(GL_TEXTURE_2D,oldTexture);
        glActiveTexture(unit);
    }

    void contextLost() override {
        markProjection(false);
        program = texture = 0;
        loaded = failed = false;
    }
    void deinitialize() override {
        if (program) glDeleteProgram(program);
        if (texture) glDeleteTextures(1,&texture);
        contextLost();
    }
};
}

extern "C" JNIEXPORT jlong JNICALL
Java_de_nabil_priocar_EarthLayer_create(JNIEnv* env, jobject surface, jboolean night) {
    JavaVM* vm = nullptr;
    if (env->GetJavaVM(&vm) != JNI_OK) return 0;
    auto cls = env->GetObjectClass(surface);
    if (!cls) return 0;
    auto upload = env->GetMethodID(cls,"upload","()Z");
    if (!upload) return 0;
    auto change = env->GetMethodID(cls,"projection","(Z)V");
    if (!change) return 0;
    auto owner = env->NewWeakGlobalRef(surface);
    return owner ? reinterpret_cast<jlong>(new Earth(vm,owner,upload,change,night)) : 0;
}
