precision mediump float;
varying vec3 vNormal;
varying vec3 vPosition;
varying vec3 vWorld;
varying vec4 vColor;
varying vec4 vFinish;
uniform float shadow;
uniform float perspective;
#ifdef GL_FRAGMENT_PRECISION_HIGH
uniform highp vec4 orbit;
#endif
uniform float night;
// Left indicator, right indicator, brake, dipped headlights. Unset uniforms
// are zero, so the web preview and cars with no live sample keep their paint.
uniform vec4 vehicleLights;
uniform float lampsKnown;
uniform float lampLayout;
// Local metre scale for the printed roof. Zero disables it on other cars.
uniform vec3 roofScale;
uniform sampler2D roofMask;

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
    // The night pair has a narrower, longer throw between the low beams.
    // Use vehicle space so the centre follows the nose through a turn.
    float hi = night*dipped()*smoothstep(.15,.94,front)
        * (1.-smoothstep(2.1,7.8,front));
    float highAxis = .54/(1.+.38*front);
    beam += hi*(.35*exp(-1.16*sq((x-highAxis)/(.33+.24*front)))
        + .11*exp(-.74*sq(x/(.61+.28*front))));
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
    float amount = facing * max(.84*amber,base) * (1.+.14*night*front);
    vec3 tint = mix(vec3(1.,.075,.028),vec3(.69,.85,1.),front);
    tint = mix(tint,vec3(1.,.47,.03),amber);
    vec2 p = vPosition.xy;
    float d = dot(p,p);
    if (night < .5) {
        // Sunlight hides the long red reflection, but a small bright core
        // over each rear lens is still visible at navigation scale.
        float level = facing * (1.-front) * vehicleLights.z;
        float center = exp(-62.*sq(p.x)-120.*sq(p.y));
        float a = level*(.84*center+.28*exp(-23.*d))*(1.-smoothstep(.2,.6,d));
        return vec4(mix(tint,vec3(1.,.32,.19),center*.54*(1.-amber))*min(1.,a),min(1.,a));
    }
    float halo = .31*exp(-5.4*d) + .36*exp(-29.*d);
    float streak = .31*exp(-4.*sq(p.x)-450.*sq(p.y));
    float core = exp(-95.*d);
    float a = min(1.,amount*(halo+streak+core))*(1.-smoothstep(.63,1.,d));
    return vec4(mix(tint,vec3(1.),core*(.32+.68*front))*a,a);
}

// Material bytes are constant across each triangle.
bool matches(float metal, float rough) {
    return abs(vColor.a*255.-metal)<.5 && abs(vFinish.x*255.-rough)<.5;
}

// The shadow map is baked per model, in metres, with its own guard band.
// The first pass finds the lowest part of the car above each point on the
// ground. A second projection records the silhouette cast by a high sun.
uniform sampler2D footprint;

vec4 penumbra(vec2 uv, vec2 d, float bias) {
    return .28 * texture2D(footprint,uv,bias)
        + .18 * (texture2D(footprint,uv+d,bias) + texture2D(footprint,uv-d,bias)
        + texture2D(footprint,uv+vec2(d.x,-d.y),bias)
        + texture2D(footprint,uv+vec2(-d.x,d.y),bias));
}

vec4 bake() {
    vec2 uv = vColor.xy;
    vec2 unit = vPosition.xy;
    float tread = penumbra(uv,.012*unit,.6).r;
    float low = penumbra(uv,.042*unit,2.1).g;
    float ambient = penumbra(uv,.140*unit,3.85).b;
    float direct = penumbra(uv,.069*unit,2.9).a;
    vec2 edge = abs(uv-.5);
    float guard = 1.-smoothstep(.46,.498,max(edge.x,edge.y));
    return vec4(tread,low,ambient,direct)*guard;
}

float groundShadow() {
    vec4 s = texture2D(footprint,vNormal.xy);
    float ambient = min(.91, .39*s.b + .62*s.g);
    float light = (1.-.99*s.r) * (1.-ambient) * (1.-s.a*mix(.37,.07,night));
    // Preserve contact at close range but fade the outer penumbra before
    // the edges of the vehicle's transparent surface.
    vec2 screen = vColor.xy / max(.02,1.-vPosition.z*perspective);
    return (1.-light)*(1.-smoothstep(.88,.998,max(abs(screen.x),abs(screen.y))));
}

