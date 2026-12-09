extends SceneTree

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const CORPSE := preload("res://scripts/characters/corpse_ragdoll_controller.gd")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const MENU := preload("res://scripts/island/island_escape_menu.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const H_INTERACTION := preload("res://scripts/island/island_h_interaction_controller.gd")
const RUN_STATE := preload("res://scripts/autochess/autochess_run_state.gd")
const STEP := 0.05

var _pass := 0
var _fail := 0
var _shop := SHOP.new()
var _phase := PHASE.new()
var _slots := SLOTS.new()
var _home: HOME
var _director: DIRECTOR
var _recovery: RECOVERY
var _fixture := Node3D.new()
var _menu: MENU
var _terminal: TERMINAL
var _interaction: H_INTERACTION
var _shop_has_target := false
var _player: RECOVERY.PLAYER
var _drag_samples := {"ally": 0, "enemy": 0}
var _drag_forward := true
var _drag_monotonic := true
var _drag_grip_behind := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(_fixture)
	var orphan_floor := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if not _setup():
		quit(1)
		return
	await process_frame
	var baseline := _recovery.get_child_count()
	var roster := _verify_battle_roster()
	_check(not roster.is_empty(), "director exported the complete roster at 14:00")
	_verify_recovery()
	await process_frame
	await process_frame
	_check(_recovery.get_child_count() == baseline, "next-day cleanup restores fixture node count")
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphan_floor, "no orphan nodes after day rollover")
	await _verify_live_enemy_handoff()
	await _verify_physics()
	_fixture.queue_free()
	await process_frame
	await process_frame
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphan_floor, "fixture teardown leaves no orphan nodes")
	print("Autochess checkpoint 08: %d/%d PASS" % [_pass, _pass + _fail])
	quit(int(_fail > 0))


func _setup() -> bool:
	if not _check(_shop.start_new_run(140).ok and _slots.load_data(), "run and B1 slot data load"):
		return false
	_shop.gold = 100
	for i in 4:
		if not _check(_shop.buy_offer(i).ok, "buys owned fixture operator %d" % i):
			return false
	var courtyard := COURTYARD.instantiate()
	courtyard.position = HOME.L1_ORIGIN
	_fixture.add_child(courtyard)
	var board := BOARD.new()
	courtyard.add_child(board)
	board.bind(_shop, courtyard, _phase)
	_home = HOME.new()
	_home.headless_logic_only = true
	_fixture.add_child(_home)
	_home.bind(_shop, courtyard, board, _phase, _slots)
	_player = PLAYER.instantiate()
	_fixture.add_child(_player)
	_player.set_physics_process(false)
	_director = DIRECTOR.new()
	_fixture.add_child(_director)
	_director.bind(_shop, _phase, _home, board, courtyard)
	_director.set_process(false)
	_recovery = RECOVERY.new()
	_recovery.headless_logic_only = true
	_fixture.add_child(_recovery)
	_recovery.bind(_shop, _phase, _home, _slots, _player, null, func() -> bool: return _shop_has_target)
	_director.post_battle_roster_ready.connect(_recovery.set_roster)
	_terminal = TERMINAL.new()
	_fixture.add_child(_terminal)
	_terminal.bind(_shop, board, _player, _phase, _home)
	_interaction = H_INTERACTION.new()
	_interaction.logic_only = true
	_fixture.add_child(_interaction)
	if not _check(_interaction.bind(RUN_STATE.new(_shop), _phase, _home, _player, _terminal), "binds the real H assignment controller"):
		return false
	_terminal.open_changed.connect(func(active): _recovery.set_external_input_lock(active or _interaction.assignment_active))
	_interaction.assignment_changed.connect(func(active): _recovery.set_external_input_lock(active or _terminal.is_open()))
	_menu = MENU.new()
	_fixture.add_child(_menu)
	_menu.bind(_player, _terminal, _interaction)
	_menu.spa_recovery = _recovery
	return true


