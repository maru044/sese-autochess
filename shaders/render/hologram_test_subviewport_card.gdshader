shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D avatar_texture : source_color, filter_linear, repeat_disable;
uniform float card_opacity : hint_range(0.0, 1.0) = 0.62;
uniform vec3 glow_tint : source_color = vec3(0.51, 0.92, 1.0);

void fragment() {
	vec4 viewport_pixel = texture(avatar_texture, UV);
	if (viewport_pixel.a <= 0.005) {
		discard;
	}
	float stripes = 0.96 + 0.04 * sin(UV.y * 214.0 + TIME * 2.4);
	float pulse = pow(0.5 + 0.5 * sin(UV.y * 28.0 + TIME * 1.8), 12.0);
	vec3 foreground = clamp(viewport_pixel.rgb / max(viewport_pixel.a, 0.18), vec3(0.0), vec3(1.0));
	ALBEDO = foreground * stripes + glow_tint * (0.025 + pulse * 0.045);
	ALPHA = viewport_pixel.a * card_opacity;
}