extends SceneTree
## Reproduce the paired review pose sampler and measure the island's imported geometry.
const CATALOG := "res://assets/animations/paired_motion_review/catalog.json"
const REVIEW_SCENE := "res://scenes/tools/character_mmd_vrm_validation.tscn"
const ROSTER := "res://assets/characters/vrm_roster/roster_manifest.json"
const ISLAND := "res://scenes/clover_island.tscn"
const JSON_PATH := "res://data/autochess/h_animation_height_audit.json"
const REPORT_PATH := "res://plans/13_h_animation_height_audit_report.md"
const SHARED := preload("res://scripts/characters/shared_humanoid_motion.gd")
const LEGACY := preload("res://scripts/tools/paired_motion_legacy_actor.gd")
const RIG := preload("res://scripts/characters/humanoid_rig.gd")
const MIN_SAMPLES := 49
const LONG_CLIP_SAMPLE_HZ := 15.0
const GROUND_TOLERANCE := 0.08
const BONES := [
	"LeftFoot", "RightFoot", "LeftToes", "RightToes", "LeftLowerLeg", "RightLowerLeg",
	"Hips", "HipsNamed", "Chest", "UpperChest", "Head", "LeftHand", "RightHand",
]
const SIDES := ["Left", "Right"]
const CATEGORY_LABELS := {
	"floor_standing": "地面站立或蹲姿",
	"floor_kneeling": "地面跪姿或四点支撑",
	"floor_lying": "接近基准面的平卧姿态",
	"chair_or_sofa_seat": "椅子、沙发或床沿坐姿",
	"table_or_bed_elevated": "床、桌或其他抬高承托面",
	"hand_brace_surface": "手掌水平支撑候选",
	"wall_brace": "竖直支撑候选",
	"pool_or_water_edge": "目录指定水域，几何见各槽位",
	"mixed_multi_height": "多高度或腾空姿态",
	"uncertain": "几何接触证据不足",
}

var _models := {}
var _calibrations := {}
var _mesh_cache := {}
var _problems: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var catalog := _read_json(CATALOG)
	for profile: Dictionary in _read_json(ROSTER).get("characters", []):
		_models[profile.char_id] = profile.vrm_path
	var packs := {}
	for pack: Dictionary in catalog.get("packs", []):
		packs[pack.id] = pack
	if packs.size() != 60 or catalog.get("entries", []).size() != 60:
		_fail("Expected 60 main-library packs and entries")
		quit(1)
		return
	for id in ["furina", "lumine"]:
		_calibrate(_models.get(id, ""))
	var rows: Array = []
	var seen := {}
	var parity: Array = []
	for entry: Dictionary in catalog.entries:
		var pack: Dictionary = packs.get(entry.pack, {})
		if pack.is_empty() or seen.has(entry.pack):
			_fail("Missing or repeated main-library pack: " + str(entry.pack))
			continue
		seen[entry.pack] = true
		var row := await _audit_pack(entry, pack)
		rows.append(row)
		if "--verify-playback" in OS.get_cmdline_user_args() and _needs_parity(row, parity):
			parity.append(await _verify_playback(row))
	var furniture := _audit_furniture()
	var slots := 0
	var total_samples := 0
	for row: Dictionary in rows:
		slots += row.slots.size()
		for slot: Dictionary in row.slots:
			total_samples += slot.samples
	if rows.size() != 60 or slots != 122 or furniture.surfaces.is_empty():
		_fail("Coverage mismatch")
	if not _problems.is_empty():
		quit(1)
		return
	var report := {
		"schema": 1, "unit": "m", "engine": Engine.get_version_info().string,
		"catalog": CATALOG, "playback_scene": REVIEW_SCENE, "island_scene": ISLAND,
		"sampling": {
			"min_samples_per_slot": MIN_SAMPLES, "long_clip_sample_hz_floor": LONG_CLIP_SAMPLE_HZ,
			"inclusive_endpoints": true, "authors_fps": catalog.fps,
			"time_basis": "Uniform absolute time, from 0 to catalog duration inclusive; production actor clamps to clip length",
			"space": "Godot Y-up world coordinates in the identity review stage",
			"ground_snap": false, "partner_collisions": false, "secondary_spring_physics_sampled": false,
			"playback_parity": parity, "ground_anomaly_threshold_m": GROUND_TOLERANCE,
			"contact_points": "Foot and toe local rest shoe envelopes, wrist-to-knuckle palm centers, and pelvis/torso/head anatomical proxies",
		},
		"counts": {"motions": rows.size(), "slots": slots, "slot_samples": total_samples},
		"reference_vrms": {"furina": _calibrations[_models.furina].reference, "lumine": _calibrations[_models.lumine].reference},
		"slot_model_calibrations": {},
		"furniture": furniture, "motions": rows,
	}
	for path in _calibrations:
		report.slot_model_calibrations[path] = _calibrations[path].reference
	if not _write(JSON_PATH, JSON.stringify(report, "\t") + "\n") or not _write(REPORT_PATH, _markdown(report)):
		quit(1)
		return
	print("PASS %d motions, %d slots, %d samples, %d furniture rows, %d playback comparisons" % [
		rows.size(), slots, total_samples, furniture.surfaces.size(), parity.size(),
	])
	quit()

func _fail(message: String) -> void:
	_problems.append(message)
	push_error(message)

func _read_json(path: String) -> Dictionary:
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not value is Dictionary:
		_fail("Invalid JSON: " + path)
		return {}
	return value

