shader_type spatial;
render_mode unshaded, cull_back, depth_draw_always;

#include "res://shaders/render/sky_reflection.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D surface_normal_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D surface_color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sky_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float sky_yaw;
uniform vec2 pool_center;
uniform vec3 water_tint : source_color = vec3(0.22, 0.55, 0.60);
uniform vec3 sky_tint : source_color = vec3(0.56, 0.74, 0.84);
global uniform float anim_time;
uniform vec4 pool_contacts[8]; // World XZ, start time, height in metres.
uniform int pool_contact_count = 0;
uniform float pool_contact_lifetime = 1.8;
uniform vec4 pool_contact_bounds;
varying vec3 world_position;

// Centers of the white piers inside the pool, relative to the pavilion center.
const vec2 PIER_WEST = vec2(-3.906, 13.315);
const vec2 PIER_MIDDLE = vec2(3.2865, 13.5439);
const vec2 PIER_EAST = vec2(6.4654, 9.7276);

float pier_reflection(vec2 surface, vec3 ray, vec2 pier) {
	vec2 to_pier = pier - surface;
	float distance_on_ray = dot(to_pier, ray.xz) / max(dot(ray.xz, ray.xz), 0.001);
	float offset = length(to_pier - ray.xz * distance_on_ray);
	float reflected_height = ray.y * distance_on_ray;
	float edge = 0.022 + max(reflected_height, 0.0) * 0.045;
	return (1.0 - smoothstep(0.35 - edge, 0.35 + edge, offset))
		* smoothstep(-0.06, 0.08, distance_on_ray)
		* (1.0 - smoothstep(0.45, 2.8, reflected_height));
}

vec2 surface_detail(vec2 p) {
	vec2 along = texture(surface_normal_tex, p * vec2(0.38, 0.65) + TIME * vec2(0.018, -0.012)).rg * 2.0 - 1.0;
	vec2 across = texture(surface_normal_tex, vec2(p.y, -p.x) * vec2(0.48, 0.70)
		+ vec2(0.27, 0.54) + TIME * vec2(-0.009, 0.015)).rg * 2.0 - 1.0;
	return along * 0.72 + vec2(-across.y, across.x) * 0.28;
}

vec4 surface_color(vec2 p, vec2 distortion) {
	// Blend two scales of short ripples at low contrast, with a gentle opposing drift.
	vec2 primary_uv = p * vec2(0.24, 0.31) + TIME * vec2(0.010, -0.016);
	vec2 secondary_uv = vec2(p.x + 0.38 * p.y, p.y - 0.38 * p.x) * vec2(0.19, 0.23)
		+ vec2(0.41, 0.66) + TIME * vec2(-0.007, 0.011);
	vec4 primary = texture(surface_color_tex, primary_uv + distortion);
	vec4 secondary = texture(surface_color_tex, secondary_uv + distortion * 0.7);
	return mix(primary, secondary, 0.30);
}

vec3 contact_wave(vec2 p) {
	if (pool_contact_count == 0 || any(lessThan(p, pool_contact_bounds.xy))
		|| any(greaterThan(p, pool_contact_bounds.zw))) {
		return vec3(0.0);
	}
	vec3 wave = vec3(0.0);
	for (int i = 0; i < pool_contact_count; i++) {
		vec4 contact = pool_contacts[i];
		float age = anim_time - contact.z;
		if (age <= 0.0 || age >= pool_contact_lifetime) continue;
		vec2 offset = p - contact.xy;
		float radius = sqrt(dot(offset, offset) + 0.0016);
		float front = radius - (0.09 + 0.90 * age);
		float width = 0.092 + 0.035 * age;
		float packet = front / width;
		if (abs(packet) >= 2.0) continue;
		float fade = smoothstep(0.0, 0.065, age) * (1.0 - smoothstep(0.92, pool_contact_lifetime, age));
		float envelope = contact.w * fade * exp(-1.1 * packet * packet - 0.52 * age);
		float phase = front * 31.0;
		float height = cos(phase);
		float slope = -31.0 * sin(phase) - height * (2.2 * packet / width);
		wave += envelope * vec3(height, slope * offset / radius);
	}
	return wave;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	behind = INV_VIEW_MATRIX * vec4(behind.xyz / max(behind.w, 0.000001), 1.0);
	float depth = clamp(world_position.y - behind.y, 0.0, 0.8);
	vec2 p = world_position.xz - pool_center;
	vec2 ripple = vec2(sin(dot(p, vec2(2.1, 1.3)) + TIME * 0.48),
		cos(dot(p, vec2(-1.4, 2.6)) - TIME * 0.37));
	float submerged = smoothstep(0.012, 0.20, depth);
	vec2 detail = surface_detail(p);
	vec3 contact = contact_wave(world_position.xz) * smoothstep(0.012, 0.12, depth);
	vec2 contact_slope = clamp(contact.yz, vec2(-0.45), vec2(0.45));
	vec2 gradient = ripple * 0.006 + detail * 0.071 - contact_slope * 0.55;
	vec2 warp = ripple * 0.00018 + detail * 0.0009 - contact_slope * 0.009;
	vec3 surface_normal = normalize(vec3(gradient.x, 1.0, gradient.y));
	vec3 to_view = normalize(CAMERA_POSITION_WORLD - world_position);
	float view_cosine = clamp(dot(surface_normal, to_view), 0.0, 1.0);

	// Color builds with the distance light travels through the pool.
	vec2 refracted_uv = SCREEN_UV + warp * submerged;
	vec3 stone = textureLod(screen_tex, refracted_uv, 0.0).rgb;
	float warm_light = smoothstep(0.035, 0.26, stone.r - stone.b);
	float water_path = min(depth / max(view_cosine, 0.40), 1.15);
	vec3 extinction = mix(vec3(1.13, 0.58, 0.44), vec3(0.21, 0.12, 0.10), warm_light);
	vec3 transmission = exp(-extinction * water_path);
	vec3 base = mix(water_tint, stone, transmission);

	// The color map is centered around these linear RGB values. It only varies
	// the color by a small amount, so the underlying stone and reflections stay legible.
	vec4 color = surface_color(p, detail * 0.013 - contact_slope * 0.035);
	base += (color.rgb - vec3(0.134, 0.384, 0.393)) * (0.18 * color.a * submerged);
	base += clamp(contact.x * 7.5, -0.032, 0.10);

	vec3 ray = reflect(-to_view, surface_normal);
	float piers = max(pier_reflection(p, ray, PIER_WEST), pier_reflection(p, ray, PIER_MIDDLE));
	piers = max(piers, pier_reflection(p, ray, PIER_EAST));
	float fresnel = pow(1.0 - view_cosine, 4.0);
	float open_sky = smoothstep(0.18, 0.75, dot(normalize(p), ray.xz))
		* (1.0 - smoothstep(0.38, 0.75, ray.y));
	vec3 reflected = sky_tint;
	if (open_sky > 0.0) {
		reflected = mix(reflected, sample_sky_reflection(sky_panorama, ray, sky_yaw, 4.0), open_sky * 0.65);
	}
	vec3 water = mix(base, reflected, 0.024 + fresnel * 0.42);
	ALBEDO = mix(water, vec3(0.72, 0.78, 0.78), piers * (0.36 + fresnel * 0.15));
}

