#ifdef GRASS_SINGLE_SIDED_GEOMETRY
render_mode cull_disabled, depth_prepass_alpha, diffuse_burley, alpha_to_coverage;
#else
render_mode cull_back, depth_prepass_alpha, diffuse_burley, alpha_to_coverage;
#endif

#include "res://assets/vegetation/shaders/grass_interaction.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 color_tint : source_color = vec4(1.0);
// A shared palette can recolor the same texture without painting new species.
// Grass gets a little per-blade overlap from MultiMesh custom data; each tree
// gets a restrained per-instance tint through GeometryInstance3D.
uniform bool use_biome_palette = false;
uniform bool use_multimesh_color_data = false;
uniform bool use_instance_grass_palette = false;
uniform sampler2D biome_noise_texture : repeat_enable, filter_linear;
uniform vec4 palette_dry : source_color = vec4(1.0);
uniform vec4 palette_green : source_color = vec4(1.0);
uniform float biome_noise_scale = 0.014;
uniform float biome_warp_distance = 4.0;
uniform float biome_transition_half_width = 5.0;
uniform float biome_center_x = 0.0;
#include "res://shaders/environment/meadow_zone.gdshaderinc"
#ifdef GRASS_GUST_DEMO
#include "res://shaders/environment/construction_grass.gdshaderinc"
#endif
uniform float biome_instance_overlap = 0.0;
instance uniform vec4 variant_tint : source_color = vec4(1.0);
// Flowering and autumn trees reuse the same alpha silhouette but replace the
// green atlas RGB with a controlled three-tone species palette. The shadow
// color is the ambient/base response; direct sun adds the middle/light tones.
instance uniform float use_species_palette = 0.0;
// 0 = A0 paint-bucket baseline, 1 = A1 nested four-role ramp,
// 2 = A2 continuous three-family blend with a tiny macro boundary warp,
// 3 = A3 same blend with compressed palettes and restrained direct light.
// One packed stage value keeps the shader within Godot's 16 instance-uniform limit.
instance uniform float species_palette_stage = 0.0;
instance uniform vec4 species_deep_color : source_color = vec4(0.32, 0.16, 0.24, 1.0);
instance uniform vec4 species_shadow_color : source_color = vec4(0.42, 0.25, 0.30, 1.0);
instance uniform vec4 species_mid_color : source_color = vec4(0.78, 0.48, 0.56, 1.0);
instance uniform vec4 species_light_color : source_color = vec4(1.0, 0.76, 0.80, 1.0);
instance uniform vec4 species_accent_color : source_color = vec4(0.92, 0.62, 0.66, 1.0);
instance uniform float species_accent_amount : hint_range(0.0, 0.35) = 0.0;
instance uniform float species_seed : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D species_noise_texture : repeat_enable, filter_linear_mipmap;
uniform float species_noise_scale : hint_range(0.005, 0.2) = 0.052;
uniform float species_texture_detail : hint_range(0.0, 0.25) = 0.08;
uniform float species_light_ramp_start : hint_range(-1.0, 1.0) = -0.05;
uniform float species_light_ramp_end : hint_range(-1.0, 1.0) = 0.62;
uniform float species_shadow_band_start : hint_range(-1.0, 1.0) = -0.38;
uniform float species_shadow_band_end : hint_range(-1.0, 1.0) = -0.02;
uniform float species_mid_band_start : hint_range(-1.0, 1.0) = -0.10;
uniform float species_mid_band_end : hint_range(-1.0, 1.0) = 0.30;
uniform float species_sun_band_start : hint_range(-1.0, 1.0) = 0.16;
uniform float species_sun_band_end : hint_range(-1.0, 1.0) = 0.58;
uniform float species_direct_strength : hint_range(0.0, 1.5) = 0.72;
uniform float species_art_direct_strength : hint_range(0.0, 1.5) = 0.95;
uniform float species_light_warp_scale : hint_range(0.001, 0.1) = 0.018;
uniform float species_light_warp_amount : hint_range(0.0, 0.15) = 0.055;
instance uniform float use_tree_palette_anchor = 0.0;
instance uniform vec3 tree_palette_anchor_world = vec3(0.0);
instance uniform float use_tree_canopy_normal = 0.0;
instance uniform vec3 tree_canopy_center_world = vec3(0.0);
instance uniform vec3 tree_canopy_radii = vec3(1.0);
#ifdef GRASS_GUST_DEMO
const float tree_local_normal_weight = 0.34;
#else
instance uniform float tree_local_normal_weight : hint_range(0.0, 1.0) = 0.34;
#endif
uniform bool use_tree_local_canopy_normal = false;
uniform vec3 tree_canopy_center_local = vec3(0.0);
uniform vec3 tree_canopy_radii_local = vec3(1.0);
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.42;
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.24;
uniform vec2 atlas_grid = vec2(1.0, 1.0);
uniform float card_edge_fade : hint_range(0.0, 0.25) = 0.0;
uniform bool use_view_angle_fade = false;
uniform float view_angle_fade_start : hint_range(0.0, 0.5) = 0.020;
uniform float view_angle_fade_end : hint_range(0.0, 0.5) = 0.140;
// Shrub lobe pivots are packed per vertex, so one MeshInstance3D can rotate
// every quad independently. MAIN_CAM_INV_VIEW_MATRIX also keeps shadow-pass
// orientation tied to the gameplay camera instead of rotating toward the sun.
uniform bool use_y_billboard = false;
uniform bool use_billboard_pivot_data = false;
// Whole-tree HLOD uses one Y-facing card and an eight-azimuth atlas.  Frame
// selection is stable per instance and follows the authored tree rotation.
uniform bool use_directional_impostor = false;
uniform float directional_impostor_views = 8.0;
uniform bool use_impostor_canopy_normal = false;
uniform vec2 wind_direction = vec2(0.8, 0.35);
uniform float wind_strength : hint_range(0.0, 1.0) = 0.12;
uniform float wind_speed : hint_range(0.0, 5.0) = 1.25;
uniform float wind_scale : hint_range(0.01, 5.0) = 0.65;
uniform bool use_noise_wind = false;
uniform sampler2D wind_noise_texture : repeat_enable, filter_linear;
uniform float wind_noise_world_scale : hint_range(0.001, 0.1) = 0.018;
uniform float wind_noise_scroll_speed : hint_range(0.001, 0.2) = 0.035;
uniform float wind_tone_curve_c1 : hint_range(0.0, 1.0) = 0.92;
uniform float wind_tone_curve_c2 : hint_range(0.0, 1.0) = 1.0;
uniform float wind_detail_scale : hint_range(1.0, 6.0) = 2.65;
uniform float wind_detail_amount : hint_range(0.0, 0.5) = 0.20;
uniform float wind_lateral_amount : hint_range(0.0, 0.5) = 0.14;
uniform float wind_gust_floor : hint_range(0.0, 0.5) = 0.12;
uniform float wind_tone_strength : hint_range(0.0, 0.35) = 0.0;
uniform float wind_variation_speed : hint_range(0.001, 0.1) = 0.018;
uniform float wind_variation_min : hint_range(0.0, 1.0) = 0.45;
uniform float wind_variation_max : hint_range(1.0, 2.0) = 1.15;
uniform float light_wrap : hint_range(0.0, 1.0) = 0.25;
uniform float canopy_smoothing_strength : hint_range(0.0, 1.0) = 0.0;
uniform float canopy_color_uniformity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 canopy_base_color : source_color = vec4(0.35686, 0.47059, 0.29412, 1.0);
uniform float root_tone : hint_range(0.5, 1.5) = 1.0;
uniform float tip_tone : hint_range(0.5, 1.5) = 1.0;
// Grass HLOD keeps the accepted close mesh and alpha policy. Stable per-blade
// thresholds in INSTANCE_CUSTOM.b progressively remove blades instead of
// switching a complete 24 m MultiMesh at one distance. INSTANCE_CUSTOM.a
// distinguishes the near-only population from the 20% far survivors.
uniform bool use_grass_lod_density = false;
// Enabled only by the 1021 streamer. Instances already fully alpha-discarded
// by LOD collapse to degenerate triangles before wind/biome work and raster.
uniform bool skip_invisible_grass = false;
// Camera occlusion dither fade: clears grass blocking the view to the character
// specifically active when looking from low angles (underskirt / upward views).
uniform bool use_camera_occlusion_fade = true;
uniform float camera_fade_pitch_min : hint_range(0.0, 1.0) = 0.10;
uniform float camera_fade_pitch_max : hint_range(0.0, 1.0) = 0.38;
uniform float camera_fade_distance_max : hint_range(0.5, 6.0) = 2.8;
uniform float camera_fade_radius : hint_range(0.2, 2.0) = 0.85;
uniform float camera_fade_near_lens : hint_range(0.1, 1.5) = 0.55;
// Local presentation cut for the excavated atrium; immutable root caches stay reusable.
uniform bool use_atrium_grass_cut = false;
uniform vec4 atrium_roof_cut_xz = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 atrium_void_cut_xz = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec2 atrium_cut_min_y = vec2(60.0, 34.0);
uniform vec4 atrium_green_bounds = vec4(0.0);
uniform vec2 atrium_green_height = vec2(34.8,35.4);
// Local deck/path footprint only; saved roots and existing planting are reusable.
uniform bool use_terrace_grass_cut = false;
uniform sampler2D terrace_grass_cut : filter_nearest, repeat_disable;
uniform vec4 terrace_cut_bounds = vec4(0.0,0.0,1.0,1.0);
uniform vec2 terrace_cut_height = vec2(85.0,101.0);
// Local excavated earth: keep cached roots only while they still have support.
uniform bool use_earth_pavilion_grass_support = false;
uniform sampler2D earth_pavilion_grass_support : filter_nearest, repeat_disable;
uniform vec4 earth_pavilion_support_bounds = vec4(0.0,0.0,1.0,1.0);
uniform bool use_sunken_archive_grass_cut = false;
uniform sampler2D sunken_archive_grass_cut : filter_nearest, repeat_disable;
uniform vec4 sunken_archive_cut_bounds = vec4(0.0,0.0,1.0,1.0);
uniform bool use_church_grass_cut = false;
uniform sampler2D church_grass_cut : filter_nearest, repeat_disable;
uniform vec4 church_cut_bounds = vec4(0.0,0.0,1.0,1.0);
uniform bool use_waypoint_grass_cut = false;
uniform vec4 waypoint_grass_sites[7];
#ifdef GRASS_GUST_DEMO
instance uniform bool waypoint_grass_candidate = false;
#endif
uniform bool use_cape_town_grass_cut = false;
uniform sampler2D cape_town_grass_cut : filter_nearest, repeat_disable;
uniform vec4 cape_town_cut_bounds = vec4(0.0,0.0,1.0,1.0);
uniform float grass_near_fade_start = 48.0;
uniform float grass_near_fade_end = 76.0;
uniform float grass_far_fade_start = 76.0;
uniform float grass_far_fade_end = 128.0;
// Tree MultiMeshes are spatial batches, not LOD units.  The shader evaluates
// this range from each instance origin so a near tree never inherits the LOD
// selected for the centre of its 128 m batch.
uniform vec4 tree_lod_fade = vec4(-100000.0, -99999.0, 99999.0, 100000.0);

