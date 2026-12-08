shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 ink : source_color = vec4(0.24,0.12,0.45,1.0);
instance uniform vec4 bright : source_color = vec4(0.8,0.94,1.0,1.0);
instance uniform vec4 state = vec4(0.0,1.0,1.0,0.0); // age, opacity, section reveal, motion
float hash2(vec2 v) { return fract(sin(dot(v,vec2(127.1,311.7)))*43758.5453); }
void fragment() {
	float x = UV.x;
	float y = abs(UV.y*2.0-1.0);
	float age = state.x;
	float profile = 1.0-smoothstep(0.67,1.0,y);
	float key = 1.0-smoothstep(0.14,0.60,y);
	float branch = smoothstep(0.65,0.91,sin(x*39.0+y*6.0-age*7.0));
	float band = 1.0-smoothstep(0.045,0.21,abs(x-age));
	float grain = hash2(floor(vec2(x*64.0,UV.y*5.0)+vec2(floor(age*5.0),0.0)));
	float trimmed = smoothstep(0.0,0.10,x) * smoothstep(0.0,0.15,1.0-x);
	float reveal = 1.0-smoothstep(state.z,max(0.015,state.z+0.09),x);
	float erode = smoothstep(0.0,0.14,1.0-age + 0.20*grain - 0.19);
	float energy = clamp(key*0.67 + band*0.42 + branch*0.14,0.0,1.0);
	ALBEDO = mix(ink.rgb,bright.rgb,energy)*(1.0+band*0.26);
	ALPHA = profile * (0.47+0.53*key) * mix(1.0,trimmed,clamp(state.w,0.0,1.0)) * reveal * state.y * erode;
}

