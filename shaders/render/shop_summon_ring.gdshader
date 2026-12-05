shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled;

uniform vec4 pulse_color : source_color = vec4(1.0, 0.46, 0.74, 1.0);
uniform vec4 display_color : source_color = vec4(1.0, 0.52, 0.72, 1.0);
uniform vec4 gold_color : source_color = vec4(0.96, 0.84, 0.54, 1.0);
uniform float pulse_age : hint_range(0.0, 1.0) = 1.0;
uniform int rarity : hint_range(1, 5) = 1;

float ring_band(float radius, float location, float width) {
	return 1.0 - smoothstep(width * 0.28, width, abs(radius - location));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float angle = atan(p.y, p.x);
	float expand = mix(0.19, 0.80, 1.0 - pow(1.0 - pulse_age, 2.0));
	float fade = (1.0 - smoothstep(0.14, 1.0, pulse_age)) * smoothstep(0.0, 0.035, pulse_age + 0.018);
	float lead = ring_band(radius, expand, 0.055);
	float pink = lead * fade * 0.18;
	float footing = ring_band(radius, 0.91, 0.031) * 0.32;
	footing += (1.0 - smoothstep(0.15, 0.91, radius)) * 0.046;
	vec3 rim_color = display_color.rgb;
	float gold = 0.0;
	if (rarity >= 4) {
		if (rarity == 5) {
			rim_color = mix(rim_color, gold_color.rgb, 0.63);
		}
		float stars = pow(max(0.0, cos(angle * 11.0 - pulse_age * 3.0)), 26.0);
		gold = (ring_band(radius, 0.87, 0.030) * 0.20 + ring_band(radius, 0.87, 0.052) * stars * 0.63) * fade;
		if (rarity == 5) {
			gold += ring_band(radius, 0.96, 0.018) * (0.14 + 0.34 * stars) * fade;
		}
	}
	vec3 tint = pulse_color.rgb;
	float light = footing + pink + gold;
	ALBEDO = (rim_color * footing * 1.34 + tint * pink * 2.0 + gold_color.rgb * gold * 2.3) / max(light, 0.001);
	ALPHA = clamp(light, 0.0, 1.0);
}
