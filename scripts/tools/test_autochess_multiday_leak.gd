extends SceneTree

const SHOP_SCENE := preload("res://scenes/island/l1_summoning_shop.tscn")
const SHOP_CONTROLLER := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const VFX := preload("res://scripts/autochess/autochess_battle_vfx.gd")

const DAY_COUNT := 8
const FRAME := 1.0 / 60.0
const DAILY_UNITS := ["layla", "rosaria", "noelle", "kirara", "ellen", "lynette", "stelle", "fischl"]
const CORE_CELLS := [Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 3), Vector2i(6, 4)]
const BOARD_SWAP_CELL := Vector2i(6, 3)

var _passed := 0
var _failed := 0
var _fixture: Node3D
var _controller: SHOP_CONTROLLER
var _day := PHASE.new()
var _board: BOARD
var _home: HOME
var _slots := SLOTS.new()
var _terminal: TERMINAL
var _director: DIRECTOR
var _camera: Camera3D
var _probe: ENGINE
var _probe_wave: Array[Dictionary]
var _baseline_nodes := 0
var _director_children := 0
var _base_orphans := 0
var _base_tweens := 0
var _base_shop_children := 0
var _inspection_node_ids: Array[int] = []
var _base_connections := Vector3i.ZERO
var _statistics: Array[Dictionary] = []
var _total_ticks := 0
var _total_skills := 0
var _total_summons := 0
var _total_deaths := 0
var _peak_vfx := 0
var _merges := 0
var _purchases := 0
var _sells := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _flush()
	var node_floor := get_node_count()
	_base_orphans = _orphan_count()
	var unmounted := VFX.new()
	unmounted.free()
	_check(_orphan_count() == _base_orphans, "an unused VFX service owns no detached marker node")
	_base_tweens = get_processed_tweens().size()
	if _setup():
		await _flush()
		_baseline_nodes = get_node_count()
		for i in range(1, DAY_COUNT + 1):
			if not await _run_day(i):
				break
		_check(_statistics.size() == DAY_COUNT, "completes all eight full days")
		_check(_merges == DAY_COUNT and _purchases >= DAY_COUNT * 4 and _sells >= DAY_COUNT * 2, "executes repeat buys, sells and merges")
		_check(_total_ticks >= DAY_COUNT and _total_skills > 0 and _total_summons > 0 and _total_deaths > 0 and _peak_vfx > 0,
			"plays full combat with custom skills, summons, deaths and VFX")
		_check(not _rises_monotonically("process_ms") and not _rises_monotonically("probe_ms"),
			"no material monotonic growth in frame work or like-for-like Tick simulation")
		await _test_teardown_loads()
		_check(get_node_count() == node_floor and _orphan_count() == _base_orphans, "scene teardown restores node and orphan floors")
		_check(get_processed_tweens().size() == _base_tweens, "scene teardown leaves no battle tweens")
		print("Soak workload totals: ticks=%d skills=%d summons=%d deaths=%d peak_vfx=%d purchases=%d sells=%d merges=%d" % [
			_total_ticks, _total_skills, _total_summons, _total_deaths, _peak_vfx, _purchases, _sells, _merges,
		])
	print("Autochess multiday soak: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _setup() -> bool:
	_fixture = Node3D.new()
	root.add_child(_fixture)
	var shop_scene := SHOP_SCENE.instantiate()
	_fixture.add_child(shop_scene)
	_controller = shop_scene.get_node("ShopController")
	_controller.set_process(false)
	_controller._preview = true
	_controller.bind_day_phase(_day)
	var shop := _controller.shop_system
	if not _check(shop.start_new_run(148).ok, "starts the deterministic shop"):
		return false
	_controller.sync_initial_offers()
	var courtyard := COURTYARD.instantiate()
	courtyard.position = HOME.L1_ORIGIN
	_fixture.add_child(courtyard)
	_board = BOARD.new()
	courtyard.add_child(_board)
	_board.bind(shop, courtyard, _day)
	_board.set_process(false)
	_home = HOME.new()
	_fixture.add_child(_home)
	if not _check(_slots.load_data(), "loads the shared daily routes and seats"):
		return false
	_home.bind(shop, courtyard, _board, _day, _slots)
	_controller.bind_home_residents(_home)
	_home.set_process(false)
	_terminal = TERMINAL.new()
	_fixture.add_child(_terminal)
	_terminal.bind(shop, _board, null, _day)
	_terminal.open_changed.connect(_controller.set_inspection_suppressed)
	_director = DIRECTOR.new()
	_fixture.add_child(_director)
	_director.bind(shop, _day, _home, _board, courtyard)
	_director.set_process(false)
	_probe = ENGINE.new(_director._engine._catalog)
	_probe_wave = _probe.get_wave(3)
	_camera = Camera3D.new()
	_fixture.add_child(_camera)
	var center: Vector3 = courtyard.grid_to_world(4, 4)
	_camera.global_position = center + Vector3(0.0, 5.0, -9.0)
	_camera.look_at(center)
	_camera.make_current()
	_director_children = _director.get_child_count()
	_base_shop_children = _controller.get_child_count()
	_inspection_node_ids = _inspection_ids()
	_base_connections = _connections()
	shop.gold = 100
	shop.buy_exp()
	for i in 3:
		var buy := _buy_fixture_unit(["fischl", "eula", "barbara"][i])
		if not _check(buy.ok and shop.deploy_from_bench(0, CORE_CELLS[i].x, CORE_CELLS[i].y).ok, "deploys persistent core unit %d" % i):
			return false
	return true


func _run_day(day_index: int) -> bool:
	var shop := _controller.shop_system
	if not _check(shop.day == day_index and _day.get_phase() == PHASE.Phase.MORNING_SHOP, "day %d opens at 10:00" % day_index):
		return false
	if not await _wait_shop():
		return false
	_controller._preview = false
	if not _check(_controller.request_refresh(), "day %d consumes a normal refresh" % day_index):
		return false
	_controller._preview = true
	if not await _wait_shop():
		return false
	_check(_controller.request_refresh(true), "day %d rerolls the displayed shop" % day_index)
	if not await _wait_shop():
		return false
	_controller.set_preview_inspection(0)
	_controller._update_prompt()
	_check(_controller.is_inspection_visible() and not _controller._prompt.visible, "day %d shows the card instead of the duplicate bar" % day_index)
	_terminal.set_open(true)
	_check(not _controller.is_inspection_visible(), "day %d hides inspection when the tactical terminal opens" % day_index)
	_controller.set_preview_inspection(-1)
	_terminal.set_open(false)
	_check(_inspection_node_ids == _inspection_ids(), "day %d keeps the same inspection nodes across transactions" % day_index)
	if not _check(_controller.purchase_slot(0), "day %d buys a real stall offer" % day_index):
		return false
	_purchases += 1
	await _wait_frames(9, 0.10)
	_check(shop.sell_bench_unit(0).ok, "day %d sells the stall recruit" % day_index)
	_sells += 1
	var char_id: String = DAILY_UNITS[day_index - 1]
	if char_id == "fischl":
		char_id = "ningguang"
	shop.gold += 40
	var first := _buy_fixture_unit(char_id)
	var second := _buy_fixture_unit(char_id)
	var merge := _buy_fixture_unit(char_id)
	if not _check(first.ok and second.ok and merge.ok and merge.stars == 2 and shop.bench.size() == 1,
		"day %d merges three reserved catalogue copies through the shop" % day_index):
		return false
	_merges += 1
	_check(shop.deploy_from_bench(0, CORE_CELLS[3].x, CORE_CELLS[3].y).ok, "day %d deploys rotating recruit" % day_index)
	var loaded := await _wait_for_roster()
	if not _check(loaded, "day %d loads live residents and board projections" % day_index):
		return false
	_terminal.set_open(true)
	_terminal.set_open(false)
	_check(_controller.request_next_phase() and _day.get_phase() == PHASE.Phase.ENEMY_ARRIVAL, "day %d summons the enemy guests at 11:00" % day_index)
	if not _check(await _wait_for_roster(), "day %d loads enemy guest actors during warmup" % day_index):
		return false
	var visitors := {}
	for row in _home.get_enemy_visitors():
		var actor := _home.get_battle_actor(row.instance_id)
		visitors[row.enemy_id] = actor.avatar
	_check(_controller.request_next_phase() and _day.get_phase() == PHASE.Phase.NOON_ACTIVITY, "day %d advances to noon" % day_index)
	_check(_controller.request_next_phase() and _day.get_phase() == PHASE.Phase.BATTLE_PREP, "day %d starts marches" % day_index)
	_check(shop.move_board_unit(CORE_CELLS[3].x, CORE_CELLS[3].y, BOARD_SWAP_CELL.x, BOARD_SWAP_CELL.y).ok, "day %d adjusts assignment mid-march" % day_index)
	_home.step_logic(26.0)
	var id := int(shop.get_board_unit(BOARD_SWAP_CELL.x, BOARD_SWAP_CELL.y).instance_id)
	_check(_home.get_resident_state(id) == HOME.ResidentState.ON_BOARD_READY and not _board.is_plan_visible_for(id),
		"day %d arrives and hides the plan projection" % day_index)
	_check(_controller.request_next_phase() and _day.get_phase() == PHASE.Phase.BATTLE, "day %d enters battle" % day_index)
	_director._toggle_auto()
	_director._engine._rng.seed = 9400 + day_index
	if not _check(await _wait_for_battle(), "day %d instantiates all enemy VRMs" % day_index):
		return false
	_check(visitors.size() == _board.get_enemy_wave().size() and visitors.keys().all(
		func(enemy_id: int) -> bool: return _director._fighters[enemy_id].avatar == visitors[enemy_id]),
		"day %d battles with the existing guest VRMs" % day_index)
	var tick_sum := 0
	var battle_ticks := 0
	while _director.state == DIRECTOR.State.AWAITING_NEXT_TICK and battle_ticks < ENGINE.MAX_TICKS:
		var start := Time.get_ticks_usec()
		_director.next_tick()
		tick_sum += Time.get_ticks_usec() - start
		battle_ticks += 1
		_total_skills += _director._tick_script.actions.filter(func(row: Dictionary) -> bool: return row.kind == &"skill").size()
		_total_summons += _director._tick_script.summons.filter(func(row: Dictionary) -> bool: return row.kind == &"spawn").size()
		_total_deaths += _director._tick_script.deaths.size()
		_director.advance_playback(3.0)
		_peak_vfx = maxi(_peak_vfx, _director._effects.get_child_count())
		_director.advance_playback(8.0)
		var exec_guard := 0
		while _director.state == DIRECTOR.State.EXECUTION_RESOLVE and exec_guard < 16:
			_director.advance_playback(6.0)
			exec_guard += 1
		for tween in get_processed_tweens():
			if tween.is_valid():
				tween.custom_step(1.7)
		await process_frame
	_total_ticks += battle_ticks
	if not _check(_director.state == DIRECTOR.State.REPORT and battle_ticks > 0, "day %d plays until report instead of skipping combat" % day_index):
		return false
	_director.enter_rest()
	await _flush()
	_check(shop.get_battle_outcome(day_index).ok and _day.get_phase() == PHASE.Phase.POST_BATTLE_REST, "day %d settles at 15:00+" % day_index)
	_check(_director.get_child_count() == _director_children and _director._effects == null and _director._fighters.is_empty()
		and _director._movements.is_empty() and get_processed_tweens().size() == _base_tweens,
		"day %d removes battle actors, bars, effects and tweens" % day_index)
	_check(shop.sell_board_unit(BOARD_SWAP_CELL.x, BOARD_SWAP_CELL.y).ok, "day %d retires the rotating resident" % day_index)
	_sells += 1
	await _flush()
	var stats := _sample_after_rest(day_index, float(tick_sum) / float(battle_ticks) / 1000.0)
	_statistics.append(stats)
	_check(stats.orphans == _base_orphans and stats.nodes <= _baseline_nodes + 3200, "day %d has bounded node and orphan counts" % day_index)
	_check(_home.get_enemy_visitors().is_empty() and _slots._owners.keys().all(func(owner: int) -> bool: return owner < HOME.ENEMY_VISITOR_BASE),
		"day %d retires every guest and releases guest slot claims" % day_index)
	_check(stats.home == _home._actors.size() and stats.home <= _home._active.size() + HOME.PARKED_LIMIT
		and stats.board == _board._pieces.size() and stats.board <= _board._active.size() + BOARD.PARKED_LIMIT
		and stats.shop <= SHOP_CONTROLLER.SLOT_COUNT + SHOP_CONTROLLER.PARKED_ACTOR_LIMIT,
		"day %d retains only active actors and the small parked budgets" % day_index)
	if day_index >= 2:
		var day_two_nodes: int = _statistics[1].nodes
		_check(absi(stats.nodes - day_two_nodes) <= 70, "day %d live nodes plateau after initial warm-up" % day_index)
	_check(stats.clips == 0 and stats.retained_units == 0 and _director._tick_script.is_empty()
		and _director._engine.get_battle_status().is_empty() and _director._engine._skills.turrets.is_empty()
		and _director._engine._skills._effects.is_empty() and _director._engine._skills._pending.is_empty()
		and _director._engine._skills._zones.is_empty(), "day %d releases battle data and animation references" % day_index)
	_check(_controller._hud_gold.text == "金币 %dG · 免费刷新 %d" % [shop.gold, shop.free_refreshes], "day %d refreshes the economy HUD" % day_index)
	_check(_controller.get_child_count() == _base_shop_children and _connections() == _base_connections,
		"day %d keeps shop children and signal connection counts stable" % day_index)
	_check(_controller.request_next_phase() and shop.day == day_index + 1, "day %d applies the next dawn settlement" % day_index)
	return true


func _sample_after_rest(day_index: int, tick_ms: float) -> Dictionary:
	var frame_samples: Array[float] = []
	for i in 7:
		var start := Time.get_ticks_usec()
		for j in 30:
			_pump(FRAME)
		frame_samples.append(float(Time.get_ticks_usec() - start) / 30000.0)
	frame_samples.sort()
	var stats := {"nodes": get_node_count(), "orphans": _orphan_count(),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"home": _home.get_child_count(), "board": _board.get_child_count(), "shop": _controller._cache.size(),
		"clips": _director._motion_cache.size(), "retained_units": _director._initial.size() + _director._engine._units.size(),
		"process_ms": frame_samples[3], "tick_ms": tick_ms, "probe_ms": _measure_fixed_ticks(),
	}
	print("Soak Day %d: nodes=%d orphans=%d resources=%d actors(home/board/shop)=%d/%d/%d clips=%d retained_units=%d rest_cpu_ms=%.3f tick_cpu_ms=%.3f fixed_tick_cpu_ms=%.3f" % [
		day_index, stats.nodes, stats.orphans, stats.resources, stats.home, stats.board, stats.shop, stats.clips,
		stats.retained_units, stats.process_ms, stats.tick_ms, stats.probe_ms,
	])
	return stats


func _measure_fixed_ticks() -> float:
	var board := [
		{"instance_id": 1, "char_id": "fischl", "x": 4, "y": 4, "star": 1},
		{"instance_id": 2, "char_id": "eula", "x": 5, "y": 4, "star": 1},
		{"instance_id": 3, "char_id": "barbara", "x": 4, "y": 3, "star": 1},
	]
	var samples: Array[float] = []
	for sample in 7:
		_probe.start_battle(board, _probe_wave, 140)
		var start := Time.get_ticks_usec()
		for tick_index in 4:
			_probe.step_tick()
		samples.append(float(Time.get_ticks_usec() - start) / 4000.0)
	_probe.clear_battle()
	samples.sort()
	return samples[3]


func _test_teardown_loads() -> void:
	var path: String = _controller.shop_system.get_unit_config("zhu_yuan").vrm_path
	for node in [_controller, _board, _home]:
		var field := "_loading_path"
		_check(str(node.get(field)).is_empty(), "module has no unmatched request before teardown probe")
		if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
			node.set(field, path)
		else:
			_check(false, "starts shared VRM request before scene teardown")
	_fixture.queue_free()
	await _flush()
	_check(ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE,
		"teardown consumes all three in-flight requests for the same VRM")


func _buy_fixture_unit(char_id: String) -> Dictionary:
	var shop := _controller.shop_system
	var held := shop.offers[0]
	if shop.pool_counts[char_id] == 0:
		return {"ok": false}
	shop.pool_counts[char_id] -= 1
	shop.offers[0] = {"char_id": char_id, "cost": shop.get_unit_config(char_id).cost}
	var result := shop.buy_offer(0)
	shop.offers[0] = held
	if result.ok:
		_purchases += 1
	else:
		shop.pool_counts[char_id] += 1
	return result


func _wait_shop() -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_pump(0.10)
		if _controller.is_ready_to_refresh() and not _controller._daily_lineup_pending:
			return true
		await process_frame
	return _check(false, "shop presentation reached a stable lineup before timeout")


func _wait_for_roster() -> bool:
	var shop := _controller.shop_system
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_pump(FRAME)
		var visitors := _home.get_enemy_visitors()
		var ready := _home._active.size() == shop.board.size() + shop.bench.size() + visitors.size()
		if ready and _board._active.size() == shop.board.size() + _board.get_enemy_wave().size():
			return true
		await process_frame
	return false


func _wait_for_battle() -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_pump(FRAME)
		if _director.state != DIRECTOR.State.LOADING:
			return _director.state == DIRECTOR.State.AWAITING_NEXT_TICK
		await process_frame
	return false


func _wait_frames(count: int, simulated_delta: float) -> void:
	for i in count:
		_pump(simulated_delta)
		await process_frame


func _pump(delta: float) -> void:
	_controller._process(delta)
	_board._process(delta)
	_home._process(delta)
	_director._process(delta)


func _flush() -> void:
	await process_frame
	await process_frame


func _connections() -> Vector3i:
	var shop := _controller.shop_system
	return Vector3i(shop.state_changed.get_connections().size(), shop.board_changed.get_connections().size(),
		_day.phase_changed.get_connections().size())


func _inspection_ids() -> Array[int]:
	var ids: Array[int] = [_controller._inspection.get_instance_id()]
	for child in _controller._inspection.find_children("*", "Control", true, false):
		ids.append(child.get_instance_id())
	return ids


func _orphan_count() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _rises_monotonically(field: String) -> bool:
	if _statistics.size() < 3:
		return false
	for i in range(2, _statistics.size()):
		if float(_statistics[i][field]) < float(_statistics[i - 1][field]):
			return false
	return float(_statistics.back()[field]) > float(_statistics[1][field]) * 1.15


func _check(condition: bool, label: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL: ", label)
	return condition
