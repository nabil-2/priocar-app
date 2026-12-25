#include "jni_thread.hpp"
#include "gl_program.hpp"
#include <GLES2/gl2ext.h>
#include <mln/style/layers/custom_layer_host.hpp>
#include <algorithm>
#include <cmath>

namespace {
using Camera = mln::style::CustomLayerRenderParameters;
constexpr char vertex[] = R"(
attribute vec2 corner;
uniform vec3 anchor;
uniform vec2 size;
uniform vec4 crop;
varying vec2 uv;
void main() {
    gl_Position = vec4(anchor.xy + size * corner, anchor.z, 1.);
    uv = (.5 + .5 * corner) * crop.xy + crop.zw;
})";
constexpr char fragment[] = R"(
#extension GL_OES_EGL_image_external : require
precision mediump float;
uniform samplerExternalOES model;
varying vec2 uv;
void main() {
    gl_FragColor = texture2D(model, uv);
})";

class Vehicle final : public mln::style::CustomLayerHost {
    JavaVM* vm;
    jweak owner;
    jmethodID latch, wanted, unavailable;
    GLuint program{}, vao{}, buffer{}, texture{};
    GLint anchor{}, size{}, crop{};
    bool failed = false;

    bool prepare() {
        if (program) return true;
        program = linkShaders(vertex,fragment);
        if (!program) { failed = true; return false; }
        anchor = glGetUniformLocation(program, "anchor");
        size = glGetUniformLocation(program, "size");
        crop = glGetUniformLocation(program, "crop");
        const auto corner = glGetAttribLocation(program,"corner");
        constexpr float vertices[] = {-1,-1, 1,-1, -1,1, 1,1};
        glGenVertexArrays(1,&vao);
        glBindVertexArray(vao);
        glGenBuffers(1,&buffer);
        glBindBuffer(GL_ARRAY_BUFFER,buffer);
        glBufferData(GL_ARRAY_BUFFER,sizeof(vertices),vertices,GL_STATIC_DRAW);
        glEnableVertexAttribArray(corner);
        glVertexAttribPointer(corner,2,GL_FLOAT,GL_FALSE,0,nullptr);
        return true;
    }

    void draw(const Camera& c, const double* pose) {
        // The spherical view suspends the avatar in NativeRoad. An equally
        // wide flat view can still be following a long route or Android Auto.
        // Project after the camera for this precise map frame is known.
        // During GPS interpolation the same target drives road and vehicle.
        const bool tracking = pose[6] != 0.;
        const double latitude = tracking ? c.latitude : pose[0];
        const double longitude = tracking ? c.longitude : c.longitude + std::remainder(pose[1]-c.longitude,360.);
        const double world = 512.*std::exp2(c.zoom);
        const double x = world*(longitude+180.)/360.;
        const double y = world*.5*(1.-std::asinh(std::tan(latitude*M_PI/180.))/M_PI);
        const auto& p = c.nearClippedProjectionMatrix;
        double clip[4];
        for (int i=0; i<4; ++i) clip[i] = p[i]*x + p[i+4]*y + p[i+12];
        if (clip[3] <= 0.) return;
        const double u = clip[0]/clip[3], v = clip[1]/clip[3]+pose[4];
        if (std::abs(u) > 1.+pose[2] || std::abs(v) > 1.+pose[3]) return;

        GLint oldProgram = 0, oldVao = 0, oldBuffer = 0;
        glGetIntegerv(GL_CURRENT_PROGRAM,&oldProgram);
        glGetIntegerv(GL_VERTEX_ARRAY_BINDING,&oldVao);
        glGetIntegerv(GL_ARRAY_BUFFER_BINDING,&oldBuffer);
        glUseProgram(program);
        glBindVertexArray(vao);
        glDisable(GL_CULL_FACE);
        glDisable(GL_STENCIL_TEST);
        glEnable(GL_BLEND);
        glBlendEquation(GL_FUNC_ADD);
        glBlendFunc(GL_ONE,GL_ONE_MINUS_SRC_ALPHA);
        glDepthMask(GL_FALSE);
        if (pose[5] != 0.) {
            // The explicit vehicle inspection is deliberately in front.
            glDisable(GL_DEPTH_TEST);
        } else {
            glEnable(GL_DEPTH_TEST);
            glDepthFunc(GL_LEQUAL);
            glDepthRangef(0,.9985f); // Same as the landmark pass.
        }
        glUniform3f(anchor,u,v,clip[2]/clip[3]-.000015);
        glUniform2f(size,pose[2],pose[3]);
        glUniform4f(crop,pose[7],pose[8],pose[9],pose[10]);
        glBindTexture(GL_TEXTURE_EXTERNAL_OES,texture);
        glDrawArrays(GL_TRIANGLE_STRIP,0,4);
        glBindVertexArray(oldVao);
        glBindBuffer(GL_ARRAY_BUFFER,oldBuffer);
        glUseProgram(oldProgram);
    }

public:
    Vehicle(JavaVM* java, jweak weak, jmethodID method, jmethodID needed, jmethodID failedCallback)
        : vm(java), owner(weak), latch(method), wanted(needed), unavailable(failedCallback) {}
    ~Vehicle() override {
        Env thread(vm);
        if (thread.env) thread.env->DeleteWeakGlobalRef(owner);
    }
    void initialize(const mln::style::CustomLayerInitParameters&) override {}

