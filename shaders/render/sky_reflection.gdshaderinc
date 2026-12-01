// Sample the same projected panorama and seam blend as the visible summer sky.
vec3 sample_sky_reflection(sampler2D panorama, vec3 direction, float yaw, float lod) {
	float longitude = length(direction.xz) > 0.0001 ? atan(direction.x, -direction.z) : 0.0;
	vec2 uv = vec2(fract(longitude / TAU + yaw), acos(clamp(direction.y, 0.0, 1.0)) / PI);
	vec3 sky = textureLod(panorama, uv, lod).rgb;
	float seam = min(uv.x, 1.0 - uv.x);
	if (seam < 0.021) {
		vec3 edges = 0.5 * (textureLod(panorama, vec2(0.021, uv.y), lod).rgb
			+ textureLod(panorama, vec2(0.979, uv.y), lod).rgb);
		sky = mix(edges, sky, smoothstep(0.0, 0.021, seam));
	}
	return sky;
}
