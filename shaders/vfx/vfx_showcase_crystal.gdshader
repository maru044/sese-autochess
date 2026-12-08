shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 ink : source_color = vec4(0.57,0.24,0.038,1.0);
instance uniform vec4 bright : source_color = vec4(1.0,0.76,0.30,1.0);
instance uniform vec4 state = vec4(0.0,1.0,0.0,0.0); // time, alpha, rise, mode
instance uniform vec4 strike = vec4(0.0); // normal in world, intensity
varying vec3 world_normal;

void vertex() {
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float h(vec2 p) { return fract(sin(dot(p,vec2(152.3,31.9)))*14215.2); }
void fragment() {
	vec2 q = UV;
	float t = state.x;
	float far_edge = min(min(q.x,1.0-q.x),min(q.y,1.0-q.y));
	float border = 1.0-smoothstep(0.022,0.064,far_edge);
	float fresnel = pow(clamp(1.0-abs(dot(normalize(NORMAL),normalize(VIEW))),0.0,1.0),3.1);
	float receive = pow(max(0.0,dot(normalize(world_normal),strike.xyz)),5.0)*strike.w;
	float scan = 1.0-smoothstep(0.012,0.072,abs(q.y-(1.06-receive)));
	float seam = 1.0-smoothstep(0.005,0.016,abs(q.x*0.92+q.y*0.62-0.48));
	float grain = h(floor((q + vec2(q.y*0.18,0.0))*vec2(34.0,26.0)));
	float exposure = smoothstep(0.015,0.19,q.y + state.z*1.27 - 0.32);
	float dissolve = smoothstep(0.0,0.19,state.y-grain*0.14);
	if (state.w < 0.5) {
		ALBEDO = mix(ink.rgb,bright.rgb,clamp(border*0.82+fresnel*0.26+seam*0.18+receive*0.8,0.0,1.0)) * (0.94+receive*0.40);
		ALPHA = (0.14 + border*0.72 + fresnel*0.12 + seam*0.18 + scan*receive*0.28) * exposure * dissolve;
	} else {
		float inner = smoothstep(0.06,0.82,q.y)*(1.0-smoothstep(0.21,0.47,abs(q.x-0.5)));
		ALBEDO = mix(ink.rgb,bright.rgb,max(inner, border*0.50)) * (0.94+inner*0.37);
		ALPHA = clamp(state.y,0.0,1.0) * smoothstep(0.10,0.24,state.y+grain*0.17);
	}
}