func _verify_battle_roster() -> Dictionary:
	_check(_shop.deploy_from_bench(0, 4, 4).ok, "deploys an operator against the real PVE wave")
	_phase.set_phase(PHASE.Phase.BATTLE)
	_director.resolve_remaining()
	var result := _director._engine.get_battle_status()
	if not _check(result.finished and result.has("post_battle_roster"), "battle engine records the final four-way roster"):
		return {}
	var stage := _director.post_battle_roster.duplicate(true)
	_check(stage.fallen_allies.size() == result.player_deaths and stage.fallen_enemies.size() == result.enemies_defeated
		and stage.surviving_allies.size() == result.player_alive and stage.surviving_enemies.size() == result.enemy_alive,
		"roster partitions the combatants by team and outcome")
	for group: String in ["fallen_allies", "fallen_enemies", "surviving_enemies"]:
		for row: Dictionary in stage[group]:
			_check(row.position.is_finite() and is_finite(row.yaw) and ResourceLoader.exists(row.vrm_path),
				"director projects %s to a world transform and VRM" % group)
	_director.enter_rest()
	_check(_recovery.bodies.size() == result.player_deaths + result.enemies_defeated, "battle phase hands the roster to recovery")
	_check(_shop.get_battle_outcome(1).bounty_gold == result.bounty_gold, "existing bounty settlement is preserved")
	_phase.advance_phase(_shop)
	return stage


