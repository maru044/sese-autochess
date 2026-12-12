class_name TactileInteractionComponent
extends Node3D
## Reusable tactile chest & crotch fondling component for all 59 VRM avatars.
## Combines direct SkeletonModifier3D physics dragging/micro-sway with Koikatsu
## standing caress reaction clips (dodge -> yield -> gentle climax) and VRM 1.0 expressions.

signal tactile_started(zone_kind: String)
signal tactile_updated(zone_kind: String, arousal: float, stage_label: String)
signal tactile_ended()
signal tactile_climax_started

const PICK_LAYER := 1 << 19 # Layer 20 (dedicated tactile raycast layer)
const CHEST_HIT_RADIUS := 0.068
const CROTCH_HIT_RADIUS := 0.080
const MAX_DRAG := 0.026
const PRESS_DEPTH := 0.006
const MAX_CROTCH_SWAY := 0.012
const MAX_INTERACTION_DISTANCE := 4.8

const CLIP_IDLE := "res://assets/animations/tactile_reactions/kk_aibu_idle.tres"
const CLIP_CHEST_TOUCH := "res://assets/animations/tactile_reactions/kk_aibu_chest_touch.tres"
const CLIP_CHEST_SHY := "res://assets/animations/tactile_reactions/kk_aibu_chest_shy.tres"
const CLIP_CHEST_YIELD := "res://assets/animations/tactile_reactions/kk_aibu_chest_yield.tres"
const CLIP_CROTCH_TOUCH := "res://assets/animations/tactile_reactions/kk_aibu_crotch_touch.tres"
const CLIP_CROTCH_SHY := "res://assets/animations/tactile_reactions/kk_aibu_crotch_shy.tres"
const CLIP_CROTCH_YIELD := "res://assets/animations/tactile_reactions/kk_aibu_crotch_yield.tres"
const CLIP_CLIMAX_START := "res://assets/animations/tactile_reactions/kk_aibu_climax_start.tres"
const CLIP_CLIMAX_AFTERGLOW := "res://assets/animations/tactile_reactions/kk_aibu_climax.tres"
const CLIMAX_START_SEC := 0.67
const CLIMAX_AFTERGLOW_SEC := 2.20
const CLIMAX_DURATION := CLIMAX_START_SEC + CLIMAX_AFTERGLOW_SEC

class TactilePose extends SkeletonModifier3D:
	var bones := PackedInt32Array()
	var offsets := PackedVector3Array()

	func _process_modification_with_delta(_delta: float) -> void:
		var skel := get_skeleton()
		if skel == null:
			return
		for i in bones.size():
			var b := bones[i]
			if b >= 0 and not offsets[i].is_zero_approx():
				skel.set_bone_pose_position(b, skel.get_bone_pose_position(b) + offsets[i])

var actor: Node3D = null
var skeleton: Skeleton3D = null
var pose: TactilePose = null
var targets: Array[Area3D] = []
var target_kinds: Array[String] = [] # "chest_l", "chest_r", "crotch"
var target_bone_slot: Array[int] = [] # index into pose.bones
var _attachments: Array[BoneAttachment3D] = []
var _guide_meshes: Array[MeshInstance3D] = []

var chest_scheme := ""
var guides_visible := false
var auto_drive_actor := true
var externally_driven := false
var _base_face := {}
var _overlaid_face := {}
var _saved_skeleton_mode: int = -1
var return_idle_clip := "res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres"

var hovered := -1
var held := -1
var arousal := 0.0
var _climax_timer := 0.0
var _hold_time := 0.0
var _active_clip_path := ""
var _active_stage_label := "待机"

var _pointer := Vector2.ZERO
var _queued_press: Variant = null
var _drag_plane: Plane
var _grab_origin := Vector3.ZERO
var _last_pointer := Vector2.ZERO
var _rub_energy := 0.0
var _active_camera: Camera3D = null
var _cursor_set_by_us := false

static var _clip_cache := {}


static func _load_clip(path: String) -> Animation:
	if not _clip_cache.has(path):
		_clip_cache[path] = load(path) as Animation
	return _clip_cache[path]