    void render(const Camera& c) override {
        if (failed) return;
        Env thread(vm);
        auto env = thread.env;
        if (!env || env->ExceptionCheck()) return;
        auto pass = env->NewLocalRef(owner);
        if (!pass) return;
        if (!program) {
            // Validate external texture support before starting the producer
            // and before hiding the fallback pin. Arrows allocate nothing.
            if (!env->CallBooleanMethod(pass,wanted) || env->ExceptionCheck()) {
                env->DeleteLocalRef(pass);
                return;
            }
            GLint vaoBefore = 0, bufferBefore = 0;
            glGetIntegerv(GL_VERTEX_ARRAY_BINDING,&vaoBefore);
            glGetIntegerv(GL_ARRAY_BUFFER_BINDING,&bufferBefore);
            const bool ok = prepare();
            glBindVertexArray(vaoBefore);
            glBindBuffer(GL_ARRAY_BUFFER,bufferBefore);
            if (!ok) {
                env->CallVoidMethod(pass,unavailable);
                env->DeleteLocalRef(pass);
                return;
            }
        }
        GLint unit = 0, old = 0;
        glGetIntegerv(GL_ACTIVE_TEXTURE,&unit);
        glActiveTexture(GL_TEXTURE0);
        glGetIntegerv(GL_TEXTURE_BINDING_EXTERNAL_OES,&old);
        const bool first = !texture;
        if (first) glGenTextures(1,&texture);
        auto mark = static_cast<jdoubleArray>(env->CallObjectMethod(pass,latch,jint(texture),jboolean(first)));
        env->DeleteLocalRef(pass);
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            __android_log_print(ANDROID_LOG_WARN,"PrioCar","Could not acquire the vehicle frame");
        } else if (mark) {
            if (env->GetArrayLength(mark) == 11) {
                double data[11];
                env->GetDoubleArrayRegion(mark,0,11,data);
                draw(c,data);
            }
            env->DeleteLocalRef(mark);
        }
        glBindTexture(GL_TEXTURE_EXTERNAL_OES,old);
        glActiveTexture(unit);
    }

    void contextLost() override {
        program = texture = buffer = vao = 0;
        failed = false;
    }
    void deinitialize() override {
        if (program) glDeleteProgram(program);
        if (texture) glDeleteTextures(1,&texture);
        if (vao) glDeleteVertexArrays(1,&vao);
        if (buffer) glDeleteBuffers(1,&buffer);
        contextLost();
    }
};
}

extern "C" JNIEXPORT jlong JNICALL
Java_de_nabil_priocar_VehicleLayer_00024Pass_create(JNIEnv* env, jobject surface) {
    JavaVM* vm = nullptr;
    if (env->GetJavaVM(&vm) != JNI_OK) return 0;
    auto cls = env->GetObjectClass(surface);
    if (!cls) return 0;
    auto latch = env->GetMethodID(cls,"latch","(IZ)[D");
    if (!latch) return 0;
    auto wanted = env->GetMethodID(cls,"wanted","()Z");
    if (!wanted) return 0;
    auto unavailable = env->GetMethodID(cls,"unavailable","()V");
    if (!unavailable) return 0;
    auto owner = env->NewWeakGlobalRef(surface);
    return owner ? reinterpret_cast<jlong>(new Vehicle(vm,owner,latch,wanted,unavailable)) : 0;
}
