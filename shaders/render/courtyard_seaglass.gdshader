shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec3 base_color : source_color = vec3(0.72, 0.89, 0.84);
uniform float frost_roughness : hint_range(0.05, 0.8) = 0.28;

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.4);
	vec3 col = mix(base_color, base_color * 1.12 + vec3(0.06), fresnel * 0.65);

	ALBEDO = col;
	ROUGHNESS = frost_roughness;
	SPECULAR = 0.55;
	BACKLIGHT = base_color * 0.48;
	EMISSION = base_color * (0.04 + 0.05 * (1.0 - fresnel));
	ALPHA = mix(0.84, 0.96, fresnel);
}