func setup(p_actor: Node3D, p_skeleton: Skeleton3D = null) -> void:
	cleanup()
	actor = p_actor
	if p_skeleton != null:
		skeleton = p_skeleton
	elif actor != null:
		skeleton = actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return
	_build_targets()


func cleanup() -> void:
	if externally_driven:
		end_external_session()
	else:
		_release()
	hovered = -1
	held = -1
	arousal = 0.0
	_climax_timer = 0.0
	_hold_time = 0.0
	_active_clip_path = ""
	_active_stage_label = "待机"
	targets.clear()
	target_kinds.clear()
	target_bone_slot.clear()
	_guide_meshes.clear()
	for att in _attachments:
		if is_instance_valid(att):
			att.queue_free()
	_attachments.clear()
	if is_instance_valid(pose):
		pose.queue_free()
		pose = null
	actor = null
	skeleton = null
	_active_camera = null


func set_guides_visible(shown: bool) -> void:
	guides_visible = shown
	for gm in _guide_meshes:
		if is_instance_valid(gm):
			gm.visible = shown


func reset_arousal() -> void:
	arousal = 0.0
	_climax_timer = 0.0
	_hold_time = 0.0
	if held < 0:
		_switch_actor_clip(return_idle_clip, "待机")


func get_status_summary() -> Dictionary:
	return {
		"scheme": chest_scheme,
		"zone": target_kinds[held] if (held >= 0 and held < target_kinds.size()) else (target_kinds[hovered] if (hovered >= 0 and hovered < target_kinds.size()) else "none"),
		"held": held >= 0,
		"arousal": arousal,
		"stage": _active_stage_label,
		"clip": _active_clip_path.get_file(),
		"target_count": targets.size(),
	}


func get_active_contact_point() -> Dictionary:
	if held < 0 or held >= targets.size() or not is_instance_valid(targets[held]):
		return {"active": false, "kind": "none", "point": Vector3.ZERO, "normal": Vector3.BACK}
	var area: Area3D = targets[held]
	var kind := target_kinds[held]
	var pt := area.global_position
	var fwd := Vector3.BACK
	if actor != null and is_instance_valid(actor):
		fwd = actor.global_basis.z.normalized()
	return {"active": true, "kind": kind, "point": pt, "normal": fwd}


func _build_targets() -> void:
	var resolved := _resolve_chest_bones(skeleton)
	chest_scheme = resolved.scheme

	var bones := PackedInt32Array()
	var bone_entries: Array[Dictionary] = []

	for pair in resolved.pairs:
		var slot := -1
		if pair.get("deformable", true):
			slot = bones.size()
			bones.append(pair.base)
		bone_entries.append({
			"bone": pair.base,
			"tip": pair.tip,
			"kind": pair.kind,
			"slot": slot,
			"radius": CHEST_HIT_RADIUS,
			"fallback_offset": pair.get("fallback_offset", Vector3(0.0, 0.015, 0.025)),
		})

	# Always add Crotch target on Hips (universal across all 59 VRMs)
	var hips := skeleton.find_bone("Hips")
	if hips >= 0:
		var hips_slot := bones.size()
		bones.append(hips)
		bone_entries.append({
			"bone": hips,
			"tip": -1,
			"kind": "crotch",
			"slot": hips_slot,
			"radius": CROTCH_HIT_RADIUS,
			"fallback_offset": Vector3(0.0, -0.095, 0.068),
		})

	if bones.is_empty():
		return

	pose = TactilePose.new()
	pose.name = "TactileGrabPose"
	pose.bones = bones
	pose.offsets.resize(bones.size())
	if externally_driven:
		pose.active = false
	skeleton.add_child(pose)

	for entry in bone_entries:
		_add_target(entry.bone, entry.tip, entry.kind, entry.slot, entry.radius, entry.fallback_offset)