void main() {
    if (shadow > 4.5) {
        gl_FragColor = bake();
        return;
    }
    if (shadow > 2.5) {
        float h = max(0.,vPosition.y);
        gl_FragColor = vec4(1.-smoothstep(.002,.040,h),exp(-4.75*h),1.,1.);
        return;
    }
    if (shadow > 1.5) {
        gl_FragColor = glint() * (1. - smoothstep(.05,.4,vNormal.x));
        return;
    }
    if (shadow > .5) {
        float a = groundShadow();
        gl_FragColor = night > .5 ? roadLight(vWorld.xz,a) : vec4(vec3(.026,.034,.057)*a, a);
        return;
    }
    // Keep the horizon horizontal while the camera sweeps from the road
    // to the overhead navigation view. R is the reflected camera ray.
    vec3 N = normalize(vNormal);
    vec3 V = normalize(vec3(0.,0.,1.)-vPosition*perspective);
    vec3 R = reflect(-V,N);
    float spec = vColor.a;
    float gloss = 1.-vFinish.x;
    float ao = vFinish.z;
    vec3 base = vColor.rgb * vColor.rgb;
    // Finish byte 16 marks a pane with a real cabin behind it. The
    // far-side windows are seen from inside, so use two-sided Fresnel.
    bool pane = abs(vFinish.w*255.-16.) < .5;
    float incidence = dot(N,V);
    float f = pow(1.-clamp(pane ? abs(incidence) : incidence,0.,1.),4.);
    float opacity = 1.;
    #ifdef GL_FRAGMENT_PRECISION_HIGH
        vec2 up = orbit.wz;
    #else
        vec2 up = vec2(.866,.5);
    #endif
    float rise = dot(N.yz,up);
    float skyY = dot(R.yz,up);
    float height = vWorld.y;
    float day = 1.-night;
    vec3 key = normalize(vec3(-.72,.92,.68));
    vec3 rim = normalize(vec3(.95,.58,-.58));
    float light = .12+.17*max(0.,rise)+.65*max(dot(N,key),0.)+.21*max(dot(N,rim),0.);
    light *= mix(.64,1.,day);
    float soft = .014+.20*vFinish.x;
    float roof = 1.-smoothstep(.06,.17+soft,abs(R.x+.28*R.z+.27*vPosition.x-.37));
    float horizon = smoothstep(-.02-soft,.03+soft,skyY);
    vec3 sky = mix(vec3(.89,.97,1.),vec3(.09,.21,.41),smoothstep(.02,.85,skyY));
    vec3 ground = mix(vec3(.016,.022,.035),vec3(.085,.108,.16),smoothstep(-.9,0.,skyY));
    vec3 env = mix(ground,sky,horizon);
    float canopy = .25+.75*smoothstep(-.05,.60,skyY);
    float panel = 1.-smoothstep(.07,.22+soft,abs(R.z+.24+.18*R.x+.14*vPosition.z));
    float breakLine = 1.-smoothstep(.015,.07+soft,abs(skyY-.22+.09*R.x));
    float longStrip = 1.-smoothstep(.012,.036+soft,abs(R.x+.40*R.z+.19*vPosition.x+.58));
    env += vec3(.79,.90,1.)*gloss*(1.34*roof*canopy + 2.1*longStrip + .73*breakLine);
    env += vec3(1.,.91,.83)*panel*1.35*gloss*smoothstep(.12,.72,abs(R.x));
    env *= mix(.43,1.,day);
    float k = mix(160.,14000.,gloss*gloss);
    vec3 sun = vec3(1.,.94,.85)*lobe(dot(R,key),k)*3.2+
               vec3(.7,.82,1.)*lobe(dot(R,rim),k*.55)*2.;
    vec3 color;
    bool coat = vFinish.w > .12 && vFinish.w < .13;
    bool tinted = matches(166.,33.);
    bool glass = pane || tinted || matches(123.,35.) || matches(114.,39.) || matches(136.,34.);
    if (coat) {
        // A broad reflected light source with a crisp lower edge picks
        // out the shoulder line and wraps around the wheel arches.
        float side = smoothstep(.60,.84,abs(vWorld.x)) * (1.-smoothstep(.34,.80,abs(rise)));
        float shoulder = height-1.048+.53*rise+.035*R.x+
            .054*sq(vWorld.z)-.075*up.y;
        float band = smoothstep(-.008,.006,shoulder)*(1.-smoothstep(.055,.25,shoulder));
        float low = exp(-190.*sq(shoulder+.51));
        float bar = smoothstep(.074,.086,shoulder)*(1.-smoothstep(.097,.154,shoulder));
        float edge = exp(-2180.*sq(shoulder-.027));
        float shine = side*(.67*band+.32*edge+.26*low+.42*bar);
        float flake = .10+.704*light+.087*max(0.,rise)+.52*shine;
        // A second, distant softbox grazes the curved roof and bonnet.
        float arc = R.x+.21*R.y+.35*vPosition.x+.37;
        float sweep = smoothstep(.40,.81,rise) * exp(-31.*sq(arc));
        float lip = exp(-430.*sq(arc+.10))*smoothstep(.52,.96,rise);
        // A cooler highlight on blue pearl finishes.
        float pearl = smoothstep(.1,.45,vColor.b-vColor.r);
        base.g *= 1.+.24*pearl;
        color = base*flake*mix(.79,1.,day);
        color += (vec3(.035)+base*.14+f*.42)*env;
        color += (.07+.12*spec)*sun;
        color += vec3(.71,.87,1.)*(sweep*.092+lip*.074)*mix(.44,1.,day);
        color += (.15+base*.27)*vec3(.84,.95,1.)*shine*mix(.46,1.,day);
        if (roofScale.y > 0.) {
            // Centre of the LC76 roof, after the mesh origin moves back by
            // half the vehicle length. Project onto both skin and pressed ribs.
            vec3 local = vWorld * roofScale;
            vec2 uv = (local.xz - vec2(0.,.706)) / vec2(1.408,.704) + .5;
            float coverage = texture2D(roofMask,uv).a * step(1.90,local.y);
            // Use the unlit finish so a passing reflection never flips ink.
            float pale = step(.34,dot(base,vec3(.2126,.7152,.0722)));
            vec3 ivory = vec3(1.,.976,.91)*(.49+.55*light+.10*day);
            vec3 ink = mix(ivory,vec3(.006,.009,.014)*(.54+light),pale);
            color = mix(color,ink,coverage);
        }
    } else if (glass) {
        // Preserve the cabin visible through the tinted glass. The
        // reflected sky takes over at grazing angles.
        float tint = tinted ? .54 : .87;
        float top = smoothstep(1.21,1.88,height);
        float visor = .30+.76*top;
        float transmittance = clamp(vColor.b*4.-.39,.24,1.);
        if (pane) {
            float density = (tinted ? .70 : .48) + .11*night;
            opacity = mix(density,.975,sqrt(f));
            tint *= .68;
        }
        color = base*tint*visor*mix(.46,1.,day);
        float horizonLine = height-1.52+.19*skyY+.035*R.x-.072*sq(vPosition.x);
        float skyBand = smoothstep(-.032,.04,horizonLine);
        // Reflections remain on the surface as the cabin shows through.
        color += (env*(.011+.106*f)*visor+sun*.027)/opacity;
        color += vec3(.016,.021,.027)*skyBand*transmittance*mix(.24,1.,day);
    } else if (matches(4.,194.)) {
        // Matte rubber keeps just a broad rim light, deepening towards
        // the contact patch. It has no painted clearcoat reflection.
        float bevel = exp(-18.*sq(rise-.27));
        color = base*(.20+.84*light)+vec3(.021,.026,.032)*f;
        color += vec3(.009,.011,.014)*bevel*mix(.6,1.,day);
    } else if (spec > .60 && vColor.b > .30 && vFinish.y < .01) {
        // Brushed metal and machined faces on the wheels and brightwork.
        color = base*(.07+.45*light)+(.15+base*.60)*env+sun*.24;
        float rimEdge = exp(-66.*sq(skyY+.39+.27*R.x));
        float polished = exp(-39.*sq(R.x-.13*R.z-.26*vPosition.x));
        color += base*(rimEdge*.65+polished*.47)*mix(.53,1.,day);
    } else {
        vec3 fresnel = mix(vec3(.021),base*.58+vec3(.034),spec);
        color = base*(light+.12)*(1.-spec*.40);
        color += env * (fresnel + f*.24) * (.28+gloss*.72);
        color += (.038+spec*.18)*gloss*sun;
    }
    color *= ao*mix(.49,1.,smoothstep(.01,.80,height));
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
        bool brake = rear && !amber;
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
    gl_FragColor = vec4(sqrt(max(color,vec3(0.)))*opacity,opacity);
}
