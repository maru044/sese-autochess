extends CharacterBody3D
## Movement and spring-arm camera from Prism Route's world_character_controller.gd.

signal respawned
signal signal_wave_requested
signal landed(impact_speed: float)
signal stride(point: Vector3, running: bool, landing: bool)
var _step_distance := 0.0
signal braked(travel: Vector2)

const SURFACE_MOTION := preload("res://scripts/surface_motion.gd")
const LOCOMOTION := preload("res://scripts/characters/lumine_locomotion.gd")
const TACTILE_POSER := preload("res://scripts/characters/lumine_tactile_poser.gd")
const MAX_WADING_SLOWDOWN := 0.14
const WADING_RESPONSE_SECONDS := 0.16
const DEFAULT_CAMERA_PITCH := -0.16
const CORPSE_DRAG_SPEED := 2.6
const CORPSE_TURN_SPEED := 9.0
const CORPSE_TURN_THRESHOLD := 0.34
const CORPSE_GRIP_OFFSET := Vector3(-0.24, 0.65, -0.34)
const SHARED_MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")

@export var walking_speed := 1.6
@export var running_speed := 4.2
@export var jump_speed := 7.0
@export var gravity_strength := 22.0
@export var surface_step_height := 0.18
@export var camera_min_distance := 0.45
@export var camera_max_distance := 10.0
@export var camera_min_pitch := -1.35
@export var camera_max_pitch := 1.25
@export var camera_pivot_height := 0.96
@export_range(0.01, 0.2, 0.005, "suffix:s") var camera_rotation_response_seconds := 0.07

@onready var visual: Node3D = $Visual
@onready var actor: LOCOMOTION = $Visual/Locomotion
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D

var respawn_transform := Transform3D.IDENTITY
var automation_enabled := false
var tactical_input_locked := false
var is_riding_amber := false
var _corpse_carry_mode: StringName
var _board_ots_support: Callable
var daily_walk_target := Vector3.INF
var test_move := Vector2.ZERO
var test_running := false
var test_jump := false
var dragging_camera := false
var jump_requested := false
var jump_time := 1.0
var landing_time := 0.0
var greeting := false
var water_surface: Callable
var _wading_speed_scale := 1.0
var corpse_dragging := false
var _corpse_drag_blend := 0.0
var _corpse_drag_bones: Dictionary = {}
var _corpse_grip_height := CORPSE_GRIP_OFFSET.y
var _camera_target_pitch := DEFAULT_CAMERA_PITCH
var _camera_yaw_remaining := 0.0
var _camera_angular_velocity := Vector2.ZERO
var _sensitivity := Vector2.ONE
var _smooth_camera := true
var _h_view: Dictionary = {}
var _tactile_poser: TACTILE_POSER
var _tactile_point := Vector3.INF


func apply_camera_settings(options: Dictionary) -> void:
	_sensitivity = Vector2(1, -1 if options.invert_y else 1) * float(options.sensitivity)
	_smooth_camera = options.smooth


func _ready() -> void:
	var startup := get_node_or_null("/root/DisplayStartup")
	if startup != null:
		apply_camera_settings(startup.settings.values)
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(48)
	_camera_target_pitch = camera_pivot.rotation.x
	spring_arm.add_excluded_object(get_rid())
	actor.animation_player.animation_finished.connect(_on_animation_finished)
	for bone in ["RightUpperArm", "RightLowerArm", "RightHand", "RightMiddleProximal"]:
		_corpse_drag_bones[bone] = actor.skeleton.find_bone(bone)
	actor.animation_player.mixer_applied.connect(_fit_corpse_drag_hand)


func set_tactical_input_locked(locked: bool) -> void:
	tactical_input_locked = locked
	if not locked:
		return
	dragging_camera = false
	jump_requested = false
	_camera_target_pitch = camera_pivot.rotation.x
	_camera_yaw_remaining = 0.0
	_camera_angular_velocity = Vector2.ZERO
	velocity.x = 0.0
	velocity.z = 0.0


func autonomous_invitation_context() -> Dictionary:
	var forward := visual.global_basis.z.slide(Vector3.UP).normalized()
	var available := not is_riding_amber and not tactical_input_locked and not dragging_camera and not corpse_dragging and not has_board_ots_pose() \
		and not _tactile_point.is_finite() and not is_h_performance_view_active() and not daily_walk_target.is_finite() \
		and actor.state == &"idle" and velocity.slide(Vector3.UP).length_squared() < 0.01
	return {"position": global_position, "approach": global_position + forward * 1.2, "available": available}