static func _resolve_chest_bones(skel: Skeleton3D) -> Dictionary:
	var candidates: Array[Dictionary] = [
		{"scheme": "标准胸骨链 (胸上2/胸先)", "base_l": &"胸上2.L", "tip_l": &"胸先.L", "base_r": &"胸上2.R", "tip_r": &"胸先.R"},
		{"scheme": "数字胸骨链 (胸１/胸２)", "base_l": &"胸１.L", "tip_l": &"胸２.L", "base_r": &"胸１.R", "tip_r": &"胸２.R"},
		{"scheme": "单段胸上2骨骼", "base_l": &"胸上2.L", "tip_l": &"", "base_r": &"胸上2.R", "tip_r": &""},
		{"scheme": "单段胸点骨骼", "base_l": &"胸.L", "tip_l": &"", "base_r": &"胸.R", "tip_r": &""},
		{"scheme": "VRM Bust 骨骼链", "base_l": &"J_Sec_L_Bust1", "tip_l": &"J_Sec_L_Bust2", "base_r": &"J_Sec_R_Bust1", "tip_r": &"J_Sec_R_Bust2"},
		{"scheme": "单段 Bust 骨骼", "base_l": &"Breast_L", "tip_l": &"", "base_r": &"Breast_R", "tip_r": &""},
	]
	for cand in candidates:
		var b_l := skel.find_bone(cand.base_l)
		var b_r := skel.find_bone(cand.base_r)
		if b_l >= 0 and b_r >= 0:
			var t_l := skel.find_bone(cand.tip_l) if not String(cand.tip_l).is_empty() else -1
			var t_r := skel.find_bone(cand.tip_r) if not String(cand.tip_r).is_empty() else -1
			if String(cand.tip_l).is_empty() or (t_l >= 0 and t_r >= 0):
				return {
					"scheme": cand.scheme,
					"pairs": [
						{"base": b_l, "tip": t_l, "kind": "chest_l"},
						{"base": b_r, "tip": t_r, "kind": "chest_r"},
					],
				}

	# Heuristic scan for any L/R breast/bust/胸/乳 bones
	var found_l := -1
	var found_r := -1
	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		var nl := n.to_lower()
		if nl.contains("胸") or nl.contains("bust") or nl.contains("breast") or nl.contains("乳"):
			if nl.contains("先") or nl.ends_with("2") or nl.contains("tip"):
				continue
			if (nl.ends_with(".l") or nl.contains("_l") or nl.contains("左")) and found_l < 0:
				found_l = i
			elif (nl.ends_with(".r") or nl.contains("_r") or nl.contains("右")) and found_r < 0:
				found_r = i
	if found_l >= 0 and found_r >= 0:
		return {
			"scheme": "启发式胸骨 (%s / %s)" % [skel.get_bone_name(found_l), skel.get_bone_name(found_r)],
			"pairs": [
				{"base": found_l, "tip": -1, "kind": "chest_l"},
				{"base": found_r, "tip": -1, "kind": "chest_r"},
			],
		}

	# Universal fallback: mount chest hitboxes on UpperChest/Chest for reactions ONLY (deformable = false, never drag spine!)
	var chest := skel.find_bone("UpperChest")
	if chest < 0:
		chest = skel.find_bone("Chest")
	if chest < 0:
		chest = skel.find_bone("Spine")
	if chest >= 0:
		return {
			"scheme": "无独立胸骨（仅动作反应，不拖拽胸腔）",
			"pairs": [
				{"base": chest, "tip": -1, "kind": "chest_l", "deformable": false, "fallback_offset": Vector3(0.062, 0.035, 0.095)},
				{"base": chest, "tip": -1, "kind": "chest_r", "deformable": false, "fallback_offset": Vector3(-0.062, 0.035, 0.095)},
			],
		}
	return {"scheme": "未找到胸骨", "pairs": []}


func _add_target(bone: int, tip: int, kind: String, slot: int, radius: float, fallback_offset: Vector3) -> void:
	var attachment := BoneAttachment3D.new()
	attachment.bone_idx = bone
	attachment.name = "TactileAttach_" + kind
	if externally_driven:
		attachment.process_mode = Node.PROCESS_MODE_PAUSABLE
	skeleton.add_child(attachment)
	_attachments.append(attachment)

	var target := Area3D.new()
	target.name = "TactileArea_" + kind
	target.collision_layer = PICK_LAYER
	target.collision_mask = 0
	target.monitoring = false

	if tip >= 0:
		var bone_rest := skeleton.get_bone_global_rest(bone)
		var tip_rest := skeleton.get_bone_global_rest(tip)
		target.position = (bone_rest.affine_inverse() * tip_rest.origin) * 0.5
	else:
		target.position = fallback_offset
	attachment.add_child(target)

	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var collider := CollisionShape3D.new()
	collider.shape = sphere
	target.add_child(collider)

	if not externally_driven:
		_add_guide(target, kind, radius)
	targets.append(target)
	target_kinds.append(kind)
	target_bone_slot.append(slot)