func _verify_recovery() -> void:
	var ally: Dictionary = _shop.board[0]
	var performing: Dictionary = _shop.bench[0]
	var survivor: Dictionary = _shop.bench[1]
	var substitute: Dictionary = _shop.bench[2]
	var ally_id := int(ally.instance_id)
	var ally_point := Vector3(65.5, 3.455, 62.0)
	_home.update_battle_position(survivor.instance_id, Vector3(65.8, 3.455, 61.0))
	_home.set_h_performance_borrowed(performing.instance_id, true)
	var roster := {
		"fallen_allies": [_row(ally_id, ally.char_id, ally_point)],
		"fallen_enemies": [_row(-1, "noelle", Vector3(66.2, 3.455, 61.0), 2), _row(-3, "layla", Vector3(67.6, 3.455, 63.2))],
		"surviving_allies": [survivor.instance_id],
		"surviving_enemies": [_row(-2, "barbara", Vector3(66.9, 3.455, 61.0))],
	}
	_recovery.set_roster(roster)
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	_check(_recovery.bodies.size() == 3 and _home.is_spa_recovery_borrowed(ally_id), "spawns every fallen body and borrows the allied resident")
	_check(_recovery.haulers.has(survivor.instance_id) and _recovery.haulers.has(-2)
		and _recovery.haulers.has(substitute.instance_id) and not _recovery.haulers.has(performing.instance_id),
		"survivor and captive haul together with an idle substitute; H actor stays assigned")
	_home.set_h_performance_borrowed(performing.instance_id, false)
	var body := _recovery.bodies[ally_id]
	for out_of_bounds in [Vector3(65.5, -1.21, 62.0), Vector3(38.0, 4.0, 62.0)]:
		body.model.move_hips_to(out_of_bounds)
		_watch_drag(STEP)
		_check(body.model.get_hips_world_position().distance_to(ally_point) < 0.22,
			"out-of-bounds hips return to the recorded safe ground")
	for i in 500:
		_watch_drag(STEP)
		if body.hauler != 0 and body.model.current_state == CORPSE.State.DRAGGING:
			break
	var previous_hauler := body.hauler
	_check(previous_hauler != 0 and body.model.current_state == CORPSE.State.DRAGGING,
		"an NPC reaches a corpse and drags its ankle")
	var stairs := false
	for id: int in _recovery.haulers:
		var hauler := _recovery.haulers[id]
		if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA:
			stairs = stairs or hauler.route.has(_home.spa_route_point(381))
	_check(stairs, "NPC routing includes the surveyed B1 staircase")
	for i in 20:
		_watch_drag(STEP)
	_aim_at_ankle(body)
	_shop_has_target = true
	_key(KEY_E)
	_check(_recovery.master_body == 0, "shop E keeps priority in its interaction zone")
	_shop_has_target = false
	_key(KEY_E)
	_check(_recovery.master_body == ally_id and _player.corpse_dragging and body.hauler == 0
		and previous_hauler != 0 and _recovery.haulers[previous_hauler].carrying == 0, "E transfers an NPC drag to Master")
	_key(KEY_ESCAPE)
	_check(_recovery.master_body == 0 and not _player.corpse_dragging and not _menu.is_open(), "Escape drops the body before the quit menu")
	_aim_at_ankle(body)
	_key(KEY_E)
	_key(KEY_TAB)
	_check(_terminal.is_open() and _recovery.master_body == 0 and not _player.corpse_dragging, "opening Tab releases Master immediately")
	_key(KEY_TAB)
	_aim_at_ankle(body)
	_key(KEY_E)
	_key(KEY_H)
	_check(_interaction.assignment_active and _recovery.master_body == 0 and not _player.corpse_dragging, "entering H assignment releases Master immediately")
	_key(KEY_H)
	_aim_at_ankle(body)
	_key(KEY_E)
	var pool := RECOVERY.POOL_RECOVERY
	var grip := pool + (body.model.bone_world_position(body.model.dragged_bone_name) - body.model.get_hips_world_position())
	_player.global_position += grip - _player.corpse_drag_grip()
	body.model.move_hips_to(pool)
	_watch_drag(0.3)
	_check(_recovery.bodies.has(ally_id), "first 0.3 seconds of immersion preserve the body")
	_watch_drag(0.3)
	_check(not _recovery.bodies.has(ally_id) and not _player.corpse_dragging and not _home.is_spa_recovery_borrowed(ally_id)
		and _home.get_daily_slot(ally_id).begins_with("spa_submerged_seat_"), "continuous immersion revives and seats the ally and drops Master's hold")
	var revived: HOME.Resident = _home._residents[ally_id]
	var ally_seat: Dictionary = _slots.slots.get(revived.daily_id, {})
	_check(revived.daily_time == 0.0 and revived.daily_duration >= 24.0 and revived.daily_duration <= 40.0,
		"revived ally starts a fresh finite soak")
	var ally_exit := {"started": false, "deck": false}
	var routed_to_stairs := false
	var reached_pool := false
	var allied_drag := previous_hauler > 0
	var enemy_drag := previous_hauler < 0
	for i in 1700:
		_watch_drag(STEP)
		_home.step_logic(STEP)
		_watch_ally_spa_exit(ally_id, revived, ally_seat, ally_exit)
		for hauler in _recovery.haulers.values():
			routed_to_stairs = routed_to_stairs or (hauler.state == RECOVERY.HaulState.DRAG_TO_SPA and hauler.lift > 0.69)
			reached_pool = reached_pool or hauler.state == RECOVERY.HaulState.DROP_IN_POOL
			if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA:
				allied_drag = allied_drag or hauler.id > 0
				enemy_drag = enemy_drag or hauler.id < 0
		if _recovery.bodies.is_empty() and _recovery.haulers.has(-2) and _recovery.haulers[-2].seat_token > 0:
			break
	_check(_drag_samples.ally > 0 and _drag_samples.enemy > 0, "records moving drag frames from both teams")
	_check(_drag_forward, "every moving drag frame faces the travel direction with dot greater than 0.5")
	_check(_drag_monotonic, "moving drag frames advance A05 at the measured travel cadence")
	_check(_drag_grip_behind, "settled NPC grip stays at the rear-side offset")
	_check(allied_drag and enemy_drag, "both an allied operator and an enemy captive perform live assignments")
	_check(routed_to_stairs and reached_pool and _recovery.bodies.is_empty(), "NPCs traverse B1 with a lifted grip and finish all transports")
	_check(_slots.claim_slot(RECOVERY.ENEMY_SLOT_OWNER_OFFSET - 2).begins_with("spa_")
		and _slots.claim_slot(SLOTS.PLAYER_ID).is_empty(), "captives can soak without taking the player's claim identity")
	if _recovery.haulers.has(-2):
		var captive: RECOVERY.Hauler = _recovery.haulers[-2]
		var seat := _slots.claim_slot(RECOVERY.ENEMY_SLOT_OWNER_OFFSET - 2)
		var reserved_before_sitting := false
		var zero_while_entering := true
		for i in 600:
			if captive.seat_entry == null:
				break
			reserved_before_sitting = reserved_before_sitting or _slots.get_status(seat) == SLOTS.Status.RESERVED
			zero_while_entering = zero_while_entering and captive.seat_time == 0.0
			_watch_drag(1.0 / 60.0)
		_check(reserved_before_sitting and zero_while_entering and captive.seat_entry == null
			and _slots.get_status(seat) == SLOTS.Status.OCCUPIED, "walking into the pool keeps a reservation and starts no soak clock")
		var seat_time := captive.seat_time
		for i in 7:
			_watch_drag(1.0 / 60.0)
		_check(absf(captive.seat_time - seat_time - 7.0 / 60.0) < 0.0001,
			"enemy seated clock accumulates every physics frame")
	_verify_spa_departures(ally_id, revived, ally_seat, ally_exit)
	_phase.advance_phase(_shop)
	_check(_home.get_enemy_visitors().is_empty() and not _home._residents.has(HOME.enemy_visitor_id(-2))
		and _slots.claim_slot(HOME.enemy_visitor_id(-2)).is_empty(), "10:00 removes adopted visitors and their public slot claims")
	_check(_recovery.haulers.is_empty() and _home.get_daily_slot(ally_id).is_empty()
		and _slots.claim_slot(RECOVERY.ENEMY_SLOT_OWNER_OFFSET - 2).is_empty(), "morning releases temporary seating and actors")

	_recovery.set_roster(roster)
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	body = _recovery.bodies[ally_id]
	_watch_drag(STEP)
	_aim_at_ankle(body)
	_key(KEY_E)
	_check(_recovery.master_body == ally_id and _recovery.bodies.size() == 3, "starts the next rollover with active Master drag and residual bodies")
	var timed_out := 0
	for i in 200:
		_watch_drag(STEP)
		for hauler in _recovery.haulers.values():
			if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA:
				timed_out = hauler.carrying
				hauler.elapsed = hauler.deadline
				break
		if timed_out != 0:
			break
	_watch_drag(STEP)
	_check(timed_out != 0 and _recovery.bodies[timed_out].transfer_from.is_finite(),
		"an overdue NPC drag hands off to the pool fallback")
	for i in 40:
		_watch_drag(STEP)
	_check(not _recovery.bodies.has(timed_out) and _recovery.bodies.has(ally_id),
		"the overdue body revives without dropping the unrelated Master hold")
	_phase.advance_phase(_shop)
	_check(_phase.get_clock_text() == "10:00" and _recovery.master_body == 0 and not _player.corpse_dragging
		and _recovery.bodies.is_empty() and _recovery.haulers.is_empty() and not _home.is_spa_recovery_borrowed(ally_id),
		"10:00 forcibly resets drag, actors, corpses and borrowing")
	_recovery.set_roster(roster)
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	_check(_shop.start_new_run(148).ok and _phase.get_clock_text() == "10:00" and _recovery.bodies.is_empty()
		and _recovery.haulers.is_empty(), "new run also clears outstanding recovery")


