shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform vec4 tint : source_color = vec4(0.58, 0.88, 1.0, 1.0);
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	float phase = 1.0 - (1.0 - progress) * (1.0 - progress);
	float front = mix(0.22, 0.94, phase);
	float delta = abs(radius - front);
	float core = 1.0 - smoothstep(0.011, 0.035, delta);
	float halo = 1.0 - smoothstep(0.025, 0.095, delta);
	ALBEDO = mix(tint.rgb, vec3(1.0), core * 0.48) * 1.25;
	ALPHA = max(core, halo * 0.29) * (1.0 - progress) * tint.a;
}
