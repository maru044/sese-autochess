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
var _player: CharacterBody3D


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
		"fallen_enemies": [_row(-1, "noelle", Vector3(66.2, 3.455, 61.0)), _row(-3, "layla", Vector3(67.6, 3.455, 63.2))],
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
		_recovery.step_logic(STEP)
		_check(body.model.get_hips_world_position().distance_to(ally_point) < 0.22,
			"out-of-bounds hips return to the recorded safe ground")
	for i in 500:
		_recovery.step_logic(STEP)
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
	_recovery.step_logic(0.3)
	_check(_recovery.bodies.has(ally_id), "first 0.3 seconds of immersion preserve the body")
	_recovery.step_logic(0.3)
	_check(not _recovery.bodies.has(ally_id) and not _player.corpse_dragging and not _home.is_spa_recovery_borrowed(ally_id)
		and _home.get_daily_slot(ally_id).begins_with("spa_submerged_seat_"), "continuous immersion revives and seats the ally and drops Master's hold")
	var routed_to_stairs := false
	var reached_pool := false
	var allied_drag := previous_hauler > 0
	var enemy_drag := previous_hauler < 0
	for i in 1700:
		_recovery.step_logic(STEP)
		_home.step_logic(STEP)
		for hauler in _recovery.haulers.values():
			routed_to_stairs = routed_to_stairs or (hauler.state == RECOVERY.HaulState.DRAG_TO_SPA and hauler.lift > 0.69)
			reached_pool = reached_pool or hauler.state == RECOVERY.HaulState.DROP_IN_POOL
			if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA:
				allied_drag = allied_drag or hauler.id > 0
				enemy_drag = enemy_drag or hauler.id < 0
		if _recovery.bodies.is_empty() and _recovery.haulers.has(-2) and _recovery.haulers[-2].seat_token > 0:
			break
	_check(allied_drag and enemy_drag, "both an allied operator and an enemy captive perform live assignments")
	_check(routed_to_stairs and reached_pool and _recovery.bodies.is_empty(), "NPCs traverse B1 with a lifted grip and finish all transports")
	_check(_slots.claim_slot(RECOVERY.ENEMY_SLOT_OWNER_OFFSET - 2).begins_with("spa_")
		and _slots.claim_slot(SLOTS.PLAYER_ID).is_empty(), "captives can soak without taking the player's claim identity")
	_phase.advance_phase(_shop)
	_check(_recovery.haulers.is_empty() and _home.get_daily_slot(ally_id).is_empty()
		and _slots.claim_slot(RECOVERY.ENEMY_SLOT_OWNER_OFFSET - 2).is_empty(), "morning releases temporary seating and actors")

	_recovery.set_roster(roster)
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	body = _recovery.bodies[ally_id]
	_recovery.step_logic(STEP)
	_aim_at_ankle(body)
	_key(KEY_E)
	_check(_recovery.master_body == ally_id and _recovery.bodies.size() == 3, "starts the next rollover with active Master drag and residual bodies")
	var timed_out := 0
	for i in 200:
		_recovery.step_logic(STEP)
		for hauler in _recovery.haulers.values():
			if hauler.state == RECOVERY.HaulState.DRAG_TO_SPA:
				timed_out = hauler.carrying
				hauler.elapsed = hauler.deadline
				break
		if timed_out != 0:
			break
	_recovery.step_logic(STEP)
	_check(timed_out != 0 and _recovery.bodies[timed_out].transfer_from.is_finite(),
		"an overdue NPC drag hands off to the pool fallback")
	for i in 40:
		_recovery.step_logic(STEP)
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


func _verify_physics() -> void:
	var ground := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(9.0, 0.2, 9.0)
	collision.position.y = -0.1
	collision.shape = box
	ground.add_child(collision)
	_fixture.add_child(ground)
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


func _aim_at_ankle(body: RECOVERY.Body) -> void:
	var ankle := body.model.bone_world_position("LeftFoot")
	_player.global_position += ankle - _player.corpse_drag_grip()
	var origin := ankle + Vector3.UP * 1.4
	_recovery.update_aim(origin - Vector3.UP * 0.9, origin, Vector3.DOWN)


func _row(id: int, char_id: String, point: Vector3) -> Dictionary:
	return {"instance_id" if id > 0 else "enemy_id": id, "char_id": char_id,
		"vrm_path": _shop.get_unit_config(char_id).vrm_path, "position": point, "yaw": 0.0}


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
