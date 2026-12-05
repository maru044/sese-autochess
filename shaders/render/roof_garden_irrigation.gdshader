shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;

uniform float flow : hint_range(0.0, 1.0) = 0.0;
uniform vec4 pool_color : source_color = vec4(0.10, 0.48, 0.36, 1.0);
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float wave = sin(world_position.x * 29.0 + world_position.z * 13.0 + TIME * (0.55 + flow * 10.0));
	float capillary = sin(world_position.x * 57.0 - world_position.z * 8.0 + TIME * (0.72 + flow * 13.0));
	float shimmer = smoothstep(0.73, 1.0, wave * 0.72 + capillary * 0.28);
	vec3 water = pool_color.rgb + shimmer * vec3(0.10, 0.15, 0.095) * (0.15 + flow * 0.85);
	ALBEDO = water;
	EMISSION = shimmer * vec3(0.03, 0.08, 0.05) * flow;
	ROUGHNESS = 0.20;
	METALLIC = 0.14;
	ALPHA = 0.75 + shimmer * flow * 0.17;
}

