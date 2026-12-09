extends SceneTree
## The same day-one cohort size, seeds and timing as the visitor baseline.
## Uses actual daily ownership, arrival staging, reservations, movement and phase transitions.
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const ISLAND := preload("res://scenes/clover_island.tscn")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const ALLOWED := ["scenic_west_entrance", "scenic_west_foliage", "scenic_west_bridge", "scenic_flower_railing"]
const AREAS := ["lounge", "west_garden", "connector"]
var passed := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _fixture(n: int) -> Dictionary:
	var base := ISLAND.instantiate() as Node3D
	var script: Script = base.get_script()
	base.set_script(null) # Bypass the unrelated Forward+ coast guard in headless runs.
	root.add_child(base)
	base.set_script(script)
	base.set_process(false)
	base.set_physics_process(false)
	var court := base.get_node("Landscape/Structures/CentralCourtyard")
	var slots := SLOTS.new()
	var did_load := slots.load_data()
	var shop := SHOP.new()
	var ready: bool = shop.start_new_run(140 + n).ok
	shop.gold = 99
	for i in 3:
		ready = shop.buy_offer(i).ok and ready
	var phase := DAY.new()
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	base.add_child(home)
	home.bind(shop, court, board, phase, slots, base.get_node("Landscape/Structures/WestEntryGarden"))
	home._rng.seed = 70940 + n
	for i in 300:
		home.step_logic(0.1)
	phase.set_phase(DAY.Phase.ENEMY_ARRIVAL)
	return {"ok": did_load and ready, "root": base, "home": home, "slots": slots, "phase": phase}

func _run() -> void:
	var results := {"arrivals": {}, "first": {}, "occupied_ticks": {}, "scenic": {}, "visit_duration": [99.0,0.0],
		"sitting": 0, "scenic_total": 0, "arrivals_total": 0, "first_max": 0.0, "repeat": 0, "choices_after_first": 0}
	for seed in 12:
		_verify_one(seed, results)
	print("VISITOR_DISTRIBUTION ", JSON.stringify(results))
	var visits: Dictionary = results.arrivals
	var first: Dictionary = results.first
	var timing: Dictionary = results.occupied_ticks
	var total: int = results.arrivals_total
	var ticks := int(timing.get("lounge", 0)) + int(timing.get("west_garden", 0)) + int(timing.get("connector", 0))
	_check(total > 0 and float(visits.get("lounge", 0)) / maxf(total, 1.0) >= 0.34
		and float(visits.get("lounge", 0)) / maxf(total, 1.0) <= 0.66, "visitors distribute by region rather than chair count")
	_check(ticks > 0 and float(timing.get("lounge", 0)) / maxf(ticks, 1.0) < 0.72, "lounge no longer dominates occupied visitor time")
	_check(int(first.get("lounge", 0)) < 27 and int(first.get("west_garden", 0)) > 0 and int(first.get("connector", 0)) > 0,
		"first appointments use every area without requiring a fixed split")
	_check(results.scenic.size() == ALLOWED.size() and results.sitting > total / 2.0
		and results.scenic_total > 0, "all four scenic stops and ordinary sitting actually occur")
	_check(float(results.repeat) / maxf(results.choices_after_first, 1.0) < 0.35, "same region is an exception, not a loop")
	_boundary()
	var out := OS.get_environment("AUTCH_VISITOR_REPORT")
	if not out.is_empty():
		var fp := FileAccess.open(out, FileAccess.WRITE)
		if fp != null:
			fp.store_string(JSON.stringify(results, "  "))
			fp.close()
	print("Autochess visitor schedule: %d/%d PASS" % [passed, passed + failed])
	quit(int(failed > 0))

