shader_type spatial;
render_mode unshaded, cull_back, depth_draw_always;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D caustic_tex : filter_linear, repeat_enable;
uniform vec3 water_tint : source_color = vec3(0.16, 0.69, 0.58);
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	behind = INV_VIEW_MATRIX * vec4(behind.xyz / max(behind.w, 0.000001), 1.0);
	float depth = clamp(world_position.y - behind.y, 0.012, 0.8);
	vec2 p = world_position.xz;
	vec2 ripple = vec2(sin(p.x * 8.3 + p.y * 3.4 + TIME * 1.12),
		cos(p.y * 8.7 - p.x * 2.6 - TIME * 1.40));
	vec3 transmitted = textureLod(screen_tex, SCREEN_UV + ripple * 0.00048 * smoothstep(0.01, 0.24, depth), 0.0).rgb;
	vec3 base = mix(transmitted * vec3(0.75, 0.97, 0.97), water_tint, 0.16 + depth * 0.24);
	float pattern = texture(caustic_tex, (p + ripple * 0.011) / 5.12).r;
	float caustic = max(pattern - 0.89, 0.0) * 0.21 * smoothstep(0.04, 0.22, depth);
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(base + caustic * vec3(0.42, 0.85, 0.72), vec3(0.40, 0.68, 0.75), fresnel * 0.32);
}

