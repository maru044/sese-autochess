shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// One material per L1 partition plane. Directions and distances are in pavilion metres.
// The mesh has neither UV nor tangents; dH/ds is applied along the measured horizontal axis.
uniform vec3 tangent_m;
uniform vec3 origin_m;
uniform float opening_end;
uniform float span;
uniform vec3 original : source_color = vec3(0.95,0.95,0.94);
uniform vec3 ivory : source_color = vec3(1.0,0.943,0.877);
uniform float pitch_m = 0.058;
uniform float depth_m = 0.0064;
uniform float recess = 0.238;
uniform float response = 1.08;
uniform float broad_panel_gain = 0.94;
varying vec2 stone_m;
varying vec3 view_side;

float hash2(vec2 a) {
    vec3 p = fract(a.xyx * vec3(0.1031, 0.11369, 0.13787));
    p += dot(p, p.yzx + 19.19);
    return fract((p.x+p.y)*p.z);
}
float cloud(vec2 v) {
    vec2 cell = floor(v);
    vec2 f = fract(v);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1.,0.)),f.x),
               mix(hash2(cell+vec2(0.,1.)),hash2(cell+vec2(1.,1.)),f.x),f.y);
}
void vertex(){
    stone_m = vec2(dot(VERTEX-origin_m,tangent_m), VERTEX.y-4.);
    view_side = normalize((MODELVIEW_MATRIX * vec4(tangent_m,0.)).xyz);
}
void fragment(){
    // Keep C's original full bays on the pier and broad wall. The header joins
    // both at a crown with an integer number of full bays; no reset at the head.
    const float border = 0.017;
    const float opening_start = 0.5;
    const float opening_head = 2.495;
    float s = stone_m.x;
    float h = stone_m.y;
    float left = opening_start-border;
    float right = opening_end+border;
    float start = s < left ? border : (s < right ? left : right);
    float end = s < left ? left : (s < right ? right : span-border);
    float pitch = (end-start) / max(1.,round((end-start)/pitch_m));
    float u = (s-start) / pitch;
    // Only the perimeter and the actual cut-out have a flat arris. No cold
    // stripe, extra geometry or material across the soffit or the door reveals.
    float cutout = max(max(opening_start-s,s-opening_end),h-opening_head);
    float side = min(min(s,span-s),cutout);
    float panel = smoothstep(0.050,0.058,h);
    // dFdx on the continuous metre coordinate, not on a modulo, avoids a seam at each lip.
    float fh = max(fwidth(h),0.0001);
    float fs = max(fwidth(s),0.0001);
    float aa = (1.-smoothstep(0.17,0.50,fs/pitch));
    float flute = smoothstep(-fs*0.45,fs*0.45+0.003,side-border)*smoothstep(0.077-fh*0.5,0.082+fh*0.5,h);
    // Smooth asymmetric-radius profile: a rounded convex crown and a broad scooped valley.
    float t = TAU * u;
    float wave = cos(t);
    float slope = -PI * depth_m/pitch * sin(t) * (1.+0.63*wave);
    float valley = clamp(0.5-0.5*wave+0.10*(1.-wave*wave),0.,1.);
    float coarse = (cloud(stone_m*vec2(3.8,2.7))-0.5)*0.028;
    float grain = (cloud(stone_m*116.)-0.5)*0.052*(1.-smoothstep(0.003,0.012,max(fs,fh)));
    // Recess occlusion is achromatic and light-independent. The moving light lobe comes from NORMAL.
    float occlusion = 1. - flute*recess*mix(0.60,valley,aa);
    float foot = (1.-smoothstep(0.002,0.009+fh,abs(h-0.071)))*(1.-smoothstep(.005,.025,fh));
    // Shadowed alabaster: give the lip more diffuse return, not a line drawn in screen space.
    float crown = 0.5+0.5*wave;
    // Interior bounce from the opening, evaluated against the actual fluted normal.
    // Fixed in the pavilion, not camera space. No emissive component or extra light.
    vec3 facing = normalize(NORMAL - view_side*slope*aa*flute*panel);
    vec3 bounce = normalize((VIEW_MATRIX*vec4(1.,0.,-1.,0.)).xyz);
    float reflected = 1. + response * (0.266 + aa*flute*0.138*(crown-0.50))
        + 0.69*dot(facing-NORMAL,bounce);
    reflected *= mix(1.,broad_panel_gain,smoothstep(opening_start,opening_end,s));
    vec3 finish = ivory * vec3(1.215,1.085,1.) * reflected * (1.+coarse+grain) * occlusion * (1.-0.085*foot);
    ALBEDO = mix(original,finish,panel);
    ROUGHNESS = mix(.28,.72,panel);
    SPECULAR = mix(.5,.32,panel);
    NORMAL = facing;
}