func _add_guide(target: Area3D, kind: String, radius: float) -> void:
	var guide := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	guide.mesh = sm
	var gmat := StandardMaterial3D.new()
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.albedo_color = Color(0.75, 0.58, 1.0, 0.36) if kind == "crotch" else Color(1.0, 0.48, 0.72, 0.36)
	guide.material_override = gmat
	guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	guide.visible = guides_visible
	target.add_child(guide)
	_guide_meshes.append(guide)


func _unhandled_input(event: InputEvent) -> void:
	if externally_driven or targets.is_empty() or pose == null:
		return
	if event is InputEventMouseMotion:
		var delta_px: float = event.position.distance_to(_last_pointer)
		_last_pointer = event.position
		_pointer = event.position
		if held >= 0:
			_rub_energy = minf(1.5, _rub_energy + delta_px * 0.008)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_pointer = event.position
		_last_pointer = event.position
		if event.pressed:
			_queued_press = event.position
		else:
			_release()


func _physics_process(delta: float) -> void:
	if externally_driven or targets.is_empty() or pose == null or skeleton == null or not is_inside_tree():
		return
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null:
		return
	_active_camera = cam

	if _queued_press != null:
		_begin_grab(_queued_press)
		_queued_press = null

	_step_response(delta)
	_update_cursor()
	_pulse_wince_if_needed()


func begin_external_grab(index: int, hit: Vector3, camera: Camera3D, pointer: Vector2) -> void:
	# Pose-only villa avatars disable their imported scene's processing.
	# Enable just the skeleton while the managed modifier is in use.
	if not skeleton.can_process() and _saved_skeleton_mode < 0:
		_saved_skeleton_mode = skeleton.process_mode
		skeleton.process_mode = Node.PROCESS_MODE_PAUSABLE
	pose.active = true
	_active_camera = camera
	_pointer = pointer
	_grab(index, hit)


func step_external(delta: float, pointer: Vector2, travel_px: float) -> void:
	if pose == null or not is_instance_valid(actor):
		return
	_pointer = pointer
	if held >= 0:
		_rub_energy = minf(1.5, _rub_energy + travel_px * 0.008)
	_step_response(delta)
	if auto_drive_actor:
		var time := minf(actor.duration, actor.time + delta)
		if _active_clip_path != CLIP_CLIMAX_START:
			time = fposmod(actor.time + delta, actor.duration)
		actor.sample_time(time)
		actor.apply_pose_blend(delta)
	_pulse_wince_if_needed()


func release_external() -> void:
	_release()


func end_external_session() -> void:
	auto_drive_actor = false
	_release()
	arousal = 0.0
	_climax_timer = 0.0
	_rub_energy = 0.0
	_active_clip_path = ""
	if is_instance_valid(pose):
		pose.offsets.fill(Vector3.ZERO)
		pose.active = false
	if _saved_skeleton_mode >= 0:
		if is_instance_valid(skeleton):
			skeleton.process_mode = _saved_skeleton_mode as Node.ProcessMode
		_saved_skeleton_mode = -1
	_restore_external_face()


