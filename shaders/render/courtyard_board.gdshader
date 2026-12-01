shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 milky_color : source_color = vec3(0.955, 0.962, 0.952);
uniform vec3 mint_color : source_color = vec3(0.755, 0.892, 0.848);
uniform vec3 sss_rim_color : source_color = vec3(0.84, 0.96, 0.92);
uniform sampler2D tile_state_tex : filter_nearest, repeat_disable;
uniform float board_fx_strength : hint_range(0.0, 2.0) = 0.0;

void fragment() {
	vec2 grid_uv = UV * 10.0;
	vec2 tile_id = floor(grid_uv);
	vec2 cell_uv = fract(grid_uv);

	float parity = mod(tile_id.x + tile_id.y, 2.0);
	vec3 base_col = mix(milky_color, mint_color, parity);

	// Soft pillowed subsurface scattering glow toward tile center and aqua edge scatter.
	vec2 d_edge = min(cell_uv, 1.0 - cell_uv);
	float edge_dist = min(d_edge.x, d_edge.y);
	float center_soft = smoothstep(0.02, 0.36, edge_dist);
	float bevel_rim = 1.0 - smoothstep(0.01, 0.08, edge_dist);

	vec3 col = mix(base_col * vec3(0.95, 0.98, 0.97), base_col * 1.025, center_soft);
	col = mix(col, sss_rim_color * 0.92, bevel_rim * 0.25);

	// Future 10x10 combat VFX hook: per-tile tint & glow from tile_state_tex.
	vec2 state_uv = (tile_id + vec2(0.5)) / 10.0;
	vec4 tile_fx = texture(tile_state_tex, state_uv);
	float fx_mask = tile_fx.a * board_fx_strength;
	float edge_glow = (1.0 - smoothstep(0.02, 0.22, edge_dist)) * 0.65 + 0.35;
	col = mix(col, tile_fx.rgb, clamp(fx_mask * 0.55, 0.0, 0.85));

	ALBEDO = col;
	ROUGHNESS = mix(0.32, 0.24, center_soft);
	SPECULAR = 0.45;
	BACKLIGHT = mix(vec3(0.22, 0.28, 0.26), sss_rim_color * 0.42, parity);
	EMISSION = sss_rim_color * (0.045 * center_soft + 0.03 * parity) + tile_fx.rgb * fx_mask * edge_glow;
}