varying float wind_weight;
varying float wind_wave;
varying float temporal_wind_strength;
varying vec3 palette_tint;
varying vec3 card_plane_normal_view;
varying vec3 global_canopy_normal_view;
varying float species_accent_mix;
varying float species_light_warp;
varying float grass_lod_visibility;
varying float tree_lod_visibility;
varying float directional_impostor_frame;
varying vec3 canopy_center_view;
varying vec2 canopy_projected_radii;

vec3 decode_octahedral(vec2 encoded) {
	vec2 f = encoded * 2.0 - 1.0;
	vec3 normal = vec3(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
	if (normal.z < 0.0) {
		normal.xy = (1.0 - abs(f.yx)) * sign(f.xy);
	}
	return normalize(normal);
}

#ifdef GRASS_GUST_DEMO
#include "res://assets/vegetation/shaders/grass_gust.gdshaderinc"
#endif

float cubic_bezier_01(float value, float control_1, float control_2) {
	float t = clamp(value, 0.0, 1.0);
	float inverse_t = 1.0 - t;
	return 3.0 * inverse_t * inverse_t * t * control_1
		+ 3.0 * inverse_t * t * t * control_2
		+ t * t * t;
}

void vertex() {
	vec3 authored_model_vertex = VERTEX;
	canopy_center_view = vec3(0.0);
	canopy_projected_radii = vec2(1.0);
	if (canopy_smoothing_strength > 0.0) {
		canopy_center_view = (VIEW_MATRIX * MODEL_MATRIX * vec4(tree_canopy_center_local, 1.0)).xyz;
		vec3 crown_axis_x = (VIEW_MATRIX * MODEL_MATRIX * vec4(tree_canopy_radii_local.x, 0.0, 0.0, 0.0)).xyz;
		vec3 crown_axis_y = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, tree_canopy_radii_local.y, 0.0, 0.0)).xyz;
		vec3 crown_axis_z = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, tree_canopy_radii_local.z, 0.0)).xyz;
		canopy_projected_radii = max(sqrt(crown_axis_x.xy * crown_axis_x.xy
			+ crown_axis_y.xy * crown_axis_y.xy + crown_axis_z.xy * crown_axis_z.xy), vec2(0.001));
	}
	vec3 original_world_origin = (
		MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)
	).xyz;
	directional_impostor_frame = 0.0;
	if (use_directional_impostor) {
		vec3 to_camera_world = normalize(CAMERA_POSITION_WORLD - original_world_origin);
		vec3 instance_right = normalize(MODEL_MATRIX[0].xyz);
		vec3 instance_back = normalize(MODEL_MATRIX[2].xyz);
		float local_x = dot(to_camera_world, instance_right);
		float local_z = dot(to_camera_world, instance_back);
		float azimuth = atan(local_x, local_z);
		float view_count = max(1.0, directional_impostor_views);
		directional_impostor_frame = mod(
			floor(azimuth / TAU * view_count + 0.5),
			view_count
		);
	}
	if (use_y_billboard) {
		vec3 pivot_model = vec3(0.0);
		if (use_billboard_pivot_data) {
			// Blender X/Z are stored directly in UV2. Blender Y becomes negative
			// Godot Z during glTF import and is packed into the 0..1 color alpha.
			pivot_model = vec3(UV2.x, UV2.y, -(COLOR.a - 0.5));
			VERTEX -= pivot_model;
		}
		vec3 pivot_world = (
			MODEL_MATRIX * vec4(pivot_model, 1.0)
		).xyz;
		vec3 world_up = normalize(MODEL_MATRIX[1].xyz);
		vec3 camera_back = normalize(MAIN_CAM_INV_VIEW_MATRIX[2].xyz);
		vec3 billboard_right = cross(world_up, camera_back);
		if (dot(billboard_right, billboard_right) < 0.0001) {
			billboard_right = normalize(MODEL_MATRIX[0].xyz);
		} else {
			billboard_right = normalize(billboard_right);
		}
		vec3 billboard_back = normalize(cross(billboard_right, world_up));
		float scale_x = length(MODEL_MATRIX[0].xyz);
		float scale_y = length(MODEL_MATRIX[1].xyz);
		float scale_z = length(MODEL_MATRIX[2].xyz);
		mat4 billboard_model = mat4(
			vec4(billboard_right * scale_x, 0.0),
			vec4(world_up * scale_y, 0.0),
			vec4(billboard_back * scale_z, 0.0),
			vec4(pivot_world, 1.0)
		);
		MODELVIEW_MATRIX = VIEW_MATRIX * billboard_model;
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
	wind_weight = clamp(COLOR.r, 0.0, 1.0);
	vec3 card_plane_normal_model = decode_octahedral(COLOR.gb);
	card_plane_normal_view = normalize(
		MODELVIEW_NORMAL_MATRIX * card_plane_normal_model
	);
	temporal_wind_strength = 1.0;
	vec3 world_origin = original_world_origin;
	vec3 world_vertex = (MODEL_MATRIX * vec4(authored_model_vertex, 1.0)).xyz;
	float tree_camera_distance = distance(world_origin, CAMERA_POSITION_WORLD);
	tree_lod_visibility = smoothstep(
		tree_lod_fade.x, tree_lod_fade.y, tree_camera_distance
	) * (1.0 - smoothstep(
		tree_lod_fade.z, tree_lod_fade.w, tree_camera_distance
	));
	grass_lod_visibility = 1.0;
	if (use_grass_lod_density) {
		float camera_distance = distance(world_origin, CAMERA_POSITION_WORLD);
		float near_keep = 1.0 - smoothstep(
			grass_near_fade_start,
			grass_near_fade_end,
			camera_distance
		);
		float far_keep = 1.0 - smoothstep(
			grass_far_fade_start,
			grass_far_fade_end,
			camera_distance
		);
		float survivor_group = step(0.5, INSTANCE_CUSTOM.a);
		float density_keep = mix(near_keep, far_keep, survivor_group);
		grass_lod_visibility = step(INSTANCE_CUSTOM.b, density_keep);
	}
	if (use_atrium_grass_cut) {
		vec2 roof_delta = (world_origin.xz - atrium_roof_cut_xz.xy) / atrium_roof_cut_xz.zw;
		vec2 void_delta = (world_origin.xz - atrium_void_cut_xz.xy) / atrium_void_cut_xz.zw;
		if ((world_origin.y >= atrium_cut_min_y.x && dot(roof_delta, roof_delta) <= 1.0)
			|| (world_origin.y >= atrium_cut_min_y.y && dot(void_delta, void_delta) <= 1.0)) {
			grass_lod_visibility = 0.0;
		}
	}
	if (use_terrace_grass_cut && world_origin.y >= terrace_cut_height.x && world_origin.y <= terrace_cut_height.y) {
		vec2 cut_uv = (world_origin.xz - terrace_cut_bounds.xy) / terrace_cut_bounds.zw;
		if (all(greaterThanEqual(cut_uv,vec2(0.0))) && all(lessThanEqual(cut_uv,vec2(1.0)))
			&& textureLod(terrace_grass_cut,cut_uv,0.0).r > 0.5) {
			grass_lod_visibility = 0.0;
		}
	}
	if (use_earth_pavilion_grass_support && world_origin.y >= 40.0 && world_origin.y <= 95.0) {
		vec2 support_uv = (world_origin.xz - earth_pavilion_support_bounds.xy) / earth_pavilion_support_bounds.zw;
		if (all(greaterThanEqual(support_uv,vec2(0.0))) && all(lessThan(support_uv,vec2(1.0)))) {
			vec2 support = textureLod(earth_pavilion_grass_support,support_uv,0.0).rg;
			if (support.g < 1.5 && (support.g < 0.5 || abs(world_origin.y - support.r) > 0.4)) { grass_lod_visibility = 0.0; }
		}
	}
	if (use_sunken_archive_grass_cut && INSTANCE_CUSTOM.a < 1.5 && world_origin.y >= 10.8 && world_origin.y <= 60.0) {
		vec2 cut_uv = (world_origin.xz - sunken_archive_cut_bounds.xy) / sunken_archive_cut_bounds.zw;
		if (all(greaterThanEqual(cut_uv,vec2(0.0))) && all(lessThan(cut_uv,vec2(1.0)))) {
			float cut = textureLod(sunken_archive_grass_cut,cut_uv,0.0).r;
			if (cut > 0.5 && (cut < 1.5 || world_origin.y <= 18.5)) { grass_lod_visibility = 0.0; }
		}
	}
	if (use_church_grass_cut) {
		vec2 cut_uv = (world_origin.xz - church_cut_bounds.xy) / church_cut_bounds.zw;
		if (all(greaterThanEqual(cut_uv,vec2(0.0))) && all(lessThan(cut_uv,vec2(1.0)))) {
			float height = textureLod(church_grass_cut,cut_uv,0.0).r;
			if (height > -9999.0 && world_origin.y >= height-12.0 && world_origin.y <= height+2.0) { grass_lod_visibility=0.0; }
		}
	}
	if (use_cape_town_grass_cut && world_origin.y >= -32.0 && world_origin.y <= 10.0) {
		vec2 cut_uv = (world_origin.xz - cape_town_cut_bounds.xy) / cape_town_cut_bounds.zw;
		if (all(greaterThanEqual(cut_uv,vec2(0.0))) && all(lessThan(cut_uv,vec2(1.0)))
		) {
			vec4 data=textureLod(cape_town_grass_cut,cut_uv,0.0);
			if(data.a>.5 && (data.r<.55 || abs(world_origin.y-data.g)>.20)) { grass_lod_visibility=0.0; }
		}
	}
	bool construction_hidden=false;
	bool waypoint_hidden=false;
#ifdef GRASS_GUST_DEMO
	if (use_waypoint_grass_cut && waypoint_grass_candidate) {
		for (int site = 0; site < 7; site++) {
			vec4 placement = waypoint_grass_sites[site];
			vec3 offset = world_origin - placement.xyz;
			if (abs(offset.y) > 1.05 || any(greaterThan(abs(offset.xz), vec2(7.0)))) {
				continue;
			}
			float c = cos(placement.w);
			float s = sin(placement.w);
			vec2 local = vec2(c*offset.x - s*offset.z, s*offset.x + c*offset.z);
			if ((abs(local.x) < 3.42 && abs(local.y) < 2.42)
				|| (abs(local.x) < 1.72 && local.y >= 2.0 && local.y < 5.92)) {
				grass_lod_visibility = 0.0;
				waypoint_hidden = true;
				break;
			}
		}
	}
	construction_hidden=construction_grass_cut(world_origin);
	if (construction_hidden) { grass_lod_visibility=0.0; }
#endif
	if ((construction_hidden || waypoint_hidden || skip_invisible_grass || use_atrium_grass_cut || use_terrace_grass_cut || use_earth_pavilion_grass_support || use_sunken_archive_grass_cut || use_church_grass_cut || use_cape_town_grass_cut) && grass_lod_visibility < 0.5) {
		VERTEX = vec3(0.0);
	} else {
		vec3 palette_origin = mix(
			world_origin,
			tree_palette_anchor_world,
			clamp(use_tree_palette_anchor, 0.0, 1.0)
		);
		global_canopy_normal_view = vec3(0.0, 0.0, 1.0);
		if (use_tree_canopy_normal > 0.5) {
			vec3 safe_radii = max(tree_canopy_radii, vec3(0.001));
			vec3 canopy_delta = world_vertex - tree_canopy_center_world;
			vec3 canopy_normal_world = normalize(canopy_delta / (safe_radii * safe_radii));
			global_canopy_normal_view = normalize(mat3(VIEW_MATRIX) * canopy_normal_world);
		} else if (use_tree_local_canopy_normal) {
			vec3 safe_local_radii = max(tree_canopy_radii_local, vec3(0.001));
			vec3 local_delta = authored_model_vertex - tree_canopy_center_local;
			vec3 canopy_normal_local = normalize(
				local_delta / (safe_local_radii * safe_local_radii)
			);
			global_canopy_normal_view = normalize(
				MODELVIEW_NORMAL_MATRIX * canopy_normal_local
			);
		}
		species_accent_mix = 0.0;
		species_light_warp = 0.0;
		if (use_species_palette > 0.5 && species_palette_stage > 1.5) {
			vec2 warp_offset = vec2(
				species_seed * 2.71 + 0.193,
				species_seed * -1.87 + 0.577
			);
			float warp_xz = textureLod(
				species_noise_texture,
				world_vertex.xz * species_light_warp_scale + warp_offset,
				0.0
			).r;
			float warp_xy = textureLod(
				species_noise_texture,
				world_vertex.xy * species_light_warp_scale * 0.79 + warp_offset.yx,
				0.0
			).r;
			float macro_value = warp_xz * 0.58 + warp_xy * 0.42;
			species_light_warp = (macro_value * 2.0 - 1.0)
				* species_light_warp_amount;
		}
		if (
			use_species_palette > 0.5
			&& species_palette_stage < 0.5
			&& species_accent_amount > 0.0
		) {
			vec2 seed_offset = vec2(
				species_seed * 3.17 + 0.137,
				species_seed * -2.43 + 0.619
			);
			float horizontal_noise = textureLod(
				species_noise_texture,
				world_vertex.xz * species_noise_scale + seed_offset,
				0.0
			).r;
			float vertical_noise = textureLod(
				species_noise_texture,
				world_vertex.xy * species_noise_scale * 0.83 + seed_offset.yx,
				0.0
			).r;
			float broad_noise = horizontal_noise * 0.62 + vertical_noise * 0.38;
			species_accent_mix = smoothstep(0.48, 0.78, broad_noise)
				* species_accent_amount;
		}
		palette_tint = vec3(1.0);
		if (use_biome_palette) {
			float subtle_value = use_multimesh_color_data ? mix(0.96, 1.04, INSTANCE_CUSTOM.g) : 1.0;
			float transition = INSTANCE_CUSTOM.r;
			if (!use_instance_grass_palette) {
				float noise_value = textureLod(
					biome_noise_texture,
					palette_origin.xz * biome_noise_scale + vec2(0.137, 0.411),
					0.0
				).r;
				float instance_shift = use_multimesh_color_data
					? (INSTANCE_CUSTOM.r * 2.0 - 1.0) * biome_instance_overlap : 0.0;
				transition = meadow_green_weight(palette_origin, noise_value, instance_shift);
			}
			if (use_atrium_grass_cut && world_origin.y >= atrium_green_height.x && world_origin.y <= atrium_green_height.y
				&& all(greaterThanEqual(world_origin.xz,atrium_green_bounds.xy))
				&& all(lessThanEqual(world_origin.xz,atrium_green_bounds.zw))) {
				transition = 1.0;
			}
			palette_tint = mix(palette_dry.rgb, palette_green.rgb, transition)
				* subtle_value;
			#ifdef GRASS_GUST_DEMO
			float coast = coastal_weight(world_origin);
			if (coast > 0.0) {
				vec3 coastal = coastal_grass_colour(world_origin);
				palette_tint = mix(palette_tint, coastal * subtle_value, coast);
			}
			#endif
		}
		float direction_length = max(length(wind_direction), 0.0001);
		vec2 direction = wind_direction / direction_length;

		if (use_noise_wind) {
			// Sample by the complete instance world position so adjacent MultiMesh
			// chunks share one continuous wind field instead of restarting in squares.
			float wind_time = TIME * wind_speed;
#ifdef GRASS_GUST_DEMO
			wind_time = (gust_time < 0.0 ? TIME : gust_time) * wind_speed;
#endif
			// A separate, very slow noise trajectory gives the whole meadow calm and
			// gust phases. Two differently oriented samples avoid a simple loop or
			// sine-like pulse while remaining smooth and deterministic.
			float slow_time = TIME * wind_variation_speed;
#ifdef GRASS_GUST_DEMO
			slow_time = (gust_time < 0.0 ? TIME : gust_time) * wind_variation_speed;
#endif
			float slow_primary = textureLod(
				wind_noise_texture,
				vec2(slow_time + 0.137, 0.319),
				0.0
			).r;
			float slow_secondary = textureLod(
				wind_noise_texture,
				vec2(0.731, -slow_time * 0.61 + 0.547),
				0.0
			).r;
			float slow_gust = smoothstep(
				0.24,
				0.76,
				slow_primary * 0.72 + slow_secondary * 0.28
			);
			temporal_wind_strength = mix(
				wind_variation_min,
				wind_variation_max,
				slow_gust
			);
			vec2 perpendicular = vec2(-direction.y, direction.x);
			vec2 primary_uv = world_origin.xz * wind_noise_world_scale;
			primary_uv -= direction * wind_time * wind_noise_scroll_speed;
			float primary_noise = textureLod(wind_noise_texture, primary_uv, 0.0).r;
			float gust = smoothstep(0.20, 0.80, primary_noise);

			// Rotate and rescale the second lookup to prevent aligned octaves from
			// revealing a grid. Its amplitude stays subordinate to the main gust.
			vec2 detail_position = world_origin.xz * wind_noise_world_scale * wind_detail_scale;
			const float ROTATION_COS = 0.8660254;
			const float ROTATION_SIN = 0.5;
			vec2 rotated_detail = vec2(
				detail_position.x * ROTATION_COS - detail_position.y * ROTATION_SIN,
				detail_position.x * ROTATION_SIN + detail_position.y * ROTATION_COS
			);
			vec2 detail_direction = normalize(direction * 0.94 + perpendicular * 0.34);
			vec2 detail_uv = rotated_detail
				- detail_direction * wind_time * wind_noise_scroll_speed * 1.37
				+ vec2(0.37, 0.61);
			float detail_noise = textureLod(wind_noise_texture, detail_uv, 0.0).r * 2.0 - 1.0;
			float natural_wave = clamp(
				gust * 0.90 + (detail_noise * 0.5 + 0.5) * 0.10,
				0.0,
				1.0
			);
			// Preserve the natural noise contours and spacing. The Bezier response
			// only remaps tonal occupancy, lifting most mid-values toward the light
			// range so the dark portion becomes narrower without becoming striped.
			wind_wave = cubic_bezier_01(
				natural_wave,
				wind_tone_curve_c1,
				wind_tone_curve_c2
			);

			float longitudinal = max(
				0.0,
				mix(wind_gust_floor, 1.0, gust) + detail_noise * wind_detail_amount
			);
			float lateral = detail_noise * wind_lateral_amount;
			vec2 displacement = (
				direction * longitudinal + perpendicular * lateral
			) * wind_strength * wind_weight * temporal_wind_strength;
#ifdef GRASS_GUST_DEMO
			apply_grass_gust(VERTEX, NORMAL, mat3(MODEL_MATRIX), world_origin.xz,
				direction, displacement, wind_weight, tree_camera_distance);
#else
			VERTEX.xz += displacement;
#endif
		} else {
			// Lightweight fallback retained for tree foliage until its wind model is
			// tuned separately from the grass meadow.
			float phase = dot(world_origin.xz, direction) * wind_scale;
			float primary = sin(TIME * wind_speed + phase);
			float detail = sin(TIME * wind_speed * 1.73 + phase * 2.31) * 0.35;
			float sway = (primary + detail) * wind_strength * wind_weight;
			wind_wave = 0.5;
			VERTEX.xz += direction * sway;
		}
		if (use_grass_interaction) {
			vec3 push_world = grass_interaction_offset(world_origin, world_vertex, wind_weight);
			// Instances have random yaw and nonuniform scale. Convert a WORLD push
			// back to model space so adjacent chunks and rotated tufts agree.
			if (dot(push_world, push_world) > 0.000001) {
				VERTEX += inverse(mat3(MODEL_MATRIX)) * push_world;
			}
		}
	}
}

