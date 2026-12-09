extends SceneTree
## Exercises real home scheduling (including reservations, travel and occupancy),
## with deterministic shop fixtures. The 3/6/9 actors are registered in the
## real shop; only asset loading is disabled to keep the suite inexpensive.

const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")
const IDS := ["noelle", "fischl", "barbara", "yoimiya", "layla", "ganyu", "nicole", "furina", "kirara"]
const SEEDS := [140, 141, 153, 191, 235, 319, 606, 934, 1201, 3053, 4419, 9938]
const PHASES := [DAY.Phase.MORNING_SHOP, DAY.Phase.ENEMY_ARRIVAL, DAY.Phase.POST_BATTLE_REST]
const WINDOW_SECONDS := 180
const DT := 0.1
var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_contracts()
	var all: Array[Dictionary] = []
	for population in [3, 6, 9]:
		for phase in PHASES:
			var data := _population(population, phase)
			all.append(data)
			_check(data.started == SEEDS.size(), "12 exact fixtures for %d %s" % [population, data.phase])
			_check(data.inactive == 0 and data.bad_dwell == 0 and data.expired_scenic == 0
				and data.nonwalking_arrivals == 0 and data.guest_scenic == 0,
				"valid arrival, retention and traffic for %d %s" % [population, data.phase])
			_check(int(data.garden_runs) >= 10 and int(data.rainforest_runs) >= 7 and int(data.rest_visits) > int(data.scenic_visits),
				"outdoor coverage without replacing rest for %d %s" % [population, data.phase])
			print("SCENIC_CASE ", JSON.stringify(data))
	var out := OS.get_environment("AUTCH_SCENIC_REPORT")
	if not out.is_empty():
		var fp := FileAccess.open(out, FileAccess.WRITE)
		if fp != null:
			fp.store_string(JSON.stringify(all, "  "))
			fp.close()
	print("Autochess scenic schedule: %d/%d PASS" % [passed, passed + failed])
	quit(int(failed > 0))


func _fixture(population: int, seed: int) -> Dictionary:
	var host := Node3D.new()
	root.add_child(host)
	var court := COURT.instantiate()
	court.position = Vector3(51.2, 0.0, 51.2)
	host.add_child(court)
	var shop := SHOP.new()
	var setup: bool = shop.start_new_run(seed).ok
	shop.gold = 80
	for i in population:
		var char_id: String = IDS[i]
		var unit := shop.get_unit_config(char_id)
		if unit.is_empty():
			setup = false
			continue
		# Make a deterministic available shop offer without using shop RNG to
		# decide the resident count. Still go through buy/deploy and signals.
		shop.offers[0] = {"char_id": char_id, "cost": int(unit.cost)}
		setup = shop.buy_offer(0).ok and setup
		if i < mini(3, population) and not shop.bench.is_empty():
			setup = shop.deploy_from_bench(0, 3 + i, 3).ok and setup
	var phase := DAY.new()
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var slots := SLOTS.new()
	setup = slots.load_data() and setup
	var home := HOME.new()
	home.headless_logic_only = true
	host.add_child(home)
	home.bind(shop, court, board, phase, slots)
	home._rng.seed = seed
	return {"host": host, "phase": phase, "slots": slots, "home": home, "shop": shop,
		"ok": setup and home.get_resident_count() == population}


func _contracts() -> void:
	var result := _fixture(3, 140)
	var home: HOME = result.home
	var slots: SLOTS = result.slots
	_check(result.ok and slots.slots.size() == 84, "75 legacy furniture and 9 scenic slots are loaded")
	var ids := slots.slots.keys().filter(func(key): return slots.slots[key].get("npc_only", false))
	_check(ids.size() == 9, "all scenic slots are ordinary NPC only")
	var pawn := PLAYER.instantiate()
	result.host.add_child(pawn)
	pawn.set_physics_process(false)
	var daily := DAILY.new()
	result.host.add_child(daily)
	daily.bind(pawn, slots, true)
	for id: String in ids:
		var row: Dictionary = slots.slots[id]
		var daytime: String = row.allowed_phases[0]
		slots.set_phase(daytime)
		var face := Vector3(sin(row.facing_yaw), 0.0, cos(row.facing_yaw))
		var picked := daily.choose_slot(row.approach_pos - face, face, face)
		_check(slots.reserve(id, SLOTS.PLAYER_ID) == 0 and not picked.get("npc_only", false), id + " never captures player Q")
		var enter := SLOTS.TRANSITION.enter(row, row.approach_pos, row.facing_yaw)
		_check(enter.stage == null and absf(enter.yaw - row.facing_yaw) < 0.01, id + " is a standing arrival")
		for disallowed in ["12:00", "13:00", "14:00"]:
			slots.set_phase(disallowed)
			_check(not slots.available(id, 1), id + " never appears in " + disallowed)
	_check(home._routes.get_id_path(364, 406) == PackedInt64Array([364, 401, 402, 403, 404, 405, 406]),
		"the seedlings use the full surveyed path around the planter")
	_check(home._routes.are_points_connected(7, 412) and home._routes.are_points_connected(38, 409),
		"signed flower and indoor west bridge links")
	_check(home._routes.get_point_position(31).is_equal_approx(Vector3(59.65, 4.0, 58.90)),
		"the established west route bends around the threshold planter")
	result.host.free()