func _watch_ally_spa_exit(id: int, resident: HOME.Resident, seat: Dictionary, observed: Dictionary) -> void:
	if seat.is_empty():
		return
	if resident.state == HOME.ResidentState.DAILY_EXIT and resident.daily_id == seat.slot_id:
		observed.started = resident.rest_spa_finished and _slots.get_status(seat.slot_id) == SLOTS.Status.EXITING
	elif observed.started and resident.position.is_equal_approx(seat.exit_pos):
		observed.deck = observed.deck or (_slots.claim_slot(id).is_empty() and not _home._spa_recovery_seated.has(id))


func _verify_spa_departures(ally_id: int, ally: HOME.Resident, ally_seat: Dictionary, ally_exit: Dictionary) -> void:
	var enemy_id := -2
	var owner := RECOVERY.ENEMY_SLOT_OWNER_OFFSET + enemy_id
	var captive: RECOVERY.Hauler = _recovery.haulers.get(enemy_id)
	if not _check(captive != null and captive.seat_duration >= 24.0 and captive.seat_duration <= 40.0, "captives soak for a finite duration"):
		return
	var seat_id := _slots.claim_slot(owner)
	var enemy_seat: Dictionary = _slots.slots[seat_id]
	var visitor_id := HOME.enemy_visitor_id(enemy_id)
	var stood := false
	var walked := false
	var exit_forward := true
	var enemy_deck := false
	var ally_was_walking := false
	var enemy_was_walking := false
	var ally_reached := false
	var enemy_reached := false
	for i in 2600:
		var before := captive.position
		var previous_stride := 0.0 if captive.seat_exit == null else captive.seat_exit.walk_distance
		var already_visited := _home._residents.has(visitor_id)
		_watch_drag(STEP)
		if captive.seat_exit != null and not already_visited:
			var stage := captive.seat_exit.stage
			var travel := (captive.position - before).slide(Vector3.UP)
			if stage != null and stage.motion == &"sit_exit":
				stood = stood or (_slots.get_status(seat_id) == SLOTS.Status.EXITING
					and captive.seat_time >= captive.seat_duration and captive.position.is_equal_approx(before))
			if travel.length_squared() > 0.00000001:
				var forward := Vector3(sin(captive.yaw), 0.0, cos(captive.yaw))
				exit_forward = exit_forward and stood and forward.dot(travel.normalized()) > 0.5
				exit_forward = exit_forward and captive.seat_exit.walk_distance > previous_stride
				walked = true
			if stage == null and _home._residents.has(visitor_id):
				var guest: HOME.Resident = _home._residents[visitor_id]
				enemy_deck = guest.position.is_equal_approx(enemy_seat.exit_pos) and guest.rest_spa_finished
				enemy_deck = enemy_deck and guest.graph_anchor == _home._spa_route_node(enemy_seat.exit_pos)
				enemy_deck = enemy_deck and _slots.claim_slot(owner).is_empty() and not _recovery.haulers.has(enemy_id)
		_home.step_logic(STEP)
		_watch_ally_spa_exit(ally_id, ally, ally_seat, ally_exit)
		var ally_slot: Dictionary = _slots.slots.get(ally.daily_id, {})
		if ally_exit.deck and not ally_slot.is_empty() and ally_slot.zone_id != "spa":
			ally_was_walking = ally_was_walking or ally.state == HOME.ResidentState.DAILY_WALK
			ally_reached = ally_reached or (ally.state == HOME.ResidentState.DAILY_OCCUPY and ally.position.y > 3.0)
		var visitor: HOME.Resident = _home._residents.get(visitor_id)
		if visitor != null:
			var venue: Dictionary = _slots.slots.get(visitor.daily_id, {})
			if not venue.is_empty() and venue.floor_id == "L1" and venue.zone_id in ["lounge", "west_garden", "connector", "seabar"]:
				enemy_was_walking = enemy_was_walking or visitor.state == HOME.ResidentState.DAILY_WALK
				enemy_reached = enemy_reached or (visitor.state == HOME.ResidentState.DAILY_OCCUPY and visitor.position.y > 3.0)
		if ally_reached and enemy_reached:
			break
	_check(ally_exit.started and ally_exit.deck, "ally times out through DAILY_EXIT and releases recovery seating at the deck")
	_check(ally_was_walking and ally_reached, "revived ally walks to a daily slot outside B1 SPA")
	_check(stood and walked and exit_forward, "captive stands in place and takes only forward A05 steps out of the pool")
	_check(enemy_deck and enemy_was_walking and enemy_reached, "captive transfers at the deck and walks to a public L1 slot")
	var revived_enemy: Dictionary = _home._enemy_visitors.get(HOME.enemy_visitor_id(-1), {})
	_check(revived_enemy.get("star") == 2 and revived_enemy.get("char_id") == "noelle"
		and revived_enemy.get("vrm_path") == _shop.get_unit_config("noelle").vrm_path,
		"fallen two-star enemy preserves its metadata through revival and adoption")


