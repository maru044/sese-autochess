shader_type spatial;
render_mode cull_disabled;

uniform vec4 stone_color : source_color;
uniform float stone_roughness;
uniform float water_height;
uniform vec2 pool_center;
uniform bool show_limestone_joints = false;
uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;

varying vec3 world_position;
varying vec3 world_normal;

const vec3 WARM_WHITE = vec3(1.0, 0.87, 0.69);
const vec3 WARM_SPILL = vec3(1.0, 0.74, 0.48);

float tread_light(float from_lip) {
	return smoothstep(-0.048, 0.015, from_lip) * (1.0 - smoothstep(0.03, 0.41, from_lip));
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 from_center = world_position.xz - pool_center;
	float radius = length(from_center);
	float depth = water_height - world_position.y;
	float up = clamp(world_normal.y, 0.0, 1.0);
	float submerged = smoothstep(0.005, 0.075, depth);
	float shallow = submerged * (1.0 - smoothstep(0.32, 0.44, depth));

	// The hidden strip washes across the submerged stone seat and into the basin.
	float pool_wash = smoothstep(10.42, 10.74, radius) * (1.0 - smoothstep(11.42, 13.10, radius));
	float pool_core = pool_wash * (1.0 - smoothstep(10.87, 11.70, radius));
	vec3 entry_light = (WARM_WHITE * (0.29 * pool_core) + vec3(1.0, 0.68, 0.40) * (0.35 * pool_wash))
		* submerged * mix(0.46, 1.0, up);

	// Three broad pools of reflected light define the opposite wall of the crescent.
	float angle = atan(from_center.x, from_center.y);
	vec3 from_washes = (vec3(angle) - vec3(-0.29, 0.045, 0.43)) / vec3(0.13, 0.14, 0.13);
	float wall_lobes = dot(exp(-from_washes * from_washes), vec3(0.61, 0.90, 0.78));
	float inner_wall = max(-dot(normalize(from_center), world_normal.xz), 0.0);
	float wall_mask = inner_wall * smoothstep(12.3, 13.0, radius)
		* smoothstep(0.005, 0.075, depth) * (1.0 - smoothstep(0.20, 0.47, depth));
	// Fit the submerged outer edge of the basin to feather the wash onto its floor.
	float outer_radius = 15.95 - 0.25 * angle - 7.87 * angle * angle;
	float wall_spill = up * submerged * smoothstep(outer_radius - 1.35, outer_radius - 0.08, radius);
	vec3 wall_light = (0.038 * wall_mask + wall_lobes * (0.24 * wall_mask + 0.09 * wall_spill))
		* mix(WARM_SPILL, WARM_WHITE, 0.48);

	vec3 step_light = vec3(0.0);
	if (depth < 0.0 && world_position.y < water_height + 0.38) {
		float wash = max(tread_light(radius - 8.99), tread_light(radius - 9.47));
		wash = max(wash, tread_light(radius - 9.96));
		float core = wash * wash * wash;
		step_light = (0.20 * WARM_WHITE * core + 0.23 * WARM_SPILL * wash)
			* smoothstep(0.012, 0.043, -depth) * mix(0.65, 1.0, up);
	}

	// Moving light on the receiving stone stays fixed in world space as the player moves.
	vec2 drift = vec2(sin(TIME * 0.23 + from_center.y * 0.9), cos(TIME * 0.19 - from_center.x * 0.72));
	float pattern = texture(caustic_tex, (from_center + drift * 0.055) / 5.7).r;
	float inner_shallows = 1.0 - smoothstep(11.2, 12.65, radius);
	float caustic = pattern * shallow * inner_shallows * mix(0.30, 1.0, up);
	float stone_mottle = sin(dot(from_center, vec2(5.7, 3.3)) + sin(from_center.y * 6.3));
	stone_mottle *= sin(dot(from_center, vec2(3.2, -7.5)) + sin(from_center.x * 4.4));

	float joints = 0.0;
	if (show_limestone_joints) {
		// Wide limestone slabs in the horizontal basin; feather the recessed joints at a distance.
		vec2 slabs = (from_center + vec2(0.45, 0.35)) / vec2(1.85, 1.28);
		vec2 joint_distance = abs(fract(slabs + 0.5) - 0.5);
		vec2 edge = fwidth(slabs);
		vec2 seam = vec2(1.0) - smoothstep(vec2(0.0), vec2(0.012) + edge, joint_distance);
		joints = max(seam.x, seam.y) * smoothstep(0.8, 0.99, up) * 0.065;
	}
	ALBEDO = stone_color.rgb * (1.0 + stone_mottle * 0.027 * submerged - joints);
	ROUGHNESS = stone_roughness;
	EMISSION = entry_light + step_light + wall_light + caustic * vec3(0.11, 0.13, 0.12);
}
