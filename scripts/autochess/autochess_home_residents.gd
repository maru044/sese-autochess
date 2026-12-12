class_name AutochessHomeResidents
extends Node3D

signal h_performance_borrow_changed
signal enemy_guest_entered
signal autonomous_control_revoked(id: int)

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const WEAPON := preload("res://scripts/autochess/autochess_weapon_attachment.gd")
const DAILY := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const TRANSITION := DAILY.TRANSITION
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const RUN := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A06.tres")
const WALK := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A05.tres")

enum ResidentState { HOME_IDLE, HOME_WALK, MARCH_TO_BOARD, ON_BOARD_READY, DAILY_WALK, DAILY_ENTER, DAILY_OCCUPY, DAILY_EXIT }

const NO_CELL := Vector2i(-1, -1)
const BOARD_GATE := 26
const CACHE_LIMIT := 28
const ENEMY_VISITOR_BASE := 2_000_000_000
const WEST_ENTRY_LINK := 27
# Local to WestEntryGarden. Follow the Main Approach treads and go around the threshold planter.
const WEST_ENTRY_PATH := [
	Vector3(5.335, 4.02, 6.853), Vector3(6.325, 4.03, 7.773),
	Vector3(7.35, 4.03, 8.16), Vector3(9.64, 4.0, 8.0),
]
const SHOP_AISLE_X := 23.0
const STAR_PULSE_TIME := 0.6
const PARKED_LIMIT := 2
const WALK_SPEED := TRANSITION.WALK_SPEED
const DAILY_RESERVATION_GRACE := 5.0
# First choose a venue, not one lottery ticket per chair. Public rests and
# outdoor visits coexist without a fixed headcount in any one room.
const LEISURE_MORNING := {
	"lounge": 1.10, "west_garden": 1.28, "connector": 0.82, "rainforest": 1.65,
	"northwest_walk": 0.68, "guest_suites": 0.46, "seabar": 0.58,
	"round_pool": 0.36, "spa": 0.22, "spectator": 0.38,
}
const LEISURE_AFTERNOON := {
	"lounge": 0.90, "west_garden": 1.15, "connector": 0.52, "rainforest": 1.52,
	"northwest_walk": 0.72, "guest_suites": 2.42, "seabar": 0.62,
	"round_pool": 1.78, "spa": 1.05, "spectator": 0.41,
}
const OUTDOOR_REVISIT_SECONDS := 48.0
const GUEST_PUBLIC_ZONE_WEIGHTS := {"lounge": 1.75, "west_garden": 1.07, "connector": 0.99}
const DAILY_GRAPH := {
	# Keep the west entrance corridor clear of the threshold planter.
	31: Vector3(59.65, 4.0, 58.90), 32: Vector3(58.25, 4.0, 58.6),
	33: Vector3(57.6, 4.0, 60.2), 34: Vector3(57.45, 4.0, 61.5),
	35: Vector3(57.47, 4.0, 62.7), 36: Vector3(57.13, 4.0, 63.7),
	37: Vector3(57.1, 4.0, 63.75), 38: Vector3(56.63, 4.0, 65.5),
	39: Vector3(56.17, 4.0, 67.74), 40: Vector3(56.04, 4.0, 68.55),
	41: Vector3(70.84, 4.0, 55.95), 42: Vector3(62.5, 4.0, 75.62),
	43: Vector3(61.92, 4.0, 77.15), 44: Vector3(62.08, 4.0, 78.6),
	45: Vector3(63.08, 4.0, 79.15), 46: Vector3(65.15, 4.0, 79.08),
	47: Vector3(67.2, 4.0, 79.09), 48: Vector3(68.85, 4.0, 78.88),
	50: Vector3(73.98, 4.0, 73.12), 51: Vector3(74.12, 7.8, 72.66),
	52: Vector3(75.96, 7.8, 71.46), 53: Vector3(76.58, 7.8, 70.36),
	54: Vector3(76.75, 7.8, 69.24), 55: Vector3(74.089, 7.8, 69.228),
	57: Vector3(74.259, 8.03, 68.741),
	58: Vector3(74.465, 8.25, 67.957), 59: Vector3(74.6, 8.25, 67.0),
	60: Vector3(71.3, 4.0, 76.91), 61: Vector3(70.39, 4.0, 77.63),
	62: Vector3(69.52, 4.0, 78.48), 63: Vector3(69.43, 4.0, 75.77),
	64: Vector3(70.25, 4.0, 54.94), 66: Vector3(60.73, 4.0, 56.43),
	67: Vector3(74.30, 7.8, 71.95),
}
const DAILY_PATHS := [
	[27, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40], [7, 41, 64], [28, 66],
	[22, 42, 43, 44, 45, 46, 47, 48, 62, 61, 60, 19], [20, 63, 60], [16, 50],
	[51, 67, 52, 53, 54], [52, 55, 57, 58, 59],
]
const SPIRAL := [
	Vector3(73.839, 4.106, 72.889), Vector3(73.689, 4.301, 72.588),
	Vector3(73.447, 4.496, 72.355), Vector3(73.132, 4.701, 72.193),
	Vector3(72.781, 4.905, 72.158), Vector3(72.453, 5.099, 72.231),
	Vector3(72.168, 5.295, 72.41), Vector3(71.935, 5.5, 72.676),
	Vector3(71.816, 5.704, 73.009), Vector3(71.814, 5.9, 73.345),
	Vector3(71.909, 6.095, 73.667), Vector3(72.116, 6.299, 73.954),
	Vector3(72.41, 6.503, 74.15), Vector3(72.735, 6.698, 74.233),
	Vector3(73.071, 6.894, 74.218), Vector3(73.399, 7.098, 74.087),
	Vector3(73.66, 7.302, 73.849), Vector3(73.82, 7.497, 73.553),
	Vector3(73.894, 7.659, 73.282),
]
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
	var revived_today := false
	var char_id := ""
	var star := 1
	var state := ResidentState.HOME_IDLE
	var cell := NO_CELL
	var position := Vector3.ZERO
	var yaw := 0.0
	var home_slot := -1
	var graph_anchor := -1
	var route: Array[Vector3] = []
	var entry_points: Array[Vector3] = []
	var waiting_for_actor := false
	var star_pulse := 0.0
	var idle_remaining := 0.0
	var walk_elapsed := 0.0
	var daily_id := ""
	var daily_token := 0
	var daily_time := 0.0
	var daily_duration := 0.0
	var daily_transition: TRANSITION
	var daily_motion := ""
	var daily_previous := ""
	var previous_leisure_zone := ""
	var previous_guest_zone := ""
	var next_scenic_at := 0.0
	var lunch_finished := false
	var rest_spa_finished := false


const CONTROL_AUTONOMOUS := &"autonomous_h"
const CONTROL_F_MENU := &"f_menu"
const CONTROL_FOLLOWER := &"follower"
const CONTROL_F_STAGE := &"f_stage"
const CONTROL_SIGNAL := &"signal"
const SIGNAL_RUN_SPEED := 3.8
const EXHIBIT := preload("res://scripts/autochess/autochess_actor_exhibit.gd")


class AutonomousWalk:
	var owner: StringName
	var direct := false
	var destination := Vector3.INF
	var route := PackedVector3Array()
	var water_access := PackedVector3Array()
	var water_steps_passed := 0
	var route_ready := false
	var moved := false
	var stride := 0.0
	var gait_speed := 0.0
	var running := false


class Actor:
	var instance_id := 0
	var char_id := ""
	var anchor: Node3D
	var avatar: MOTION
	var label: Label3D
	var weapon: WEAPON
	var weapon_group: StringName
	var walkoff_blend := 0.0


@export var headless_logic_only := false
var spa_recovery_has_priority := false
var _f_zone_bounds:Dictionary = {}

var _shop: SHOP
var _phase: DAY_PHASE
var _daily: DAILY
var _courtyard: COURTYARD
var _west_entry: Node3D
var _board_view: BOARD_VIEW
var _residents: Dictionary = {}
var _enemy_visitors: Dictionary[int, Dictionary] = {}
var _enemy_arrivals: Array[int] = []
var _arrival_delay := 0.0
var _arrival_rng := RandomNumberGenerator.new()
var _actors: Array[Actor] = []
var _active: Dictionary = {}
var _h_performance_borrowed: Dictionary = {}
var _spa_recovery_borrowed: Dictionary = {}
var _spa_recovery_seated: Dictionary = {}
var _failed_assets: Dictionary = {}
var _loading_id := 0
var _loading_path := ""
var _idle_sample_elapsed := 0.0
var _battle_owns_board_actors := false
var _held_board_actor := 0
var tactile_resident_id := 0
var _autonomous_control: Dictionary[int, AutonomousWalk] = {}
var _board_exhibits: Dictionary[int, EXHIBIT] = {}
var _routes := AStar3D.new()
var _point_ids: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _leisure_elapsed := 0.0
var _leisure_last_visit: Dictionary = {}


func bind(shop: SHOP, courtyard: COURTYARD, board_view: BOARD_VIEW, day_phase: DAY_PHASE,
		daily: DAILY = null, west_entry: Node3D = null) -> void:
	_shop = shop
	_courtyard = courtyard
	_west_entry = west_entry if west_entry != null else courtyard
	_arrival_rng.seed = 73603
	_board_view = board_view
	_phase = day_phase
	_rng.seed = 15973
	_daily = daily
	_build_routes()
	if _daily != null:
		_daily.set_phase(_phase.get_clock_text())
		_daily.vacate_requested.connect(_daily_vacated)
	_shop.transaction_finished.connect(_daily_transaction)
	_shop.state_changed.connect(_sync_owned)
	_phase.phase_changed.connect(_on_phase_changed)
	_sync_owned()
	_sync_enemy_visitors()


func get_resident_count() -> int:
	return _residents.size() - _enemy_visitors.size()


static func enemy_visitor_id(enemy_id: int) -> int:
	return ENEMY_VISITOR_BASE - enemy_id


func get_enemy_visitors(entered_only := false) -> Array[Dictionary]:
	var visitors: Array[Dictionary] = []
	for id in _enemy_visitors:
		if not entered_only or _residents[id].entry_points.is_empty():
			visitors.append(_enemy_visitors[id].duplicate(true))
	return visitors