func _verify_live_enemy_handoff() -> void:
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	_recovery.headless_logic_only = false
	var enemy_id := -12
	var visitor_id := HOME.enemy_visitor_id(enemy_id)
	var captive := _recovery._add_enemy(_row(enemy_id, "barbara", RECOVERY.POOL_ENTRY), RECOVERY.POOL_ENTRY)
	_recovery.headless_logic_only = true
	if not _check(captive.avatar != null and _recovery._seat_enemy(captive), "seats a live enemy avatar for handoff"):
		_recovery.reset()
		return
	var avatar := captive.avatar
	var recovery_anchor := captive.anchor
	captive.seat_time = captive.seat_duration
	for i in 500:
		_recovery._step_enemy_seat(captive, 1.0 / 30.0, 1.0 / 30.0)
		if not _recovery.haulers.has(enemy_id):
			break
	var actor: HOME.Actor = _home._active.get(visitor_id)
	_check(actor != null and actor.avatar == avatar and avatar.get_parent() == actor.anchor,
		"the rendered enemy keeps the same avatar when entering home roaming")
	await process_frame
	_check(not is_instance_valid(recovery_anchor) and is_instance_valid(avatar), "temporary hauler is freed after transferring the avatar")
	_check(_shop.start_new_run(149).ok and _home.get_enemy_visitors().is_empty(), "new run clears adopted enemies")
	await process_frame
	_check(not is_instance_valid(avatar) and not _home._residents.has(visitor_id),
		"new run frees the adopted avatar and its resident record")


