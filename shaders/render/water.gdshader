// Shallow-water surface, cartoon look.
// Colour by sim depth (clear cyan at the edge -> turquoise -> deep blue) composited
// over the refracted screen (the sand with its caustics), salt-like foam bubbles from the
// foam particles, a crisp line along every waterline, flow-advected ripple
// normals, a stylized sky reflection and a hard toon sun glint.
// Built-in specular / sky radiance is off (SPECULAR = 0) so the water never washes
// out to white; the surface converges to the background pixel as depth -> 0.
shader_type spatial;
render_mode depth_draw_always, cull_back;

#include "res://shaders/render/beach_common.gdshaderinc"
#include "res://shaders/render/sky_reflection.gdshaderinc"

// Animation clock: rendered frames / 60 in fixed and recorded runs (main.gd),
// so moving patterns do not jitter when frames take uneven wall time.
global uniform float anim_time;
uniform sampler2D water_tex : filter_linear, repeat_disable; // w, hu, hv, hs
uniform sampler2D bed_tex : filter_linear, repeat_disable;   // Bed height at cell center
uniform sampler2D fx_tex : filter_linear, repeat_disable;    // foam, prev w, stranded, aeration
uniform sampler2D foam_tex : filter_linear, repeat_disable;  // foam bubble splats, 1 cm (size 0..1)
uniform sampler2D lace_tex : filter_linear_mipmap, repeat_enable;   // cellular F2-F1
uniform sampler2D ripple_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain_tex : filter_linear_mipmap, repeat_enable;  // phase noise
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D sky_panorama : source_color, filter_linear_mipmap, repeat_enable;
uniform float sky_yaw = 0.07;
uniform float sky_panorama_strength : hint_range(0.0, 0.25) = 0.0;
uniform bool mirror_far_ocean = false;
uniform vec2 far_mirror_range = vec2(38.0, 270.0);
uniform vec3 water_fog_color : source_color = vec3(0.698, 0.871, 0.957);
uniform float water_fog_energy = 1.0;
uniform float water_fog_density = 0.002;
uniform float size = 20.48;
uniform float texel = 0.04;

uniform vec3 edge_color : source_color = vec3(0.561, 0.953, 0.894);   // #8FF3E4
uniform vec3 turquoise : source_color = vec3(0.106, 0.749, 0.776);    // #1BBFC6
uniform vec3 mid_blue : source_color = vec3(0.086, 0.565, 0.784);     // #1690C8
uniform vec3 deep_blue : source_color = vec3(0.051, 0.373, 0.627);    // #0D5FA0
uniform vec3 sky_zenith : source_color = vec3(0.498, 0.827, 1.0);     // #7FD3FF
uniform vec3 sky_horizon : source_color = vec3(0.839, 0.953, 1.0);    // #D6F3FF
uniform vec3 foam_color : source_color = vec3(1.0);
uniform vec3 absorption = vec3(5.0, 2.0, 1.3);  // per metre: reds die first
uniform float refraction = 0.05;
uniform float max_reflection = 0.3;
uniform float shallow_body = 0.18;
uniform vec3 water_tint = vec3(0.65, 0.95, 1.3); // transmitted light: a cyan push (stylized)
uniform float ripple_strength = 0.35;
uniform float silt_tint = 1.5;
uniform float aer_gain = 0.35;
uniform float bubble_cut = 0.3;   // splat value where a bubble starts (higher = smaller bubbles)
uniform float line_px = 2.5;      // waterline width in pixels
uniform bool draw_waterline = true;
uniform vec4 water_contacts[12]; // world XZ, birth time, wave amplitude in metres
uniform int water_contact_count = 0;
uniform vec4 water_contact_bounds;
uniform float water_contact_gain : hint_range(1.0, 2.5) = 1.0;
uniform vec4 waves[4];            // amplitude, period, phase, direction
uniform float offshore_depth = 0.9;
uniform float ocean_tide = 0.0;
uniform sampler2D spa_water_mask : filter_nearest, repeat_disable;
uniform vec4 spa_water_bounds = vec4(0.0);
uniform float ocean_blend_width = 1.85;
uniform bool use_common_bed = false;
uniform float offshore_shimmer = 1.0;
uniform float sim_time = 0.0;
uniform float ramp = 1.0;

