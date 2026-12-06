extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const CONTROLLER := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const SUMMONING := preload("res://scenes/island/l1_summoning_shop.tscn")
const TEAM_SIZES := [3, 5, 7, 9]
const PAIRS_PER_SIZE := 40

var _catalog := CATALOG.new()
var _passes := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "load project data"):
		_test_retarget()
		_test_offensive_skills()
		await _test_shop_card()
		_benchmark()
	print("Shop card and smart retargeting: %d/%d PASS" % [_passes, _passes + _failures])
	quit(0 if _failures == 0 else 1)


func _test_retarget() -> void:
	var e := _fight()
	var tick := e.step_tick()
	_check(_target(tick, 1) == -1 and _target(tick, 2) == -2, "split fire away from an expected lethal hit")
	_check(_action(tick, -1).size() == 1 and tick.deaths.size() == 1, "expected-dead unit still acts before unified death check")
	e = _fight(false)
	tick = e.step_tick()
	_check(_target(tick, 2) == -1 and _overkill(tick) > 0, "baseline focuses both hits and records wasted HP damage")
	e = _fight(true, true)
	tick = e.step_tick()
	_check(_target(tick, 2) == -1, "fall back when the second target is outside range")
	e = _fight()
	_unit(e, -1).shield = 110.0
	tick = e.step_tick()
	_check(_target(tick, 2) == -1, "shield contributes to projected durability")
	e = _fight()
	_unit(e, -1).max_hp = 1000.0
	_unit(e, -1).hp = 45.0
	_unit(e, -1).shield = 210.0
	_unit(e, -2).hp = 800.0
	e._skills._status(_unit(e, 1), _unit(e, 1), {"true_fraction": 0.8}, 1, {"buffs": []}, &"tempo")
	_check(_target(e.step_tick(), 2) == -2, "true damage forecasts lethal HP through a shield")
	e = _fight()
	_unit(e, -1).dodge = 0.55
	_unit(e, -1).hp = 65.0
	_check(_target(e.step_tick(), 2) == -1, "basic hit forecast discounts dodge probability")
	e = _fight()
	_unit(e, -1).reduction = 0.65
	_check(_target(e.step_tick(), 2) == -1, "basic hit forecast uses mitigation")
	e = _fight()
	e.tick = ENGINE.OVERDRIVE_START - 1
	_unit(e, -1).hp = 110.0
	_check(_target(e.step_tick(), 2) == -2, "Overdrive is included in lethal forecasting")
	e = _fight()
	e._skills._status(_unit(e, -1), _unit(e, 2), {"taunt": true}, 1, {"buffs": []}, &"taunt")
	_check(_target(e.step_tick(), 2) == -1, "taunt keeps the forced target even if lethal")


func _test_offensive_skills() -> void:
	var e := _fight(true, false, "ningguang")
	_unit(e, 2).cd = 1
	var tick := e.step_tick()
	var area: bool = tick.buffs.any(func(event: Dictionary) -> bool:
		return event.kind == &"aoe" and event.source_id == 2 and event.cell == Vector2i(5, 5))
	_check(_target(tick, 2) == -2 and area, "damage-only AOE moves its primary center to a live alternative")
	e = _fight(true, false, "fischl", true, "mona")
	_unit(e, 1).cd = 1
	_unit(e, 1).atk = 50.0
	_unit(e, -1).dodge = 0.55
	tick = e.step_tick()
	_check(_target(tick, 2) == -2, "always-hit skills reserve full damage through high dodge")
	e = _fight(true, false, "fischl", false)
	_unit(e, 2).cd = 1
	tick = e.step_tick()
	_check(_action(tick, 2)[0].kind == &"skill" and _target(tick, 2) == -2, "low-HP targeting skill advances to next viable enemy")

	e = _fight(true, false, "fischl", true, "mona")
	_unit(e, 1).cd = 1
	_unit(e, 1).atk = 180.0
	_unit(e, -2).hp = 65.0
	e._units.append(e._build_unit(_row("noelle", -3, 5, 7), &"enemy"))
	var far := _unit(e, -3)
	far.move = 0
	far.cd = 99
	_unit(e, 2).range = 4
	tick = e.step_tick()
	_check(_target(tick, 2) == -3, "forecast reserves every damage packet from multi-target skills")
	e = _fight(true, false, "fischl", true, "mona")
	_unit(e, 1).cd = 1
	_unit(e, -2).hp = 30.0
	tick = e.step_tick()
	_check(_action(tick, 2).size() == 1 and _target(tick, 2) == -2,
		"when all in-range enemies are expected to die, keep the normal priority and cast")


