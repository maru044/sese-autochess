extends SceneTree
## Regression for changing NPC jobs while a different body is still in the SPA queue.

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const REC := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const DT := 1.0 / 60.0
var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var solo := _fixture()
	if _check(solo.ok, "single-carrier fixture binds successfully"):
		_player_holds_remaining_body(solo)
	solo.host.queue_free()
	await process_frame
	var change := _fixture()
	if _check(change.ok, "carrier-loss fixture binds successfully"):
		_reassign_after_sale(change)
	change.host.queue_free()
	await process_frame
	print("Autochess SPA carrier release: %d/%d PASS" % [passed, passed + failed])
	quit(int(failed > 0))


func _fixture() -> Dictionary:
	var host := Node3D.new()
	root.add_child(host)
	var shop := SHOP.new()
	var ok: bool = shop.start_new_run(140).ok
	shop.gold = 100
	ok = shop.buy_offer(0).ok and ok
	var phase := PHASE.new()
	var slots := SLOTS.new()
	ok = slots.load_data() and ok
	var court := COURT.instantiate()
	court.position = HOME.L1_ORIGIN
	host.add_child(court)
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	host.add_child(home)
	home.bind(shop, court, board, phase, slots)
	var player: REC.PLAYER = PLAYER.instantiate()
	host.add_child(player)
	player.set_physics_process(false)
	var recovery := REC.new()
	recovery.headless_logic_only = true
	host.add_child(recovery)
	recovery.bind(shop, phase, home, slots, player)
	return {"host":host, "shop":shop, "phase":phase, "home":home, "slots":slots,
		"player":player, "recovery":recovery, "ok":ok}


func _player_holds_remaining_body(fixture: Dictionary) -> void:
	var shop: SHOP = fixture.shop
	var home: HOME = fixture.home
	var phase: PHASE = fixture.phase
	var recovery: REC = fixture.recovery
	var player: REC.PLAYER = fixture.player
	for row: Dictionary in shop.bench:
		home.set_h_performance_borrowed(row.instance_id, true)
	var stable := _enemy(shop, -13, "noelle", Vector3(66.2, 3.455, 61.0))
	var delivered := _enemy(shop, -11, "layla", Vector3(66.0, 3.455, 62.0))
	delivered["transport"] = REC.EXECUTION.PRINCESS
	var worker := _enemy(shop, -21, "barbara", Vector3(66.0, 3.455, 62.6))
	recovery.set_roster({"fallen_allies": [], "fallen_enemies": [stable, delivered],
		"surviving_allies": [], "surviving_enemies": [worker]})
	phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	if not _check(recovery.haulers.size() == 1 and recovery.bodies.size() == 2,
			"the helper cannot mask the single available carrier"):
		return
	var held: REC.Body = recovery.bodies[-13]
	var ankle := held.model.bone_world_position("LeftFoot")
	player.global_position += ankle - player.corpse_drag_grip()
	recovery.update_aim(ankle + Vector3.UP * 0.5, ankle + Vector3.UP * 1.4, Vector3.DOWN)
	if not _check(recovery.press_interact() and recovery.master_body == -13, "player manually holds the other body"):
		return
	var drop_frame := -1
	var half_metre_frame := -1
	var second_claim_frame := -1
	var drop_at := Vector3.INF
	var moved_while_still_held := false
	var no_snap := true
	const RELEASE_FRAME := 3900
	for i in 7200:
		if i == RELEASE_FRAME:
			_check(recovery.release_master(), "player releases the outstanding body")
		var before: REC.Hauler = recovery.haulers.get(-21)
		var carried_first := before != null and before.carrying == -11
		var previous_position := before.position if before != null else Vector3.INF
		_step(fixture)
		var hauler: REC.Hauler = recovery.haulers.get(-21)
		if hauler == null:
			continue
		if carried_first and hauler.carrying == 0 and drop_frame < 0:
			drop_frame = i
			drop_at = hauler.position
		if drop_frame >= 0 and i < RELEASE_FRAME:
			no_snap = no_snap and previous_position.distance_to(hauler.position) <= HOME.WALK_SPEED * DT + 0.001
			if half_metre_frame < 0 and hauler.position.distance_to(drop_at) >= 0.5:
				half_metre_frame = i
				moved_while_still_held = recovery.master_body == -13 and recovery.bodies.has(-13)
		if recovery.bodies.has(-13) and recovery.bodies[-13].hauler == -21 and second_claim_frame < 0:
			second_claim_frame = i
		if not recovery.bodies.has(-13):
			break
	print("HELD seconds to walk 0.5m: %.3f; seconds to reassignment: %.3f"
		% [(half_metre_frame - drop_frame) * DT, (second_claim_frame - RELEASE_FRAME + 1) * DT])
	_check(drop_frame >= 0 and half_metre_frame > drop_frame and half_metre_frame - drop_frame <= 90
		and moved_while_still_held and no_snap, "finished carrier walks away while the player still holds another body")
	_check(second_claim_frame >= RELEASE_FRAME and second_claim_frame - RELEASE_FRAME <= 2
		and recovery.bodies.is_empty(), "only carrier claims the released job again and finishes the queue")
	_verify_dawn(fixture)