func _write(path: String, content: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail("Unable to write " + path)
		return false
	return file.store_string(content)

func _audit_pack(entry: Dictionary, pack: Dictionary) -> Dictionary:
	var role_map := {}
	for role: Dictionary in pack.roles:
		role_map[role.id] = role
	var stage := Node3D.new()
	root.add_child(stage)
	var roles: Array = []
	for role_id: String in entry.roles:
		if not role_map.has(role_id):
			_fail("Missing role %s in %s" % [role_id, pack.id])
			continue
		var role: Dictionary = role_map[role_id]
		var model: String = _models.get(role.profile, role.model) if role.get("shared", false) else role.model
		var clip := load(role.motion) as Animation
		var calibration := _calibrate(model)
		if clip == null or calibration.is_empty() or (role.get("shared", false) and clip.get_meta("shared_humanoid_schema", 0) != 1):
			_fail("Invalid actor inputs for %s/%s" % [pack.id, role_id])
			continue
		var instance = (SHARED if role.get("shared", false) else LEGACY).new()
		instance.name = "Role" + role_id
		instance.auto_play = false
		instance.model_resource = model
		instance.motion_resource = role.motion
		instance.profile_resource = role.report
		instance.environment_mask = 1
		instance.set_meta("material_profile", role.profile)
		if role.get("shared", false):
			instance.translation_policy = role.get("translation_policy", "height_scaled")
			instance.position = _v(role.get("presentation_offset", [0, 0, 0]))
			instance.preview_pose_only = true
		stage.add_child(instance)
		if not instance.ready_for_review:
			await instance.initialized
		instance.set_process(false)
		instance.set_physics_enabled(false, false)
		var rig := RIG.new()
		if not rig.setup(instance.skeleton):
			_fail("Invalid humanoid rig for %s/%s" % [pack.id, role_id])
			continue
		var history := {}
		for bone in BONES + ["LeftSole", "RightSole", "PelvicSeatProxy", "TorsoSupportProxy", "TorsoFront", "TorsoBack", "HeadCrownProxy", "LeftPalm", "RightPalm", "CharacterRoot"]:
			history[bone] = []
		roles.append({
			"actor": instance, "role": role, "model": model, "calibration": calibration,
			"map": _human_indices(rig), "history": history, "body_y": [], "sole_y": [],
			"hips_above_sole": [], "hips_above_knees": [], "torso_upright": [], "torso_forwards": [],
			"left_palm_normals": [], "right_palm_normals": [], "parity_poses": [],
		})
	var duration: float = pack.duration
	var intervals := maxi(MIN_SAMPLES - 1, ceili(duration * LONG_CLIP_SAMPLE_HZ))
	intervals += intervals % 2
	for i in intervals + 1:
		var time := duration * float(i) / intervals
		for row: Dictionary in roles:
			row.actor.sample_time(time)
			_sample_role(row)
			if i == 0 or i * 2 == intervals or i == intervals:
				row.parity_poses.append(_world_pose(row.actor.skeleton, row.map))
	var placement: Dictionary = pack.get("placement", {})
	var authored_prop := str(placement.get("prop_needed", ""))
	var slots: Array = []
	for role_row: Dictionary in roles:
		slots.append(_summarize_role(role_row, duration, authored_prop))
	stage.queue_free()
	await process_frame
	var seats: Array = []
	var surfaces: Array = []
	var walls: Array = []
	var categories: Array = []
	var min_body_y := INF
	for slot: Dictionary in slots:
		min_body_y = minf(min_body_y, slot.min_body_y)
		if slot.inferred_seat_y != null:
			seats.append({"slot": slot.id, "y": slot.inferred_seat_y, "point": slot.points.PelvicSeatProxy.median})
		for surface: Dictionary in slot.inferred_surfaces:
			surfaces.append(surface)
		for wall: Dictionary in slot.inferred_wall_contact:
			walls.append(wall)
		if slot.contact_category not in categories:
			categories.append(slot.contact_category)
	var category := _pack_category(slots, categories, authored_prop)
	return {
		"id": entry.id, "pack": pack.id, "source_library": pack.source_library,
		"duration_s": duration, "source_frame_range": [pack.frame_start, pack.frame_end], "slots": slots, "contact_category": category,
		"slot_contact_categories": categories, "inferred_seat_y": seats,
		"inferred_surface_y": surfaces, "inferred_wall_contact": walls,
		"min_body_y": _r(min_body_y), "root_y_offset_needed": _r(-min_body_y),
		"ground_anomaly": "below_zero" if min_body_y < -GROUND_TOLERANCE else ("above_zero" if min_body_y > GROUND_TOLERANCE else "within_tolerance"),
		"authored_placement": placement,
		"category_provenance": "geometry with catalog water context" if category == "pool_or_water_edge" else "geometry; wall context documented per slot",
	}

func _effective_basis(skeleton: Skeleton3D, index: int) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(index)

func _human_indices(rig: RefCounted) -> Dictionary:
	var indices: Dictionary = rig.semantic_bones.duplicate()
	var named_hips: int = rig.skeleton.find_bone("Hips")
	if named_hips >= 0:
		indices.HipsNamed = named_hips
	return indices

func _world_pose(skeleton: Skeleton3D, indices: Dictionary) -> Dictionary:
	var pose := {}
	for bone: String in BONES:
		if indices.has(bone):
			pose[bone] = _xyz(_effective_basis(skeleton, indices[bone]).origin)
	return pose

func _needs_parity(row: Dictionary, results: Array) -> bool:
	if results.is_empty() or not results.any(func(r): return r.slot_count == row.slots.size()):
		return true
	return row.slots.any(func(s): return s.presentation_offset != [0.0, 0.0, 0.0]) and not results.any(func(r): return r.nonzero_presentation_offset)

func _verify_playback(row: Dictionary) -> Dictionary:
	var review = load(REVIEW_SCENE).instantiate()
	root.add_child(review)
	for i in 120:
		if review.initialized:
			break
		await process_frame
	if not review.initialized:
		_fail("Review scene did not initialize")
		review.queue_free()
		return {}
	if review.current_entry != row.id:
		await review.select_entry(row.id)
	review.playing = false
	var max_difference := 0.0
	for i in 3:
		review._seek_animation(row.duration_s * i / 2.0)
		for slot: Dictionary in row.slots:
			var actor = review.actors[slot.id]
			var rig := RIG.new()
			rig.setup(actor.skeleton)
			var actual := _world_pose(actor.skeleton, _human_indices(rig))
			for bone in actual:
				max_difference = maxf(max_difference, _v(actual[bone]).distance_to(_v(slot.parity_poses[i][bone])))
	review.queue_free()
	await process_frame
	if max_difference > 0.0001:
		_fail("Playback parity mismatch in %s: %.6f m" % [row.id, max_difference])
	return {"entry": row.id, "slot_count": row.slots.size(), "tested_times": 3,
		"nonzero_presentation_offset": row.slots.any(func(s): return s.presentation_offset != [0.0, 0.0, 0.0]),
		"max_bone_discrepancy_m": max_difference}

func _calibrate(path: String) -> Dictionary:
	if _calibrations.has(path):
		return _calibrations[path]
	var packed := load(path) as PackedScene if not path.is_empty() else null
	if packed == null:
		_fail("Missing VRM: " + path)
		return {}
	var actor := packed.instantiate() as Node3D
	var skeleton := actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var rig := RIG.new()
	if skeleton == null or not rig.setup(skeleton):
		_fail("Missing rest skeleton: " + path)
		actor.free()
		return {}
	var rest := {}
	var skeleton_transform := _xform(skeleton)
	var indices := _human_indices(rig)
	for bone: String in indices:
		rest[bone] = skeleton_transform * skeleton.get_bone_global_rest(indices[bone])
	var mesh_max := -INF
	var mesh_min := INF
	var crown := -INF
	var head_bind_max := -INF
	var foot_points := {"Left": [], "Right": []}
	for node: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or node.skin == null:
			continue
		var mesh_transform := _xform(node)
		for i in node.mesh.get_surface_count():
			var arrays := node.mesh.surface_get_arrays(i)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var binds: Variant = arrays[Mesh.ARRAY_BONES]
			var weights: Variant = arrays[Mesh.ARRAY_WEIGHTS]
			var bind_stride := 0 if binds == null or vertices.is_empty() else int(binds.size() / float(vertices.size()))
			var material := node.mesh.surface_get_material(i)
			var material_name := str(material.resource_name).to_lower() if material else ""
			var face_material := material_name.contains("face") or material_name.contains("skin") or material_name.contains("body") \
				or material_name in ["颜", "颜2", "顔", "顔2", "面", "面1", "面2", "脸", "体", "体2", "肌", "皮肤"]
			for j in vertices.size():
				var point: Vector3 = mesh_transform * vertices[j]
				mesh_min = minf(mesh_min, point.y)
				mesh_max = maxf(mesh_max, point.y)
				if absf(point.x - rest.Head.origin.x) < 0.16 and absf(point.z - rest.Head.origin.z) < 0.18:
					crown = maxf(crown, point.y)
					if face_material and bind_stride > 0 and weights != null:
						for k in bind_stride:
							var bind: int = binds[j * bind_stride + k]
							var name: StringName = node.skin.get_bind_name(bind)
							if weights[j * bind_stride + k] >= 0.5 and (name == &"Head" or node.skin.get_bind_bone(bind) == rig.semantic_bones.Head):
								head_bind_max = maxf(head_bind_max, point.y)
				for side: String in SIDES:
					var ankle: Vector3 = rest[side + "Foot"].origin
					var toe: Vector3 = rest.get(side + "Toes", rest[side + "Foot"]).origin
					var left_bound := minf(ankle.x, toe.x) - 0.08
					var right_bound := maxf(ankle.x, toe.x) + 0.08
					if signf(point.x) == signf(ankle.x) and point.x >= left_bound and point.x <= right_bound \
						and point.z >= minf(ankle.z, toe.z) - 0.09 and point.z <= maxf(ankle.z, toe.z) + 0.12 \
						and point.y <= ankle.y - 0.004:
						foot_points[side].append(point)
	var scale_m: float = rest.Hips.origin.y - mesh_min
	var sole := {}
	var baseline_sole := {}
	for side: String in SIDES:
		var points: Array = foot_points[side]
		if points.is_empty():
			_fail("No shoe envelope vertices for %s/%s" % [path, side])
			continue
		var shoe_min := INF
		for point: Vector3 in points:
			shoe_min = minf(shoe_min, point.y)
		baseline_sole[side] = _r(shoe_min)
		var ankles: Transform3D = rest[side + "Foot"]
		var toes: Transform3D = rest.get(side + "Toes", ankles)
		var forward := (toes.origin - ankles.origin) * Vector3(1.0, 0.0, 1.0)
		var footprint: Array = []
		for point: Vector3 in points:
			if point.y <= shoe_min + 0.027:
				var forefoot: bool = (point - toes.origin).dot(forward) >= -0.0015 and rest.has(side + "Toes")
				var key := side + ("Toes" if forefoot else "Foot")
				var local_point: Vector3 = rest[key].affine_inverse() * point
				var rounded := local_point.snapped(Vector3.ONE * 0.0075)
				var sample := [key, rounded]
				if not footprint.has(sample):
					footprint.append(sample)
		sole[side] = footprint
	if sole.size() != 2 or not is_finite(mesh_max) or not is_finite(crown):
		_fail("Incomplete shoe or crown geometry: " + path)
		actor.free()
		return {}
	var anatomical_crown := head_bind_max if is_finite(head_bind_max) else lerpf(rest.Head.origin.y, crown, 0.74)
	var foot_forward := Vector3.ZERO
	for side: String in SIDES:
		if rest.has(side + "Toes"):
			foot_forward += rest[side + "Toes"].origin - rest[side + "Foot"].origin
	foot_forward.y = 0.0
	if foot_forward.length_squared() < 0.0001:
		foot_forward = Vector3.BACK
	var chest: Transform3D = rest.get("Chest", rest.get("UpperChest", rest.Head))
	var torso_forward_local := chest.basis.inverse() * foot_forward.normalized()
	var baseline := {}
	for bone: String in BONES:
		baseline[bone] = _xyz(rest[bone].origin) if rest.has(bone) else null
	var reference := {
		"model": path, "rest_mesh_min_y": _r(mesh_min), "rest_visual_crown_y": _r(crown),
		"rest_visual_max_vertex_y": _r(mesh_max), "rest_anatomical_crown_proxy_y": _r(anatomical_crown),
		"rest_visual_height_m": _r(mesh_max - minf(baseline_sole.Left, baseline_sole.Right)),
		"rest_anatomical_height_proxy_m": _r(anatomical_crown - minf(baseline_sole.Left, baseline_sole.Right)),
		"crown_method": "head-weighted body or face vertices" if is_finite(head_bind_max) else "interpolated between Head joint and visual crown",
		"rest_bones": baseline, "rest_soles": baseline_sole, "seat_proxy_depth_m": _r(scale_m * 0.105),
		"pelvis_bone": str(skeleton.get_bone_name(rig.pelvis)),
		"named_hips_bone": "Hips" if rest.has("HipsNamed") else null,
		"rest_torso_length_m": _r(rest.Head.origin.distance_to(rest.Hips.origin)),
	}
	actor.free()
	var calibration := {"sole": sole, "scale_m": scale_m, "reference": reference,
		"torso_forward_local": torso_forward_local, "head_local": rest.Head.affine_inverse() * Vector3(rest.Head.origin.x, anatomical_crown, rest.Head.origin.z)}
	_calibrations[path] = calibration
	return calibration

func _sample_role(row: Dictionary) -> void:
	var skeleton: Skeleton3D = row.actor.skeleton
	var tf := {}
	for bone: String in BONES:
		if row.map.has(bone):
			tf[bone] = _effective_basis(skeleton, row.map[bone])
			row.history[bone].append(tf[bone].origin)
	var min_body_y := INF
	for bone: String in row.map:
		if bone not in ["Root", "BodyRoot"]:
			var point: Vector3 = _effective_basis(skeleton, row.map[bone]).origin
			min_body_y = minf(min_body_y, point.y)
	var scale_m: float = row.calibration.scale_m
	var hips: Vector3 = tf.Hips.origin
	var head: Vector3 = tf.Head.origin
	var chest_key := "Chest" if tf.has("Chest") else ("UpperChest" if tf.has("UpperChest") else "")
	var torso: Vector3 = tf[chest_key].origin if not chest_key.is_empty() else hips.lerp(head, 0.55)
	var hips_to_head := (head - hips).normalized()
	var torso_upright := absf(hips_to_head.y)
	var chest_tf: Transform3D = tf[chest_key] if not chest_key.is_empty() else tf.Head
	var facing: Vector3 = (chest_tf.basis * row.calibration.torso_forward_local).normalized()
	var front := torso + facing * scale_m * 0.087
	var back := torso - facing * scale_m * 0.093
	row.history.TorsoFront.append(front)
	row.history.TorsoBack.append(back)
	row.history.CharacterRoot.append(row.actor.character.global_position)
	row.torso_forwards.append(facing)
	var spine_lower := hips - Vector3.UP * scale_m * 0.105
	var torso_lower := front if front.y < back.y else back
	row.history.PelvicSeatProxy.append(spine_lower)
	row.history.TorsoSupportProxy.append(torso_lower)
	row.history.HeadCrownProxy.append(tf.Head * row.calibration.head_local)
	var soles: Array[Vector3] = []
	for side: String in SIDES:
		var sole := Vector3(0.0, INF, 0.0)
		for point: Array in row.calibration.sole[side]:
			var contact: Vector3 = tf[point[0]] * point[1]
			if contact.y < sole.y:
				sole = contact
		row.history[side + "Sole"].append(sole)
		soles.append(sole)
		var hand: Vector3 = tf[side + "Hand"].origin
		var palm := hand
		var normal := Vector3.ZERO
		if row.map.has(side + "MiddleProximal"):
			var knuckle := _effective_basis(skeleton, row.map[side + "MiddleProximal"]).origin
			palm = hand.lerp(knuckle, 0.63)
			if row.map.has(side + "IndexProximal") and row.map.has(side + "LittleProximal"):
				var index := _effective_basis(skeleton, row.map[side + "IndexProximal"]).origin
				var little := _effective_basis(skeleton, row.map[side + "LittleProximal"]).origin
				normal = (knuckle - hand).cross(index - little).normalized()
				if side == "Left":
					normal = -normal
		row.history[side + "Palm"].append(palm)
		row[side.to_lower() + "_palm_normals"].append(normal)
		min_body_y = minf(min_body_y, minf(sole.y, palm.y))
	if torso_upright < 0.72:
		min_body_y = minf(min_body_y, minf(spine_lower.y, minf(torso_lower.y, (tf.Head * row.calibration.head_local).y)))
	row.body_y.append(min_body_y)
	var low_sole := minf(soles[0].y, soles[1].y)
	row.sole_y.append(low_sole)
	row.hips_above_sole.append(hips.y - low_sole)
	row.hips_above_knees.append(hips.y - (tf.LeftLowerLeg.origin.y + tf.RightLowerLeg.origin.y) * 0.5)
	row.torso_upright.append(torso_upright)

func _summarize_role(row: Dictionary, duration: float, authored_prop: String) -> Dictionary:
	var bones := {}
	var points := {}
	for bone: String in row.history:
		if bone in BONES:
			bones[bone] = _point_stats(row.history[bone])
		else:
			points[bone] = _point_stats(row.history[bone])
	var low_sole := _scalar_stats(row.sole_y)
	var body := _scalar_stats(row.body_y)
	var hip_clearance := _scalar_stats(row.hips_above_sole)
	var hip_to_knees := _scalar_stats(row.hips_above_knees)
	var upright := _scalar_stats(row.torso_upright)
	var palm_observations := {}
	var supports: Array = []
	var walls: Array = []
	for side: String in SIDES:
		var orientation: Array = row[side.to_lower() + "_palm_normals"]
		var observation := _inspect_palm(row.role.id, side, row.history[side + "Palm"], orientation)
		palm_observations[side] = observation
		if observation.horizontal != null:
			supports.append(observation.horizontal)
		if observation.vertical != null:
			walls.append(observation.vertical)
	var wall_context := _has_wall_context(authored_prop)
	var torso_wall_candidates: Array = []
	for part: String in ["TorsoFront", "TorsoBack"]:
		var torso_plane: Variant = _stable_vertical_plane(row.role.id, part, row.history[part], row.torso_forwards)
		if torso_plane != null:
			torso_wall_candidates.append(torso_plane)
	var corroborated := _corroborate_walls(walls, torso_wall_candidates, wall_context)
	var torso_facing_y: Array = []
	for normal: Vector3 in row.torso_forwards:
		torso_facing_y.append(normal.y)
	var facing_stats := _scalar_stats(torso_facing_y)
	var orientation := "upright_or_leaning"
	if upright.median < 0.61:
		orientation = "supine" if facing_stats.median >= 0.48 else ("prone" if facing_stats.median <= -0.48 else "side_or_rolling")
	var knee_y := minf(bones.LeftLowerLeg.median_y, bones.RightLowerLeg.median_y)
	var knee_delta: float = knee_y - low_sole.median
	var knee_toward_ground: float = knee_y - body.median
	var pose := _pose_classification(row.calibration.scale_m, hip_clearance.median, hip_to_knees.median,
		upright.median, knee_delta, knee_toward_ground, points, body, low_sole, supports, corroborated, authored_prop)
	if pose.surface != null:
		pose.surface.slot = row.role.id
		supports.push_front(pose.surface)
	var ankles := _averaged_y(row.history.LeftFoot, row.history.RightFoot)
	var soles := _averaged_y(row.history.LeftSole, row.history.RightSole)
	return {
		"id": row.role.id, "profile": row.role.profile, "model": row.model, "motion": row.role.motion,
		"actor_path": "shared_humanoid_motion.gd" if row.role.get("shared", false) else "paired_motion_legacy_actor.gd",
		"presentation_offset": row.role.get("presentation_offset", [0.0, 0.0, 0.0]),
		"actor_rotation_deg": [0.0, 0.0, 0.0], "actor_scale": [1.0, 1.0, 1.0],
		"translation_policy": row.role.get("translation_policy", "legacy"), "clip_duration_s": row.actor.duration,
		"translation_scale": row.actor.translation_scale if row.role.get("shared", false) else 1.0,
		"samples": row.sole_y.size(), "sample_interval_s": duration / (row.sole_y.size() - 1),
		"bones": bones, "points": points, "missing_bones": BONES.filter(func(name): return bones[name] == null),
		"min_sole_y": low_sole.min, "lowest_sole_over_time": low_sole,
		"bilateral_ankle_y": _scalar_stats(ankles), "bilateral_sole_y": _scalar_stats(soles),
		"hips_above_lowest_sole_y": hip_clearance, "hips_above_mean_knees_y": hip_to_knees,
		"torso_uprightness": upright, "torso_forward_axis_y": facing_stats, "torso_orientation": orientation, "body_envelope_over_time": body, "min_body_y": body.min,
		"contact_category": pose.category, "classification_reason": pose.reason,
		"inferred_seat_y": pose.seat, "inferred_surfaces": supports,
		"inferred_wall_contact": corroborated, "hand_brace": palm_observations,
		"torso_vertical_candidates": torso_wall_candidates, "catalog_wall_context": wall_context,
		"parity_poses": row.parity_poses,
	}

func _inspect_palm(role: String, side: String, points: Array, normals: Array) -> Dictionary:
	var count := points.size()
	var horizontal_count := 0
	var vertical_count := 0
	for normal: Vector3 in normals:
		if absf(normal.y) >= 0.60:
			horizontal_count += 1
		elif normal.length_squared() > 0.5 and absf(normal.y) <= 0.36:
			vertical_count += 1
	var stats: Dictionary = _point_stats(points)
	var h_ratio := float(horizontal_count) / count
	var v_ratio := float(vertical_count) / count
	var horizontal: Variant = null
	if stats.y_range <= 0.085 and h_ratio >= 0.68 \
		and stats.x_range <= 0.28 and stats.z_range <= 0.28:
		horizontal = {"slot": role, "part": side + "Palm", "y": _r(stats.median_y - 0.012),
			"brace_y": stats.median_y, "brace_y_range": stats.y_range, "median_x": stats.median_x,
			"median_z": stats.median_z, "orientation_fraction": _r(h_ratio), "confidence": "candidate"}
	var vertical: Variant = _stable_vertical_plane(role, side + "Palm", points, normals)
	return {"palm": stats, "horizontal_fraction": _r(h_ratio), "vertical_fraction": _r(v_ratio),
		"brace_y": stats.median_y if horizontal != null or vertical != null else null,
		"brace_y_range": stats.y_range, "horizontal": horizontal, "vertical": vertical}

func _stable_vertical_plane(role: String, part: String, points: Array, normals: Array) -> Variant:
	var stable_count := 0
	var sum_normal := Vector3.ZERO
	for normal: Vector3 in normals:
		if normal.length_squared() > 0.5 and absf(normal.y) <= 0.36:
			stable_count += 1
			var flat := (normal * Vector3(1.0, 0.0, 1.0)).normalized()
			if flat.dot(sum_normal) < 0.0:
				flat = -flat
			sum_normal += flat
	var ratio := float(stable_count) / points.size()
	if ratio < 0.68 or sum_normal.length() < points.size() * 0.62:
		return null
	var normal := sum_normal.normalized()
	if normal.z < -0.001 or (absf(normal.z) <= 0.001 and normal.x < 0.0):
		normal = -normal
	var projections: Array = []
	for point: Vector3 in points:
		projections.append(point.dot(normal))
	var dispersion := _scalar_stats(projections)
	var stats: Dictionary = _point_stats(points)
	if dispersion.range > 0.075 or stats.median_y < 0.55 or maxf(stats.x_range, maxf(stats.z_range, stats.y_range)) > 0.55:
		return null
	return {"slot": role, "part": part, "normal_xz": [_r(normal.x), _r(normal.z)],
		"plane_offset": dispersion.median, "plane_range": dispersion.range, "normal_sign_ambiguous": true,
		"brace_y": stats.median_y, "brace_y_range": stats.y_range, "median_x": stats.median_x,
		"median_z": stats.median_z, "orientation_fraction": _r(ratio), "confidence": "candidate"}

func _has_wall_context(prop: String) -> bool:
	return prop.contains("墙") or prop.contains("护栏") or prop.contains("栏杆") or prop.contains("立柱")

func _corroborate_walls(palms: Array, torso: Array, wall_context: bool) -> Array:
	var supported: Array = []
	for palm: Dictionary in palms:
		var normal := Vector2(palm.normal_xz[0], palm.normal_xz[1])
		var center := Vector2(palm.median_x, palm.median_z)
		var witnesses := PackedStringArray()
		for other: Dictionary in palms + torso:
			if palm.part == other.part:
				continue
			var other_normal := Vector2(other.normal_xz[0], other.normal_xz[1])
			var other_center := Vector2(other.median_x, other.median_z)
			if absf(normal.dot(other_normal)) >= 0.93 and absf((other_center - center).dot(normal)) <= 0.095:
				witnesses.append(other.part)
		if wall_context or not witnesses.is_empty():
			var candidate := palm.duplicate()
			candidate.coplanar_parts = witnesses
			candidate.catalog_context = wall_context
			supported.append(candidate)
	if supported.is_empty() and wall_context:
		for plane: Dictionary in torso:
			var candidate := plane.duplicate()
			candidate.catalog_context = true
			candidate.confidence = "context_only_facing_side_ambiguous"
			supported.append(candidate)
	return supported

func _pose_classification(height: float, hip_sole: float, hip_knee: float, upright: float, knee_delta: float,
		knee_ground: float, points: Dictionary, body: Dictionary, soles: Dictionary, supports: Array, walls: Array, authored_prop: String) -> Dictionary:
	var result := {"category": "uncertain", "reason": "no stable geometric pattern", "seat": null, "surface": null}
	var seat_y: float = points.PelvicSeatProxy.median_y
	var torso_y: float = points.TorsoSupportProxy.median_y
	if authored_prop.contains("无道具") and body.median > 0.25:
		result.category = "mixed_multi_height"
		result.reason = "elevated body geometry and authored no-prop context"
	elif upright <= 0.57 and absf(seat_y - torso_y) <= 0.20:
		var support_y := minf(seat_y, torso_y)
		var category := "floor_lying" if support_y <= 0.20 else "table_or_bed_elevated"
		result.category = category
		result.reason = "near-horizontal torso with pelvis and ribcage at a comparable height"
		result.surface = {"y": _r(support_y), "part": "pelvis+torso", "confidence": "proxy",
			"pelvis_y": seat_y, "torso_y": torso_y, "y_range": _r(maxf(points.PelvicSeatProxy.y_range, points.TorsoSupportProxy.y_range))}
	elif knee_ground <= 0.14 and knee_delta <= 0.17 and hip_sole < height * 0.68:
		var estimate: float = body.median + knee_ground
		if estimate > 0.20 and body.median > 0.18:
			result.category = "table_or_bed_elevated"
			result.reason = "knees close to the lowest body plane at an elevated absolute Y"
			result.surface = {"y": _r(estimate - height * 0.047), "part": "knees", "confidence": "proxy"}
		else:
			result.category = "floor_kneeling"
			result.reason = "knees lie near the lowest body or foot plane"
	elif seat_y >= 0.16 and points.PelvicSeatProxy.y_range <= 0.18 and hip_sole <= height * 0.75 \
		and hip_knee <= height * 0.30 and hip_knee >= -height * 0.24 and upright > 0.54 and soles.median <= seat_y + 0.05:
		result.category = "chair_or_sofa_seat"
		result.reason = "stable low pelvis with knees close in height and torso raised"
		result.seat = seat_y
	elif body.median > 0.25:
		result.category = "mixed_multi_height"
		result.reason = "all sampled supports substantially above authored ground; carrier or prop unresolved"
	elif not walls.is_empty() and (_has_wall_context(authored_prop) or not supports.any(func(item): return item.y > 0.16)):
		result.category = "wall_brace"
		result.reason = "stable palm against a candidate vertical plane"
	elif supports.any(func(item): return item.y > 0.16):
		result.category = "hand_brace_surface"
		result.reason = "stable palm with near-horizontal orientation"
	elif hip_sole >= height * 0.70 or (soles.median <= 0.15 and upright > 0.63 and hip_sole > height * 0.32):
		result.category = "floor_standing"
		result.reason = "foot support with raised pelvis or torso"
	return result

func _pack_category(slots: Array, categories: Array, authored_prop: String) -> String:
	if authored_prop.contains("露天圆池") or authored_prop.contains("复活 SPA 池"):
		return "pool_or_water_edge"
	if categories.size() == 1:
		return categories[0]
	if "mixed_multi_height" in categories:
		return "mixed_multi_height"
	if _has_wall_context(authored_prop) and slots.any(func(slot): return not slot.inferred_wall_contact.is_empty()):
		return "wall_brace"
	if ("floor_lying" in categories or "floor_kneeling" in categories) \
		and ("table_or_bed_elevated" in categories or "chair_or_sofa_seat" in categories):
		return "mixed_multi_height"
	for category in ["table_or_bed_elevated", "chair_or_sofa_seat", "wall_brace", "hand_brace_surface", "floor_lying", "floor_kneeling", "floor_standing"]:
		if category in categories:
			return category
	return slots[0].contact_category if not slots.is_empty() else "uncertain"

func _averaged_y(a: Array, b: Array) -> Array:
	var values := []
	for i in a.size():
		values.append((a[i].y + b[i].y) * 0.5)
	return values

func _point_stats(points: Array) -> Variant:
	if points.is_empty():
		return null
	var xs := []
	var ys := []
	var zs := []
	for point: Vector3 in points:
		xs.append(point.x)
		ys.append(point.y)
		zs.append(point.z)
	var x := _scalar_stats(xs)
	var y := _scalar_stats(ys)
	var z := _scalar_stats(zs)
	return {"min_y": y.min, "median_y": y.median, "max_y": y.max, "y_range": y.range,
		"min_x": x.min, "median_x": x.median, "max_x": x.max, "x_range": x.range,
		"min_z": z.min, "median_z": z.median, "max_z": z.max, "z_range": z.range,
		"median": [x.median, y.median, z.median]}

func _scalar_stats(values: Array) -> Dictionary:
	var ordered := values.duplicate()
	ordered.sort()
	var center := ordered.size() >> 1
	var median: float = ordered[center] if ordered.size() % 2 else (ordered[center - 1] + ordered[center]) * 0.5
	return {"min": _r(ordered[0]), "median": _r(median), "max": _r(ordered[-1]), "range": _r(ordered[-1] - ordered[0])}

func _r(value: float) -> float:
	return snappedf(value, 0.00001)

func _xyz(vec: Vector3) -> Array:
	return [_r(vec.x), _r(vec.y), _r(vec.z)]

func _v(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])