func _test_shop_card() -> void:
	var scene := SUMMONING.instantiate()
	root.add_child(scene)
	var controller := scene.get_node("ShopController") as CONTROLLER
	controller.set_process(false)
	var shop := controller.shop_system
	shop.start_new_run(148)
	shop.gold = 50
	for id in ["tingyun", "ningguang", "nicole"]:
		_buy(shop, id)
	_check(shop.deploy_from_bench(0, 3, 3).ok, "synergy fixture includes deployed and bench units")
	shop.gold = 2
	var data := controller.format_inspection_card("qingque")
	_check(data.name == "青雀" and data.cost == 2 and roundi(data.stats.max_hp) == 644 and roundi(data.stats.atk) == 106
		and is_equal_approx(data.stats.ap, 1.20) and data.stats.range == 4 and data.stats.move == 1 and data.stats.cd == 3 and data.stats.loop_cd == 4,
		"real Qingque rarity and scaled 1-star stats")
	_check(data.ownership == "未拥有" and data.faction_preview.current == 1 and data.faction_preview.after == 2
		and data.faction_preview.next_tier == 3 and data.faction_preview.members == ["停云"], "faction preview shows the deployed teammate")
	_check(data.class_preview.current == 2 and data.class_preview.after == 3 and data.class_preview.delta == 1
		and data.class_preview.activation == 3 and data.class_preview.bonus == "全队法强 +30%" and data.class_preview.members == ["凝光", "妮可"],
		"class preview matches the 3-caster activation and bonus")
	_check(data.summary.contains("35%") and data.skill == "暗杠爆牌" and data.archetype == "AOE 轰炸" and data.affordable, "skill text and purchase state use live data")
	var card := controller._inspection
	var count := card.find_children("*", "Control", true, false).size()
	card.present(data)
	_check(card.visible and card.mouse_filter == Control.MOUSE_FILTER_IGNORE and card._rows[1].badge.text.contains("激活 3 术师"),
		"inspection HUD shows activation and ignores mouse input")

	shop.gold = 16
	_buy(shop, "qingque")
	_check(shop.deploy_from_bench(2, 4, 3).ok, "moves first Qingque to the board")
	data = controller.format_inspection_card("qingque")
	_check(data.merge.owned_copies == 1 and data.merge.remaining_to_two == 2 and data.merge.result_star == 1, "counts one deployed Qingque")
	_buy(shop, "qingque")
	data = controller.format_inspection_card("qingque")
	_check(data.merge.owned_copies == 2 and data.merge.result_star == 2 and data.merge.roster_delta == -1
		and data.class_preview.after == 3 and data.ownership.contains("买入即升 2★"), "purchase forecasts merge across zones and the real post-merge count")
	_buy(shop, "qingque")
	shop.gold = 1
	data = controller.format_inspection_card("qingque")
	card.present(data)
	_check(data.merge.owned_copies == 3 and data.merge.result_star == 1 and not data.affordable and card._gold.text == "当前金币 1G",
		"counts cards behind a merged piece and shows live gold")
	for i in 32:
		card.present(controller.format_inspection_card("qingque" if i % 2 == 0 else "bronya"))
	_check(card.find_children("*", "Control", true, false).size() == count, "repeated inspections reuse existing nodes")
	controller.set_inspection_suppressed(true)
	_check(not controller.is_inspection_visible(), "opening the tactical terminal suppresses inspection")
	scene.queue_free()
	await process_frame
	await process_frame


