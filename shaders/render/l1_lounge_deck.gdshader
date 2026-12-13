shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, fog_disabled, cull_back;
uniform sampler2D scene_color : hint_screen_texture, filter_nearest, repeat_disable;
// Apply the same soft luminance curve to already-lit wood at every distance.
uniform float contrast = .92;
uniform float midpoint = .251;
uniform bool enabled = true;
varying float height;
varying float up;
void vertex(){
	height = (MODEL_MATRIX * vec4(VERTEX,1.0)).y;
	up = (MODEL_NORMAL_MATRIX*NORMAL).y;
}
void fragment(){
	if (!enabled || abs(height-4.0)>.05 || up<.70) discard;
	vec3 lit = textureLod(scene_color, SCREEN_UV, 0.).rgb;
	float y = max(dot(lit,vec3(.2126,.7152,.0722)),.001);
	float u = log2(y/midpoint);
	float gain = exp2(contrast*u/(1.+.55*abs(u)));
	ALBEDO = vec3(gain);
	ALPHA = 1.;
}
