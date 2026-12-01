uniform sampler2D sand_grain_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_ripple_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float sand_grain_strength : hint_range(0.0, 1.0) = 0.76;
uniform float sand_ripple_strength : hint_range(0.0, 1.0) = 0.49;

uniform sampler2D ivory_sand_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ivory_grain_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_ripples_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_relief_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 ivory_sand_color_gain = vec3(1.0);
uniform float ivory_shore_warmth : hint_range(0.0, 1.0) = 0.0;
uniform vec4 ivory_shore_region; // Centre XZ and half extents XZ, in metres.
uniform float ivory_shore_amount : hint_range(0.0, 1.0) = 0.0;

float ivory_shore_weight(vec2 xz) {
	if (ivory_shore_amount <= 0.0) {
		return 0.0;
	}
	vec2 offset = (xz - ivory_shore_region.xy) / ivory_shore_region.zw;
	return ivory_shore_amount * (1.0 - smoothstep(0.65, 1.0, length(offset)));
}

vec2 shore_ripple_uv(vec2 xz, float bed_height, float drift) {
	// A height contour follows the curve of the bay without stamping a straight band across it.
	return vec2((xz.x - ivory_shore_region.x) / 3.65, bed_height / 0.255 + 0.11 * drift);
}

vec3 ivory_sand_normal(vec3 base, vec2 xz, vec2 ripple_uv, vec2 bed_gradient,
		float wet, float ridge_weight, float amount) {
	vec2 grain = texture(ivory_grain_normal, xz / 1.45).rg * 2.0 - 1.0;
	vec2 ridges = texture(shore_ripples_normal, ripple_uv).rg * 2.0 - 1.0;
	float slope = length(bed_gradient);
	vec2 across = bed_gradient / max(slope, 0.00001);
	vec2 along = vec2(across.y, -across.x);
	vec2 ridge_xz = along * ridges.x - across * ridges.y;
	vec2 detail = vec2(grain.x, -grain.y) * mix(0.81, 0.36, wet);
	detail += ridge_xz * ridge_weight * smoothstep(0.01, 0.10, slope);
	return normalize(base + vec3(detail.x, 0.0, detail.y) * amount);
}

vec3 sand_detail_normal(vec3 base, vec2 xz, sampler2D warp_noise, float wet, float under, float amount) {
	vec2 fine = texture(sand_grain_normal, xz / 2.0).rg * 2.0 - 1.0;
	float loose_grain = 1.0 - smoothstep(0.22, 0.95, wet) * 0.62;
	vec2 detail = fine * sand_grain_strength * loose_grain;
	if (sand_ripple_strength > 0.0) {
		// Bring the wide aerial pattern down to the scale of the cove and vary its repetition.
		vec2 ripple_uv = (xz + vec2(1.23, -0.71)) / 5.0;
		ripple_uv += vec2(texture(warp_noise, xz / 8.0).r, texture(warp_noise, xz / 7.0 + 0.43).r) * 0.075;
		vec2 ridges = texture(sand_ripple_normal, ripple_uv).rg * 2.0 - 1.0;
		float shore_ridges = mix(0.85, 1.0, smoothstep(0.15, 0.82, wet)) * (1.0 - 0.54 * under);
		detail += ridges * sand_ripple_strength * shore_ridges;
	}
	return normalize(base + vec3(detail.x, 0.0, -detail.y) * amount);
}