func _audit_furniture() -> Dictionary:
	var island := load(ISLAND).instantiate() as Node3D
	var structure := island.get_node("Landscape/Structures")
	var pavilion := structure.get_node("Pavilion")
	var lounge := structure.get_node("PublicLounge/Joinery")
	var dining := structure.get_node("PanoramicDining/Joinery")
	var suites := structure.get_node("GuestSuites/Furnishings")
	var deck := _find_mesh(pavilion, "02_TeakDeck")
	var spa_deck := _find_mesh(pavilion, "02_TeakDeck_B1_Spa")
	var l1 := _band_level(deck, Vector2(3.95, 4.05))
	var l2 := _band_level(deck, Vector2(7.75, 7.85))
	var b1 := _band_level(spa_deck, Vector2(0.47, 0.53))
	var stage_mesh := _find_mesh(pavilion, "L2_East_Grandstand_Wood")
	var stage_y := _band_level(stage_mesh, Vector2(8.22, 8.27))
	var floors := {
		"L1": _floor_record(deck, l1),
		"L2": _floor_record(deck, l2),
		"B1_SPA": _floor_record(spa_deck, b1),
		"L2_SOFA_PLATFORM": _floor_record(stage_mesh, stage_y),
	}
	var output: Array = []
	var sofa := _find_mesh(lounge, "Sofa_Atrium")
	_probe_surface(output, "l1_lounge_sofa_seat", "L1 大厅长沙发坐面", "seat", "L1", l1, sofa,
		Vector2(4.45, 4.58), Rect2(63.48, 56.72, 5.45, 0.30))
	_add_top(output, "l1_lounge_sofa_back", "L1 大厅长沙发靠背", "back", "L1", l1, sofa,
		Vector2(4.80, 4.87), ["Lounge_IvoryLinen"])
	_add_top(output, "l1_lounge_bar", "L1 大厅吧台石面", "horizontal", "L1", l1, _find_mesh(lounge, "Bar_Teak_and_Stone"),
		Vector2(5.03, 5.13), ["Lounge_IvoryStone"])
	_add_top(output, "l1_dining_table", "L1 全海景餐桌石面", "horizontal", "L1", l1, _find_mesh(dining, "Dining_Arc_Table_Honed_Stone"),
		Vector2(4.76, 4.81))
	var dining_chairs: Array = []
	for mesh: MeshInstance3D in dining.find_children("Dining_Chair*Game_Surface", "MeshInstance3D", true, false):
		dining_chairs.append(mesh)
	dining_chairs.sort_custom(func(a, b): return str(a.name) < str(b.name))
	if dining_chairs.size() != 12:
		_fail("Expected 12 visible dining chairs, got %d" % dining_chairs.size())
	for i in dining_chairs.size():
		var chair: MeshInstance3D = dining_chairs[i]
		var chair_center := (_xform(chair) * chair.get_aabb()).get_center()
		_probe_surface(output, "l1_dining_chair_%02d" % (i + 1), "L1 餐厅椅 %02d 坐面" % (i + 1), "seat", "L1", l1,
			chair, Vector2(4.43, 4.57), Rect2(chair_center.x - 0.11, chair_center.z - 0.11, 0.22, 0.22))
	var east_sofa := _find_mesh(pavilion, "L2_East_Sofa_Cushion")
	_probe_surface(output, "l2_terrace_sofa_seat", "L2 观战沙发坐垫", "seat", "L2_SOFA_PLATFORM", stage_y, east_sofa,
		Vector2(8.59, 8.71), Rect2(75.02, 66.11, 0.36, 2.13))
	_add_top(output, "l2_terrace_sofa_back", "L2 观战沙发靠背", "back", "L2_SOFA_PLATFORM", stage_y, east_sofa,
		Vector2(8.95, 9.05))
	_add_top(output, "l2_terrace_bar", "L2 海景吧台木台面", "horizontal", "L2", l2, _find_mesh(pavilion, "L2_East_SeaBar_Wood"),
		Vector2(8.80, 8.85))
	var desk_names := ["Window_Writing_Console", "Folded_Timber_Writing_Desk", "Oval_Dressing_Table", "Blush_Vanity"]
	var sofa_names := ["Cloud_Chaise", "Caned_Conversation_Sofa", "Sage_Loveseat", "Shell_Daybed"]
	for i in range(1, 5):
		var key := "L2_Guest_%02d_" % i
		var label := "L2 共享套房 %02d" % i
		var bed := _find_mesh(suites, key + "Duvet_and_Bolstered_Bed")
		var bed_center := (_xform(bed) * bed.get_aabb()).get_center()
		_probe_surface(output, "l2_suite_%02d_bed" % i, label + " 床面", "bed", "L2", l2, bed,
			Vector2(8.23, 8.37), Rect2(bed_center.x - 0.31, bed_center.z - 0.31, 0.62, 0.62))
		_add_collision_top(output, "l2_suite_%02d_bed_collision" % i, label + " 床碰撞代理上缘", "collision_proxy", l2, suites, key + "Bed_Collision")
		var desk := _find_mesh(suites, key + desk_names[i - 1])
		_add_top(output, "l2_suite_%02d_desk" % i, label + " 书桌桌面", "horizontal", "L2", l2,
			desk, Vector2(8.54, 8.69), ["Guest_%02d_Honed_Stone" % i])
		var suite_sofa := _find_mesh(suites, key + sofa_names[i - 1])
		_add_top(output, "l2_suite_%02d_sofa_seat" % i, label + " 沙发座垫", "seat", "L2", l2,
			suite_sofa, Vector2(8.24, 8.44), ["Guest_Oat_Linen"])
		_add_top(output, "l2_suite_%02d_sofa_back" % i, label + " 沙发靠背", "back", "L2", l2,
			suite_sofa, Vector2(8.49, 8.63), ["Guest_Thread_Linen", "Guest_%02d_Accent_Linen" % i])
		var stool_proxy := _add_collision_top(output, "l2_suite_%02d_stool_collision" % i, label + " 书桌凳坐面代理", "seat_proxy", l2, suites, key + "Desk_Stool_Collision")
		if not stool_proxy.is_empty():
			var bounds: Array = stool_proxy.region_bounds_xz
			var center := Vector2((float(bounds[0]) + float(bounds[2])) * 0.5, (float(bounds[1]) + float(bounds[3])) * 0.5)
			_probe_surface(output, "l2_suite_%02d_stool" % i, label + " 书桌凳坐垫", "seat", "L2", l2, desk,
				Vector2(8.23, 8.28), Rect2(center - Vector2(0.085, 0.085), Vector2(0.17, 0.17)))
	var frames := _find_mesh(pavilion, "13_GlassRailingFrames")
	_add_top(output, "l1_glass_handrail", "L1 海景玻璃栏杆扶手", "rail", "L1", l1, frames, Vector2(5.09, 5.20))
	_add_top(output, "l2_glass_handrail", "L2 海景玻璃栏杆扶手", "rail", "L2", l2, frames, Vector2(8.95, 9.10))
	_add_top(output, "l1_stone_guardrail", "L1 实体护栏上缘", "rail", "L1", l1,
		_find_mesh(pavilion, "09_Guardrails"), Vector2(4.91, 5.24))
	_add_top(output, "l1_west_bridge_handrail", "L1 西桥回转扶手", "rail", "L1", l1,
		_find_mesh(pavilion, "13_GlassRailingFrames_WestBridgeReturns"), Vector2(4.90, 5.30))
	var basin := _find_mesh(pavilion, "B1_Spa_Basin_And_Submerged_Seat")
	var spa_water := _find_mesh(pavilion, "B1_Spa_WaterSurface")
	var spa_center := (_xform(spa_water) * spa_water.get_aabb()).get_center()
	_probe_surface(output, "b1_spa_basin_floor", "B1 SPA 池底行走面", "pool_floor", "B1_SPA", b1, basin,
		Vector2(-0.42, -0.25), Rect2(spa_center.x - 0.7, spa_center.z - 0.7, 1.4, 1.4))
	_add_top(output, "b1_spa_water", "B1 SPA 标称水面", "water", "B1_SPA", b1, spa_water, Vector2(-0.04, 0.05))
	_add_top(output, "b1_spa_edge", "B1 SPA 石质池沿", "pool_edge", "B1_SPA", b1, basin,
		Vector2(0.46, 0.51), ["B1 | Ivory cut stone"])
	var shower := _find_mesh(pavilion, "B1_Spa_Shower_And_Pinlights")
	var shower_center := (_xform(shower) * shower.get_aabb()).get_center()
	_probe_surface(output, "b1_shower_floor", "B1 SPA 淋浴区木地面", "floor", "B1_SPA", b1, spa_deck,
		Vector2(0.46, 0.53), Rect2(shower_center.x - 0.5, shower_center.z - 0.5, 1.0, 1.0))
	_add_top(output, "b1_shower_fixture", "B1 SPA 淋浴件及顶灯上缘", "fixture", "B1_SPA", b1, shower, Vector2(2.44, 2.62))
	var pods := _find_mesh(pavilion, "03_Glass_Pods")
	var pool := _find_mesh(pavilion, "L2_East_Pool_Shell")
	var pool_center := (_xform(pool) * pool.get_aabb()).get_center()
	_probe_surface(output, "l2_pool_floor", "L2 露天圆池池底", "pool_floor", "L2", l2, pool,
		Vector2(7.83, 8.04), Rect2(pool_center.x - 0.4, pool_center.z - 0.4, 0.8, 0.8))
	_add_top(output, "l2_pool_water", "L2 露天圆池标称水面", "water", "L2", l2,
		_find_mesh(pavilion, "L2_East_Pool_Water"), Vector2(8.17, 8.21))
	_add_top(output, "l2_pool_edge", "L2 露天圆池池沿", "pool_edge", "L2", l2, pool, Vector2(8.23, 8.28))
	var glass := _find_mesh(pavilion, "03_Glass_Curtain")
	var walls := _find_mesh(pavilion, "11_Partitions")
	var rails := _find_mesh(pavilion, "03_Glass_Railing")
	var vertical := [
		_vertical_planes("L1 海景落地窗", "L1", l1, glass, Vector2(l1, 7.4)),
		_vertical_planes("L2 海景落地窗", "L2", l2, glass, Vector2(l2, 11.25)),
		_vertical_planes("L1 室内墙 / 隔断", "L1", l1, walls, Vector2(l1, 7.4)),
		_vertical_planes("L2 室内墙 / 隔断", "L2", l2, walls, Vector2(l2, 11.25)),
		_vertical_planes("L1 海景栏杆玻璃", "L1", l1, rails, Vector2(l1, 5.22)),
		_vertical_planes("L2 海景栏杆玻璃", "L2", l2, rails, Vector2(l2, 9.08)),
		_vertical_planes("B1 淋浴弧形玻璃", "B1_SPA", b1, pods, Vector2(b1, 2.75)),
	]
	var span := _xform(pool) * pool.get_aabb()
	var spa_span := _xform(spa_water) * spa_water.get_aabb()
	island.free()
	_mesh_cache.clear()
	return {"floors": floors, "surfaces": output, "vertical_planes": vertical,
		"l2_pool_center_xz": [_r(pool_center.x), _r(pool_center.z)], "l2_pool_outer_diameter_m": _r(span.size.x),
		"b1_water_aabb_xz": [_r(spa_span.position.x), _r(spa_span.position.z), _r(spa_span.size.x), _r(spa_span.size.z)]}

