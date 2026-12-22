// Metres, +Y up, -Z forward. The same transform is used for the contact patch.
attribute vec3 position;
attribute vec3 normal;
attribute vec4 paint;
attribute vec4 finish;
// A zero override preserves the original body material. Only finish tag
// 32 is repaintable. Glass, decals, wheels, lamps and all trim keep their RGB.
uniform vec3 bodyColor;
uniform vec3 sideHinges; // half width, front Z, rear Z
uniform vec3 tailHinge; // signed half width, Y, Z
uniform vec4 doorOpening;
uniform float hatchOpening;
uniform vec4 orbit;
uniform vec4 bounds;
// Each axle is (radius = centre height, centre z, cos(distance/r), sin(distance/r)).
uniform vec4 frontAxle;
uniform vec4 rearAxle;
uniform mediump float perspective;
uniform mediump float shadow;
// A larger square supports the ground lights without changing vehicle scale.
uniform mediump float extent;
uniform vec3 lens;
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
    // Each face belongs to one rigid part. Keep the four material groups
    // intact, using the low bits below the wheel tags for moving panels.
    float part = finish.w < .25 ? mod(floor(finish.w*255.+.5), 16.) : 0.;
    if (part > .5 && (shadow < .5 || (shadow > 2.5 && shadow < 4.5))) {
        if (part > 4.5 && tailHinge.x > 0.) {
            float a = hatchOpening * .87;
            vec2 cs = vec2(cos(a),sin(a));
            local.yz = tailHinge.yz + roll(local.yz - tailHinge.yz,cs);
            n.yz = roll(n.yz,cs);
        } else {
            float side = mod(part,2.) > .5 ? -1. : 1.;
            float amount = part < 2.5 ? (side < 0. ? doorOpening.x : doorOpening.y)
                                       : (side < 0. ? doorOpening.z : doorOpening.w);
            vec2 pivot = vec2(side*sideHinges.x,part < 2.5 ? sideHinges.y : sideHinges.z);
            if (part > 4.5) {
                float leaf = part < 5.5 ? 1. : -1.;
                pivot = vec2(leaf * tailHinge.x,tailHinge.z);
                side = -leaf;
                amount = hatchOpening;
            }
            float a = side * amount * .88;
            vec2 cs = vec2(cos(a),sin(a));
            local.xz = pivot + roll(local.xz - pivot,cs);
            n.xz = roll(n.xz,cs);
        }
    }
    float radius = bounds.w / max(1.,extent);
    // Include the sun projection and clearance for open doors and hatch.
    vec2 span = bounds.xz + vec2(2.05,1.80);
    if (shadow > 2.5) {
        vNormal = vec3(0.);
        vColor = vFinish = vec4(0.);
        vPosition = local;
        vWorld = vec3(0.);
        if (shadow > 4.5) {
            vec2 clip = position.xz / 1.5;
            gl_Position = vec4(clip,0.,1.);
            vColor.xy = clip*.5+.5;
            vPosition.xy = .5 / span;
        } else {
            vec2 p = local.xz;
            if (shadow > 3.5) p += vec2(.35,.15)*local.y;
            gl_Position = vec4(p/span,local.y*.4-.75,1.);
        }
        return;
    } else if (shadow > 1.5) {
        // Lens glints face the viewer, but only on the visible end of
        // the vehicle. Their centres are measured in the mesh's own metres.
        vec3 p = rotate((lens - vec3(0.,bounds.y,0.)) / bounds.z);
        vec2 uv = position.xz / 1.5;
        float w = 1. - p.z*perspective;
        gl_Position = vec4((p.xy + uv * vec2(.60,.38))*radius, 0., w);
        vPosition = vec3(uv, 0.);
        vWorld = vec3(lens.x, sign(lens.z)*orbit.x*orbit.w, lens.z);
        // Suppress screen-space rear glints behind a swinging spare wheel.
        // The bulbs themselves still obey depth and their measured state.
        vNormal = vec3(tailHinge.x < 0. && lens.z > 0. ? hatchOpening : 0., 0., 0.);
        vColor = vFinish = vec4(0.);
        return;
    } else if (shadow > .5) {
        local *= bounds.xyz;
        if (extent > 1.) local.xz *= vec2(5.,4.5);
        else local.xz = position.xz * (span / 1.5);
    } else if (finish.w > .25) {
        vec4 axle = position.z < 0. ? frontAxle : rearAxle;
        local.yz = axle.xy + roll(position.yz - axle.xy, axle.zw);
        n.yz = roll(normal.yz, axle.zw);
    }
    vec3 p = rotate((local - vec3(0., bounds.y, 0.)) / bounds.z);
    vPosition = p;
    vWorld = local / bounds.xyz;
    vNormal = shadow > .5 ? vec3(.5+.5*local.xz/span,0.) : rotate(n);
    vColor = shadow > .5 ? vec4(p.xy*radius,0.,0.) : paint;
    if (shadow < .5 && finish.w > .12 && finish.w < .15 && dot(bodyColor,bodyColor) > 0.) {
        vColor.rgb = bodyColor;
    }
    vFinish = finish;
    if (part > .5) vFinish.w -= part / 255.;
    float w = 1. - p.z * perspective;
    // Keep the ground behind the mesh, even at grazing angles.
    gl_Position = vec4(p.xy * radius, shadow > .5 ? .99*w : -p.z*.30, w);
}