func _reassign_after_sale(fixture: Dictionary) -> void:
	var shop: SHOP = fixture.shop
	var home: HOME = fixture.home
	var phase: PHASE = fixture.phase
	var recovery: REC = fixture.recovery
	var ally := int(shop.bench[0].instance_id)
	var point := Vector3(65.7, 3.455, 62.0)
	home.update_battle_position(ally, point)
	recovery.set_roster({"fallen_allies": [],
		"fallen_enemies": [_enemy(shop, -12, "noelle", point + Vector3(0.35, 0.0, 0.0))],
		"surviving_allies": [ally],
		"surviving_enemies": [_enemy(shop, -22, "barbara", Vector3(66.0, 3.455, 63.0))]})
	phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	for i in 120:
		_step(fixture)
		if recovery.haulers[ally].state == REC.HaulState.DRAG_TO_SPA:
			break
	if not _check(recovery.bodies.has(-12) and recovery.bodies[-12].hauler == ally
		and recovery.haulers.has(-22) and recovery.haulers[-22].standby, "ally takes the body and the other carrier is available"):
		return
	_check(shop.sell_bench_unit(0).ok and not home.get_resident_position(ally).is_finite(), "selling removes the assigned ally")
	for i in 3:
		_step(fixture)
	_check(not recovery.haulers.has(ally) and recovery.bodies.has(-12) and recovery.bodies[-12].hauler == -22
		and recovery.haulers[-22].carrying == -12, "loss of a carrier releases its claim and gives the same job to the reserve")
	_verify_dawn(fixture)


func _verify_dawn(fixture: Dictionary) -> void:
	var phase: PHASE = fixture.phase
	var recovery: REC = fixture.recovery
	var slots: SLOTS = fixture.slots
	var home: HOME = fixture.home
	phase.set_phase(PHASE.Phase.MORNING_SHOP)
	_check(recovery.bodies.is_empty() and recovery.haulers.is_empty() and recovery.master_body == 0
		and not home.spa_recovery_has_priority
		and slots.slots.keys().filter(func(id: String) -> bool: return id.begins_with("spa_") and slots.get_status(id) != SLOTS.Status.FREE).is_empty(),
		"dawn removes recovery actors and releases all SPA work and seat claims")


func _step(fixture: Dictionary) -> void:
	fixture.recovery.step_logic(DT)
	fixture.home.step_logic(DT)


func _enemy(shop: SHOP, id: int, char_id: String, position: Vector3) -> Dictionary:
	return {"enemy_id": id, "char_id": char_id, "position": position,
		"vrm_path": shop.get_unit_config(char_id).vrm_path, "star": 1}


func _check(condition: bool, message: String) -> bool:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("FAIL: " + message)
	return condition
