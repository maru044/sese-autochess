shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 tint : source_color = vec4(0.48, 0.86, 1.0, 1.0);
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = (UV - vec2(0.44, 0.5)) * 2.0;
	float angle = atan(p.y, p.x);
	float sweep = clamp((angle + 1.18) / 2.36, 0.0, 1.0);
	float front = mix(0.19, 1.27, progress);
	float trail = smoothstep(front - 0.65, front - 0.31, sweep) * (1.0 - smoothstep(front - 0.045, front, sweep));
	float tips = 1.0 - smoothstep(0.85, 1.18, abs(angle));
	float d = length(p);
	float width = 0.18 * tips + 0.018;
	float outer = 1.0 - smoothstep(0.80, 0.84, d);
	float body = smoothstep(0.80 - width, 0.82 - width, d) * outer;
	float edge = smoothstep(0.76, 0.80, d) * outer;
	float fade = smoothstep(0.0, 0.08, progress) * (1.0 - smoothstep(0.55, 1.0, progress));
	ALBEDO = mix(tint.rgb, vec3(1.0), edge * 0.77) * (1.0 + edge * 0.75);
	ALPHA = body * tips * trail * fade * tint.a;
}
