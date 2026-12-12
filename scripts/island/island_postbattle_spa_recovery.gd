extends Node3D
## Owns the temporary physics bodies, drag assignments and B1 aftercare for one battle.

signal speech_bug_cue(kind: String, hauler_id: int, target_name: String)

const CORPSE := preload("res://scripts/characters/corpse_ragdoll_controller.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const EXECUTION := preload("res://scripts/autochess/autochess_battle_execution.gd")
const CARRY_CONTACT := preload("res://scripts/autochess/autochess_carry_contact.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const SPA := preload("res://scripts/b1_spa.gd")
const RING := preload("res://shaders/vfx/vfx_impact_ring.gdshader")

const POOL_SURFACE := 0.012
const POOL_FLOOR := -0.350
const POOL_ENTRY := Vector3(63.55, POOL_FLOOR, 77.37)
const POOL_RECOVERY := Vector3(64.1, -0.16, 77.8)
const VILLA_BOUNDS := Rect2(52.0, 52.0, 28.5, 30.5)
const DRAG_RANGE := 3.2
const DRAG_SPEED := 1.15
const GRASP_TIME := 0.42
const CARRY_MOUNT_TIME := 0.32
const SHOULDER_PICKUP_TIME := 0.65
const PRINCESS_MOUNT := Vector3(0.0, 0.79, 0.39)
const SHOULDER_MOUNT := Vector3(-0.23, 1.14, 0.09)
const ENEMY_SEAT_LIMIT := 4
const ENEMY_SLOT_OWNER_OFFSET := -1000
const RESIDUAL_TIMEOUT := 95.0
const SPA_DECK_NODE := 391
const SPA_DRY_NODE := 390
# These dry landing points are on the authored 0.50m teak deck, off the wet stair
# and the shared 390→391 traffic line. There is room for the current full wave.
const CARRIER_STANDBY := Vector3(61.65, 0.50, 74.90)
const ENEMY_RECOVERY_STAGES := [
	Vector3(63.15, 0.50, 73.60), Vector3(62.55, 0.50, 73.60),
	Vector3(63.75, 0.50, 73.60), Vector3(61.95, 0.50, 73.60),
	Vector3(64.35, 0.50, 73.95), Vector3(63.75, 0.50, 74.60),
	Vector3(64.65, 0.50, 74.60), Vector3(61.95, 0.50, 75.65),
	Vector3(62.25, 0.50, 74.95), Vector3(64.65, 0.50, 73.95),
]
const ENEMY_DECK_WAIT := 4.0
const ENEMY_ENTRY_GAP := 0.70
const SPA_ROUTE_NODES := [26, 25, 24, 23, 0, 1, 29, 30, 27, 31, 32, 33, 34, 35, 36, 37,
	38, 39, 40, 374, 375, 376, 377, 378, 379, 380, 381, 382, 383, 384, 385, 386, 387,
	388, 389, 390, SPA_DECK_NODE]

enum HaulState { SEEK_CORPSE, DRAG_TO_SPA, DROP_IN_POOL, LIFT_CORPSE, CARRY_TO_SPA }


class Body:
	var model: CORPSE
	var name := ""
	var star := 1
	var transport := &"drag"
	var carried := false
	var carry_actor: MOTION
	var carry_fit: CARRY_CONTACT
	var hauler := 0
	var wet_time := 0.0
	var age := 0.0
	var last_ground := Vector3.INF
	var transfer_from := Vector3.INF
	var transfer_time := 0.0


class Hauler:
	var id := 0
	var enemy: Dictionary = {}
	var position := Vector3.ZERO
	var yaw := 0.0
	var state := HaulState.SEEK_CORPSE
	var carrying := 0
	var route := PackedVector3Array()
	var route_index := 0
	var elapsed := 0.0
	var deadline := 0.0
	var stall_time := 0.0
	var last_progress := Vector3.INF
	var stride := 0.0
	var idle_time := 0.0
	var seat_time := 0.0
	var seat_duration := 0.0
	var seat_entry: SLOTS.TRANSITION
	var seat_exit: SLOTS.TRANSITION
	var grasp_offset := Vector3.ZERO
	var grasp_time := 0.0
	var lift := 0.65
	var anchor: Node3D
	var avatar: MOTION
	var seat_token := 0
	var retired := false
	var standby := false
	var revived := false
	var dry_wait := -1.0
	var leaving_dry := false
	var lift_stage: Transform3D
	var lift_start: Vector3
	var victim_start: Vector3
	var carry_upper: Dictionary = {}
	var mount_from := Vector3.ZERO
	var mount_hips := Vector3.ZERO
	var carrier_rotation := Quaternion.IDENTITY
	var victim_rotation := Quaternion.IDENTITY


@export var headless_logic_only := false
var bodies: Dictionary[int, Body] = {}
var haulers: Dictionary[int, Hauler] = {}
var master_body := 0
var _pending_roster: Dictionary = {}
var _pending_allies: Array[int] = []
var _pending_enemies: Array[Dictionary] = []
var _resident_ids: Dictionary[int, bool] = {}
var _phase: PHASE
var _home: HOME
var _shop: SHOP
var _slots: SLOTS
var _player: PLAYER
var _pool: MeshInstance3D
var _master_anchor: Node3D
var _master_limb := ""
var master_carry_mode: StringName
var _master_pickup_from := Vector3.ZERO
var _master_grasp_offset := Vector3.ZERO
var _master_grasp_time := 0.0
var _hint: Label
var _hover: Dictionary = {}
var _effects: Node3D
var _corridor := PackedVector3Array()
var _entry_path := PackedVector3Array()
var _seat_ids: Array[String] = []
var _running := false
var _pose_clock := 0.0
var _seat_rng := RandomNumberGenerator.new()
var _enemy_entry_gap := 0.0
var _external_input_lock := false
var _shop_interact: Callable


func bind(shop: SHOP, phase: PHASE, home: HOME, slots: SLOTS, player: PLAYER = null,
		pool: MeshInstance3D = null, shop_interact := Callable()) -> void:
	_shop = shop
	_phase = phase
	_home = home
	_slots = slots
	_player = player
	_pool = pool
	_shop_interact = shop_interact
	_seat_rng.seed = 32981
	for id: int in SPA_ROUTE_NODES:
		_corridor.append(_home.spa_route_point(id))
	_entry_path = slots.slots.spa_submerged_seat_01.pose_steps.slice(1, -1)
	for id: String in _slots.slots:
		var row: Dictionary = _slots.slots[id]
		if row.floor_id == "B1" and row.zone_id == "spa" and row.activity_type in ["pool_sit", "pool_soak"]:
			_seat_ids.append(id)
	_seat_ids.sort_custom(func(a: String, b: String) -> bool:
		var a_is_seat: bool = _slots.slots[a].activity_type == "pool_sit"
		var b_is_seat: bool = _slots.slots[b].activity_type == "pool_sit"
		return a < b if a_is_seat == b_is_seat else a_is_seat)
	_master_anchor = Node3D.new()
	_master_anchor.name = "MasterCorpseDragAnchor"
	add_child(_master_anchor)
	_effects = Node3D.new()
	_effects.name = "RecoveryRipples"
	add_child(_effects)
	_phase.phase_changed.connect(_on_phase_changed)
	_shop.transaction_finished.connect(_on_transaction)
	_slots.vacate_requested.connect(_on_slot_vacated)
	if is_instance_valid(_player):
		_player.respawned.connect(_on_player_respawned)
	if not headless_logic_only:
		_build_hint()


func set_roster(roster: Dictionary) -> void:
	_pending_roster = roster.duplicate(true)


func _on_phase_changed(_old: int, next: int, _day: int) -> void:
	if next == PHASE.Phase.POST_BATTLE_REST:
		var roster := _pending_roster
		_pending_roster = {}
		_begin(roster)
	else:
		reset()


func _on_transaction(operation: StringName, result: Dictionary) -> void:
	if result.ok and operation in [&"start_new_run", &"advance_to_next_day"]:
		reset()
		if operation == &"start_new_run" and _phase.get_phase() == PHASE.Phase.POST_BATTLE_REST:
			_phase.set_phase(PHASE.Phase.MORNING_SHOP)


func _begin(roster: Dictionary) -> void:
	if roster.is_empty() or _running:
		return
	_running = true
	var held: Dictionary = roster.get("held_princess", {})
	var held_victim := int(held.get("victim_id", 0))
	for group in ["fallen_allies", "fallen_enemies"]:
		for row: Dictionary in roster[group]:
			var id := int(row.get("instance_id", row.get("enemy_id", 0)))
			var body := Body.new()
			body.star = int(row.get("star", 1))
			body.transport = StringName(row.get("transport", "drag"))
			body.name = String(_shop.get_unit_config(row.char_id).get("display_name", row.char_id))
			body.model = CORPSE.new()
			body.model.name = "Ragdoll_%d" % id
			body.model.headless_logic_only = headless_logic_only
			body.model.vrm_path = row.vrm_path
			body.model.current_character_id = row.char_id
			body.model.current_character_label = body.name
			body.model.initial_battle_pose = row.get("battle_pose", {})
			body.model.auto_start_ragdoll = id != held_victim
			body.model.position = to_local(row.position)
			body.model.rotation.y = float(row.get("yaw", 0.0))
			add_child(body.model)
			if not headless_logic_only and body.model.physical_bones.is_empty():
				body.model.dispose()
				push_error("Could not stage ragdoll for " + row.char_id)
				if id > 0:
					_pending_allies.append(id)
				else:
					_pending_enemies.append(row)
				continue
			body.last_ground = row.position
			bodies[id] = body
			if id > 0 and _home.set_spa_recovery_borrowed(id, true):
				_resident_ids[id] = true
	_home.spa_recovery_has_priority = not bodies.is_empty() or not _pending_allies.is_empty()
	for id: int in roster.surviving_allies:
		if not bodies.is_empty():
			_add_ally_hauler(id)
	for row: Dictionary in roster.surviving_enemies:
		_add_enemy(row, row.position)
	if bodies.has(held_victim) and not _continue_held_princess(held):
		bodies[held_victim].model.start_ragdoll()
	for row: Dictionary in _shop.bench:
		if haulers.size() >= bodies.size():
			break
		_add_ally_hauler(int(row.instance_id))


func _add_ally_hauler(id: int) -> void:
	if haulers.has(id) or bodies.has(id) or id in _pending_allies:
		return
	var point := _home.get_resident_position(id)
	if point.is_finite() and _home.set_spa_recovery_borrowed(id, true, false):
		_resident_ids[id] = true
		_create_hauler(id, point)


func _add_enemy(row: Dictionary, point: Vector3) -> Hauler:
	var id := int(row.enemy_id)
	var hauler := _create_hauler(id, point)
	hauler.enemy = {
		"enemy_id": id, "char_id": row.char_id, "vrm_path": row.vrm_path,
		"star": int(row.get("star", 1)),
	}
	hauler.yaw = float(row.get("yaw", 0.0))
	if not headless_logic_only:
		var model := load(String(row.vrm_path)) as PackedScene
		if model == null:
			return hauler
		var actor := MOTION.new()
		actor.preview_model = model
		actor.motion_resource = HOME.IDLE.resource_path
		actor.preview_pose_only = true
		actor.horizontal_motion_enabled = false
		hauler.anchor.add_child(actor)
		if actor.ready_for_review:
			actor.position.y = float(_shop.get_unit_config(row.char_id).sole_offset)
			MTOON.apply(actor.character, row.char_id, true)
			for mesh: MeshInstance3D in actor.character.find_children("*", "MeshInstance3D", true, false):
				for layer in [16, 17, 18]:
					mesh.set_layer_mask_value(layer, true)
			hauler.avatar = actor
		else:
			actor.queue_free()
	hauler.anchor.rotation.y = hauler.yaw
	return hauler


func _create_hauler(id: int, point: Vector3) -> Hauler:
	var hauler := Hauler.new()
	hauler.id = id
	hauler.position = point
	hauler.anchor = Node3D.new()
	hauler.anchor.name = "RecoveryHauler_%d" % id
	add_child(hauler.anchor, true)
	hauler.anchor.global_position = point
	var grip := Node3D.new()
	grip.name = "CorpseDragAnchor"
	hauler.anchor.add_child(grip)
	haulers[id] = hauler
	return hauler


func _physics_process(delta: float) -> void:
	if not headless_logic_only and _running:
		if is_instance_valid(_player) and master_body == 0 and not bodies.is_empty():
			_scan_aim(_player.global_position, Vector3.ZERO, Vector3.ZERO, true, true)
		elif not _hover.is_empty():
			_hover.clear()
			_update_hint()
		step_logic(delta)


func step_logic(delta: float) -> void:
	if not _running or delta <= 0.0 or not is_finite(delta):
		return
	# A seated enemy or returning carrier is still ours even with no bodies.
	# _resident_ids is phase-cleanup bookkeeping; Home may already own those actors.
	if (bodies.is_empty() and haulers.is_empty() and master_body == 0
			and _pending_allies.is_empty() and _pending_enemies.is_empty()
			and _pending_roster.is_empty() and _enemy_entry_gap <= 0.0):
		if not _hover.is_empty() or (is_instance_valid(_hint) and _hint.visible):
			_hover.clear()
			_update_hint()
		return
	if master_body != 0 and is_instance_valid(_player):
		_master_grasp_time += delta
		if master_carry_mode.is_empty():
			_master_anchor.global_position = _player.corpse_drag_grip() + _master_grasp_offset * _grasp_weight(_master_grasp_time)
		else:
			_step_master_carry(delta)
	_pose_clock += delta
	var pose_delta := 0.0
	if _pose_clock >= 1.0 / 30.0:
		var remainder := fmod(_pose_clock, 1.0 / 30.0)
		pose_delta = _pose_clock - remainder
		_pose_clock = remainder
	_enemy_entry_gap = maxf(0.0, _enemy_entry_gap - delta)
	for row: Dictionary in _pending_enemies:
		_stage_enemy_revival(row)
	_pending_enemies.clear()
	for id: int in bodies.keys():
		var body: Body = bodies[id]
		if body.hauler != 0 and not _has_carrier(body.hauler, id):
			_drop_body(id)
		_step_body(id, body, delta)
	for id: int in haulers.keys():
		var hauler: Hauler = haulers.get(id)
		if hauler != null:
			_step_hauler(hauler, delta, pose_delta)
	_seat_recovered()
	_home.spa_recovery_has_priority = not bodies.is_empty() or not _pending_allies.is_empty()
	_update_hint()


func _step_body(id: int, body: Body, delta: float) -> void:
	body.age += delta
	if body.carried:
		if body.age >= RESIDUAL_TIMEOUT or not _inside_villa(body.model.get_hips_world_position()):
			_begin_transfer(id, body)
		return
	body.model.step_logic(delta)
	var hips := body.model.get_hips_world_position()
	if body.transfer_from.is_finite():
		body.transfer_time = minf(1.2, body.transfer_time + delta)
		hips = body.transfer_from.lerp(POOL_RECOVERY, smoothstep(0.0, 1.2, body.transfer_time))
		body.model.move_hips_to(hips)
	elif not _inside_villa(hips):
		_drop_body(id)
		body.model.teleport_to_ground(body.last_ground)
		hips = body.model.get_hips_world_position()
	elif body.age >= RESIDUAL_TIMEOUT and master_body != id:
		_begin_transfer(id, body)
		return
	# The saved floor point always comes from the surveyed corridor or the original board cell.
	var safe := _nearest_corridor_floor(hips)
	if safe.is_finite() and safe.distance_squared_to(hips) < 1.1:
		body.last_ground = safe
	if _inside_water(hips):
		body.wet_time += delta
		if body.wet_time >= 0.6 - 0.0001:
			_revive(id, body, hips)
	else:
		body.wet_time = 0.0


func _inside_villa(point: Vector3) -> bool:
	if not point.is_finite() or point.y < -1.2 or point.y > 6.5:
		return false
	var xz := Vector2(point.x, point.z)
	if not VILLA_BOUNDS.has_point(xz):
		return false
	# Below L1, only the surveyed stair and the actual B1 deck/basin are valid.
	if point.y < 3.1 and not Rect2(58.9, 73.6, 13.5, 8.6).has_point(xz):
		return _nearest_corridor_floor(point).distance_squared_to(point) < 1.95
	return true


func _nearest_corridor_floor(point: Vector3) -> Vector3:
	var floor_point := Vector3.INF
	var distance := INF
	for i in range(1, _corridor.size()):
		var candidate := Geometry3D.get_closest_point_to_segment(point, _corridor[i - 1], _corridor[i])
		var separation := candidate.distance_squared_to(point)
		if separation < distance:
			distance = separation
			floor_point = candidate
	return floor_point


func _inside_water(point: Vector3) -> bool:
	if point.y < POOL_FLOOR or point.y > POOL_SURFACE:
		return false
	if _pool != null:
		return SPA.contains_water_point(_pool, point)
	return headless_logic_only and Rect2(63.2, 76.55, 6.5, 2.2).has_point(Vector2(point.x, point.z))


func _step_hauler(hauler: Hauler, delta: float, pose_delta: float) -> void:
	if hauler.id > 0 and not _home.get_resident_position(hauler.id).is_finite():
		_drop_body(hauler.carrying)
		hauler.anchor.queue_free()
		haulers.erase(hauler.id)
		return
	if hauler.seat_token > 0:
		_step_enemy_seat(hauler, delta, pose_delta)
		return
	if hauler.carrying != 0:
		var assigned: Body = bodies.get(hauler.carrying)
		if assigned == null or assigned.hauler != hauler.id:
			_clear_haul_task(hauler)
	if hauler.carrying == 0 and not hauler.revived and not hauler.leaving_dry and hauler.dry_wait < 0.0:
		var reserve_needed := _needs_standby()
		var may_take_work := not hauler.retired or hauler.standby or (reserve_needed and not _has_standby())
		if may_take_work:
			_claim_nearest(hauler)
			if hauler.carrying != 0:
				hauler.retired = false
				hauler.standby = false
			elif not hauler.retired or hauler.standby != reserve_needed:
				_retire_hauler(hauler, reserve_needed and not _has_standby(hauler.id))

	if not haulers.has(hauler.id):
		return
	var body: Body = bodies.get(hauler.carrying)
	if body != null and body.carried:
		_step_carry(hauler, body, delta, pose_delta)
		return
	var hauling := body != null and hauler.state == HaulState.DRAG_TO_SPA
	var walking := _walk(hauler, delta, DRAG_SPEED if hauling else HOME.WALK_SPEED)
	if not walking:
		hauler.idle_time += delta
	var grip := hauler.anchor.get_node("CorpseDragAnchor") as Node3D
	hauler.lift = move_toward(hauler.lift, PLAYER.corpse_grip_height(hauler.position), delta * 0.55)
	hauler.anchor.global_position = hauler.position
	hauler.anchor.global_rotation.y = hauler.yaw
	var offset := PLAYER.CORPSE_GRIP_OFFSET
	offset.y = hauler.lift
	grip.position = offset
	if hauling:
		hauler.grasp_time += delta
		grip.global_position += hauler.grasp_offset * _grasp_weight(hauler.grasp_time)
	_sample_hauler(hauler, walking, grip.global_position if hauling else Vector3.INF, pose_delta)
	if body == null:
		if hauler.retired and hauler.route_index >= hauler.route.size():
			if hauler.standby:
				return
			if hauler.id > 0:
				_home.return_spa_recovery_resident(hauler.id)
				_resident_ids.erase(hauler.id)
				hauler.anchor.queue_free()
				haulers.erase(hauler.id)
			else:
				_step_dry_enemy(hauler, delta)
		return
	hauler.elapsed += delta
	match hauler.state:
		HaulState.SEEK_CORPSE:
			if hauler.route_index >= hauler.route.size():
				var ankle := _pickup_point(body)
				if ankle.distance_to(hauler.position + Vector3.UP * 0.42) < 1.55:
					if body.transport in [EXECUTION.PRINCESS, EXECUTION.OTS] and _start_carry(hauler, body):
						return
					hauler.grasp_offset = ankle - grip.global_position
					hauler.grasp_time = 0.0
					grip.global_position = ankle
					hauler.state = HaulState.DRAG_TO_SPA
					body.model.start_drag("LeftFoot", grip)
					var route := _route_out_of_pool(hauler.position, _corridor[-1])
					route.append_array(_entry_path)
					_set_route(hauler, route, DRAG_SPEED)
					hauler.last_progress = body.model.get_hips_world_position()
					hauler.stall_time = 0.0
				else:
					_seek_ankle(hauler, body)
			elif hauler.elapsed >= hauler.deadline:
				_begin_transfer(hauler.carrying, body)
		HaulState.DRAG_TO_SPA:
			var hips := body.model.get_hips_world_position()
			if hips.distance_squared_to(hauler.last_progress) >= 0.45 * 0.45:
				hauler.last_progress = hips
				hauler.stall_time = 0.0
			elif grip.global_position.distance_squared_to(hips) > 1.9 * 1.9:
				hauler.stall_time += delta
			if hauler.route_index >= hauler.route.size():
				hauler.state = HaulState.DROP_IN_POOL
				hauler.elapsed = 0.0
				body.model.stop_drag()
			elif hauler.elapsed > hauler.deadline or hauler.stall_time > 7.0:
				_begin_transfer(hauler.carrying, body)
		HaulState.DROP_IN_POOL:
			if hauler.elapsed > 1.5:
				_begin_transfer(hauler.carrying, body)


func _carrier_avatar(hauler: Hauler) -> MOTION:
	return _home.get_spa_recovery_avatar(hauler.id) if hauler.id > 0 else hauler.avatar


func _continue_held_princess(held: Dictionary) -> bool:
	var hauler: Hauler = haulers.get(held.carrier_id)
	var body: Body = bodies[held.victim_id]
	if hauler == null:
		return false
	var carrier := _carrier_avatar(hauler)
	if not headless_logic_only and (carrier == null or not is_instance_valid(body.model.character_instance)):
		return false
	var frame: Transform3D = held.frame
	hauler.position = frame.origin
	hauler.yaw = frame.basis.get_euler().y
	hauler.anchor.global_transform = frame
	hauler.carrying = held.victim_id
	body.hauler = hauler.id
	body.carried = true
	body.transport = EXECUTION.PRINCESS
	if hauler.id > 0:
		_home.stage_spa_recovery_resident(hauler.id, hauler.position, hauler.yaw, 0.0, true, Vector3.INF, 0.0)
	if carrier != null:
		EXECUTION.restore_battle_pose(carrier, frame, held.carrier_pose)
	if headless_logic_only:
		body.model.move_hips_to(held.victim_hips)
	_begin_carry_walk(hauler, body, carrier, true)
	return true


func _start_carry(hauler: Hauler, body: Body) -> bool:
	var carrier := _carrier_avatar(hauler)
	if not headless_logic_only and (carrier == null or not is_instance_valid(body.model.character_instance)):
		return false
	hauler.victim_start = body.model.get_hips_world_position()
	hauler.lift_start = hauler.position
	var on_ground := Vector3(hauler.victim_start.x, body.last_ground.y, hauler.victim_start.z)
	var side := hauler.position - on_ground
	if side.slide(Vector3.UP).length_squared() < 0.01:
		side = -hauler.anchor.global_basis.z
	hauler.lift_stage = EXECUTION.stage_transform(EXECUTION.LIFT, hauler.position.lerp(on_ground, 0.5), side)
	body.model.stop_drag()
	body.model.stop_ragdoll()
	body.carried = true
	hauler.state = HaulState.LIFT_CORPSE
	hauler.elapsed = 0.0
	if carrier != null:
		if body.transport == EXECUTION.PRINCESS:
			EXECUTION.switch_pose(carrier, EXECUTION.path(EXECUTION.LIFT), true, true, 0.28)
		elif carrier.motion_resource != HOME.IDLE.resource_path:
			EXECUTION.switch_pose(carrier, HOME.IDLE.resource_path, false, false, 0.22)
	if not headless_logic_only:
		body.model.character_instance.transform = Transform3D.IDENTITY
		_create_carry_actor(body, true)
		body.carry_actor.sample_time(0.0)
	body.model.move_hips_to(hauler.victim_start)
	return true


func _create_carry_actor(body: Body, lifting: bool) -> void:
	body.carry_actor = MOTION.new()
	body.carry_actor.existing_character = body.model.character_instance
	body.carry_actor.motion_resource = _carry_victim_path(body, lifting)
	body.carry_actor.translation_policy = "shared_world"
	body.carry_actor.horizontal_motion_enabled = lifting
	body.model.add_child(body.carry_actor)


func _carry_victim_path(body: Body, lifting: bool) -> String:
	if body.transport == EXECUTION.OTS:
		return EXECUTION.path("carry_ots_walk_victim")
	if lifting:
		return EXECUTION.path(EXECUTION.LIFT, true)
	return EXECUTION.path("carry_princess_walk_victim")


func _step_carry(hauler: Hauler, body: Body, delta: float, pose_delta: float) -> void:
	hauler.elapsed += delta
	var carrier := _carrier_avatar(hauler)
	if hauler.state == HaulState.LIFT_CORPSE:
		_step_carry_lift(hauler, body, carrier, delta)
		return
	_walk(hauler, delta, DRAG_SPEED)
	hauler.anchor.global_position = hauler.position
	hauler.anchor.global_rotation.y = hauler.yaw
	body.model.global_transform = hauler.anchor.global_transform
	# Keep the distance-driven stride through turns, even while stopped.
	if hauler.id > 0:
		_home.stage_spa_recovery_resident(hauler.id, hauler.position, hauler.yaw, 0.0, true, Vector3.INF, 0.0)
	var weight := smoothstep(0.0, CARRY_MOUNT_TIME, hauler.elapsed)
	if carrier != null and body.carry_actor != null and pose_delta > 0.0:
		carrier.sample_time(fposmod(hauler.stride, carrier.duration))
		if not hauler.carry_upper.is_empty():
			EXECUTION.apply_carry_upper_body(carrier, hauler.carry_upper)
		carrier.apply_pose_blend(pose_delta)
		carrier.character.quaternion = hauler.carrier_rotation.slerp(Quaternion.IDENTITY, weight)
		body.carry_actor.sample_time(fposmod(hauler.elapsed, body.carry_actor.duration))
		body.carry_actor.apply_pose_blend(pose_delta)
		body.carry_actor.character.quaternion = hauler.victim_rotation.slerp(Quaternion.IDENTITY, weight)
		var forward := hauler.anchor.global_basis.z
		var mount := body.carry_fit.target_hips(forward)
		hauler.mount_hips = hauler.mount_from.lerp(hauler.anchor.to_local(mount), weight)
		body.model.move_hips_to(hauler.anchor.to_global(hauler.mount_hips))
		body.carry_fit.fit_arms(forward, weight)
	elif headless_logic_only:
		hauler.mount_hips = hauler.mount_from.lerp(_fallback_mount(body), weight)
		body.model.move_hips_to(hauler.anchor.to_global(hauler.mount_hips))
	if hauler.route_index >= hauler.route.size() or hauler.elapsed >= hauler.deadline:
		_begin_transfer(hauler.carrying, body)


func _step_carry_lift(hauler: Hauler, body: Body, carrier: MOTION, delta: float) -> void:
	var paired := body.transport == EXECUTION.PRINCESS
	var length := EXECUTION.duration(EXECUTION.LIFT, true) if paired else SHOULDER_PICKUP_TIME
	var time := minf(hauler.elapsed, length)
	var stage := hauler.lift_stage
	if paired:
		hauler.position = hauler.lift_start.lerp(stage.origin, smoothstep(0.0, CARRY_MOUNT_TIME, time))
		hauler.yaw = stage.basis.get_euler().y
	hauler.anchor.global_position = hauler.position
	hauler.anchor.global_rotation.y = hauler.yaw
	if hauler.id > 0:
		_home.stage_spa_recovery_resident(hauler.id, hauler.position, hauler.yaw, 0.0, false, Vector3.INF, 0.0)
	if carrier != null:
		carrier.sample_time(time if paired else fposmod(time, carrier.duration))
		carrier.apply_pose_blend(delta)
	if body.carry_actor != null:
		body.model.global_transform = stage if paired else hauler.anchor.global_transform
		body.carry_actor.sample_time(time)
	if not paired or body.carry_actor == null:
		var lift := smoothstep(0.0, length, time)
		body.model.move_hips_to(hauler.victim_start.lerp(hauler.anchor.to_global(_fallback_mount(body)), lift))
	elif time < CARRY_MOUNT_TIME:
		var hips := body.model.get_hips_world_position()
		body.model.move_hips_to(hauler.victim_start.lerp(hips, smoothstep(0.0, CARRY_MOUNT_TIME, time)))
	if time < length:
		return
	_begin_carry_walk(hauler, body, carrier)


func _begin_carry_walk(hauler: Hauler, body: Body, carrier: MOTION, held := false) -> void:
	hauler.mount_from = hauler.anchor.to_local(body.model.get_hips_world_position())
	hauler.mount_hips = hauler.mount_from
	if is_instance_valid(body.model.character_instance):
		var world_pose := body.model.character_instance.global_transform
		body.model.global_transform = hauler.anchor.global_transform
		body.model.character_instance.global_transform = world_pose
		if body.carry_actor == null:
			_create_carry_actor(body, false)
		hauler.victim_rotation = body.carry_actor.character.quaternion
		EXECUTION.switch_pose(body.carry_actor, _carry_victim_path(body, false), true, false, CARRY_MOUNT_TIME)
	if carrier != null:
		hauler.carrier_rotation = carrier.character.quaternion
		if held:
			# Use the same walking cradle as a floor pickup, blended from the report pose.
			var frame := hauler.anchor.global_transform
			var from := EXECUTION.capture_battle_pose(carrier, frame)
			var face := carrier.expression_driver.get_last_weights()
			carrier.translation_policy = "shared_world"
			carrier.horizontal_motion_enabled = true
			carrier.set_motion(EXECUTION.path(EXECUTION.LIFT), false, false)
			carrier.sample_time(carrier.duration)
			hauler.carry_upper = EXECUTION.carry_upper_body(carrier)
			EXECUTION.restore_battle_pose(carrier, frame, from)
			carrier.expression_driver.apply_weights(face)
		elif body.transport == EXECUTION.PRINCESS:
			hauler.carry_upper = EXECUTION.carry_upper_body(carrier)
		else:
			hauler.carry_upper.clear()
		EXECUTION.switch_pose(carrier, HOME.WALK.resource_path, false, false, CARRY_MOUNT_TIME)
		if body.carry_actor != null:
			body.carry_fit = CARRY_CONTACT.new(carrier, body.carry_actor, body.transport == EXECUTION.PRINCESS)
	hauler.state = HaulState.CARRY_TO_SPA
	hauler.stride = 0.0
	var route := _route_out_of_pool(hauler.position, _corridor[-1])
	route.append_array(_entry_path)
	_set_route(hauler, route, DRAG_SPEED)


func _fallback_mount(body: Body) -> Vector3:
	return PRINCESS_MOUNT if body.transport == EXECUTION.PRINCESS else SHOULDER_MOUNT


func _release_carry(body: Body) -> void:
	var hauler: Hauler = haulers.get(body.hauler)
	if hauler != null:
		var carrier := _carrier_avatar(hauler)
		if carrier != null:
			var carry_yaw := carrier.character.rotation.y
			if not is_zero_approx(carry_yaw):
				# Preserve facing if a manual grab interrupts the report crossfade.
				var model_position := carrier.character.global_position
				hauler.yaw += carry_yaw
				hauler.anchor.global_rotation.y = hauler.yaw
				if hauler.id > 0:
					_home.stage_spa_recovery_resident(hauler.id, hauler.position, hauler.yaw, 0.0, false, Vector3.INF, 0.0)
				carrier.character.quaternion = Quaternion.IDENTITY
				carrier.character.global_position = model_position
			EXECUTION.switch_pose(carrier, HOME.IDLE.resource_path, false, false)
		hauler.carry_upper.clear()
	body.carry_fit = null
	if is_instance_valid(body.carry_actor):
		body.carry_actor.queue_free()
		body.carry_actor = null
	body.carried = false
	body.model.start_ragdoll()
	if body.model.expression_driver != null:
		body.model.expression_driver.apply_closed_eyes()


func _has_carrier(carrier_id: int, body_id: int) -> bool:
	var carrier: Hauler = haulers.get(carrier_id)
	return (carrier != null and carrier.carrying == body_id and not carrier.retired
		and (carrier_id < 0 or _home.get_resident_position(carrier_id).is_finite()))


func _needs_standby() -> bool:
	# An assigned, player-held or not-yet-immersed body can still need a new
	# carrier. A body already in the automatic water transfer cannot.
	for body: Body in bodies.values():
		if not body.transfer_from.is_finite():
			return true
	return false


func _has_standby(except_id := 0) -> bool:
	for carrier: Hauler in haulers.values():
		if (carrier.id != except_id and carrier.standby
				and (carrier.id < 0 or _home.get_resident_position(carrier.id).is_finite())):
			return true
	return false


func _claim_nearest(hauler: Hauler) -> void:
	var best := INF
	var nearest := 0
	for id: int in bodies:
		var body := bodies[id]
		if body.hauler != 0 or master_body == id or body.transfer_from.is_finite() or body.wet_time > 0.0:
			continue
		var distance := hauler.position.distance_squared_to(body.model.get_hips_world_position())
		if distance < best:
			best = distance
			nearest = id
	if nearest == 0:
		return
	hauler.carrying = nearest
	bodies[nearest].hauler = hauler.id
	_seek_ankle(hauler, bodies[nearest])


func _pickup_point(body: Body) -> Vector3:
	return body.model.get_hips_world_position() if body.transport in [EXECUTION.PRINCESS, EXECUTION.OTS] else body.model.bone_world_position("LeftFoot")


func _seek_ankle(hauler: Hauler, body: Body) -> void:
	var ankle := _pickup_point(body)
	var side := (hauler.position - ankle).slide(Vector3.UP).normalized() * 0.36
	var target := Vector3(ankle.x, body.last_ground.y, ankle.z) + side
	if not headless_logic_only:
		var query := PhysicsRayQueryParameters3D.create(ankle + Vector3.UP * 0.85, ankle - Vector3.UP * 1.3, 1)
		var ground := get_world_3d().direct_space_state.intersect_ray(query)
		if not ground.is_empty() and ground.normal.y > 0.55:
			target.y = ground.position.y
	_set_route(hauler, _route_out_of_pool(hauler.position, target), HOME.WALK_SPEED)


func _route_out_of_pool(from: Vector3, to: Vector3) -> PackedVector3Array:
	if from.y < 0.48 and from.x >= _corridor[-1].x and from.z > _corridor[-1].z:
		var exit := _entry_path.duplicate()
		exit.reverse()
		exit.append(_corridor[-1])
		exit.append_array(_home.spa_route(_corridor[-1], to))
		return exit
	return _home.spa_route(from, to)


func _set_route(hauler: Hauler, route: PackedVector3Array, speed: float) -> void:
	hauler.route = route
	hauler.route_index = 0
	hauler.elapsed = 0.0
	var previous := hauler.position
	var length := 0.0
	for point: Vector3 in route:
		length += previous.distance_to(point)
		previous = point
	hauler.deadline = length / speed + 10.0


func _walk(hauler: Hauler, delta: float, speed: float) -> bool:
	while hauler.route_index < hauler.route.size():
		var target := hauler.route[hauler.route_index]
		var direction := target - hauler.position
		if direction.length_squared() <= 0.00000001:
			hauler.route_index += 1
			continue
		var heading := atan2(direction.x, direction.z)
		var turn := angle_difference(hauler.yaw, heading)
		if absf(turn) > PLAYER.CORPSE_TURN_THRESHOLD:
			hauler.yaw = rotate_toward(hauler.yaw, heading, PLAYER.CORPSE_TURN_SPEED * delta)
			return false
		var start := hauler.position
		hauler.position = start.move_toward(target, delta * speed)
		if hauler.position.is_equal_approx(target):
			hauler.route_index += 1
		var travel := (hauler.position - start).slide(Vector3.UP)
		if travel.length_squared() <= 0.00000001:
			return false
		hauler.yaw = heading
		hauler.stride += travel.length() / HOME.WALK_SPEED
		return true
	return false


func _grasp_weight(seconds: float) -> float:
	return 1.0 - smoothstep(0.0, GRASP_TIME, seconds)


func _sample_hauler(hauler: Hauler, walking: bool, grip: Vector3, pose_delta: float) -> void:
	var clock := hauler.stride if walking else hauler.idle_time
	if hauler.id > 0:
		_home.stage_spa_recovery_resident(hauler.id, hauler.position, hauler.yaw, clock, walking, grip, pose_delta)
	elif hauler.avatar != null and pose_delta > 0.0:
		var path: String = HOME.WALK.resource_path if walking else HOME.IDLE.resource_path
		if hauler.avatar.motion_resource != path:
			hauler.avatar.begin_pose_blend()
			hauler.avatar.set_motion(path, false, false)
		hauler.avatar.sample_time(fposmod(clock, hauler.avatar.duration))
		if grip.is_finite():
			hauler.avatar.fit_drag_hand(grip)
		hauler.avatar.apply_pose_blend(pose_delta)


func _begin_transfer(id: int, body: Body) -> void:
	var carrier_id := body.hauler
	var victim_name := body.name
	_drop_body(id)
	var hips := body.model.get_hips_world_position()
	# Do not sweep a live joint chain diagonally through a floor or a staircase.
	if hips.distance_to(POOL_RECOVERY) > 3.5:
		body.model.teleport_to_ground(POOL_RECOVERY + Vector3.UP * 0.35)
		if carrier_id != 0:
			speech_bug_cue.emit("bug_teleport", carrier_id, victim_name)
	body.transfer_from = body.model.get_hips_world_position()
	body.transfer_time = 0.0


func _drop_body(id: int) -> void:
	var body: Body = bodies.get(id)
	if body == null:
		return
	if body.carried:
		_release_carry(body)
	if master_body == id:
		release_master()
	elif is_instance_valid(body.model):
		body.model.stop_drag()
	if body.hauler != 0:
		var hauler: Hauler = haulers.get(body.hauler)
		if hauler != null and hauler.carrying == id:
			_clear_haul_task(hauler)
		body.hauler = 0


func _clear_haul_task(hauler: Hauler) -> void:
	hauler.carrying = 0
	hauler.state = HaulState.SEEK_CORPSE
	hauler.route.clear()
	hauler.route_index = 0


func _revive(id: int, body: Body, hips: Vector3) -> void:
	_drop_body(id)
	_ripple(hips, Color("#64e9ff"))
	var row := {
		"enemy_id": id, "char_id": body.model.current_character_id,
		"vrm_path": body.model.vrm_path, "star": body.star, "revived_today": true,
	}
	body.model.dispose()
	bodies.erase(id)
	if _hover.get("id", 0) == id:
		_hover.clear()
	if id > 0:
		_home.mark_revived_today(id)
		if _home.set_spa_recovery_borrowed(id, true, false):
			_home.stage_spa_recovery_resident(id, POOL_ENTRY, PI, 0.0, false)
			_pending_allies.append(id)
	else:
		_stage_enemy_revival(row)


func _stage_enemy_revival(row: Dictionary) -> void:
	var id := int(row.enemy_id)
	if haulers.has(id):
		return
	var revived := _add_enemy(row, _enemy_dry_stage())
	revived.retired = true
	revived.revived = true
	revived.dry_wait = 0.0


func _enemy_dry_stage() -> Vector3:
	var farthest := -1.0
	var result := ENEMY_RECOVERY_STAGES[0] as Vector3
	for point: Vector3 in ENEMY_RECOVERY_STAGES:
		var clearance := INF
		for other: Hauler in haulers.values():
			# Include actors headed to a dry waiting point, not only those already there.
			var other_point := other.position
			if other.dry_wait >= 0.0 and other.route_index < other.route.size():
				other_point = other.route[-1]
			clearance = minf(clearance, point.distance_squared_to(other_point))
		if clearance >= 0.58 * 0.58:
			return point
		if clearance > farthest:
			farthest = clearance
			result = point
	return result


func _allied_seats_pending() -> bool:
	return not _pending_allies.is_empty() or bodies.keys().any(func(id: int) -> bool: return id > 0)


func _step_dry_enemy(hauler: Hauler, delta: float) -> void:
	if hauler.leaving_dry:
		_adopt_enemy(hauler)
		return
	if not _allied_seats_pending() and _enemy_entry_gap <= 0.0 and _seat_enemy(hauler, true):
		_enemy_entry_gap = ENEMY_ENTRY_GAP
		return
	if hauler.dry_wait < 0.0:
		# An exhausted carrier has just reached the entrance; move aside before
		# waiting. Recovered enemies start at a dry point and skip this walk.
		hauler.dry_wait = 0.0
		_set_route(hauler, _dry_deck_route(hauler.position, _enemy_dry_stage()), HOME.WALK_SPEED)
		return
	hauler.dry_wait += delta
	if hauler.dry_wait >= ENEMY_DECK_WAIT:
		hauler.leaving_dry = true
		_set_route(hauler, _dry_deck_route(hauler.position, _home.spa_route_point(SPA_DRY_NODE)), HOME.WALK_SPEED)


func _dry_deck_route(from: Vector3, to: Vector3) -> PackedVector3Array:
	# The public graph may project this deck onto the battle board above it.
	# Pass the explicit dry mouth, never a graph-selected point on another floor.
	var mouth := _corridor[-1]
	var path := PackedVector3Array()
	if not from.is_equal_approx(mouth) and not to.is_equal_approx(mouth):
		path.append(mouth)
	path.append(to)
	return path


func _seat_recovered() -> void:
	for id in _pending_allies.duplicate():
		if not _home.get_resident_position(id).is_finite():
			_pending_allies.erase(id)
			continue
		for seat: String in _seat_ids:
			if not _slots.available(seat, id):
				continue
			_home.set_spa_recovery_borrowed(id, false)
			if _home.seat_spa_recovery_resident(id, seat):
				_pending_allies.erase(id)
				break


func _retire_hauler(hauler: Hauler, standby := false) -> void:
	hauler.retired = true
	hauler.standby = standby
	var route := _route_out_of_pool(hauler.position, _corridor[-1])
	if standby:
		route.append_array(_dry_deck_route(_corridor[-1], CARRIER_STANDBY))
	_set_route(hauler, route, HOME.WALK_SPEED)


func _enemy_seat(id: int) -> String:
	var seated := 0
	for hauler in haulers.values():
		seated += int(hauler.seat_token > 0)
	if seated >= ENEMY_SEAT_LIMIT:
		return ""
	for seat in _seat_ids:
		if _slots.available(seat, ENEMY_SLOT_OWNER_OFFSET + id):
			return seat
	return ""


func _seat_enemy(hauler: Hauler, walk_in := false) -> bool:
	var seat := _enemy_seat(hauler.id)
	var owner := ENEMY_SLOT_OWNER_OFFSET + hauler.id
	var token := _slots.reserve(seat, owner)
	if token == 0:
		return false
	hauler.seat_token = token
	hauler.seat_time = 0.0
	hauler.seat_duration = _seat_rng.randf_range(24.0, 40.0)
	var row: Dictionary = _slots.slots[seat]
	if walk_in:
		hauler.seat_entry = SLOTS.TRANSITION.enter(row, hauler.position, hauler.yaw)
	else:
		if not _slots.occupy(owner, token):
			_slots.release(owner, token)
			hauler.seat_token = 0
			return false
		hauler.position = SLOTS.TRANSITION.occupied_position(row)
		hauler.yaw = float(row.facing_yaw)
	hauler.anchor.global_position = hauler.position
	hauler.anchor.global_rotation.y = hauler.yaw
	_sample_enemy_seat(hauler, row, 0.0)
	return true


func _step_enemy_seat(hauler: Hauler, delta: float, pose_delta: float) -> void:
	var owner := ENEMY_SLOT_OWNER_OFFSET + hauler.id
	if not _slots.has_claim(owner, hauler.seat_token):
		_remove_enemy(hauler)
		return
	var row: Dictionary = _slots.slots[_slots.claim_slot(owner)]
	if hauler.seat_entry != null:
		hauler.seat_entry.step(delta)
		hauler.position = hauler.seat_entry.position
		hauler.yaw = hauler.seat_entry.yaw
		hauler.anchor.global_position = hauler.position
		hauler.anchor.global_rotation.y = hauler.yaw
		if hauler.seat_entry.stage == null:
			hauler.seat_entry = null
			_slots.occupy(owner, hauler.seat_token)
	elif hauler.seat_exit == null:
		hauler.seat_time += delta
		if hauler.seat_time >= hauler.seat_duration:
			_slots.begin_exit(owner, hauler.seat_token)
			hauler.seat_exit = SLOTS.TRANSITION.leave(row, hauler.position, hauler.yaw)
	else:
		hauler.seat_exit.step(delta)
		hauler.position = hauler.seat_exit.position
		hauler.yaw = hauler.seat_exit.yaw
		hauler.anchor.global_position = hauler.position
		hauler.anchor.global_rotation.y = hauler.yaw
		if hauler.seat_exit.stage == null:
			_slots.release(owner, hauler.seat_token)
			hauler.seat_token = 0
			_adopt_enemy(hauler)
			return
	if pose_delta > 0.0:
		_sample_enemy_seat(hauler, row, pose_delta)


func collect_speech_spa_seats(into: Array[Dictionary]) -> void:
	for hauler: Hauler in haulers.values():
		if hauler.id >= 0 or hauler.seat_token <= 0 or hauler.seat_entry != null or hauler.seat_exit != null:
			continue
		var owner := ENEMY_SLOT_OWNER_OFFSET + hauler.id
		if not _slots.has_claim(owner, hauler.seat_token) or _slots.get_status(_slots.claim_slot(owner)) != SLOTS.Status.OCCUPIED:
			continue
		if not is_instance_valid(hauler.avatar) or not hauler.avatar.is_visible_in_tree():
			continue
		var char_id: String = hauler.enemy.char_id
		var config := _shop.get_unit_config(char_id)
		into.append({"actor_id": str(HOME.enemy_visitor_id(hauler.id)), "char_id": char_id,
			"name": config.get("display_name", char_id), "faction": "enemy", "avatar": hauler.avatar,
			"zone_id": "b1_spa", "spa_seated": true})


func collect_speech_haulers(into: Array[Dictionary]) -> void:
	for hauler: Hauler in haulers.values():
		if hauler.carrying == 0 or hauler.state not in [HaulState.DRAG_TO_SPA, HaulState.CARRY_TO_SPA]:
			continue
		var body: Body = bodies.get(hauler.carrying)
		if body == null or not is_instance_valid(body.model):
			continue
		var avatar := _carrier_avatar(hauler)
		if not is_instance_valid(avatar) or not avatar.is_visible_in_tree():
			continue
		var is_ally := hauler.id > 0
		var char_id := ""
		var display_name := ""
		if is_ally:
			var actor_row := _home.speech_actor(hauler.id)
			if actor_row.is_empty():
				continue
			char_id = String(actor_row.char_id)
			display_name = String(actor_row.name)
		else:
			char_id = String(hauler.enemy.get("char_id", ""))
			display_name = String(_shop.get_unit_config(char_id).get("display_name", char_id))
		var mode := "princess" if body.transport == EXECUTION.PRINCESS else ("ots" if body.transport == EXECUTION.OTS else "drag")
		into.append({
			"actor_id": str(hauler.id) if is_ally else str(HOME.enemy_visitor_id(hauler.id)),
			"char_id": char_id, "name": display_name, "faction": "ally" if is_ally else "enemy",
			"avatar": avatar, "zone_id": "b1_spa",
			"transport": mode, "target_char_id": body.model.current_character_id,
			"target_name": body.name, "cross_faction": is_ally != (hauler.carrying > 0),
		})


func _sample_enemy_seat(hauler: Hauler, row: Dictionary, pose_delta: float) -> void:
	if is_instance_valid(hauler.avatar):
		var transition := hauler.seat_entry if hauler.seat_entry != null else hauler.seat_exit
		hauler.avatar.sample_daily_activity(_slots, row, transition, &"sit_talk", hauler.seat_time, pose_delta)


func _adopt_enemy(hauler: Hauler) -> void:
	hauler.enemy["revived_today"] = hauler.revived
	_home.adopt_postbattle_enemy_visitor(hauler.enemy, hauler.position, hauler.yaw, hauler.avatar)
	_remove_enemy(hauler)


func _on_slot_vacated(id: int, token: int) -> void:
	var hauler: Hauler = haulers.get(id - ENEMY_SLOT_OWNER_OFFSET)
	if hauler != null and hauler.seat_token == token:
		_remove_enemy(hauler)


func _remove_enemy(hauler: Hauler) -> void:
	_slots.release(ENEMY_SLOT_OWNER_OFFSET + hauler.id, hauler.seat_token)
	hauler.anchor.hide()
	for mesh: MeshInstance3D in hauler.anchor.find_children("*", "MeshInstance3D", true, false):
		mesh.mesh = null
	hauler.anchor.queue_free()
	haulers.erase(hauler.id)


func update_aim(player_point: Vector3, origin: Vector3, direction: Vector3, check_sight := false) -> void:
	_scan_aim(player_point, origin, direction, check_sight, false)


func _scan_aim(player_point: Vector3, origin: Vector3, direction: Vector3, check_sight: bool, from_camera: bool) -> void:
	_hover.clear()
	if not _running or master_body != 0:
		return
	var max_depth := -1.0
	var best := INF
	for id: int in bodies:
		var body := bodies[id]
		if body.transfer_from.is_finite():
			continue
		# Lazily construct the sight ray in this existing scan. A transfer-only
		# queue needs neither a viewport projection nor a collision query.
		if max_depth < 0.0:
			if _input_blocked():
				return
			if from_camera:
				var camera := _player.camera
				var crosshair := camera.get_viewport().get_visible_rect().get_center()
				origin = camera.project_ray_origin(crosshair)
				direction = camera.project_ray_normal(crosshair)
			max_depth = DRAG_RANGE + origin.distance_to(player_point)
			if check_sight:
				var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * max_depth, 1)
				if is_instance_valid(_player):
					ray.exclude = [_player.get_rid()]
				var obstruction := get_world_3d().direct_space_state.intersect_ray(ray)
				if not obstruction.is_empty():
					max_depth = origin.distance_to(obstruction.position) + 0.07
		var hit := body.model.get_closest_bone_to_ray(origin, direction, max_depth)
		if hit.is_empty() or hit.point.distance_squared_to(player_point + Vector3.UP * 0.45) > DRAG_RANGE * DRAG_RANGE:
			continue
		var score: float = hit.distance + 0.015 * hit.depth
		if score < best:
			best = score
			_hover = {"id": id, "limb": hit.bone_name, "point": hit.point}


func can_begin_master_carry(id: int) -> bool:
	var body: Body = bodies.get(id)
	return (_running and master_body == 0 and body != null and is_instance_valid(body.model)
		and not body.transfer_from.is_finite() and body.wet_time <= 0.0 and is_instance_valid(_player)
		and body.model.get_hips_world_position().distance_to(_player.global_position + Vector3.UP * 0.45) <= DRAG_RANGE)


func start_master_carry(id: int, mode: StringName) -> bool:
	if (mode not in [&"princess", &"ots"] or not can_begin_master_carry(id) or _external_input_lock
			or _player.tactical_input_locked or _player.is_h_performance_view_active() or _player.daily_walk_target.is_finite()):
		return false
	var body := bodies[id]
	if not headless_logic_only and not is_instance_valid(body.model.character_instance):
		return false
	var point := body.model.get_hips_world_position()
	var origin := _player.global_position + Vector3.UP * 0.65
	var ray := PhysicsRayQueryParameters3D.create(origin, point, 1, [_player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty() and (Vector3(hit.position) - point).length() > 0.16:
		return false
	_drop_body(id)
	body.transport = EXECUTION.PRINCESS if mode == &"princess" else EXECUTION.OTS
	body.model.stop_ragdoll()
	body.carried = true
	if not headless_logic_only:
		body.model.character_instance.transform = Transform3D.IDENTITY
		_create_carry_actor(body, false)
		body.carry_actor.sample_time(0.0)
	master_body = id
	master_carry_mode = mode
	_master_pickup_from = point
	_master_grasp_time = 0.0
	_hover.clear()
	_player.set_corpse_carry_mode(mode)
	_step_master_carry(0.0)
	_update_hint()
	return true


func _step_master_carry(delta: float) -> void:
	var body: Body = bodies.get(master_body)
	if body == null or not is_instance_valid(body.model):
		release_master()
		return
	var anchor := _player.visual.global_transform.orthonormalized()
	anchor.origin = _player.global_position
	body.model.global_transform = anchor
	if is_instance_valid(body.carry_actor):
		body.carry_actor.sample_time(fposmod(body.carry_actor.time + delta, body.carry_actor.duration))
	var mount := anchor * _fallback_mount(body)
	body.model.move_hips_to(_master_pickup_from.lerp(mount, smoothstep(0.0, SHOULDER_PICKUP_TIME, _master_grasp_time)))
	var feet := _player.global_position
	if feet.y < 0.85 and (feet - POOL_ENTRY).slide(Vector3.UP).length() <= 1.45:
		_begin_transfer(master_body, body)


func press_interact() -> bool:
	if master_body != 0:
		return release_master()
	if _input_blocked() or _hover.is_empty() or not bodies.has(_hover.id):
		return false
	var id: int = _hover.id
	var limb: String = _hover.limb
	var point: Vector3 = _hover.point
	_drop_body(id)
	var body := bodies[id]
	_master_anchor.global_position = point
	if not body.model.start_drag(limb, _master_anchor):
		return false
	master_body = id
	_master_limb = limb
	_hover.clear()
	if is_instance_valid(_player):
		_player.set_corpse_dragging(true)
		_master_grasp_offset = point - _player.corpse_drag_grip()
		_master_grasp_time = 0.0
	_update_hint()
	return true


func release_master() -> bool:
	if master_body == 0:
		return false
	var body: Body = bodies.get(master_body)
	if body != null and is_instance_valid(body.model):
		if not master_carry_mode.is_empty() and body.carried:
			_release_carry(body)
		else:
			body.model.stop_drag()
	master_body = 0
	master_carry_mode = &""
	_master_limb = ""
	_hover.clear()
	if is_instance_valid(_player):
		_player.set_corpse_carry_mode(&"")
	_update_hint()
	return true


func set_external_input_lock(active: bool) -> void:
	_external_input_lock = active
	if active:
		release_master()
		_hover.clear()
		_update_hint()


func _input_blocked() -> bool:
	return _external_input_lock or (_shop_interact.is_valid() and bool(_shop_interact.call())) or (
		is_instance_valid(_player) and (_player.tactical_input_locked or _player.is_h_performance_view_active()
			or _player.daily_walk_target.is_finite()))


func _on_player_respawned() -> void:
	release_master()


func _build_hint() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	_hint = Label.new()
	hud.add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -460.0
	_hint.offset_right = 460.0
	_hint.offset_top = -170.0
	_hint.offset_bottom = -134.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_outline_color", Color("#102332"))
	_hint.add_theme_constant_override("outline_size", 8)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.hide()


func _update_hint() -> void:
	if not is_instance_valid(_hint):
		return
	_hint.visible = master_body != 0 or not _hover.is_empty()
	if master_body != 0:
		_hint.text = "%s · %s  [E / Esc] 放下肢体  |  拖入 B1 复活 SPA 池即可复苏" % [
			bodies[master_body].name, CORPSE.GRABBABLE.get(_master_limb, "怀中" if master_carry_mode == &"princess" else "肩上")]
	elif not _hover.is_empty():
		_hint.text = "[E] 抓住 %s 的%s" % [bodies[_hover.id].name, CORPSE.GRABBABLE[_hover.limb]]


func _ripple(point: Vector3, tint: Color) -> void:
	if headless_logic_only:
		return
	var wave := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.9, 2.9)
	wave.mesh = plane
	var material := ShaderMaterial.new()
	material.shader = RING
	wave.material_override = material
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_effects.add_child(wave)
	wave.global_position = Vector3(point.x, POOL_SURFACE + 0.02, point.z)
	wave.set_instance_shader_parameter("tint", tint)
	var tween := wave.create_tween()
	tween.tween_method(func(value: float): wave.set_instance_shader_parameter("progress", value), 0.0, 1.0, 1.65)
	tween.tween_callback(wave.queue_free)


func reset() -> void:
	release_master()
	_running = false
	_enemy_entry_gap = 0.0
	_hover.clear()
	_pending_roster.clear()
	if is_instance_valid(_home):
		_home.spa_recovery_has_priority = false
	_pending_allies.clear()
	_pending_enemies.clear()
	for id: int in bodies:
		_drop_body(id)
		bodies[id].model.dispose()
	bodies.clear()
	for hauler in haulers.values():
		if hauler.id < 0:
			_remove_enemy(hauler)
		else:
			hauler.anchor.queue_free()
	haulers.clear()
	for id: int in _resident_ids:
		if is_instance_valid(_home):
			_home.return_spa_recovery_resident(id)
	_resident_ids.clear()
	if is_instance_valid(_effects):
		for wave in _effects.get_children():
			wave.hide()
			wave.queue_free()
	_update_hint()


func _exit_tree() -> void:
	reset()