func _buy(shop: AutochessShopSystem, id: String) -> void:
	var held := shop.offers[0]
	shop.offers[0] = {"char_id": id, "cost": shop.get_unit_config(id).cost}
	shop.pool_counts[id] -= 1
	_check(shop.buy_offer(0).ok, "fixture purchase " + id)
	shop.offers[0] = held


func _fight(smart := true, far := false, second := "fischl", extended := true, first := "fischl") -> ENGINE:
	var e := ENGINE.new(_catalog, extended)
	e.smart_retargeting = smart
	e.start_battle([_row(first, 1, 3, 4), _row(second, 2, 4, 4)],
		[_row("noelle", -1, 4, 5), _row("noelle", -2, 9 if far else 5, 9 if far else 5)], 75)
	for unit in e._units:
		unit.move = 0
		if far and unit.side == &"player":
			unit.range = 3
		unit.atk = 100.0 if unit.side == &"player" else 0.0
		unit.cd = 99
		unit.reduction = 0.0
		unit.dodge = 0.0
		unit.shield = 0.0
	_unit(e, -1).hp = 45.0
	_unit(e, -2).hp = 650.0
	return e


func _benchmark() -> void:
	var roster := _catalog.get_units()
	var covered := {}
	var pairs := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 42606
	for team_size: int in TEAM_SIZES:
		for trial in PAIRS_PER_SIZE:
			var draft_a := _draft(roster, team_size, trial, rng, covered)
			var draft_b := _draft(roster, team_size, trial + 3, rng, covered)
			pairs.append({"a": draft_a, "b": draft_b, "size": team_size, "seed": rng.randi()})
	_check(covered.size() == 48, "benchmark includes every roster unit and all eight factions")
	var baseline := _run_matched(pairs, false)
	var smart := _run_matched(pairs, true)
	_print_comparison("ALL", baseline[0], smart[0])
	for team_size: int in TEAM_SIZES:
		_print_comparison("%dv%d" % [team_size, team_size], baseline[team_size], smart[team_size])
	var before: Dictionary = baseline[0]
	var after: Dictionary = smart[0]
	_check(before.ticks.size() == 320 and after.ticks.size() == 320 and before.under_cap == 320 and after.under_cap == 320,
		"all 640 matches reach a result within 15 Ticks")
	_check(after.waste < before.waste, "retargeting reduces aggregate overkill HP")
	_check(absf(_average(before) - _average(after)) < 1.0 and absf(_blue_rate(before) - _blue_rate(after)) <= 0.05,
		"average length shifts under one Tick and side skew under five percentage points")


func _draft(roster: Array[Dictionary], count: int, trial: int, rng: RandomNumberGenerator, covered: Dictionary) -> Array[Dictionary]:
	var faction: String = CATALOG.FACTION_IDS[trial % CATALOG.FACTION_IDS.size()]
	var shared := _catalog.get_units_by_faction(faction)
	var result: Array[Dictionary] = []
	var cells := {}
	for i in count:
		var pool := shared if trial % 4 != 0 and i < (5 if count >= 7 and trial % 2 == 0 else 3) else roster
		var unit: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
		var cell := Vector2i(rng.randi_range(1, 8), rng.randi_range(2, 4))
		while cells.has(cell):
			cell = Vector2i(rng.randi_range(1, 8), rng.randi_range(2, 4))
		cells[cell] = true
		covered[unit.char_id] = true
		var row := _row(unit.char_id, i + 1, cell.x, cell.y)
		row.star = rng.randi_range(1, 2) if trial % 3 != 0 else rng.randi_range(1, 3)
		result.append(row)
	return result


