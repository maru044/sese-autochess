extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_h_anchor_catalog.gd")
const REVIEW := "res://assets/animations/paired_motion_review/catalog.json"
const AUDIT := "res://data/autochess/h_animation_height_audit.json"
const ISLAND := "res://scenes/clover_island.tscn"
const EPS := 0.00008
const OPEN_FLOOR_ADDITIONS := {
	"l1_west_entry_open_floor": ["10:00", "11:00", "12:00", "13:00", "15:00+"],
	"l1_open_connector_floor": ["10:00", "11:00", "12:00", "15:00+"],
	"l2_east_terrace_open_floor": ["10:00", "11:00", "12:00", "15:00+"],
}
const ADDED_MATCH_COUNTS := {
	"l1_west_garden_curved_sofa": 5,
	"l1_west_garden_rattan_chair": 7,
	"l1_open_connector_sofa": 11,
	"l1_open_connector_railing": 2,
	"l2_south_rainforest_sofa": 3,
}

var _catalog := CATALOG.new()
var _passed := 0
var _failed := 0
var _face_cache: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not _check(_catalog.load_data(), "catalog load: " + _catalog.last_error):
		quit(1)
		return
	var profiles: Array = _json(CATALOG.PROFILE_PATH).animations
	var anchors: Array = _json(CATALOG.ANCHOR_PATH).anchors
	var audit := _json(AUDIT)
	_check_review_coverage(profiles)
	var pair_count := _check_compatibility(profiles, anchors)
	_check_scene_positions(anchors, audit.furniture, audit.motions, pair_count)
	_check_transforms()
	_check_cast_evidence(profiles)
	_check_query_isolation()
	print("H anchor config: %d/%d PASS | %d motions | %d anchors | %d compatible pairs" % [
		_passed, _passed + _failed, profiles.size(), anchors.size(), pair_count,
	])
	quit(0 if _failed == 0 else 1)


func _check_review_coverage(profiles: Array) -> void:
	var review := _json(REVIEW)
	var packs := {}
	for row: Dictionary in review.packs:
		packs[row.id] = row
	_check(profiles.size() == 60 and review.entries.size() == 60 and packs.size() == 60, "exact 60/60 catalog coverage")
	for i in review.entries.size():
		var entry: Dictionary = review.entries[i]
		var row := _catalog.get_animation_profile(entry.id)
		var pack: Dictionary = packs[entry.pack]
		var ids: Array = pack.roles.map(func(role): return role.id)
		_check(profiles[i].id == entry.id and row.id == entry.id and row.pack_id == entry.pack \
			and row.display_name == entry.get("display_label", entry.label) and row.category == entry.category \
			and row.roles == entry.roles and row.roles == ids and int(row.actor_count) == entry.roles.size() \
			and row.actor_group_policy == "rigid_group", "review identity " + str(entry.id))
		for role: Dictionary in pack.roles:
			_check(ResourceLoader.exists(role.motion, "Animation"), "clip exists " + str(entry.id) + "/" + str(role.id))


func _check_cast_evidence(profiles: Array) -> void:
	var review := _json(REVIEW)
	var packs := {}
	for pack: Dictionary in review.packs:
		packs[pack.id] = pack
	var defaults := 0
	for row: Dictionary in profiles:
		var pack: Dictionary = packs[row.pack_id]
		var descriptions: Dictionary = pack.get("roles_desc", {})
		var explicit := -1
		var male: Array[int] = []
		for i in pack.roles.size():
			var role: Dictionary = pack.roles[i]
			var description := String(descriptions.get(role.id, role.get("label_zh", "")))
			var title := description.get_slice(" - ", 0)
			if title.contains("竿役"):
				explicit = i
			if title.contains("(男)") or title.contains("男方") or String(pack.source_tracks[i].get("file", "")).contains("/male/"):
				male.append(i)
		var expected := -1
		if row.actor_count > 1 and row.category != "yuri":
			expected = explicit if explicit >= 0 else (male[0] if male.size() == 1 else -1)
			if row.id == "mmd_8c5c490fb87c_all":
				expected = 1
		var default := -1 if row.id == "kk_kijoui_kunni_all" else expected
		_check(int(row.default_master_slot) == default and int(row.source_master_slot) == expected \
			and row.slot_role_label.size() == int(row.actor_count) and not String(row.master_slot_evidence).is_empty(),
			"source-derived role policy " + str(row.id))
		defaults += int(default >= 0)
	_check(defaults == 48, "48 default Master casts and 12 solo/flexible casts")