func _population(population: int, phase: int) -> Dictionary:
	var data := {"population": population, "phase": DAY.CLOCK_TEXT[phase], "started":0, "garden_runs":0, "rainforest_runs":0,
		"rest_visits":0, "scenic_visits":0, "inactive":0, "guest_scenic":0, "bad_dwell":0, "expired_scenic":0,
		"nonwalking_arrivals":0, "zones":{}, "stops":{}, "scenic_walk_s_range":[INF, 0.0], "seeds":{}}
	for seed in SEEDS:
		var tested := _one_run(population, phase, seed)
		if not tested.ok:
			continue
		data.started += 1
		data.seeds[str(seed)] = tested.zones
		for zone: String in tested.zones:
			data.zones[zone] = int(data.zones.get(zone, 0)) + int(tested.zones[zone])
		for id: String in tested.stops:
			data.stops[id] = int(data.stops.get(id, 0)) + int(tested.stops[id])
		if tested.zones.has("west_garden"):
			data.garden_runs += 1
		if tested.zones.has("rainforest"):
			data.rainforest_runs += 1
		for key in ["inactive", "guest_scenic", "rest_visits", "scenic_visits", "bad_dwell", "expired_scenic", "nonwalking_arrivals"]:
			data[key] += tested[key]
		data.scenic_walk_s_range = [minf(data.scenic_walk_s_range[0], tested.shortest),
			maxf(data.scenic_walk_s_range[1], tested.longest)]
	return data


func _one_run(population: int, phase: int, seed: int) -> Dictionary:
	var fx := _fixture(population, seed)
	var home: HOME = fx.home
	var daily: SLOTS = fx.slots
	fx.phase.set_phase(phase)
	var data := {"ok":fx.ok, "zones":{}, "stops":{}, "inactive":0, "guest_scenic":0, "bad_dwell":0, "expired_scenic":0,
		"nonwalking_arrivals":0, "rest_visits":0, "scenic_visits":0, "shortest":INF, "longest":0.0}
	var pending := {}
	var occupied := {}
	var moved := {}
	var recorded: Dictionary[int, bool] = {}
	for step in int(WINDOW_SECONDS / DT):
		home.step_logic(DT)
		for id: int in home._residents:
			var r: HOME.Resident = home._residents[id]
			var row: Dictionary = daily.slots.get(r.daily_id,{})
			var at_stop := r.state == HOME.ResidentState.DAILY_OCCUPY
			if home._enemy_visitors.has(id):
				if row.get("npc_only", false) and (daily.phase != "11:00" or row.floor_id != "L1"
						or "11:00" not in row.get("guest_phases", [])):
					data.guest_scenic += 1
				continue
			var scenic: bool = row.get("npc_only", false)
			if pending.has(id) and (not scenic or r.daily_token != pending[id][0]):
				data.expired_scenic += 1
				pending.erase(id)
			if scenic and not at_stop and r.state != HOME.ResidentState.DAILY_EXIT and not pending.has(id):
				pending[id] = [r.daily_token, step * DT]
				moved[id] = r.position
			if not at_stop:
				occupied.erase(id)
				continue
			if occupied.get(id, 0) == r.daily_token:
				continue
			occupied[id] = r.daily_token
			recorded[id] = true
			var area: String = row.zone_id
			var zone := "guest_suites" if area.begins_with("l2_suite_") else area
			data.zones[zone] = int(data.zones.get(zone, 0)) + 1
			if not scenic:
				data.rest_visits += 1
				continue
			data.scenic_visits += 1
			data.stops[row.slot_id] = int(data.stops.get(row.slot_id, 0)) + 1
			var dwell: Array = row.dwell_seconds
			if r.daily_duration < float(dwell[0]) or r.daily_duration > float(dwell[1]) or r.daily_motion != "idle":
				data.bad_dwell += 1
			if pending.has(id):
				var elapsed := step * DT - float(pending[id][1])
				data.shortest = minf(data.shortest, elapsed)
				data.longest = maxf(data.longest, elapsed)
				if elapsed < 0.10 or r.position.distance_to(moved[id]) < 0.10:
					data.nonwalking_arrivals += 1
				pending.erase(id)
			else:
				data.nonwalking_arrivals += 1
	data.inactive = population - recorded.size()
	fx.host.free()
	return data


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)
