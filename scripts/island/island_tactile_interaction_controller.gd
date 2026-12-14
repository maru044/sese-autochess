extends Node3D

signal sound_contact(avatar: Node3D, actor: String)
signal sound_end
signal resident_contact_requested(id: int)
signal resident_contact_held(id: int, delta: float)
signal speech_contact_cue(kind: String, avatar: Node3D, source: Node, owner_id: int)
## Owns villa picking, the cursor, and the single active or sticky contact.

const TACTILE := preload("res://scripts/characters/tactile_interaction_component.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const PERFORMANCES := preload("res://scripts/island/island_h_interaction_controller.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const TACTILE_STICKY_TIME := 4.0
const RAY_REACH := 14.0
const ACQUIRE_REACH := 3.2
const RELEASE_REACH := 3.8
const PLAYER_REACH_HEIGHT := 0.95


class Target:
	var avatar: MOTION
	var source: Node
	var owner_id := 0
	var component: TACTILE
	var area_ids := PackedInt64Array()
	var saved_playback: Dictionary = {}
	var speech_held_seconds := 0.0
	var speech_hold_cued := false


var _player: PLAYER
var _home: HOME
var _sources: Array[Node] = []
var _ui_blocked: Callable
var _targets: Dictionary[int, Target] = {}
var _areas: Dictionary[int, Target] = {}
var _current: Target
var _hover: Target
var _sticky_remaining := 0.0
var _pointer := Vector2.ZERO
var _pointer_travel := 0.0
var _owns_cursor := false


func bind(player: PLAYER, home: HOME, phase: PHASE, sources: Array[Node], ui_blocked: Callable) -> void:
	_player = player
	_home = home
	_sources = sources
	_ui_blocked = ui_blocked
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 8
	phase.phase_changed.connect(_on_phase_changed)
	for source in _sources:
		if source.has_signal(&"tactile_pause_ended"):
			source.connect(&"tactile_pause_ended", _remove_source_targets.bind(source))
	_player.respawned.connect(interrupt)


func _on_phase_changed(_previous: int, _next: int, _day: int) -> void:
	interrupt()
	_hover = null
	_update_cursor()


func _remove_source_targets(source: Node) -> void:
	for key: int in _targets.keys():
		if _targets[key].source == source:
			_forget_target(key)
	_update_cursor()


func _blocked() -> bool:
	return (not is_instance_valid(_player) or _player.corpse_dragging
		or get_tree().paused or (_ui_blocked.is_valid() and _ui_blocked.call()))


func _sync_targets() -> void:
	var candidates := {}
	for source in _sources:
		if is_instance_valid(source):
			source.call("collect_tactile_targets", candidates)
	for key: int in _targets.keys():
		var target := _targets[key]
		if not is_instance_valid(target.avatar) or not candidates.has(target.avatar):
			_forget_target(key)
	for avatar: MOTION in candidates:
		if not avatar.ready_for_review or not is_instance_valid(avatar.skeleton) or avatar.is_queued_for_deletion():
			continue
		var key := avatar.get_instance_id()
		var row: Array = candidates[avatar]
		if _targets.has(key):
			var target := _targets[key]
			if target.source == row[0] and target.owner_id == int(row[1]):
				continue
			_forget_target(key)
		var target := Target.new()
		target.avatar = avatar
		target.source = row[0]
		target.owner_id = int(row[1])
		var component := TACTILE.new()
		component.externally_driven = true
		component.auto_drive_actor = false
		component.return_idle_clip = TACTILE.CLIP_IDLE
		add_child(component)
		component.set_physics_process(false)
		component.set_process_unhandled_input(false)
		component.setup(avatar, avatar.skeleton)
		target.component = component
		component.tactile_climax_started.connect(_on_speech_climax.bind(target))
		for area: Area3D in component.targets:
			var area_id := area.get_instance_id()
			target.area_ids.append(area_id)
			_areas[area_id] = target
		_targets[key] = target


func _forget_target(key: int) -> void:
	var target := _targets[key]
	if target == _current:
		interrupt()
	if target == _hover:
		_hover = null
	for area_id: int in target.area_ids:
		_areas.erase(area_id)
	var component := target.component
	if is_instance_valid(component):
		for area: Area3D in component.targets:
			if is_instance_valid(area):
				area.collision_layer = 0
		component.cleanup()
		component.queue_free()
	_targets.erase(key)


func _is_available(target: Target) -> bool:
	return (target != null and is_instance_valid(target.avatar) and target.avatar.is_visible_in_tree()
		and not target.avatar.is_queued_for_deletion() and is_instance_valid(target.source)
		and target.source.call("is_tactile_target", target.avatar, target.owner_id))


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player):
		return
	_sync_targets()
	_hover = null
	var camera := get_viewport().get_camera_3d()
	if not _areas.is_empty() and not _blocked() and camera != null:
		_pointer = _aim_point(get_viewport().get_mouse_position())
		_hover = _pick(_pointer, camera).get("target")
	_update_cursor()


