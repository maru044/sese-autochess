shader_type canvas_item;
uniform int view = 1;
void fragment(){
	vec2 p = UV * vec2(1664.,936.);
	vec4 plate = texture(TEXTURE, UV);
	float edge = min(365.+p.y*.7, 548.-p.y*.62);
	edge = max(342.-.078*max(0.,p.y-332.),edge);
	float left = 1. - smoothstep(edge-6.,edge+2.,p.x);
	left *= 1.-smoothstep(735.,856.,p.y);
	// Keep plate lettering and the original beveled corners. Fade the baked backdrop,
	// not the live characters, between the title and the six registration buttons.
	float underlay=(1.-smoothstep(175.,369.,p.x))*(1.-smoothstep(705.,923.,p.y));
	left= max(left*(1.-smoothstep(253.,360.,p.y)),underlay);
	for(int j=0;j<6;j++){
		float cy=j==0 ? 278. : (j==1 ? 375. : 466.+84.5*float(j-2));
		vec2 b = (j<2) ? vec2(184.,36.5) : vec2(174.,33.);
		vec2 r = p - vec2(b.x,cy);
		float reach = b.x-23.;
		float d=max(max(abs(r.x)-reach,abs(r.y)-b.y),abs(r.x+r.y)-reach-b.y+26.);
		left=max(left,1.-smoothstep(1.,10.,d));
	}
	// The pointer baked into the V2 plate stays intact in the registration mode.
	left=max(left,1.-smoothstep(19.,28.,length(p-vec2(286.,408.))));
	vec2 q = abs(p - vec2(1392.,459.)) - vec2(236.,321.);
	float side = 1.-smoothstep(-1.,1.,max(max(q.x,q.y),q.x+q.y+26.));
	if (view==2) left=max(left,side);
	if (view==4) left=1.;
	COLOR=vec4(plate.rgb,left);
}