func _step_response(delta: float) -> void:
	_rub_energy = maxf(0.0, _rub_energy - delta * 2.2)

	if _climax_timer > 0.0:
		_climax_timer = maxf(0.0, _climax_timer - delta)
		if _climax_timer > CLIMAX_AFTERGLOW_SEC:
			_switch_actor_clip(CLIP_CLIMAX_START, "高潮轻颤", 0.0, 0.14)
		elif _climax_timer > 0.0:
			_switch_actor_clip(CLIP_CLIMAX_AFTERGLOW, "高潮余韵喘息", 0.0, 0.22)
		elif held < 0:
			_switch_actor_clip(return_idle_clip, "待机")

	if held < 0:
		_hold_time = 0.0
		arousal = maxf(0.0, arousal - delta * 0.14)
		if not externally_driven:
			var hit := _ray_hit(_pointer)
			var collider: Variant = hit.get("collider")
			hovered = targets.find(collider) if collider != null else -1
	else:
		_hold_time += delta
		var kind := target_kinds[held]
		var gain := (0.14 if kind == "crotch" else 0.10) * (1.0 + _rub_energy * 0.85)
		arousal = clampf(arousal + delta * gain, 0.0, 1.0)
		_update_reaction_clip(kind)
		tactile_updated.emit(kind, arousal, _active_stage_label)

	# Smoothly blend bone drag / pelvis micro-sway offsets
	var blend := 1.0 - exp(-17.0 * delta)
	var held_slot := target_bone_slot[held] if (held >= 0 and held < target_bone_slot.size()) else -1
	for i in pose.offsets.size():
		var goal := Vector3.ZERO
		if held >= 0 and held_slot >= 0 and i == held_slot:
			if not (externally_driven and not auto_drive_actor and target_kinds[held] == "crotch"):
				goal = _drag_offset(held)
		pose.offsets[i] = pose.offsets[i].lerp(goal, blend)
		if goal.is_zero_approx() and pose.offsets[i].length_squared() < 0.00000001:
			pose.offsets[i] = Vector3.ZERO


func _update_reaction_clip(kind: String) -> void:
	if _climax_timer > 0.0:
		return
	if arousal >= 0.99:
		_climax_timer = CLIMAX_DURATION
		arousal = 0.45
		_switch_actor_clip(CLIP_CLIMAX_START, "高潮轻颤", 0.0, 0.14)
		tactile_climax_started.emit()
		return

	var is_crotch := kind == "crotch"
	if _hold_time < 0.65:
		_switch_actor_clip(CLIP_CROTCH_TOUCH if is_crotch else CLIP_CHEST_TOUCH, "初触轻躲" if not is_crotch else "胯下初触夹腿")
	elif arousal < 0.52:
		_switch_actor_clip(CLIP_CROTCH_SHY if is_crotch else CLIP_CHEST_SHY, "羞怯躲闪顺从" if not is_crotch else "正面夹腿躲闪")
	else:
		_switch_actor_clip(CLIP_CROTCH_YIELD if is_crotch else CLIP_CHEST_YIELD, "敏感发软顺从" if not is_crotch else "正面发软轻颤")


func _switch_actor_clip(clip_path: String, stage_label: String, start_time := 0.0, blend_sec := 0.18) -> void:
	_active_stage_label = stage_label
	if not auto_drive_actor or actor == null or not is_instance_valid(actor):
		return
	if _active_clip_path == clip_path:
		return
	if not ResourceLoader.exists(clip_path):
		return
	_active_clip_path = clip_path
	if actor.has_method("begin_pose_blend"):
		actor.begin_pose_blend(blend_sec)
	if actor.has_method("set_motion"):
		actor.set_motion(clip_path, false, not externally_driven)
		if start_time > 0.01 and actor.has_method("sample_time"):
			actor.time = start_time
			actor.sample_time(start_time)


func _pulse_wince_if_needed() -> void:
	if actor == null or not is_instance_valid(actor):
		return
	if not ("expression_driver" in actor) or actor.expression_driver == null:
		return
	var drv: Object = actor.expression_driver
	var wince := 0.0
	var surprised := 0.0
	var active_touch := held >= 0
	if _climax_timer > (CLIMAX_DURATION - 1.3):
		var u := (CLIMAX_DURATION - _climax_timer) / 1.3
		wince = sin(clampf(u, 0.0, 1.0) * PI) * 0.92
	elif active_touch and _hold_time < 0.45:
		var u := _hold_time / 0.45
		surprised = sin(clampf(u, 0.0, 1.0) * PI) * 0.28
	if externally_driven:
		_restore_external_face()
	if not drv.has_method("apply_weights"):
		return
	if wince > 0.02:
		var blush := clampf(arousal * 0.8 + 0.35, 0.0, 0.88)
		if externally_driven:
			_base_face = drv.get_last_weights()
			_overlaid_face = _base_face.duplicate()
			_overlaid_face["wince"] = maxf(wince, float(_base_face.get("wince", 0.0)))
			_overlaid_face["blush"] = maxf(blush, float(_base_face.get("blush", 0.0)))
			drv.apply_weights(_overlaid_face)
		else:
			drv.apply_weights({"wince": wince, "blush": blush})
	elif externally_driven and active_touch:
		var blush := clampf(arousal * 0.8 + 0.38, 0.0, 0.85)
		_base_face = drv.get_last_weights()
		_overlaid_face = _base_face.duplicate()
		_overlaid_face["blush"] = maxf(blush, float(_base_face.get("blush", 0.0)))
		if surprised > 0.02:
			_overlaid_face["surprised"] = maxf(surprised, float(_base_face.get("surprised", 0.0)))
		drv.apply_weights(_overlaid_face)


