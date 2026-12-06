shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

instance uniform vec4 tint : source_color = vec4(0.44, 0.80, 1.0, 1.0);
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = (1.0 - facing) * (1.0 - facing);
	float band = 1.0 - smoothstep(0.025, 0.10, abs(UV.y - mix(0.82, 0.06, progress)));
	float sheen = max(0.0, cos(UV.x * 75.398 + sin(UV.y * 19.0) * 0.55));
	float frost = smoothstep(0.83, 1.0, sheen) * fresnel;
	float fade = smoothstep(0.0, 0.10, progress) * (1.0 - smoothstep(0.47, 1.0, progress));
	ALBEDO = mix(tint.rgb, vec3(0.86, 0.99, 1.0), fresnel * 0.74 + band * 0.18);
	ALPHA = (0.07 + fresnel * 0.60 + frost * 0.13 + band * 0.14) * fade * tint.a;
}