varying vec2 world_xz;
varying float v_depth;
varying float v_foam;
varying float v_crest;

float eta(vec2 xz) { return textureLod(water_tex, xz / size, 0.0).r; }

float local_water(vec2 p) {
	float inset = min(min(p.x, size - p.x), min(p.y, size - p.y));
	return smoothstep(2.0 * texel, ocean_blend_width, inset);
}

vec3 open_water(vec2 p) {
	vec3 wave = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		vec4 term = waves[i];
		float omega = TAU / max(term.y, 0.1);
		float k = omega * omega / (9.81 * sqrt(tanh(omega * omega * offshore_depth / 9.81)));
		vec2 direction = vec2(sin(term.w), cos(term.w));
		float phase = omega * sim_time - k * dot(direction, p) + term.z;
		wave.x += term.x * sin(phase);
		wave.yz -= term.x * k * cos(phase) * direction;
	}
	return wave * ramp;
}

float linear_depth(float raw, vec2 suv, mat4 inv_proj) {
	vec4 v = inv_proj * vec4(suv * 2.0 - 1.0, raw, 1.0);
	return -v.z / max(v.w, 1e-6);
}

// Each contact sends a damped packet of crests and troughs across the solved surface.
// Use the same height field and its radial derivative for geometry and lighting.
vec3 contact_wave(vec2 p, float depth) {
	if (water_contact_count == 0 || depth <= 0.006
		|| any(lessThan(p, water_contact_bounds.xy)) || any(greaterThan(p, water_contact_bounds.zw))) {
		return vec3(0.0);
	}
	vec3 wave = vec3(0.0);
	for (int i = 0; i < water_contact_count; i++) {
		vec4 contact = water_contacts[i];
		float age = anim_time - contact.z;
		if (age <= 0.0 || age >= 3.0) continue;
		vec2 offset = p - contact.xy;
		float radius = sqrt(dot(offset, offset) + 0.0025);
		float front = radius - (0.16 + 1.12 * age);
		float width = 0.30 + 0.11 * age;
		if (abs(front) >= width * 2.0) continue;
		float s = front / width;
		float fade = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(2.1, 3.0, age));
		float envelope = contact.w * fade * exp(-2.0 * s * s - 0.80 * age);
		// The leading crest and two flanking troughs fit the 16 cm island grid.
		float phase = front * 9.2;
		float shape = cos(phase) - 0.14;
		float slope = -9.2 * sin(phase) - shape * (4.0 * s / width);
		wave += envelope * vec3(shape, slope * offset / radius);
	}
	// Rising water cannot run across dry sand via the visual wave layer. Compress
	// the sum smoothly in the thin swash so troughs stay above the local bed.
	wave *= smoothstep(0.006, 0.058, depth) * water_contact_gain;
	float depth_fraction = min(0.75, 0.56 * sqrt(water_contact_gain));
	float limit = min(0.060 * water_contact_gain, depth * depth_fraction);
	float height = tanh(wave.x / limit);
	return vec3(limit * height, wave.yz * (1.0 - height * height));
}

void vertex() {
	world_xz = VERTEX.xz;
	vec2 uv = world_xz / size;
	float w = textureLod(water_tex, uv, 0.0).r;
	float b = textureLod(bed_tex, uv, 0.0).r;
	float h = max(w - b, 0.0);
	// Dry cells tuck under the sand; wet cells ride the free surface.
	float solved_height = mix(b - 0.03, w, smoothstep(0.0, 0.004, h)) + contact_wave(world_xz, h).x;
	VERTEX.y = mix(ocean_tide + open_water(world_xz).x, solved_height, local_water(world_xz));
}