func set_tactile_contact(contact: Dictionary) -> void:
	var reaching: bool = contact.get("active", false) and not is_h_performance_view_active()
	_tactile_point = contact.point if reaching else Vector3.INF
	if reaching and not is_instance_valid(_tactile_poser):
		_tactile_poser = TACTILE_POSER.new()
		_tactile_poser.attach_to(actor, actor._rig.semantic_bones)
		_tactile_poser.set_process(false)
		actor.animation_player.mixer_applied.connect(_apply_tactile_pose)
	if is_instance_valid(_tactile_poser):
		_tactile_poser.set_contact(contact if reaching else {"active": false})


func _apply_tactile_pose() -> void:
	_tactile_poser._process(get_physics_process_delta_time())


func begin_board_ots_pose(support: Callable) -> bool:
	if corpse_dragging or tactical_input_locked or is_h_performance_view_active() or not support.is_valid():
		return false
	_board_ots_support = support
	return true


func end_board_ots_pose() -> void:
	_board_ots_support = Callable()


func has_board_ots_pose() -> bool:
	return _board_ots_support.is_valid()


func trigger_wave_signal() -> void:
	if corpse_dragging or has_board_ots_pose() or is_h_performance_view_active():
		return
	signal_wave_requested.emit()
	if is_physics_processing() and is_on_floor():
		greeting = true


func clear_wave_signal() -> void:
	greeting = false


func set_corpse_carry_mode(mode: StringName) -> void:
	_corpse_carry_mode = mode
	set_corpse_dragging(not mode.is_empty())


func set_corpse_dragging(active: bool) -> void:
	corpse_dragging = active
	if not active:
		_corpse_drag_blend = 0.0
		_corpse_grip_height = CORPSE_GRIP_OFFSET.y


static func corpse_grip_height(point: Vector3) -> float:
	var on_b1_stairs := point.y > 0.8 and point.y < 3.96 and point.z > 70.7
	return 0.80 if on_b1_stairs else CORPSE_GRIP_OFFSET.y


func corpse_drag_grip() -> Vector3:
	var offset := CORPSE_GRIP_OFFSET
	offset.y = _corpse_grip_height
	return visual.to_global(offset)


func _fit_corpse_drag_hand() -> void:
	if corpse_dragging:
		actor.skeleton.force_update_all_bone_transforms()
		if _corpse_carry_mode.is_empty():
			SHARED_MOTION.fit_drag_grip(actor.skeleton, _corpse_drag_bones, corpse_drag_grip())
		else:
			var shoulders := _corpse_carry_mode == &"ots"
			for side: String in ["Left", "Right"]:
				var sign_x := 1.0 if side == "Left" else -1.0
				var grip := Vector3(sign_x * 0.27, 0.94, 0.39)
				if shoulders:
					grip = Vector3(-0.24 + sign_x * 0.19, 1.12, 0.23)
				SHARED_MOTION._fit_palm(actor.skeleton, _corpse_drag_bones, side, visual.to_global(grip), visual.global_basis.z, 0.0)
	elif _board_ots_support.is_valid():
		actor.skeleton.force_update_all_bone_transforms()
		_board_ots_support.call()


func get_h_performance_model_path() -> String:
	if is_instance_valid(actor) and is_instance_valid(actor.character) and not actor.character.scene_file_path.is_empty():
		return actor.character.scene_file_path
	return LOCOMOTION.MODEL.resource_path


func is_h_performance_view_active() -> bool:
	return not _h_view.is_empty()


func begin_h_performance_view(target: Vector3) -> void:
	if _h_view.is_empty():
		_h_view = {
			"body": global_transform, "velocity": velocity, "visible": visual.visible,
			"physics": is_physics_processing(), "pivot": camera_pivot.transform,
			"arm_length": spring_arm.spring_length, "camera": get_viewport().get_camera_3d(),
		}
		set_physics_process(false)
		visual.hide()
		velocity = Vector3.ZERO
		jump_requested = false
		camera_pivot.rotation = Vector3(-0.25, 0.0, 0.0)
		_camera_target_pitch = camera_pivot.rotation.x
		_camera_yaw_remaining = 0.0
		_camera_angular_velocity = Vector2.ZERO
		spring_arm.spring_length = 3.2
	camera_pivot.global_position = target
	camera.make_current()


func end_h_performance_view() -> void:
	if _h_view.is_empty():
		return
	var previous := _h_view
	_h_view = {}
	global_transform = previous.body
	velocity = previous.velocity
	visual.visible = previous.visible
	camera_pivot.transform = previous.pivot
	spring_arm.spring_length = previous.arm_length
	_camera_target_pitch = camera_pivot.rotation.x
	_camera_yaw_remaining = 0.0
	_camera_angular_velocity = Vector2.ZERO
	dragging_camera = false
	set_physics_process(previous.physics)
	var previous_camera: Camera3D = previous.camera
	if is_instance_valid(previous_camera) and previous_camera.is_inside_tree():
		previous_camera.make_current()


