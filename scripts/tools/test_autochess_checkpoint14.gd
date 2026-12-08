extends SceneTree

const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const CONTROLLER := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const SHOP_SCENE := preload("res://scenes/island/l1_summoning_shop.tscn")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const WEST_ENTRY := preload("res://scenes/island/l1_west_garden.tscn")
const STEP := 0.05

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var orphans := _orphans()
	await _test_shop()
	await _test_arrivals()
	_check(_orphans() == orphans, "all fixtures return to the initial orphan node count")
	print("Autochess checkpoint 14: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))


func _fixture(with_shop: bool) -> Dictionary:
	var world := Node3D.new()
	root.add_child(world)
	var shop := SHOP.new()
	var controller: CONTROLLER
	if with_shop:
		var stand := SHOP_SCENE.instantiate() as Node3D
		stand.position = HOME.L1_ORIGIN
		world.add_child(stand)
		controller = stand.get_node("ShopController")
		controller.set_process(false)
		controller._preview = true
		shop = controller.shop_system
	shop.start_new_run(148)
	shop.gold = 500
	var phase := PHASE.new()
	var court := COURT.instantiate() as Node3D
	court.position = HOME.L1_ORIGIN
	world.add_child(court)
	var garden := WEST_ENTRY.instantiate() as Node3D
	garden.position = HOME.L1_ORIGIN
	world.add_child(garden)
	var board := BOARD.new()
	board.headless_logic_only = true
	world.add_child(board)
	board.bind(shop, court, phase)
	var slots := SLOTS.new()
	slots.load_data()
	var home := HOME.new()
	world.add_child(home)
	home.bind(shop, court, board, phase, slots, garden)
	home.set_process(false)
	if controller != null:
		controller.bind_day_phase(phase)
		controller.bind_home_residents(home)
	return {"world": world, "home": home, "shop": shop, "controller": controller,
		"phase": phase, "board": board, "slots": slots, "garden": garden, "court": court}


func _test_shop() -> void:
	var fixture := _fixture(true)
	var controller: CONTROLLER = fixture.controller
	var home: HOME = fixture.home
	var shop: SHOP = fixture.shop
	if _check(controller._slots.size() == 5, "the authored shop exposes five pedestals and PurchasePoint markers"):
		for i in 5:
			var char_id := ["noelle", "noelle", "noelle", "ningguang", "keqing"][i] as String
			shop.offers[i] = _offer(shop, char_id)
		controller.sync_initial_offers()
		await _test_cold_purchase(controller, home, shop)
		if _check(await _wait_for_lineup(controller), "remaining offers finish loading after the early purchase"):
			await _test_live_purchase(fixture)
			await _test_bench_merge(fixture)
	fixture.world.queue_free()
	await process_frame
	await process_frame


func _test_cold_purchase(controller: CONTROLLER, home: HOME, shop: SHOP) -> void:
	var deadline := Time.get_ticks_msec() + 12000
	while controller._loading_cursor < 4 and Time.get_ticks_msec() < deadline:
		controller._prepare_next_actor()
		await process_frame
	if not _check(controller._loading_cursor == 4, "initial async lineup reaches slot five"):
		return
	controller._prepare_next_actor()
	var slot: CONTROLLER.Slot = controller._slots[4]
	if not _check(slot.actor == null and not controller._loading_path.is_empty() and controller.purchase_slot(4),
			"purchase succeeds while the actual pedestal VRM is still loading"):
		return
	var id := int(shop.bench[0].instance_id)
	var resident: HOME.Resident = home._residents[id]
	_check(resident.position.is_equal_approx(slot.walkoff[-1]) and resident.waiting_for_actor
		and resident.state == HOME.ResidentState.HOME_WALK, "cold purchase spawns at the grounded PurchasePoint exit")
	_check(await _wait_for_actors(home, [id]), "the fallback VRM attaches at the PurchasePoint")
	if home._active.has(id):
		var before := resident.position
		_check(home._active[id].anchor.global_position.is_equal_approx(before), "fallback appears at the exit before taking its first step")
		home._process(STEP)
		_check(resident.position.x < before.x and slot.hit_area.collision_layer == 0, "fallback heads toward the hall and empties the stall")


func _test_live_purchase(fixture: Dictionary) -> void:
	var controller: CONTROLLER = fixture.controller
	var home: HOME = fixture.home
	var shop: SHOP = fixture.shop
	var slot: CONTROLLER.Slot = controller._slots[0]
	if not _check(slot.actor != null, "slot one displays a real VRM"):
		return
	var offer_actor := slot.actor
	var avatar := offer_actor.node
	var character := avatar.character
	var expression := avatar.expression_driver
	controller._set_actor_transform(slot, 1.01, 0.035)
	var held := avatar.global_transform
	var pedestal := slot.anchor.global_position
	var player := CharacterBody3D.new()
	fixture.world.add_child(player)
	player.global_position = slot.anchor.to_global(Vector3(0.6, 0.0, 1.0))
	controller.bind_player(player)
	controller._update_prompt()
	controller._update_idle(slot, 0.2)
	_check(controller._inspected_slot == 0 and absf(slot.glance_yaw) > 0.02 and absf(slot.glance_yaw) <= 0.24,
		"inspection adds a bounded head glance")
	player.global_position += Vector3.UP * 20.0
	controller._update_prompt()
	var glance := absf(slot.glance_yaw)
	controller._update_idle(slot, 0.2)
	_check(absf(slot.glance_yaw) < glance, "leaving inspection smoothly eases the head toward neutral")
	if not _check(controller.purchase_slot(0), "live 10:00 pedestal purchase succeeds"):
		return
	var id := int(shop.bench[-1].instance_id)
	var resident: HOME.Resident = home._residents[id]
	var actor: HOME.Actor = home._active.get(id)
	if not _check(actor != null and actor.avatar == avatar and actor.avatar.character == character
			and actor.avatar.expression_driver == expression, "Home adopts the exact VRM, motion sampler, and expression driver"):
		return
	_check(avatar.global_transform.is_equal_approx(held) and resident.position.is_equal_approx(pedestal)
		and resident.route[0].is_equal_approx(slot.walkoff[0]) and avatar.motion_resource == HOME.WALK.resource_path,
		"the first walk pose begins on the pedestal and targets its front edge")
	_check(shop.offers[0].is_empty() and slot.actor == null and offer_actor not in controller._cache
		and slot.hit_area.collision_layer == 0 and slot.sale_elapsed >= 0.0,
		"the slot releases actor and cache ownership at purchase and starts its light fade")
	var lit := true
	for mesh: MeshInstance3D in avatar.character.find_children("*", "MeshInstance3D", true, false):
		lit = lit and mesh.get_layer_mask_value(16) and mesh.get_layer_mask_value(17) and mesh.get_layer_mask_value(18)
	_check(lit, "adoption applies all resident light receiver layers")
	var bench_index := shop.bench.find_custom(func(row: Dictionary) -> bool: return row.instance_id == id)
	_check(shop.deploy_from_bench(bench_index, 4, 4).ok and resident.state == HOME.ResidentState.HOME_WALK,
		"placing the recruit on the plan leaves the morning walk-off active")
	var along := true
	var stepped_down := false
	for i in 30:
		var before := resident.position
		home._process(STEP)
		var move := (resident.position - before).slide(Vector3.UP)
		if move.length_squared() > 0.000001:
			along = along and move.normalized().dot(Basis(Vector3.UP, resident.yaw).z) > 0.5
		stepped_down = stepped_down or resident.position.y < pedestal.y - 0.04
		if resident.entry_points.is_empty():
			break
	_check(along and stepped_down and resident.entry_points.is_empty() and resident.position.x < pedestal.x - 0.9,
		"the planned unit steps down forward and reaches the L1 hall graph")
	_check(avatar.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(avatar.position.y, offer_actor.sole_offset),
		"walk-off blends away the shop landing lift and scale")
	controller._update_presentation(slot, CONTROLLER.SALE_TIME)
	_check(not slot.light_volume.visible and not slot.ring.visible and is_instance_valid(avatar),
		"the pedestal fades out while the adopted character stays visible")
	var second_avatar := controller._slots[1].actor.node
	_check(controller.purchase_slot(1) and home._active[shop.bench[-1].instance_id].avatar == second_avatar,
		"bench recruits also use the original pedestal actor")
	var before_merge := resident.position
	var merge_stand: CONTROLLER.Slot = controller._slots[2]
	var merge_avatar := merge_stand.actor.node
	_check(controller.purchase_slot(2) and shop.board[0].star == 2 and shop.board[0].instance_id == id
		and home._active[id].avatar == avatar and resident.position == before_merge and resident.star_pulse > 0.0,
		"the instant 2-star merge pulses in place on the board-plan resident")
	controller._update_presentation(merge_stand, CONTROLLER.SALE_TIME * 0.5)
	var fading := false
	for mesh: MeshInstance3D in merge_stand.actor.meshes:
		fading = fading or mesh.transparency > 0.0
	_check(fading and merge_avatar.get_parent() == merge_stand.anchor, "the merge display dissolves on the pedestal")
	controller._update_presentation(merge_stand, CONTROLLER.SALE_TIME)
	_check(merge_stand.actor == null and shop.offers[2].is_empty(), "the dissolved merge display clears the purchased slot")


func _test_bench_merge(fixture: Dictionary) -> void:
	var controller: CONTROLLER = fixture.controller
	var home: HOME = fixture.home
	var shop: SHOP = fixture.shop
	for i in 8:
		shop.offers[4] = _offer(shop, "ningguang")
		if not shop.buy_offer(4).ok:
			_check(false, "builds two 2-star and two 1-star copies for a chain merge")
			return
	var source_id := 0
	for id: int in home._residents:
		var resident: HOME.Resident = home._residents[id]
		if resident.char_id == "ningguang" and resident.star == 2:
			source_id = id
			break
	if not _check(source_id > 0 and await _wait_for_actors(home, [source_id]), "bench chain merge has a live 2-star anchor"):
		return
	var seat := "lounge_sofa_01"
	if not _check(home.assign_daily_slot(source_id, seat, true), "bench anchor claims a real sofa before upgrading"):
		return
	var old_actor: HOME.Actor = home._active[source_id]
	var old_resident: HOME.Resident = home._residents[source_id]
	var old_token := old_resident.daily_token
	var old_position := old_resident.position
	if not _check(controller.purchase_slot(3), "shop purchase triggers the instant 3-star chain"):
		return
	var merged := shop.bench.filter(func(row: Dictionary) -> bool: return row.char_id == &"ningguang")
	if not _check(merged.size() == 1 and merged[0].star == 3, "bench chain creates the correct 3-star economy result"):
		return
	var id := int(merged[0].instance_id)
	_check(home._active.get(id) == old_actor and home.get_resident_position(id) == old_position
		and home._residents[id].star_pulse > 0.0 and fixture.slots.has_claim(id, old_token)
		and fixture.slots.claim_slot(source_id).is_empty(), "bench upgrade reuses the resident and transfers its sofa claim in place")


func _test_arrivals() -> void:
	var fixture := _fixture(false)
	var home: HOME = fixture.home
	var phase: PHASE = fixture.phase
	var board: BOARD = fixture.board
	var wave := board.get_enemy_wave()
	_check(home.get_enemy_visitors().is_empty() and wave.all(func(row): return board.is_plan_visible_for(row.instance_id)),
		"10:00 keeps the enemy wave in crimson projection form")
	phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var ids := _guest_ids(home)
	var tread: MeshInstance3D = fixture.garden.find_child("Main_Approach_Inset_Tread_01", true, false)
	var outside_center := (tread.global_transform * tread.get_aabb()).get_center()
	_check(ids.size() == wave.size() and ids.all(func(id): return home.get_resident_position(id).distance_to(outside_center) < 0.65),
		"the whole wave stages beside the authored outside West Entry tread")
	if _check(await _wait_for_actors(home, ids), "all West Entry actors preload"):
		_check(ids.all(func(id): return not home._active[id].anchor.visible) and home.get_enemy_visitors(true).is_empty(),
			"queued VRMs stay hidden and are unavailable as guests")
		var dispatched := {}
		var forward := true
		for i in 460:
			var positions := {}
			for id in ids:
				positions[id] = home.get_resident_position(id)
			home._process(STEP)
			for id in ids:
				var resident: HOME.Resident = home._residents[id]
				if home._active[id].anchor.visible and not dispatched.has(id):
					dispatched[id] = i * STEP
					forward = forward and positions[id].distance_to(outside_center) < 0.65
				var move: Vector3 = (resident.position - positions[id]).slide(Vector3.UP)
				if not resident.entry_points.is_empty() and move.length_squared() > 0.000001:
					forward = forward and move.normalized().dot(Basis(Vector3.UP, resident.yaw).z) > 0.5
			if ids.all(func(id): return not home.get_daily_slot(id).is_empty()):
				break
		var staggered := dispatched.size() == ids.size()
		for i in range(1, dispatched.size()):
			var gap: float = dispatched[ids[i]] - dispatched[ids[i - 1]]
			staggered = staggered and gap >= 0.999 and gap <= 1.65
		_check(staggered and forward, "actual visible actors walk forward from the door at 1.0 to 1.6 second intervals")
		_check(home.get_enemy_visitors(true).size() == ids.size() and ids.all(func(id): return _public_guest_slot(home, id)),
			"through the door, all guests join public L1 activity and become available for guest casting")
	for goal: int in [PHASE.Phase.NOON_ACTIVITY, PHASE.Phase.BATTLE_PREP]:
		await _test_fast_advance(fixture, goal)
	await _test_cold_advance(fixture)
	phase.set_phase(PHASE.Phase.MORNING_SHOP)
	_check(home._enemy_arrivals.is_empty() and home.get_enemy_visitors().is_empty() and fixture.slots._claims.is_empty(),
		"dawn clears the door queue, guest actors, and reservations")
	fixture.world.queue_free()
	await process_frame
	await process_frame


func _test_fast_advance(fixture: Dictionary, goal: int) -> void:
	var phase: PHASE = fixture.phase
	var home: HOME = fixture.home
	var board: BOARD = fixture.board
	phase.set_phase(PHASE.Phase.MORNING_SHOP)
	await process_frame
	phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var ids := _guest_ids(home)
	if not _check(await _wait_for_actors(home, ids), "restages the wave at the door before rapid phase advance"):
		return
	home._process(STEP)
	var queued: Array[int] = home._enemy_arrivals.duplicate()
	var lead := ids[0]
	var walking := home.get_resident_position(lead)
	var actors := {}
	for id in ids:
		actors[id] = home._active[id].avatar
	phase.set_phase(goal)
	_check(queued.size() == ids.size() - 1 and home._enemy_arrivals.is_empty() and home.get_resident_position(lead) == walking,
		"rapid phase advance flushes every waiting guest and preserves the lead walker")
	_check(queued.all(func(id):
		var local: Vector3 = fixture.garden.to_local(home.get_resident_position(id))
		return local.x >= 7.0 and local.x < 10.0 and home._active[id].anchor.visible),
		"flushed guests appear just inside the entrance")
	var lunch := goal == PHASE.Phase.NOON_ACTIVITY
	var completed := false
	for i in 700:
		home._process(STEP)
		if ids.all(func(id): return _reached_goal(home, id, lunch)):
			completed = true
			break
	_check(completed, "flushed guests finish the dining or chessboard route without stalling")
	_check(ids.all(func(id): return home._active[id].avatar == actors[id]), "phase advance preserves all live guest VRMs")
	if not lunch:
		_check(board.get_enemy_wave().all(func(row): return not board.is_plan_visible_for(row.instance_id)),
			"actual 13:00 arrivals replace the enemy projections at their grid cells")
		phase.set_phase(PHASE.Phase.BATTLE)
		_check(ids.all(func(id): return home.get_battle_actor(id).avatar == actors[id]), "14:00 still exposes the same VRMs for battle reuse")


func _test_cold_advance(fixture: Dictionary) -> void:
	var home: HOME = fixture.home
	var phase: PHASE = fixture.phase
	phase.set_phase(PHASE.Phase.MORNING_SHOP)
	await process_frame
	phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var ids := _guest_ids(home)
	phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
	var staged := {}
	for id in ids:
		staged[id] = home.get_resident_position(id)
	home.step_logic(0.75)
	var waiting_inside := ids.all(func(id):
		var point: Vector3 = fixture.garden.to_local(staged[id])
		return point.x >= 7.0 and point.x < 10.0 and home.get_resident_position(id) == staged[id])
	_check(home._enemy_arrivals.is_empty() and waiting_inside,
		"noon cancels an entirely cold wave queue and holds its first visible poses inside the door")
	if _check(await _wait_for_actors(home, ids), "the flushed cold wave still loads"):
		_check(ids.all(func(id): return home._active[id].anchor.global_position == staged[id]),
			"cold late arrivals appear at the entrance before resuming their lunch route")


func _reached_goal(home: HOME, id: int, lunch: bool) -> bool:
	var state := home.get_resident_state(id)
	if lunch:
		return state == HOME.ResidentState.DAILY_OCCUPY and home.get_daily_slot(id).begins_with("dining_table_")
	return state == HOME.ResidentState.ON_BOARD_READY


func _public_guest_slot(home: HOME, id: int) -> bool:
	var row: Dictionary = home._daily.slots.get(home.get_daily_slot(id), {})
	return row.get("floor_id") == "L1" and row.get("zone_id") in ["lounge", "west_garden", "connector", "seabar"]


func _guest_ids(home: HOME) -> Array[int]:
	var ids: Array[int] = []
	for row in home.get_enemy_visitors():
		ids.append(int(row.instance_id))
	return ids


func _wait_for_lineup(controller: CONTROLLER) -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		controller._process(STEP)
		if controller.is_ready_to_refresh():
			return true
		await process_frame
	return false


func _wait_for_actors(home: HOME, ids: Array[int]) -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		home._poll_actor_load()
		if ids.all(func(id): return home._active.has(id)):
			return true
		await process_frame
	return false


func _offer(shop: SHOP, char_id: String) -> Dictionary:
	return {"char_id": StringName(char_id), "cost": int(shop.get_unit_config(char_id).cost)}


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, message: String) -> bool:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + message)
	return ok
