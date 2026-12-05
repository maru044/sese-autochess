class_name AutochessHomeResidents
extends Node3D

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const WALK := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A05.tres")

enum ResidentState { HOME_IDLE, HOME_WALK, MARCH_TO_BOARD, ON_BOARD_READY }

const NO_CELL := Vector2i(-1, -1)
const BOARD_GATE := 26
const CACHE_LIMIT := 20
const WALK_SPEED := 1.65
const IDLE_SAMPLE_INTERVAL := 1.0 / 30.0
const L1_ORIGIN := Vector3(51.2, 0.0, 51.2)

# Surveyed floor and clearance points in the authored island. The east aisle
# crosses the shop frontage before joining the promenade outside the dining room.
const WAYPOINTS := [
	Vector3(66.2, 4.0, 58.0), Vector3(63.4, 4.0, 57.8), Vector3(69.5, 4.0, 58.0),
	Vector3(62.6, 4.0, 55.9), Vector3(64.0, 4.0, 55.0), Vector3(66.0, 4.0, 55.0),
	Vector3(68.2, 4.0, 55.0), Vector3(72.0, 4.0, 58.0), Vector3(74.15, 4.0, 58.2),
	Vector3(74.25, 4.0, 60.2), Vector3(74.3, 4.0, 62.0), Vector3(74.2, 4.0, 64.0),
	Vector3(74.2, 4.0, 66.0), Vector3(74.2, 4.0, 68.0), Vector3(74.2, 4.0, 70.0),
	Vector3(74.8, 4.0, 71.8), Vector3(75.1, 4.0, 73.4), Vector3(74.2, 4.0, 74.5),
	Vector3(72.0, 4.0, 74.45), Vector3(69.8, 4.0, 74.45), Vector3(67.5, 4.0, 74.5),
	Vector3(65.5, 4.0, 74.5), Vector3(63.6, 4.0, 74.5),
	Vector3(66.2, 4.0, 58.43), Vector3(66.2, 3.876, 58.6), Vector3(66.2, 3.446, 59.2),
	Vector3(66.2, 3.455, 60.4), Vector3(61.3, 4.0, 57.8), Vector3(61.3, 4.0, 56.3),
	Vector3(63.4, 4.0, 58.15), Vector3(61.3, 4.0, 58.15),
]
const PATHS := [
	[0, 1, 29, 30, 27, 28, 3, 4, 5, 6],
	[0, 2, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22],
	[0, 23, 24, 25, BOARD_GATE],
]
const HOME_SLOTS := [1, 2, 7, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22]


class Resident:
	var char_id := ""
	var star := 1
	var state := ResidentState.HOME_IDLE
	var cell := NO_CELL
	var position := Vector3.ZERO
	var yaw := 0.0
	var home_slot := -1
	var graph_anchor := -1
	var route: Array[Vector3] = []
	var idle_remaining := 0.0
	var walk_elapsed := 0.0


class Actor:
	var instance_id := 0
	var char_id := ""
	var anchor: Node3D
	var avatar: MOTION
	var label: Label3D


@export var headless_logic_only := false

var _shop: SHOP
var _phase: DAY_PHASE
var _courtyard: COURTYARD
var _board_view: BOARD_VIEW
var _residents: Dictionary = {}
var _actors: Array[Actor] = []
var _active: Dictionary = {}
var _failed_assets: Dictionary = {}
var _loading_id := 0
var _loading_path := ""
var _idle_sample_elapsed := 0.0
var _battle_owns_board_actors := false
var _routes := AStar3D.new()
var _point_ids: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func bind(shop: SHOP, courtyard: COURTYARD, board_view: BOARD_VIEW, day_phase: DAY_PHASE) -> void:
	_shop = shop
	_courtyard = courtyard
	_board_view = board_view
	_phase = day_phase
	_rng.seed = 15973
	_build_routes()
	_shop.board_changed.connect(_sync_owned)
	_shop.state_changed.connect(_sync_owned)
	_phase.phase_changed.connect(_on_phase_changed)
	_sync_owned()


func get_resident_count() -> int:
	return _residents.size()


func get_resident_state(instance_id: int) -> int:
	var resident: Resident = _residents.get(instance_id)
	return resident.state if resident != null else -1


func get_resident_position(instance_id: int) -> Vector3:
	var resident: Resident = _residents.get(instance_id)
	return resident.position if resident != null else Vector3.INF


func complete_board_arrivals_immediately() -> void:
	if _shop == null or not _phase.is_board_live_phase():
		return
	for id in _residents:
		var resident: Resident = _residents[id]
		if resident.cell == NO_CELL:
			continue
		if resident.state == ResidentState.ON_BOARD_READY:
			_publish_arrival(id, resident)
		else:
			_arrive_on_board(id, resident)


