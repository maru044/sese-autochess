shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 tint : source_color = vec4(0.35, 1.0, 0.68, 1.0);
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float height = 1.0 - UV.y;
	float center = mix(0.08, 0.91, progress);
	float band = 1.0 - smoothstep(0.024, 0.23, abs(height - center));
	float edge = 1.0 - smoothstep(0.01, 0.037, abs(height - center - 0.07));
	float streams = 0.68 + 0.32 * cos(UV.x * 62.832 - height * 4.8 + TIME * 1.6);
	float cap = smoothstep(0.0, 0.085, height) * (1.0 - smoothstep(0.89, 1.0, height));
	float fade = smoothstep(0.0, 0.09, progress) * (1.0 - smoothstep(0.64, 1.0, progress));
	ALBEDO = mix(tint.rgb, vec3(0.80, 1.0, 0.92), edge * 0.67) * 1.26;
	ALPHA = (band * streams * 0.53 + edge * 0.47) * cap * fade * tint.a;
}
