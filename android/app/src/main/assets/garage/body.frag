precision mediump float;
varying vec3 vNormal;
varying vec3 vPosition;
varying vec3 vWorld;
varying vec4 vColor;
varying vec4 vFinish;
uniform float shadow;
uniform float perspective;
uniform float night;
// Left indicator, right indicator, brake, dipped headlights. Unset uniforms
// are zero, so the web preview and cars with no live sample keep their paint.
uniform vec4 vehicleLights;
uniform float lampsKnown;
uniform float lampLayout;

float sq(float x) { return x*x; }
float lobe(float v, float k) { return 1. / (1. + k*sq(1.-clamp(v,0.,1.))); }

// Shared by the lamp surfaces, soft lens bloom and the projected pavement.
// With live data an explicit zero always wins over the night preview.
float dipped() {
    return max(vehicleLights.w, night*(1.-lampsKnown));
}

float indicator() { return vWorld.x < 0. ? vehicleLights.x : vehicleLights.y; }

vec4 roadLight(vec2 p, float shade) {
    float x = abs(p.x);
    float front = max(0.,-p.y-.78);
    float back = max(0.,p.y-.82);
    float side = max(0.,x-.56);
    // Offset twin projectors. Their sharp inner pools merge into a broad,
    // softer wash as the angled cones spread away from the bumper.
    float spread = .25 + .54*front;
    float axis = .65 + .16*front;
    float u = (x-axis)/spread;
    float pool = exp(-2.45*sq(u)) * exp(-.95*sq(front-.65));
    float cone = exp(-.56*sq(u)) * (1.-smoothstep(.15,4.7,front));
    float wash = exp(-.25*sq(x)) * exp(-.9*sq(front-.7));
    float beam = dipped()*(smoothstep(.01,.32,front)*(.39*cone+.72*pool)
        + .18*wash*smoothstep(-.25,.25,-p.y-.78));
    // Two faint elongated reflections below and behind the tail lenses.
    float brake = vehicleLights.z;
    float tail = (.29*dipped()+.56*brake)*smoothstep(.01,.18,back) *
        exp(-2.*sq((x-.65)/(.32+.80*back))-2.3*sq(back-.16));
    float flash = .52*indicator()*smoothstep(.0,.48,side+.35*(front+back)) *
        exp(-1.85*sq((x-.91)/.75)-2.5*sq((abs(p.y)-.99)/.81));
    // Premultiplied alpha lets the SDK road markings show through the pools.
    vec3 rgb = vec3(.82,.92,1.)*beam + vec3(1.,.18,.105)*tail + vec3(1.,.46,.025)*flash;
    float peak = max(rgb.r,max(rgb.g,rgb.b));
    vec2 uv = vColor.xy / max(.02,1.-vPosition.z*perspective);
    float fade = 1.-smoothstep(.59,1.,length(uv));
    float a = (1.-exp(-peak*1.25))*fade;
    return vec4(rgb * (a/max(.001,peak)), a + shade*(1.-a));
}

vec4 glint() {
    float front = 1.-step(0.,vWorld.z);
    float facing = smoothstep(.02,.84,vWorld.y);
    float amber = indicator();
    float base = mix(.29*dipped()+.65*vehicleLights.z, dipped(), front);
    float amount = facing * max(.84*amber,base);
    vec3 tint = mix(vec3(1.,.075,.028),vec3(.69,.85,1.),front);
    tint = mix(tint,vec3(1.,.47,.03),amber);
    vec2 p = vPosition.xy;
    float d = dot(p,p);
    float halo = .31*exp(-5.4*d) + .36*exp(-29.*d);
    float streak = .31*exp(-4.*sq(p.x)-450.*sq(p.y));
    float core = exp(-95.*d);
    float a = min(1.,amount*(halo+streak+core))*(1.-smoothstep(.63,1.,d));
    return vec4(mix(tint,vec3(1.),core*(.32+.68*front))*a,a);
}

