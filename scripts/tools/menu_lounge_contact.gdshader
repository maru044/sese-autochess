shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;
uniform vec3 anchors[12];
uniform vec3 spans[12];
uniform int count;
varying vec3 world;
void vertex() { world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz; }
void fragment(){
	if (world.y>4.53 || world.y<3.98 || world.x<63.9 || world.x>67.6 
			|| world.z<56.5 || world.z>58.5) discard;
	float sum=0.;
	for(int i=0;i<count;i++){
		vec3 v = world-anchors[i];
		vec2 u = v.xz/spans[i].xy;
		float fade=1.-smoothstep(.02,.11,abs(v.y));
		sum+=spans[i].z*fade*exp(-dot(u,u)*2.4);
	}
	if(sum<.002) discard;
	ALBEDO=vec3(.046,.015,.026);
	ALPHA=min(sum,.66);
}