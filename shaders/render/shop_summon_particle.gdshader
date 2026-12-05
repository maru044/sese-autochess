shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * scale.x, INV_VIEW_MATRIX[1] * scale.y,
		INV_VIEW_MATRIX[2] * scale.z, MODEL_MATRIX[3]);
}

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	float halo = (1.0 - smoothstep(0.0, 1.0, radius)) * 0.45;
	float core = 1.0 - smoothstep(0.05, 0.43, radius);
	ALBEDO = mix(COLOR.rgb, vec3(1.0, 0.91, 0.86), core) * (1.0 + core * 0.64);
	ALPHA = COLOR.a * max(halo, core);
}
