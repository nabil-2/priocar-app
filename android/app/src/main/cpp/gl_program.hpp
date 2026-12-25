#pragma once
#include <GLES3/gl3.h>
#include <android/log.h>

namespace {
inline GLuint compile(GLenum type, const char* text) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &text, nullptr);
    glCompileShader(shader);
    GLint ok = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char error[512] = {};
        glGetShaderInfoLog(shader, sizeof(error), nullptr, error);
        __android_log_print(ANDROID_LOG_ERROR, "PrioCity", "%s", error);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

inline GLuint linkShaders(const char* vert, const char* frag) {
    GLuint vs = compile(GL_VERTEX_SHADER, vert);
    GLuint fs = compile(GL_FRAGMENT_SHADER, frag);
    GLuint program = 0;
    if (vs && fs) {
        program = glCreateProgram();
        glAttachShader(program, vs);
        glAttachShader(program, fs);
        glLinkProgram(program);
        GLint ok = 0;
        glGetProgramiv(program, GL_LINK_STATUS, &ok);
        if (!ok) {
            __android_log_print(ANDROID_LOG_ERROR, "PrioCity", "Could not link shaders");
            glDeleteProgram(program);
            program = 0;
        }
    }
    if (vs) glDeleteShader(vs);
    if (fs) glDeleteShader(fs);
    return program;
}

}