void fragment() {
	// The spa supplies its own calm surface at the same mean elevation.
	if (all(greaterThan(spa_water_bounds.zw, vec2(0.0)))) {
		vec2 spa_uv = (world_xz - spa_water_bounds.xy) / spa_water_bounds.zw;
		if (all(greaterThanEqual(spa_uv, vec2(0.0))) && all(lessThan(spa_uv, vec2(1.0)))) {
			if (texture(spa_water_mask, spa_uv).r > 0.5) discard;
		}
	}
	vec2 uv = world_xz / size;
	vec4 q = texture(water_tex, uv);
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 unprojected = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec3 behind = (INV_VIEW_MATRIX * vec4(unprojected.xyz / max(unprojected.w, 1e-6), 1.0)).xyz;
	float surface_y = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y;
	float geo_depth = raw_depth > 0.0 ? max(surface_y - behind.y, 0.0) : 6.0;
	float local = local_water(world_xz);
	float solved_bed = texture(bed_tex, uv).r;
	float solved_depth = max(q.r - solved_bed, 0.0);
	vec3 contact = contact_wave(world_xz, solved_depth);
	float h = mix(geo_depth, solved_depth + contact.x, local);
	if (use_common_bed) {
		// The water mesh can cross a steep dry bank when its triangles sample a
		// different grid. In the simulation domain, only wet cells have water.
		if (local > 0.999 && solved_depth <= 0.0008) discard;
		h = max(surface_y - mix(ocean_tide - offshore_depth, solved_bed, local), 0.0);
	}
	float depth_per_pixel = fwidth(h);
	if (h < 0.0008) discard;
	v_depth = h;
	float shore = smoothstep(0.0008, 0.006, h);
	vec4 fx = texture(fx_tex, uv);

	// Sim normal (4 cm finite differences) + flow-advected ripples.
	float e = texel;
	float hx = eta(world_xz + vec2(e, 0.0)) - eta(world_xz - vec2(e, 0.0));
	float hz = eta(world_xz + vec2(0.0, e)) - eta(world_xz - vec2(0.0, e));
	vec3 offshore = open_water(world_xz);
	vec2 wave_slope = mix(offshore.yz, vec2(hx, hz) / (2.0 * e), local);
	float contact_detail = 0.0;
	if (water_contact_count > 0) {
		float surface_footprint = max(length(dFdx(world_xz)), length(dFdy(world_xz)));
		contact_detail = local * (1.0 - smoothstep(0.055, 0.20, surface_footprint));
		wave_slope += contact.yz * contact_detail;
	}
	if (use_common_bed && local > 0.0 && local < 1.0) {
		vec2 blend_slope = vec2(
			local_water(world_xz + vec2(e, 0.0)) - local_water(world_xz - vec2(e, 0.0)),
			local_water(world_xz + vec2(0.0, e)) - local_water(world_xz - vec2(0.0, e))
		) / (2.0 * e);
		wave_slope += (q.r + contact.x - ocean_tide - offshore.x) * blend_slope;
	}
	vec3 n = normalize(vec3(-wave_slope.x, 1.0, -wave_slope.y));
	vec2 vel = q.gb / max(h, 0.01) * smoothstep(0.002, 0.01, h) * local;
	float sp = length(vel);
	vec2 disp = vel * 0.8;
	disp *= min(length(disp), 0.3) / max(length(disp), 1e-5);
	float phase = texture(grain_tex, world_xz / 7.3).r;
	float t = anim_time * 0.6 + phase;
	vec3 rn = flow_normal(ripple_tex, world_xz, 0.9, disp, t);
	vec3 rn2 = flow_normal(ripple_tex, world_xz * 1.0 + 3.1, 2.3, disp * 0.5, t * 0.7 + 0.3);
	float mids = 1.0 - smoothstep(28.0, 240.0, length(VERTEX));
	float ramt = ripple_strength * mix(0.6 * mids, 0.35 + 0.65 * clamp(sp, 0.0, 1.0), local) * shore;
	n = normalize(n + vec3(rn.x + rn2.x * 0.6, 0.0, rn.y + rn2.y * 0.6) * ramt);
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;

	// Refraction with a depth test against geometry in front of the water.
	float frag_ld = -VERTEX.z;
	vec2 refraction_slope = NORMAL.xz;
	float refraction_depth = clamp(h / 0.1, 0.0, 1.0);
	if (use_common_bed) {
		vec3 view_up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
		refraction_slope = (NORMAL.xy - view_up.xy) * vec2(1.0, -1.0);
		refraction_depth = smoothstep(0.014, 0.19, h);
	}
	vec2 ruv = SCREEN_UV + refraction_slope * refraction * refraction_depth * shore;
	ruv = clamp(ruv, vec2(0.001), vec2(0.999));
	float refr_ld = linear_depth(texture(depth_tex, ruv).r, ruv, INV_PROJECTION_MATRIX);
	float aer = fx.a * aer_gain * local;
	float blur = aer * 2.5 * shore;
	vec3 under;
	if (use_common_bed) {
		float original_ld = linear_depth(raw_depth, SCREEN_UV, INV_PROJECTION_MATRIX);
		float clear = smoothstep(0.012, 0.11, refr_ld - frag_ld);
		clear *= 1.0 - smoothstep(0.06, 0.29, abs(refr_ld - original_ld));
		under = mix(textureLod(screen_tex, SCREEN_UV, blur).rgb, textureLod(screen_tex, ruv, blur).rgb, clear);
		// Use the undisplaced ray for absorption so a different refraction
		// tap can't produce a sudden stripe of shallower or deeper color.
		refr_ld = original_ld;
	} else {
		if (refr_ld < frag_ld) {
			ruv = SCREEN_UV;
			refr_ld = linear_depth(raw_depth, SCREEN_UV, INV_PROJECTION_MATRIX);
		}
		under = textureLod(screen_tex, ruv, blur).rgb;
	}

	// Absorption along the (vertical) sim depth, scattered colour by depth bands.
	float nv = clamp(dot(VIEW, NORMAL), 0.0, 1.0);
	float path = min(h / max(nv, 0.33), max(refr_ld - frag_ld, 0.0) / max(normalize(VERTEX).z * -1.0, 0.2));
	vec3 trans = exp(-absorption * path);
	vec3 scat = mix(edge_color, turquoise, smoothstep(0.0, 0.18, h));
	scat = mix(scat, mid_blue, smoothstep(0.25, 0.6, h));
	scat = mix(scat, deep_blue, smoothstep(0.6, 1.0, h));
	// Suspended sand clouds the water a little; aeration makes it pale, never white.
	float silt = clamp(q.a / max(h, 0.01) * silt_tint, 0.0, 0.12) * local;
	scat = mix(scat, vec3(0.85, 0.80, 0.62), silt);
	trans *= 1.0 - silt * 0.6;
	scat = mix(scat, vec3(0.60, 0.95, 0.92), aer * 0.35);
	trans *= 1.0 - aer * 0.3;
	// Even very thin water gets a little cyan body colour so puddles read as water.
	vec3 opac = max(1.0 - trans, vec3(shallow_body * smoothstep(0.001, 0.015, h)));
	vec3 col = under * (1.0 - opac) * mix(vec3(1.0), water_tint, shore) + scat * opac;

	// Stylized sky reflection, capped.
	vec3 r = reflect(-VIEW, NORMAL);
	vec3 rw = (INV_VIEW_MATRIX * vec4(r, 0.0)).xyz;
	vec3 sky = mix(sky_horizon, sky_zenith, smoothstep(0.0, 0.6, rw.y));
	float fres = 0.018 + max_reflection * pow(1.0 - nv, 4.0);
	// A broad reflection on the raised part of the packet reads against caustics.
	// Keep it transparent and tied to the summed surface rather than each ring.
	float contact_crest = smoothstep(0.0015, 0.024, contact.x) * contact_detail;
	float contact_trough = smoothstep(0.0015, 0.023, -contact.x) * contact_detail;
	float contact_reflection = contact_crest * mix(0.15, 0.22, 1.0 - nv);
	col = mix(col, sky, (min(fres, max_reflection) + contact_reflection) * shore);
	col *= 1.0 - 0.075 * contact_trough * shore;
	col = mix(under, col, shore);
	float view_distance = length(VERTEX);
	col = far_sea(col, h, view_distance);
	if (sky_panorama_strength > 0.0 && h > 0.15 && view_distance < 290.0) {
		// Keep broad cloud shapes soft, readable, and wave-warped; avoid sharp mirror edges.
		vec3 cloud_normal = normalize(mix(vec3(0.0, 1.0, 0.0), n, 0.36));
		vec3 world_view = mat3(INV_VIEW_MATRIX) * VIEW;
		vec3 cloud_ray = reflect(-world_view, cloud_normal);
		float angle = 1.0 - clamp(dot(world_view, cloud_normal), 0.0, 1.0);
		float fresnel = mix(0.22, 0.96, angle * angle * angle);
		float weight = clamp(sky_panorama_strength * 1.55, 0.0, 0.46) * fresnel * smoothstep(0.15, 0.90, h)
			* smoothstep(-0.015, 0.035, cloud_ray.y) * (1.0 - smoothstep(110.0, 290.0, view_distance));
		vec3 clouds = sample_sky_reflection(sky_panorama, cloud_ray, sky_yaw, 3.0);
		col = mix(col, clouds * vec3(0.84, 0.94, 1.02), weight);
	}
	// Fade the far ocean into a deep cobalt sea with readable soft cloud reflection
	// and a shared narrow atmospheric horizon mist band matching summer_sky.gdshader.
	float atmosphere = 1.0 - exp(-water_fog_density * view_distance);
	vec3 atmospheric_color = water_fog_color * water_fog_energy;
	FOG = vec4(atmospheric_color, atmosphere);
	if (mirror_far_ocean && view_distance > far_mirror_range.x && h > 0.55) {
		// Inverse distance keeps the gradient spread out at a grazing camera angle.
		float mirror = (1.0 - smoothstep(1.0 / far_mirror_range.y, 1.0 / far_mirror_range.x, 1.0 / view_distance))
			* smoothstep(0.55, 1.15, h);
		vec3 world_view = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
		vec3 mirror_normal = normalize(mix(vec3(0.0, 1.0, 0.0), n, mix(0.28, 0.05, mirror)));
		vec3 mirror_ray = reflect(-world_view, mirror_normal);
		float blur_lod = mix(3.0, 3.9, mirror);
		vec3 blurred_ref = sample_sky_reflection(sky_panorama, mirror_ray, sky_yaw, blur_lod);
		vec3 eye_dir = -world_view;
		vec3 blurred_horizon = sample_sky_reflection(sky_panorama, normalize(vec3(eye_dir.x, 0.03, eye_dir.z)), sky_yaw, 4.0);
		vec3 horizon_mist = mix(vec3(0.46, 0.74, 0.92), blurred_horizon * vec3(0.88, 0.95, 1.02), 0.42);
		vec3 deep_sea = mix(vec3(0.042, 0.22, 0.47), vec3(0.022, 0.18, 0.39), smoothstep(0.0, 0.12, -eye_dir.y));
		vec3 tinted_ref = mix(deep_sea, blurred_ref * vec3(0.72, 0.88, 1.0), 0.42);
		float sea_mist = exp(-abs(eye_dir.y) * 58.0) * 0.88;
		vec3 reflected = mix(tinted_ref, horizon_mist, sea_mist);
		float remaining_haze = atmosphere * (1.0 - mirror);
		float coverage = remaining_haze + mirror;
		FOG = vec4((atmospheric_color * remaining_haze + reflected * mirror) / max(coverage, 1e-6), coverage);
	}
	float bands = sin(world_xz.y * 1.34 + world_xz.x * 0.09 - anim_time * 1.75
		+ sin(world_xz.x * 0.45 + anim_time * 0.43) * 0.8);
	float broken = sin(world_xz.x * 0.57 + world_xz.y * 0.19 + anim_time * 0.44);
	float shimmer = pow(max(bands, 0.0), 6.0) * mix(0.13, 1.0, smoothstep(-0.4, 0.82, broken));
	float detail = (1.0 - smoothstep(75.0, 210.0, length(VERTEX))) * (1.0 - local);
	col += offshore_shimmer * detail * (0.017 * bands + shimmer * 0.11) * vec3(0.25, 0.7, 1.0) * smoothstep(0.18, 1.1, h);

	// Foam: salt-like bubbles from the foam particles (1 cm splats that ride the
	// flow, shrink and pop), so dense breaking foam reads as a white band that frays into
	// specks and streaks (foam_bubbles: box-filtered when a pixel is bigger than a bubble).
	float foam = 0.0;
	if (local > 0.001) foam = foam_bubbles(foam_tex, world_xz, size, bubble_cut) * local;
	float curvature = (4.0 * q.r
		- eta(world_xz + vec2(e, 0.0)) - eta(world_xz - vec2(e, 0.0))
		- eta(world_xz + vec2(0.0, e)) - eta(world_xz - vec2(0.0, e))) / (e * e);
	v_crest = smoothstep(0.035, 0.24, curvature) * smoothstep(0.005, 0.065, q.r)
		* smoothstep(0.025, 0.14, h) * local;
	float cuts = texture(grain_tex, world_xz * vec2(0.78, 0.21)).r;
	float white_crest = smoothstep(0.43, 0.62, v_crest * mix(0.45, 1.12, cuts));
	foam = max(foam, white_crest * 0.85 * (1.0 - smoothstep(22.0, 39.0, length(VERTEX))));
	if (draw_waterline) {
		float fpx = length(fwidth(world_xz));
		float edge_visibility = 1.0 - smoothstep(0.02, 0.06, fpx);
		float line = 1.0 - smoothstep(0.0, max(line_px * depth_per_pixel, 0.00001), h - 0.0009);
		foam = max(foam, line * 0.95 * edge_visibility);
	}
	foam = clamp(foam, 0.0, 1.0);
	v_foam = foam;

	EMISSION = col * (1.0 - foam);
	ALBEDO = foam_color * foam;
	ROUGHNESS = 0.8;
	SPECULAR = 0.0;
}

void light() {
	// Foam: soft diffuse (ALBEDO is zero elsewhere).
	float d = toon_ramp(dot(NORMAL, LIGHT)) * ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (mix(0.65, 1.0, d) * (LIGHT_IS_DIRECTIONAL ? 1.0 : ATTENUATION));
	// Hard-edged toon glint on open water.
	vec3 hv = normalize(LIGHT + VIEW);
	float g = pow(max(dot(NORMAL, hv), 0.0), 2500.0);
	float glint = smoothstep(0.5, 0.6, g) * (1.0 - v_foam) * smoothstep(0.004, 0.02, v_depth);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * glint * 0.8;
	float backlight = pow(max(dot(-VIEW, LIGHT), 0.0), 3.0);
	SPECULAR_LIGHT += vec3(0.09, 0.48, 0.39) * LIGHT_COLOR * (v_crest * backlight * (1.0 - v_foam) * 0.52);
}
