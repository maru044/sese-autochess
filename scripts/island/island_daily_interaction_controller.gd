class_name IslandDailyInteractionController
extends Node3D

const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const TRANSITION := SLOTS.TRANSITION
const RANGE_M := 2.6
const SIGNAL_WAVE_TIME := 0.64
const ANGLE_COS := 0.819152

enum State { IDLE, APPROACH, ENTER, OCCUPY, EXIT }
const POSES := ["sit_idle", "sit_talk", "sit_dine"]

var state := State.IDLE
var _slots: SLOTS
var _player: PLAYER
var _sampler: MOTION
var _slot: Dictionary = {}
var _token := 0
var _elapsed := 0.0
var _approach_route: Array[Vector3] = []
var _approach_index := 0
var _transition: TRANSITION
var _pose_index := 0
var _visual_rest := Vector3.ZERO
var _was_physics := false
var _logic_only := false
var _flash: MeshInstance3D
var _flash_material: StandardMaterial3D
var _flash_tween: Tween
var _signal_wave_remaining := 0.0


func bind(player: PLAYER, slots: SLOTS, logic_only := false) -> void:
	_player = player
	_slots = slots
	_logic_only = logic_only
	_slots.vacate_requested.connect(_on_vacate)
	player.signal_wave_requested.connect(_on_signal_wave)


func choose_slot(position: Vector3, camera_direction: Vector3, body_direction: Vector3, check_sight := false) -> Dictionary:
	var forward := Vector2(camera_direction.x, camera_direction.z).normalized()
	var body := Vector2(body_direction.x, body_direction.z).normalized()
	var best: Dictionary = {}
	var best_score := -INF
	for row: Dictionary in _slots.slots.values():
		if row.get("npc_only", false) or _slots.phase not in row.allowed_phases or absf(position.y - row.approach_pos.y) > 0.52:
			continue
		var offset := Vector2(row.seat_pos.x - position.x, row.seat_pos.z - position.z)
		var distance := offset.length()
		var reach := distance
		if row.has("water_surface_y"):
			reach = Vector2(position.x - row.approach_pos.x, position.z - row.approach_pos.z).length()
		if reach > RANGE_M:
			continue
		var direction := forward if distance < 0.08 else offset / distance
		var aim := forward.dot(direction)
		if aim < ANGLE_COS or (check_sight and not _has_sight(row.get("sight_pos", row.seat_pos + Vector3.UP * 0.24))):
			continue
		var facing := Vector2(sin(float(row.facing_yaw)), cos(float(row.facing_yaw)))
		var to_seat := Vector2(row.seat_pos.x - position.x, row.seat_pos.z - position.z)
		if row.activity_type == "stand_railing" and facing.dot(to_seat) < -0.04:
			continue
		var semantic := 0.7
		if row.activity_type == "dine" or row.activity_type == "stand_railing":
			semantic = 1.0
		var score := 0.4 * aim + 0.3 * (1.0 - reach / RANGE_M) + 0.15 * (body.dot(direction) + 1.0) * 0.5 + 0.15 * semantic
		if score > best_score:
			best = row
			best_score = score
	if best.is_empty() or _slots.available(best.slot_id, SLOTS.PLAYER_ID):
		return best
	var replacement: Dictionary = {}
	var closest := INF
	for row: Dictionary in _slots.slots.values():
		if row.furniture_id != best.furniture_id or not _slots.available(row.slot_id, SLOTS.PLAYER_ID):
			continue
		if position.distance_squared_to(row.approach_pos) > RANGE_M * RANGE_M:
			continue
		var distance: float = row.seat_pos.distance_squared_to(best.seat_pos)
		if distance < closest:
			replacement = row
			closest = distance
	return replacement if not replacement.is_empty() else {"blocked": best.seat_pos}