func _aim_point(pointer: Vector2) -> Vector2:
	return get_viewport().get_visible_rect().get_center() if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else pointer


func _pick(pointer: Vector2, camera: Camera3D) -> Dictionary:
	if _areas.is_empty() or camera == null or not camera.is_inside_tree() or not get_viewport().get_visible_rect().has_point(pointer):
		return {}
	var origin := camera.project_ray_origin(pointer)
	var end := origin + camera.project_ray_normal(pointer) * RAY_REACH
	var query := PhysicsRayQueryParameters3D.create(origin, end, TACTILE.PICK_LAYER)
	query.collide_with_bodies = false
	query.collide_with_areas = true
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	var collider: Area3D = hit.get("collider") as Area3D
	if collider == null:
		return {}
	var target: Target = _areas.get(collider.get_instance_id())
	var player_reach := _player.global_position + Vector3.UP * PLAYER_REACH_HEIGHT
	if not _is_available(target) or player_reach.distance_squared_to(hit.position) > ACQUIRE_REACH * ACQUIRE_REACH:
		return {}
	var index := target.component.targets.find(collider)
	return {"target": target, "index": index, "point": hit.position} if index >= 0 else {}


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _press_at(_aim_point(event.position), get_viewport().get_camera_3d()):
			get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _current == null or _current.component.held < 0:
		return
	if event is InputEventMouseMotion:
		_pointer = _aim_point(event.position)
		_pointer_travel += event.relative.length()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release_button()
		get_viewport().set_input_as_handled()


func has_contact_session() -> bool:
	return _current != null


func get_resident_contact_progress() -> Dictionary:
	var id := get_contact_resident_id()
	if id <= 0 or not is_instance_valid(_current.component):
		return {}
	return {"id": id, "arousal": _current.component.arousal, "climax": _current.component._climax_timer > 0.1}


func get_contact_resident_id() -> int:
	if _current != null and (_current.source == _home or _current.source is PERFORMANCES):
		return _current.owner_id
	return 0


func _press_at(pointer: Vector2, camera: Camera3D) -> bool:
	if _blocked():
		return false
	var hit := _pick(pointer, camera)
	if hit.is_empty():
		return false
	var target: Target = hit.target
	if _current != target:
		interrupt()
		if target.source == _home or target.source is PERFORMANCES:
			var id := target.owner_id
			var staged_pair: bool = target.source is PERFORMANCES and target.source.is_autonomous_performer(target.avatar, id)
			var kind := target.component.target_kinds[int(hit.index)]
			resident_contact_requested.emit(id)
			if staged_pair and not _is_available(target):
				_sync_targets()
				var avatar := _home.autonomous_avatar(id)
				# The original ray already took over the staged role. Consume it
				# even when the returning resident is now outside reach.
				if avatar == null:
					return true
				target = _targets.get(avatar.get_instance_id())
				if not _is_available(target):
					return true
				var zone := target.component.target_kinds.find(kind)
				if zone < 0:
					return true
				var point := target.component.targets[zone].global_position
				if point.distance_to(_player.global_position + Vector3.UP * PLAYER_REACH_HEIGHT) > ACQUIRE_REACH \
						or point.distance_to(camera.project_ray_origin(pointer)) > RAY_REACH:
					return true
				hit.index = zone
				hit.point = point
		_current = target
		if target.source == _home:
			target.component.auto_drive_actor = _home.begin_tactile_hold(target.owner_id, target.avatar)
		else:
			# Shop pedestal & 14:00 Tick-pause standing units also play full kk_aibu_* reactions;
			# H performers keep their H clip (auto_drive_actor = false).
			target.component.auto_drive_actor = not (target.source is PERFORMANCES)
			if target.component.auto_drive_actor and not target.avatar.motion_resource.is_empty():
				var avatar := target.avatar
				target.saved_playback = {"motion": avatar.motion_resource, "time": avatar.time,
					"face": avatar.expression_driver.get_last_weights() if avatar.expression_driver != null else {}}
				avatar.set_meta("tactile_active", true)
	_pointer = pointer
	_pointer_travel = 0.0
	_sticky_remaining = TACTILE_STICKY_TIME
	target.component.begin_external_grab(int(hit.index), hit.point, camera, pointer)
	sound_contact.emit(target.avatar,str(target.owner_id))
	_player.set_tactile_contact(target.component.get_active_contact_point())
	_update_cursor()
	return true