func take_board_actors_for_battle(active: bool) -> void:
	_battle_owns_board_actors = active
	for id in _active:
		_update_actor_pose(id, _residents[id], 0.0)


func get_battle_actor(instance_id: int) -> Dictionary:
	var actor: Actor = _active.get(instance_id)
	if actor == null:
		return {}
	return {"anchor": actor.anchor, "avatar": actor.avatar}


func has_battle_actor_failed(instance_id: int) -> bool:
	var resident: Resident = _residents.get(instance_id)
	return resident == null or _failed_assets.has(resident.char_id)


func update_battle_position(instance_id: int, position: Vector3) -> void:
	var resident: Resident = _residents.get(instance_id)
	if resident != null:
		resident.position = position


func step_logic(delta: float) -> void:
	if _shop == null or delta <= 0.0 or not is_finite(delta):
		return
	for id in _residents:
		_step_resident(id, _residents[id], delta)


func _build_routes() -> void:
	for i in WAYPOINTS.size():
		var point := _courtyard.to_global(WAYPOINTS[i] - L1_ORIGIN)
		_routes.add_point(i, point)
		_point_ids[point] = i
	for path in PATHS:
		for i in range(1, path.size()):
			_routes.connect_points(path[i - 1], path[i])


func _sync_owned() -> void:
	var owned := {}
	for unit in _shop.bench:
		owned[int(unit.instance_id)] = unit
	for unit in _shop.board:
		owned[int(unit.instance_id)] = unit
	for id in _residents.keys():
		if not owned.has(id):
			_residents.erase(id)
			_board_view.set_unit_arrived_on_board(id, false)
			_release_actor(id)
	for id in owned:
		var unit: Dictionary = owned[id]
		var resident: Resident = _residents.get(id)
		if resident == null:
			resident = _spawn_resident(id, String(unit.char_id))
		resident.star = int(unit.star)
		var previous := resident.cell
		resident.cell = Vector2i(unit.x, unit.y) if unit.has("x") else NO_CELL
		_reconcile_assignment(id, resident, previous != resident.cell)
		_update_actor_pose(id, resident, 0.0)


func _spawn_resident(id: int, char_id: String) -> Resident:
	var resident := Resident.new()
	resident.char_id = char_id
	for slot in HOME_SLOTS:
		if _home_slot_free(slot, id):
			resident.home_slot = slot
			break
	assert(resident.home_slot >= 0, "There must be more home waypoints than owned units.")
	resident.graph_anchor = resident.home_slot
	resident.position = _routes.get_point_position(resident.home_slot)
	resident.yaw = _rng.randf_range(-PI, PI)
	_start_idle(resident)
	_residents[id] = resident
	return resident


func _on_phase_changed(_old_phase: int, new_phase: int, _day_index: int) -> void:
	_sync_owned()
	if new_phase == DAY_PHASE.Phase.BATTLE:
		complete_board_arrivals_immediately()


func _reconcile_assignment(id: int, resident: Resident, cell_changed: bool) -> void:
	var must_deploy := _phase.is_board_live_phase() and resident.cell != NO_CELL
	var is_deploying := resident.state in [ResidentState.MARCH_TO_BOARD, ResidentState.ON_BOARD_READY]
	if must_deploy and (not is_deploying or cell_changed):
		_board_view.set_unit_arrived_on_board(id, false)
		resident.home_slot = -1
		if _phase.get_phase() == DAY_PHASE.Phase.BATTLE:
			_arrive_on_board(id, resident)
		else:
			resident.state = ResidentState.MARCH_TO_BOARD
			_route_to(resident, BOARD_GATE, _courtyard.grid_to_world(resident.cell.x, resident.cell.y))
	elif not must_deploy and is_deploying:
		_board_view.set_unit_arrived_on_board(id, false)
		_start_home_walk(id, resident, false)


func _step_resident(id: int, resident: Resident, delta: float) -> void:
	var remaining := delta
	while remaining > 0.00001:
		if resident.state == ResidentState.ON_BOARD_READY:
			return
		if resident.state == ResidentState.HOME_IDLE:
			var waited := minf(remaining, resident.idle_remaining)
			resident.idle_remaining -= waited
			remaining -= waited
			if resident.idle_remaining <= 0.00001:
				_start_home_walk(id, resident, true)
			continue
		if resident.route.is_empty():
			if resident.state == ResidentState.MARCH_TO_BOARD:
				_arrive_on_board(id, resident)
			else:
				_start_idle(resident)
			continue

		var target := resident.route[0]
		var direction := target - resident.position
		var travel_time := direction.length() / WALK_SPEED
		var spent := minf(travel_time, remaining)
		if travel_time > 0.00001:
			var angle := atan2(direction.x, direction.z)
			resident.yaw = lerp_angle(resident.yaw, angle, 1.0 - exp(-9.0 * spent))
			resident.position = resident.position.lerp(target, spent / travel_time)
			resident.walk_elapsed += spent
		remaining -= spent
		if spent >= travel_time:
			resident.position = target
			resident.route.pop_front()
			resident.graph_anchor = int(_point_ids.get(target, resident.graph_anchor))
			if resident.route.is_empty():
				if resident.state == ResidentState.MARCH_TO_BOARD:
					_arrive_on_board(id, resident)
				else:
					_start_idle(resident)


