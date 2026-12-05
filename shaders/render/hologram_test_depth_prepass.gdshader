shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back, unshaded;

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform bool has_albedo_tex = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 albedo_uv_transform = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 cyan : source_color = vec3(0.49, 0.92, 1.0);
uniform vec3 sakura : source_color = vec3(1.0, 0.71, 0.85);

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
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	float stripes = 0.95 + 0.05 * sin(world_height * 87.0 - TIME * 2.4);
	vec3 body = cyan * mix(0.92, mix(0.24, 1.22, luminance), 0.40);
	ALBEDO = mix(body * stripes, mix(cyan, sakura, 0.58), rim * 0.68);
	ALPHA = mix(0.42, 0.88, rim);
}