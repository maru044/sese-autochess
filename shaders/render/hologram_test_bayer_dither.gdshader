shader_type spatial;
render_mode cull_back, depth_draw_opaque, unshaded;

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform bool has_albedo_tex = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 albedo_uv_transform = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 guide_center_world = vec3(0.0, 1.0, 0.0);
uniform vec2 guide_radii = vec2(0.52, 0.94);
uniform vec3 cyan : source_color = vec3(0.45, 0.90, 1.0);
uniform vec3 sakura : source_color = vec3(1.0, 0.71, 0.85);

const int BAYER[16] = {
	0, 8, 2, 10,
	12, 4, 14, 6,
	3, 11, 1, 9,
	15, 7, 13, 5
};

varying flat vec4 guide;
varying float world_height;

void vertex() {
	world_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	vec3 view_center = (VIEW_MATRIX * vec4(guide_center_world, 1.0)).xyz;
	guide = vec4(view_center.xy, guide_radii) / max(-view_center.z, 0.001);
}

void fragment() {
	vec2 uv = UV * albedo_uv_transform.xy + albedo_uv_transform.zw;
	vec4 surface = has_albedo_tex ? texture(albedo_texture, uv) : vec4(1.0);
	if (has_albedo_tex && surface.a < 0.35) {
		discard;
	}
	// All surfaces along a pixel ray use the same proxy Fresnel coverage.
	// A dither hole cannot expose an interior fragment with a different normal.
	vec2 view_ray = VERTEX.xy / max(-VERTEX.z, 0.001);
	vec2 proxy_offset = (view_ray - guide.xy) / max(guide.zw, vec2(0.001));
	float proxy_fresnel = 1.0 - sqrt(max(0.0, 1.0 - dot(proxy_offset, proxy_offset)));
	float coverage = mix(0.52, 0.92, smoothstep(0.08, 0.86, proxy_fresnel));
	ivec2 point = ivec2(FRAGCOORD.xy) % 4;
	float threshold = (float(BAYER[point.y * 4 + point.x]) + 0.5) / 16.0;
	if (threshold >= coverage) {
		discard;
	}
	float luminance = dot(surface.rgb * albedo_color.rgb, vec3(0.2126, 0.7152, 0.0722));
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	float stripes = 0.95 + 0.05 * sin(world_height * 87.0 - TIME * 2.4);
	vec3 body = cyan * mix(0.92, mix(0.24, 1.22, luminance), 0.40);
	ALBEDO = mix(body * stripes, mix(cyan, sakura, 0.50), rim * 0.55);
}