func _watch_drag(delta: float) -> void:
	var before := {}
	for hauler: RECOVERY.Hauler in _recovery.haulers.values():
		if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA:
			before[hauler.id] = [hauler.position, hauler.stride]
	_recovery.step_logic(delta)
	for hauler: RECOVERY.Hauler in _recovery.haulers.values():
		if not before.has(hauler.id):
			continue
		var travel: Vector3 = (hauler.position - before[hauler.id][0]).slide(Vector3.UP)
		var phase_delta: float = hauler.stride - before[hauler.id][1]
		_drag_monotonic = _drag_monotonic and phase_delta >= 0.0
		if travel.length_squared() <= 0.00000001:
			continue
		var forward := Vector3(sin(hauler.yaw), 0.0, cos(hauler.yaw))
		_drag_forward = _drag_forward and forward.dot(travel.normalized()) > 0.5
		_drag_monotonic = _drag_monotonic and phase_delta > 0.0 and absf(phase_delta - travel.length() / HOME.WALK_SPEED) < 0.0001
		if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA and hauler.grasp_time >= RECOVERY.GRASP_TIME:
			var anchor := hauler.anchor.get_node("CorpseDragAnchor") as Node3D
			_drag_grip_behind = _drag_grip_behind and anchor.position.z < 0.0
		var team := "ally" if hauler.id > 0 else "enemy"
		_drag_samples[team] += 1


