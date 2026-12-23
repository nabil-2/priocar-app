// Final MapLibre GL pass. Copy the map to a separate texture before sampling
// it, so there is no framebuffer feedback loop or CPU pixel readback.
#include <GLES3/gl3.h>
#include <android/log.h>
#include <jni.h>
#include <mln/style/layers/custom_layer_host.hpp>
#include <memory>

namespace {
constexpr char tag[] = "PrioTerrain";
constexpr char vertex[] = R"(#version 300 es
layout(location=0) in vec4 position;
out vec2 uv;
void main() {
    gl_Position = vec4(position.xy, 0., 1.);
    uv = position.zw; // TerrainMesh already supplies (u, 1-v) for GL.
})";
constexpr char fragment[] = R"(#version 300 es
precision highp float;
uniform highp sampler2D streets;
in vec2 uv;
out vec4 result;
void main() {
    result = texture(streets, uv);
})";

GLuint linkProgram() {
    GLuint program = glCreateProgram();
    if (!program) return 0;
    for (GLenum type : {GL_VERTEX_SHADER, GL_FRAGMENT_SHADER}) {
        GLuint shader = glCreateShader(type);
        const char* source = type == GL_VERTEX_SHADER ? vertex : fragment;
        glShaderSource(shader, 1, &source, nullptr);
        glCompileShader(shader);
        glAttachShader(program, shader);
        glDeleteShader(shader);
    }
    glLinkProgram(program);
    GLint linked = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    if (!linked) {
        char error[512] = {};
        glGetProgramInfoLog(program, sizeof(error), nullptr, error);
        __android_log_print(ANDROID_LOG_ERROR, tag, "Cannot link terrain shaders: %s", error);
        glDeleteProgram(program);
        return 0;
    }
    return program;
}

// MapLibre can render and dispose a layer on different threads. Never save a
// JNIEnv across frames, or detach a thread that the SDK already attached.
class Env {
    JavaVM* vm;
    bool attached = false;
public:
    JNIEnv* env = nullptr;
    explicit Env(JavaVM* java) : vm(java) {
        if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) == JNI_EDETACHED) {
            attached = vm->AttachCurrentThread(&env, nullptr) == JNI_OK;
        }
    }
    ~Env() { if (attached) vm->DetachCurrentThread(); }
};

// Save every binding and raster state this pass changes, including independent
// ES3 read/draw framebuffer bindings and the sampler override on texture unit 0.
struct MapState {
    GLint program, vao, array, active, texture, sampler, read, draw;
    GLboolean mask[4];
    static constexpr GLenum caps[] = {GL_CULL_FACE, GL_BLEND, GL_DEPTH_TEST,
        GL_STENCIL_TEST, GL_SCISSOR_TEST, GL_RASTERIZER_DISCARD};
    GLboolean enabled[std::size(caps)];

    MapState() {
        glGetIntegerv(GL_CURRENT_PROGRAM, &program);
        glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vao);
        glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &array);
        glGetIntegerv(GL_ACTIVE_TEXTURE, &active);
        glActiveTexture(GL_TEXTURE0);
        glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
        glGetIntegerv(GL_SAMPLER_BINDING, &sampler);
        glBindSampler(0, 0);
        glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
        glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &draw);
        if (read != draw) glBindFramebuffer(GL_READ_FRAMEBUFFER, draw);
        glGetBooleanv(GL_COLOR_WRITEMASK, mask);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        for (size_t i = 0; i < std::size(caps); ++i) {
            enabled[i] = glIsEnabled(caps[i]);
            if (enabled[i]) glDisable(caps[i]);
        }
    }

    ~MapState() {
        for (size_t i = 0; i < std::size(caps); ++i) {
            if (enabled[i]) glEnable(caps[i]);
        }
        glColorMask(mask[0], mask[1], mask[2], mask[3]);
        if (read != draw) glBindFramebuffer(GL_READ_FRAMEBUFFER, read);
        glBindTexture(GL_TEXTURE_2D, texture);
        glBindSampler(0, sampler);
        glActiveTexture(active);
        // ELEMENT_ARRAY_BUFFER is part of the VAO, not a global binding.
        glBindVertexArray(vao);
        glBindBuffer(GL_ARRAY_BUFFER, array);
        glUseProgram(program);
    }
};

