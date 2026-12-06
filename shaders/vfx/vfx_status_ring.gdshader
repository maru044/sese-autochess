shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 tint : source_color = vec4(1.0, 0.79, 0.35, 1.0);
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;
instance uniform bool persistent = false;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x) + TIME * 0.95;
	float bars = smoothstep(0.44, 0.72, cos(a * 8.0));
	float glyph = 1.0 - smoothstep(0.04, 0.17, abs(r - (0.69 + 0.08 * cos(a * 8.0))));
	float outer = 1.0 - smoothstep(0.013, 0.036, abs(r - 0.91));
	float inner = 1.0 - smoothstep(0.009, 0.026, abs(r - 0.56));
	float halo = (1.0 - smoothstep(0.04, 0.12, abs(r - 0.77))) * 0.17;
	float mask = max(outer * 0.74, max(bars * glyph, inner * 0.36)) + halo;
	float fade = persistent ? (0.70 + 0.20 * sin(TIME * 3.4)) : smoothstep(0.0, 0.095, progress) * (1.0 - smoothstep(0.56, 1.0, progress));
	ALBEDO = mix(tint.rgb, vec3(1.0), outer * 0.38) * 1.16;
	ALPHA = mask * fade * tint.a;
}