func _verify_physics() -> void:
	var ground := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(9.0, 0.2, 9.0)
	collision.position.y = -0.1
	collision.shape = box
	ground.add_child(collision)
	_fixture.add_child(ground)
	await _verify_master_walk()
	var body := CORPSE.new()
	body.vrm_path = _shop.get_unit_config("noelle").vrm_path
	body.current_character_id = "noelle"
	body.position = Vector3(0, 0.2, 0)
	_fixture.add_child(body)
	_check(body.physical_bones.size() == 16 and body.physical_bones.values().all(
		func(bone: PhysicalBone3D) -> bool: return bone.collision_layer == 4 and bone.collision_mask == 1),
		"real VRM builds all 16 isolated physical bones")
	await physics_frame
	await physics_frame
	var before := body.get_hips_world_position()
	body.teleport_to_ground(Vector3(2.0, 0.0, 0.0))
	_check(body.get_hips_world_position().distance_to(Vector3(2.0, 0.18, 0.0)) < 0.025 and before.distance_to(body.get_hips_world_position()) > 1.0,
		"physical teleport translates the 16-body chain and resets momentum")
	for i in 18:
		await physics_frame
	_check(body.get_hips_world_position().x > 1.6 and body.get_hips_world_position().y > -0.1, "translated hips stay above the live physics floor")
	body.dispose()
	body.dispose()
	await process_frame
	_check(not is_instance_valid(body), "disposing the physical controller twice frees it safely")


func _verify_master_walk() -> void:
	_player.global_position = Vector3(0, 0.025, 1.2)
	_player.velocity = Vector3.ZERO
	_player.automation_enabled = true
	_player.camera_pivot.rotation.y = 0.0
	_player.visual.rotation.y = 0.0
	_player.set_physics_process(true)
	for i in 8:
		await physics_frame
	_player.set_corpse_dragging(true)
	_player.test_move = Vector2(0.0, -0.55)
	var followed_travel := true
	var positive_cadence := true
	var walking_frames := 0
	var return_frames := 0
	var before := _player.global_position
	for i in 85:
		await physics_frame
		var travel := (_player.global_position - before).slide(Vector3.UP)
		before = _player.global_position
		if i == 25:
			_player.test_move = -_player.test_move
		if travel.length_squared() <= 0.00000001:
			continue
		var forward: Vector3 = _player.visual.global_basis.z.normalized()
		followed_travel = followed_travel and forward.dot(travel.normalized()) > 0.5
		if _player.actor.state == &"walk":
			var phase_rate: float = _player.actor.animation_player.speed_scale
			var speed := travel.length() / _player.get_physics_process_delta_time()
			positive_cadence = positive_cadence and phase_rate > 0.0 and absf(phase_rate - speed / _player.walking_speed) < 0.001
			walking_frames += 1
			return_frames += int(travel.z > 0.001)
	_check(followed_travel and walking_frames > 30 and return_frames > 10, "Master faces measured drag motion before and after turning around")
	_check(positive_cadence, "Master plays walk forward at the measured travel cadence")
	var grip: Vector3 = _player.visual.to_local(_player.corpse_drag_grip())
	_check(grip.is_equal_approx(RECOVERY.PLAYER.CORPSE_GRIP_OFFSET) and grip.z < 0.0,
		"Master grip stays at a stable rear-side offset")
	_player.test_move = Vector2.ZERO
	_player.set_corpse_dragging(false)
	_player.set_physics_process(false)


func _aim_at_ankle(body: RECOVERY.Body) -> void:
	var ankle := body.model.bone_world_position("LeftFoot")
	_player.global_position += ankle - _player.corpse_drag_grip()
	var origin := ankle + Vector3.UP * 1.4
	_recovery.update_aim(origin - Vector3.UP * 0.9, origin, Vector3.DOWN)


func _row(id: int, char_id: String, point: Vector3, star := 1) -> Dictionary:
	return {"instance_id" if id > 0 else "enemy_id": id, "char_id": char_id,
		"vrm_path": _shop.get_unit_config(char_id).vrm_path, "position": point, "yaw": 0.0, "star": star}


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	_menu._input(event)


func _check(ok: bool, message: String) -> bool:
	if ok:
		_pass += 1
	else:
		_fail += 1
		push_error("FAIL: " + message)
	return ok