const float bayer_matrix_4x4[16] = float[16](
	0.0 / 16.0,  8.0 / 16.0,  2.0 / 16.0, 10.0 / 16.0,
	12.0 / 16.0,  4.0 / 16.0, 14.0 / 16.0,  6.0 / 16.0,
	3.0 / 16.0, 11.0 / 16.0,  1.0 / 16.0,  9.0 / 16.0,
	15.0 / 16.0,  7.0 / 16.0, 13.0 / 16.0,  5.0 / 16.0
);

void fragment() {
	vec2 local_card_uv = UV;
	vec2 sample_uv = UV;
	if (use_directional_impostor) {
		float columns = max(1.0, atlas_grid.x);
		float rows = max(1.0, atlas_grid.y);
		float frame_x = mod(directional_impostor_frame, columns);
		float frame_y = floor(directional_impostor_frame / columns);
		sample_uv = (local_card_uv + vec2(frame_x, frame_y)) / vec2(columns, rows);
	}
	vec4 tex = texture(albedo_texture, sample_uv) * color_tint;
	tex.rgb = mix(tex.rgb, canopy_base_color.rgb * color_tint.rgb, canopy_color_uniformity);
	float edge_mask = 1.0;
	if (card_edge_fade > 0.0) {
		vec2 atlas_uv = fract(UV * atlas_grid);
		if (use_directional_impostor) {
			atlas_uv = local_card_uv;
		}
		float edge_distance = min(
			min(atlas_uv.x, 1.0 - atlas_uv.x),
			min(atlas_uv.y, 1.0 - atlas_uv.y)
		);
		edge_mask = smoothstep(0.0, card_edge_fade, edge_distance);
	}
	float view_mask = 1.0;
	if (use_view_angle_fade) {
		float facing = abs(dot(
			normalize(card_plane_normal_view),
			normalize(VIEW)
		));
		view_mask = smoothstep(
			view_angle_fade_start,
			view_angle_fade_end,
			facing
		);
	}
	float cutout_alpha = tex.a * edge_mask * view_mask
		* grass_lod_visibility * tree_lod_visibility;
	if (use_camera_occlusion_fade) {
		// In Godot Spatial Shader, the camera world forward direction is -INV_VIEW_MATRIX[2].xyz.
		// Its Y component is -INV_VIEW_MATRIX[2].y (> 0 when camera is pitched upward / looking up).
		float cam_pitch_up = -INV_VIEW_MATRIX[2].y;
		float pitch_weight = smoothstep(camera_fade_pitch_min, camera_fade_pitch_max, cam_pitch_up);
		if (pitch_weight > 0.001) {
			// In View Space, camera is at origin (0, 0, 0), looking down -Z.
			// Distance along camera sightline is -VERTEX.z.
			float view_depth = -VERTEX.z;
			if (view_depth > 0.0) {
				// 1. Sightline corridor mask between camera and character
				float depth_mask = 1.0 - smoothstep(camera_fade_distance_max * 0.5, camera_fade_distance_max, view_depth);
				float radial_dist = length(VERTEX.xy);
				float radius_mask = 1.0 - smoothstep(camera_fade_radius * 0.45, camera_fade_radius, radial_dist);
				float corridor_occlusion = depth_mask * radius_mask;

				// 2. Direct camera lens proximity bubble (prevents blades right in front of the lens)
				float lens_dist = length(VERTEX);
				float lens_occlusion = 1.0 - smoothstep(camera_fade_near_lens * 0.4, camera_fade_near_lens, lens_dist);

				// Combined occlusion intensity scaled by camera upward pitch
				float occlusion = clamp(max(corridor_occlusion, lens_occlusion) * pitch_weight, 0.0, 1.0);
				if (occlusion > 0.005) {
					float keep_ratio = 1.0 - occlusion;
					ivec2 pixel_coord = ivec2(mod(FRAGCOORD.xy, 4.0));
					float dither_threshold = bayer_matrix_4x4[pixel_coord.y * 4 + pixel_coord.x];
					if (keep_ratio <= dither_threshold) {
						cutout_alpha = 0.0;
					}
				}
			}
		}
	}
	// Godot flips interpolated normals on rasterized backfaces when culling is
	// disabled. Undo that flip for single-copy grass cards: both sides must keep
	// the same authored upward/curved normal as the old duplicated-face mesh.
#ifdef GRASS_SINGLE_SIDED_GEOMETRY
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
#endif
	// Other foliage keeps its existing volume-normal lighting.
	vec3 lighting_normal = normalize(NORMAL);
	if (use_tree_canopy_normal > 0.5 || use_tree_local_canopy_normal) {
		lighting_normal = normalize(mix(
			global_canopy_normal_view,
			lighting_normal,
			clamp(tree_local_normal_weight, 0.0, 1.0)
		));
	}
	if (use_impostor_canopy_normal) {
		vec2 sphere_xy = (local_card_uv * 2.0 - 1.0) * vec2(0.82, 0.94);
		float sphere_z = sqrt(max(0.08, 1.0 - dot(sphere_xy, sphere_xy)));
		lighting_normal = normalize(vec3(sphere_xy.x, -sphere_xy.y, sphere_z));
	}
	NORMAL = lighting_normal;
	if (canopy_smoothing_strength > 0.0) {
		vec2 crown_xy = (VERTEX.xy - canopy_center_view.xy) / canopy_projected_radii;
		float crown_z = sqrt(max(0.08, 1.0 - dot(crown_xy, crown_xy)));
		NORMAL = normalize(mix(lighting_normal, normalize(vec3(crown_xy, crown_z)), canopy_smoothing_strength));
	}
	// At meadow scale, the moving low-frequency tonal band carries the wind
	// farther than the subpixel silhouette displacement. Keep it achromatic so
	// the grass remains one restrained straw-yellow color family.
	float animated_tone_strength = wind_tone_strength * temporal_wind_strength;
#ifdef GRASS_GUST_DEMO
	if (gust_freeze_tone) { animated_tone_strength = 0.0; }
#endif
	float wind_tone = mix(
		1.0 - animated_tone_strength,
		1.0 + animated_tone_strength * 0.30,
		wind_wave
	);
	// A restrained height-only value shift separates overlapping blades while
	// preserving the flat, single-hue art direction.
	float height_tone = mix(
		root_tone,
		tip_tone,
		smoothstep(0.0, 1.0, wind_weight)
	);
	if (use_species_palette > 0.5) {
		// Retain only a trace of atlas luminance. Its green RGB must not tint a
		// pink or orange species into mud, and the texture must not paint shadow.
		float atlas_value = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
		float atlas_detail = mix(
			1.0,
			mix(0.94, 1.04, clamp(atlas_value, 0.0, 1.0)),
			species_texture_detail
		);
		if (species_palette_stage > 1.5) {
			// In A2, deep is intentionally dormant until a real interior-volume
			// mask is tested in phase B. Environment light starts from shadow.
			vec3 environment_family = species_shadow_color.rgb;
			if (species_palette_stage > 2.5) {
				// Low-contrast stylization keeps indirect light inside the same
				// family instead of allowing the crown underside to become a
				// separate dark/purple object.
				environment_family = mix(
					species_shadow_color.rgb,
					species_mid_color.rgb,
					0.42
				);
			}
			ALBEDO = environment_family * atlas_detail;
		} else if (species_palette_stage > 0.5) {
			// A1 starts from the deliberate deep family under environment light.
			// The directional light adds shadow/mid/sun target colors below.
			ALBEDO = mix(
				species_shadow_color.rgb,
				species_deep_color.rgb,
				0.28
			) * atlas_detail;
		} else {
			vec3 accent_shadow = species_accent_color.rgb * 0.62;
			ALBEDO = mix(
				species_shadow_color.rgb,
				accent_shadow,
				species_accent_mix
			) * atlas_detail;
		}
	} else {
		ALBEDO = tex.rgb * palette_tint * variant_tint.rgb
			* wind_tone * height_tone;
	}
	ALPHA = cutout_alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	ALPHA_ANTIALIASING_EDGE = min(alpha_antialiasing_edge, alpha_cutoff - 0.001);
	ALPHA_TEXTURE_COORDINATE = sample_uv * vec2(textureSize(albedo_texture, 0));
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
#ifdef GRASS_GUST_DEMO
	if (gust_debug_view > 0) {
		ALBEDO = vec3(0.0);
		EMISSION = vec3(1.0);
		if (gust_debug_view == 2) { ALPHA = 1.0; ALPHA_SCISSOR_THRESHOLD = 0.0; }
	}
#endif
}

