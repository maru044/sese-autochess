shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform bool surface_marker = false;
instance uniform float emphasis : hint_range(0.0, 1.0) = 0.0;
instance uniform float playing : hint_range(0.0, 1.0) = 0.0;
instance uniform float seed = 0.0;

void vertex() {
	if (!surface_marker) {
		VERTEX *= 1.0 + emphasis * 0.32;
		VERTEX.y += sin(TIME * 1.9 + seed) * 0.036;
	}
}

void fragment() {
	vec3 sea = vec3(0.37, 0.86, 0.99);
	vec3 cherry = vec3(1.0, 0.35, 0.69);
	vec3 mint = vec3(0.32, 1.0, 0.74);
	float pulse = 0.88 + 0.12 * sin(TIME * 2.4 + seed);
	vec3 tint = mix(mix(sea, cherry, emphasis), mint, playing);
	if (surface_marker) {
		vec2 p = UV - vec2(0.5);
		float radius = length(p);
		float spread = max(emphasis, playing);
		float circle_radius = mix(0.065, 0.38, spread);
		float rim = 1.0 - smoothstep(0.009, 0.025, abs(radius - circle_radius));
		float halo = (1.0 - smoothstep(0.020, 0.065, abs(radius - circle_radius))) * 0.24;
		float angular = atan(p.y, p.x) + TIME * 0.85;
		float sweep = smoothstep(0.10, 0.73, cos(angular * 3.0));
		float arrow = (1.0 - smoothstep(0.012, 0.022, abs(abs(p.x) - (0.34 - p.y) * 0.68)));
		arrow *= smoothstep(0.16, 0.21, p.y) * (1.0 - smoothstep(0.34, 0.357, p.y));
		float dot_glow = (1.0 - smoothstep(0.03, 0.12, radius)) * 0.12;
		ALPHA = clamp((rim * (0.13 + spread * (0.53 + sweep * 0.27)) + halo * spread + arrow * emphasis + dot_glow) * pulse, 0.0, 0.98);
		ALBEDO = tint;
		EMISSION = tint * (rim + arrow) * spread * 0.24;
	} else {
		float edge = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
		float spec = pow(max(0.0, dot(normalize(NORMAL), vec3(0.35, 0.45, 0.82))), 3.0);
		ALBEDO = mix(tint * 0.58, vec3(1.0, 0.98, 0.88), clamp(edge * 0.50 + spec * 0.44, 0.0, 1.0));
		EMISSION = tint * (0.16 + emphasis * 0.20 + edge * 0.12);
		ALPHA = (0.65 + 0.30 * max(edge, emphasis)) * pulse;
	}
}