func _process(delta: float) -> void:
	if tactical_input_locked:
		return
	var view := camera_pivot.rotation
	var error := Vector2(_camera_target_pitch - view.x, _camera_yaw_remaining)
	if error.is_zero_approx() and _camera_angular_velocity.is_zero_approx():
		return
	if not _smooth_camera:
		camera_pivot.rotation = Vector3(_camera_target_pitch, view.y + _camera_yaw_remaining, view.z)
		_camera_yaw_remaining = 0.0
		_camera_angular_velocity = Vector2.ZERO
		return

	# Advance the critically damped spring while carrying velocity between mouse events.
	var response := maxf(camera_rotation_response_seconds, 0.001)
	var decay := exp(-delta / response)
	var spring := error / response - _camera_angular_velocity
	var remaining := (error + spring * delta) * decay
	_camera_angular_velocity = (_camera_angular_velocity + spring * (delta / response)) * decay
	var step := error - remaining
	_camera_yaw_remaining = remaining.y
	view.y = wrapf(view.y + step.y, -PI, PI)
	var pitch := view.x + step.x
	var clamped_pitch := clampf(pitch, camera_min_pitch, camera_max_pitch)
	if clamped_pitch != pitch:
		_camera_angular_velocity.x = 0.0
	view.x = clamped_pitch
	camera_pivot.rotation = view


func _physics_process(delta: float) -> void:
	var movement := Vector2.ZERO
	var running := false
	if not tactical_input_locked:
		movement = test_move if automation_enabled else Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
		running = test_running if automation_enabled else Input.is_physical_key_pressed(KEY_SHIFT)
		if automation_enabled and test_jump:
			jump_requested = true
			test_jump = false
	if has_board_ots_pose():
		running = false
		greeting = false
	var was_grounded := is_on_floor()
	var jumped := false
	if jump_requested and was_grounded and not corpse_dragging and not has_board_ots_pose():
		velocity.y = jump_speed
		jump_time = 0.0
		landing_time = 0.0
		greeting = false
		jumped = true
	elif was_grounded:
		actor.check_foot_contacts()
		velocity.y = -0.5
	else:
		velocity.y -= gravity_strength * delta
	jump_requested = false
	jump_time += delta
	landing_time = maxf(0.0, landing_time - delta)
	var direction := camera_pivot.global_basis * Vector3(movement.x, 0.0, movement.y)
	direction.y = 0.0
	direction = direction.normalized() * minf(movement.length(), 1.0)
	if daily_walk_target.is_finite() and not tactical_input_locked:
		var approach := (daily_walk_target - global_position).slide(Vector3.UP)
		direction = approach.normalized() * clampf(approach.length() * 2.75, 0.20, 1.0)
		running = false
	_update_wading_speed(delta, was_grounded and not jumped)
	_corpse_drag_blend = move_toward(_corpse_drag_blend, float(corpse_dragging), delta * 5.0)
	var normal_speed := running_speed if running else walking_speed
	var desired := direction * lerpf(normal_speed, CORPSE_DRAG_SPEED, _corpse_drag_blend) * _wading_speed_scale
	var acceleration := 12.0 if was_grounded else 6.0
	var previous_travel := Vector2(velocity.x, velocity.z)
	if corpse_dragging:
		running = false
		if direction.length_squared() > 0.001:
			var target_yaw := atan2(direction.x, direction.z)
			if absf(angle_difference(visual.rotation.y, target_yaw)) > CORPSE_TURN_THRESHOLD:
				desired = Vector3.ZERO
				if previous_travel.length() <= acceleration * delta:
					visual.rotation.y = rotate_toward(visual.rotation.y, target_yaw, CORPSE_TURN_SPEED * delta)
	velocity.x = move_toward(velocity.x, desired.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, desired.z, acceleration * delta)
	if direction.length_squared() > 0.001:
		greeting = false
	var impact_speed := -velocity.y
	var start := global_position
	SURFACE_MOTION.move(self, delta, surface_step_height)
	var travel := (global_position - start).slide(Vector3.UP)
	if travel.length_squared() > 0.00000001:
		visual.rotation.y = atan2(travel.x, travel.z) if corpse_dragging else SHARED_MOTION.travel_yaw(visual.rotation.y, travel, delta, 12.0)
	elif _tactile_point.is_finite() and not corpse_dragging and not tactical_input_locked:
		var look := (_tactile_point - global_position).slide(Vector3.UP)
		if look.length_squared() > 0.0001:
			visual.rotation.y = lerp_angle(visual.rotation.y, atan2(look.x, look.z), 1.0 - exp(-12.0 * delta))
	if corpse_dragging:
		_corpse_grip_height = move_toward(_corpse_grip_height, corpse_grip_height(global_position), delta * 0.55)
	if not was_grounded and is_on_floor():
		landing_time = 0.22
		if impact_speed > 2.0:
			landed.emit(impact_speed)
	if not is_on_floor() or tactical_input_locked or is_riding_amber:
		_step_distance = 0
	elif not was_grounded and impact_speed > 2.0:
		_step_distance = 0
		stride.emit(global_position,running,true)
	else:
		var interval := 1.05 if running else 0.78
		_step_distance += travel.length()
		if _step_distance >= interval:
			_step_distance = fmod(_step_distance,interval)
			stride.emit(global_position,running,false)
	var speed := travel.length() / delta
	var brake_speed := running_speed * 0.65
	if (was_grounded and is_on_floor() and direction.is_zero_approx() and speed < brake_speed
			and previous_travel.length_squared() >= brake_speed * brake_speed):
		braked.emit(previous_travel)
	if jumped or not is_on_floor():
		actor.set_state(&"jump_start" if jump_time < 0.14 else &"jump_air")
	elif landing_time > 0.0:
		actor.set_state(&"jump_land")
	elif speed > 0.12:
		actor.set_state(&"run" if running else &"walk")
	elif greeting:
		actor.set_state(&"greet")
	else:
		actor.set_state(&"idle")
	if actor.state in [&"walk", &"run"]:
		var reference := running_speed if actor.state == &"run" else walking_speed
		var ratio := speed / reference
		actor.animation_player.speed_scale = ratio if corpse_dragging else clampf(ratio, 0.35, 1.35)
	else:
		actor.animation_player.speed_scale = 1.0
	if global_position.y < -25.0:
		reset_to_respawn()


