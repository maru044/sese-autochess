class_name IslandDailyInteractionController
extends Node3D

const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const ENTER_TIME := 0.82
const EXIT_TIME := 0.40
const WALK_PATH := "res://assets/animations/koikatsu_battle/locomotion/shared_world_A05.tres"
const RANGE_M := 2.6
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
var _entry_amount := 0.0
var _exit_start_amount := 1.0
var _motion := ""
var _pose_index := 0
var _visual_rest := Vector3.ZERO
var _visual_start_yaw := 0.0
var _was_physics := false
var _logic_only := false
var _flash: MeshInstance3D
var _flash_material: StandardMaterial3D
var _flash_tween: Tween


func bind(player: PLAYER, slots: SLOTS, logic_only := false) -> void:
	_player = player
	_slots = slots
	_logic_only = logic_only
	_slots.vacate_requested.connect(_on_vacate)


func choose_slot(position: Vector3, camera_direction: Vector3, body_direction: Vector3, check_sight := false) -> Dictionary:
	var forward := Vector2(camera_direction.x, camera_direction.z).normalized()
	var body := Vector2(body_direction.x, body_direction.z).normalized()
	var best: Dictionary = {}
	var best_score := -INF
	for row: Dictionary in _slots.slots.values():
		if _slots.phase not in row.allowed_phases or absf(position.y - row.approach_pos.y) > 0.52:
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
	if _slots == null or not is_instance_valid(_player) or _player.is_h_performance_view_active():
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
	if state != State.IDLE or _player.is_h_performance_view_active():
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


func has_activity() -> bool:
	return state != State.IDLE


func try_exit() -> bool:
	if state == State.IDLE:
		return false
	if state == State.APPROACH:
		interrupt()
	elif state != State.EXIT:
		state = State.EXIT
		_exit_start_amount = _entry_amount
		_elapsed = 0.0
		_slots.begin_exit(SLOTS.PLAYER_ID, _token)
	return true


func interrupt() -> void:
	if state == State.IDLE:
		return
	if state != State.APPROACH and is_instance_valid(_player):
		_player.visual.position = _visual_rest
		_player.global_position = _slot.exit_pos + Vector3.UP * 0.012
		_player.velocity = Vector3.ZERO
		if is_instance_valid(_sampler):
			_sampler.restore_existing_model()
		_player.actor.state = &""
		_player.actor.set_state(&"idle")
		_player.set_physics_process(_was_physics)
	if is_instance_valid(_player):
		_player.daily_walk_target = Vector3.INF
	_slots.release(SLOTS.PLAYER_ID, _token)
	_slot = {}
	_approach_route.clear()
	_token = 0
	state = State.IDLE


func _on_vacate(owner: int, token: int) -> void:
	if owner == SLOTS.PLAYER_ID and token == _token:
		interrupt()


func _begin_pose() -> void:
	_player.daily_walk_target = Vector3.INF
	_player.velocity = Vector3.ZERO
	_player.jump_requested = false
	_was_physics = _player.is_physics_processing()
	_player.set_physics_process(false)
	_visual_rest = _player.visual.position
	_visual_start_yaw = _player.visual.global_rotation.y
	_player.actor.animation_player.stop(true)
	_pose_index = 2 if _slot.activity_type == "dine" else 0
	state = State.ENTER
	_entry_amount = 0.0
	_elapsed = 0.0


func _process(delta: float) -> void:
	if not _logic_only:
		step_logic(delta)


func step_logic(delta: float) -> void:
	if state == State.IDLE:
		return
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
	var enter_time := SLOTS.pose_duration(_slot, ENTER_TIME)
	var exit_time := SLOTS.pose_duration(_slot, EXIT_TIME)
	var amount := 1.0
	if state == State.ENTER:
		amount = SLOTS.pose_amount(_slot, _elapsed, enter_time)
		_player.visual.global_rotation.y = lerp_angle(_visual_start_yaw, float(_slot.facing_yaw), smoothstep(0.0, 0.38, _elapsed))
		if _elapsed >= enter_time and _slots.occupy(SLOTS.PLAYER_ID, _token):
			state = State.OCCUPY
			_elapsed = 0.0
	elif state == State.EXIT:
		amount = _exit_start_amount * (1.0 - SLOTS.pose_amount(_slot, _elapsed, exit_time))
		if _elapsed >= exit_time:
			interrupt()
			return
	var entry: Vector3 = _slot.exit_pos if state == State.EXIT else _slot.approach_pos
	_entry_amount = amount
	_player.visual.global_position = SLOTS.pose_position(_slot, entry, amount)
	if _slot.activity_type in ["stand_railing", "stand_bar"]:
		_player.actor.animation_player.play(&"idle")
	elif not _logic_only:
		_sample_pose(amount)


func _sample_pose(amount: float) -> void:
	var id: String = POSES[_pose_index]
	if state == State.ENTER:
		id = "sit_enter"
	elif state == State.EXIT:
		id = "sit_exit"
	if _slot.activity_type == "lie":
		id = "lie_sleep"
	var path := _slots.motion_for(id)
	var wading := _slot.has("pose_steps") and amount < 0.8
	if wading:
		path = WALK_PATH
	if not is_instance_valid(_sampler):
		_sampler = MOTION.new()
		_sampler.existing_character = _player.actor.character
		_sampler.motion_resource = path
		_sampler.horizontal_motion_enabled = false
		_player.visual.add_child(_sampler)
		_motion = path
	if id == "lie_sleep":
		_sampler.sample_daily_sleep(path, _elapsed, _slot.seat_pos, _slots.motions.sleep_contact_clearance_m,
			amount, _slot.sleep_foot_retract_m)
		_motion = path
		return
	if path != _motion:
		_sampler.set_motion(path, false, false)
		_motion = path
	var time := fmod(_elapsed, _sampler.duration)
	if _slot.has("pose_steps") and not wading and state != State.OCCUPY:
		var transition := smoothstep(0.8, 1.0, amount)
		time = _sampler.duration * (transition if state == State.ENTER else 1.0 - transition)
	elif not wading and id in ["sit_enter", "sit_exit"]:
		var seconds := SLOTS.pose_duration(_slot, ENTER_TIME if state == State.ENTER else EXIT_TIME)
		time = _sampler.duration * clampf(_elapsed / seconds, 0.0, 1.0)
	_sampler.sample_time(time)
	if wading:
		return
	if _slot.has("pose_steps"):
		amount = smoothstep(0.8, 1.0, amount)
	var tier: Dictionary = _slots.motions.seat_height_tiers[_slot.seat_height_tier]
	var foot_y: float = _slot.get("foot_support_y", _slot.get("support_floor_y", _slot.approach_pos.y))
	_sampler.fit_daily_seat(_slot.seat_pos, foot_y, tier.pelvis_above_seat_m,
		float(_slots.motions.floor_contact_clearance_m), amount)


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