func _has_sight(target: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	var end := target
	var ray := PhysicsRayQueryParameters3D.create(camera.global_position, end, 1, [_player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or end.distance_to(hit.position) < 0.5


func press_daily() -> void:
	if _slots == null or not is_instance_valid(_player) or _player.is_riding_amber or _player.is_h_performance_view_active():
		return
	if state == State.OCCUPY:
		if _slot.activity_type in ["sit", "dine"]:
			_pose_index = (_pose_index + 1) % POSES.size()
			_elapsed = 0.0
		return
	if state != State.IDLE:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var row := choose_slot(_player.global_position, -camera.global_basis.z, _player.visual.global_basis.z, not _logic_only)
	if row.has("blocked"):
		_pulse(row.blocked, Color("#edbb72"))
	elif not row.is_empty() and request_slot(row.slot_id):
		_pulse(row.seat_pos, Color("#94f1df"))


func request_slot(id: String, stage_at_approach := false) -> bool:
	if state != State.IDLE or _player.is_riding_amber or _player.is_h_performance_view_active():
		return false
	var token := _slots.reserve(id, SLOTS.PLAYER_ID, 12.0)
	if token == 0:
		return false
	_slot = _slots.slots[id]
	_token = token
	_elapsed = 0.0
	state = State.APPROACH
	if stage_at_approach:
		_player.global_position = _slot.approach_pos
		_begin_pose()
	else:
		_approach_route = SLOTS.access_route(_slot, _player.global_position)
		_approach_index = 0
		_player.daily_walk_target = _approach_route[0]
	return true


func check_phase() -> void:
	if state != State.IDLE and _slots.phase not in _slot.allowed_phases:
		try_exit()


func occupied_signal_seat() -> Dictionary:
	if state != State.OCCUPY or _slot.get("activity_type") not in ["sit", "dine"] or not _slots.has_claim(SLOTS.PLAYER_ID, _token):
		return {}
	var support: Vector3 = _slot.seat_pos
	var floor_y: float = _slot.get("support_floor_y", _slot.approach_pos.y)
	return {"slot_id": _slot.slot_id, "token": _token, "position": Vector3(support.x, floor_y, support.z),
		"height": support.y - floor_y, "yaw": float(_slot.facing_yaw), "zone_id": str(_slot.zone_id),
		"floor_id": str(_slot.floor_id), "mutex": _slot.mutex_h_anchor_ids.duplicate()}


func _on_signal_wave() -> void:
	if not occupied_signal_seat().is_empty():
		_signal_wave_remaining = SIGNAL_WAVE_TIME


func clear_signal_wave() -> void:
	_signal_wave_remaining = 0.0


func has_activity() -> bool:
	return state != State.IDLE


func try_exit() -> bool:
	if state == State.IDLE:
		return false
	if state == State.APPROACH:
		interrupt()
	elif state != State.EXIT:
		state = State.EXIT
		_transition = TRANSITION.leave(_slot, _player.visual.global_position, _player.visual.global_rotation.y, _transition)
		_elapsed = 0.0
		_slots.begin_exit(SLOTS.PLAYER_ID, _token)
	return true


func interrupt() -> void:
	clear_signal_wave()
	if state == State.IDLE:
		return
	if state != State.APPROACH and is_instance_valid(_player):
		_player.visual.position = _visual_rest
		_player.global_position = _slot.exit_pos + Vector3.UP * 0.012
		_player.velocity = Vector3.ZERO
		if is_instance_valid(_sampler):
			_sampler.restore_existing_model()
			# World locomotion animates the center control, not the pelvis.
			var skeleton := _player.actor.skeleton
			var hips := skeleton.find_bone("Hips")
			if hips >= 0:
				skeleton.set_bone_pose_rotation(hips, skeleton.get_bone_rest(hips).basis.get_rotation_quaternion())
		_player.actor.state = &""
		_player.actor.set_state(&"idle")
		_player.set_physics_process(_was_physics)
	if is_instance_valid(_player):
		_player.daily_walk_target = Vector3.INF
	_slots.release(SLOTS.PLAYER_ID, _token)
	_slot = {}
	_transition = null
	_approach_route.clear()
	_token = 0
	state = State.IDLE


func _on_vacate(owner: int, token: int) -> void:
	if owner == SLOTS.PLAYER_ID and token == _token:
		if is_instance_valid(_player) and _player.is_h_performance_view_active():
			_player.end_h_performance_view()
		interrupt()


func _begin_pose() -> void:
	_player.daily_walk_target = Vector3.INF
	_player.velocity = Vector3.ZERO
	_player.jump_requested = false
	_was_physics = _player.is_physics_processing()
	_player.set_physics_process(false)
	_visual_rest = _player.visual.position
	_player.actor.animation_player.stop(true)
	if is_instance_valid(_sampler):
		_sampler.begin_pose_blend()
	_pose_index = 2 if _slot.activity_type == "dine" else 0
	state = State.ENTER
	_transition = TRANSITION.enter(_slot, _player.visual.global_position, _player.visual.global_rotation.y)
	_elapsed = 0.0


func _process(delta: float) -> void:
	if not _logic_only:
		step_logic(delta)


func step_logic(delta: float) -> void:
	if state == State.IDLE or not is_instance_valid(_player) or _player.is_h_performance_view_active():
		return
	_signal_wave_remaining = maxf(0.0, _signal_wave_remaining - delta)
	_elapsed += delta
	if state == State.APPROACH:
		var target := _approach_route[_approach_index]
		if _logic_only:
			_player.global_position = _player.global_position.move_toward(target, delta * 1.65)
		var offset := _player.global_position - target
		if offset.slide(Vector3.UP).length() < 0.115 and absf(offset.y) < 0.23:
			_approach_index += 1
			if _approach_index == _approach_route.size():
				_begin_pose()
			else:
				_player.daily_walk_target = _approach_route[_approach_index]
		elif _elapsed > 9.0:
			interrupt()
		return
	if _transition != null:
		var before := _transition.walk_distance
		var remaining := _transition.step(delta)
		if floori(before / 0.78) < floori(_transition.walk_distance / 0.78):
			_player.stride.emit(_transition.position, false, false)
		_player.visual.global_position = _transition.position
		_player.visual.global_rotation.y = _transition.yaw
		if _transition.stage == null:
			if state == State.EXIT:
				interrupt()
				return
			if not _slots.occupy(SLOTS.PLAYER_ID, _token):
				interrupt()
				return
			state = State.OCCUPY
			_transition = null
			_elapsed = remaining + (TRANSITION.BED_TIME if _slot.activity_type == "lie" else 0.0)
	if not _logic_only:
		_sample_pose(delta)


func _sample_pose(delta: float) -> void:
	var occupation := StringName(POSES[_pose_index])
	if _slot.activity_type == "lie":
		occupation = &"lie_sleep"
	elif _slot.activity_type in ["stand_railing", "stand_bar"]:
		occupation = &"idle"
	if not is_instance_valid(_sampler):
		_sampler = MOTION.new()
		_sampler.existing_character = _player.actor.character
		_sampler.motion_resource = MOTION.DAILY_IDLE
		_sampler.horizontal_motion_enabled = false
		_player.visual.add_child(_sampler)
		_sampler.begin_pose_blend()
	_sampler.sample_daily_activity(_slots, _slot, _transition, occupation, _elapsed, delta)
	if _signal_wave_remaining > 0.0 and state == State.OCCUPY:
		_sample_signal_wave()


func _sample_signal_wave() -> void:
	var rig := _sampler.skeleton
	var bones := _sampler.semantic_bones
	var upper: int = bones.RightUpperArm
	var lower: int = bones.RightLowerArm
	var hand: int = bones.RightHand
	var t := 1.0 - _signal_wave_remaining / SIGNAL_WAVE_TIME
	var amount := sin(PI * t)
	var shoulder := rig.to_global(rig.get_bone_global_pose(upper).origin)
	var frame := _player.visual.global_basis.orthonormalized()
	var swing := sin(TAU * 2.0 * t) * 0.055
	var target := shoulder + frame * Vector3(-0.16 + swing, 0.15, 0.18)
	MOTION._fit_arm_segment(rig, upper, lower, hand, rig.to_local(target), 1.0, amount * 0.78)


func _pulse(point: Vector3, tint: Color) -> void:
	if _logic_only:
		return
	if not is_instance_valid(_flash):
		_flash = MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.15
		mesh.height = 0.065
		_flash.mesh = mesh
		_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_flash_material = StandardMaterial3D.new()
		_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash.material_override = _flash_material
		add_child(_flash)
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash.global_position = point + Vector3.UP * 0.075
	_flash_material.albedo_color = Color(tint, 0.25)
	_flash.show()
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_material, "albedo_color:a", 0.0, 0.34)
	_flash_tween.tween_callback(_flash.hide)


func _exit_tree() -> void:
	interrupt()
