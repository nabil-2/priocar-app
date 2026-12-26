#include "jni_thread.hpp"
#include "gl_program.hpp"
#include "ground_anchor.hpp"

namespace {
using Camera = mln::style::CustomLayerRenderParameters;
constexpr char vertex[] = R"(#version 300 es
uniform vec4 rect;
out vec2 uv;
void main() {
    vec2 side = vec2(gl_VertexID & 1, (gl_VertexID >> 1) & 1);
    gl_Position = vec4(rect.xy + rect.zw * (side * 2. - 1.), 0., 1.);
    uv = vec2(side.x, 1. - side.y);
})";
constexpr char fragment[] = R"(#version 300 es
precision mediump float;
uniform sampler2D lamp;
in vec2 uv;
out vec4 outColor;
void main() { outColor = texture(lamp, uv); }
)";

class Signal final : public mln::style::CustomLayerHost {
    JavaVM* vm;
    jweak pass;
    jfieldID sprite, placement, rgba;
    jmethodID unavailable;
    GLuint program{}, vao{}, texture{};
    GLint rect{};
    double revision = 0;
    bool failed = false;

    bool upload(JNIEnv* env, jobject item, const double* pose) {
        const auto width = static_cast<int>(pose[4]);
        const auto height = static_cast<int>(pose[5]);
        const auto stride = static_cast<int>(pose[6]);
        if (width < 1 || height < 1 || stride < width * 4 || stride % 4) return false;
        jobject bytes = env->GetObjectField(item, rgba);
        if (!bytes) return false;
        const auto size = env->GetDirectBufferCapacity(bytes);
        auto pixels = env->GetDirectBufferAddress(bytes);
        bool ok = pixels && size >= static_cast<jlong>(stride) * height;
        if (ok) {
            // MapLibre may also be uploading tiles on this context.
            GLint buffer, align, row, skipX, skipY;
            glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &buffer);
            glGetIntegerv(GL_UNPACK_ALIGNMENT, &align);
            glGetIntegerv(GL_UNPACK_ROW_LENGTH, &row);
            glGetIntegerv(GL_UNPACK_SKIP_PIXELS, &skipX);
            glGetIntegerv(GL_UNPACK_SKIP_ROWS, &skipY);
            glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            glPixelStorei(GL_UNPACK_ROW_LENGTH, stride / 4);
            glPixelStorei(GL_UNPACK_SKIP_PIXELS, 0);
            glPixelStorei(GL_UNPACK_SKIP_ROWS, 0);
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0,
                         GL_RGBA, GL_UNSIGNED_BYTE, pixels);
            // Never reuse a previous signal phase on allocation/upload failure.
            ok = glGetError() == GL_NO_ERROR;
            glPixelStorei(GL_UNPACK_ALIGNMENT, align);
            glPixelStorei(GL_UNPACK_ROW_LENGTH, row);
            glPixelStorei(GL_UNPACK_SKIP_PIXELS, skipX);
            glPixelStorei(GL_UNPACK_SKIP_ROWS, skipY);
            glBindBuffer(GL_PIXEL_UNPACK_BUFFER, buffer);
            if (ok) revision = pose[7];
        }
        env->DeleteLocalRef(bytes);
        return ok;
    }

    bool draw(JNIEnv* env, jobject item, const Camera& camera, const double* pose) {
        ground::Anchor point;
        if (!ground::project(camera, pose[0], pose[1], point) ||
            std::abs(point.x) > 1 + pose[2] || std::abs(point.y) > 1 + pose[3]) return true;
        if (!program) {
            program = linkShaders(vertex, fragment);
            if (!program) return false;
            rect = glGetUniformLocation(program, "rect");
            glGenVertexArrays(1, &vao);
        }
        GLint unit, previous;
        glGetIntegerv(GL_ACTIVE_TEXTURE, &unit);
        glActiveTexture(GL_TEXTURE0);
        glGetIntegerv(GL_TEXTURE_BINDING_2D, &previous);
        if (!texture) {
            glGenTextures(1, &texture);
            glBindTexture(GL_TEXTURE_2D, texture);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        } else glBindTexture(GL_TEXTURE_2D, texture);
        const bool ready = vao && texture && (revision == pose[7] || upload(env, item, pose));
        if (ready) {
            GLint oldProgram, oldVao;
            glGetIntegerv(GL_CURRENT_PROGRAM, &oldProgram);
            glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &oldVao);
            glUseProgram(program);
            glBindVertexArray(vao);
            glDisable(GL_CULL_FACE);
            glDisable(GL_STENCIL_TEST);
            // An upright traffic icon remains visible above the map, as
            // before. Only its centre is tied to the ground plane.
            glDisable(GL_DEPTH_TEST);
            glDepthMask(GL_FALSE);
            glEnable(GL_BLEND);
            glBlendEquation(GL_FUNC_ADD);
            glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            glUniform4f(rect, point.x, point.y, pose[2], pose[3]);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
            glBindVertexArray(oldVao);
            glUseProgram(oldProgram);
        }
        glBindTexture(GL_TEXTURE_2D, previous);
        glActiveTexture(unit);
        return ready;
    }