func adopt_postbattle_enemy_visitor(row: Dictionary, position: Vector3, yaw: float, avatar: MOTION = null) -> void:
	if _phase.get_phase() != DAY_PHASE.Phase.POST_BATTLE_REST:
		return
	var enemy_id := int(row.enemy_id)
	var id := enemy_visitor_id(enemy_id)
	if _enemy_visitors.has(id):
		return
	var config := _shop.get_unit_config(row.char_id)
	var resident := Resident.new()
	resident.char_id = row.char_id
	resident.star = int(row.get("star", 1))
	resident.position = position
	resident.yaw = yaw
	resident.graph_anchor = _spa_route_node(position)
	resident.cell = NO_CELL
	resident.rest_spa_finished = true
	resident.revived_today = bool(row.get("revived_today", false))
	resident.idle_remaining = _rng.randf_range(0.4, 1.4)
	_enemy_visitors[id] = {
		"instance_id": id, "enemy_id": enemy_id, "char_id": resident.char_id,
		"display_name": config.display_name, "vrm_path": row.vrm_path,
		"star": resident.star, "deployed": false, "enemy_guest": true,
	}
	_residents[id] = resident
	if is_instance_valid(avatar):
		var actor := _create_actor(resident.char_id, null, avatar)
		if actor != null:
			_activate_actor(id, resident, actor)


func _sync_enemy_visitors() -> void:
	var phase := _phase.get_phase()
	if phase < DAY_PHASE.Phase.ENEMY_ARRIVAL or phase > DAY_PHASE.Phase.BATTLE:
		_clear_enemy_visitors()
		return
	if _enemy_visitors.is_empty():
		var wave := _board_view.get_enemy_wave()
		for i in wave.size():
			var row := wave[i]
			var id := enemy_visitor_id(int(row.instance_id))
			var config := _shop.get_unit_config(row.char_id)
			_enemy_visitors[id] = {
				"instance_id": id, "enemy_id": int(row.instance_id), "char_id": row.char_id,
				"display_name": config.display_name, "vrm_path": config.vrm_path,
				"star": int(row.star), "deployed": false, "enemy_guest": true,
			}
			var resident := Resident.new()
			resident.char_id = row.char_id
			resident.star = int(row.star)
			resident.cell = Vector2i(row.x, row.y)
			_residents[id] = resident
			_stage_enemy_entry(resident, i, false)
			_enemy_arrivals.append(id)
	if phase != DAY_PHASE.Phase.ENEMY_ARRIVAL:
		for i in _enemy_arrivals.size():
			var id: int = _enemy_arrivals.pop_front()
			var resident: Resident = _residents[id]
			_stage_enemy_entry(resident, i, true)
			resident.waiting_for_actor = not _active.has(id)
			_update_actor_pose(id, resident, 0.0)
		_arrival_delay = 0.0
	for id in _enemy_visitors:
		_enemy_visitors[id].deployed = _phase.is_board_live_phase()
		_reconcile_assignment(id, _residents[id], false)


func _stage_enemy_entry(resident: Resident, order: int, inside: bool) -> void:
	var path: Array[Vector3] = []
	for point: Vector3 in WEST_ENTRY_PATH:
		path.append(_west_entry.to_global(point))
	var forward := (path[1] - path[0]).slide(Vector3.UP).normalized()
	var lateral := Vector3.UP.cross(forward) * ((float(order % 3) - 1.0) * 0.33)
	path[0] += lateral
	path[1] += lateral
	path[2] += lateral * 0.6
	if inside:
		var rank := floorf(float(order) / 3.0)
		resident.position = path[2].lerp(path[3] + lateral * 0.6, 0.1 + 0.25 * rank)
		var toward_hall := path[3] - resident.position
		resident.yaw = atan2(toward_hall.x, toward_hall.z)
		resident.entry_points = [path[3]]
	else:
		resident.position = path[0]
		resident.yaw = atan2(forward.x, forward.z)
		resident.entry_points = [path[1], path[2], path[3]]
	resident.entry_points.append(_routes.get_point_position(WEST_ENTRY_LINK))
	resident.graph_anchor = WEST_ENTRY_LINK
	resident.state = ResidentState.HOME_WALK
	_route_to(resident, WEST_ENTRY_LINK)


func _step_enemy_arrivals(delta: float) -> void:
	if _enemy_arrivals.is_empty():
		return
	_arrival_delay = maxf(0.0, _arrival_delay - delta)
	if _arrival_delay > 0.0:
		return
	# Warm the queued VRMs before dispatch so I/O cannot bunch up visible arrivals.
	if not headless_logic_only:
		for waiting: int in _enemy_arrivals:
			if not _active.has(waiting) and not _failed_assets.has(_residents[waiting].char_id):
				return
	var id: int = _enemy_arrivals.pop_front()
	var resident: Resident = _residents[id]
	_arrival_delay = _arrival_rng.randf_range(1.0, 1.6)
	_update_actor_pose(id, resident, 0.0)


func _clear_enemy_visitors() -> void:
	_enemy_arrivals.clear()
	_arrival_delay = 0.0
	for id in _enemy_visitors:
		_revoke_autonomous_control(id)
		end_tactile_hold(id)
		_interrupt_daily(id, _residents[id])
		_h_performance_borrowed.erase(id)
		_residents.erase(id)
		var actor: Actor = _active.get(id)
		if actor != null:
			_active.erase(id)
			_actors.erase(actor)
			_hide_weapon(actor)
			_detach_meshes(actor.anchor)
			actor.anchor.queue_free()
		_board_view.set_unit_arrived_on_board(int(_enemy_visitors[id].enemy_id), false)
	_enemy_visitors.clear()


func _plan_id(resident_id: int) -> int:
	return ENEMY_VISITOR_BASE - resident_id if resident_id > ENEMY_VISITOR_BASE else resident_id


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


func is_h_performance_borrowed(instance_id: int) -> bool:
	return _h_performance_borrowed.has(instance_id)


func set_h_performance_borrowed(instance_id: int, borrowed: bool, autonomous := false) -> void:
	if borrowed and not _residents.has(instance_id):
		return
	if borrowed == _h_performance_borrowed.has(instance_id):
		return
	if borrowed:
		if not autonomous:
			_revoke_autonomous_control(instance_id)
		end_tactile_hold(instance_id)
		_interrupt_daily(instance_id, _residents[instance_id])
		_h_performance_borrowed[instance_id] = true
	else:
		_h_performance_borrowed.erase(instance_id)
	var actor: Actor = _active.get(instance_id)
	if actor != null:
		if borrowed:
			_hide_weapon(actor)
		var hidden := borrowed or bool(_spa_recovery_borrowed.get(instance_id, false))
		actor.anchor.visible = not hidden
		actor.anchor.process_mode = Node.PROCESS_MODE_DISABLED if hidden else Node.PROCESS_MODE_INHERIT
		if not borrowed:
			_update_actor_pose(instance_id, _residents[instance_id], 0.0)
	h_performance_borrow_changed.emit()


func is_spa_recovery_borrowed(id: int) -> bool:
	return _spa_recovery_borrowed.has(id)


func set_spa_recovery_borrowed(id: int, borrowed: bool, hide_resident := true) -> bool:
	var resident: Resident = _residents.get(id)
	if resident == null or (borrowed and is_h_performance_borrowed(id)):
		return false
	if borrowed:
		_revoke_autonomous_control(id)
		end_tactile_hold(id)
		_interrupt_daily(id, resident)
		_spa_recovery_borrowed[id] = hide_resident
	else:
		_spa_recovery_borrowed.erase(id)
	var actor: Actor = _active.get(id)
	if actor != null:
		if borrowed:
			_hide_weapon(actor)
		var hidden := is_h_performance_borrowed(id) or bool(_spa_recovery_borrowed.get(id, false))
		actor.anchor.visible = not hidden
		actor.anchor.process_mode = Node.PROCESS_MODE_DISABLED if hidden else Node.PROCESS_MODE_INHERIT
		if not borrowed:
			_update_actor_pose(id, resident, 0.0)
	return true


func get_spa_recovery_avatar(id: int) -> MOTION:
	var actor: Actor = _active.get(id)
	return actor.avatar if actor != null and _spa_recovery_borrowed.get(id, true) == false else null


func stage_spa_recovery_resident(id: int, point: Vector3, yaw: float, walk_time: float, walking: bool,
		grip := Vector3.INF, pose_delta := 1.0 / 30.0) -> void:
	var resident: Resident = _residents.get(id)
	if resident == null or not _spa_recovery_borrowed.has(id):
		return
	resident.position = point
	resident.yaw = yaw
	var actor: Actor = _active.get(id)
	if actor == null or _spa_recovery_borrowed[id]:
		return
	actor.anchor.global_position = point
	actor.anchor.global_rotation.y = yaw
	actor.label.hide()
	if pose_delta <= 0.0:
		return
	var path: String = WALK.resource_path if walking else IDLE.resource_path
	if actor.avatar.motion_resource != path:
		actor.avatar.begin_pose_blend()
		actor.avatar.set_motion(path, false, false)
	actor.avatar.sample_time(fposmod(walk_time, actor.avatar.duration))
	if grip.is_finite():
		actor.avatar.fit_drag_hand(grip)
	actor.avatar.apply_pose_blend(pose_delta)


func seat_spa_recovery_resident(id: int, slot_id: String) -> bool:
	if not assign_daily_slot(id, slot_id, true):
		return false
	var resident: Resident = _residents[id]
	var row: Dictionary = _daily.slots[slot_id]
	if not _daily.occupy(id, resident.daily_token):
		_interrupt_daily(id, resident)
		return false
	_spa_recovery_seated[id] = true
	resident.state = ResidentState.DAILY_OCCUPY
	resident.position = TRANSITION.occupied_position(row)
	resident.daily_transition = null
	resident.yaw = row.facing_yaw
	resident.daily_time = 0.0
	resident.daily_duration = _rng.randf_range(24.0, 40.0)
	resident.daily_motion = "sit_talk" if id % 3 == 0 else "sit_idle"
	_update_actor_pose(id, resident, 0.0)
	return true


