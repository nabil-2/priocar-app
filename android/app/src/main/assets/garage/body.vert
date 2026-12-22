// Metres, +Y up, -Z forward. The same transform is used for the contact patch.
attribute vec3 position;
attribute vec3 normal;
attribute vec4 paint;
attribute vec4 finish;
uniform vec4 orbit;
uniform vec4 bounds;
uniform mediump float shadow;
varying mediump vec3 vNormal;
varying mediump vec3 vPosition;
varying mediump vec3 vWorld;
varying mediump vec4 vColor;
varying mediump vec4 vFinish;

vec3 rotate(vec3 p) {
    vec2 side = vec2(p.x*orbit.x - p.z*orbit.y, p.x*orbit.y + p.z*orbit.x);
    return vec3(side.x, p.y*orbit.w - side.y*orbit.z, p.y*orbit.z + side.y*orbit.w);
}

void main() {
    vec3 local = position;
    if (shadow > .5) local *= bounds.xyz;
    vec3 p = rotate((local - vec3(0., bounds.y, 0.)) / bounds.z);
    vPosition = p;
    vWorld = local / bounds.xyz;
    vNormal = rotate(normal);
    vColor = paint;
    vFinish = finish;
    float w = 1. - p.z * .215;
    gl_Position = vec4(p.xy * bounds.w, -p.z * .50, w);
}