func _check_compatibility(profiles: Array, anchors: Array) -> int:
	_check(anchors.size() == 26 + OPEN_FLOOR_ADDITIONS.size(), "original villa coverage and surveyed open floors")
	var open_floor_ids := _compatible_ids("l1_lounge_floor")
	_check(open_floor_ids.size() == 34 and open_floor_ids == _compatible_ids("l1_courtyard_edge"),
		"both original three-person open floors retain their exact shared profile")
	for id: String in OPEN_FLOOR_ADDITIONS:
		var row := _catalog.get_anchor(id)
		_check(not row.is_empty() and row.anchor_type == "floor_open" and int(row.max_actors) == 3
			and row.allowed_phases == OPEN_FLOOR_ADDITIONS[id] and _compatible_ids(id) == open_floor_ids,
			"new open floor has the same 34 options with surveyed hours: " + id)
	_check(_compatible_ids("b1_shower_floor").size() == 27, "the two-person B1 shower profile is unchanged")
	var reverse_count := 0
	for profile: Dictionary in profiles:
		var eligible := _catalog.list_compatible_anchors_for_animation(profile.id, "10:00")
		reverse_count += eligible.size()
		_check(not eligible.is_empty(), "morning availability " + str(profile.id))
		_check(_catalog.list_compatible_anchors_for_animation(profile.id, "14:00").is_empty(), "battle phase excluded " + str(profile.id))
	var pair_count := 0
	for anchor: Dictionary in anchors:
		var matches := _catalog.list_compatible_animations_for_anchor(anchor.id)
		pair_count += matches.size()
		_check(not matches.is_empty(), "anchor has compatible motions " + str(anchor.id))
		_check(_catalog.list_compatible_animations_for_anchor(anchor.id, 0).is_empty(), "actor query lower bound " + str(anchor.id))
		var one_actor := _catalog.list_compatible_animations_for_anchor(anchor.id, 1)
		_check(one_actor.size() == matches.filter(func(row): return row.actor_count == 1).size(), "actor query upper bound " + str(anchor.id))
		if ADDED_MATCH_COUNTS.has(anchor.id):
			_check(matches.size() == ADDED_MATCH_COUNTS[anchor.id] and anchor.allowed_phases == CATALOG.PHASES,
				"surveyed match count and all daily phases " + str(anchor.id))
		_check(_catalog.list_anchors_by_zone(anchor.zone_id, "10:00").any(func(row): return row.id == anchor.id),
			"zone and morning phase " + str(anchor.id))
		var valid := true
		var previous_delta := -1.0
		for match_row: Dictionary in matches:
			var delta := absf(match_row.height_delta_m)
			var fit := _catalog.compute_group_transform(anchor.id, match_row.id)
			var reverse := _catalog.list_compatible_anchors_for_animation(match_row.id, "10:00")
			var fixed: bool = match_row.support_mode in ["fixed_height", "vertical_plane"]
			valid = valid and anchor.anchor_type in match_row.allowed_anchor_types and match_row.actor_count <= anchor.max_actors \
				and (not fixed or delta <= match_row.height_tolerance_m + EPS) and delta + EPS >= previous_delta \
				and match_row.recommended_world_origin.is_equal_approx(fit.origin) \
				and is_equal_approx(match_row.recommended_y_offset, fit.y_offset) \
				and match_row.disable_furniture_collision == fit.disable_furniture_collision \
				and reverse.any(func(row): return row.id == anchor.id and row.recommended_world_origin.is_equal_approx(fit.origin))
			previous_delta = delta
		_check(valid, "symmetric fits, ordering, tolerance and capacity " + str(anchor.id))
	_check(reverse_count == pair_count, "pair count reciprocal without orphan or empty records")
	return pair_count


func _compatible_ids(anchor_id: String) -> Array:
	var ids := _catalog.list_compatible_animations_for_anchor(anchor_id).map(func(row): return row.id)
	ids.sort()
	return ids