func return_spa_recovery_resident(id: int) -> void:
	var resident: Resident = _residents.get(id)
	var borrowed := _spa_recovery_borrowed.has(id)
	var seated := _spa_recovery_seated.erase(id)
	if resident == null or (not borrowed and not seated):
		return
	_interrupt_daily(id, resident)
	set_spa_recovery_borrowed(id, false)
	resident.graph_anchor = _spa_route_node(resident.position)
	_start_home_walk(id, resident, false)


func spa_route(from: Vector3, to: Vector3) -> PackedVector3Array:
	var path := _routes.get_point_path(_spa_route_node(from), _spa_route_node(to))
	if not path.is_empty() and from.is_equal_approx(path[0]):
		path.remove_at(0)
	if path.is_empty() or not to.is_equal_approx(path[-1]):
		path.append(to)
	return path


func follower_at_route_node(point:Vector3) -> bool:
	return _point_ids.has(point)

func follower_location_zone(id:int) -> String:
	if _daily == null or not autonomous_is_occupying_furniture(id):
		return ""
	return str(_daily.slots.get(get_daily_slot(id),{}).get("zone_id",""))

func follower_location_zone_at(pos:Vector3) -> String:
	if _daily == null:
		return ""
	var floor_id := "B1" if pos.y < 2.2 else ("L2" if pos.y >= 6.5 else "L1")
	if _f_zone_bounds.is_empty():
		for slot:Dictionary in _daily.slots.values():
			var floor_zones:Dictionary = _f_zone_bounds.get_or_add(slot.floor_id,{})
			var p:Vector3=slot.seat_pos
			var a:Vector3=slot.approach_pos
			var rect:Rect2=floor_zones.get(slot.zone_id,Rect2(Vector2(p.x,p.z),Vector2.ZERO))
			floor_zones[slot.zone_id]=rect.expand(Vector2(p.x,p.z)).expand(Vector2(a.x,a.z))
	var q:=Vector2(pos.x,pos.z)
	var best:="";var best_score:=INF
	var zones:Dictionary=_f_zone_bounds.get(floor_id,{})
	for name:String in zones:
		var bounds:Rect2=zones[name]
		if not bounds.grow(1.1).has_point(q):continue
		var closest:=q.clamp(bounds.position,bounds.end)
		var score:=q.distance_to(closest)+q.distance_to(bounds.get_center())*.015
		if score<best_score:
			best=name;best_score=score
	return best


func spa_route_point(id: int) -> Vector3:
	return _routes.get_point_position(id)


func _spa_route_node(point: Vector3) -> int:
	var local := _courtyard.to_local(point) + L1_ORIGIN
	if local.y >= 2.2 and local.y < 3.76 and Rect2(59.0, 59.65, 14.5, 14.1).has_point(Vector2(local.x, local.z)):
		return BOARD_GATE
	if local.y < 1.0:
		return 391
	return _routes.get_closest_point(point)


func collect_tactile_targets(into: Dictionary) -> void:
	for id: int in _active:
		var actor: Actor = _active[id]
		if is_tactile_target(actor.avatar, id):
			into[actor.avatar] = [self, id]


func is_tactile_target(avatar: MOTION, id: int) -> bool:
	var actor: Actor = _active.get(id)
	var resident: Resident = _residents.get(id)
	return (resident != null and actor != null and actor.avatar == avatar and actor.anchor.is_visible_in_tree()
		and id not in _enemy_arrivals and not is_h_performance_borrowed(id) and not is_spa_recovery_borrowed(id)
		and not (_phase.is_board_live_phase() and resident.cell != NO_CELL))


func begin_tactile_hold(id: int, avatar: MOTION) -> bool:
	if not is_tactile_target(avatar, id):
		return false
	var resident: Resident = _residents[id]
	if resident.state not in [ResidentState.HOME_IDLE, ResidentState.HOME_WALK, ResidentState.DAILY_WALK, ResidentState.MARCH_TO_BOARD, ResidentState.ON_BOARD_READY]:
		return false
	tactile_resident_id = id
	return true


func face_tactile_player(id: int, point: Vector3, delta: float) -> void:
	if id != tactile_resident_id or not _active.has(id):
		return
	var resident: Resident = _residents[id]
	var direction := (point - resident.position).slide(Vector3.UP)
	if direction.length_squared() > 0.0001:
		resident.yaw = lerp_angle(resident.yaw, atan2(direction.x, direction.z), 1.0 - exp(-9.0 * delta))
		_active[id].anchor.global_rotation.y = resident.yaw


func end_tactile_hold(id: int) -> void:
	if id == tactile_resident_id:
		tactile_resident_id = 0


func speech_actor(id: int) -> Dictionary:
	var resident: Resident = _residents.get(id)
	var actor: Actor = _active.get(id)
	if resident == null or actor == null or not actor.avatar.is_visible_in_tree():
		return {}
	var config := _shop.get_unit_config(resident.char_id)
	var daily: Dictionary = _daily.slots.get(resident.daily_id, {}) if _daily != null else {}
	var is_dining: bool = resident.state == ResidentState.DAILY_OCCUPY and daily.get("activity_type") == "dine"
	var pool_recovery := _spa_recovery_seated.has(id) and resident.state == ResidentState.DAILY_OCCUPY
	var can_watch := resident.state in [ResidentState.HOME_IDLE, ResidentState.HOME_WALK, ResidentState.DAILY_WALK] \
		and not _autonomous_control.has(id) and not is_spa_recovery_borrowed(id) and id != tactile_resident_id
	return {"actor_id": str(id), "char_id": resident.char_id, "name": config.get("display_name", resident.char_id),
		"faction": "enemy" if _enemy_visitors.has(id) else "ally", "avatar": actor.avatar,
		"class_id": String(config.get("class_id", "")),
		"on_board": resident.state == ResidentState.ON_BOARD_READY,
		"zone_id": daily.get("zone_id", "l1_hall" if resident.position.y >= 3.0 and resident.position.y < 6.0 else ""),
		"bystander": can_watch, "dining": is_dining, "spa_seated": pool_recovery}


func collect_speech_residents(into: Array[Dictionary]) -> void:
	for id: int in _active:
		var row := speech_actor(id)
		if not row.is_empty():
			into.append(row)


func autonomous_roster() -> Dictionary:
	var roster := {}
	for id: int in _residents:
		var resident: Resident = _residents[id]
		var config := _shop.get_unit_config(resident.char_id)
		var guest := _enemy_visitors.has(id)
		var staged := not is_spa_recovery_borrowed(id) and (headless_logic_only or _active.has(id)) and id not in _enemy_arrivals
		var ready := staged and not is_h_performance_borrowed(id) and id != tactile_resident_id
		ready = ready and resident.entry_points.is_empty() and not resident.waiting_for_actor
		ready = ready and resident.state not in [ResidentState.MARCH_TO_BOARD, ResidentState.ON_BOARD_READY, ResidentState.DAILY_ENTER, ResidentState.DAILY_EXIT]
		if resident.state == ResidentState.DAILY_OCCUPY:
			var activity: String = _daily.slots[resident.daily_id].activity_type
			ready = ready and activity in ["sit", "dine", "stand_railing", "stand_bar", "stand_view"]
		roster[id] = {"instance_id": id, "char_id": resident.char_id, "vrm_path": config.vrm_path,
			"faction": "enemy" if guest else "ally", "position": resident.position,
			"display_name": config.display_name, "star": resident.star, "revived_today": resident.revived_today,
			"deployed": resident.cell != NO_CELL and _phase.is_board_live_phase(),
			"present": staged, "eligible": ready, "autonomous": owns_resident_control(id, CONTROL_AUTONOMOUS),
			"control_owner": resident_control_owner(id)}
	return roster


func autonomous_avatar(id: int) -> MOTION:
	var actor: Actor = _active.get(id)
	return actor.avatar if actor != null else null


func autonomous_is_seated(id: int) -> bool:
	var resident: Resident = _residents.get(id)
	return resident != null and resident.state == ResidentState.DAILY_OCCUPY and _daily != null \
		and _daily.slots[resident.daily_id].activity_type in ["sit", "dine", "pool_sit", "lie"]


func autonomous_is_occupying_furniture(id: int) -> bool:
	var resident: Resident = _residents.get(id)
	return resident != null and resident.state == ResidentState.DAILY_OCCUPY and _daily != null \
		and _daily.slots.has(resident.daily_id)


func resident_control_owner(id: int) -> StringName:
	var walk: AutonomousWalk = _autonomous_control.get(id)
	return walk.owner if walk != null else &""


func owns_resident_control(id: int, owner: StringName) -> bool:
	return resident_control_owner(id) == owner


func begin_autonomous_control(id: int, owner := CONTROL_AUTONOMOUS) -> bool:
	var resident: Resident = _residents.get(id)
	if resident == null or owner.is_empty() or is_spa_recovery_borrowed(id) or is_h_performance_borrowed(id) or id == tactile_resident_id:
		return false
	if resident.state in [ResidentState.ON_BOARD_READY, ResidentState.MARCH_TO_BOARD] or id in _enemy_arrivals:
		return false
	var existing := resident_control_owner(id)
	if not existing.is_empty():
		return existing == owner
	var walk := AutonomousWalk.new()
	walk.owner = owner
	_autonomous_control[id] = walk
	if owner == CONTROL_FOLLOWER and resident.daily_token > 0:
		_exit_daily(id, resident)
	return true


func take_follower_signal_lease(id: int) -> bool:
	var walk: AutonomousWalk = _autonomous_control.get(id)
	if walk == null or walk.owner != CONTROL_FOLLOWER or id == tactile_resident_id:
		return false
	walk.owner = CONTROL_SIGNAL
	return true


func is_facing_resident_target(id: int, target: Vector3) -> bool:
	var resident: Resident = _residents.get(id)
	if resident == null:
		return false
	var direction := (target - resident.position).slide(Vector3.UP)
	return direction.length_squared() <= 0.0001 or absf(angle_difference(resident.yaw, atan2(direction.x, direction.z))) < 0.18


