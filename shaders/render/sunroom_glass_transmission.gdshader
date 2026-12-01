shader_type spatial;
render_mode blend_mul, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 absorption_per_meter = vec3(0.0);
instance uniform float glass_thickness = 0.018;

void fragment() {
	// Snell's law gives a longer path through the pane at oblique angles.
	float facing = clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0);
	float inside_cos = sqrt(1.0 - (1.0 - facing * facing) / (1.5 * 1.5));
	float path = glass_thickness / inside_cos;
	ALBEDO = exp(-absorption_per_meter * path);
	ALPHA = 1.0;
}