func _arrive_on_board(id: int, resident: Resident) -> void:
	resident.route.clear()
	resident.graph_anchor = BOARD_GATE
	resident.position = _courtyard.grid_to_world(resident.cell.x, resident.cell.y)
	var forward := _courtyard.grid_to_world(resident.cell.x, SHOP.BOARD_SIZE - 1) - resident.position
	resident.yaw = atan2(forward.x, forward.z)
	resident.state = ResidentState.ON_BOARD_READY
	resident.walk_elapsed = 0.0
	_update_actor_pose(id, resident, 0.0)
	_publish_arrival(id, resident)


func _publish_arrival(id: int, resident: Resident) -> void:
	var battle_started := _phase.get_phase() == DAY_PHASE.Phase.BATTLE
	if resident.state == ResidentState.ON_BOARD_READY and (headless_logic_only or _active.has(id) or battle_started):
		_board_view.set_unit_arrived_on_board(id, true)


func _start_idle(resident: Resident) -> void:
	resident.state = ResidentState.HOME_IDLE
	resident.walk_elapsed = 0.0
	resident.idle_remaining = _rng.randf_range(4.0, 10.0)


func _start_home_walk(id: int, resident: Resident, wandering: bool) -> void:
	var closest := -1
	var closest_distance := INF
	var nearby: Array[int] = []
	for slot in HOME_SLOTS:
		if slot == resident.home_slot or not _home_slot_free(slot, id):
			continue
		var point := _routes.get_point_position(slot)
		var distance := resident.position.distance_to(point)
		if distance < closest_distance:
			closest = slot
			closest_distance = distance
		if distance >= 1.4 and distance <= 7.0:
			nearby.append(slot)
	if wandering and not nearby.is_empty():
		closest = nearby[_rng.randi_range(0, nearby.size() - 1)]
	if closest < 0:
		_start_idle(resident)
		return
	resident.home_slot = closest
	resident.state = ResidentState.HOME_WALK
	_route_to(resident, closest)


func _home_slot_free(slot: int, id: int) -> bool:
	var point := _routes.get_point_position(slot)
	for other in _residents:
		if other == id:
			continue
		var resident: Resident = _residents[other]
		if resident.home_slot == slot or resident.position.distance_squared_to(point) < 0.45 * 0.45:
			return false
	return true


func _route_to(resident: Resident, target_node: int, destination := Vector3.INF) -> void:
	resident.route.clear()
	# Reverse the current cleared segment if a home or ramp trip is interrupted.
	# Once on the glass, new cell targets can be reached directly across the board.
	if not (resident.graph_anchor == BOARD_GATE and target_node == BOARD_GATE and destination.is_finite()):
		for id in _routes.get_id_path(resident.graph_anchor, target_node):
			var point := _routes.get_point_position(id)
			if not point.is_equal_approx(resident.position):
				resident.route.append(point)
	if destination.is_finite():
		resident.route.append(destination)


func _process(delta: float) -> void:
	if headless_logic_only or _shop == null:
		return
	step_logic(delta)
	_poll_actor_load()
	_idle_sample_elapsed += delta
	var pose_step := 0.0
	if _idle_sample_elapsed >= IDLE_SAMPLE_INTERVAL:
		var remainder := fmod(_idle_sample_elapsed, IDLE_SAMPLE_INTERVAL)
		pose_step = _idle_sample_elapsed - remainder
		_idle_sample_elapsed = remainder
	var camera := get_viewport().get_camera_3d()
	for id in _active:
		var resident: Resident = _residents[id]
		var visible_pose := camera == null or camera.is_position_in_frustum(resident.position + Vector3.UP)
		_update_actor_pose(id, resident, pose_step if visible_pose else 0.0)