public:
    Signal(JavaVM* java, jweak weak, jfieldID s, jfieldID p, jfieldID bytes, jmethodID fallback)
        : vm(java), pass(weak), sprite(s), placement(p), rgba(bytes), unavailable(fallback) {}
    ~Signal() override {
        Env thread(vm);
        if (thread.env) thread.env->DeleteWeakGlobalRef(pass);
    }

    void initialize(const mln::style::CustomLayerInitParameters&) override {}

    void render(const Camera& camera) override {
        if (failed) return;
        Env thread(vm);
        auto env = thread.env;
        if (!env || env->ExceptionCheck()) return;
        auto owner = env->NewLocalRef(pass);
        if (!owner) return;
        auto item = env->GetObjectField(owner, sprite);
        if (item) {
            auto values = static_cast<jdoubleArray>(env->GetObjectField(item, placement));
            if (values) {
                double data[8];
                if (env->GetArrayLength(values) == 8) {
                    env->GetDoubleArrayRegion(values, 0, 8, data);
                    failed = !draw(env, item, camera, data);
                } else failed = true;
                env->DeleteLocalRef(values);
            }
            env->DeleteLocalRef(item);
            if (failed && !env->ExceptionCheck()) env->CallVoidMethod(owner, unavailable);
        }
        env->DeleteLocalRef(owner);
    }

    void contextLost() override {
        program = texture = vao = 0;
        revision = 0;
        failed = false;
    }
    void deinitialize() override {
        if (program) glDeleteProgram(program);
        if (vao) glDeleteVertexArrays(1, &vao);
        if (texture) glDeleteTextures(1, &texture);
        contextLost();
    }
};
}

extern "C" JNIEXPORT jlong JNICALL
Java_de_nabil_priocar_SignalLayer_00024Pass_create(JNIEnv* env, jobject owner, jclass type) {
    JavaVM* vm = nullptr;
    if (env->GetJavaVM(&vm) != JNI_OK) return 0;
    auto cls = env->GetObjectClass(owner);
    auto sprite = env->GetFieldID(cls, "sprite", "Lde/nabil/priocar/SignalLayer$Sprite;");
    if (!sprite) return 0;
    auto placement = env->GetFieldID(type, "placement", "[D");
    if (!placement) return 0;
    auto rgba = env->GetFieldID(type, "rgba", "Ljava/nio/ByteBuffer;");
    if (!rgba) return 0;
    auto callback = env->GetMethodID(cls, "unavailable", "()V");
    if (!callback) return 0;
    auto weak = env->NewWeakGlobalRef(owner);
    return weak ? reinterpret_cast<jlong>(new Signal(vm, weak, sprite, placement, rgba, callback)) : 0;
}
