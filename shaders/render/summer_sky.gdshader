shader_type sky;

uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float yaw = 0.07;
uniform bool mirror_below_horizon = false;

vec3 painted_sky_lod(vec2 uv, float lod) {
	vec3 painted = textureLod(panorama, uv, lod).rgb;
	float seam = min(uv.x, 1.0 - uv.x);
	if (seam < 0.021) {
		vec3 edges = (textureLod(panorama, vec2(0.021, uv.y), lod).rgb + textureLod(panorama, vec2(0.979, uv.y), lod).rgb) * 0.5;
		painted = mix(edges, painted, smoothstep(0.0, 0.021, seam));
	}
	return painted;
}

vec3 painted_sky(vec2 uv) {
	return painted_sky_lod(uv, 0.0);
}

void sky() {
	vec2 uv = vec2(fract(SKY_COORDS.x + yaw), SKY_COORDS.y);
	// Deep tropical cobalt ocean below the horizon with readable soft cloud reflection,
	// converging smoothly with the sky into a shared narrow atmospheric horizon mist band.
	float mirror = 0.0;
	if (mirror_below_horizon && !AT_CUBEMAP_PASS && EYEDIR.y < 0.0) {
		mirror = 1.0 - smoothstep(0.08, 0.24, -EYEDIR.y);
	}
	vec2 reflected_uv = vec2(uv.x, 1.0 - uv.y);
	vec3 col = painted_sky(uv);
	if (mirror_below_horizon && !AT_CUBEMAP_PASS) {
		vec3 blurred_horizon = painted_sky_lod(vec2(uv.x, 0.49), 4.0);
		vec3 horizon_mist = mix(vec3(0.46, 0.74, 0.92), blurred_horizon * vec3(0.88, 0.95, 1.02), 0.42);
		if (EYEDIR.y < 0.0 && mirror > 0.0) {
			float blur_lod = mix(3.2, 3.9, mirror);
			vec3 blurred_ref = painted_sky_lod(reflected_uv, blur_lod);
			vec3 deep_sea = mix(vec3(0.042, 0.22, 0.47), vec3(0.022, 0.18, 0.39), smoothstep(0.0, 0.12, -EYEDIR.y));
			vec3 tinted_ref = mix(deep_sea, blurred_ref * vec3(0.72, 0.88, 1.0), 0.42);
			float sea_mist = exp(-abs(EYEDIR.y) * 58.0) * 0.88;
			vec3 ocean_bg = mix(tinted_ref, horizon_mist, sea_mist);
			col = mix(col, ocean_bg, mirror);
		} else if (EYEDIR.y >= 0.0) {
			float sky_mist = exp(-EYEDIR.y * 42.0) * 0.88;
			col = mix(col, horizon_mist, sky_mist);
		}
	}
	COLOR = col;
}
