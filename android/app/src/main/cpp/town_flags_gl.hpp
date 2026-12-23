#pragma once
#include "town_flags.hpp"
#include <GLES3/gl3.h>
#include <cstddef>
#include <memory>

namespace town {
constexpr char flagVertex[] = R"(#version 300 es
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec2 st;
uniform mat4 clip;
uniform vec3 hoist;
out vec3 n;
out vec2 uv;
void main(){
    gl_Position=clip*vec4(position+hoist,1.);
    n=normal;
    uv=st;
})";

constexpr char flagFragment[] = R"(#version 300 es
precision highp float;
in vec3 n;
in vec2 uv;
uniform float night;
out vec4 result;
// Anti-alias the stripe boundaries in material space. A thread stays
// attached to the same part of the flag as the wind changes.
float edge(float d) {
    float w=max(.0001,.55*fwidth(d));
    return smoothstep(-w,w,d);
}
void main(){
    vec3 normal=normalize(n);
    vec3 sun=normalize(vec3(-.65,-.50,.82));
    if(uv.x<0.) {
        float shine=pow(abs(dot(normal,normalize(vec3(-.88,-.48,0.)))),10.);
        result=vec4((vec3(.78,.61,.32)+.28*shine)*(1.-.26*night),1.);
        return;
    }
    // Three horizontal stripes; the red triangle runs a third of the fly.
    vec3 cloth=mix(vec3(.051,.066,.094),vec3(.99,.98,.955),edge(uv.y-1./3.));
    cloth=mix(cloth,vec3(.0,.52,.267),edge(uv.y-2./3.));
    cloth=mix(cloth,vec3(.851,.055,.134),edge(1.-2.*abs(uv.y-.5)-3.*uv.x));
    // Some light passes through the fabric. The back is a physical reverse,
    // not a second decal. The cool night fill keeps dark folds readable.
    vec3 face=gl_FrontFacing ? normal : -normal;
    float diffuse=dot(face,sun);
    float bright=.87+.32*diffuse+.18*abs(diffuse)+.10*face.z;
    vec3 fill=mix(vec3(1.,1.,1.),vec3(.74,.8,.93),night);
    float seam=min(min(uv.y,1.-uv.y)*.5,1.-uv.x);
    float thread=(1.-smoothstep(.003,.011,seam))*
        (1.-smoothstep(.005,.025,fwidth(uv.x)+fwidth(uv.y)));
    vec3 sheen=vec3(.04,.052,.07)*(.34+.66*abs(diffuse)+night*.38);
    result=vec4((cloth*bright*fill+sheen)*(1.-.16*thread),1.);
})";

struct FlagPass {
    GLuint program=0, vao=0, vbo=0, ebo=0;
    GLint matrix=-1, hoist=-1, dark=-1;
    bool attempted=false;
    std::unique_ptr<Cloth> cloth;

    void init(GLuint shader) {
        attempted=true;
        if (!shader) return;
        program=shader;
        matrix=glGetUniformLocation(program,"clip");
        hoist=glGetUniformLocation(program,"hoist");
        dark=glGetUniformLocation(program,"night");
        cloth=std::make_unique<Cloth>();
        glGenVertexArrays(1,&vao);
        glBindVertexArray(vao);
        glGenBuffers(1,&vbo);
        glBindBuffer(GL_ARRAY_BUFFER,vbo);
        glBufferData(GL_ARRAY_BUFFER,sizeof(cloth->verts),cloth->verts.data(),GL_DYNAMIC_DRAW);
        for (int i=0;i<3;++i) glEnableVertexAttribArray(i);
        glVertexAttribPointer(0,3,GL_FLOAT,GL_FALSE,sizeof(Vertex),nullptr);
        glVertexAttribPointer(1,3,GL_FLOAT,GL_FALSE,sizeof(Vertex),
                              reinterpret_cast<void*>(offsetof(Vertex,normal)));
        glVertexAttribPointer(2,2,GL_FLOAT,GL_FALSE,sizeof(Vertex),
                              reinterpret_cast<void*>(offsetof(Vertex,u)));
        glGenBuffers(1,&ebo);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,ebo);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,sizeof(cloth->triangles),cloth->triangles.data(),GL_STATIC_DRAW);
    }

    void draw(const Mount& m, const float* clip, double seconds, bool night) {
        cloth->update(m,seconds);
        glUseProgram(program);
        glUniform1f(dark,night ? 1.f : 0.f);
        glUniformMatrix4fv(matrix,1,GL_FALSE,clip);
        glUniform3f(hoist,m.hoist.x,m.hoist.y,m.hoist.z);
        glBindVertexArray(vao);
        glBindBuffer(GL_ARRAY_BUFFER,vbo);
        glBufferSubData(GL_ARRAY_BUFFER,0,sizeof(Vertex)*Cloth::fabric,cloth->verts.data());
        glDrawElements(GL_TRIANGLES,m.addPole ? cloth->triangles.size() : Cloth::indices,
                       GL_UNSIGNED_SHORT,nullptr);
    }

    void reset(bool lost) {
        if (!lost && program) {
            glDeleteBuffers(1,&vbo);
            glDeleteBuffers(1,&ebo);
            glDeleteVertexArrays(1,&vao);
            glDeleteProgram(program);
        }
        *this={};
    }
};
}
