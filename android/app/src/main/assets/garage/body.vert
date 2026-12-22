// Metres, +Y up, -Z forward. The same transform is used for the contact patch.
attribute vec3 position;
attribute vec3 normal;
attribute vec4 paint;
attribute vec4 finish;
uniform vec4 orbit;
uniform vec4 bounds;
// Each axle is (radius = centre height, centre z, cos(distance/r), sin(distance/r)).
uniform vec4 frontAxle;
uniform vec4 rearAxle;
uniform mediump float perspective;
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

// Forward travel is -Z. At the top of the wheel the tread moves forward,
// while at the contact patch its motion cancels the translation on the road.
vec2 roll(vec2 yz, vec2 cs) {
    return vec2(yz.x * cs.x + yz.y * cs.y, yz.y * cs.x - yz.x * cs.y);
}

void main() {
    vec3 local = position;
    vec3 n = normal;
    if (shadow > .5) {
        local *= bounds.xyz;
    } else if (finish.w > .25) {
        vec4 axle = position.z < 0. ? frontAxle : rearAxle;
        local.yz = axle.xy + roll(position.yz - axle.xy, axle.zw);
        n.yz = roll(normal.yz, axle.zw);
    }
    vec3 p = rotate((local - vec3(0., bounds.y, 0.)) / bounds.z);
    vPosition = p;
    vWorld = local / bounds.xyz;
    vNormal = rotate(n);
    vColor = paint;
    vFinish = finish;
    float w = 1. - p.z * perspective;
    gl_Position = vec4(p.xy * bounds.w, -p.z * .30, w);
}
