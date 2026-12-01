shader_type spatial;
render_mode diffuse_burley, specular_disabled;

global uniform float anim_time;
uniform sampler2D caustic_tex : filter_linear, repeat_enable;
uniform vec3 stone : source_color = vec3(0.59, 0.65, 0.71);
uniform float tide = 0.0;
uniform sampler2D water_tex : filter_linear, repeat_disable;
uniform float water_domain = 81.92;
uniform bool dynamic_water = false;
uniform float natural_bedding : hint_range(0.0, 1.0) = 0.0;
uniform vec2 bedding_center = vec2(0.0);
varying vec3 world;

float mineral_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.11369, 0.13787));
	q += dot(q, q.yzx + 19.19);
	return fract((q.x + q.y) * q.z);
}

float mineral_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(
		mix(mineral_hash(cell), mineral_hash(cell + vec2(1.0, 0.0)), t.x),
		mix(mineral_hash(cell + vec2(0.0, 1.0)), mineral_hash(cell + vec2(1.0)), t.x),
		t.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float depth = tide - world.y;
	if (dynamic_water) {
		depth = texture(water_tex, world.xz / water_domain).r - world.y;
	}
	float strata = sin(world.y * 6.8 + world.x * 1.8 + sin(world.z * 2.2)) * 0.045;
	float variation = 0.055 * sin(world.x * 4.7 + world.z * 2.3) * sin(world.y * 6.3 - world.z);
	vec3 rock = stone * (1.0 + strata + variation);
	if (natural_bedding > 0.0) {
		vec2 offset = world.xz - bedding_center;
		float along_arc = atan(offset.y, offset.x) * 7.65;
		float warped_height = world.y + 0.20 * mineral_noise(vec2(along_arc * 0.71, world.y * 0.7));
		float bedding = mineral_noise(vec2(along_arc * 0.57, warped_height * 13.0));
		float mottle = mineral_noise(vec2(along_arc * 2.85, world.y * 4.9));
		float pore = mineral_noise(vec2(along_arc * 51.0, world.y * 62.0));
		float fine = 1.0 - smoothstep(0.012, 0.077, fwidth(warped_height));
		float cloudy = (bedding - 0.5) * 0.26 + (mottle - 0.5) * 0.11;
		rock *= 1.0 + natural_bedding * (cloudy + (pore - 0.5) * 0.105 * fine);
	}
	float wet = 1.0 - smoothstep(0.02, 0.17, abs(depth));
	ALBEDO = rock * mix(1.0, 0.78, wet);
	ROUGHNESS = 0.9;
	float slope_visibility = smoothstep(0.1, 0.9, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y);
	float amount = smoothstep(0.003, 0.07, depth) * exp(-max(depth, 0.0) * 2.25);
	vec3 light_pattern = texture(caustic_tex, (world.xz + 0.12 * world.y) / 5.12).rgb;
	float pattern = mix(light_pattern.r, light_pattern.g, clamp(depth * 2.0, 0.0, 1.0));
	float fade = 1.0 - smoothstep(14.0, 32.0, length(VERTEX));
	EMISSION = max(pattern - 1.0, 0.0) * vec3(0.29, 0.26, 0.16)
		* amount * fade * mix(0.35, 1.0, slope_visibility);
}
