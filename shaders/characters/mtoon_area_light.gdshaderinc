uniform float area_light_color_influence : hint_range(0.0, 1.0) = 0.22;
uniform float area_light_highlight_rolloff : hint_range(0.0, 2.0) = 1.4;

vec3 mtoon_area_light_color(vec3 light_color) {
	// Reduce tint at the same linear luminance, then compress the brightest fills.
	float luminance = dot(light_color, vec3(0.2126, 0.7152, 0.0722));
	float rolloff = 1.0 + max(luminance, 0.0) * area_light_highlight_rolloff / PI;
	return mix(vec3(luminance), light_color, area_light_color_influence) / rolloff;
}
