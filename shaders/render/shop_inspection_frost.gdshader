shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec2 half_size = vec2(310.0, 519.0);
	vec2 p = abs((UV * 2.0 - 1.0) * half_size) - half_size + vec2(25.0);
	float distance_to_edge = length(max(p, vec2(0.0))) + min(max(p.x, p.y), 0.0) - 25.0;
	float alpha = 1.0 - smoothstep(-1.25, 0.25, distance_to_edge);
	COLOR = vec4(textureLod(screen_texture, SCREEN_UV, 2.2).rgb, alpha);
}