func _verify_one(seed: int, results: Dictionary) -> void:
	var fx := _fixture(seed)
	var home: HOME = fx.home
	var slots: SLOTS = fx.slots
	var last := {}
	var last_zones := {}
	var start_tokens := {}
	var present := {}
	var safe := true
	for step in 1800:
		home.step_logic(0.1)
		for id: int in home._enemy_visitors:
			var r: HOME.Resident = home._residents[id]
			var slot := str(r.daily_id)
			var row: Dictionary = slots.slots.get(slot, {})
			if row.is_empty():
				continue
			if row.floor_id != "L1" or row.zone_id not in AREAS:
				safe = false
			if r.state == HOME.ResidentState.DAILY_WALK and not start_tokens.has(r.daily_token):
				start_tokens[r.daily_token] = r.position
			if r.state != HOME.ResidentState.DAILY_OCCUPY:
				continue
			_add(results.occupied_ticks, row.zone_id)
			if last.get(id, 0) == r.daily_token:
				continue
			last[id] = r.daily_token
			if not present.has(id):
				_add(results.first, row.zone_id)
				results.first_max = maxf(results.first_max, step * 0.1 + 0.1)
			present[id] = true
			if last_zones.has(id):
				results.choices_after_first += 1
				if last_zones[id] == row.zone_id:
					results.repeat += 1
			last_zones[id] = row.zone_id
			_add(results.arrivals, row.zone_id)
			results.arrivals_total += 1
			if not start_tokens.has(r.daily_token) or r.position.distance_to(start_tokens[r.daily_token]) < 0.10:
				safe = false
			if row.get("npc_only", false):
				var span: Array = row.dwell_seconds
				if (slot not in ALLOWED or r.daily_duration < float(span[0])
						or r.daily_duration > float(span[1]) or r.daily_motion != "idle"):
					safe = false
				_add(results.scenic, slot)
				results.scenic_total += 1
				results.visit_duration[0] = minf(results.visit_duration[0], r.daily_duration)
				results.visit_duration[1] = maxf(results.visit_duration[1], r.daily_duration)
			elif row.activity_type == "sit":
				results.sitting += 1
	_check(fx.ok and home.get_enemy_visitors().size() == 3 and present.size() == 3 and safe,
		"all three visitors actually walk to allowed public activities in seed %d" % (140 + seed))
	fx.root.free()

func _boundary() -> void:
	var fx := _fixture(0)
	var home: HOME = fx.home
	var slots: SLOTS = fx.slots
	var phase: DAY = fx.phase
	var ids: Array = home._enemy_visitors.keys()
	for i in 30:
		home.step_logic(0.1)
	var guest: int = ids[0]
	var walking: int = ids[1]
	home.release_daily_slot(guest)
	for key: String in slots.slots:
		var row: Dictionary = slots.slots[key]
		if row.get("npc_only", false) and key not in ALLOWED:
			_check(not home.assign_daily_slot(guest, key), "never opens " + key + " to guests")
	for key: String in ["l2_suite_01_bed_01", "rainforest_sofa_01", "round_pool_soak_01", "spa_submerged_seat_01"]:
		_check(slots.slots.has(key) and not home.assign_daily_slot(guest, key), "no direct guest dispatch to protected area " + key)
	_check(not home.assign_daily_slot(guest, ALLOWED[0], true), "guest scenic staging cannot jump to the spot")
	_check(home.assign_daily_slot(guest, ALLOWED[0]), "guest can claim the audited entrance at 11")
	for step in 600:
		home.step_logic(0.1)
		if home.get_resident_state(guest) == HOME.ResidentState.DAILY_OCCUPY:
			break
	_check(home.get_resident_state(guest) == HOME.ResidentState.DAILY_OCCUPY and home.get_daily_slot(guest) == ALLOWED[0],
		"11:00 guest reaches the standing position through real movement")
	home.release_daily_slot(walking)
	# Clear any fixture occupancy on this same point, without staging the second guest.
	for id in ids:
		if home.get_daily_slot(id) == ALLOWED[3]:
			home.release_daily_slot(id)
	_check(home.assign_daily_slot(walking, ALLOWED[3]), "guest starts towards the connector just before noon")
	home.step_logic(0.2)
	_check(home.get_resident_state(walking) == HOME.ResidentState.DAILY_WALK, "second scenic reservation is still in flight")
	var before_occupied := home.get_resident_position(guest)
	var before_walking := home.get_resident_position(walking)
	phase.set_phase(DAY.Phase.NOON_ACTIVITY)
	_check(slots.claim_slot(guest).is_empty() and slots.claim_slot(walking).is_empty(), "noon releases both reserved and occupied guest scenic slots")
	_check(home.get_resident_position(guest).is_equal_approx(before_occupied)
		and home.get_resident_position(walking).is_equal_approx(before_walking),
		"noon interrupts standing and walking without a displacement")
	for id in ALLOWED:
		_check(not home.assign_daily_slot(guest, id), "no new scenic guest claim outside 11:00")
	fx.root.free()

func _add(map: Dictionary, key: String) -> void:
	map[key] = int(map.get(key, 0)) + 1

func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: ", label)