void main() {
    if (shadow > 1.5) {
        gl_FragColor = glint();
        return;
    }
    if (shadow > .5) {
        // Rounded underbody, a softer penumbra, and the short contact
        // shadows of the tyres. Fade before the edge of the floor quad.
        vec2 d = abs(vWorld.xz);
        float contact = length(max((d - vec2(.53,.60)) * vec2(.97,.8), vec2(0.)));
        vec2 offset = abs(vWorld.xz - vec2(.075,.028));
        float falloff = length(max((offset - vec2(.38,.54))*vec2(.80,1.), vec2(0.)));
        float tread = length((d - vec2(.76,.555)) * vec2(.61,1.));
        float a = .43*(1.-smoothstep(.07,.68,falloff)) + .38*(1.-smoothstep(.08,.38,contact));
        a += (.98-a)*(1.-smoothstep(.034,.17,tread));
        gl_FragColor = night > .5 ? roadLight(vWorld.xz,a) : vec4(vec3(.026,.034,.057)*a, a);
        return;
    }
    vec3 N = normalize(vNormal);
    vec3 V = normalize(vec3(0.,0.,1.)-vPosition*perspective);
    vec3 R = reflect(-V,N);
    vec3 key = normalize(vec3(-.72,.92,.68));
    vec3 rim = normalize(vec3(.95,.58,-.58));
    float spec = vColor.a;
    float gloss = 1.-vFinish.x;
    float ao = vFinish.z;
    vec3 base = vColor.rgb * vColor.rgb;
    float f = pow(1.-clamp(dot(N,V),0.,1.),4.);
    float altitude = clamp(R.y*.65 + .52,0.,1.);
    vec3 sky = mix(vec3(.88,.96,1.),vec3(.15,.35,.72),altitude)*mix(1.,.51,night);
    vec3 ground = mix(vec3(.16,.18,.23),vec3(.018,.026,.046),night);
    vec3 env = mix(ground,sky,smoothstep(-.28,.05,R.y));
    // Broad softboxes broken by a dark horizon and thin strips along the flanks.
    float soft = .025 + .21*vFinish.x;
    float strip = 1.-smoothstep(.037,.037+soft,abs(R.y-.28-.16*R.x));
    float roof = 1.-smoothstep(.11,.11+soft,abs(R.x+.42*R.z-.19));
    float panel = 1.-smoothstep(.06,.06+soft,abs(R.z+.36+.13*R.x));
    env += vec3(.79,.90,1.)*(strip*.86 + roof*.93*smoothstep(.35,.8,R.y))*gloss;
    env += vec3(1.,.84,.69)*panel*.77*smoothstep(.10,.72,abs(R.x))*gloss;
    // Long light panels pick out curved bodywork and the edges of the glass.
    float belt = 1.-smoothstep(.022,.022+soft,abs(R.y+.31-.19*R.x+.1*R.z));
    float bounce = 1.-smoothstep(.08,.08+soft,abs(R.x-.37*R.z+.64));
    env += gloss*gloss*(vec3(.58,.68,1.)*belt*2.+vec3(.75,.86,1.)*bounce*1.65);
    vec3 fill = normalize(vec3(-.84,.22,-.41));
    float light = mix(.26,.17,night)+.12*N.y+.72*max(dot(N,key),0.)+.23*max(dot(N,rim),0.);
    light += .12*max(dot(N,fill),0.);
    vec3 color = base*(light + .065)*(1.-spec*.40);
    vec3 fresnel = mix(vec3(.032),base*.58+vec3(.051),spec);
    color += env * (fresnel + f*.29) * (.28+gloss*.72);
    float k = mix(160.,14000.,gloss*gloss);
    color += (.038+spec*.18)*gloss*(vec3(1.,.94,.85)*lobe(dot(R,key),k)*3.2+
        vec3(.7,.82,1.)*lobe(dot(R,rim),k*.55)*2.);
    color *= ao*mix(.68,1.,smoothstep(.01,.83,vWorld.y));
    color += base*vFinish.y*mix(.48,.16,night);
    // Only the emissive lens materials participate. Keep the paint, wheels,
    // reflectors and decorative red badges untouched. The LC has separate
    // amber bulbs. Other models share an outer section of their LED clusters.
    if (vFinish.y > .2 && (dipped() > .0 || any(greaterThan(vehicleLights, vec4(.0))))) {
        float side = abs(vWorld.x);
        bool lc = lampLayout > .5 && lampLayout < 1.5;
        bool led = vFinish.y > .6 && vColor.b > .9;
        bool amber = vColor.g > .3 && vColor.b < .2;
        bool rear = vWorld.z > .55 && vColor.g < .2 && vWorld.y > .8;
        bool brake = rear && (vFinish.y > .6 || lampLayout > .5 || vWorld.y > 1.5);
        bool head = led && vWorld.z < -.55;
        float turn = vWorld.x < 0. ? vehicleLights.x : vehicleLights.y;
        bool combined = !lc && side > .59 && (led || (brake && vWorld.y < 1.45));
        if (head) color += dipped() * vec3(1.7, 2., 2.45);
        if (rear && night > .5) color += dipped() * vec3(.67,.009,.004);
        if (brake) color = mix(color, vec3(3.,.044,.017) + .22*color, vehicleLights.z);
        if (amber || combined) color = mix(color, vec3(3.2,.43,.012) + .08*color, turn);
    }
    // Soft shoulder on highlights instead of clipping the hue to white.
    color = min(color,vec3(.74)) + .26*(1.-exp(-max(color-.74,vec3(0.))*3.84));
    gl_FragColor = vec4(sqrt(max(color,vec3(0.))),1.);
}