struct Pass {
    GLuint program{}, vao{}, vertices{}, indices{}, texture{}, resolve{};
    GLsizei width{}, height{}, count{};
    bool attempted = false;

    bool prepare() {
        if (!attempted) {
            attempted = true;
            program = linkProgram();
            if (!program) return false;
            glGenVertexArrays(1, &vao);
            glGenBuffers(1, &vertices);
            glGenBuffers(1, &indices);
            glBindVertexArray(vao);
            glBindBuffer(GL_ARRAY_BUFFER, vertices);
            glEnableVertexAttribArray(0);
            glVertexAttribPointer(0, 4, GL_FLOAT, GL_FALSE, 4 * sizeof(float), nullptr);
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, indices);
        }
        if (!program) return false;
        glBindVertexArray(vao);
        return true;
    }

    bool upload(JNIEnv* env, jfloatArray points, jshortArray faces) {
        const jsize n = env->GetArrayLength(points), k = env->GetArrayLength(faces);
        if (!n || n % 4 || n > 4 * 65536 || !k || k % 3 || k > 6 * 65536) return false;
        jshort* ii = env->GetShortArrayElements(faces, nullptr);
        if (!ii) return false;
        bool valid = true;
        for (jsize i = 0; i < k; ++i) {
            if (static_cast<GLushort>(ii[i]) >= n / 4) {
                valid = false;
                break;
            }
        }
        if (valid) glBufferData(GL_ELEMENT_ARRAY_BUFFER, k * sizeof(jshort), ii, GL_DYNAMIC_DRAW);
        env->ReleaseShortArrayElements(faces, ii, JNI_ABORT);
        if (!valid) return false;
        jfloat* xyuv = env->GetFloatArrayElements(points, nullptr);
        if (!xyuv) return false;
        glBindBuffer(GL_ARRAY_BUFFER, vertices);
        glBufferData(GL_ARRAY_BUFFER, n * sizeof(jfloat), xyuv, GL_DYNAMIC_DRAW);
        env->ReleaseFloatArrayElements(points, xyuv, JNI_ABORT);
        count = k;
        return true;
    }

    void draw(GLuint source) {
        GLint view[4];
        glGetIntegerv(GL_VIEWPORT, view);
        const GLint x = view[0], y = view[1], w = view[2], h = view[3];
        if (w <= 0 || h <= 0) return;
        if (w != width || h != height) {
            GLint limit = 0, alpha = 0;
            glGetIntegerv(GL_MAX_TEXTURE_SIZE, &limit);
            if (w > limit || h > limit) return;
            glGetIntegerv(GL_ALPHA_BITS, &alpha);
            glDeleteTextures(1, &texture);
            glGenTextures(1, &texture);
            glBindTexture(GL_TEXTURE_2D, texture);
            // Immutable storage ignores any pixel-unpack buffer the SDK left bound.
            glTexStorage2D(GL_TEXTURE_2D, 1, alpha ? GL_RGBA8 : GL_RGB8, w, h);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            width = w;
            height = h;
        } else {
            glBindTexture(GL_TEXTURE_2D, texture);
        }

        GLint samples = 0;
        if (source) glGetIntegerv(GL_SAMPLE_BUFFERS, &samples);
        if (samples) {
            // ES3 cannot copy from a multisampled non-default FBO directly.
            if (!resolve) glGenFramebuffers(1, &resolve);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, resolve);
            glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
            const bool ok = glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
            if (ok) glBlitFramebuffer(x, y, x + w, y + h, 0, 0, w, h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, source);
            if (!ok) return;
        } else {
            glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, x, y, w, h);
        }
        glUseProgram(program); // The sampler uniform defaults to texture unit 0.
        glDrawElements(GL_TRIANGLES, count, GL_UNSIGNED_SHORT, nullptr);
    }

    void destroy() {
        if (program) glDeleteProgram(program);
        glDeleteBuffers(1, &vertices);
        glDeleteBuffers(1, &indices);
        glDeleteVertexArrays(1, &vao);
        glDeleteTextures(1, &texture);
        glDeleteFramebuffers(1, &resolve);
    }
};