func can_walk_to_f_stage(id: int) -> bool:
	var resident: Resident = _residents.get(id)
	return (resident != null and id != tactile_resident_id and not is_h_performance_borrowed(id)
		and not is_spa_recovery_borrowed(id) and id not in _enemy_arrivals and resident.entry_points.is_empty()
		and resident.state not in [ResidentState.MARCH_TO_BOARD, ResidentState.ON_BOARD_READY]
		and resident_control_owner(id) != CONTROL_F_STAGE)


func begin_f_stage_walk(id: int) -> bool:
	if not can_walk_to_f_stage(id):
		return false
	var walk: AutonomousWalk = _autonomous_control.get(id)
	if walk != null and walk.owner in [CONTROL_F_MENU, CONTROL_FOLLOWER]:
		walk.owner = CONTROL_F_STAGE
		return true
	return begin_autonomous_control(id, CONTROL_F_STAGE)


func end_autonomous_control(id: int, owner := CONTROL_AUTONOMOUS) -> void:
	var walk: AutonomousWalk = _autonomous_control.get(id)
	if walk == null or walk.owner != owner:
		return
	_autonomous_control.erase(id)
	var resident: Resident = _residents.get(id)
	if resident == null:
		return
	if walk.moved:
		resident.graph_anchor = _spa_route_node(resident.position)
		resident.route.clear()
		resident.home_slot = -1
		_start_idle(resident)
		resident.idle_remaining = 0.25
		if walk.water_steps_passed > 0 and not resident.position.is_equal_approx(walk.water_access[0]):
			var exit := walk.water_access.slice(0, walk.water_steps_passed)
			exit.reverse()
			resident.entry_points.assign(exit)
			resident.graph_anchor = _spa_route_node(walk.water_access[0])
			resident.state = ResidentState.HOME_WALK
			_route_to(resident, resident.graph_anchor)
	_update_actor_pose(id, resident, 0.0)


func _revoke_autonomous_control(id: int) -> void:
	if _autonomous_control.has(id):
		var owner := resident_control_owner(id)
		autonomous_control_revoked.emit(id)
		end_autonomous_control(id, owner)


func autonomous_water_access(anchor: Dictionary) -> PackedVector3Array:
	if _daily == null or anchor.get("anchor_type") not in ["pool_shallow_water", "pool_deep_edge"]:
		return PackedVector3Array()
	var seat := "spa_soak_01" if anchor.floor_id == "B1" else "round_pool_soak_01"
	var points: PackedVector3Array = _daily.slots.get(seat, {}).get("pose_steps", PackedVector3Array())
	return points.slice(0, -1)


func set_autonomous_destination(id: int, destination: Vector3,
		water_access: PackedVector3Array = PackedVector3Array(), owner := CONTROL_AUTONOMOUS,
		direct := false) -> void:
	var walk: AutonomousWalk = _autonomous_control.get(id)
	if walk == null or walk.owner != owner or walk.destination.is_equal_approx(destination):
		return
	var resident: Resident = _residents[id]
	walk.destination = destination
	walk.direct = direct and water_access.is_empty() and resident.daily_token == 0
	walk.water_access = water_access
	walk.water_steps_passed = 0
	walk.route_ready = false
	if resident.daily_token > 0:
		_exit_daily(id, resident)


func step_autonomous_walk(id: int, delta: float, owner := CONTROL_AUTONOMOUS) -> bool:
	var walk: AutonomousWalk = _autonomous_control.get(id)
	if walk == null or walk.owner != owner or not walk.destination.is_finite() or is_h_performance_borrowed(id):
		return false
	var resident: Resident = _residents[id]
	if resident.state == ResidentState.DAILY_EXIT:
		_step_daily(id, resident, delta)
		_update_actor_pose(id, resident, 0.0, true, delta, true)
		return false
	if not walk.route_ready:
		if walk.direct:
			walk.route = PackedVector3Array([walk.destination])
		elif walk.water_access.is_empty():
			walk.route = spa_route(resident.position, walk.destination)
		else:
			walk.route = spa_route(resident.position, walk.water_access[0])
			walk.route.append_array(walk.water_access.slice(1))
			walk.route.append(walk.destination)
		walk.route_ready = true
	var speed := WALK_SPEED
	var distance_left := speed * delta
	var walked := false
	while distance_left > 0.00001 and not walk.route.is_empty():
		var target := walk.route[0]
		var direction := target - resident.position
		var length := direction.length()
		var travel := minf(length, distance_left)
		if length > 0.00001:
			resident.yaw = MOTION.travel_yaw(resident.yaw, direction, travel / speed, 9.0)
			resident.position += direction * (travel / length)
			walk.stride += travel / speed
			walked = true
		distance_left -= travel
		if travel >= length:
			resident.position = target
			walk.water_steps_passed = maxi(walk.water_steps_passed, walk.water_access.find(target) + 1)
			walk.route.remove_at(0)
	walk.moved = walk.moved or walked
	_sample_autonomous_walk(id, walked, delta, false)
	return walk.route.is_empty()


func face_autonomous_target(id: int, point: Vector3, delta: float, owner := CONTROL_AUTONOMOUS) -> void:
	var resident: Resident = _residents.get(id)
	if resident == null or not owns_resident_control(id, owner):
		return
	var direction := (point - resident.position).slide(Vector3.UP)
	if direction.length_squared() > 0.0001:
		resident.yaw = lerp_angle(resident.yaw, atan2(direction.x, direction.z), 1.0 - exp(-9.0 * delta))
	var actor: Actor = _active.get(id)
	if actor != null:
		actor.anchor.global_rotation.y = resident.yaw


func step_follower_motion(id: int, next_pos: Vector3, look_target: Vector3, walking: bool, delta: float,
		owner := CONTROL_FOLLOWER) -> void:
	var walk: AutonomousWalk = _autonomous_control.get(id)
	var resident: Resident = _residents.get(id)
	if walk == null or walk.owner != owner or resident == null or is_h_performance_borrowed(id) or id == tactile_resident_id:
		return
	if resident.state == ResidentState.DAILY_EXIT:
		if owner == CONTROL_FOLLOWER:
			_step_daily(id, resident, delta)
			_update_actor_pose(id, resident, 0.0, true, delta, true)
		return
	if resident.state in [ResidentState.DAILY_ENTER, ResidentState.DAILY_OCCUPY] or not next_pos.is_finite():
		return
	var moved := (next_pos - resident.position).slide(Vector3.UP)
	var taking_steps := walking and moved.length_squared() > 0.000001
	resident.position = next_pos
	var look_dir := moved if taking_steps else (look_target - resident.position).slide(Vector3.UP)
	if look_dir.length_squared() > 0.0004:
		resident.yaw = lerp_angle(resident.yaw, atan2(look_dir.x, look_dir.z), 1.0 - exp(-9.0 * delta))
	if taking_steps:
		var actual_speed := moved.length() / maxf(delta, 0.0001)
		walk.gait_speed = lerpf(walk.gait_speed, actual_speed, 1.0 - exp(-12.0 * delta))
		if walk.running and walk.gait_speed < 2.65:
			walk.running = false
		elif not walk.running and walk.gait_speed > 3.15:
			walk.running = true
		walk.stride += moved.length() / (3.9 if walk.running else WALK_SPEED)
	else:
		walk.running = false
		walk.gait_speed = 0.0
	walk.moved = walk.moved or moved.length_squared() > 0.000001
	_sample_autonomous_walk(id, taking_steps, delta, walk.running)


func _sample_autonomous_walk(id: int, walking: bool, delta: float, running := false) -> void:
	var actor: Actor = _active.get(id)
	if actor == null:
		return
	var resident: Resident = _residents[id]
	actor.anchor.global_position = resident.position
	actor.anchor.global_rotation.y = resident.yaw
	var avatar := actor.avatar
	var clip: Animation = (RUN if running else WALK) if walking else IDLE
	if avatar.motion_resource != clip.resource_path:
		avatar.begin_pose_blend()
		avatar.set_motion(clip.resource_path, false, false)
	var clock := _autonomous_control[id].stride if walking else avatar.time + delta
	avatar.sample_time(fposmod(clock, avatar.duration))
	avatar.apply_pose_blend(delta)


func mark_revived_today(id: int) -> void:
	var resident: Resident = _residents.get(id)
	if resident != null:
		resident.revived_today = true


func start_board_exhibit(id: int, duration: float) -> bool:
	if _phase.get_phase() != DAY_PHASE.Phase.BATTLE_PREP or get_resident_state(id) != ResidentState.ON_BOARD_READY:
		return false
	if not _board_exhibits.has(id):
		_board_exhibits[id] = EXHIBIT.new()
	var exercise: EXHIBIT = _board_exhibits[id]
	return exercise.start(autonomous_avatar(id), duration)


func stop_board_exhibit(id: int) -> void:
	if _board_exhibits.has(id):
		_board_exhibits[id].stop()
		_board_exhibits.erase(id)


func hold_board_actor(id: int) -> Dictionary:
	if id <= 0 or id > ENEMY_VISITOR_BASE or _held_board_actor != 0 or _phase.get_phase() != DAY_PHASE.Phase.BATTLE_PREP:
		return {}
	if get_resident_state(id) != ResidentState.ON_BOARD_READY:
		return {}
	var actor := get_battle_actor(id)
	if actor.is_empty() or not is_instance_valid(actor.avatar):
		return {}
	stop_board_exhibit(id)
	_held_board_actor = id
	_active[id].label.hide()
	if actor.weapon != null:
		actor.weapon.set_weapon_visible(false)
	return actor


func release_board_actor(id: int) -> void:
	if _held_board_actor != id:
		return
	_held_board_actor = 0
	var actor: Actor = _active.get(id)
	if actor != null and actor.weapon != null:
		actor.weapon.set_weapon_visible(true)
	var resident: Resident = _residents.get(id)
	if resident != null:
		_update_actor_pose(id, resident, 0.0)


func settle_board_carry_cells(cells: Array[Vector2i]) -> void:
	if _phase.get_phase() != DAY_PHASE.Phase.BATTLE_PREP:
		return
	for cell in cells:
		var unit := _shop.get_board_unit(cell.x, cell.y)
		var id := int(unit.get("instance_id", 0))
		if _residents.has(id):
			_arrive_on_board(id, _residents[id])


