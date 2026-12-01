shader_type spatial;
render_mode diffuse_burley;

uniform vec4 base_color : source_color = vec4(1.0);
uniform float surface_roughness = 0.58;
uniform int finish_type : hint_enum("Linen", "Teak", "Limestone") = 0;

varying vec3 material_position;
varying vec3 material_normal;

void vertex() {
	material_position = VERTEX;
	material_normal = NORMAL;
}

float filtered_wave(float phase) {
	// Suppress microdetail beyond a pixel so fibres stay stable while walking.
	return sin(phase) * (1.0 - smoothstep(0.7, 3.14, fwidth(phase)));
}

void fragment() {
	vec3 p = material_position;
	vec3 n = abs(normalize(material_normal));
	vec2 panel_uv = vec2(n.x > n.z ? p.z : p.x, p.y);
	if (n.y > max(n.x, n.z)) {
		panel_uv = p.xz;
	}

	float detail;
	if (finish_type == 0) {
		float warp = filtered_wave(panel_uv.x * 2240.0);
		float weft = filtered_wave(panel_uv.y * 2160.0);
		detail = 0.045 * warp * weft + 0.022 * (warp + weft);
	} else if (finish_type == 1) {
		float across = p.x + 0.021 * sin(5.0 * p.z + p.y);
		detail = 0.060 * filtered_wave(across * 148.0 + sin(p.y * 4.7 + p.z * 1.6));
		detail += 0.037 * filtered_wave(across * 59.0);
	} else {
		float bed = dot(p, vec3(7.1, 3.5, 8.7)) + 0.95 * sin(dot(p, vec3(3.2, -4.6, 2.9)));
		detail = 0.039 * sin(bed) + 0.018 * filtered_wave(dot(p, vec3(176.0, 133.0, -193.0)));
	}

	ALBEDO = base_color.rgb * (1.0 + detail);
	ROUGHNESS = clamp(surface_roughness + detail * 0.35, 0.0, 1.0);
}
