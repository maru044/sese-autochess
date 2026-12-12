shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// mode: perimeter, guidance, hit, badge, origin, frozen ground, zone centre, resolved cooldown, shatter.
instance uniform vec4 cue = vec4(0.0,0.0,0.0,0.0); // mode, family, progress, opacity
instance uniform vec4 hue : source_color = vec4(0.1,0.6,1.0,1.0);
instance uniform vec4 shine : source_color = vec4(0.65,0.99,1.0,1.0);
instance uniform float stack_count = 0.0; // distinct active layers; sword stores actions
instance uniform vec2 badge = vec2(0.0); // remaining ticks, not-yet-effective

float line(float d, float width, float aa) {
	return 1.0-smoothstep(width-aa,width+aa,abs(d));
}

float glyph(vec2 p,float family,float aa) {
	vec2 a = abs(p);
	float r = length(p);
	if (family < 0.5 || (family > 2.5 && family < 3.5)) {
		// A branched six-arm crystal.
		float angle = abs(mod(atan(p.y,p.x)+0.523599,1.047198)-0.523599);
		vec2 q = r*vec2(cos(angle),sin(angle));
		return max(line(q.y,0.063,aa),line(q.x-q.y-0.31,0.055,aa)*step(q.y,0.18))*step(r,0.61);
	}
	if (family < 1.5) {
		// Omen: four-point star with an orbital eye.
		float star = 1.0-smoothstep(0.73-aa,0.73+aa,sqrt(a.x)+sqrt(a.y));
		return max(star,line(length(vec2(p.x*0.77,p.y*1.46)),0.0,aa)+line(length(vec2(p.x*0.77,p.y*1.46))-0.43,0.047,aa));
	}
	if (family < 2.5) {
		// Defence break: a split shield with a diagonal fracture.
		float shield = max(max(a.x-0.43,p.y-0.41),-p.y+0.73*a.x-0.56);
		return max(line(shield,0.062,aa)*step(0.12,abs(p.x-p.y*0.42)),line(p.x-p.y*0.46,0.06,aa)*step(a.y,0.57));
	}
	if (family > 5.5 && family < 6.5) {
		// Pixel brackets around a descending notch.
		vec2 q = floor(a*12.0+0.5)/12.0;
		float bracket = step(0.39,max(q.x,q.y))*step(max(q.x,q.y),0.53)*step(min(q.x,q.y),0.30);
		return max(bracket,line(p.y-a.x+0.17,0.085,aa)*step(a.x,0.31));
	}
	if (family > 6.5 && family < 7.5) {
		float flame = length(vec2((p.x-0.08*sin(p.y*7.0))*(1.0+max(0.0,p.y)*3.0),p.y*0.78));
		float inside = length(vec2(p.x*1.8,(p.y+0.21)*1.06));
		return (1.0-smoothstep(0.39-aa,0.39+aa,flame))*smoothstep(0.16-aa,0.16+aa,inside);
	}
	if (family > 7.5 && family < 8.5) {
		float facet = a.x*1.38+a.y;
		return max(line(facet-0.61,0.06,aa),line(facet-0.28,0.07,aa));
	}
	if (family > 8.5 && family < 9.5) {
		float shield = max(max(a.x-0.43,p.y-0.41),-p.y+0.73*a.x-0.56);
		return max(line(shield,0.06,aa),line(p.y+a.x-0.17,0.085,aa)*step(a.x,0.26));
	}
	if (family > 9.5 && family < 10.5) {
		float drop = length(vec2(p.x*(1.0+max(0.0,p.y)*3.1),p.y*0.76));
		float crosshair = min(max(a.x-0.063,a.y-0.23),max(a.x-0.23,a.y-0.063));
		return max(line(drop-0.407,0.060,aa),1.0-smoothstep(-aa,aa,crosshair));
	}
	if (family > 47.5) {
		// Twin tongues of fire on the primed bow.
		vec2 fire=vec2(abs(p.x-p.y*0.27)-0.205,p.y);
		return 1.0-smoothstep(0.43-aa,0.43+aa,abs(fire.x)*2.95+abs(fire.y)*0.82);
	}
	if (family > 46.5) {
		float wing=abs(p.y-0.73*a.x+0.12);
		float plume=line(wing,0.107,aa)*step(a.x,0.54);
		return max(plume,line(p.y-0.73*a.x+0.41,0.074,aa)*step(a.x,0.38));
	}
	if (family > 45.5) {
		float hammer=max(abs(p.y-0.24)-0.144,a.x-0.44);
		float haft=max(a.x-0.086,abs(p.y+0.15)-0.32);
		return 1.0-smoothstep(-aa,aa,min(hammer,haft));
	}
	if (family > 44.5) {
		float note=line(p.y-a.x*0.65+0.075,0.085,aa)*step(a.x,0.46);
		return max(note,line(r-0.43,0.069,aa)*step(p.y,0.04));
	}
	if (family > 43.5) {
		float rim=max(a.x-p.y*0.17-0.41,abs(p.y)-0.34);
		float points=abs(abs(a.x-0.21)-0.21)*2.0;
		return max((1.0-smoothstep(-aa,aa,rim))*step(p.y+points,0.34),line(p.y+0.40,0.062,aa)*step(a.x,0.38));
	}
	if (family > 42.5) {
		float leaf=abs(p.x-0.48*p.y)*1.23+abs(p.y);
		return max(line(leaf-0.48,0.09,aa),line(p.x-0.48*p.y,0.049,aa)*step(a.y,0.46));
	}
	if (family > 41.5) {
		float tri=max(p.y-0.36,a.x*1.65-p.y-0.52);
		return max(line(tri,0.084,aa),line(p.y-a.x+0.025,0.065,aa)*step(a.x,0.20));
	}
	if (family > 40.5) {
		return line(a.x+a.y-0.47,0.085,aa);
	}
	if (family > 39.5) {
		return line(min(a.x,a.y),0.105,aa)*step(max(a.x,a.y),0.48);
	}
	if (family > 38.5) {
		float crest=line(p.y+a.x*0.64-0.35,0.081,aa)*step(a.x,0.49);
		return max(crest,line(p.x,0.093,aa)*step(a.y,0.48));
	}
	if (family > 37.5) {
		float mark=min(abs(p.y-0.62*p.x),abs(p.y+0.62*p.x));
		return max(line(mark,0.063,aa)*step(r,0.57),line(p.x,0.064,aa)*step(r,0.54));
	}
	if (family > 36.5) {
		float rose=0.44+0.10*cos(5.0*atan(p.y,p.x)-1.57);
		return max(line(r-rose,0.078,aa),line(min(a.x,a.y),0.074,aa)*step(max(a.x,a.y),0.24));
	}
	if (family > 35.5) {
		return smoothstep(0.45-aa,0.45+aa,length(p-vec2(0.19,0.13)))*(1.0-smoothstep(0.55-aa,0.55+aa,r));
	}
	if (family > 34.5) {
		return line(abs(p.x+0.74*a.y)-0.22,0.085,aa)*step(a.y,0.42);
	}
	if (family > 33.5) {
		float wing=line(p.y+0.64*a.x-0.30,0.09,aa)*step(a.x,0.53);
		return max(wing,line(p.y+0.64*a.x+0.10,0.08,aa)*step(a.x,0.35));
	}
	if (family > 32.5) {
		return max(line(a.x*1.65+a.y-0.55,0.094,aa),line(p.x,0.048,aa)*step(a.y,0.6));
	}
	if (family > 31.5) {
		float star=0.24+0.31*pow(abs(cos(atan(p.y,p.x)*2.0)),5.0);
		return 1.0-smoothstep(star-aa,star+aa,r);
	}
	if (family > 30.5) {
		float jet = min(abs(p.y-a.x*0.91+0.42),abs(p.y-a.x*0.91+0.05));
		return line(jet,0.085,aa)*step(a.x,0.51);
	}
	if (family > 29.5) {
		float axis = p.x-p.y*0.53;
		float leaf = abs(axis)*1.72+abs(p.y-0.14);
		return max(line(leaf-0.36,0.069,aa),line(axis,0.063,aa)*step(a.y,0.53));
	}
	if (family > 28.5) {
		float wing = abs(p.x*0.87-p.y*0.55)-0.18;
		return line(wing,0.109,aa)*step(r,0.52);
	}
	if (family > 27.5) {
		float flower = 0.38+0.135*cos(6.0*atan(p.y,p.x));
		return line(r-flower,0.087,aa);
	}
	if (family > 26.5) {
		float wing = length(vec2((a.x-0.28)*1.12,(a.y-0.18)-a.x*0.52));
		return max(1.0-smoothstep(0.17-aa,0.17+aa,wing),line(p.x,0.054,aa)*step(a.y,0.36));
	}
	if (family > 25.5) {
		float moon = smoothstep(0.43-aa,0.43+aa,length(p-vec2(0.135,0.125)))*(1.0-smoothstep(0.53-aa,0.53+aa,r));
		return max(moon,1.0-smoothstep(0.17-aa,0.17+aa,abs(p.x-0.18)+abs(p.y-0.19)));
	}
	if (family > 24.5) {
		float hands = min(max(a.x-0.06,abs(p.y-0.14)-0.19),max(abs(p.x-0.10)-0.16,a.y-0.065));
		return max(line(r-0.48,0.069,aa),1.0-smoothstep(-aa,aa,hands));
	}
	if (family > 23.5) {
		float head = length(vec2(p.x+0.155,(p.y+0.26)*1.18));
		float stem = max(abs(p.x-0.012)-0.068,abs(p.y-0.074)-0.39);
		float flag = max(abs(p.x-0.155)-0.18,abs(p.y+p.x*0.49-0.434)-0.081);
		return 1.0-smoothstep(-aa,aa,min(head-0.215,min(stem,flag)));
	}
	if (family > 22.5) {
		float blossom = 0.406+0.122*cos(5.0*atan(p.y,p.x)-1.57);
		return (1.0-smoothstep(blossom-aa,blossom+aa,r))*smoothstep(0.083,0.176,r);
	}
	if (family > 21.5) {
		float bolt = p.x-p.y*0.68-(p.y>0.0 ? -0.095 : 0.095);
		return max(line(bolt,0.12,aa)*step(a.y,0.51),line(p.y,0.080,aa)*step(a.x,0.25));
	}
	if (family > 20.5) {
		// Mask with two tapering eye cutouts.
		float shape=max(a.x-0.55,max(p.y-a.x*0.47-0.23,-p.y+a.x*0.59-0.46));
		float eye=max(abs(a.x-0.29)-0.151,abs(p.y-0.58*a.x+0.14)-0.091);
		return smoothstep(-aa,aa,eye)*(1.0-smoothstep(-aa,aa,shape));
	}
	if (family > 19.5) {
		return max(line(p.y-p.x*0.70,0.08,aa)*step(r,0.65),line(r-0.40,0.056,aa));
	}
	if (family > 18.5) {
		return line(abs(mod(p.x-0.44*p.y+0.156,0.312)-0.156),0.065,aa)*step(r,0.54);
	}
	if (family > 17.5) {
		// Spearhead converging on the defender.
		float point = line(p.y+a.x*1.30-0.44,0.083,aa)*step(a.x,0.39);
		float shaft = line(p.x,0.070,aa)*step(a.y,0.47);
		return max(max(point,shaft),line(p.y+0.30,0.058,aa)*step(a.x,0.29));
	}
	if (family > 16.5) {
		float petal = 0.36+0.14*cos(5.0*atan(p.y,p.x)+1.57);
		return max(line(r-petal,0.064,aa),1.0-smoothstep(0.07,0.15,r));
	}
	if (family > 15.5) {
		float blade = max(a.x*0.82 + max(p.y-0.34,0.0)*0.51-0.11,-0.19-p.y);
		float hilt = min(max(a.x-0.33,abs(p.y+0.16)-0.064),max(a.x-0.061,abs(p.y+0.33)-0.17));
		return 1.0-smoothstep(-aa,aa,min(hilt,blade));
	}
	if (family > 14.5) {
		float eye = a.y+0.96*p.x*p.x-0.315;
		return max(line(eye,0.062,aa),1.0-smoothstep(0.125-aa,0.125+aa,r));
	}
	if (family > 13.5) {
		float pair = abs(p.x-0.39*p.y)-0.18;
		return max(line(pair,0.072,aa)*step(a.y,0.405),line(p.y,0.066,aa)*step(a.x,0.48));
	}
	if (family > 12.5) {
		float lattice = line(a.x-a.y,0.076,aa)*step(r,0.57);
		return max(lattice,line(r-0.346,0.043,aa));
	}
	if (family > 11.5) {
		float zig = p.x-p.y*0.64+(p.y>0.0 ? -0.115 : 0.115);
		return max(line(zig,0.092,aa)*step(a.y,0.54),line(p.y,0.065,aa)*step(a.x,0.205));
	}
	if (family > 10.5) {
		float ear = max(a.x-0.48,p.y-0.16-a.x*0.90);
		float cat = max(ear,max(-p.y+0.39*a.x-0.48,a.y-0.53));
		float eyes = length(vec2(a.x-0.20,p.y+0.02));
		return max(line(cat,0.055,aa),1.0-smoothstep(0.08-aa,0.08+aa,eyes));
	}
	// Twin diamonds for a recipient, centre star for the diviner.
	float linked = line(abs(a.x-0.203)+a.y-0.355,0.074,aa);
	if (family < 4.5) {return linked;}
	return max(line(a.x+a.y-0.52,0.066,aa),1.0-smoothstep(0.17-aa,0.17+aa,r));
}

