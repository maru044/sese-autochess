shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, depth_test_disabled, blend_mix, shadows_disabled, fog_disabled;

// The box limits rasterization. Each pixel integrates only the visible part of the cylinder.
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 light_color : source_color = vec4(1.0, 0.52, 0.72, 1.0);
uniform float radius = 0.78;
uniform float height = 2.35;
uniform float sweep_progress : hint_range(0.0, 1.0) = 1.0;
uniform float sweep_strength : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_position;
varying flat vec3 local_eye;
varying flat vec3 local_view_forward;

void vertex() {
	mat4 view_to_local = inverse(MODELVIEW_MATRIX);
	vec3 offset = vec3(0.0, height * 0.5, 0.0);
	local_position = VERTEX + offset;
	local_eye = view_to_local[3].xyz + offset;
	local_view_forward = -view_to_local[2].xyz;
}

void fragment() {
	bool orthogonal = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 origin = orthogonal ? local_position + local_view_forward * VERTEX.z : local_eye;
	vec3 ray = orthogonal ? local_view_forward : normalize(local_position - local_eye);
	float view_to_ray = orthogonal ? 1.0 : length(local_position - local_eye) / max(-VERTEX.z, 0.001);

	vec2 lateral = ray.xz;
	float a = max(dot(lateral, lateral), 1e-7);
	float b = dot(origin.xz, lateral);
	float c = dot(origin.xz, origin.xz) - radius * radius;
	float discriminant = b * b - a * c;
	if (discriminant < 0.0) {
		discard;
	}
	float half_chord = sqrt(discriminant);
	float vertical = (ray.y < 0.0 ? -1.0 : 1.0) * max(abs(ray.y), 1e-6);
	vec2 caps = (vec2(0.0, height) - origin.y) / vertical;
	float entry = max(max((-b - half_chord) / a, min(caps.x, caps.y)), 0.0);
	float exit = min((-b + half_chord) / a, max(caps.x, caps.y));

	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;
	#endif
	vec4 scene_view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	exit = min(exit, -scene_view.z / max(scene_view.w, 1e-6) * view_to_ray);
	if (exit <= entry) {
		discard;
	}

	const int SAMPLE_COUNT = 6;
	float span = (exit - entry) / float(SAMPLE_COUNT);
	float density_sum = 0.0;
	float rim_sum = 0.0;
	float sweep_sum = 0.0;
	for (int i = 0; i < SAMPLE_COUNT; i++) {
		vec3 p = origin + ray * (entry + span * (float(i) + 0.5));
		float h = p.y / height;
		float radial = length(p.xz) / radius;
		float edge = 1.0 - smoothstep(0.83, 1.0, radial);
		float base = smoothstep(0.0, 0.018, h);
		float top = 1.0 - smoothstep(0.64, 1.0, h);
		float envelope = edge * base * top;
		float density = envelope * mix(1.26, 0.84, h);
		float rim = envelope * smoothstep(0.68, 0.90, radial);
		float sweep = 1.0 - smoothstep(0.035, 0.30, abs(h - mix(-0.08, 0.94, sweep_progress)));
		density_sum += density;
		rim_sum += rim;
		sweep_sum += (density + rim * 0.35) * sweep;
	}
	float sweep_light = sweep_strength * sweep_sum / max(density_sum, 0.001);
	float optical_depth = span * (density_sum * 0.19 + rim_sum * 0.57 + sweep_sum * sweep_strength * 0.32);
	vec3 pearl = vec3(1.0, 0.92, 0.89);
	float rim_light = rim_sum / max(density_sum, 0.001);
	vec3 tint = light_color.rgb * (1.12 + rim_light * 0.32);
	ALBEDO = mix(tint, pearl * 1.30, clamp(0.09 + sweep_light * 0.59, 0.0, 0.76));
	ALPHA = 1.0 - exp(-optical_depth);
}
