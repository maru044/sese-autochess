shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 tint : source_color = vec4(0.66, 0.57, 1.0, 1.0);
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;
instance uniform bool directional = false;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float mask;
	float core;
	if (directional) {
		float x = abs(p.x);
		float length_fade = smoothstep(0.01, 0.17, UV.y) * (1.0 - smoothstep(0.83, 1.0, UV.y));
		float line = 1.0 - smoothstep(0.25, 0.97, x);
		float sweep = 1.0 - smoothstep(0.0, 0.51, abs(UV.y - progress));
		core = (1.0 - smoothstep(0.04, 0.20, x)) * (0.24 + sweep * 0.76);
		mask = (line * 0.38 + core * 0.62) * length_fade;
	} else {
		float r = length(p);
		float a = atan(p.y, p.x) + TIME * 0.40;
		float rim = 1.0 - smoothstep(0.013, 0.037, abs(r - 0.93));
		float ticks = smoothstep(0.36, 0.77, cos(a * 12.0));
		float inner = 1.0 - smoothstep(0.012, 0.032, abs(r - 0.79));
		float wave = 1.0 - smoothstep(0.016, 0.07, abs(r - mix(0.19, 0.90, progress)));
		float field = (1.0 - smoothstep(0.7, 0.94, r)) * 0.09;
		core = rim * 0.76 + ticks * inner * 0.71;
		mask = max(core, wave * 0.5) + field;
	}
	float fade = smoothstep(0.0, 0.08, progress) * (1.0 - smoothstep(0.60, 1.0, progress));
	ALBEDO = mix(tint.rgb, vec3(1.0), core * 0.43) * 1.35;
	ALPHA = clamp(mask, 0.0, 1.0) * fade * tint.a;
}
