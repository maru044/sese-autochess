shader_type spatial;
render_mode cull_back;

uniform sampler2D footprint_tex : filter_linear, repeat_disable;
uniform sampler2D ivory_sand_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ivory_grain_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_relief_roughness : filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec2 courtyard_center = vec2(66.2, 66.2);
uniform float courtyard_span = 15.0;
uniform float footprint_texel = 0.0146484375;
uniform vec3 dry_color : source_color = vec3(0.957, 0.824, 0.612);
uniform vec3 ivory_sand_color_gain = vec3(0.90, 1.105, 1.42);
uniform float ivory_shore_warmth : hint_range(0.0, 1.0) = 1.0;

varying vec2 world_xz;

vec2 courtyard_uv(vec2 xz) {
	return clamp((xz - courtyard_center) / courtyard_span + vec2(0.5), vec2(0.0), vec2(1.0));
}

float relief(vec2 uv) {
	return textureLod(footprint_tex, uv, 0.0).r;
}

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX.y += relief(courtyard_uv(world_xz));
}

void fragment() {
	vec2 uv = courtyard_uv(world_xz);
	float r_step = 1.0 / 1024.0;
	float rx = relief(uv + vec2(r_step, 0.0)) - relief(uv - vec2(r_step, 0.0));
	float rz = relief(uv + vec2(0.0, r_step)) - relief(uv - vec2(0.0, r_step));

	vec3 base_n = normalize(vec3(-rx, 2.0 * footprint_texel, -rz));
	vec2 grain_n = texture(ivory_grain_normal, world_xz / 1.45).rg * 2.0 - 1.0;
	vec3 n = normalize(base_n + vec3(grain_n.x, 0.0, -grain_n.y) * 0.24);

	vec3 tile = texture(ivory_sand_color, world_xz / 2.2).rgb * ivory_sand_color_gain;
	vec3 col = mix(dry_color, tile, 0.68);
	col *= mix(vec3(1.0), vec3(1.008, 0.84, 0.62), ivory_shore_warmth);

	float r0 = relief(uv);
	float sole_depth = max(-r0, 0.0);
	float ao = 1.0 - 0.18 * smoothstep(0.001, 0.016, sole_depth);
	col *= mix(vec3(1.0), vec3(0.91, 0.875, 0.83), smoothstep(0.001, 0.015, sole_depth));
	col *= ao;

	float rough = texture(shore_relief_roughness, world_xz / 2.4).g;

	ALBEDO = col;
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
	ROUGHNESS = clamp(mix(0.84, rough, 0.45), 0.72, 0.96);
	SPECULAR = 0.22;
}