class Terrain final : public mln::style::CustomLayerHost {
    JavaVM* vm;
    jweak surface, previous = nullptr;
    jmethodID mesh, getVertices, getTriangles;
    Pass pass;

    void renderFrame(JNIEnv* env) {
        jobject owner = env->NewLocalRef(surface);
        if (!owner) return;
        jobject current = env->CallObjectMethod(owner, mesh);
        if (env->ExceptionCheck() || !current) return;
        MapState state;
        if (!pass.prepare()) return;
        if (!pass.count || !env->IsSameObject(previous, current)) {
            auto points = static_cast<jfloatArray>(env->CallObjectMethod(current, getVertices));
            if (env->ExceptionCheck() || !points) return;
            auto faces = static_cast<jshortArray>(env->CallObjectMethod(current, getTriangles));
            if (env->ExceptionCheck() || !faces) return;
            pass.count = 0;
            if (!pass.upload(env, points, faces)) return;
            if (previous) env->DeleteWeakGlobalRef(previous);
            previous = env->NewWeakGlobalRef(current);
            if (!previous) return;
        }
        pass.draw(state.draw);
    }
public:
    Terrain(JavaVM* java, jweak owner, jmethodID callback, jmethodID points, jmethodID faces)
        : vm(java), surface(owner), mesh(callback), getVertices(points), getTriangles(faces) {}
    ~Terrain() override {
        Env thread(vm);
        if (!thread.env) return;
        thread.env->DeleteWeakGlobalRef(surface);
        if (previous) thread.env->DeleteWeakGlobalRef(previous);
    }
    void initialize(const mln::style::CustomLayerInitParameters&) override {}
    void render(const mln::style::CustomLayerRenderParameters&) override {
        Env thread(vm);
        JNIEnv* env = thread.env;
        if (!env || env->ExceptionCheck()) return;
        if (env->PushLocalFrame(4) == JNI_OK) {
            renderFrame(env);
            env->PopLocalFrame(nullptr);
        }
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            __android_log_print(ANDROID_LOG_WARN, tag, "Terrain mesh unavailable for this frame");
        }
    }
    void contextLost() override {
        // Names belong to the dead context. A fresh pass always reuploads its mesh.
        pass = {};
    }
    void deinitialize() override {
        pass.destroy();
        pass = {};
    }
};
}

extern "C" JNIEXPORT jlong JNICALL
Java_de_nabil_priocar_TerrainSurface_create(JNIEnv* env, jobject surface) {
    // Resolve in the app class loader here, never on a native renderer thread.
    JavaVM* vm = nullptr;
    if (env->GetJavaVM(&vm) != JNI_OK) return 0;
    jclass owner = env->GetObjectClass(surface);
    if (!owner) return 0;
    jmethodID callback = env->GetMethodID(owner, "mesh", "()Lde/nabil/priocar/TerrainMesh;");
    if (!callback) return 0;
    jclass mesh = env->FindClass("de/nabil/priocar/TerrainMesh");
    if (!mesh) return 0;
    jmethodID points = env->GetMethodID(mesh, "getVertices", "()[F");
    if (!points) return 0;
    jmethodID faces = env->GetMethodID(mesh, "getTriangles", "()[S");
    if (!faces) return 0;
    jweak weak = env->NewWeakGlobalRef(surface);
    if (!weak) return 0;
    auto host = std::make_unique<Terrain>(vm, weak, callback, points, faces);
    return reinterpret_cast<jlong>(host.release());
}