func _check_scene_positions(anchors: Array, audit: Dictionary, motions: Array, pair_count: int) -> void:
	var scene := load(ISLAND) as PackedScene
	var island := scene.instantiate()
	var structure := island.get_node("Landscape/Structures")
	var ranges := {"L1": Vector2(3.35, 4.1), "L2": Vector2(7.75, 8.30), "B1": Vector2(-0.41, 0.55)}
	var by_surface := {}
	for row: Dictionary in audit.surfaces:
		by_surface[row.id] = row
	var checked: Array = []
	for anchor: Dictionary in anchors:
		var origin := _vec3(anchor.world_origin)
		var stand := _vec3(anchor.interact_pos)
		var normal := Vector3(anchor.facing_normal[0], 0.0, anchor.facing_normal[1])
		var bounds: Vector2 = ranges[anchor.floor_id]
		_check(absf(normal.length() - 1.0) < EPS and normal.dot(stand - origin) > 0.10, "unit normal faces standing side " + str(anchor.id))
		_check(bounds.x <= origin.y and origin.y <= bounds.y and bounds.x <= stand.y and stand.y <= bounds.y \
			and origin.x >= 49 and origin.x <= 83 and origin.z >= 48 and origin.z <= 83 \
			and absf(origin.y - anchor.floor_world_y) < EPS, "within its floor and villa bounds " + str(anchor.id))
		_check(not checked.any(func(other): return other.distance_to(origin) <= 0.32), "distinct contact locations " + str(anchor.id))
		checked.append(origin)
		var floor_faces := _faces(structure, anchor.standing_mesh)
		_check(_intersects(floor_faces, stand + Vector3.UP * 0.036, stand - Vector3.UP * 0.036),
			"standing position has physical mesh support " + str(anchor.id))
		if anchor.has("deck_edge_probe_m"):
			var offset := normal * float(anchor.deck_edge_probe_m)
			var inside := origin + offset
			var outside := origin - offset
			_check(_intersects(floor_faces, inside + Vector3.UP * 0.036, inside - Vector3.UP * 0.036)
				and not _intersects(floor_faces, outside + Vector3.UP * 0.036, outside - Vector3.UP * 0.036),
				"surveyed deck normal points from the glass toward the deck " + str(anchor.id))
		var target := origin + Vector3.UP * float(anchor.surface_rel_y)
		var precise_height: bool = anchor.get("audit_seat_contact", false) or anchor.has("collision_render_mesh")
		var ray_axis := Vector3.UP * (0.003 if precise_height else 0.022)
		if anchor.anchor_type == "wall_vertical":
			ray_axis = normal * 0.115
		_check(_intersects(_faces(structure, anchor.surface_mesh), target - ray_axis, target + ray_axis),
			"placement surface intersects its imported mesh " + str(anchor.id))
		if anchor.has("audit_surface_id"):
			var measured: Dictionary = by_surface[anchor.audit_surface_id]
			_check(absf(target.y - measured.world_y) < EPS, "exact referenced render elevation " + str(anchor.id))
		if anchor.has("audit_floor_id"):
			_check(absf(anchor.floor_world_y - by_surface[anchor.audit_floor_id].world_y) < EPS,
				"exact referenced basin floor " + str(anchor.id))
		if anchor.has("audit_collision_id") or anchor.has("collision_mesh"):
			var collision_target := origin + Vector3.UP * float(anchor.collision_rel_y)
			var collision_name: String = by_surface[anchor.audit_collision_id].source.get_file() if anchor.has("audit_collision_id") else anchor.collision_mesh
			var scope := structure.get_node(str(anchor.get("collision_scope", ".")))
			var collision_faces := _faces(scope, "*" if anchor.has("collision_scope") else collision_name, true)
			var tolerance := 0.003 if anchor.get("audit_seat_contact", false) else 0.035
			_check(_intersects(collision_faces, collision_target - Vector3.UP * tolerance, collision_target + Vector3.UP * tolerance),
				"collision elevation intersects proxy geometry " + str(anchor.id))
		if anchor.has("collision_render_mesh"):
			var collision_target := origin + Vector3.UP * float(anchor.collision_rel_y)
			_check(_intersects(_faces(structure, anchor.collision_render_mesh), collision_target + Vector3.UP * 0.002,
				collision_target - Vector3.UP * 0.002), "runtime trimesh collision elevation " + str(anchor.id))
	_check_pair_geometry(structure, anchors, motions, pair_count)
	island.free()
	_face_cache.clear()