func get_battle_actor(instance_id: int) -> Dictionary:
	if is_h_performance_borrowed(instance_id):
		return {}
	var actor: Actor = _active.get(instance_id)
	if actor == null:
		return {}
	return {"anchor": actor.anchor, "avatar": actor.avatar, "weapon": actor.weapon}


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
	if _daily != null:
		_daily.step(delta, tactile_resident_id, _autonomous_control)
	_leisure_elapsed += delta
	_step_enemy_arrivals(delta)
	for id in _residents:
		if _autonomous_control.has(id) or id == tactile_resident_id or id in _enemy_arrivals or is_h_performance_borrowed(id) or is_spa_recovery_borrowed(id):
			continue
		var resident: Resident = _residents[id]
		resident.star_pulse = maxf(0.0, resident.star_pulse - delta)
		if resident.waiting_for_actor:
			if not headless_logic_only and not _active.has(id) and not _failed_assets.has(resident.char_id):
				continue
			resident.waiting_for_actor = false
		_step_resident(id, resident, delta)


func _build_routes() -> void:
	for i in WAYPOINTS.size():
		var point := _courtyard.to_global(WAYPOINTS[i] - L1_ORIGIN)
		_routes.add_point(i, point)
		_point_ids[point] = i
	for path in PATHS:
		for i in range(1, path.size()):
			_routes.connect_points(path[i - 1], path[i])

	if _daily == null:
		return
	for id: int in DAILY_GRAPH:
		_add_daily_point(id, DAILY_GRAPH[id])
	for i in SPIRAL.size():
		_add_daily_point(100 + i, SPIRAL[i])
		_routes.connect_points(50 if i == 0 else 99 + i, 100 + i)
	_routes.connect_points(99 + SPIRAL.size(), 51)
	var new_points: Dictionary = _daily.routing.get("points", {})
	for key: String in new_points:
		var xyz: Array = new_points[key]
		_add_daily_point(int(key), Vector3(xyz[0], xyz[1], xyz[2]))
	var new_paths: Array = _daily.routing.get("paths", [])
	for path in DAILY_PATHS + new_paths:
		for i in range(1, path.size()):
			if path[i - 1] != path[i] and not _routes.are_points_connected(int(path[i - 1]), int(path[i])):
				_routes.connect_points(int(path[i - 1]), int(path[i]))


func _add_daily_point(id: int, world_position: Vector3) -> void:
	var point := _courtyard.to_global(world_position - L1_ORIGIN)
	_routes.add_point(id, point)
	_point_ids[point] = id


func adopt_purchased_shop_actor(id: int, avatar: MOTION, pedestal: Transform3D,
		walkoff: PackedVector3Array) -> bool:
	var resident: Resident = _residents.get(id)
	if resident == null or walkoff.is_empty():
		return false
	var has_avatar := is_instance_valid(avatar) and avatar.ready_for_review
	var actor: Actor
	var display_pose: Transform3D
	if has_avatar and not _active.has(id):
		display_pose = avatar.global_transform
		actor = _create_actor(resident.char_id, null, avatar)
	var floor_point := walkoff[-1]
	resident.waiting_for_actor = actor == null
	resident.position = pedestal.origin if actor != null else floor_point
	resident.yaw = pedestal.basis.get_euler().y
	resident.home_slot = -1
	resident.walk_elapsed = 0.0
	resident.entry_points.clear()
	if actor != null:
		resident.entry_points.assign(walkoff)
	var aisle := _courtyard.to_local(floor_point)
	aisle.x = SHOP_AISLE_X
	var hall := _courtyard.to_global(aisle)
	resident.graph_anchor = _routes.get_closest_point(hall)
	resident.entry_points.append(hall)
	var waypoint := _routes.get_point_position(resident.graph_anchor)
	if not waypoint.is_equal_approx(hall):
		resident.entry_points.append(waypoint)
	resident.state = ResidentState.HOME_WALK
	_route_to(resident, resident.graph_anchor)
	if actor != null:
		_activate_actor(id, resident, actor)
		avatar.global_transform = display_pose
		actor.walkoff_blend = MOTION.POSE_BLEND_TIME
	return actor != null


func _sync_owned(phase_changed := false) -> void:
	var owned := {}
	for unit in _shop.bench:
		owned[int(unit.instance_id)] = unit
	for unit in _shop.board:
		owned[int(unit.instance_id)] = unit
	_preserve_bench_merges(owned)
	for id in _residents.keys():
		if _enemy_visitors.has(id):
			continue
		if not owned.has(id) or _residents[id].char_id != String(owned[id].char_id):
			_revoke_autonomous_control(id)
			_interrupt_daily(id, _residents[id])
			_residents.erase(id)
			_h_performance_borrowed.erase(id)
			_spa_recovery_borrowed.erase(id)
			_spa_recovery_seated.erase(id)
			_board_view.set_unit_arrived_on_board(id, false)
			_release_actor(id)
	for id in owned:
		var unit: Dictionary = owned[id]
		var resident: Resident = _residents.get(id)
		var cell := Vector2i(unit.x, unit.y) if unit.has("x") else NO_CELL
		if resident == null:
			resident = _spawn_resident(id, String(unit.char_id))
		elif not phase_changed and resident.star == int(unit.star) and resident.cell == cell:
			continue
		if int(unit.star) > resident.star:
			resident.star_pulse = STAR_PULSE_TIME
		resident.star = int(unit.star)
		var previous := resident.cell
		resident.cell = cell
		_reconcile_assignment(id, resident, previous != resident.cell)
		_update_actor_pose(id, resident, 0.0)


func _preserve_bench_merges(owned: Dictionary) -> void:
	# A bench-only merge keeps the purchase ID in the economy. Retain a consumed
	# resident's staging and actor under that ID, preferring a higher-star copy.
	for id: int in owned:
		var unit: Dictionary = owned[id]
		if _residents.has(id) or int(unit.star) <= 1:
			continue
		var source := 0
		var best_star := 0
		for old_id: int in _residents:
			if owned.has(old_id) or _enemy_visitors.has(old_id) or is_h_performance_borrowed(old_id) or is_spa_recovery_borrowed(old_id):
				continue
			var candidate: Resident = _residents[old_id]
			if candidate.char_id == String(unit.char_id) and candidate.star > best_star and candidate.star < int(unit.star):
				source = old_id
				best_star = candidate.star
		if source == 0:
			continue
		_revoke_autonomous_control(source)
		end_tactile_hold(source)
		var resident: Resident = _residents[source]
		if resident.daily_token > 0 and not _daily.transfer_claim(source, id, resident.daily_token):
			_interrupt_daily(source, resident)
		_residents.erase(source)
		_residents[id] = resident
		if _active.has(source):
			var actor: Actor = _active[source]
			_active.erase(source)
			actor.instance_id = id
			_active[id] = actor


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
	if _daily != null:
		resident.idle_remaining = 0.35 + fmod(float(id) * 0.73, 3.0)
	_residents[id] = resident
	return resident


func _on_phase_changed(_old_phase: int, new_phase: int, _day_index: int) -> void:
	for id: int in _board_exhibits.keys():
		stop_board_exhibit(id)
	tactile_resident_id = 0
	if new_phase == DAY_PHASE.Phase.BATTLE:
		for id: int in _autonomous_control.keys():
			_revoke_autonomous_control(id)
	if _daily != null:
		_daily.set_phase(_phase.get_clock_text())
		for id: int in _residents:
			var resident: Resident = _residents[id]
			resident.rest_spa_finished = false
			var row: Dictionary = _daily.slots.get(resident.daily_id, {})
			if resident.daily_token > 0 and (_daily.phase not in row.allowed_phases
					or (_enemy_visitors.has(id) and row.get("npc_only", false) and not _guest_can_use_scenic(row))):
				_exit_daily(id, resident)
			elif resident.state == ResidentState.HOME_IDLE:
				resident.idle_remaining = 0.4 + fmod(float(id) * 1.13, 4.0)
	_sync_owned(true)
	_sync_enemy_visitors()
	if new_phase == DAY_PHASE.Phase.NOON_ACTIVITY and _daily != null and not _enemy_visitors.is_empty():
		_schedule_mixed_lunch()
	if new_phase == DAY_PHASE.Phase.BATTLE:
		complete_board_arrivals_immediately()


func _schedule_mixed_lunch() -> void:
	for id: int in _residents:
		if _autonomous_control.has(id) or is_h_performance_borrowed(id):
			continue
		var resident: Resident = _residents[id]
		_interrupt_daily(id, resident)
		resident.route.clear()
		_start_idle(resident)
		if not resident.entry_points.is_empty():
			resident.idle_remaining = 0.0
		else:
			resident.idle_remaining = 0.9 if _enemy_visitors.has(id) else 0.15
		resident.lunch_finished = false


func _reconcile_assignment(id: int, resident: Resident, cell_changed: bool) -> void:
	var must_deploy := _phase.is_board_live_phase() and resident.cell != NO_CELL
	var is_deploying := resident.state in [ResidentState.MARCH_TO_BOARD, ResidentState.ON_BOARD_READY]
	if must_deploy and (not is_deploying or cell_changed):
		_revoke_autonomous_control(id)
		_interrupt_daily(id, resident)
		_board_view.set_unit_arrived_on_board(_plan_id(id), false)
		resident.home_slot = -1
		if _phase.get_phase() == DAY_PHASE.Phase.BATTLE:
			_arrive_on_board(id, resident)
		else:
			resident.state = ResidentState.MARCH_TO_BOARD
			_route_to(resident, BOARD_GATE, _courtyard.grid_to_world(resident.cell.x, resident.cell.y))
	elif not must_deploy and is_deploying:
		_board_view.set_unit_arrived_on_board(_plan_id(id), false)
		_start_home_walk(id, resident, false)