func _update_wading_speed(delta: float, grounded: bool) -> void:
	var target_scale := 1.0
	if grounded and water_surface.is_valid():
		var water_level: float = water_surface.call(global_position)
		var depth := water_level - global_position.y
		target_scale -= MAX_WADING_SLOWDOWN * smoothstep(0.04, 0.85, depth)
	_wading_speed_scale = lerpf(_wading_speed_scale, target_scale, 1.0 - exp(-delta / WADING_RESPONSE_SECONDS))


func _on_animation_finished(animation: StringName) -> void:
	if animation == &"greet":
		greeting = false


func set_spawn(point: Vector3, heading: float) -> void:
	global_position = point
	rotation = Vector3.ZERO
	visual.rotation = Vector3(0.0, heading + PI, 0.0)
	camera_pivot.position = Vector3(0.0, camera_pivot_height, 0.0)
	_camera_target_pitch = DEFAULT_CAMERA_PITCH
	_camera_yaw_remaining = 0.0
	_camera_angular_velocity = Vector2.ZERO
	camera_pivot.rotation = Vector3(DEFAULT_CAMERA_PITCH, heading, 0.0)
	velocity = Vector3.ZERO
	_wading_speed_scale = 1.0
	respawn_transform = Transform3D(Basis(Vector3.UP, heading), point)
	jump_time = 1.0
	landing_time = 0.0
	jump_requested = false
	greeting = false
	actor.set_state(&"idle")
	_reset_springs.call_deferred()


func reset_to_respawn() -> void:
	set_spawn(respawn_transform.origin, respawn_transform.basis.get_euler().y)
	respawned.emit()


func _reset_springs() -> void:
	var controller := actor.character.find_child("VRMSpringBoneController", true, false) as VRMSpringBoneController
	var simulation := actor.skeleton.get_node_or_null("VRMSpringBoneSimulation")
	if controller and simulation:
		simulation.setup(controller.spring_bones, controller.collider_groups)
		simulation.active = true


func _unhandled_input(event: InputEvent) -> void:
	if is_h_performance_view_active():
		handle_camera_input(event)
		return
	if tactical_input_locked:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode if event.physical_keycode != 0 else event.keycode:
			KEY_SPACE: jump_requested = true
			KEY_R: reset_to_respawn()
			KEY_G: greeting = is_on_floor()
	handle_camera_input(event)


func handle_camera_input(event: InputEvent) -> void:
	if tactical_input_locked:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			dragging_camera = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			spring_arm.spring_length = clampf(spring_arm.spring_length + (0.25 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -0.25), camera_min_distance, camera_max_distance)
	if event is InputEventMouseMotion and dragging_camera:
		_camera_yaw_remaining -= event.relative.x * 0.004 * _sensitivity.x
		_camera_target_pitch = clampf(_camera_target_pitch - event.relative.y * 0.003 * _sensitivity.y, camera_min_pitch, camera_max_pitch)
