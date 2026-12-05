shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform float cloud_age : hint_range(0.0, 1.0) = 1.0;
uniform float angle_offset = 0.0;
uniform vec4 shade_color : source_color = vec4(0.94, 0.51, 0.64, 1.0);
uniform vec4 lit_color : source_color = vec4(1.0, 0.97, 0.89, 1.0);
varying float puff_seed;
varying float puff_age;
varying float height_over_pad;

float noise_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float cloud_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(noise_hash(cell), noise_hash(cell + vec2(1.0, 0.0)), t.x),
		mix(noise_hash(cell + vec2(0.0, 1.0)), noise_hash(cell + vec2(1.0)), t.x), t.y);
}

float blend_lobes(float a, float b) {
	float seam = max(0.18 - abs(a - b), 0.0);
	return min(a, b) - seam * seam / 0.72;
}

void vertex() {
	float scatter = INSTANCE_CUSTOM.y;
	float variation = INSTANCE_CUSTOM.z;
	float curl = INSTANCE_CUSTOM.w;
	puff_seed = variation;
	puff_age = (cloud_age - scatter * 0.12) / (1.0 - scatter * 0.12);
	float t = clamp(puff_age, 0.0, 1.0);
	float drift = 1.0 - pow(1.0 - t, 2.2);
	float angle = INSTANCE_CUSTOM.x * TAU + angle_offset + (curl - 0.5) * drift * 0.38;
	float radius = mix(0.15 + scatter * 0.29, 0.70 + scatter * 0.37, drift);
	float height = 0.075 + curl * 0.085 + drift * (0.08 + variation * 0.12);
	float width = mix(0.36, 0.83, smoothstep(0.0, 0.65, t)) * mix(0.72, 1.17, variation);
	float tall = width * mix(0.55, 0.84, curl);
	vec3 offset = vec3(cos(angle) * radius, height, sin(angle) * radius);
	vec3 center = (MODEL_MATRIX * vec4(offset, 1.0)).xyz;
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	height_over_pad = height + VERTEX.y * tall;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right * width, 0.0), vec4(0.0, tall, 0.0, 0.0),
		vec4(cross(right, vec3(0.0, 1.0, 0.0)), 0.0), vec4(center, 1.0));
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y) * 2.0;
	float seed = puff_seed;
	float base = length((p - vec2(0.03, -0.19)) * vec2(1.0, 1.16)) - 0.60;
	float left = length(p - vec2(-0.42, mix(-0.03, 0.24, seed))) - 0.37;
	float right = length(p - vec2(0.34, mix(0.25, 0.06, seed))) - 0.40;
	float top = length(p - vec2(mix(-0.25, 0.20, seed), 0.32)) - 0.39;
	float contour = blend_lobes(blend_lobes(base, left), blend_lobes(right, top));
	vec2 uv = p * 2.4 + seed * 31.0 + vec2(puff_age * 0.44, -puff_age * 0.69);
	float coarse = cloud_noise(uv);
	float grains = cloud_noise(uv * 2.5);
	float ruffle = (coarse - 0.5) * 0.21 + (grains - 0.50) * 0.09;
	float density = 1.0 - smoothstep(-0.32, 0.055, contour + ruffle);
	float rise = smoothstep(0.0, 0.16, puff_age);
	float fade = 1.0 - smoothstep(0.34, 0.99, puff_age);
	float floor_fade = smoothstep(-0.024, 0.065, height_over_pad);
	float light = smoothstep(-0.53, 0.64, p.y - 0.23 * p.x + 0.34 * coarse);
	ALBEDO = mix(shade_color.rgb, lit_color.rgb, light);
	ALPHA = density * rise * fade * floor_fade * mix(0.61, 0.91, coarse);
}