func _step_resident(id: int, resident: Resident, delta: float) -> void:
	var remaining := delta
	while remaining > 0.00001:
		if resident.state == ResidentState.ON_BOARD_READY:
			return
		if resident.state >= ResidentState.DAILY_ENTER:
			_step_daily(id, resident, remaining)
			return
		if resident.state == ResidentState.HOME_IDLE:
			var waited := minf(remaining, resident.idle_remaining)
			resident.idle_remaining -= waited
			remaining -= waited
			if resident.idle_remaining <= 0.00001 and not _choose_daily_slot(id, resident):
				_start_home_walk(id, resident, true)
			continue
		if resident.route.is_empty():
			if resident.state == ResidentState.MARCH_TO_BOARD:
				_arrive_on_board(id, resident)
			elif resident.state == ResidentState.DAILY_WALK:
				_enter_daily(resident)
			else:
				_start_idle(resident)
			continue

		var target := resident.route[0]
		var direction := target - resident.position
		var travel_time := direction.length() / WALK_SPEED
		var spent := minf(travel_time, remaining)
		if travel_time > 0.00001:
			resident.yaw = MOTION.travel_yaw(resident.yaw, direction, spent, 9.0)
			resident.position = resident.position.lerp(target, spent / travel_time)
			resident.walk_elapsed += spent
		remaining -= spent
		if spent >= travel_time:
			resident.position = target
			resident.route.pop_front()
			var is_entry_point := not resident.entry_points.is_empty() and target.is_equal_approx(resident.entry_points[0])
			if is_entry_point:
				resident.entry_points.pop_front()
				if resident.entry_points.is_empty() and _enemy_visitors.has(id):
					enemy_guest_entered.emit()
			resident.graph_anchor = int(_point_ids.get(target, resident.graph_anchor))
			if resident.route.is_empty():
				if resident.state == ResidentState.MARCH_TO_BOARD:
					_arrive_on_board(id, resident)
				elif resident.state == ResidentState.DAILY_WALK:
					_enter_daily(resident)
				else:
					_start_idle(resident)
					if is_entry_point:
						resident.idle_remaining = MOTION.POSE_BLEND_TIME


func _arrive_on_board(id: int, resident: Resident) -> void:
	_interrupt_daily(id, resident)
	resident.route.clear()
	resident.entry_points.clear()
	resident.waiting_for_actor = false
	resident.graph_anchor = BOARD_GATE
	resident.position = _courtyard.grid_to_world(resident.cell.x, resident.cell.y)
	var forward := _courtyard.grid_to_world(resident.cell.x, 0 if id > ENEMY_VISITOR_BASE else SHOP.BOARD_SIZE - 1) - resident.position
	resident.yaw = atan2(forward.x, forward.z)
	resident.state = ResidentState.ON_BOARD_READY
	resident.walk_elapsed = 0.0
	_update_actor_pose(id, resident, 0.0)
	_publish_arrival(id, resident)


func _publish_arrival(id: int, resident: Resident) -> void:
	var battle_started := _phase.get_phase() == DAY_PHASE.Phase.BATTLE
	if resident.state == ResidentState.ON_BOARD_READY and (headless_logic_only or _active.has(id) or battle_started):
		_board_view.set_unit_arrived_on_board(_plan_id(id), true)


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
	resident.route = _route_points(resident, target_node, destination)


func _route_points(resident: Resident, target_node: int, destination: Vector3) -> Array[Vector3]:
	var route: Array[Vector3] = resident.entry_points.duplicate()
	# Reverse the current cleared segment if a home or ramp trip is interrupted.
	# Once on the glass, new cell targets can be reached directly across the board.
	if not (resident.graph_anchor == BOARD_GATE and target_node == BOARD_GATE and destination.is_finite()):
		for id in _routes.get_id_path(resident.graph_anchor, target_node):
			var point := _routes.get_point_position(id)
			var previous: Vector3 = resident.position if route.is_empty() else route[-1]
			if not point.is_equal_approx(previous):
				route.append(point)
	if destination.is_finite():
		route.append(destination)
	return route


func _walk_route_seconds(from: Vector3, route: Array[Vector3]) -> float:
	var distance := 0.0
	var previous := from
	for point in route:
		distance += previous.distance_to(point)
		previous = point
	return distance / WALK_SPEED


func _daily_reservation_seconds(from: Vector3, route: Array[Vector3], row: Dictionary) -> float:
	var enter := TRANSITION.enter(row, row.approach_pos, float(row.facing_yaw))
	return _walk_route_seconds(from, route) + enter.remaining_seconds() + DAILY_RESERVATION_GRACE


func _daily_transaction(operation: StringName, result: Dictionary) -> void:
	if not result.ok or operation not in [&"start_new_run", &"advance_to_next_day"]:
		return
	tactile_resident_id = 0
	for id: int in _autonomous_control.keys():
		_revoke_autonomous_control(id)
	_clear_enemy_visitors()
	for id: int in _board_exhibits.keys():
		stop_board_exhibit(id)
	for resident: Resident in _residents.values():
		resident.revived_today = false
	if _daily != null:
		_daily.clear_claims()
		_leisure_elapsed = 0.0
		_leisure_last_visit.clear()
		for resident: Resident in _residents.values():
			resident.lunch_finished = false
			resident.rest_spa_finished = false
			resident.previous_leisure_zone = ""
			resident.next_scenic_at = 0.0
		_daily.set_phase(_phase.get_clock_text())
	if operation == &"start_new_run":
		_phase.reset_to_morning(_shop.day)


func get_daily_slot(id: int) -> String:
	var resident: Resident = _residents.get(id)
	return "" if resident == null else resident.daily_id


func release_daily_slot(id: int) -> void:
	var resident: Resident = _residents.get(id)
	if resident != null:
		_interrupt_daily(id, resident)


func assign_daily_slot(id: int, slot_id: String, stage_at_approach := false) -> bool:
	var resident: Resident = _residents.get(id)
	if (_daily == null or resident == null or is_h_performance_borrowed(id)
			or (_phase.is_board_live_phase() and resident.cell != NO_CELL) or not _daily.slots.has(slot_id)
			or (_enemy_visitors.has(id) and slot_id == DAILY.PLAYER_LUNCH_SEAT)):
		return false
	var row: Dictionary = _daily.slots[slot_id]
	var guest := _enemy_visitors.has(id)
	if guest and _daily.phase == "11:00" and (row.floor_id != "L1" or not GUEST_PUBLIC_ZONE_WEIGHTS.has(row.zone_id)):
		return false
	if row.get("npc_only", false):
		if is_spa_recovery_borrowed(id) or (guest and (stage_at_approach or not _guest_can_use_scenic(row))):
			return false
	var route: Array[Vector3] = []
	if not stage_at_approach:
		route = _route_points(resident, int(row.routing_node), row.approach_pos)
	var token := _daily.reserve(slot_id, id, _daily_reservation_seconds(resident.position, route, row))
	if token == 0:
		return false
	resident.daily_id = slot_id
	resident.daily_token = token
	resident.daily_previous = slot_id
	resident.home_slot = -1
	resident.state = ResidentState.DAILY_WALK
	if stage_at_approach:
		resident.route.clear()
		resident.entry_points.clear()
		resident.waiting_for_actor = false
		resident.graph_anchor = int(row.routing_node)
		resident.position = row.approach_pos
		_enter_daily(resident)
	else:
		resident.route = route
	return true


func _choose_daily_slot(id: int, resident: Resident) -> bool:
	if _daily == null:
		return false
	if _daily.phase == "11:00" and _enemy_visitors.has(id):
		return _choose_guest_public_slot(id, resident)
	if _daily.phase in ["10:00", "11:00", "15:00+"] and not _enemy_visitors.has(id):
		return _choose_leisure_slot(id, resident, _daily.phase == "15:00+")
	var best_slot := ""
	var best_priority := -2
	var best := -INF
	var at_lunch := _daily.phase == "12:00"
	var guest := _enemy_visitors.has(id)
	var guest_dining := guest and at_lunch and _guest_can_take_lunch_seat(id)
	var board_live := _phase.is_board_live_phase()
	for slot: String in _daily.slots:
		if not _daily.available(slot, id):
			continue
		var row: Dictionary = _daily.slots[slot]
		if row.get("npc_only", false):
			continue
		if spa_recovery_has_priority and row.zone_id == "spa":
			continue
		if guest:
			var public_room: bool = row.floor_id == "L1" and row.zone_id in ["lounge", "west_garden", "connector", "seabar"]
			if not public_room and not (guest_dining and row.activity_type == "dine" and slot != DAILY.PLAYER_LUNCH_SEAT):
				continue
		var priority := 0
		if row.activity_type == "dine" and at_lunch:
			if resident.lunch_finished:
				continue
			priority = 1
		elif board_live:
			if row.zone_id == "spectator":
				priority = 3
			elif row.zone_id == "lounge" and row.activity_type == "sit":
				priority = 2 if slot.begins_with("lounge_sofa_") else 1
		elif _daily.phase == "15:00+" and row.zone_id == "spa" and resident.rest_spa_finished:
			# Keep the spa as a fallback when other venues are full.
			priority = -1
		var score := -resident.position.distance_to(row.approach_pos) * 0.55 + _rng.randf_range(0.0, 17.0)
		if row.get("batch") == "07b" and _daily.phase == "15:00+":
			var rest_bonus := 22.0
			if row.activity_type in ["lie", "pool_sit", "pool_soak"]:
				rest_bonus += 4.0
			score += rest_bonus
		if slot == resident.daily_previous:
			score -= 17.0
		if priority > best_priority or (priority == best_priority and score > best):
			best_priority = priority
			best = score
			best_slot = slot
	if (at_lunch and not resident.lunch_finished and _daily.phase_elapsed < 8.0
			and _daily.available(DAILY.PLAYER_LUNCH_SEAT, DAILY.PLAYER_ID)):
		if best_slot.is_empty() or _daily.slots[best_slot].activity_type != "dine":
			resident.idle_remaining = maxf(0.05, 8.0 - _daily.phase_elapsed)
			return true
	return not best_slot.is_empty() and assign_daily_slot(id, best_slot)


func _guest_can_use_scenic(row: Dictionary) -> bool:
	return (_daily.phase == "11:00" and row.floor_id == "L1"
		and GUEST_PUBLIC_ZONE_WEIGHTS.has(row.zone_id) and "11:00" in row.get("guest_phases", []))