func _update_actor_pose(id: int, resident: Resident, idle_delta: float) -> void:
	var actor: Actor = _active.get(id)
	if actor == null:
		return
	if _battle_owns_board_actors and resident.cell != NO_CELL:
		actor.label.hide()
		return
	actor.anchor.global_position = resident.position
	actor.anchor.global_rotation.y = resident.yaw
	actor.label.visible = resident.state == ResidentState.ON_BOARD_READY
	var stars := "★".repeat(resident.star)
	if actor.label.text != stars:
		actor.label.text = stars
	var walking := resident.state in [ResidentState.HOME_WALK, ResidentState.MARCH_TO_BOARD]
	var motion_path: String = WALK.resource_path if walking else IDLE.resource_path
	if actor.avatar.motion_resource != motion_path:
		actor.avatar.set_motion(motion_path, false)
	if walking:
		var pose := fmod(resident.walk_elapsed, actor.avatar.duration)
		if not is_equal_approx(actor.avatar.time, pose):
			actor.avatar.sample_time(pose)
	elif idle_delta > 0.0:
		actor.avatar.sample_time(fmod(actor.avatar.time + idle_delta, actor.avatar.duration))


func _poll_actor_load() -> void:
	if not _loading_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_loading_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var model: PackedScene
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			model = ResourceLoader.load_threaded_get(_loading_path) as PackedScene
		var id := _loading_id
		_loading_path = ""
		_loading_id = 0
		if _residents.has(id):
			var resident: Resident = _residents[id]
			var actor := _create_actor(resident.char_id, model)
			if actor != null:
				_activate_actor(id, resident, actor)
			else:
				_failed_assets[resident.char_id] = true
				push_error("Could not prepare home resident " + resident.char_id)
		return
	for id in _residents:
		if _active.has(id):
			continue
		var resident: Resident = _residents[id]
		if _failed_assets.has(resident.char_id):
			continue
		var actor := _cached_actor(resident.char_id)
		if actor != null:
			_activate_actor(id, resident, actor)
			return
		var path: String = _shop.get_unit_config(resident.char_id).vrm_path
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			_failed_assets[resident.char_id] = true
			push_error("Could not request home resident " + resident.char_id)
			return
		_loading_path = path
		_loading_id = id
		return


func _activate_actor(id: int, resident: Resident, actor: Actor) -> void:
	actor.instance_id = id
	_active[id] = actor
	_touch(actor)
	actor.anchor.global_position = resident.position
	actor.anchor.global_rotation.y = resident.yaw
	_update_actor_pose(id, resident, 0.0)
	actor.anchor.show()
	_publish_arrival(id, resident)


func _release_actor(id: int) -> void:
	var actor: Actor = _active.get(id)
	if actor == null:
		return
	actor.anchor.hide()
	actor.instance_id = 0
	_active.erase(id)
	_touch(actor)


func _cached_actor(char_id: String) -> Actor:
	for index in range(_actors.size() - 1, -1, -1):
		var actor := _actors[index]
		if actor.instance_id == 0 and actor.char_id == char_id:
			return actor
	return null


func _touch(actor: Actor) -> void:
	_actors.erase(actor)
	_actors.append(actor)


func _create_actor(char_id: String, model: PackedScene) -> Actor:
	if model == null:
		return null
	if _actors.size() >= CACHE_LIMIT:
		var victim: Actor
		for actor in _actors:
			if actor.instance_id == 0:
				victim = actor
				break
		if victim == null:
			return null
		_actors.erase(victim)
		_detach_meshes(victim.anchor)
		victim.anchor.queue_free()

	var anchor := Node3D.new()
	anchor.name = "Resident_" + char_id
	anchor.hide()
	add_child(anchor, true)
	var avatar := MOTION.new()
	avatar.preview_model = model
	avatar.motion_resource = IDLE.resource_path
	avatar.preview_pose_only = true
	avatar.horizontal_motion_enabled = false
	anchor.add_child(avatar)
	if not avatar.ready_for_review:
		_detach_meshes(anchor)
		anchor.queue_free()
		return null
	avatar.position.y = float(_shop.get_unit_config(char_id).sole_offset)
	MTOON.apply(avatar.character, char_id, true)
	for mesh: MeshInstance3D in avatar.character.find_children("*", "MeshInstance3D", true, false):
		for layer in [16, 17, 18]:
			mesh.set_layer_mask_value(layer, true)

	var label := Label3D.new()
	label.name = "StarRank"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 54
	label.outline_size = 10
	label.pixel_size = 0.006
	label.modulate = Color("#ffe59b")
	label.outline_modulate = Color("#21323e")
	label.position = Vector3(0.0, 0.27, 0.52)
	label.hide()
	anchor.add_child(label)
	var actor := Actor.new()
	actor.char_id = char_id
	actor.anchor = anchor
	actor.avatar = avatar
	actor.label = label
	_actors.append(actor)
	return actor


func _exit_tree() -> void:
	for actor in _actors:
		if is_instance_valid(actor.anchor):
			_detach_meshes(actor.anchor)


func _detach_meshes(anchor: Node3D) -> void:
	anchor.hide()
	for mesh: MeshInstance3D in anchor.find_children("*", "MeshInstance3D", true, false):
		mesh.mesh = null