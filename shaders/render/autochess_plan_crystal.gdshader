shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform bool has_albedo_tex = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 albedo_uv_transform = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 cyan : source_color = vec3(0.4863, 0.9216, 1.0);
uniform vec3 sakura : source_color = vec3(1.0, 0.7059, 0.8471);
uniform bool enemy_plan = false;
uniform vec3 crimson : source_color = vec3(0.98, 0.24, 0.39);
uniform vec3 cherry_rim : source_color = vec3(1.0, 0.66, 0.74);

varying float world_height;

void vertex() {
	world_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec2 uv = UV * albedo_uv_transform.xy + albedo_uv_transform.zw;
	vec4 surface = has_albedo_tex ? texture(albedo_texture, uv) : vec4(1.0);
	if (has_albedo_tex && surface.a < 0.35) {
		discard;
	}
	float luminance = dot(surface.rgb * albedo_color.rgb, vec3(0.2126, 0.7152, 0.0722));
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.6);
	float phase = fract(world_height * 0.52 - TIME * 0.27);
	float band = 1.0 - smoothstep(0.0, 0.10, min(phase, 1.0 - phase));
	vec3 glow = enemy_plan ? cherry_rim : sakura;
	vec3 base = enemy_plan ? crimson : cyan;
	vec3 body = base * mix(0.83, mix(0.18, 1.16, luminance), 0.44);
	ALBEDO = mix(body, glow, rim * 0.32);
	EMISSION = body * (0.055 + 0.12 * band) + glow * rim * 0.12;
	ROUGHNESS = 0.22;
	SPECULAR = 0.56;
	METALLIC = 0.06;
}