func _find_mesh(parent: Node, name: String) -> MeshInstance3D:
	var found := parent.find_child(name, true, false) as MeshInstance3D
	if found == null:
		_fail("Missing expected island mesh: " + name)
	return found

func _xform(node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var current := node
	while current != null:
		xf = current.transform * xf
		if current.top_level:
			break
		current = current.get_parent() as Node3D
	return xf

func _source(node: Node) -> String:
	var parts := PackedStringArray()
	var current := node
	while current != null:
		parts.insert(0, str(current.name))
		current = current.get_parent()
	return "/".join(parts)

func _surface_triangles(node: MeshInstance3D) -> Array:
	var id := node.get_instance_id()
	if _mesh_cache.has(id):
		return _mesh_cache[id]
	var xf := _xform(node)
	var output: Array = []
	for i in node.mesh.get_surface_count():
		var arrays := node.mesh.surface_get_arrays(i)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var material := node.mesh.surface_get_material(i)
		var material_name := str(material.resource_name) if material else ""
		for j in range(0, (vertices.size() if indices.is_empty() else indices.size()) - 2, 3):
			var a := xf * vertices[j if indices.is_empty() else indices[j]]
			var b := xf * vertices[j + 1 if indices.is_empty() else indices[j + 1]]
			var c := xf * vertices[j + 2 if indices.is_empty() else indices[j + 2]]
			var normal := (b - a).cross(c - a)
			if normal.length_squared() > 0.000000000001:
				output.append([a, b, c, normal, material_name])
	_mesh_cache[id] = output
	return output

func _floor_record(mesh: MeshInstance3D, y: float) -> Dictionary:
	return {"world_y": _r(y), "source": _source(mesh), "method": "dominant horizontal triangle area in local floor band"}

func _band_level(mesh: MeshInstance3D, band: Vector2) -> float:
	if mesh == null:
		return 0.0
	var bins := {}
	for triangle: Array in _surface_triangles(mesh):
		var normal: Vector3 = triangle[3]
		var center: Vector3 = (triangle[0] + triangle[1] + triangle[2]) / 3.0
		if absf(normal.y) < 0.97 * normal.length() or center.y < band.x or center.y > band.y:
			continue
		var key := roundi(center.y * 1000.0)
		bins[key] = bins.get(key, 0.0) + absf(normal.y) * 0.5
	if bins.is_empty():
		_fail("No floor found: " + str(mesh.name))
		return 0.0
	var keys := bins.keys()
	keys.sort_custom(func(a, b): return bins[a] > bins[b])
	return float(keys[0]) / 1000.0

func _probe_surface(out: Array, id: String, label: String, kind: String, floor: String, floor_y: float,
		mesh: MeshInstance3D, band: Vector2, rect: Rect2) -> void:
	if mesh == null:
		return
	var hits: Array = []
	var points: Array = []
	for iz in 9:
		for ix in 9:
			var xz := rect.position + Vector2(ix + 0.5, iz + 0.5) / 9.0 * rect.size
			var high := -INF
			for triangle: Array in _surface_triangles(mesh):
				var normal: Vector3 = triangle[3]
				if absf(normal.y) < 0.80 * normal.length():
					continue
				var a: Vector3 = triangle[0]
				var b: Vector3 = triangle[1]
				var c: Vector3 = triangle[2]
				var v0 := Vector2(b.x - a.x, b.z - a.z)
				var v1 := Vector2(c.x - a.x, c.z - a.z)
				var p := xz - Vector2(a.x, a.z)
				var u := p.cross(v1) / v0.cross(v1)
				var v := v0.cross(p) / v0.cross(v1)
				if u < -0.0001 or v < -0.0001 or u + v > 1.0001:
					continue
				var y := a.y + u * (b.y - a.y) + v * (c.y - a.y)
				if y >= band.x and y <= band.y:
					high = maxf(high, y)
			if is_finite(high):
				hits.append(high)
				points.append(Vector3(xz.x, high, xz.y))
	if hits.is_empty():
		_fail("No surface intersections for " + id)
		return
	var stats := _scalar_stats(hits)
	out.append(_surface_row(id, label, kind, floor, floor_y, mesh, stats.median, points,
		"median of topmost triangle hits on a 9 by 9 grid in the target region",
		{"samples_hit": hits.size(), "samples_total": 81, "probe_xz_rect": [_r(rect.position.x), _r(rect.position.y), _r(rect.size.x), _r(rect.size.y)], "y_stats": stats}))

func _add_top(out: Array, id: String, label: String, kind: String, floor: String, floor_y: float,
		mesh: MeshInstance3D, band: Vector2, materials: Array = []) -> void:
	if mesh == null:
		return
	var points: Array = []
	for triangle: Array in _surface_triangles(mesh):
		if not materials.is_empty() and triangle[4] not in materials:
			continue
		for j in 3:
			if triangle[j].y >= band.x and triangle[j].y <= band.y:
				points.append(triangle[j])
	if points.is_empty():
		_fail("No target mesh vertices for " + id)
		return
	var top := -INF
	for point: Vector3 in points:
		top = maxf(top, point.y)
	out.append(_surface_row(id, label, kind, floor, floor_y, mesh, top, points,
		"maximum vertex Y of the selected surface band", {"materials": materials, "band_y": [_r(band.x), _r(band.y)]}))

func _surface_row(id: String, label: String, kind: String, floor: String, floor_y: float,
		source: Node, y: float, points: Array, method: String, detail: Dictionary) -> Dictionary:
	var stats: Dictionary = _point_stats(points)
	return {"id": id, "label": label, "type": kind, "floor": floor, "floor_world_y": _r(floor_y),
		"world_y": _r(y), "height_above_floor_m": _r(y - floor_y), "source": _source(source), "method": method,
		"region_center_xz": [stats.median_x, stats.median_z],
		"region_bounds_xz": [stats.min_x, stats.min_z, stats.max_x, stats.max_z], "detail": detail}

func _add_collision_top(out: Array, id: String, label: String, kind: String, floor_y: float,
		parent: Node, name: String) -> Dictionary:
	var body := parent.find_child(name, true, false)
	if body == null:
		_fail("Missing collision: " + name)
		return {}
	var points: Array = []
	for node: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
		var shape := node.shape as ConvexPolygonShape3D
		if shape != null:
			var xf := _xform(node)
			for point in shape.points:
				points.append(xf * point)
	if points.is_empty():
		_fail("No convex vertices at " + name)
		return {}
	var stats: Dictionary = _point_stats(points)
	var row := _surface_row(id, label, kind, "L2", floor_y, body, stats.max_y, points,
		"maximum transformed Y of the imported convex collision proxy", {"y_bounds": [stats.min_y, stats.max_y]})
	out.append(row)
	return row

func _clip_height(vertices: Array, height: float, keep_above: bool) -> Array:
	var output: Array = []
	var previous: Vector3 = vertices[-1]
	for current: Vector3 in vertices:
		var inside := current.y >= height if keep_above else current.y <= height
		var previous_inside := previous.y >= height if keep_above else previous.y <= height
		if inside != previous_inside:
			output.append(previous.lerp(current, (height - previous.y) / (current.y - previous.y)))
		if inside:
			output.append(current)
		previous = current
	return output

func _vertical_planes(label: String, floor: String, floor_y: float, mesh: MeshInstance3D, band: Vector2) -> Dictionary:
	if mesh == null:
		return {}
	var groups := {}
	var all_points: Array = []
	for triangle: Array in _surface_triangles(mesh):
		var n: Vector3 = triangle[3].normalized()
		if absf(n.y) > 0.10:
			continue
		var corners := _clip_height(triangle.slice(0, 3), band.x, true)
		if corners.size() < 3:
			continue
		corners = _clip_height(corners, band.y, false)
		if corners.size() < 3:
			continue
		var flat := Vector3(n.x, 0, n.z).normalized()
		if flat.z < -0.0001 or (absf(flat.z) <= 0.0001 and flat.x < 0.0):
			flat = -flat
		var center := Vector3.ZERO
		for point: Vector3 in corners:
			center += point
		center /= corners.size()
		var index := Vector2i(roundi(rad_to_deg(atan2(flat.x, flat.z)) / 2.0), roundi(flat.dot(center) * 25.0))
		if not groups.has(index):
			groups[index] = {"area": 0.0, "points": [], "normal": Vector3.ZERO, "anchor": Vector3.ZERO}
		var group: Dictionary = groups[index]
		var area := 0.0
		for i in range(1, corners.size() - 1):
			area += (corners[i] - corners[0]).cross(corners[i + 1] - corners[0]).length() * 0.5
		group.area += area
		group.normal += flat * area
		group.anchor += center * area
		group.points.append_array(corners)
		all_points.append_array(corners)
	var ordered := groups.values()
	ordered.sort_custom(func(a, b): return a.area > b.area)
	var patches: Array = []
	for group: Dictionary in ordered:
		if group.area < 0.07:
			break
		var stats: Dictionary = _point_stats(group.points)
		var normal: Vector3 = group.normal.normalized()
		var center: Vector3 = group.anchor / group.area
		patches.append({"normal_xz": [_r(normal.x), _r(normal.z)], "plane_offset": _r(normal.dot(center)),
			"anchor_xyz": _xyz(center), "area_m2": _r(group.area),
			"world_min_xyz": [stats.min_x, stats.min_y, stats.min_z], "world_max_xyz": [stats.max_x, stats.max_y, stats.max_z]})
	if patches.is_empty():
		_fail("No vertical geometry for " + label)
	return {"label": label, "floor": floor, "floor_world_y": _r(floor_y), "source": _source(mesh),
		"all_vertices": _point_stats(all_points), "patches": patches}



func _markdown(data: Dictionary) -> String:
	var lines := PackedStringArray([
		"# 主库 H 互动动作与四叶草海岛家具几何审计",
		"",
		"Godot %s 无头实测。主库 %d 套、%d 个角色槽位，每槽位至少 %d 个等距时间点，长片段采样间隔不超过 1/15 秒，共 %d 个槽位样本。单位为米，Y 向上。" % [
			data.engine, data.counts.motions, data.counts.slots, MIN_SAMPLES, data.counts.slot_samples],
		"",
		"## 实机管线与测量边界",
		"",
		"- 入口为审阅场景及其驱动脚本。按目录 entry 的角色顺序、原配 VRM、原动作资源和槽位 presentation_offset 复现。当前实际资源使用 .res Animation，全部经 shared_humanoid_motion.gd 的 shared_world 路径播放。保留 VRM 导入变换和原始骨长，骨盆平移倍率为 1，审阅器外层角色旋转和缩放保留单位变换。",
		"- 所有槽位从 0 秒采样至目录时长，包含两端。采样器按资源实际时长截断。世界坐标以审阅器共享舞台为基准，保持贴地校正关闭，材质、发丝衣摆弹簧和角色间碰撞不参与人体主骨几何统计。",
		"- 脚底从各原配 VRM 的静态鞋部网格提取低位包络，以 Foot 或 Toes 局部坐标随骨驱动。鞋底最低点取两鞋包络的最低值。双脚高度取每帧两脚高度的算术均值后统计中位。此方法近似鞋底。衣服与配饰的逐顶点蒙皮未参与本次采样。",
		"- 骨盆取两大腿共同祖先，和播放器一致。VRM 中名称恰为 Hips 的关节另记为 HipsNamed。坐面估算为 Hips 中位 Y 减去该模型静止骨盆至网格底高度的 10.5%。卧姿承托面由骨盆和胸廓下缘代理推算，手掌中心取腕至中指掌指关节的 63%，水平面额外扣除 0.012 m 掌厚。坐面、卧面和掌面结果为几何候选，未求接触力或软垫形变。",
		"- 水平手撑要求掌面方向与水平面接近、Y 波动 ≤0.085 m。竖直面检查法向位移范围 ≤0.075 m，法向以 XZ 表示且正负待定。竖直支撑候选需要双掌或胸背共面证据，或目录墙面情境说明。倚靠他人可能产生相似几何，水域用途取自目录。",
		"- 最低人体代理包含主骨和指骨坐标、鞋底包络及躯干接近水平时的骨盆、胸背、头部代理。整组根偏移等于其最低值取反，只表示几何移至 Y=0 所需位移。落座、抬高面、池底、多高度编排须使用各自支撑面。异常阈值为 ±%.2f m。" % GROUND_TOLERANCE,
		"",
	])
	for check: Dictionary in data.sampling.playback_parity:
		lines.append("- 实机审阅场景对照 %s（%d 槽位、3 个时间点）主骨最大坐标差 %.6f m。" % [
			check.entry, check.slot_count, check.max_bone_discrepancy_m])
	lines.append_array(PackedStringArray([
		"", "## 参考 VRM 默认站姿",
		"",
		"帽饰等计入外观身高。解剖头顶取头部权重较高的皮肤网格顶点，可能受脸部网格封口高度影响。缺少可识别网格时标为估计。模型使用导入静止姿态。",
		"",
		"| 参考 VRM | 外观身高 | 外观头顶 Y | 解剖头顶 Y / 身高 | Head Y | 胸 / 上胸 Y | 骨盆 / 名为 Hips 的骨 Y | 左 / 右膝 Y | 左 / 右脚踝 Y | 左 / 右脚底 Y |",
		"| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
	]))
	for profile in ["furina", "lumine"]:
		var item: Dictionary = data.reference_vrms[profile]
		var bones: Dictionary = item.rest_bones
		lines.append("| %s | %.3f | %.3f | %.3f / %.3f | %s | %s / %s | %s / %s | %s / %s | %s / %s | %.3f / %.3f |" % [
			profile, item.rest_visual_height_m, item.rest_visual_crown_y, item.rest_anatomical_crown_proxy_y,
			item.rest_anatomical_height_proxy_m, _rest_y(bones.Head), _rest_y(bones.Chest), _rest_y(bones.UpperChest),
			_rest_y(bones.Hips), _rest_y(bones.HipsNamed), _rest_y(bones.LeftLowerLeg), _rest_y(bones.RightLowerLeg),
			_rest_y(bones.LeftFoot), _rest_y(bones.RightFoot), item.rest_soles.Left, item.rest_soles.Right])
	lines.append_array(PackedStringArray(["", "## 四叶草海岛别墅实测", "",
		"从 clover_island.tscn 实例化并递归读取场景网格和凸形代理。静态三角形经完整父级变换进入世界空间。按实际使用的座位、床铺和池底区域探测。桌沿、扶手等测指定轮廓上缘。水面为静态标高。坐垫和床铺的渲染面与游戏碰撞代理分别保留。", ""]))
	for floor: String in data.furniture.floors:
		var row: Dictionary = data.furniture.floors[floor]
		lines.append("- %s 地面世界 Y = %.3f m，来自 %s。" % [floor, row.world_y, row.source.get_file()])
	lines.append_array(PackedStringArray(["",
		"| 家具 / 设施 | 地面 | 世界 Y | 相对高度 | 采区代表 X, Z | 几何来源 |",
		"| --- | --- | ---: | ---: | --- | --- |"]))
	for item: Dictionary in data.furniture.surfaces:
		lines.append("| %s | %s | %.3f | %+.3f | %.3f, %.3f | %s |" % [item.label, item.floor, item.world_y,
			item.height_above_floor_m, item.region_center_xz[0], item.region_center_xz[1], item.source.get_file()])
	lines.append_array(PackedStringArray(["",
		"B1 静态水深 %.3f m，L2 圆池静态水深 %.3f m、外径 %.3f m。水面到池沿分别为 %.3f m 与 %.3f m。" % [
			_floor_gap(data.furniture.surfaces, "b1_spa_water", "b1_spa_basin_floor"),
			_floor_gap(data.furniture.surfaces, "l2_pool_water", "l2_pool_floor"),
			data.furniture.l2_pool_outer_diameter_m,
			_floor_gap(data.furniture.surfaces, "b1_spa_edge", "b1_spa_water"),
			_floor_gap(data.furniture.surfaces, "l2_pool_edge", "l2_pool_water")],
		"",
		"L2 套房 01 中央床铺与碰撞上缘实测差 %.3f m。书桌凳表中保留渲染坐垫与凸形代理坐面。L2 观战沙发以台阶木平台为脚下地平，换算到 L2 大面需再加 %.3f m。" % [
			_floor_gap(data.furniture.surfaces, "l2_suite_01_bed_collision", "l2_suite_01_bed"),
			data.furniture.floors.L2_SOFA_PLATFORM.world_y - data.furniture.floors.L2.world_y],
		"",
		"### 墙面、玻璃与栏杆位置",
		"",
		"下表给出每组世界 XZ 覆盖区间及面积最大的代表面片。L1 与 L2 面片分别裁在世界 Y 4.000 ~ 7.400 m 和 7.800 ~ 11.250 m 的交互层段。弧形窗和栏杆有多个法向，完整面片中心、法向、平面偏移与范围见 JSON。用代表面片的局部切平面定锚，选择面朝可站立一侧的法向。",
		"",
		"| 设施 | X 范围 | Z 范围 | 相对地面 Y 范围 | 代表 X, Z | 代表法向 X, Z | 面片数 |",
		"| --- | --- | --- | --- | --- | --- | ---: |"]))
	for item: Dictionary in data.furniture.vertical_planes:
		var bounds: Dictionary = item.all_vertices
		var patch: Dictionary = item.patches[0]
		lines.append("| %s | %.3f ~ %.3f | %.3f ~ %.3f | %.3f ~ %.3f | %.3f, %.3f | %.3f, %.3f | %d |" % [
			item.label, bounds.min_x, bounds.max_x, bounds.min_z, bounds.max_z,
			bounds.min_y - item.floor_world_y, bounds.max_y - item.floor_world_y,
			patch.anchor_xyz[0], patch.anchor_xyz[2], patch.normal_xz[0], patch.normal_xz[1], item.patches.size()])
	lines.append_array(PackedStringArray(["", "## 全部动作按接触类型分组", "",
		"每行是一个槽位。脚底列为鞋底最低点 / 双脚中位。骨盆列为绝对 Y 范围 / 相对最低鞋底的中位高差。双手列为腕骨中位 Y 与全程 Y 波动。脚趾、膝、胸、头、双手、胸背代理及其它接触代理的完整三轴统计在 JSON。原配模型未分出 UpperChest 时保留空值，以 Chest 表示胸位。仰卧、俯卧与侧卧判别记录在 torso_orientation。",
		""]))
	for category: String in CATEGORY_LABELS:
		var matching: Array = data.motions.filter(func(entry): return entry.contact_category == category)
		if matching.is_empty():
			continue
		lines.append("### %s（%d 套）" % [CATEGORY_LABELS[category], matching.size()])
		lines.append_array(PackedStringArray(["",
			"| 动作 ID | 槽位 / VRM | 秒 | 脚底最低 / 双脚中位 | 膝最低中位 | Hips 最低 ~ 最高 / 离脚底 | 胸 / 头中位 | 左腕 Y / 波动 | 右腕 Y / 波动 | 槽位支撑估计 | 整组最低 / 贴零修正 |",
			"| --- | --- | ---: | --- | ---: | --- | --- | --- | --- | --- | --- |"]))
		for motion: Dictionary in matching:
			for slot: Dictionary in motion.slots:
				var bones: Dictionary = slot.bones
				lines.append("| %s | %s / %s | %.2f | %.3f / %.3f | %.3f | %.3f ~ %.3f / %.3f | %s / %s | %.3f / %.3f | %.3f / %.3f | %s | %.3f / %+.3f |" % [
					motion.id, slot.id, slot.profile, motion.duration_s, slot.min_sole_y, slot.bilateral_sole_y.median,
					minf(bones.LeftLowerLeg.median_y, bones.RightLowerLeg.median_y), bones.Hips.min_y, bones.Hips.max_y,
					slot.hips_above_lowest_sole_y.median, _mid_y(bones.Chest), _mid_y(bones.Head), bones.LeftHand.median_y,
					bones.LeftHand.y_range, bones.RightHand.median_y, bones.RightHand.y_range, _contact_detail(slot),
					motion.min_body_y, motion.root_y_offset_needed])
		lines.append("")
	var anomalies: Array = data.motions.filter(func(entry): return entry.ground_anomaly != "within_tolerance")
	anomalies.sort_custom(func(a, b): return absf(a.min_body_y) > absf(b.min_body_y))
	lines.append_array(PackedStringArray(["## 优先核对的动作与锚点", ""]))
	if not anomalies.is_empty():
		lines.append("有 %d 套动作的整组最低点超出 ±%.2f m。先看下列偏差较大的条目。JSON 列出全部异常及其绝对 Y。" % [anomalies.size(), GROUND_TOLERANCE])
		lines.append("")
		for item: Dictionary in anomalies.slice(0, 12):
			var low_slot: Dictionary = item.slots[0]
			for slot: Dictionary in item.slots:
				if slot.min_body_y < low_slot.min_body_y:
					low_slot = slot
			lines.append("- %s：槽位 %s 最低 %.3f m，贴零位移 %+.3f m，%s。" % [item.id, low_slot.id,
				item.min_body_y, item.root_y_offset_needed, CATEGORY_LABELS[item.contact_category]])
	lines.append_array(PackedStringArray(["", "### 家具匹配候选", "",
		"按同类家具的楼层相对高程比较。ΔY 为家具相对高度减动作候选 Y，只用于相同的地平参考。桌面、栏杆、池沿须按业务场景选择。本表每种家具候选均保留各槽位结果，动作内角色不独立上下移动。", "",
		"| 动作 / 槽位 | 支撑部位 | 动作 Y | 高度最近的同类设施 | 设施相对高度 | ΔY |",
		"| --- | --- | ---: | --- | ---: | ---: |"]))
	for item: Dictionary in data.motions:
		for slot: Dictionary in item.slots:
			var needs: Array = []
			if slot.inferred_seat_y != null:
				needs.append(["骨盆坐面", slot.inferred_seat_y, ["seat", "seat_proxy"]])
			for support: Dictionary in slot.inferred_surfaces:
				if support.y > 0.16:
					var kinds := ["horizontal", "rail"] if support.part.ends_with("Palm") else ["bed", "horizontal"]
					if item.contact_category == "pool_or_water_edge":
						kinds = ["pool_edge", "pool_floor"]
					needs.append([support.part, support.y, kinds])
			for need: Array in needs:
				var nearest: Dictionary = _nearest_surface(data.furniture.surfaces, need[1], need[2])
				if not nearest.is_empty():
					lines.append("| %s / %s | %s | %.3f | %s | %.3f | %+.3f |" % [
						item.id, slot.id, need[0], need[1], nearest.label, nearest.height_above_floor_m, nearest.height_above_floor_m - need[1]])
	lines.append_array(PackedStringArray(["", "## 锚点系统接入建议", "",
		"1. 保存组级刚体变换和槽位顺序。地板锚以站立方鞋底或跪姿膝部为主，卧姿使用床面、桌面或地毯的实际承托区。优先平移整组，再用足、手 IK 消除小误差。",
		"2. 家具锚保存可用承托面、法向、XZ 边界及地面标高。软垫用渲染坐面检查视觉贴合，同时验证角色与碰撞代理的净空。床面与碰撞上缘有差距时，应记录专用交互碰撞策略。",
		"3. 竖直面以手掌中位与朝向解算候选平面，在岛上选择同向法线和可站立的一侧，再用蒙皮、服装及双手范围检查。仅稳定低波动的手腕姿态不足以证明墙面接触。",
		"4. 水域锚分别记录立足池底、显示水面和池沿。上下岸或双高度动作先确定哪个角色在岸上，再联合拟合整个动作，避免把水位误用为行走高度。",
		"5. 换装或换 VRM 后重新跑该槽位。人体比例变更会改变膝、鞋和掌的接触误差。先复核范围较大的槽位，再决定专用家具高度与模型校准值。",
		"",
	]))
	return "\n".join(lines)

func _rest_y(point: Variant) -> String:
	return "缺失" if point == null else "%.3f" % point[1]

func _mid_y(point: Variant) -> String:
	return "缺失" if point == null else "%.3f" % point.median_y

func _contact_detail(slot: Dictionary) -> String:
	var labels := PackedStringArray([CATEGORY_LABELS.get(slot.contact_category, slot.contact_category)])
	if slot.inferred_seat_y != null:
		labels.append("坐面 %.3f" % slot.inferred_seat_y)
	for support: Dictionary in slot.inferred_surfaces:
		labels.append("%s %.3f" % [support.part, support.y])
	for wall: Dictionary in slot.inferred_wall_contact:
		labels.append("%s 暂定墙面，Y %.3f，XZ %.3f, %.3f，法向 %.2f, %.2f" % [
			wall.part, wall.brace_y, wall.median_x, wall.median_z, wall.normal_xz[0], wall.normal_xz[1]])
	return " · ".join(labels)

func _nearest_surface(surfaces: Array, y: float, kinds: Array) -> Dictionary:
	var result := {}
	var delta := INF
	for surface: Dictionary in surfaces:
		if surface.type in kinds:
			var candidate_delta := absf(y - surface.height_above_floor_m)
			if candidate_delta < delta:
				delta = candidate_delta
				result = surface
	return result


func _floor_gap(surfaces: Array, upper: String, lower: String) -> float:
	var upper_row: Dictionary = surfaces.filter(func(row): return row.id == upper)[0]
	var lower_row: Dictionary = surfaces.filter(func(row): return row.id == lower)[0]
	return upper_row.world_y - lower_row.world_y
