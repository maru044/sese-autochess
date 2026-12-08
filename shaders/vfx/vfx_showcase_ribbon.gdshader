shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 ink : source_color = vec4(1.0,0.22,0.04,1.0);
instance uniform vec4 bright : source_color = vec4(1.0,0.94,0.63,1.0);
instance uniform vec4 state = vec4(0.0,0.45,1.0,0.0); // head, trail length, opacity, material mode

float n(vec2 q) {
	return fract(sin(dot(q,vec2(127.1,311.7))) * 43758.5453);
}
void fragment() {
	float len = max(state.y,0.001);
	float lag = (state.x-UV.x)/len;
	float dist = abs(UV.y * 2.0-1.0);
	float heat = max(0.0,1.0-lag);
	float alive = step(0.0,lag) * (1.0-smoothstep(0.78,1.0,lag));
	float width = 0.15 + 0.64*pow(heat,0.66);
	float offset = state.w > 0.5 ? sin(UV.x*22.0 + state.x*5.0)*0.11 : 0.0;
	float halo = 1.0-smoothstep(width*0.62,width,abs((UV.y*2.0-1.0)+offset));
	float core = 1.0-smoothstep(width*0.12,width*0.31,dist);
	float grains = n(floor(vec2(UV.x*85.0,UV.y*5.0)) + floor(state.x*7.0));
	float erase = smoothstep(0.16,0.80,heat+grains*0.24);
	vec3 shade = mix(ink.rgb,bright.rgb,core*(0.25 + heat*0.75));
	ALBEDO = shade * (1.0+core*heat*0.42);
	ALPHA = alive * max(halo*0.68,core*0.99) * erase * state.z;
}