func _choose_guest_public_slot(id: int, resident: Resident) -> bool:
	# Each venue gets one draw, rather than weighting by the number of chairs.
	# Count people on their way as well as present to spread the arrival wave.
	var area_claims := {}
	var visitor_claims := {}
	for other: int in _residents:
		if id == other:
			continue
		var claim: Dictionary = _daily.slots.get(_daily.claim_slot(other), {})
		if claim.is_empty() or not GUEST_PUBLIC_ZONE_WEIGHTS.has(claim.zone_id):
			continue
		var zone: String = claim.zone_id
		area_claims[zone] = int(area_claims.get(zone, 0)) + 1
		if _enemy_visitors.has(other):
			visitor_claims[zone] = int(visitor_claims.get(zone, 0)) + 1
	var options := {}
	for slot: String in _daily.slots:
		var row: Dictionary = _daily.slots[slot]
		var zone: String = row.zone_id
		var scenic: bool = row.get("npc_only", false)
		if row.floor_id != "L1" or not GUEST_PUBLIC_ZONE_WEIGHTS.has(zone) or not _daily.available(slot, id):
			continue
		if scenic and (not _guest_can_use_scenic(row) or _leisure_elapsed < resident.next_scenic_at):
			continue
		var route := _route_points(resident, int(row.routing_node), row.approach_pos)
		var seconds := _walk_route_seconds(resident.position, route)
		var score := -seconds * 0.38 + _rng.randf_range(0.0, 4.0)
		if slot == resident.daily_previous:
			score -= 10.0
		var candidates: Dictionary = options.get_or_add(zone, {})
		var activity := "scenic" if scenic else ("seat" if row.activity_type == "sit" else "rail")
		if not candidates.has(activity) or score > float(candidates[activity].score):
			candidates[activity] = {"id": slot, "score": score, "seconds": seconds}
	var weight_total := 0.0
	var picks := {}
	for zone: String in GUEST_PUBLIC_ZONE_WEIGHTS:
		if not options.has(zone):
			continue
		var candidates: Dictionary = options[zone]
		# Retain ordinary sitting; a standing landmark shares the room and
		# is not a replacement for all seats or an assigned sightseeing tour.
		var candidate: Dictionary = candidates.get("seat", candidates.get("rail", {}))
		if candidates.has("scenic") and (candidate.is_empty() or _rng.randf() < 0.53):
			candidate = candidates.scenic
		elif candidates.has("rail") and _rng.randf() < 0.23:
			candidate = candidates.rail
		var weight := float(GUEST_PUBLIC_ZONE_WEIGHTS[zone]) / (1.0 + float(candidate.seconds) / 17.0)
		weight /= 1.0 + 0.33 * float(area_claims.get(zone, 0)) + 0.63 * float(visitor_claims.get(zone, 0))
		if resident.previous_guest_zone == zone:
			weight *= 0.35
		weight_total += weight
		picks[zone] = {"slot": candidate.id, "weight": weight}
	if weight_total <= 0.0:
		return false
	var chosen := ""
	var draw := _rng.randf_range(0.0, weight_total)
	for zone: String in picks:
		chosen = picks[zone].slot
		draw -= float(picks[zone].weight)
		if draw <= 0.0:
			break
	return not chosen.is_empty() and assign_daily_slot(id, chosen)


func _guest_can_take_lunch_seat(id: int) -> bool:
	var free := 0
	for key: String in _daily.slots:
		if key != DAILY.PLAYER_LUNCH_SEAT and _daily.slots[key].activity_type == "dine" and _daily.available(key, id):
			free += 1
	var waiting := 0
	for other: int in _residents:
		var resident: Resident = _residents[other]
		if not _enemy_visitors.has(other) and not is_h_performance_borrowed(other) and not resident.lunch_finished:
			if not resident.daily_id.begins_with("dining_table_"):
				waiting += 1
	return free > waiting


func _leisure_zone(row: Dictionary) -> String:
	var zone: String = row.zone_id
	return "guest_suites" if zone.begins_with("l2_suite_") else zone


func _choose_leisure_slot(id: int, resident: Resident, afternoon: bool) -> bool:
	var weights := LEISURE_AFTERNOON if afternoon else LEISURE_MORNING
	var area_claims := {}
	var floor_claims := {}
	var public_rests := 0
	for other_id: int in _residents:
		if other_id == id:
			continue
		var row: Dictionary = _daily.slots.get(_daily.claim_slot(other_id), {})
		if row.is_empty():
			continue
		var zone := _leisure_zone(row)
		area_claims[zone] = int(area_claims.get(zone, 0)) + 1
		var floor_id: String = row.floor_id
		floor_claims[floor_id] = int(floor_claims.get(floor_id, 0)) + 1
		if zone in ["lounge", "west_garden"] and not row.get("npc_only", false):
			public_rests += 1
	var resident_floor := "L2" if resident.position.y > 6.4 else ("B1" if resident.position.y < 2.2 else "L1")
	var relaxed_population := 1 if get_resident_count() < 5 else 2
	var scenic_ready := _leisure_elapsed >= resident.next_scenic_at
	var options := {}
	var fallback_spa := ""
	var fallback_score := -INF
	for slot: String in _daily.slots:
		if not _daily.available(slot, id):
			continue
		var row: Dictionary = _daily.slots[slot]
		var zone := _leisure_zone(row)
		var scenic: bool = row.get("npc_only", false)
		if row.activity_type == "dine" or (zone == "spa" and spa_recovery_has_priority) or (scenic and not scenic_ready):
			continue
		var route := _route_points(resident, int(row.routing_node), row.approach_pos)
		var seconds := _walk_route_seconds(resident.position, route)
		var score := -seconds * 0.26 + _rng.randf_range(0.0, 4.0)
		if scenic:
			score += 3.4 if not afternoon else 2.7
		elif afternoon and row.activity_type == "lie":
			score += 1.3
		if slot == resident.daily_previous:
			score -= 12.0
		if afternoon and zone == "spa" and resident.rest_spa_finished:
			if score > fallback_score:
				fallback_spa = slot
				fallback_score = score
			continue
		var best: Dictionary = options.get(zone, {})
		if best.is_empty() or score > float(best.score):
			options[zone] = {"slot": slot, "score": score, "seconds": seconds, "floor": row.floor_id, "scenic": scenic}
	var total := 0.0
	for zone: String in options:
		var entry: Dictionary = options[zone]
		var weight := float(weights.get(zone, 0.55))
		weight /= 1.0 + 0.73 * float(area_claims.get(zone, 0))
		weight /= 1.0 + 0.11 * float(floor_claims.get(entry.floor, 0))
		weight /= 1.0 + float(entry.seconds) / 16.0
		if entry.floor != resident_floor:
			weight *= 0.74
		if zone == resident.previous_leisure_zone:
			weight *= 0.48
		if zone in ["lounge", "west_garden"] and not entry.scenic and public_rests < relaxed_population:
			weight *= 1.26
		if zone in ["west_garden", "rainforest"]:
			var since := _leisure_elapsed - float(_leisure_last_visit.get(zone, 0.0))
			weight *= 1.10 + clampf(since / OUTDOOR_REVISIT_SECONDS, 0.0, 1.0) * 0.69
		entry.weight = weight
		total += weight
	if total <= 0.0:
		return not fallback_spa.is_empty() and assign_daily_slot(id, fallback_spa)
	var draw := _rng.randf_range(0.0, total)
	var chosen := ""
	for zone: String in options:
		var entry: Dictionary = options[zone]
		chosen = entry.slot
		draw -= float(entry.weight)
		if draw <= 0.0:
			break
	return not chosen.is_empty() and assign_daily_slot(id, chosen)

func _enter_daily(resident: Resident) -> void:
	resident.state = ResidentState.DAILY_ENTER
	resident.daily_time = 0.0
	resident.daily_transition = TRANSITION.enter(_daily.slots[resident.daily_id], resident.position, resident.yaw)


func _step_daily(id: int, resident: Resident, delta: float) -> void:
	var row: Dictionary = _daily.slots[resident.daily_id]
	resident.daily_time += delta
	if resident.daily_transition != null:
		var transition := resident.daily_transition
		var remaining := transition.step(delta)
		resident.position = transition.position
		resident.yaw = transition.yaw
		if transition.stage != null:
			return
		if resident.state == ResidentState.DAILY_EXIT or not _daily.occupy(id, resident.daily_token):
			_interrupt_daily(id, resident)
			return
		resident.daily_transition = null
		resident.state = ResidentState.DAILY_OCCUPY
		resident.daily_time = remaining + (TRANSITION.BED_TIME if row.activity_type == "lie" else 0.0)
		resident.daily_duration = _rng.randf_range(42.0, 55.0) if row.activity_type == "dine" else _rng.randf_range(24.0, 40.0)
		if _daily.phase in ["10:00", "11:00", "15:00+"] and not _enemy_visitors.has(id):
			resident.previous_leisure_zone = _leisure_zone(row)
			_leisure_last_visit[resident.previous_leisure_zone] = _leisure_elapsed
		elif _daily.phase == "11:00" and _enemy_visitors.has(id):
			resident.previous_guest_zone = row.zone_id
		if row.activity_type == "stand_view":
			var timing: Array = row.dwell_seconds
			resident.daily_duration = _rng.randf_range(float(timing[0]), float(timing[1]))
			resident.next_scenic_at = _leisure_elapsed + _rng.randf_range(34.0, 47.0)
		match row.activity_type:
			"dine": resident.daily_motion = "sit_dine"
			"lie": resident.daily_motion = "lie_sleep"
			"stand_railing", "stand_bar", "stand_view": resident.daily_motion = "idle"
			_: resident.daily_motion = "sit_idle" if id % 3 != 0 else "sit_talk"
		return
	if resident.daily_time < resident.daily_duration:
		return
	if row.activity_type == "dine" and _daily.phase == "12:00":
		resident.lunch_finished = true
	elif row.zone_id == "spa" and _daily.phase == "15:00+":
		resident.rest_spa_finished = true
	_exit_daily(id, resident)


func _exit_daily(id: int, resident: Resident) -> void:
	if resident.daily_token == 0 or resident.state == ResidentState.DAILY_EXIT:
		return
	if resident.state == ResidentState.DAILY_WALK:
		_interrupt_daily(id, resident)
		return
	_daily.begin_exit(id, resident.daily_token)
	resident.daily_transition = TRANSITION.leave(_daily.slots[resident.daily_id], resident.position, resident.yaw, resident.daily_transition)
	resident.state = ResidentState.DAILY_EXIT
	resident.daily_time = 0.0