func _check_pair_geometry(structure: Node, anchors: Array, motions: Array, expected_pairs: int) -> void:
	var by_id := {}
	for motion: Dictionary in motions:
		by_id[motion.id] = motion
	var pair_count := 0
	var sample_count := 0
	for motion: Dictionary in motions:
		for slot: Dictionary in motion.slots:
			sample_count += int(slot.samples)
	_check(motions.size() == 60 and sample_count == 40804, "geometry uses all 40804 original audit samples through their envelopes")
	for anchor: Dictionary in anchors:
		var origin := _vec3(anchor.world_origin)
		var normal := Vector3(anchor.facing_normal[0], 0.0, anchor.facing_normal[1])
		var floor_faces := _faces(structure, anchor.standing_mesh)
		for connected_mesh: String in anchor.get("standing_mesh_alternates", []):
			var connected_faces := _faces(structure, connected_mesh)
			_check(not connected_faces.is_empty(), "named continuous supporting mesh is present: " + connected_mesh)
			# Combine explicit connected floor surfaces without mutating the shared face cache.
			floor_faces = floor_faces + connected_faces
		var deck_faces := _faces(structure, "02_TeakDeck") if anchor.id == "l2_terrace_sofa" else PackedVector3Array()
		var mattress_faces := _faces(structure, anchor.surface_mesh) if anchor.anchor_type == "bed_surface" else PackedVector3Array()
		var cushion_faces := _faces(structure, anchor.surface_mesh) if anchor.get("audit_seat_contact", false) else PackedVector3Array()
		var clearance := {}
		for mesh_name: String in anchor.get("clearance_meshes", []):
			var faces := _faces(structure, mesh_name)
			_check(not faces.is_empty(), "adjacent furniture mesh is present " + mesh_name)
			clearance[mesh_name] = faces
		for action: Dictionary in _catalog.list_compatible_animations_for_anchor(anchor.id):
			var fit := _catalog.compute_group_transform(anchor.id, action.id)
			var failures := {}
			for slot: Dictionary in by_id[action.id].slots:
				_check_slot_geometry(anchor, slot, fit, origin, normal, floor_faces, deck_faces, mattress_faces, failures)
				_check_seat_clearance(anchor, action, slot, fit.transform, cushion_faces, clearance, failures)
			_check(failures.is_empty(), "pair geometry %s / %s %s" % [anchor.id, action.id, str(failures)])
			pair_count += 1
	_check(pair_count == expected_pairs and pair_count > 222, "all compatible placements are audited, including new furniture")
	print("Audited live placement geometry for ", pair_count, " compatible pairs")