void light() {
	// A restrained wrapped diffuse keeps foliage cards from collapsing into
	// black strips at grazing light angles. ATTENUATION retains real shadows.
	float wrapped_ndotl = clamp(
		(dot(NORMAL, LIGHT) + light_wrap) / (1.0 + light_wrap),
		0.0,
		1.0
	);
	if (
		use_species_palette > 0.5
		&& species_palette_stage > 0.5
		&& LIGHT_IS_DIRECTIONAL
	) {
		float ndotl = dot(NORMAL, LIGHT);
		vec3 direct_palette;
		float artistic_diffuse;
		if (species_palette_stage > 1.5) {
			float light_t = smoothstep(
				-0.30,
				0.80,
				ndotl + species_light_warp
			);
			float shadow_weight = 1.0 - smoothstep(0.10, 0.58, light_t);
			float sun_weight = smoothstep(0.62, 0.92, light_t);
			float mid_weight = max(0.0, 1.0 - shadow_weight - sun_weight);
			direct_palette = species_shadow_color.rgb * shadow_weight
				+ species_mid_color.rgb * mid_weight
				+ species_light_color.rgb * sun_weight;
			artistic_diffuse = smoothstep(
				-0.32,
				0.68,
				ndotl + species_light_warp
			);
		} else {
			float shadow_band = smoothstep(
				species_shadow_band_start,
				species_shadow_band_end,
				ndotl
			);
			float mid_band = smoothstep(
				species_mid_band_start,
				species_mid_band_end,
				ndotl
			);
			float sun_band = smoothstep(
				species_sun_band_start,
				species_sun_band_end,
				ndotl
			);
			direct_palette = mix(
				species_deep_color.rgb,
				species_shadow_color.rgb,
				shadow_band
			);
			direct_palette = mix(direct_palette, species_mid_color.rgb, mid_band);
			direct_palette = mix(direct_palette, species_light_color.rgb, sun_band);
			artistic_diffuse = smoothstep(
				species_shadow_band_start,
				species_sun_band_end,
				ndotl
			);
		}
		float palette_direct_strength = species_art_direct_strength;
		if (species_palette_stage > 2.5) {
			// A3 keeps the hue response but stops the sun family from reading as
			// a second, almost-white paint layer over the crown.
			palette_direct_strength *= 0.42;
		}
		DIFFUSE_LIGHT += direct_palette * LIGHT_COLOR * ATTENUATION
			* artistic_diffuse * palette_direct_strength;
	} else if (use_species_palette > 0.5) {
		float palette_ramp = smoothstep(
			species_light_ramp_start,
			species_light_ramp_end,
			dot(NORMAL, LIGHT)
		);
		vec3 middle_color = mix(
			species_mid_color.rgb,
			species_accent_color.rgb * 0.88,
			species_accent_mix
		);
		vec3 light_color = mix(
			species_light_color.rgb,
			species_accent_color.rgb * 1.08,
			species_accent_mix
		);
		vec3 direct_palette = mix(middle_color, light_color, palette_ramp);
		DIFFUSE_LIGHT += direct_palette * LIGHT_COLOR * ATTENUATION
			* wrapped_ndotl * species_direct_strength;
	} else {
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * wrapped_ndotl;
	}
}