void fragment() {
	vec2 p = vec2(UV.x*2.0-1.0,1.0-UV.y*2.0);
	float t = cue.z;
	float family = cue.y;
	float r = length(p);
	float aa = clamp(fwidth(r)*0.65,0.006,0.105);
	vec3 dark = hue.rgb*0.24 + vec3(0.005,0.008,0.021);
	vec3 lit = shine.rgb;
	vec3 color = hue.rgb;
	float alpha = 0.0;
	if (cue.x < 0.5) {
		// Each outer side of a real grid cell has its own UVs.
		float y = abs(p.y);
		float core = 1.0-smoothstep(0.13,0.38,y);
		float tick = smoothstep(0.76,0.95,abs(p.x));
		float sweep = pow(0.5+0.5*cos(UV.x*6.28318-t*8.0+family),6.0);
		color = mix(dark,hue.rgb,1.0-smoothstep(0.31,0.68,y));
		color = mix(color,lit,core*(0.35+0.42*sweep+0.19*tick));
		alpha = (1.0-smoothstep(0.55,0.99,y))*(0.83+0.17*tick);
		if (family > 31.5 && family < 32.5) {
			// The dashed rose perimeter is allied range, not another hit zone.
			alpha *= step(0.36,fract(UV.x*2.0));
		}
		if (family > 6.5 && family < 8.5) {
			// Corner brackets for impacts, fine dashes for a candidate window.
			alpha *= (family < 7.5) ? smoothstep(0.18,0.32,abs(p.x)) : step(0.35,fract(UV.x*3.0));
		}
	} else if (cue.x < 1.5) {
		// Dim spine, white advancing drop and tapered coloured tail.
		float head = min(1.0,t*1.12);
		float dx = head-UV.x;
		float tail = step(-0.025,dx)*(1.0-smoothstep(0.0,0.68,dx));
		float y = abs(p.y);
		float width = 0.17+0.38*tail;
		float core = 1.0-smoothstep(0.02,width*0.48,y);
		float pulse = 1.0-smoothstep(0.05,0.35,length(vec2(dx*5.0,p.y*0.43)));
		color = mix(dark,hue.rgb,1.0-smoothstep(0.13,width+0.2,y));
		color = mix(color,lit*1.4,max(pulse,core*(0.35+0.65*tail)));
		alpha = max(pulse,(1.0-smoothstep(width*0.70,width+0.25,y))*(0.61+0.39*tail)*step(-0.02,dx));
		if (family>25.5 && family<26.5) {
			// Constellation: a single path, one glint per absorbed hit.
			float n = clamp(stack_count,1.0,5.0);
			float spike = abs(fract((dx+0.06)/0.12)-0.5)+0.39*y;
			float spark = (1.0-smoothstep(0.09,0.38,spike))*step(-0.06,dx)*step(dx,0.12*n-0.06);
			color=mix(color,lit*1.61,spark);
			alpha=max(alpha,spark);
		}
		if (family>18.5 && family<20.5) {
			// Frost: twin filaments. Thunder: a forked seam across a heavy blade.
			float ridge = family<19.5 ? abs(y-0.49) : abs(p.y-0.15*sin(UV.x*34.0+t*8.0));
			float blade = (1.0-smoothstep(0.03,0.135,ridge))*step(-0.02,dx);
			color=mix(color,lit*1.29,blade);
			alpha=max(alpha,blade*(family<19.5 ? 0.80 : 1.0));
		}
	} else if (cue.x<2.5 && family>37.5 && family<38.5) {
		// Keqing: rising stroke, returning slash and a vertical lightning seam.
		float n=max(1.0,stack_count);
		float pass=floor(min(n*t,n-0.001));
		float phase=fract(t*n);
		float angle=pass<0.5 ? 0.67 : (pass<1.5 ? -0.67 : 1.57);
		vec2 q=vec2(dot(p,vec2(cos(angle),sin(angle))),dot(p,vec2(-sin(angle),cos(angle))));
		q.x*=pass>0.5 ? -1.0 : 1.0;
		float bend=pass>1.5 ? 0.046*sin(q.x*20.0) : 0.17*(q.x*q.x-0.19);
		float spine=abs(q.y-bend);
		float width=(1.0-smoothstep(0.13,0.98,r))*(pass>1.5 ? 0.19 : 0.15);
		float sweep=1.0-smoothstep(-0.76,0.08,q.x-3.81*phase);
		float glint=1.0-smoothstep(0.0,0.32,r);
		float edge=line(spine,width,aa)*sweep*(1.0-smoothstep(0.76,1.0,r));
		color=mix(hue.rgb,lit*1.76,max(line(spine,width*0.32,aa),glint));
		alpha=max(edge,glint)*(1.0-smoothstep(0.61,1.0,phase));
	} else if (cue.x<2.5 && family>27.5 && family<29.5) {
		// One descending red seam for an actual execution, crossed cuts for
		// a double strike, a five-angle fan for the jade feather sequence.
		bool sever = stack_count<0.0;
		float n=max(1.0,stack_count);
		float pass=floor(min(n*t,n-0.001));
		float phase=fract(t*n);
		float angle=sever?1.57:(family<28.5 ? (pass<0.5?0.59:-0.59) : (pass-2.0)*0.54);
		vec2 q=vec2(dot(p,vec2(cos(angle),sin(angle))),dot(p,vec2(-sin(angle),cos(angle))));
		q.x*=sever || mod(pass,2.0)>0.5 ? -1.0 : 1.0;
		float spine=abs(q.y-(sever?0.0:(q.x*q.x-0.21)*0.24));
		float w=(1.0-smoothstep(0.09,0.98,r))*(sever?0.216:0.138);
		float sweep=1.0-smoothstep(-1.02,0.045,q.x-4.25*phase);
		float flare=1.0-smoothstep(0.0,0.42,r);
		float edge=line(spine,w,aa)*sweep*(1.0-smoothstep(0.72,1.0,r));
		color=mix(sever?vec3(1.0,0.015,0.067):hue.rgb,lit*1.56,max(line(spine,w*0.31,aa),flare));
		alpha=max(edge,flare)*(1.0-smoothstep(0.59,1.0,phase));
		if (sever) {
			float ring=line(r-(0.84-0.63*t),0.053,aa)*(1.0-smoothstep(0.54,1.0,t));
			alpha=max(alpha,ring);
		}
	} else if (cue.x < 2.5 && family>18.5 && family<20.5) {
		// Advance one crossing per received packet, never per damage modifier.
		float count = max(stack_count,1.0);
		float pass = floor(min(t*count,count-0.001));
		float age = fract(t*count);
		float slope = pass<0.5 ? 0.74 : (pass<1.5 ? -0.76 : 0.05);
		float y = p.y-slope*p.x-0.105*(pass-1.0);
		float x = p.x*(pass==1.0 ? -1.0 : 1.0);
		float edge = 1.0-smoothstep(0.28,0.94,abs(x));
		float sweep = 1.0-smoothstep(-0.91,0.17,x-3.7*age);
		float power = family<19.5 ? 0.13 : 0.245;
		float blade = line(y,power*edge,aa);
		float point = 1.0-smoothstep(0.01,0.43+0.26*age,r);
		color = mix(hue.rgb,lit*1.63,max(point,line(y,power*edge*0.38,aa)));
		alpha = max(blade*sweep*edge,point*0.87)*(1.0-smoothstep(0.52,1.0,age));
	} else if (cue.x < 2.5) {
		float ring = line(r-(0.38+0.48*t),0.054,aa);
		float star = glyph(p*1.23,family,aa);
		if (abs(family-37.0)<0.5 || abs(family-39.0)<0.5 || abs(family-44.0)<0.5 || abs(family-47.0)<0.5) {
			// An enemy hit must not look like a rose heal or allied ATK grant.
			star=line(abs(p.x)-abs(p.y),0.085,aa)*step(r,0.43);
		}
		if (family>21.5 && family<22.5 && stack_count>1.5) {
			// Ice and thunder share one rim and one physical bonus packet.
			star=max(glyph((p-vec2(0.265,0.0))*1.27,22.0,aa),glyph((p+vec2(0.265,0.0))*1.27,30.0,aa));
			if (p.x<0.0) {color=vec3(0.018,0.39,0.98);lit=vec3(0.27,0.91,1.0);}
		}
		float cut = smoothstep(0.22,0.65,abs(cos(atan(p.y,p.x)*4.0+0.33)));
		color = mix(color,lit*1.34,max(star,0.75*ring));
		alpha = max(ring*(0.20+0.80*cut),max(star,(1.0-smoothstep(0.05,0.54,r))*0.78));
		if (family>26.5 && family<27.5) {
			float hook=line(length(p-vec2(-0.13,0.11))-0.62,0.087,aa)*smoothstep(-0.65,0.18,p.x-p.y);
			alpha=max(alpha,hook);
		}
	} else if (cue.x<3.5 && abs(family-44.0)<0.5) {
		// Twelve seats around the crown are current activity, not buff strength.
		float seat=mod(atan(p.x,p.y)+6.283185,6.283185)*12.0/6.283185;
		float fill=step(floor(seat)+1.0,stack_count);
		float seats=line(r-0.737,0.122,aa)*smoothstep(0.045,0.21,min(fract(seat),1.0-fract(seat)));
		float crest=glyph(p*1.02,family,aa);
		color=mix(dark,lit*(0.29+1.03*fill),seats);
		color=mix(color,stack_count>=11.5?vec3(1.0,0.84,0.27):lit,crest);
		alpha=1.0-smoothstep(0.94-aa,0.94+aa,r);
	} else if (cue.x<3.5 && family>27.5 && family<29.5) {
		float n=family<28.5 ? 6.0 : 4.0;
		float a=mod(atan(p.y,p.x)+6.283185+3.141593/n,6.283185)*n/6.283185;
		float petal=length(vec2((fract(a)-0.5)*0.53,(r-0.51)*0.65));
		float painted=1.0-smoothstep(0.16-aa,0.16+aa,petal);
		float acquired=step(floor(a)+1.0,stack_count);
		color=mix(dark,lit*(0.27+acquired*0.93),painted);
		color=mix(color,lit*1.45,line(r-0.83,0.069,aa)*badge.y);
		alpha=1.0-smoothstep(0.92-aa,0.92+aa,r);
	} else if (cue.x < 3.5) {
		bool queued = badge.y>0.5;
		float disk = 1.0-smoothstep(0.83-aa,0.83+aa,r);
		float rim = line(r-0.746,0.055,aa);
		if (queued) {rim *= step(0.0,cos(atan(p.y,p.x)*8.0));}
		color = mix(dark,hue.rgb,queued?0.03:0.39);
		color = mix(color,lit,max(rim,glyph(p,family,aa)*(queued?0.53:1.0)));
		alpha = disk;
		// Crown pips count stacks; lower cream pips still mean time.
		float shown = min(stack_count,5.0);
		for(int j=0;j<5;j++) {
			if(float(j)<shown) {
				float x = (float(j)-(shown-1.0)*0.5)*0.297;
				float tip = 1.0-smoothstep(0.095,0.155,length(p-vec2(x,0.79)));
				alpha=max(alpha,tip);
				color=mix(color,lit*1.35,tip);
			}
		}
		for(int i=0;i<3;i++) {
			if(float(i)<badge.x) {
				float x = (float(i)-(badge.x-1.0)*0.5)*0.39;
				float pip = 1.0-smoothstep(0.084,0.15,length(p-vec2(x,-0.8)));
				alpha=max(alpha,pip);
				color=mix(color,vec3(1.0,0.97,0.84),pip);
			}
		}
	} else if (cue.x > 7.5) {
		// Show the removed glyph intact first. Break it in four and scatter out.
		float split=smoothstep(0.23,0.93,t);
		vec2 drift=sign(p)*vec2(0.30,0.25)*split;
		vec2 q=p-drift;
		float mask=step(0.0,min(q.x*p.x,q.y*p.y));
		float ring=line(length(q)-0.66,0.068,aa);
		float mark=glyph(q,family,aa);
		color=mix(dark,lit*1.53,max(ring,mark));
		alpha=mask*max(max(ring,mark),(1.0-smoothstep(0.59,0.68,length(q)))*0.83);
	} else if (cue.x > 6.5) {
		float arc = line(r-0.79,0.076,aa)*smoothstep(-0.8,0.5,cos(atan(p.y,p.x)*2.0+t*11.0));
		color=mix(dark,lit*1.35,max(arc,glyph(p,25.0,aa)));
		alpha=max(arc,1.0-smoothstep(0.61,0.73,r));
	} else {
		float a = atan(p.y,p.x);
		float seal = glyph(p*1.20,family,aa);
		float six = pow(abs(cos(a*3.0)),7.0);
		float orbit = line(r-0.64,0.034,aa);
		float arc = line(r-0.81,0.031,aa)*smoothstep(0.20,0.54,cos(a*4.0+t*4.1));
		float petals = line(r-0.54-0.31*six,0.05,aa)*six;
		color = mix(hue.rgb,lit,max(seal,0.71*arc));
		alpha = max(max(orbit,arc),max(seal,0.64*(1.0-smoothstep(0.05,0.48,r))));
		if (family>7.5 && family<8.5) {
			float facet=abs(p.x)*1.24+abs(p.y);
			float diamond=1.0-smoothstep(0.54-aa,0.54+aa,facet);
			alpha=max(diamond,arc);
			color=mix(dark,lit,max(0.82*arc,1.0-smoothstep(0.28,0.46,facet)));
		}
		if (abs(family-46.0)<0.5 && cue.x>5.5) {
			float radius=0.24+0.66*smoothstep(0.0,0.66,t);
			float sweep=line(r-radius,0.054,aa);
			float facets=pow(abs(cos(a*4.0-t*6.0)),4.0);
			float inside=line(r-(radius-0.16),0.056,aa)*step(0.5,stack_count);
			alpha=max(sweep*(0.59+0.41*facets),inside);
			color=mix(hue.rgb,lit*1.41,max(facets,inside));
			if (stack_count>0.5) {color=mix(color,vec3(1.0,0.68,0.21),inside*0.89);}
		} else if (family>33.5 && cue.x>5.5) {
			float wave=line(r-(0.15+t*0.78),0.061,aa);
			float ridges=smoothstep(0.08,0.75,abs(cos(a*(family<35.0?3.0:4.0)+t)));
			alpha=wave*(0.29+0.71*ridges);
			color=mix(hue.rgb,lit,ridges);
		} else if (family>27.5 && family<28.5 && cue.x>5.5) {
			float fold=line(r-(0.98-t*0.86),0.047,aa);
			alpha=fold*(0.34+0.66*six);
			color=mix(hue.rgb,lit,fold*six);
		} else if (((family > 13.5 && family < 14.5) || (family > 22.5 && family < 23.5)) && cue.x > 5.5) {
			float wave=line(r-(0.19+t*0.70),0.056,aa);
			alpha=max(seal*0.41,wave*(0.42+0.58*six));
			color=mix(hue.rgb,lit,wave);
		} else if (cue.x > 4.5) {
			alpha = max(max(orbit,petals),max(seal,0.25*(1.0-smoothstep(0.15,0.91,r))));
		}
	}
	ALBEDO = color;
	ALPHA = clamp(alpha*cue.w,0.0,1.0);
}