func _check_slot_geometry(anchor: Dictionary, slot: Dictionary, fit: Dictionary, origin: Vector3, normal: Vector3,
		floor_faces: PackedVector3Array, deck_faces: PackedVector3Array, mattress_faces: PackedVector3Array,
		failures: Dictionary) -> void:
	var kind := String(anchor.anchor_type)
	var guarded := kind in ["railing_fence", "wall_vertical", "table_surface", "desk_surface", "pool_deep_edge"]
	var backed := anchor.has("seat_back_depth_m")
	var edge_probe := anchor.has("deck_edge_probe_m")
	var side_limit := 0.02 if edge_probe else -0.005
	var back_limit := -float(anchor.get("seat_back_depth_m", 0.0))
	var on_bed: bool = kind == "bed_surface" and (slot.torso_uprightness.median < 0.55 or slot.min_sole_y > 0.21)
	for pose: Dictionary in slot.parity_poses:
		var sampled: Array = ["Hips", "Chest", "LeftFoot", "RightFoot", "LeftLowerLeg", "RightLowerLeg"]
		if on_bed:
			sampled.append("Head")
		if on_bed or edge_probe:
			sampled.append_array(["LeftToes", "RightToes"])
		for bone: String in sampled:
			if not pose.has(bone):
				continue
			var local := _vec3(pose[bone])
			var world: Vector3 = fit.transform * local
			var depth := (world - origin).dot(normal)
			var low_support := bone.ends_with("Foot") or bone.ends_with("LowerLeg") or bone.ends_with("Toes")
			var grounded := low_support and local.y <= 0.24
			if guarded and depth < side_limit and (kind != "pool_deep_edge" or grounded):
				failures["usable_side"] = [slot.id, bone, snappedf(depth, 0.001)]
			if backed and depth < back_limit and (bone == "Hips" or bone == "Chest" or grounded):
				failures["seat_back"] = [slot.id, bone, snappedf(depth, 0.001)]
			if on_bed:
				var surface_y: float = anchor.floor_world_y + anchor.surface_rel_y
				var center := Vector3(world.x, surface_y, world.z)
				if not _intersects(mattress_faces, center + Vector3.UP * 0.15, center - Vector3.UP * 0.10):
					failures["mattress"] = [slot.id, bone, world.snapped(Vector3.ONE * 0.01)]
			elif grounded:
				var center := Vector3(world.x, origin.y, world.z)
				var supported := _intersects(floor_faces, center + Vector3.UP * 0.19, center - Vector3.UP * 0.14)
				if not supported and not deck_faces.is_empty():
					supported = _intersects(deck_faces, center + Vector3.UP * 0.05, center - Vector3.UP * 0.51)
				if not supported:
					failures["floor_mesh"] = [slot.id, bone, world.snapped(Vector3.ONE * 0.01)]

	# The audit minima and maxima cover every original capture sample, not just the three playback checkpoints.
	var guards: Array = ["Hips", "Chest", "LeftSole", "RightSole", "TorsoBack", "TorsoFront"]
	if on_bed:
		guards.append_array(["Head", "LeftToes", "RightToes", "LeftLowerLeg", "RightLowerLeg"])
	elif edge_probe:
		guards.append_array(["LeftToes", "RightToes"])
	for name: String in guards:
		var stats: Dictionary = slot.points.get(name, slot.bones.get(name, {}))
		if stats.is_empty():
			continue
		var ground_probe: bool = (name.ends_with("Sole") or name.ends_with("Toes")) and stats.median_y <= 0.16
		for x in [stats.min_x, stats.max_x]:
			for z in [stats.min_z, stats.max_z]:
				var world: Vector3 = fit.transform * Vector3(x, stats.median_y, z)
				var depth := (world - origin).dot(normal)
				if guarded and depth < side_limit and (kind != "pool_deep_edge" or ground_probe):
					failures["envelope_side"] = [slot.id, name, snappedf(depth, 0.001)]
				if backed and depth < back_limit:
					failures["envelope_seat"] = [slot.id, name, snappedf(depth, 0.001)]
				if on_bed:
					var center := Vector3(world.x, anchor.floor_world_y + anchor.surface_rel_y, world.z)
					if not _intersects(mattress_faces, center + Vector3.UP * 0.15, center - Vector3.UP * 0.10):
						failures["envelope_mattress"] = [slot.id, name, world.snapped(Vector3.ONE * 0.01)]
				elif ground_probe:
					var center := Vector3(world.x, origin.y, world.z)
					var supported := _intersects(floor_faces, center + Vector3.UP * 0.19, center - Vector3.UP * 0.14)
					if not supported and not deck_faces.is_empty():
						supported = _intersects(deck_faces, center + Vector3.UP * 0.05, center - Vector3.UP * 0.51)
					if not supported:
						failures["envelope_floor"] = [slot.id, name, world.snapped(Vector3.ONE * 0.01)]


