shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec4 tint_color : source_color = vec4(1.0, 0.91, 0.96, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.97, 1.0, 1.0);
uniform float center_alpha : hint_range(0.05, 0.95) = 0.24;
uniform float rim_alpha : hint_range(0.1, 1.0) = 0.86;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.4;
uniform float inner_glow : hint_range(0.0, 1.5) = 0.22;
uniform float roughness_val : hint_range(0.01, 0.4) = 0.05;

// Soft-aim curve uniforms: bend_xy.x = lateral bend (+X), bend_xy.y = vertical bend (+Y) in radians
uniform vec2 bend_xy = vec2(0.0, 0.0);
uniform float length_scale : hint_range(0.80, 1.15) = 1.0;
uniform float shaft_length = 0.185;

void vertex() {
	float z = VERTEX.z;
	if (z > 0.0) {
		float z_scaled = z * length_scale;
		float t = clamp(z / max(shaft_length, 0.01), 0.0, 1.0);
		float w = pow(t, 1.6);
		// Smooth transverse arc displacement along local X and Y while preserving approximate arc length
		float ax = bend_xy.x * w;
		float ay = bend_xy.y * w;
		float dx = sin(ax) * z_scaled * 0.55;
		float dy = sin(ay) * z_scaled * 0.55;
		float foreshorten = 1.0 - 0.18 * clamp(ax * ax + ay * ay, 0.0, 0.8);
		VERTEX.x += dx;
		VERTEX.y += dy;
		VERTEX.z = z_scaled * foreshorten;

		// Rotate NORMAL by local tangent slope so Fresnel crystal highlights track the curved surface
		float dwdz = 1.6 * pow(max(t, 0.001), 0.6) * 0.55;
		float sx = bend_xy.x * dwdz;
		float sy = bend_xy.y * dwdz;
		mat3 rot_y = mat3(
			vec3(cos(sx), 0.0, sin(sx)),
			vec3(0.0, 1.0, 0.0),
			vec3(-sin(sx), 0.0, cos(sx))
		);
		mat3 rot_x = mat3(
			vec3(1.0, 0.0, 0.0),
			vec3(0.0, cos(sy), -sin(sy)),
			vec3(0.0, sin(sy), cos(sy))
		);
		NORMAL = normalize(rot_y * (rot_x * NORMAL));
	}
}

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);
	ALBEDO = mix(tint_color.rgb, rim_color.rgb, fresnel * 0.75);
	ROUGHNESS = roughness_val;
	METALLIC = 0.02;
	SPECULAR = 0.95;
	EMISSION = mix(tint_color.rgb, rim_color.rgb, fresnel) * (inner_glow + fresnel * 0.38);
	ALPHA = clamp(mix(center_alpha, rim_alpha, fresnel), 0.12, 0.94);
}
