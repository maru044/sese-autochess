shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// UV-less local island geometry: sample in shop metres, not a screen projection.
// R = limestone, G = oak fibres, B = high-frequency roughness (all linear).
uniform sampler2D surface_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color;
uniform int finish = 0; // 0 limestone, 1 paving, 2 coffer lip, 3 oak, 4 bronze, 5 fascia behind sign
uniform float grain = 0.30;
uniform vec4 warm_bounce : source_color;
varying vec3 meter;
varying vec3 shop_n;

vec3 cabinet_frame(vec3 v) {
	return vec3(dot(v.xz,vec2(-0.8660254,0.5)),v.y,dot(v.xz,vec2(0.5,0.8660254)));
}
void vertex(){
	meter = cabinet_frame((MODEL_MATRIX * vec4(VERTEX,1.)).xyz - vec3(40.05,0.,28.05));
	shop_n = cabinet_frame(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment(){
	vec3 n=normalize(shop_n);
	vec3 w=pow(abs(n),vec3(4.));
	w/=max(w.x+w.y+w.z,.001);
	vec3 p=meter;
	vec3 m = texture(surface_map,p.xy/vec2(1.49,1.06)).rgb*w.z +
			 texture(surface_map,p.xz/vec2(1.49,1.06)).rgb*w.y +
			 texture(surface_map,p.zy/vec2(1.49,1.06)).rgb*w.x;
	vec3 base=tint.rgb;
	vec3 glow=warm_bounce.rgb;
	float surf=m.r-.50;
	float rough=.76;
	float metal=0.;
	if (finish==3 || finish==4){
		vec2 q = p.xy;
		if (finish==4) q=q.yx;
		float h=texture(surface_map,q/vec2(1.8,0.75)).g-.50;
		surf=h;
		if (finish==3){
			// Edge darkening in the narrow grooves of the bent timber skirt.
			float line=p.x*5.5;
			float aa=max(fwidth(line),.0001);
			float seam=(1.-smoothstep(0.005,0.011+aa,abs(fract(line+0.5)-0.5)))*min(1.,0.018/aa);
			base*=1.-.28*seam;
			// Spill at the lip of each transom recess, under the arch.
			float off=p.x-clamp(round((p.x-.87)/.62),0.,2.)*.62-.87;
			float dt=length(vec2(off,(p.y-3.86)*1.35));
			glow+=vec3(.93,.32,.03)*exp(-dt*8.0);
			rough=.58;
		}else{
			metal=.24;
			rough=.43;
		}
	}
	if (finish==2) {
		float underside = smoothstep(.35,.88,-n.y);
		base=mix(base,vec3(.43,.184,.062),underside);
		surf=mix(surf,m.g-.50,underside);
		glow+=vec3(.095,.036,.009)*underside;
	}
	if (finish==1) {
		// Recess the riser below each nosing, expose the tread and bevel.
		float up=smoothstep(.08,.84,n.y);
		float lip=clamp((1.3844-p.y)/.15,0.,6.);
		float pocket=smoothstep(.32,.94,fract(lip));
		base*=mix(.872-.13*pocket,1.,up);
	}
	if (finish==5) {
		// Fixed luminous annulus on the curved plaster. Radius matches actual brass edge.
		vec2 dc=(p.xy-vec2(3.32,3.0744))*vec2(1.079,1.);
		float dr=abs(length(dc)-.445);
		float face=smoothstep(.42,.60, -n.z);
		glow+=face*(vec3(.80,.318,.026)*exp(-dr*9.)+vec3(.37,.131,.008)*exp(-dr*2.75));
	}
	float tone=1.+surf*grain;
	ALBEDO=base*tone;
	EMISSION=glow*tone;
	METALLIC=metal;
	ROUGHNESS=clamp(rough+(m.b-.50)*.18,.20,.98);
	// A shallow relief works on curved meshes with no tangent or UV set.
	vec3 dx=dFdx(VERTEX), dy=dFdy(VERTEX);
	vec3 a=cross(dy,NORMAL), b=cross(NORMAL,dx);
	float det=dot(dx,a);
	vec3 grad=sign(det)*(dFdx(surf)*a+dFdy(surf)*b);
	NORMAL = normalize(NORMAL-0.00065*grain*grad/max(abs(det),.0000001));
}