func _check_seat_clearance(anchor: Dictionary, action: Dictionary, slot: Dictionary, placement: Transform3D,
		cushion_faces: PackedVector3Array, clearance: Dictionary, failures: Dictionary) -> void:
	var inferred: Variant = slot.get("inferred_seat_y")
	if not cushion_faces.is_empty() and inferred != null and absf(inferred - action.reference_surface_y) < 0.05:
		var seat: Dictionary = slot.points.PelvicSeatProxy
		var cushion_y: float = anchor.floor_world_y + anchor.surface_rel_y
		# A seat-height role must keep its pelvic support envelope over the actual cushion.
		for x in [seat.min_x, seat.max_x]:
			for z in [seat.min_z, seat.max_z]:
				var point := placement * Vector3(x, seat.median_y, z)
				var center := Vector3(point.x, cushion_y, point.z)
				if not _intersects(cushion_faces, center + Vector3.UP * 0.06, center - Vector3.UP * 0.06):
					failures["cushion_support"] = [slot.id, point.snapped(Vector3.ONE * 0.01)]
	for name: String in clearance:
		var faces: PackedVector3Array = clearance[name]
		for part: String in ["Hips", "Chest", "Head", "TorsoFront", "TorsoBack", "LeftPalm", "RightPalm",
				"LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot", "LeftSole", "RightSole", "LeftToes", "RightToes"]:
			var bounds: Dictionary = slot.points.get(part, slot.bones.get(part, {}))
			if bounds.is_empty():
				continue
			for x in [bounds.min_x, bounds.max_x]:
				for z in [bounds.min_z, bounds.max_z]:
					var bottom := placement * Vector3(x, bounds.min_y, z) - Vector3.UP * 0.012
					var top := placement * Vector3(x, bounds.max_y, z) + Vector3.UP * 0.012
					if _intersects(faces, bottom, top) or (
							_intersects(faces, top, top + Vector3.UP) and _intersects(faces, bottom, bottom - Vector3.UP)):
						failures["adjacent_furniture"] = [name, slot.id, part, bottom.snapped(Vector3.ONE * 0.01)]


func _check_transforms() -> void:
	_expect_fit("l2_terrace_sofa", "kk_isu_onani_all", 8.25, 0.0, 0.0, true)
	_expect_fit("l1_dining_table", "kk_tsukue_back_all", 4.01005, 0.01005, 0.01005, true)
	_expect_fit("l2_suite_01_bed", "kk_guawase_all", 8.54726, 0.74726, 0.50397, true)
	_expect_fit("l2_suite_01_bed", "mmd_43916ffe3d35_all", 7.84307, 0.04307, 0.04307, true)
	_expect_fit("l1_seaview_railing", "kk_fence_back_all", 4.0, 0.0, 0.04707, false)
	_expect_fit("l1_open_connector_railing", "kk_fence_back_all", 4.0, 0.0, 0.04709, false)
	_expect_fit("b1_spa_deep_edge", "kk_pool_back_all", -0.20676, 0.14324, 0.14324, false)
	_expect_fit("l1_lounge_floor", "mmd_6e891982bb51_all", 3.616, -0.384, 0.0, false)
	_expect_fit("l1_lounge_floor", "kk_guawase_all", 4.24329, 0.24329, 0.0, false)
	_expect_fit("b1_shower_glass", "kk_shower_onani_all", 0.50, 0.0, 0.0, false)
	_expect_fit("l2_round_pool_shallow", "mmd_86e40adc8f14_all", 7.85, 0.0, 0.0, false)
	_check(_catalog.list_compatible_animations_for_anchor("b1_spa_deep_edge").map(func(row): return row.id) \
		== ["kk_pool_paizuri_all", "kk_pool_back_all"], "deep pool reserved for the two audited rim clips")
	_check(_catalog.compute_group_transform("l2_terrace_sofa", "mmd_aec34d147925_all").is_empty(),
		"height rejection even when type and capacity match")
	_check(_catalog.compute_group_transform("l1_dining_chair", "kk_isu_taimen_all").is_empty(),
		"reject two actors at the single chair")
	var rattan := "l1_west_garden_rattan_chair"
	_check(not _catalog.compute_group_transform(rattan, "kk_isu_onani_all").is_empty()
		and not _catalog.compute_group_transform(rattan, "kk_isu_taimen_all").is_empty()
		and _catalog.compute_group_transform(rattan, "kk_bench_fera_all").is_empty(),
		"rattan chair supports safe solo and pair casts and excludes the tea-table obstruction")
	_check(_catalog.compute_group_transform("l2_suite_01_bed", "mmd_7869c66910b9_all").is_empty(),
		"reject three actors at the two-actor bed")
	_check(_catalog.list_compatible_anchors_for_animation("mmd_86e40adc8f14_all", "10:00").any(
		func(row): return row.id == "l1_courtyard_edge"), "courtyard supports morning")
	_check(not _catalog.list_compatible_anchors_for_animation("mmd_86e40adc8f14_all", "13:00").any(
		func(row): return row.id == "l1_courtyard_edge"), "courtyard keeps preparation lane clear")


