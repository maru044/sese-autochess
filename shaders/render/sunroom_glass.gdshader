shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/render/sky_reflection.gdshaderinc"

uniform sampler2D sky_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float sky_yaw = 0.07;
uniform float face_reflectance : hint_range(0.01, 0.12) = 0.04;
uniform float grazing_reflectance : hint_range(0.2, 1.0) = 0.71;
uniform float reflection_blur : hint_range(0.0, 6.0) = 2.2;
uniform vec3 sea_reflection : source_color = vec3(0.49, 0.72, 0.78);
uniform sampler2D local_reflection : filter_linear, repeat_disable;
uniform float local_reflection_weight = 0.0;
uniform float local_reflectance_boost : hint_range(0.0, 0.08) = 0.039;
uniform vec2 reflection_texel;
uniform vec3 reflection_center;
uniform vec3 reflection_right;
uniform vec3 reflection_up;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 reflected_environment(vec3 direction) {
	vec3 sky = sample_sky_reflection(sky_panorama, direction, sky_yaw, reflection_blur);
	return mix(sky, sea_reflection, smoothstep(0.0, 0.38, -direction.y));
}

vec3 reflected_scene(vec2 uv) {
	vec2 softness = reflection_texel * 0.58;
	vec3 center = texture(local_reflection, uv).rgb;
	vec3 diagonals = texture(local_reflection, uv + softness).rgb
		+ texture(local_reflection, uv - softness).rgb
		+ texture(local_reflection, uv + vec2(softness.x, -softness.y)).rgb
		+ texture(local_reflection, uv + vec2(-softness.x, softness.y)).rgb;
	return center * 0.52 + diagonals * 0.12;
}

void fragment() {
	vec3 normal = normalize(NORMAL);
	if (dot(normal, VIEW) < 0.0) {
		normal = -normal;
	}
	float facing = clamp(dot(normal, VIEW), 0.0, 1.0);
	float reflection = mix(face_reflectance, grazing_reflectance, pow(1.0 - facing, 5.0));
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normal);
	vec3 reflected = reflected_environment(ray);
	if (local_reflection_weight > 0.001) {
		vec3 from_center = world_position - reflection_center;
		vec2 uv = vec2(dot(from_center, reflection_right), -dot(from_center, reflection_up)) + 0.5;
		reflected = mix(reflected, reflected_scene(uv), local_reflection_weight);
		reflection += (1.0 - reflection) * local_reflectance_boost * local_reflection_weight;
	}
	// Blend the reflection over the transmitted scene.
	ALPHA = reflection;
	ALBEDO = reflected;
}