func _daily_vacated(id: int, token: int) -> void:
	var resident: Resident = _residents.get(id)
	if resident != null and resident.daily_token == token:
		_interrupt_daily(id, resident)


func _interrupt_daily(id: int, resident: Resident) -> void:
	_spa_recovery_seated.erase(id)
	if resident.daily_token == 0:
		return
	if resident.state != ResidentState.DAILY_WALK:
		resident.position = _daily.slots[resident.daily_id].exit_pos
	_daily.release(id, resident.daily_token)
	resident.daily_token = 0
	resident.daily_transition = null
	resident.daily_id = ""
	resident.route.clear()
	_start_idle(resident)
	_update_actor_pose(id, resident, 0.0)


func _process(delta: float) -> void:
	if headless_logic_only or _shop == null:
		return
	step_logic(delta)
	if _phase.is_board_live_phase():
		WEAPON.update_pulse()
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
		if _battle_owns_board_actors and resident.cell != NO_CELL:
			continue
		if _board_exhibits.has(id):
			if _board_exhibits[id].step(delta):
				continue
			_board_exhibits.erase(id)
		_update_actor_pose(id, resident, pose_step, MOTION.pose_in_view(camera, resident.position), delta)


func _update_actor_pose(id: int, resident: Resident, idle_delta: float, sample_pose := true, delta := 0.0,
		allow_autonomous := false) -> void:
	if id == _held_board_actor or id == tactile_resident_id or (_autonomous_control.has(id) and not allow_autonomous):
		return
	var actor: Actor = _active.get(id)
	if actor == null or is_h_performance_borrowed(id) or is_spa_recovery_borrowed(id):
		return
	if resident.state == ResidentState.ON_BOARD_READY and _phase.is_board_live_phase():
		if actor.weapon == null:
			actor.weapon = WEAPON.new()
		var palette := WEAPON.ENEMY_THEME if _enemy_visitors.has(id) else WEAPON.ALLY_THEME
		actor.weapon.equip(actor.avatar, actor.weapon_group, palette, resident.star)
	else:
		_hide_weapon(actor)
	if _battle_owns_board_actors and resident.cell != NO_CELL:
		actor.label.hide()
		return
	actor.anchor.global_position = resident.position
	actor.anchor.global_rotation.y = resident.yaw
	if actor.walkoff_blend > 0.0 and delta > 0.0:
		var fraction := minf(1.0, delta / actor.walkoff_blend)
		var sole := float(_shop.get_unit_config(resident.char_id).sole_offset)
		var normal_stance := Transform3D(Basis.IDENTITY, Vector3.UP * sole)
		actor.avatar.transform = actor.avatar.transform.interpolate_with(normal_stance, fraction)
		actor.walkoff_blend = maxf(0.0, actor.walkoff_blend - delta)
	actor.anchor.visible = id not in _enemy_arrivals
	if not actor.anchor.visible:
		return
	var guest := _enemy_visitors.has(id)
	if guest:
		var head: int = actor.avatar.semantic_bones.get("Head", -1)
		if head >= 0:
			var skeleton := actor.avatar.skeleton
			var head_point := skeleton.to_global(skeleton.get_bone_global_pose(head).origin)
			actor.label.global_position = head_point + Vector3.UP * 0.29
	var pulse := resident.star_pulse / STAR_PULSE_TIME
	actor.label.visible = guest or resident.state == ResidentState.ON_BOARD_READY or pulse > 0.0
	actor.label.scale = Vector3.ONE * (1.0 + sin(PI * pulse) * 0.45)
	if not guest:
		actor.label.modulate = Color("#ffe59b").lerp(Color("#fff9e3"), pulse)
	var text := String(_enemy_visitors[id].display_name) if guest else "★".repeat(resident.star)
	if actor.label.text != text:
		actor.label.text = text
	if not sample_pose:
		return
	if resident.state >= ResidentState.DAILY_ENTER:
		var row: Dictionary = _daily.slots[resident.daily_id]
		var stagger := fmod(resident.position.x * 0.6, 1.25) if resident.daily_motion == "sit_dine" else 0.0
		actor.avatar.sample_daily_activity(_daily, row, resident.daily_transition, StringName(resident.daily_motion),
			resident.daily_time + stagger, delta)
		return
	var walking := resident.state in [ResidentState.HOME_WALK, ResidentState.MARCH_TO_BOARD, ResidentState.DAILY_WALK]
	var motion_path: String = WALK.resource_path if walking else IDLE.resource_path
	if actor.avatar.motion_resource != motion_path:
		actor.avatar.begin_pose_blend()
		actor.avatar.set_motion(motion_path, false, false)
	if walking:
		actor.avatar.sample_time(fposmod(resident.walk_elapsed, actor.avatar.duration))
	else:
		actor.avatar.sample_time(fposmod(actor.avatar.time + idle_delta, actor.avatar.duration))
	actor.avatar.apply_pose_blend(delta)


func _poll_actor_load() -> void:
	if not _loading_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_loading_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var path := _loading_path
		var model := ResourceLoader.load_threaded_get(path) as PackedScene
		var id := _loading_id
		_loading_path = ""
		_loading_id = 0
		if (_residents.has(id) and not _active.has(id) and not is_h_performance_borrowed(id)
				and not _spa_recovery_borrowed.get(id, false)):
			var resident: Resident = _residents[id]
			if path != String(_shop.get_unit_config(resident.char_id).vrm_path):
				return
			_install_loaded_actor(id, resident, model)
		return
	for id in _residents:
		if _active.has(id) or is_h_performance_borrowed(id) or _spa_recovery_borrowed.get(id, false):
			continue
		var resident: Resident = _residents[id]
		if _failed_assets.has(resident.char_id):
			continue
		var actor := _cached_actor(resident.char_id)
		if actor != null:
			_activate_actor(id, resident, actor)
			return
		var path: String = _shop.get_unit_config(resident.char_id).vrm_path
		if DisplayServer.get_name() == "headless":
			_install_loaded_actor(id, resident, load(path) as PackedScene)
			return
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			_failed_assets[resident.char_id] = true
			push_error("Could not request home resident " + resident.char_id)
			return
		_loading_path = path
		_loading_id = id
		return


func _install_loaded_actor(id: int, resident: Resident, model: PackedScene) -> void:
	var actor := _create_actor(resident.char_id, model)
	if actor == null:
		_failed_assets[resident.char_id] = true
		push_error("Could not prepare home resident " + resident.char_id)
	else:
		_activate_actor(id, resident, actor)


func _activate_actor(id: int, resident: Resident, actor: Actor) -> void:
	actor.instance_id = id
	_active[id] = actor
	_touch(actor)
	actor.anchor.global_position = resident.position
	actor.anchor.global_rotation.y = resident.yaw
	var guest := _enemy_visitors.has(id)
	actor.label.modulate = Color("#ff7491") if guest else Color("#ffe59b")
	actor.label.position = Vector3(0.0, clampf(actor.avatar.target_height * 1.9 + 0.22, 1.65, 2.15), 0.0) if guest else Vector3(0.0, 0.27, 0.52)
	actor.label.font_size = 42 if guest else 54
	actor.label.pixel_size = 0.003 if guest else 0.006
	actor.label.outline_size = 5 if guest else 10
	_update_actor_pose(id, resident, 0.0)
	var hidden := bool(_spa_recovery_borrowed.get(id, false))
	actor.anchor.process_mode = Node.PROCESS_MODE_DISABLED if hidden else Node.PROCESS_MODE_INHERIT
	actor.anchor.visible = not hidden and id not in _enemy_arrivals
	_publish_arrival(id, resident)


func _hide_weapon(actor: Actor) -> void:
	if actor.weapon != null:
		actor.weapon.dispose()
		actor.weapon = null


func _release_actor(id: int) -> void:
	stop_board_exhibit(id)
	_revoke_autonomous_control(id)
	end_tactile_hold(id)
	var actor: Actor = _active.get(id)
	if actor == null:
		return
	_hide_weapon(actor)
	actor.anchor.hide()
	actor.anchor.process_mode = Node.PROCESS_MODE_DISABLED
	actor.instance_id = 0
	_active.erase(id)
	_touch(actor)
	_trim_parked_actors()


func _trim_parked_actors() -> void:
	var parked := 0
	for index in range(_actors.size() - 1, -1, -1):
		var actor := _actors[index]
		if actor.instance_id != 0:
			continue
		parked += 1
		if parked > PARKED_LIMIT:
			_actors.remove_at(index)
			_detach_meshes(actor.anchor)
			actor.anchor.queue_free()


func _cached_actor(char_id: String) -> Actor:
	for index in range(_actors.size() - 1, -1, -1):
		var actor := _actors[index]
		if actor.instance_id == 0 and actor.char_id == char_id:
			return actor
	return null


func _touch(actor: Actor) -> void:
	_actors.erase(actor)
	_actors.append(actor)


func _create_actor(char_id: String, model: PackedScene, existing_avatar: MOTION = null) -> Actor:
	if model == null and not is_instance_valid(existing_avatar):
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
	var avatar := existing_avatar
	if is_instance_valid(avatar):
		avatar.reparent(anchor, false)
	else:
		avatar = MOTION.new()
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
	actor.weapon_group = StringName(_shop.get_unit_motion(char_id).get("weapon_group", ""))
	_actors.append(actor)
	return actor


func _exit_tree() -> void:
	if _daily != null:
		for id: int in _residents:
			_daily.release(id, _residents[id].daily_token)
	if not _loading_path.is_empty():
		ResourceLoader.load_threaded_get(_loading_path)
		_loading_path = ""
	for actor in _actors:
		_hide_weapon(actor)
		if is_instance_valid(actor.anchor):
			_detach_meshes(actor.anchor)


func _detach_meshes(anchor: Node3D) -> void:
	anchor.hide()
	for mesh: MeshInstance3D in anchor.find_children("*", "MeshInstance3D", true, false):
		mesh.mesh = null
