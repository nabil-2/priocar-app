#pragma once
#include <jni.h>

namespace {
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

}