func _expect_fit(anchor_id: String, anim_id: String, y: float, offset: float, delta: float, mute_collision: bool) -> void:
	var result := _catalog.compute_group_transform(anchor_id, anim_id)
	if not _check(not result.is_empty(), "expected fit " + anchor_id + " / " + anim_id):
		return
	_check(absf(result.origin.y - y) < EPS and absf(result.y_offset - offset) < EPS \
		and absf(result.height_delta_m - delta) < EPS and result.disable_furniture_collision == mute_collision,
		"expected height and collision policy %s / %s (%s)" % [anchor_id, anim_id, str(result.origin.y)])
	var mapped: Vector3 = result.transform * result.contact_local
	_check(mapped.is_equal_approx(result.support_position) and absf(result.standing_normal.length() - 1.0) < EPS,
		"authored support maps onto the calibrated placement point " + anchor_id + " / " + anim_id)


func _check_query_isolation() -> void:
	var fresh := CATALOG.new()
	_check(not fresh.get_anchor("l1_lounge_floor").is_empty() and fresh.loaded, "first query loads and caches both files")
	var anchor := fresh.get_anchor("l1_lounge_floor")
	anchor.world_origin[0] = -100
	var profile := fresh.get_animation_profile("kk_guawase_all")
	profile.roles.clear()
	var matches := fresh.list_compatible_animations_for_anchor("l1_lounge_floor")
	matches[0].allowed_anchor_types.clear()
	_check(fresh.get_anchor("l1_lounge_floor").world_origin[0] == 66.0 \
		and fresh.get_animation_profile("kk_guawase_all").roles == ["A", "B"] \
		and not fresh.list_compatible_animations_for_anchor("l1_lounge_floor")[0].allowed_anchor_types.is_empty(),
		"cached rows are protected from caller mutations")
	_check(fresh.get_anchor("unknown").is_empty() and fresh.get_animation_profile("unknown").is_empty() \
		and fresh.compute_group_transform("l1_lounge_floor", "unknown").is_empty() \
		and fresh.list_anchors_by_zone("unknown").is_empty() \
		and fresh.list_compatible_animations_for_anchor("unknown").is_empty() \
		and fresh.list_compatible_anchors_for_animation("unknown").is_empty(), "unknown identifiers return empty values")


func _faces(structure: Node, mesh_name: String, collision_only: bool = false) -> PackedVector3Array:
	var key := "%d/%s/%s" % [structure.get_instance_id(), mesh_name, str(collision_only)]
	if _face_cache.has(key):
		return _face_cache[key]
	var result := PackedVector3Array()
	for source: Node in structure.find_children(mesh_name, "Node3D", true, false):
		if not collision_only and source is MeshInstance3D and source.mesh != null:
			result.append_array(_transform(source) * source.mesh.get_faces())
		if source is StaticBody3D:
			for node: CollisionShape3D in source.find_children("*", "CollisionShape3D", true, false):
				if node.shape is ConcavePolygonShape3D:
					result.append_array(_transform(node) * node.shape.get_faces())
				elif node.shape is ConvexPolygonShape3D:
					var points: PackedVector3Array = node.shape.points
					var triangles := Geometry3D.tetrahedralize_delaunay(points)
					var xf := _transform(node)
					for i in range(0, triangles.size(), 4):
						for f in [[0, 1, 2], [0, 1, 3], [0, 2, 3], [1, 2, 3]]:
							for vertex: int in f:
								result.append(xf * points[triangles[i + vertex]])
	_face_cache[key] = result
	return result


func _intersects(faces: PackedVector3Array, a: Vector3, b: Vector3) -> bool:
	var direction := (b - a).normalized()
	var max_distance_squared := a.distance_squared_to(b)
	for i in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(a, direction, faces[i], faces[i + 1], faces[i + 2])
		if hit != null and a.distance_squared_to(hit) <= max_distance_squared:
			return true
	return false


func _transform(node: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	while node != null:
		result = node.transform * result
		node = node.get_parent() as Node3D
	return result


func _vec3(row: Array) -> Vector3:
	return Vector3(row[0], row[1], row[2])


func _json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _check(condition: bool, message: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + message)
	return condition

