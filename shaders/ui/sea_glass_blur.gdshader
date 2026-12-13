shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec2 extent;
uniform vec4 cuts = vec4(14.0, 2.0, 14.0, 2.0);
uniform vec4 top_tint : source_color = vec4(1.0);
uniform vec4 low_tint : source_color = vec4(1.0);
uniform vec4 edge_tint : source_color = vec4(1.0);
uniform float focus = 0.0;
uniform float strength = 0.0;
uniform float frost = 0.0;
uniform float border = 2.0;
uniform bool banner = false;
uniform bool photo = false;
uniform bool card = false;
uniform bool quiet = false;
varying vec2 point;
varying vec4 modulation;

void vertex(){
	point = UV * extent + (UV * 2.0 - 1.0) * 24.0;
	VERTEX += (UV * 2.0 - 1.0) * 24.0;
	modulation = COLOR;
}

vec3 blur_at(vec2 uv, float lod){
	vec2 offset = vec2(0.85) * exp2(lod) / vec2(textureSize(screen_tex, 0));
	vec3 sum = textureLod(screen_tex, uv, lod).rgb * 0.32;
	sum += textureLod(screen_tex, uv + offset, lod).rgb * 0.17;
	sum += textureLod(screen_tex, uv - offset, lod).rgb * 0.17;
	sum += textureLod(screen_tex, uv + vec2(offset.x,-offset.y), lod).rgb * 0.17;
	sum += textureLod(screen_tex, uv + vec2(-offset.x,offset.y), lod).rgb * 0.17;
	return sum;
}

void fragment(){
	vec2 p = point;
	vec2 q = extent - p;
	vec2 t = p / extent;
	float d = min(min(p.x,p.y),min(q.x,q.y));
	vec4 diagonals = vec4(p.x+p.y,q.x+p.y,q.x+q.y,p.x+q.y)-cuts;
	d = min(d, min(min(diagonals.x,diagonals.y),min(diagonals.z,diagonals.w))*0.7071);
	vec4 tint = mix(top_tint,low_tint,clamp(t.x*0.34+t.y*0.66,0.0,1.0));
	if (banner) {
		d = (extent.x-p.x-abs(p.y-140.0)*0.66)*0.8346;
		d = max(d, (350.0-p.x-0.13*max(p.y-360.0,0.0)));
		tint.a *= 1.0-smoothstep(440.0,920.0,p.y);
		float stripe = p.x + 0.66 * (p.y-140.0);
		tint.rgb += 0.065*vec3(1.0,0.8,0.7)*smoothstep(0.0,220.0,d);
		tint.rgb -= vec3(0.09,0.055,0.018)*(1.0-smoothstep(0.0,160.0,abs(stripe-358.0)));
		tint.rgb += vec3(0.11)*(1.0-smoothstep(0.0,1.5,abs(stripe-408.0)));
		tint.rgb += vec3(0.045)*smoothstep(408.0,409.0,stripe);
		tint.rgb += vec3(0.075)*(1.0-smoothstep(0.0,68.0,abs(d-46.0)));
	}
	float aa = max(0.6,fwidth(d)*0.56);
	float coverage = smoothstep(-aa,aa,d);
	float rim = 1.0-smoothstep(border+focus-aa,border+focus+aa,d);
	float glow = exp(-abs(d)*0.16);
	float hot = max(focus,strength);
	vec3 edge = mix(edge_tint.rgb,vec3(0.96,1.0,1.0),focus);
	vec3 halo = mix(edge_tint.rgb,vec3(0.22,1.0,1.0),focus);
	vec3 fill = mix(tint.rgb,mix(vec3(0.30,0.97,0.99),vec3(0.62,0.88,0.96),t.x),focus*(card?0.46:0.88));
	float alpha = mix(tint.a,0.84,focus);
	if(frost > 0.0){
		fill = mix(blur_at(SCREEN_UV, frost),fill,alpha);
		alpha = banner ? min(1.0,1.17*tint.a) : 0.99;
	}
	if(photo){
		vec2 ratio = extent * TEXTURE_PIXEL_SIZE;
		fill = texture(TEXTURE, (t-0.5)*ratio/max(ratio.x,ratio.y)+0.5).rgb;
		alpha = 1.0;
	} else {
		fill += vec3(0.12)*glow + vec3(0.06)*(1.0-smoothstep(0.0,8.0,p.y));
		fill += vec3(0.026)*sin(t.x*4.0+t.y*2.0);
	}
	vec3 glass = mix(fill,edge,rim);
	float opacity = banner ? alpha : mix(alpha,1.0,rim);
	vec3 outer = mix(vec3(0.09,0.38,0.5),halo,hot);
	float outer_alpha = glow * mix(0.10,0.80,hot);
	if (banner) { outer_alpha *= tint.a; }
	if (photo) { outer_alpha = 0.0; }
	if (quiet) {
		outer_alpha = 0.0;
		glass = mix(fill, edge_tint.rgb, rim);
	}
	COLOR = vec4(mix(outer,glass,coverage),mix(outer_alpha,opacity,coverage)) * modulation;
}