func _run_matched(pairs: Array, enabled: bool) -> Dictionary:
	var engine := ENGINE.new(_catalog)
	engine.smart_retargeting = enabled
	var output := {}
	for key in [0, 3, 5, 7, 9]:
		output[key] = {"ticks": [], "under_cap": 0, "in_band": 0, "blue": 0, "waste": 0.0, "hp_damage": 0.0}
	for pair in pairs:
		for swap in [false, true]:
			var enemy := _mirror(pair.a if swap else pair.b)
			if not engine.start_battle(pair.b if swap else pair.a, enemy, pair.seed):
				_check(false, "benchmark battle failed to initialize")
				continue
			var waste := 0.0
			var hp_damage := 0.0
			while not engine.finished and engine.tick < ENGINE.MAX_TICKS:
				var script := engine.step_tick()
				for hit in script.damages:
					if signi(hit.source_id) != signi(hit.target_id):
						hp_damage += float(hit.amount)
						waste += float(hit.overkill)
			for key in [0, pair.size]:
				var stats: Dictionary = output[key]
				stats.ticks.append(engine.tick)
				stats.under_cap += int(engine.finished and engine.tick <= 15)
				stats.in_band += int(engine.finished and engine.tick >= 10 and engine.tick <= 15)
				stats.blue += int(engine.winner == &"player")
				stats.waste += waste
				stats.hp_damage += hp_damage
	return output


func _mirror(roster: Array) -> Array[Dictionary]:
	var enemy: Array[Dictionary] = []
	for row in roster:
		var mirrored := _row(row.char_id, -row.instance_id, 9 - row.x, 9 - row.y)
		mirrored.star = row.star
		enemy.append(mirrored)
	return enemy


func _print_comparison(label: String, before: Dictionary, after: Dictionary) -> void:
	for pair in [[before, "off"], [after, "on"]]:
		var stats: Dictionary = pair[0]
		stats.ticks.sort()
		@warning_ignore("integer_division")
		var middle: int = stats.ticks.size() / 2
		var median := (float(stats.ticks[middle - 1]) + float(stats.ticks[middle])) * 0.5
		var count: float = stats.ticks.size()
		print("Balance %s %s | n=%d avg=%.3f median=%.1f <=15=%.2f%% 10-15=%.2f%% blue=%.2f%% red=%.2f%% overkill_hp=%.2f share=%.3f%%" % [
			label, pair[1], count, _average(stats), median, 100.0 * stats.under_cap / count, 100.0 * stats.in_band / count,
			100.0 * _blue_rate(stats), 100.0 * (1.0 - _blue_rate(stats)), stats.waste, 100.0 * stats.waste / stats.hp_damage,
		])
	print("Balance %s overkill reduction=%.2f%%" % [label, 100.0 * (before.waste - after.waste) / before.waste])


func _average(stats: Dictionary) -> float:
	var total := 0
	for tick_count in stats.ticks:
		total += int(tick_count)
	return float(total) / float(stats.ticks.size())


func _blue_rate(stats: Dictionary) -> float:
	return float(stats.blue) / float(stats.ticks.size())


func _overkill(tick: Dictionary) -> float:
	var amount := 0.0
	for hit in tick.damages:
		amount += float(hit.overkill)
	return amount


func _row(id: String, instance_id: int, x: int, y: int) -> Dictionary:
	return {"char_id": id, "instance_id": instance_id, "x": x, "y": y, "star": 1}


func _unit(engine: ENGINE, id: int) -> Dictionary:
	for unit in engine._units:
		if unit.id == id:
			return unit
	return {}


func _action(tick: Dictionary, id: int) -> Array:
	return tick.actions.filter(func(action: Dictionary) -> bool: return action.unit_id == id)


func _target(tick: Dictionary, id: int) -> int:
	var actions := _action(tick, id)
	return int(actions[0].target_id) if not actions.is_empty() else 0


func _check(value: bool, label: String) -> bool:
	if value:
		_passes += 1
	else:
		_failures += 1
		print("FAIL: ", label)
	return value
