extends RefCounted
## Mounted only after the stage commits. Travel, assignment, and the player's
## spring arm keep their original ownership of movement and third person.
const PLAYER := preload("res://scripts/world_character_controller.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const BODY := preload("res://scripts/characters/lumine_view_body.gd")
const ORBIT_HINT := "Master 参演中 · 右键环绕 · 滚轮缩放 · H 指派 · Esc 结束"
const EYE_HINT := "Master 参演中 · 右键转动视角 · H 指派 · Esc 结束"

var button: UI.GlassButton
var eye_camera: Camera3D
var first_person := false
var body := BODY.new()
var _notice: Label
var _player: PLAYER
var _actor: MOTION
var _skel: Skeleton3D
var _head := -1
var _left := -1
var _right := -1
var _local_forward := Vector3.ZERO
var _angles := Vector2.ZERO
var _offset := Vector2.ZERO
var _drag := false
var _auto_pending := false
var _clear_frames := 0
var _last_eye := Vector3.INF
var _clearance := PhysicsShapeQueryParameters3D.new()


func _init(canvas: CanvasLayer, notice: Label) -> void:
	_notice = notice
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button = UI.button(canvas, "切至第一人称 [C]", Rect2(24, 88, 211, 48), toggle, 21, UI.FROST, false, 11)
	button.name = "MasterViewToggle"
	button.focus_mode = Control.FOCUS_NONE
	button.hide()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.045
	_clearance.shape = sphere


func begin(player: PLAYER) -> void:
	_player = player
	_auto_pending = true
	_clear_frames = 0
	_last_eye = Vector3.INF
	_offset = Vector2.ZERO
	_clearance.exclude = [player.get_rid()]
	_clearance.collision_mask = player.collision_mask
	_notice.text = ORBIT_HINT
	_notice.position = Vector2(24, 98)
	_notice.show()


func _mount(actor: MOTION) -> bool:
	if not is_instance_valid(actor) or not is_instance_valid(actor.skeleton):
		return false
	_actor = actor
	_skel = actor.skeleton
	_head = _skel.find_bone("Head")
	_left = _skel.find_bone("LeftEye")
	_right = _skel.find_bone("RightEye")
	if mini(_head, mini(_left, _right)) < 0:
		return false
	var head := _skel.get_bone_global_rest(_head)
	var eyes := (_skel.get_bone_global_rest(_left).origin + _skel.get_bone_global_rest(_right).origin) * 0.5
	_local_forward = head.basis.inverse() * (eyes - head.origin).slide(Vector3.UP).normalized()
	if _local_forward.is_zero_approx() or not body.prepare(actor.character, _skel, _head):
		return false
	eye_camera = Camera3D.new()
	eye_camera.name = "MasterEyeView"
	eye_camera.fov = 64.0
	eye_camera.near = 0.03
	eye_camera.far = _player.camera.far
	eye_camera.cull_mask = _player.camera.cull_mask
	_player.add_child(eye_camera)
	eye_camera.top_level = true
	return true


func _pose(delta: float) -> bool:
	if mini(_head, mini(_left, _right)) < 0 or maxi(_head, maxi(_left, _right)) >= _skel.get_bone_count():
		return false
	var head := _skel.global_transform * _skel.get_bone_global_pose(_head)
	var left := _skel.to_global(_skel.get_bone_global_pose(_left).origin)
	var right := _skel.to_global(_skel.get_bone_global_pose(_right).origin)
	var eye := (left + right) * 0.5
	var forward := (head.basis * _local_forward).normalized()
	if not eye.is_finite() or not forward.is_finite() or forward.is_zero_approx() \
			or left.distance_to(right) < 0.005 or eye.distance_to(head.origin) > 0.35:
		return false
	# No spring arm operates at the eye. Fail closed for walls at the eye,
	# between the head and eyes, or crossed by a moving camera.
	var space := _player.get_world_3d().direct_space_state
	_clearance.transform = Transform3D(Basis.IDENTITY, eye)
	if not space.intersect_shape(_clearance, 1).is_empty():
		return false
	var ray := PhysicsRayQueryParameters3D.create(head.origin, eye, _clearance.collision_mask, _clearance.exclude)
	ray.hit_from_inside = true
	if not space.intersect_ray(ray).is_empty():
		return false
	if first_person and _last_eye.is_finite() and _last_eye.distance_squared_to(eye) > 0.0004:
		ray.from = _last_eye
		if not space.intersect_ray(ray).is_empty():
			return false
	# Derive yaw/pitch from head direction, never inherit roll or eye saccades.
	var yaw := atan2(-forward.x, -forward.z)
	if absf(forward.y) > 0.98:
		yaw = _angles.x if _last_eye.is_finite() else atan2(-_actor.global_basis.z.x, -_actor.global_basis.z.z)
	var pitch := asin(clampf(forward.y, -1.0, 1.0)) - 0.14
	var mix := 1.0 - exp(-12.0 * delta) if _last_eye.is_finite() else 1.0
	_angles = Vector2(lerp_angle(_angles.x, yaw, mix), lerpf(_angles.y, pitch, mix))
	_last_eye = eye
	eye_camera.global_position = eye
	eye_camera.global_rotation = Vector3(clampf(_angles.y+_offset.y, -1.36, 1.31), _angles.x+_offset.x, 0)
	return true


func update(row: Dictionary, master_id: int, blocked: bool, delta: float) -> void:
	if not is_instance_valid(_player) or not row.get("ready", false):
		_orbit()
		button.hide()
		return
	var index: int = row.slots.find(master_id)
	var actor: MOTION = row.actors[index] if index >= 0 and index < row.actors.size() else null
	if _auto_pending and _actor == null and not _mount(actor):
		_auto_pending = false
	if not is_instance_valid(eye_camera) or not is_instance_valid(actor) or actor != _actor \
			or not is_instance_valid(_skel) or not is_instance_valid(body.source) or not is_instance_valid(body.proxy):
		_orbit()
		button.hide()
		return
	var current := _player.get_viewport().get_camera_3d()
	if current != _player.camera and current != eye_camera:
		_auto_pending = false
		_orbit()
		button.hide()
		_notice.hide()
		return
	var safe := actor.ready_for_review and actor.is_visible_in_tree() and _pose(delta)
	_clear_frames = mini(_clear_frames+1, 2) if safe else 0
	if not safe or (first_person and current != eye_camera):
		_orbit()
		_last_eye = Vector3.INF
	if blocked or _player.tactical_input_locked:
		_drag = false
		button.hide()
		_notice.hide()
		return
	_notice.show()
	button.visible = _clear_frames >= 2
	_notice.position = Vector2(250 if button.visible else 24, 98)
	if _auto_pending and button.visible:
		toggle()
	if first_person:
		body.sync()


func toggle() -> void:
	if not button.visible or not is_instance_valid(_player) or _player.tactical_input_locked or not is_instance_valid(eye_camera):
		return
	_auto_pending = false
	if first_person:
		_orbit()
		return
	if _clear_frames < 2 or not is_instance_valid(_skel) or not is_instance_valid(body.source) \
			or not is_instance_valid(body.proxy) or not _pose(0.0):
		return
	_player.dragging_camera = false
	# Freeze any unfinished third-person smoothing at the exact switch point.
	_player._camera_target_pitch = _player.camera_pivot.rotation.x
	_player._camera_yaw_remaining = 0.0
	_player._camera_angular_velocity = Vector2.ZERO
	body.set_first_person(true)
	eye_camera.make_current()
	first_person = true
	button.caption.text = "切至第三人称 [C]"
	_notice.text = EYE_HINT


func _orbit() -> void:
	_drag = false
	if not first_person:
		return
	first_person = false
	body.set_first_person(false)
	if is_instance_valid(eye_camera) and eye_camera.current and is_instance_valid(_player) and _player.camera.is_inside_tree():
		_player.camera.make_current()
	if is_instance_valid(button):
		button.caption.text = "切至第一人称 [C]"
	if is_instance_valid(_notice):
		_notice.text = ORBIT_HINT


func enter_assignment() -> void:
	# Marker picking and its original orbit controls must use the same camera.
	_orbit()
	button.hide()
	_notice.hide()


func input(event: InputEvent) -> bool:
	if not is_instance_valid(_player) or _player.tactical_input_locked:
		return false
	if button.visible and event is InputEventKey and event.pressed and not event.echo \
			and not event.is_command_or_control_pressed() and not event.alt_pressed and not event.shift_pressed \
			and (event.physical_keycode if event.physical_keycode else event.keycode) == KEY_C:
		toggle()
		return true
	if not first_person or not is_instance_valid(eye_camera) or not eye_camera.current:
		return false
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_drag = event.pressed
			return true
		return event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
	if event is InputEventMouseMotion and _drag:
		var movement: Vector2 = event.relative * _player._sensitivity
		_offset.x = clampf(_offset.x - movement.x * 0.004, -1.5, 1.5)
		_offset.y = clampf(_offset.y - movement.y * 0.003, -1.42, 1.42)
		return true
	return false


func finish() -> void:
	_orbit()
	body.dispose()
	if is_instance_valid(eye_camera):
		eye_camera.queue_free()
	if is_instance_valid(button):
		button.hide()
	if is_instance_valid(_notice):
		_notice.hide()
	eye_camera = null
	_actor = null
	_skel = null
	_player = null
	_auto_pending = false
