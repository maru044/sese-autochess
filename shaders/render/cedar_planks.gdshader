shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D plank_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plank_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 plank_color_gain = vec3(1.0);
uniform bool bridge_boards = false;

const vec2 TILE_METRES = vec2(5.76, 1.92);
varying vec3 surface_position;
varying vec3 surface_normal;

void vertex() {
	surface_position = VERTEX;
	surface_normal = NORMAL;
}

vec2 plank_coordinates(vec3 p, vec3 n) {
	if (abs(n.y) < 0.60) {
		// Map the exposed thickness along each side instead of projecting down onto it.
		return vec2(abs(n.x) > abs(n.z) ? p.z : p.x, p.y);
	}
	vec2 grain = vec2(1.0, 0.0);
	if (bridge_boards) {
		// The joined bridge mesh has two spans. Their boards run across the walking axis.
		vec2 walking_axis = p.z < 9.0 ? normalize(vec2(0.60, 0.80)) : normalize(vec2(0.976, 0.218));
		grain = vec2(walking_axis.y, -walking_axis.x);
	}
	vec2 across = vec2(-grain.y, grain.x);
	return vec2(dot(p.xz, grain), dot(p.xz, across));
}

vec3 projected_normal(vec3 n, vec3 position, vec2 uv, vec2 bump) {
	vec3 position_x = dFdx(position);
	vec3 position_y = dFdy(position);
	vec2 uv_x = dFdx(uv);
	vec2 uv_y = dFdy(uv);
	float orientation = uv_x.x * uv_y.y - uv_x.y * uv_y.x;
	vec3 tangent = (position_x * uv_y.y - position_y * uv_x.y) * sign(orientation);
	vec3 bitangent = (position_y * uv_x.x - position_x * uv_y.x) * sign(orientation);
	tangent -= n * dot(n, tangent);
	bitangent -= n * dot(n, bitangent);
	return normalize(n + 0.55 * (
		tangent * (bump.x / max(length(tangent), 0.0000001))
		+ bitangent * (bump.y / max(length(bitangent), 0.0000001))
	));
}

void fragment() {
	vec2 uv = plank_coordinates(surface_position, normalize(surface_normal)) / TILE_METRES;
	vec3 color = texture(plank_albedo, uv).rgb;
	vec2 bump = texture(plank_normal, uv).rg * 2.0 - 1.0;
	ALBEDO = min(color * plank_color_gain, vec3(1.0));
	NORMAL = projected_normal(normalize(NORMAL), VERTEX, uv, bump);
	ROUGHNESS = mix(0.70, 0.54, smoothstep(0.07, 0.38, dot(color, vec3(0.2126, 0.7152, 0.0722))));
}