func _restore_external_face() -> void:
	if _overlaid_face.is_empty():
		return
	if is_instance_valid(actor) and actor.expression_driver != null:
		var driver: Object = actor.expression_driver
		if driver.get_last_weights() == _overlaid_face:
			driver.apply_weights(_base_face)
	_overlaid_face.clear()
	_base_face.clear()


func _ray_hit(point: Vector2) -> Dictionary:
	var vp := get_viewport()
	if vp == null or not vp.get_visible_rect().has_point(point) or _active_camera == null:
		return {}
	var start := _active_camera.project_ray_origin(point)
	var end := start + _active_camera.project_ray_normal(point) * MAX_INTERACTION_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(start, end, PICK_LAYER)
	query.collide_with_bodies = false
	query.collide_with_areas = true
	var world_3d: World3D = skeleton.get_world_3d() if skeleton != null and skeleton.is_inside_tree() else get_world_3d()
	if world_3d == null:
		return {}
	return world_3d.direct_space_state.intersect_ray(query)


func _begin_grab(point: Vector2) -> void:
	var hit := _ray_hit(point)
	var collider: Variant = hit.get("collider")
	var hit_idx := targets.find(collider) if collider != null else -1
	if hit_idx >= 0:
		_grab(hit_idx, hit.position)


func _grab(hit_idx: int, point: Vector3) -> void:
	held = hit_idx
	hovered = held
	_grab_origin = point
	_drag_plane = Plane(_active_camera.global_basis.z, _grab_origin)
	_hold_time = 0.0
	_rub_energy = 0.4
	var kind := target_kinds[held]
	_update_reaction_clip(kind)
	tactile_started.emit(kind)


func _drag_offset(target_idx: int) -> Vector3:
	if _active_camera == null:
		return Vector3.ZERO
	var point: Variant = _drag_plane.intersects_ray(_active_camera.project_ray_origin(_pointer), _active_camera.project_ray_normal(_pointer))
	if point == null:
		return Vector3.ZERO
	var kind := target_kinds[target_idx]
	var limit := MAX_CROTCH_SWAY if kind == "crotch" else MAX_DRAG
	var depth := (PRESS_DEPTH * 0.5) if kind == "crotch" else PRESS_DEPTH
	var shift: Vector3 = point - _grab_origin
	shift = shift.limit_length(limit) - _active_camera.global_basis.z * depth
	var bone_idx := pose.bones[target_bone_slot[target_idx]]
	var parent := skeleton.get_bone_parent(bone_idx)
	var parent_basis := skeleton.global_basis
	if parent >= 0:
		parent_basis = skeleton.global_basis * skeleton.get_bone_global_pose(parent).basis
	return parent_basis.inverse() * shift


func _update_cursor() -> void:
	if held >= 0:
		_cursor_set_by_us = true
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
	elif hovered >= 0:
		_cursor_set_by_us = true
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	elif _cursor_set_by_us:
		_cursor_set_by_us = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _release() -> void:
	var was_held := held >= 0
	held = -1
	_queued_press = null
	_hold_time = 0.0
	if _cursor_set_by_us and hovered < 0:
		_cursor_set_by_us = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	if was_held:
		if _climax_timer <= 0.0:
			_switch_actor_clip(return_idle_clip, "待机")
		tactile_ended.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not externally_driven:
		_release()


func _exit_tree() -> void:
	cleanup()
