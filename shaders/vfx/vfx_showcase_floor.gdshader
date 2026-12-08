shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 ink : source_color = vec4(0.24,0.016,0.46,1.0);
instance uniform vec4 bright : source_color = vec4(0.77,0.32,1.0,1.0);
instance uniform vec4 state = vec4(0.0,1.0,0.0,0.0); // progress, opacity, impact, kind

float h(vec2 p) { return fract(sin(dot(p,vec2(152.3,31.9)))*14215.2); }

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float t = state.x;
	float reveal = state.y;
	float pulse = state.z;
	float edge = max(abs(q.x),abs(q.y));
	float r = length(q);
	float turn = atan(q.y,q.x);
	float alpha = 0.0;
	vec3 shade = ink.rgb;
	if (state.w < 0.5) {
		float weave = pow(0.5+0.5*cos(q.x*8.0+q.y*9.0+t*10.0),12.0);
		float falloff = max(0.0,1.0-edge);
		float tess = pow(0.5+0.5*cos(turn*6.0+r*14.0-t*5.0),5.0);
		shade = mix(ink.rgb,bright.rgb,0.22*weave+0.28*tess*pulse);
		alpha = (0.135 + 0.023*weave + pulse*0.23*tess) * (0.75+0.25*falloff);
	} else if (state.w < 1.5) {
		float key = 1.0-smoothstep(0.25,0.53,abs(q.y));
		float caps = smoothstep(0.03,0.13,1.0-abs(q.x));
		shade = mix(ink.rgb,bright.rgb,key*(0.49+pulse*0.33));
		alpha = (0.94*key+0.52*(1.0-key)) * caps;
	} else {
		float front = mix(0.11,0.92,min(t*1.4,1.0));
		float ring = 1.0-smoothstep(0.013,0.077,abs(r-front));
		float facets = 0.52 + 0.48*pow(abs(cos(4.0*turn + 0.22)),3.0);
		float rays = pow(abs(cos(4.0*turn+0.2)),11.0) * (1.0-smoothstep(0.13,0.94,r));
		float shear = h(floor(vec2(q.x*18.0,q.y*20.0)+floor(t*5.0)));
		float dissolve = smoothstep(t*0.8,min(0.99,t*0.8+0.15),shear*0.69+0.32);
		alpha = (ring*0.7*facets+rays*0.47*(1.0-t)) * reveal * dissolve * (1.0-smoothstep(0.93,1.0,r));
		shade = mix(ink.rgb,bright.rgb,mix(0.42,0.86,ring));
	}
	ALBEDO = shade;
	ALPHA = clamp(alpha*reveal,0.0,1.0);
}

