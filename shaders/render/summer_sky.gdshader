shader_type sky;

uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float yaw = 0.07;

void sky() {
	vec2 uv = vec2(fract(SKY_COORDS.x + yaw), SKY_COORDS.y);
	vec3 painted = texture(panorama, uv).rgb;
	float seam = min(uv.x, 1.0 - uv.x);
	if (seam < 0.021) {
		vec3 edges = (texture(panorama, vec2(0.021, uv.y)).rgb + texture(panorama, vec2(0.979, uv.y)).rgb) * 0.5;
		painted = mix(edges, painted, smoothstep(0.0, 0.021, seam));
	}
	COLOR = painted;
}