func _on_speech_climax(target: Target) -> void:
	if _current == target:
		sound_contact.emit(target.avatar,str(target.owner_id))
		speech_contact_cue.emit("tactile_climax", target.avatar, target.source, target.owner_id)


func _release_button() -> void:
	if _current == null or _current.component.held < 0:
		return
	sound_end.emit()
	_current.component.release_external()
	_sticky_remaining = TACTILE_STICKY_TIME
	_player.set_tactile_contact({})
	_update_cursor()


func _process(delta: float) -> void:
	if _blocked():
		interrupt()
		_hover = null
		_update_cursor()
		return
	if _current == null:
		return
	var target := _current
	if not _is_available(target) or _player.global_position.distance_squared_to(target.avatar.global_position) > RELEASE_REACH * RELEASE_REACH:
		interrupt()
		return
	var component := target.component
	if component.auto_drive_actor and target.source == _home and _home.tactile_resident_id != target.owner_id:
		interrupt()
		return
	if component.held < 0:
		_sticky_remaining = maxf(0.0, _sticky_remaining - delta)
		if _sticky_remaining <= 0.0:
			interrupt()
			return
	if component.auto_drive_actor and target.source == _home:
		_home.face_tactile_player(target.owner_id, _player.global_position, delta)
	component.step_external(delta, _pointer, _pointer_travel)
	var resident_id := get_contact_resident_id()
	if component.held >= 0:
		if resident_id != 0:
			resident_contact_held.emit(resident_id, delta)
		target.speech_held_seconds += delta
		if not target.speech_hold_cued and target.speech_held_seconds >= 1.2:
			target.speech_hold_cued = true
			speech_contact_cue.emit("tactile_hold", target.avatar, target.source, target.owner_id)
	_pointer_travel = 0.0
	_player.set_tactile_contact(component.get_active_contact_point())


func interrupt() -> void:
	if _current == null:
		return
	sound_end.emit()
	var target := _current
	_current = null
	target.speech_held_seconds = 0.0
	target.speech_hold_cued = false
	_sticky_remaining = 0.0
	_pointer_travel = 0.0
	if is_instance_valid(target.component):
		target.component.end_external_session()
		if is_instance_valid(target.avatar):
			var avatar := target.avatar
			avatar.remove_meta("tactile_active")
			if not target.saved_playback.is_empty():
				var saved := target.saved_playback
				avatar.begin_pose_blend()
				avatar.set_motion(saved.motion, false, false)
				avatar.sample_time(float(saved.time))
				avatar.apply_pose_blend(0.0)
				if avatar.expression_driver != null:
					avatar.expression_driver.apply_weights(saved.face)
		target.saved_playback.clear()
	if is_instance_valid(_home) and target.source == _home:
		_home.end_tactile_hold(target.owner_id)
	if is_instance_valid(_player):
		_player.set_tactile_contact({})
	_update_cursor()


func _update_cursor() -> void:
	if _current != null and _current.component.held >= 0:
		_owns_cursor = true
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
	elif _is_available(_hover):
		_owns_cursor = true
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	elif _owns_cursor:
		_owns_cursor = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_hover = null
		interrupt()
		_update_cursor()


func _exit_tree() -> void:
	_hover = null
	interrupt()
	for key: int in _targets.keys():
		_forget_target(key)
	_update_cursor()
