class_name AutochessAiOpponent
extends RefCounted

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const TACTICS := preload("res://scripts/autochess/autochess_ai_tactics.gd")
const PRESET_PATH := "res://data/autochess/ai_opponent_presets.json"
const MAX_ACTIONS := 64
const PROJECTED_INSTANCE := 2147483647
const CENTRE := [4, 5, 3, 6, 2, 7, 1, 8, 0, 9]
const FLANK := [1, 8, 0, 9, 2, 7, 3, 6, 4, 5]
const SKILL_VALUE := {
	"team_shield": 0.34, "guard_taunt": 0.29, "group_heal": 0.30,
	"buff_tempo": 0.41, "dot_debuff": 0.30, "aoe_blast": 0.39, "summon_turret": 0.45,
	"line_cleave": 0.39, "burst_execute": 0.33, "sniper_shot": 0.35,
}
const TIER_VALUE := {
	"opening_shield": 0.00046, "attack_flat": 0.0044, "range_add": 0.095,
	"ap_add": 0.29, "skill_cd_reduction": 0.10, "initial_cd_reduction": 0.081,
	"max_hp_add": 0.69, "damage_reduction_add": 0.86, "dodge_add": 0.65,
	"healing_and_shield_add": 0.12, "damage_add": 0.66, "skill_and_dot_damage_add": 0.35,
	"skill_damage_add": 0.31,
	"enemy_damage_reduction_subtract": 1.0, "ally_death_splash_hp_fraction": 0.43,
}

var shop: SHOP
var difficulty_id := "standard"
var archetype_id := ""
var decided_day := 0
var locked_wave: Array[Dictionary]:
	get:
		return _wave.duplicate(true)
var _wave: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _seed := 0
var _difficulties: Dictionary = {}
var _archetypes: Dictionary = {}
var _units: Dictionary = {}
var _qualities: Dictionary = {}
var _tiers: Dictionary = {}
var _report: Dictionary = {}
var _strategy_id := ""
var _intel_day := 0
var _player_opening: Array[Dictionary] = []
var _combat_values: Dictionary = {}
var _tier_values: Dictionary = {}
var _skill_values: Dictionary = {}
var _kit_tags: Dictionary = {}
var _odds: Dictionary = {}
var _tactics: TACTICS
var _market_usec := 0
var _lookahead_usec := 0


func _init() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESET_PATH))
	if data is not Dictionary or int(data.get("schema", 0)) != 1:
		return
	for item: Dictionary in data.get("difficulties", []):
		_difficulties[str(item.id)] = item
	for item: Dictionary in data.get("archetypes", []):
		_archetypes[str(item.id)] = item
	difficulty_id = str(data.get("default_difficulty", "standard"))


func start_new_run(run_seed: int, new_difficulty := "standard", forced_archetype := "") -> Dictionary:
	if not _difficulties.has(new_difficulty) or _archetypes.is_empty() or (not forced_archetype.is_empty() and not _archetypes.has(forced_archetype)):
		return {"ok": false, "reason": "invalid_preset"}
	_seed = run_seed
	_rng.seed = run_seed ^ 0x5C20A11
	var ids := _archetypes.keys()
	archetype_id = forced_archetype if not forced_archetype.is_empty() else str(ids[_rng.randi_range(0, ids.size() - 1)])
	difficulty_id = new_difficulty
	_strategy_id = archetype_id
	_intel_day = 0
	_player_opening.clear()
	_combat_values.clear()
	_tier_values.clear()
	_skill_values.clear()
	_kit_tags.clear()
	shop = SHOP.new()
	# Do not let the shop's -1 randomization sentinel make a single split seed nondeterministic.
	var shop_seed := run_seed ^ 0x21A7C3
	var result := shop.start_new_run(0x7AC319 if shop_seed == -1 else shop_seed)
	_odds = shop._rules.get("odds_by_level", {})
	_tactics = TACTICS.new(shop._catalog)
	_wave.clear()
	_report.clear()
	_units.clear()
	_qualities.clear()
	_tiers.clear()
	decided_day = 0
	return result


func get_shop() -> SHOP:
	return shop


func set_difficulty(id: String) -> bool:
	if not _difficulties.has(id):
		return false
	difficulty_id = id
	return true


func get_difficulty_id() -> String:
	return difficulty_id


func uses_lookahead() -> bool:
	return int(_difficulties.get(difficulty_id, {}).get("lookahead_trials", 0)) > 0


func get_stat_multiplier() -> float:
	return float(_difficulties.get(difficulty_id, {}).get("stat_multiplier", 1.0))


func get_archetype_info() -> Dictionary:
	return _archetypes.get(archetype_id, {}).duplicate(true)


func list_difficulties() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for item: Dictionary in _difficulties.values():
		rows.append(item.duplicate(true))
	return rows


func get_decision_report() -> Dictionary:
	return _report.duplicate(true)


func get_locked_wave_for_day(day: int) -> Array[Dictionary]:
	if day != decided_day or day < 1:
		return []
	return _wave.duplicate(true)


func decide_day(day: int) -> Array[Dictionary]:
	if shop == null or day < 1 or day < decided_day:
		return []
	while decided_day < day:
		if decided_day > 0 and not bool(shop.advance_to_next_day().ok):
			return []
		_decide_current()
		if decided_day != shop.day:
			return []
	return get_locked_wave_for_day(day)


func _decide_current() -> void:
	var d: Dictionary = _difficulties[difficulty_id]
	var a: Dictionary = _archetypes[_strategy_id]
	var day := shop.day
	_report = {"day": day, "gold_before": shop.gold, "level_before": shop.level, "purchases": 0, "sales": 0,
		"free_refreshes_used": 0, "paid_refreshes": 0, "exp_purchases": 0,
		"bonus_daily_gold": 0, "bonus_free_refreshes": 0, "bonus_daily_exp": 0}
	if day > 1:
		_report.bonus_daily_gold = int(d.bonus_daily_gold)
		_report.bonus_free_refreshes = int(d.bonus_free_refreshes)
		_report.bonus_daily_exp = int(d.bonus_daily_exp)
		shop.gold += int(d.bonus_daily_gold)
		shop.free_refreshes += int(d.bonus_free_refreshes)
		shop._add_exp(int(d.bonus_daily_exp))
	if bool(d.strategic_economy):
		_decide_strategy(d)
		return
	var reserve := minf(float(d.interest_floor), float(a.interest_floor)) * clampf((day - 1.0) / 3.0, 0.0, 1.0)
	reserve *= 0.5 if day <= 4 and difficulty_id == "standard" else 0.85
	_level_node(d, a, reserve)
	var line := _select_line()
	_deploy(line)
	var paid_budget := 0
	if bool(d.pursue_stars):
		paid_budget = roundi(float(a.roll_aggressiveness) * (2.0 if bool(d.prioritize_level) else 1.0))
	var refresh_limit := mini(int(d.max_refreshes), shop.free_refreshes + paid_budget)
	var refreshes := 0
	var steps := 0
	while steps < MAX_ACTIONS:
		var options := _best_offer(line, reserve)
		steps += 1
		if not options.is_empty():
			var sale := int(options.sale)
			if sale >= 0:
				if not bool(shop.sell_bench_unit(sale).ok):
					break
				_report.sales += 1
			if not bool(shop.buy_offer(int(options.slot)).ok):
				break
			_report.purchases += 1
			line = _select_line()
			_deploy(line)
			continue
		if refreshes >= refresh_limit:
			break
		if shop.free_refreshes == 0 and shop.gold < reserve + shop.get_refresh_price() + 3:
			break
		var result := shop.refresh_shop()
		if not bool(result.ok):
			break
		refreshes += 1
		if bool(result.used_free_refresh):
			_report.free_refreshes_used += 1
		else:
			_report.paid_refreshes += 1
	if bool(d.pursue_stars):
		_sell_for_interest(line)
	_deploy(line)
	_wave = _position(line)
	decided_day = day
	_report.merge({"gold_after": shop.gold, "level_after": shop.level, "pop": _wave.size(), "steps": steps})


func _decide_strategy(d: Dictionary) -> void:
	var elapsed := Time.get_ticks_usec()
	var line := _select_line()
	_deploy(line)
	var steps := 0
	while steps < MAX_ACTIONS:
		var reserve := _interest_reserve(d, line)
		var buy := _strategic_offer(line, reserve)
		var level := _level_plan(line, reserve, d)
		steps += 1
		if not level.is_empty() and (buy.is_empty() or float(level.priority) > float(buy.priority)):
			for id: int in level.sales:
				if shop.sell_bench_unit(_roster_index(shop.bench, id)).ok:
					_report.sales += 1
			for i in int(level.buys):
				if not shop.buy_exp().ok:
					break
				_report.exp_purchases += 1
		elif not buy.is_empty():
			if int(buy.sale) >= 0:
				if not shop.sell_bench_unit(int(buy.sale)).ok:
					break
				_report.sales += 1
			if not shop.buy_offer(int(buy.slot)).ok:
				break
			_report.purchases += 1
		elif _should_refresh(d, line, reserve):
			var refresh := shop.refresh_shop()
			if not refresh.ok:
				break
			var counter := "free_refreshes_used" if refresh.used_free_refresh else "paid_refreshes"
			_report[counter] += 1
			continue
		else:
			break
		line = _select_line()
		_deploy(line)
	_liquidate_for_interest(line, d)
	var pivot := _evaluate_pivot(int(d.pivot_candidates), line)
	var intel: Array[Dictionary] = []
	if bool(d.use_previous_battle) and _intel_day == shop.day - 1:
		intel = _player_opening
	var trials := int(d.lookahead_trials)
	if shop.level >= 7:
		trials = mini(trials, 12)
	var plans := _final_lines(3 if bool(d.formation_search) else 1)
	if trials > 0 and not plans.is_empty():
		plans.append_array(_known_shop_plans(plans[0].line))
	_market_usec = Time.get_ticks_usec() - elapsed
	var chosen := {}
	if bool(d.formation_search) and not plans.is_empty():
		var references := _tactics.references(shop.day, intel, trials > 0)
		var formations: Array[Dictionary] = []
		for plan in plans:
			var layouts := _tactics.formations(plan.line, float(plan.value), references)
			for layout: Dictionary in layouts:
				layout.offer = int(plan.get("offer", -1))
				layout.sales = plan.get("sales", [])
			formations.append_array(layouts)
		formations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.score) > float(b.score))
		if not formations.is_empty():
			elapsed = Time.get_ticks_usec()
			chosen = _tactics.choose(formations, references, trials, hash([_seed, shop.day, &"ai_lookahead"]))
			_report.lookahead_trials = _tactics.trials_run
			_lookahead_usec = Time.get_ticks_usec() - elapsed
	if not chosen.is_empty() and not _commit_forecast_plan(chosen):
		chosen = {}
	if chosen.is_empty():
		line = plans[0].line if not plans.is_empty() else line
		_deploy(line)
		_wave = _position(line)
	else:
		_deploy(chosen.line)
		_wave = chosen.wave
		_sync_positions(chosen.line, _wave)
		_report.formation = chosen.name
	decided_day = shop.day
	_report.merge({"gold_after": shop.gold, "level_after": shop.level, "pop": _wave.size(), "steps": steps,
		"strategy_id": _strategy_id, "pivoted": pivot, "intel_day": _intel_day if not intel.is_empty() else 0})


func _known_shop_plans(current: Array[Dictionary]) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var pool := _owned()
	var baseline := _line_value(current)
	for i in shop.offers.size():
		var offer := shop.offers[i]
		if offer.is_empty():
			continue
		var id := str(offer.char_id)
		var price := int(offer.cost)
		var star := int(shop.preview_purchase_merge(id).result_star)
		var needs_seat := star == 1 and shop.bench.size() == shop.get_bench_capacity()
		var after := _strategic_line(_project_purchase(pool, id, star, -1), shop.level)
		if not after.any(func(row: Dictionary) -> bool: return int(row.instance_id) == PROJECTED_INSTANCE):
			continue
		var gain := _line_value(after) - baseline
		if (star > 1 and not _merge_is_worthwhile(current, after, gain)) or gain < -0.20:
			continue
		var funding := {"sales": [], "refund": 0, "loss": 0.0}
		if needs_seat or price > shop.gold:
			var keep := after.duplicate()
			for row: Dictionary in pool:
				if str(row.char_id) == id:
					keep.append(row)
			funding = _finance_upgrade(keep, maxi(1, price - shop.gold))
			if funding.is_empty():
				continue
		var score := baseline + gain - 0.09 * price - 0.17 * _interest_loss(price, int(funding.refund))
		candidates.append({"line": after, "value": score - float(funding.loss), "offer": i, "sales": funding.sales})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.value) > float(b.value))
	candidates.resize(mini(2, candidates.size()))
	return candidates





func _commit_forecast_plan(plan: Dictionary) -> bool:
	for id: int in plan.sales:
		if not shop.sell_bench_unit(_roster_index(shop.bench, id)).ok:
			return false
		_report.sales += 1
	var offer := int(plan.get("offer", -1))
	if offer < 0:
		return true
	var purchase := shop.buy_offer(offer)
	if not purchase.ok:
		return false
	_report.purchases += 1
	_report.forecast_purchase = true
	for row: Dictionary in plan.line:
		if int(row.instance_id) == PROJECTED_INSTANCE:
			row.instance_id = int(purchase.instance_id)
			break
	return true


func _interest_reserve(d: Dictionary, line: Array[Dictionary]) -> int:
	var rules: Dictionary = shop._rules.interest
	var step := int(rules.gold_step)
	var current := mini(int(rules.cap) * step, shop.gold - posmod(shop.gold, step))
	var growth := mini(2, maxi(0, shop.day - 4)) + maxi(0, shop.day - 8)
	var preferred := mini(int(rules.cap) * step, int(d.interest_floor) + growth * step)
	if bool(d.use_previous_battle) and _intel_day == shop.day - 1 and _player_opening.size() > line.size():
		preferred = maxi(0, preferred - step)
	if shop.day <= 1:
		return 0
	var expected := mini(int(rules.cap) * step, int(ceil(float(shop.gold) / step)) * step)
	var reserve := mini(expected if bool(d.roll_expected_value) else current, preferred)
	if line.size() < shop.level or (shop.day <= 3 and _line_value(line) < float(shop.level) * 1.60):
		reserve = maxi(0, reserve - step)
	return reserve


func _interest_loss(price: int, refund := 0) -> float:
	var rules: Dictionary = shop._rules.interest
	var step := float(rules.gold_step)
	var cap := int(rules.cap)
	return float(mini(cap, floori(shop.gold / step)) - mini(cap, floori((shop.gold + refund - price) / step)))


func _level_plan(line: Array[Dictionary], reserve: int, d: Dictionary) -> Dictionary:
	var next := shop.get_exp_to_next()
	if next <= 0:
		return {}
	var buys := ceili(float(maxi(0, next - shop.exp)) / shop.get_exp_purchase_amount())
	var price := buys * shop.get_exp_price()
	if price <= 0 or line.size() < shop.level:
		return {}
	var pool := _owned()
	var extra := _market_line(pool, shop.level + 1)
	var needed := 0
	var gain := _line_value(extra) - _line_value(line)
	if extra.size() <= line.size():
		var reinforcement := _affordable_reinforcement(price)
		if reinforcement.is_empty():
			return {}
		needed = int(reinforcement.cost)
		gain = 0.85 * _combat_value(str(reinforcement.char_id), 1)
	var funding := {"sales": [], "refund": 0, "loss": 0.0}
	if shop.gold < price + needed:
		if not bool(d.fund_spikes) or extra.size() <= line.size():
			return {}
		funding = _finance_upgrade(extra, price + needed - shop.gold)
		if funding.is_empty():
			return {}
	var urgency := float(d.early_level_weight) if shop.day <= 4 else float(d.late_level_weight)
	if line.size() < _player_opening.size() and bool(d.use_previous_battle) and _intel_day == shop.day - 1:
		urgency += 0.08
	var future := _roll_ev(line, shop.level) if bool(d.roll_expected_value) else 0.0
	var odds_delta := _roll_ev(line, shop.level + 1) - future if bool(d.roll_expected_value) else 0.0
	var xp_soon := 0.34 if next - shop.exp <= int(shop._rules.daily_exp) else 0.0
	var refund := int(funding.refund)
	var priority := urgency * gain + odds_delta - xp_soon - 0.085 * float(price) - 0.20 * _interest_loss(price, refund)
	priority -= float(funding.loss)
	if shop.gold + refund - price - needed < reserve:
		priority -= 0.46 if shop.day <= 3 else 0.24
	if extra.size() <= line.size():
		priority -= 0.18
	if priority <= maxf(0.19, future * 0.68 - 0.12):
		return {}
	return {"buys": buys, "priority": priority, "sales": funding.sales}


func _finance_upgrade(keep: Array[Dictionary], shortage: int) -> Dictionary:
	var options: Array[Dictionary] = []
	var owned := _owned()
	var counts := {}
	for row: Dictionary in owned:
		var id := str(row.char_id)
		counts[id] = int(counts.get(id, 0)) + 1
	for row: Dictionary in shop.bench:
		var id := str(row.char_id)
		if row in keep or int(row.star) != 1 or int(counts[id]) > 1:
			continue
		var refund := shop.get_sell_refund(row)
		var cost := 0.15 + _combat_value(id, 1) * 0.10 + _offer_option(id, counts, keep, true)
		options.append({"id": int(row.instance_id), "loss": cost, "refund": refund})
	options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.loss) / int(a.refund) < float(b.loss) / int(b.refund))
	var funding := {"sales": [], "refund": 0, "loss": 0.0}
	for option: Dictionary in options:
		funding.sales.append(option.id)
		funding.refund += int(option.refund)
		funding.loss += float(option.loss)
		if int(funding.refund) >= shortage:
			return funding
		if funding.sales.size() >= 2:
			break
	return {}


func _affordable_reinforcement(exp_cost: int) -> Dictionary:
	var best := {}
	var high := 0.0
	for offer: Dictionary in shop.offers:
		if offer.is_empty() or shop.gold - exp_cost < int(offer.cost):
			continue
		var id := str(offer.char_id)
		if int(shop.preview_purchase_merge(id).result_star) > 1:
			continue
		var value := _combat_value(id, 1) - 0.12 * int(offer.cost)
		if value > high:
			high = value
			best = offer
	return best


func _owned() -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	pool.append_array(shop.board)
	pool.append_array(shop.bench)
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.instance_id) < int(b.instance_id))
	return pool


func _project_purchase(pool: Array[Dictionary], id: String, star: int, sale: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var removed := [0, 0, 0, 0]
	var selling := int(shop.bench[sale].instance_id) if sale >= 0 else -1
	for row: Dictionary in pool:
		if int(row.instance_id) == selling:
			continue
		var current := int(row.star)
		if str(row.char_id) == id and current < star and removed[current] < 2:
			removed[current] += 1
		else:
			result.append(row)
	result.append({"char_id": id, "star": star, "instance_id": PROJECTED_INSTANCE})
	return result


func _strategic_offer(line: Array[Dictionary], reserve: int) -> Dictionary:
	var pool := _owned()
	var baseline := _line_value(line)
	var best := {}
	var high := -INF
	var quantities := {}
	var ev := bool(_difficulties[difficulty_id].roll_expected_value)
	for row: Dictionary in pool:
		if int(row.star) == 1:
			var id := str(row.char_id)
			quantities[id] = int(quantities.get(id, 0)) + 1
	for i in shop.offers.size():
		var offer := shop.offers[i]
		if offer.is_empty():
			continue
		var id := str(offer.char_id)
		var price := int(offer.cost)
		var star := int(shop.preview_purchase_merge(id).result_star)
		var sale := -1
		if (star == 1 and shop.bench.size() >= shop.get_bench_capacity()) or (price > shop.gold and (star == 1 or bool(_difficulties[difficulty_id].fund_spikes))):
			sale = _strategic_sale(line, quantities, id, price)
			if sale < 0:
				continue
		var refund := shop.get_sell_refund(shop.bench[sale]) if sale >= 0 else 0
		if shop.gold + refund < price:
			continue
		var projected := _project_purchase(pool, id, star, sale)
		var after := _market_line(projected, shop.level)
		var immediate := _line_value(after) - baseline
		if star > 1 and not _merge_is_worthwhile(line, after, immediate):
			continue
		var stock := _offer_option(id, quantities, line, ev)
		var interest := _interest_loss(price, refund) * 0.20
		var priority := immediate + stock - 0.09 * price - interest
		if sale >= 0:
			priority -= 0.12
		if shop.gold + refund - price < reserve:
			var settings: Dictionary = _difficulties[difficulty_id]
			var conservation := float(settings.bench_conservation)
			priority -= conservation if immediate < 0.70 and star == 1 else 0.16
		if immediate < 0.40 and star == 1 and pool.size() >= shop.level + int(_difficulties[difficulty_id].speculative_slots):
			priority -= 0.38
		var threshold := 0.13 if ev else 0.20
		if priority > maxf(threshold, high):
			high = priority
			best = {"slot": i, "sale": sale, "priority": priority, "star": star, "id": id, "cost": price}
	return best


func _merge_is_worthwhile(line: Array[Dictionary], after: Array[Dictionary], gain: float) -> bool:
	if after.size() < line.size() or gain < -0.05:
		return false
	var before_counts := _counts(line)
	var after_counts := _counts(after)
	var lost := 0.0
	for tag: String in before_counts:
		lost += maxf(0.0, _tier_value(tag, int(before_counts[tag])) - _tier_value(tag, int(after_counts.get(tag, 0))))
	return is_zero_approx(lost) or gain >= lost * line.size() * 0.65


func _offer_option(id: String, copies: Dictionary, line: Array[Dictionary], estimate: bool) -> float:
	var n := int(copies.get(id, 0))
	var cost := int(_unit(id).cost)
	var cls := str(_unit(id).class_id)
	var pref: Array = _archetypes[_strategy_id].preferred_classes
	var ability := _combat_value(id, 2) - _combat_value(id, 1)
	var probability := float(_difficulties[difficulty_id].early_pair_value) if cost <= 2 else 0.13
	if estimate:
		var horizon := float(_difficulties[difficulty_id].pair_horizon)
		probability = 1.0 - pow(1.0 - _roll_chance(id, shop.level), horizon)
	var same_offer := 0
	for offer: Dictionary in shop.offers:
		same_offer += int(str(offer.get("char_id", "")) == id)
	if n >= 2:
		return 0.12
	if n == 1:
		var option_base := 0.28 if estimate else 0.18
		if cost == 1 and shop.day <= 4 and line.any(func(unit: Dictionary) -> bool: return str(unit.char_id) == id):
			option_base += float(_difficulties[difficulty_id].cheap_core_bonus)
		return option_base + probability * ability * (1.72 if estimate else 1.42) + (0.70 if same_offer >= 2 else 0.0)
	var option := 0.16 if cls in pref else 0.0
	if line.size() == shop.level and shop.board.size() + shop.bench.size() < shop.level + 1:
		option += 0.40
	if same_offer >= 2:
		option += 0.29 + probability * ability
	return option


func _strategic_sale(line: Array[Dictionary], quantities: Dictionary, incoming: String, price: int) -> int:
	var index := -1
	var worst := INF
	for i in shop.bench.size():
		var row := shop.bench[i]
		var id := str(row.char_id)
		if id == incoming or row in line or shop.gold + shop.get_sell_refund(row) < price:
			continue
		var rank := _offer_option(id, quantities, line, bool(_difficulties[difficulty_id].roll_expected_value))
		rank += 0.37 * _combat_value(id, int(row.star))
		rank += 0.34 if int(quantities.get(id, 0)) >= 2 else 0.0
		if rank < worst:
			index = i
			worst = rank
	return index


func _roll_chance(id: String, level: int) -> float:
	var weights: Array = _odds[str(level)]
	var totals := _roll_totals()
	return _chance_from_totals(id, weights, totals)


func _roll_totals() -> PackedInt32Array:
	var totals := PackedInt32Array([0, 0, 0, 0, 0])
	for char_id: String in shop.pool_counts:
		totals[int(_unit(char_id).cost) - 1] += int(shop.pool_counts[char_id])
	for offer: Dictionary in shop.offers:
		if not offer.is_empty():
			totals[int(offer.cost) - 1] += 1
	return totals


func _chance_from_totals(id: String, weights: Array, totals: PackedInt32Array) -> float:
	var tier := int(_unit(id).cost) - 1
	if totals[tier] <= 0 or int(weights[tier]) == 0:
		return 0.0
	var stock := int(shop.pool_counts[id])
	for offer: Dictionary in shop.offers:
		stock += int(str(offer.get("char_id", "")) == id)
	if stock == 0:
		return 0.0
	var weight := 0
	var slots := int(shop._rules.shop_size)
	var small_pool := false
	for i in 5:
		if totals[i] > 0 and int(weights[i]) > 0:
			weight += int(weights[i])
			small_pool = small_pool or totals[i] < slots
	if small_pool:
		return 1.0 - _miss_with_depletion(tier, stock, totals.duplicate(), weights, slots)
	# With no exhaustion, the number of draws at the target rarity is binomial.
	# The chance of missing that name within its rarity is without replacement.
	var tier_chance := float(weights[tier]) / weight
	var miss := 0.0
	var tier_draws := pow(1.0 - tier_chance, slots)
	if is_equal_approx(tier_chance, 1.0):
		var all_miss := 1.0
		for n in mini(slots, totals[tier]):
			all_miss *= float(totals[tier] - stock - n) / float(totals[tier] - n)
			if all_miss <= 0.0:
				return 1.0
		return 1.0 - all_miss
	var name_miss := 1.0
	for n in range(slots + 1):
		miss += tier_draws * name_miss
		if n == slots or n >= totals[tier] - stock:
			break
		name_miss *= float(totals[tier] - stock - n) / float(totals[tier] - n)
		tier_draws *= float(slots - n) * tier_chance / (float(n + 1) * (1.0 - tier_chance))
	return clampf(1.0 - miss, 0.0, 1.0)


static func _miss_with_depletion(tier: int, stock: int, totals: PackedInt32Array, weights: Array, slots: int) -> float:
	if slots <= 0:
		return 1.0
	var total_weight := 0
	for i in totals.size():
		if totals[i] > 0:
			total_weight += int(weights[i])
	if total_weight == 0:
		return 1.0
	var miss := 0.0
	for i in totals.size():
		if totals[i] == 0 or int(weights[i]) == 0:
			continue
		var probability := float(weights[i]) / total_weight
		if i == tier:
			probability *= 1.0 - float(stock) / totals[i]
		if probability <= 0.0:
			continue
		totals[i] -= 1
		miss += probability * _miss_with_depletion(tier, stock, totals, weights, slots - 1)
		totals[i] += 1
	return miss


func _roll_ev(line: Array[Dictionary], level: int) -> float:
	var counts := {}
	for row in _owned():
		if int(row.star) == 1:
			var id := str(row.char_id)
			counts[id] = int(counts.get(id, 0)) + 1
	var totals := _roll_totals()
	var weights: Array = _odds[str(level)]
	var value := 0.0
	for id: String in counts:
		var cost := int(_unit(id).cost)
		if int(counts[id]) < 2 or shop.gold - shop.get_refresh_price() < cost:
			continue
		var after := _strategic_line(_project_purchase(_owned(), id, 2, -1), shop.level)
		var gain := _line_value(after) - _line_value(line)
		if _merge_is_worthwhile(line, after, gain):
			value += _chance_from_totals(id, weights, totals) * (maxf(0.0, gain) + 0.35) * (1.0 - 0.09 * cost)
	return value + _synergy_roll_ev(line, weights, totals)


func _synergy_roll_ev(line: Array[Dictionary], weights: Array, totals: PackedInt32Array) -> float:
	var tags := _counts(line)
	var wanted := {}
	for tag: String in tags:
		var n := int(tags[tag])
		if _breakpoint(tag, n + 1):
			wanted[tag] = float(line.size()) * (_tier_value(tag, n + 1) - _tier_value(tag, n))
	if wanted.is_empty():
		return 0.0
	var capacity := shop.gold - shop.get_refresh_price()
	var scores: Array[float] = []
	for id: String in shop.pool_counts:
		var cfg := _unit(id)
		var price := int(cfg.cost)
		if price > capacity or int(weights[price - 1]) == 0:
			continue
		var bonus := float(wanted.get(str(cfg.class_id), 0.0)) + float(wanted.get(str(cfg.faction_id), 0.0))
		if bonus < 0.20:
			continue
		# A new unit usually replaces one member, so only count the breakpoints that survive a swap.
		var can_replace := false
		for row: Dictionary in line:
			var old := _unit(str(row.char_id))
			if old.class_id != cfg.class_id and old.faction_id != cfg.faction_id:
				if _combat_value(id, 1) + bonus > _combat_value(str(row.char_id), int(row.star)) + 0.10:
					can_replace = true
					break
		if can_replace:
			scores.append(_chance_from_totals(id, weights, totals) * minf(1.25, bonus) * (1.0 - 0.07 * price))
	scores.sort()
	var value := 0.0
	for i in range(maxi(0, scores.size() - 3), scores.size()):
		value += scores[i]
	return value * 0.55


func _should_refresh(d: Dictionary, line: Array[Dictionary], reserve: int) -> bool:
	if shop.free_refreshes > 0:
		return true
	if int(_report.paid_refreshes) >= int(d.max_refreshes) - 1:
		return false
	var price := shop.get_refresh_price()
	if shop.gold < price + 2:
		return false
	var pressed := line.size() < shop.level
	var floor := reserve if not pressed else maxi(0, reserve - int(shop._rules.interest.gold_step))
	if bool(d.roll_expected_value):
		var ev := _roll_ev(line, shop.level)
		var strength := _line_value(line)
		var can_improve := pressed or strength < float(shop.level) * (1.74 + shop.day * 0.035)
		var savings_cost := 0.12 if shop.gold < floor + price + 2 else 0.0
		return ev + (0.20 if can_improve else 0.0) >= float(d.refresh_ev_floor) + savings_cost + 0.07 * _interest_loss(price) + 0.04 * int(_report.paid_refreshes)
	if shop.gold < floor + price + 2:
		return false
	var count := 0
	for row in line:
		count += int(shop.preview_purchase_merge(str(row.char_id)).remaining_to_two == 1)
	return pressed or (count > 0 and int(_report.paid_refreshes) == 0 and shop.gold >= floor + price + 3)





func _liquidate_for_interest(line: Array[Dictionary], d: Dictionary) -> void:
	_sell_for_interest(line)
	if not bool(d.roll_expected_value) or shop.day == 1:
		return
	var interest: Dictionary = shop._rules.interest
	var step := int(interest.gold_step)
	var needed := step - shop.gold % step
	if needed == step or needed > 4 or shop.gold >= int(interest.cap) * step:
		return
	var spares: Array[Dictionary] = []
	var record := {}
	for row: Dictionary in _owned():
		var id := str(row.char_id)
		record[id] = int(record.get(id, 0)) + 1
	for row: Dictionary in shop.bench:
		var id := str(row.char_id)
		if row not in line and int(row.star) == 1 and int(record[id]) == 1:
			spares.append({"unit": row, "refund": shop.get_sell_refund(row),
				"value": _offer_option(id, record, line, true) + 0.15 * _combat_value(id, 1)})
	spares.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.value) < float(b.value))
	var sales: Array[int] = []
	for spare: Dictionary in spares:
		if sales.size() == 2:
			break
		needed -= int(spare.refund)
		sales.append(int(spare.unit.instance_id))
		if needed <= 0:
			for id: int in sales:
				if shop.sell_bench_unit(_roster_index(shop.bench, id)).ok:
					_report.sales += 1
			return



func _evaluate_pivot(limit: int, line: Array[Dictionary]) -> bool:
	if shop.day <= 1 or limit <= 0 or line.is_empty():
		return false
	var pool := _owned()
	var prospects: Array[Dictionary] = []
	for id: String in _archetypes:
		if id != _strategy_id and not _archetypes[id].preferred_classes.is_empty():
			prospects.append({"id": id, "fit": _plan_fit(pool, id)})
	prospects.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.fit) > float(b.fit))
	var current := _line_value(line) + _plan_fit(line, _strategy_id)
	var best := current + 0.28
	var strategy := _strategy_id
	for i in mini(limit, prospects.size()):
		var id := str(prospects[i].id)
		var candidate := _strategic_line(pool, shop.level, id)
		var losses := 0.0
		for row: Dictionary in line:
			if row not in candidate:
				var cost := int(_unit(str(row.char_id)).cost)
				var invested := cost * int(pow(3, int(row.star) - 1))
				losses += 0.12 * (invested - shop.get_sell_refund(row)) + 0.07 * invested
		var score := _line_value(candidate) + _plan_fit(candidate, id) - losses
		if score > best:
			best = score
			strategy = id
	if strategy == _strategy_id:
		return false
	_strategy_id = strategy
	return true


func _plan_fit(line: Array[Dictionary], id: String) -> float:
	var pref: Array = _archetypes[id].preferred_classes
	var score := 0.0
	for row: Dictionary in line:
		var cl := str(_unit(str(row.char_id)).class_id)
		if cl in pref:
			score += (0.17 if int(row.star) >= 2 else 0.09) * (1.0 if cl == pref[0] else 0.56)
	return score


func _level_node(d: Dictionary, a: Dictionary, reserve: float) -> void:
	var next := shop.get_exp_to_next()
	if next <= 0:
		return
	var extra := maxi(0, next - shop.exp)
	var buys := ceili(float(extra) / shop.get_exp_purchase_amount())
	var owned := shop.board.size() + shop.bench.size()
	# A basic operator buys an extra slot when it already has a unit to fill it.
	var ready := owned > shop.level or (owned == shop.level and bool(d.prioritize_level))
	var cushion := maxf(3.0, shop.level * 0.50)
	var remaining := shop.gold - buys * shop.get_exp_price()
	if not ready or remaining < cushion + 0.45 * reserve:
		return
	if float(a.level_priority) < 0.9 and remaining < reserve + 3.0:
		return
	for i in buys:
		if not bool(shop.buy_exp().ok):
			break
		_report.exp_purchases += 1


func _unit(id: String) -> Dictionary:
	if not _units.has(id):
		_units[id] = shop.get_unit_config(id)
	return _units[id]


func _quality(id: String, star: int) -> float:
	var key := "%s:%d" % [id, star]
	if not _qualities.has(key):
		var s := ENGINE.scaled_stats(_unit(id), star)
		_qualities[key] = sqrt((float(s.max_hp) + float(s.shield)) * float(s.atk) / (1.0 - float(s.reduction)) / (1.0 - float(s.dodge))) / 340.0
	return float(_qualities[key])


func _counts(line: Array) -> Dictionary:
	var counts := {}
	for u: Dictionary in line:
		var q := _unit(str(u.char_id))
		for key: String in [str(q.class_id), str(q.faction_id)]:
			counts[key] = int(counts.get(key, 0)) + 1
	return counts


func _breakpoint(id: String, n: int) -> bool:
	_top_tier(id, n)
	for tier: Dictionary in _tiers[id]:
		if int(tier.count) == n:
			return true
	return false


func _front(id: String) -> bool:
	return id == "defender" or id == "warrior"


func _select_line() -> Array[Dictionary]:
	if bool(_difficulties[difficulty_id].strategic_economy):
		return _market_line(_owned(), shop.level)
	var pool: Array[Dictionary] = []
	pool.append_array(shop.board)
	pool.append_array(shop.bench)
	# Stable tiebreaker independent of shop swap, sorting and JSON dictionary order.
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.instance_id) < int(b.instance_id))
	var line: Array[Dictionary] = []
	var has_front := false
	var easy := difficulty_id == "casual"
	var pref: Array = _archetypes[archetype_id].preferred_classes
	while not pool.is_empty() and line.size() < shop.level:
		var counts := _counts(line)
		var best := -INF
		var which := 0
		for i in pool.size():
			var id := str(pool[i].char_id)
			var cfg := _unit(id)
			var cl := str(cfg.class_id)
			var score := _quality(id, int(pool[i].star)) + (0.14 if cl in pref else 0.0)
			for key: String in [cl, str(cfg.faction_id)]:
				var n := int(counts.get(key, 0))
				score += (0.04 if easy else 0.12) * mini(2, n)
				if _breakpoint(key, n + 1):
					score += 0.10 if easy else 0.49
			if not line.is_empty() and not has_front and _front(cl):
				score += 0.42
			if score > best:
				best = score
				which = i
		var picked := pool[which]
		line.append(picked)
		pool.remove_at(which)
		has_front = has_front or _front(str(_unit(str(picked.char_id)).class_id))
	return line


func _buy_score(id: String, counts: Dictionary) -> float:
	var q := _unit(id)
	var cl := str(q.class_id)
	var ones := 0
	for roster in [shop.board, shop.bench]:
		for u: Dictionary in roster:
			if str(u.char_id) == id and int(u.star) == 1:
				ones += 1
	var pref: Array = _archetypes[archetype_id].preferred_classes
	var easy := difficulty_id == "casual"
	var score := 4.7 if ones >= 2 else ((0.45 if easy else 1.35) if ones == 1 else 0.0)
	if not easy and pref.has(cl):
		score += maxi(0, 3 - pref.find(cl)) * 0.32
	score += (_quality(id, 1) - 0.72) * 1.15
	for key: String in [cl, str(q.faction_id)]:
		var n := int(counts.get(key, 0))
		score += (0.4 if easy else 1.0) * (0.13 * mini(n, 2) + (0.9 if _breakpoint(key, n + 1) else 0.0))
	if int(q.cost) >= 4 and archetype_id == "fast_eight":
		score += 0.3
	return score


func _best_offer(line: Array[Dictionary], reserve: float) -> Dictionary:
	var counts := _counts(line)
	var need := line.size() < shop.level
	var best := -INF
	var result := {}
	for i in shop.offers.size():
		var offer := shop.offers[i]
		if offer.is_empty():
			continue
		var id := str(offer.char_id)
		var price := int(offer.cost)
		if shop.gold < price:
			continue
		var merge := int(shop.preview_purchase_merge(id).result_star) > 1
		var score := _buy_score(id, counts)
		if not need and not merge:
			var threshold := 0.9 if shop.gold >= reserve + price + 2.0 else 1.65
			if difficulty_id == "casual":
				threshold = 1.0
				if shop.board.size() + shop.bench.size() >= shop.level + 2:
					continue
			if score < threshold or (shop.gold - price < reserve and score < 2.45):
				continue
		var sale := -1
		if not merge and shop.bench.size() >= shop.get_bench_capacity():
			sale = _weak_sale(id, score, counts)
			if sale < 0:
				continue
		score += (0.7 if need and price <= 2 else 0.0) - price * 0.0001
		if score > best:
			best = score
			result = {"slot": i, "sale": sale}
	return result


func _weak_sale(incoming: String, score: float, counts: Dictionary) -> int:
	var worst := INF
	var index := -1
	for i in shop.bench.size():
		var u := shop.bench[i]
		var id := str(u.char_id)
		if int(u.star) != 1 or id == incoming or not _liquid_single(id):
			continue
		var v := _buy_score(id, counts)
		if score < v + 1.3:
			continue
		var keep := _quality(id, 1) + 0.28 * v
		if keep < worst:
			worst = keep
			index = i
	return index


func _liquid_single(id: String) -> bool:
	var pref: Array = _archetypes[archetype_id].preferred_classes
	if not pref.is_empty() and str(_unit(id).class_id) == str(pref[0]):
		return false
	# Protect an actual pair or an already accumulated upgraded copy.
	return int(shop.preview_purchase_merge(id).owned_copies) == 1


func _sell_for_interest(line: Array[Dictionary]) -> void:
	if shop.gold >= 50:
		return
	var counts := _counts(line)
	var pick := -1
	var worst := INF
	for i in shop.bench.size():
		var u := shop.bench[i]
		var id := str(u.char_id)
		if int(u.star) > 1 or not _liquid_single(id):
			continue
		if floori(shop.gold / 10.0) >= floori((shop.gold + shop.get_sell_refund(u)) / 10.0):
			continue
		var score := _buy_score(id, counts)
		if score < worst:
			pick = i
			worst = score
	if pick >= 0 and bool(shop.sell_bench_unit(pick).ok):
		_report.sales += 1


func _combat_value(id: String, star: int) -> float:
	var key := "%s:%d" % [id, star]
	if not _combat_values.has(key):
		_combat_values[key] = _combat_with(id, star, {})
	return float(_combat_values[key])


func _combat_with(id: String, star: int, bonus: Dictionary) -> float:
	var cfg := _unit(id)
	var stats := ENGINE.scaled_stats(cfg, star)
	var hp := float(stats.max_hp) * (1.0 + float(bonus.get("max_hp_add", 0.0)))
	var shield := minf(hp * ENGINE.SHIELD_CAP, stats.shield + float(bonus.get("opening_shield", 0.0)))
	var reduction := clampf(stats.reduction + float(bonus.get("damage_reduction_add", 0.0)), -0.30, 0.70)
	var dodge := minf(ENGINE.DODGE_CAP, stats.dodge + float(bonus.get("dodge_add", 0.0)))
	var attack := (float(stats.atk) + float(bonus.get("attack_flat", 0.0))) * (1.0 + float(bonus.get("damage_add", 0.0)))
	var opening := int(stats.cd)
	var cycle := int(stats.loop_cd)
	if bonus.has("skill_cd_reduction"):
		opening = maxi(int(bonus.skill_cd_min), opening - int(bonus.skill_cd_reduction))
		cycle = maxi(int(bonus.skill_cd_min), cycle - int(bonus.skill_cd_reduction))
	if bonus.has("initial_cd_reduction"):
		opening = maxi(int(bonus.get("initial_cd_min", 1)), opening - int(bonus.initial_cd_reduction))
	var kind := str(cfg.skill_archetype)
	var weight := _skill_weight(id, kind)
	var sustain := kind in ["team_shield", "group_heal", "guard_taunt"]
	var skill := weight * (1.0 + (5.0 - float(opening)) * 0.09 + (5.0 - float(cycle)) * 0.12)
	skill *= float(stats.ap) + float(bonus.get("ap_add", 0.0))
	skill *= (1.0 + float(bonus.get("healing_and_shield_add", 0.0))) if sustain else (
		1.0 + float(bonus.get("skill_and_dot_damage_add", 0.0)) + float(bonus.get("skill_damage_add", 0.0)))
	var distance := float(stats.range) + float(bonus.get("range_add", 0.0))
	var reach := 0.062 * (distance - 1.0) + 0.032 * (float(stats.move) - 1.0)
	# Estimated sustained threat and effective durability, in comparable unit values.
	return sqrt((hp + shield) * attack / ((1.0 - reduction) * (1.0 - dodge))) / 340.0 * (1.0 + reach + skill)


func _skill_weight(id: String, kind: String) -> float:
	if _skill_values.has(id):
		return float(_skill_values[id])
	var skill := shop.get_unit_skill(id)
	var p: Dictionary = skill.get("parameters", {})
	var duration := float(p.get("duration", 1))
	var hits := float(p.get("hit", 1.0)) * float(p.get("hits", 1))
	var damage := maxf(0.0, hits - 1.0) * 0.09 + float(p.get("dot", 0.0)) * duration * 0.08
	var target_count := clampf(float(p.get("targets", 1)), 1.0, 4.0)
	var team := (float(p.get("heal", 0.0)) + float(p.get("shield", 0.0))) * (0.35 + 0.17 * target_count)
	var control := 0.09 * float(p.get("freeze", 0.0)) + 0.09 * int(p.get("cd_reset", false))
	control += 0.08 * int(p.has("blink")) + 0.05 * float(p.get("range_bonus", 0))
	control += 0.38 * float(p.get("reduction_subtract", 0.0)) + 0.24 * float(p.get("vulnerability", 0.0))
	var weight := maxf(0.15, float(SKILL_VALUE.get(kind, 0.28)) + clampf(damage + team + control - 0.16, -0.13, 0.33))
	_skill_values[id] = weight
	return weight


func _tier_bonus(counts: Dictionary) -> Dictionary:
	var bonuses := {}
	for id: String in counts:
		var selected := _top_tier(id, int(counts[id]))
		for key: String in selected:
			var value := float(selected[key])
			if key.ends_with("_min") or key.ends_with("_cap"):
				bonuses[key] = maxf(value, float(bonuses.get(key, 0.0)))
			else:
				bonuses[key] = value + float(bonuses.get(key, 0.0))
	return bonuses


func _top_tier(id: String, count: int) -> Dictionary:
	if not _tiers.has(id):
		_tiers[id] = shop.get_synergy_config(id).get("tiers", [])
	var bonus := {}
	for tier: Dictionary in _tiers[id]:
		if int(tier.count) > count:
			break
		bonus = tier.combat
	return bonus


func _tier_value(id: String, count: int) -> float:
	if count < 3:
		return 0.0
	var key := "%s:%d" % [id, count]
	if not _tier_values.has(key):
		var bonus := _top_tier(id, count)
		var value := 0.0
		for stat: String in bonus:
			value += float(bonus[stat]) * float(TIER_VALUE.get(stat, 0.0))
		_tier_values[key] = value
	return float(_tier_values[key])


func _line_value(line: Array) -> float:
	var bonus := _tier_bonus(_counts(line))
	var score := 0.0
	var front := 0
	var back := 0
	for row: Dictionary in line:
		var id := str(row.char_id)
		score += _combat_with(id, int(row.star), bonus) if not bonus.is_empty() else _combat_value(id, int(row.star))
		var role := str(_unit(id).class_id)
		front += int(_front(role))
		back += int(role in ENGINE.BACKLINE)
	var weight := float(_difficulties[difficulty_id].skill_combo_weight)
	var interactions := _kit_combos(line) * weight if weight > 0.0 else 0.0
	return score + _coverage(line.size(), front, back) + float(bonus.get("enemy_damage_reduction_subtract", 0.0)) * line.size() + interactions


func _kit_combos(line: Array) -> float:
	var debuffers := 0
	var detonators := 0
	var amplifiers := 0
	var hitters := 0.0
	var protectors := 0
	var backliners := 0
	for row: Dictionary in line:
		var id := str(row.char_id)
		var traits := _kit_traits(id)
		debuffers += int(traits.dot)
		detonators += int(traits.detonation)
		amplifiers += int(traits.amplifier)
		protectors += int(traits.protector)
		backliners += int(traits.backline)
		if bool(traits.carry):
			hitters += 1.0 + float(int(row.star) - 1) * 0.65
	return (0.21 * mini(2, detonators) * mini(2, debuffers)
		+ 0.20 * mini(2, amplifiers) * minf(3.0, hitters)
		+ 0.12 * mini(2, protectors) * mini(3, backliners))


func _kit_traits(id: String) -> Dictionary:
	if not _kit_tags.has(id):
		var p: Dictionary = shop.get_unit_skill(id).get("parameters", {})
		var cfg := _unit(id)
		var role := str(cfg.class_id)
		var kind := str(cfg.skill_archetype)
		_kit_tags[id] = {
			"dot": p.has("dot") or p.has("on_hit_dot"), "detonation": p.get("detonate", false),
			"amplifier": p.has("cd_reset") or p.has("cd_reduce") or p.has("next_hit")
				or p.has("crit_chance") or p.has("damage_add") or p.has("vulnerability"),
			"protector": p.has("share_fraction") or p.has("heal") or p.has("shield"),
			"backline": role in ENGINE.BACKLINE and role != "support",
			"carry": kind in ["burst_execute", "aoe_blast", "line_cleave", "summon_turret"],
		}
	return _kit_tags[id]


static func _coverage(size: int, fronts: int, backs: int) -> float:
	if size < 2:
		return 0.0
	var frontline := (0.62 if fronts > 0 else 0.0) + (0.25 if fronts > 1 and size >= 5 else 0.0)
	var backline := (0.40 if backs > 0 else 0.0) + (0.28 if backs >= 2 and size >= 4 else 0.0)
	return frontline + backline - 0.19 * maxi(0, fronts - maxi(2, size / 2))


func _strategic_line(pool: Array[Dictionary], limit: int, strategy := "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var remaining := pool.duplicate()
	var counts := {}
	var front := 0
	var back := 0
	var pref: Array = _archetypes[_strategy_id if strategy.is_empty() else strategy].preferred_classes
	var size := mini(limit, remaining.size())
	while result.size() < size:
		var best := -INF
		var index := 0
		for i in remaining.size():
			var row: Dictionary = remaining[i]
			var id := str(row.char_id)
			var cfg := _unit(id)
			var cls := str(cfg.class_id)
			var score := _combat_value(id, int(row.star))
			score += (0.10 if cls == pref[0] else 0.05) if cls in pref else 0.0
			for tag: String in [cls, str(cfg.faction_id)]:
				var count := int(counts.get(tag, 0))
				score += size * (_tier_value(tag, count + 1) - _tier_value(tag, count))
				score += 0.07 * mini(2, count) if count < 2 else 0.0
			score += _coverage(size, front + int(_front(cls)), back + int(cls in ENGINE.BACKLINE)) - _coverage(size, front, back)
			if score > best:
				best = score
				index = i
		var pick: Dictionary = remaining.pop_at(index)
		var data := _unit(str(pick.char_id))
		front += int(_front(str(data.class_id)))
		back += int(str(data.class_id) in ENGINE.BACKLINE)
		for tag: String in [str(data.class_id), str(data.faction_id)]:
			counts[tag] = int(counts.get(tag, 0)) + 1
		result.append(pick)
	return result


func _market_line(pool: Array[Dictionary], limit: int) -> Array[Dictionary]:
	var line := _strategic_line(pool, limit)
	if not bool(_difficulties[difficulty_id].refine_market) or shop.day < 3 or pool.size() <= limit or pool.size() > limit + 3:
		return line
	return _rank_lines(pool, limit, 1, 3)[0].line


# The search uses marginals of the highest active tier. The shortlist is
# rescored with actual combined bonuses and capped effective stats.
class LineSearch:
	var units: Array[Dictionary] = []
	var strength: Array[float] = []
	var roles: Array[int] = []
	var factions: Array[int] = []
	var front: Array[bool] = []
	var back: Array[bool] = []
	var counts := PackedInt32Array()
	var bonuses: Array[PackedFloat64Array] = []
	var size := 0
	var width := 1
	var current: Array[int] = []
	var best: Array[Dictionary] = []

	func visit(i: int, total: float, nf: int, nb: int) -> void:
		var pending := size - current.size()
		if pending == 0:
			var final := total + AutochessAiOpponent._coverage(size, nf, nb)
			if best.size() == width and final <= float(best.back().score) + 0.000001:
				return
			var index := best.size()
			while index > 0 and final > float(best[index - 1].score) + 0.000001:
				index -= 1
			best.insert(index, {"score": final, "indices": current.duplicate()})
			if best.size() > width:
				best.pop_back()
			return
		for j in range(i, units.size() - pending + 1):
			var r := roles[j]
			var f := factions[j]
			counts[r] += 1
			counts[f] += 1
			current.append(j)
			visit(j + 1, total + strength[j] + bonuses[r][counts[r]] + bonuses[f][counts[f]], nf + int(front[j]), nb + int(back[j]))
			current.pop_back()
			counts[r] -= 1
			counts[f] -= 1


func _final_lines(limit: int) -> Array[Dictionary]:
	return _rank_lines(_owned(), shop.level, limit, 4 if limit == 1 else 9)


func _rank_lines(pool: Array[Dictionary], population: int, limit: int, width: int) -> Array[Dictionary]:
	var solver := LineSearch.new()
	solver.units = pool
	solver.size = mini(population, pool.size())
	solver.width = width
	var result: Array[Dictionary] = []
	if solver.size == 0:
		return result
	var tags := {}
	for row: Dictionary in solver.units:
		var id := str(row.char_id)
		var cfg := _unit(id)
		var cls := str(cfg.class_id)
		var fac := str(cfg.faction_id)
		for tag: String in [cls, fac]:
			if tags.has(tag):
				continue
			tags[tag] = tags.size()
			var table := PackedFloat64Array()
			table.resize(solver.size + 1)
			for n in range(1, solver.size + 1):
				table[n] = float(solver.size) * (_tier_value(tag, n) - _tier_value(tag, n - 1))
			solver.bonuses.append(table)
		solver.roles.append(int(tags[cls]))
		solver.factions.append(int(tags[fac]))
		solver.front.append(_front(cls))
		solver.back.append(cls in ENGINE.BACKLINE)
		solver.strength.append(_combat_value(id, int(row.star)))
	solver.counts.resize(tags.size())
	solver.visit(0, 0.0, 0, 0)
	var known := {}
	for candidate: Dictionary in solver.best:
		var line: Array[Dictionary] = []
		var signature: Array[String] = []
		for i: int in candidate.indices:
			var row: Dictionary = solver.units[i]
			line.append(row)
			signature.append("%s:%d" % [row.char_id, row.star])
		signature.sort()
		var key := "|".join(signature)
		if known.has(key):
			continue
		known[key] = true
		line.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _combat_value(str(a.char_id), int(a.star)) > _combat_value(str(b.char_id), int(b.star)))
		result.append({"line": line, "value": _line_value(line) + _plan_fit(line, _strategy_id) * 0.18})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.value) > float(b.value))
	result.resize(mini(result.size(), limit))
	return result


func _roster_index(rows: Array, id: int) -> int:
	for i in rows.size():
		if int(rows[i].instance_id) == id:
			return i
	return -1


func _deploy(line: Array[Dictionary]) -> void:
	var wanted := {}
	for u: Dictionary in line:
		wanted[int(u.instance_id)] = true
	for u: Dictionary in line:
		var id := int(u.instance_id)
		var incoming := _roster_index(shop.bench, id)
		if incoming < 0:
			continue
		var dest := Vector2i(-1, -1)
		for b: Dictionary in shop.board:
			if not wanted.has(int(b.instance_id)):
				dest = Vector2i(int(b.x), int(b.y))
				break
		if dest.x < 0:
			for x in 10:
				if shop.get_board_unit(x, 2).is_empty():
					dest = Vector2i(x, 2)
					break
		if dest.x >= 0:
			shop.deploy_from_bench(incoming, dest.x, dest.y)


func _position(line: Array[Dictionary]) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var lanes := {}
	for u: Dictionary in line:
		var cl := str(_unit(str(u.char_id)).class_id)
		var y := 8
		if _front(cl):
			y = 5
		elif cl == "striker":
			y = 6
		elif cl == "caster" or cl == "support":
			y = 7
		var order: Array = FLANK if cl == "striker" else CENTRE
		var n := int(lanes.get(y, 0))
		var x := int(order[n])
		lanes[y] = n + 1
		var i := _roster_index(shop.board, int(u.instance_id))
		if i < 0:
			continue
		var src := shop.board[i]
		# The independent shop only accepts its home half. Reflect it to the enemy half.
		shop.move_board_unit(int(src.x), int(src.y), x, 9 - y)
		rows.append({"char_id": str(u.char_id), "star": int(u.star), "x": x, "y": y, "instance_id": -1 - rows.size()})
	return rows


func _sync_positions(line: Array, wave: Array[Dictionary]) -> void:
	for i in line.size():
		var index := _roster_index(shop.board, int(line[i].instance_id))
		if index < 0:
			continue
		var row := shop.board[index]
		shop.move_board_unit(int(row.x), int(row.y), int(wave[i].x), 9 - int(wave[i].y))


func record_player_opening(day: int, rows: Array) -> bool:
	if shop == null or day < 1 or day != decided_day:
		return false
	# A replay of the same battle keeps its original scouting snapshot.
	if _intel_day == day:
		return true
	var normalized := _validated_opening(rows, shop)
	if not normalized.ok:
		return false
	_intel_day = day
	_player_opening.assign(normalized.rows)
	return true


func get_scout_snapshot() -> Dictionary:
	return {"day": _intel_day, "rows": _player_opening.duplicate(true)}


static func _whole_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value))


static func _validated_opening(rows: Variant, catalog_shop: SHOP) -> Dictionary:
	if rows is not Array or rows.size() > 9:
		return {"ok": false}
	var cells := {}
	var ids := {}
	var opening: Array[Dictionary] = []
	for row: Variant in rows:
		if row is not Dictionary or row.get("char_id") is not String and row.get("char_id") is not StringName:
			return {"ok": false}
		var id := str(row.char_id)
		var star: Variant = row.get("star", row.get("stars", 0))
		if (catalog_shop.get_unit_config(id).is_empty() or not _whole_number(star)
				or not _whole_number(row.get("x")) or not _whole_number(row.get("y"))
				or not _whole_number(row.get("instance_id"))):
			return {"ok": false}
		var cell := Vector2i(int(row.x), int(row.y))
		var uid := int(row.instance_id)
		if (int(star) < 1 or int(star) > 3 or cell.x < 0 or cell.x >= 10 or cell.y < 0 or cell.y >= 5
				or uid <= 0 or ids.has(uid) or cells.has(cell)):
			return {"ok": false}
		ids[uid] = true
		cells[cell] = true
		opening.append({"char_id": id, "star": int(star), "x": cell.x, "y": cell.y, "instance_id": uid})
	return {"ok": true, "rows": opening}


func record_battle_result(day: int, player_won: bool, enemy_knockouts: int) -> void:
	if shop == null or day != decided_day or day != shop.day or enemy_knockouts < 0 or enemy_knockouts > 9:
		return
	if not shop.get_battle_outcome(day).is_empty():
		return
	shop.record_battle_outcome(day, not player_won, enemy_knockouts, ENGINE.bounty_for(enemy_knockouts))


func snapshot() -> Dictionary:
	if shop == null:
		return {}
	# Preserve full 64-bit RNG state in JSON even when the reader uses doubles for numbers.
	return {"schema": 2, "strategy_id": _strategy_id, "scouting": get_scout_snapshot(), "run_seed": str(_seed), "rng_seed": str(_rng.seed), "rng_state": str(_rng.state),
		"difficulty_id": difficulty_id, "archetype_id": archetype_id, "decided_day": decided_day,
		"locked_wave": _wave.duplicate(true), "report": _report.duplicate(true),
		"shop": {"day": shop.day, "level": shop.level, "exp": shop.exp, "gold": shop.gold,
			"free_refreshes": shop.free_refreshes, "pool_counts": shop.pool_counts.duplicate(true),
			"offers": shop.offers.duplicate(true), "bench": shop.bench.duplicate(true), "board": shop.board.duplicate(true),
			"win_streak": shop.win_streak, "loss_streak": shop.loss_streak, "next_id": shop._next_instance_id,
			"outcomes": shop._battle_outcomes.duplicate(true), "rng_seed": str(shop._rng.seed), "rng_state": str(shop._rng.state)}}


func restore_snapshot(data: Dictionary) -> bool:
	var version := int(data.get("schema", 0))
	if version not in [1, 2] or not _difficulties.has(str(data.get("difficulty_id", ""))) or not _archetypes.has(str(data.get("archetype_id", ""))):
		return false
	if data.get("shop") is not Dictionary or data.get("locked_wave") is not Array or data.get("report", {}) is not Dictionary:
		return false
	var s: Dictionary = data.shop
	var day := int(s.get("day", 0))
	var lv := int(s.get("level", 0))
	var lock := int(data.get("decided_day", -1))
	if day < 1 or lv < 3 or lv > 9 or (lock != day and not (lock == 0 and day == 1)):
		return false
	for k: String in ["pool_counts", "outcomes"]:
		if s.get(k) is not Dictionary:
			return false
	for k: String in ["offers", "board", "bench"]:
		if s.get(k) is not Array:
			return false
	for k: String in ["gold", "exp", "free_refreshes", "win_streak", "loss_streak", "next_id"]:
		if int(s.get(k, -1)) < 0:
			return false
	for k: String in ["rng_seed", "rng_state"]:
		if not str(s.get(k, "")).is_valid_int() or not str(data.get(k, "")).is_valid_int():
			return false
	if not str(data.get("run_seed", "")).is_valid_int() or s.offers.size() != 5 or s.board.size() > lv or s.bench.size() > 8:
		return false
	var restored := SHOP.new()
	if not bool(restored.start_new_run(1).ok):
		return false
	if s.pool_counts.size() != restored.pool_counts.size():
		return false
	for key in restored.pool_counts:
		if not s.pool_counts.has(key) or int(s.pool_counts[key]) < 0:
			return false
		restored.pool_counts[key] = int(s.pool_counts[key])
	var strategy := str(data.get("strategy_id", data.archetype_id if version == 1 else ""))
	var scout: Variant = data.get("scouting", {"day": 0, "rows": []} if version == 1 else null)
	if not _archetypes.has(strategy) or scout is not Dictionary or not _whole_number(scout.get("day")):
		return false
	var scout_day := int(scout.day)
	var opening := _validated_opening(scout.get("rows"), restored)
	if not opening.ok or scout_day < 0 or scout_day > lock or (scout_day == 0 and not opening.rows.is_empty()):
		return false
	var seen := {}
	var cells := {}
	for entry: Variant in s.offers:
		if entry is not Dictionary:
			return false
		if not entry.is_empty():
			var unit_id := str(entry.get("char_id", ""))
			var unit := restored.get_unit_config(unit_id)
			if unit.is_empty() or int(entry.get("cost", 0)) != int(unit.cost):
				return false
	for place: String in ["board", "bench"]:
		for entry: Variant in s[place]:
			if entry is not Dictionary:
				return false
			var uid := int(entry.get("instance_id", 0))
			if uid <= 0 or seen.has(uid) or not restored.pool_counts.has(str(entry.get("char_id", ""))) or int(entry.get("star", 0)) not in [1, 2, 3]:
				return false
			seen[uid] = true
			if place == "board":
				var c := Vector2i(int(entry.get("x", -1)), int(entry.get("y", -1)))
				if c.x < 0 or c.x > 9 or c.y < 0 or c.y >= 5 or cells.has(c):
					return false
				cells[c] = true
	var wave: Array[Dictionary] = []
	var enemy_cells := {}
	for entry: Variant in data.locked_wave:
		if entry is not Dictionary:
			return false
		var c := Vector2i(int(entry.get("x", -1)), int(entry.get("y", -1)))
		if c.x < 0 or c.x > 9 or c.y < 5 or c.y > 8 or enemy_cells.has(c):
			return false
		if int(entry.get("instance_id", 0)) != -1 - wave.size() or not restored.pool_counts.has(str(entry.get("char_id", ""))) or int(entry.get("star", 0)) not in [1, 2, 3]:
			return false
		enemy_cells[c] = true
		wave.append({"char_id": str(entry.char_id), "star": int(entry.star), "instance_id": int(entry.instance_id), "x": c.x, "y": c.y})
	if wave.size() != s.board.size() or (lock == 0 and not wave.is_empty()):
		return false
	restored.day = day
	restored.level = lv
	restored.exp = int(s.exp)
	restored.gold = int(s.gold)
	restored.free_refreshes = int(s.free_refreshes)
	restored.win_streak = int(s.win_streak)
	restored.loss_streak = int(s.loss_streak)
	restored._next_instance_id = int(s.next_id)
	restored.offers.clear()
	for entry: Dictionary in s.offers:
		if entry.is_empty():
			restored.offers.append({})
		else:
			restored.offers.append({"char_id": str(entry.char_id), "cost": int(entry.cost)})
	for place: String in ["board", "bench"]:
		for entry: Dictionary in s[place]:
			var unit := {"char_id": StringName(entry.char_id), "star": int(entry.star), "stars": int(entry.star), "instance_id": int(entry.instance_id)}
			if place == "board":
				unit["x"] = int(entry.x)
				unit["y"] = int(entry.y)
				restored.board.append(unit)
			else:
				restored.bench.append(unit)
	for key in s.outcomes:
		if s.outcomes[key] is not Dictionary:
			return false
		var outcome: Dictionary = s.outcomes[key].duplicate(true)
		for field: String in ["day", "enemies_defeated", "bounty_gold", "win_streak", "loss_streak", "streak_gold", "faction_gold", "faction_free_refreshes"]:
			if outcome.has(field):
				outcome[field] = int(outcome[field])
		restored._battle_outcomes[int(key)] = outcome
	restored._rng.seed = int(str(s.rng_seed))
	restored._rng.state = int(str(s.rng_state))
	shop = restored
	_seed = int(str(data.run_seed))
	_rng.seed = int(str(data.rng_seed))
	_rng.state = int(str(data.rng_state))
	difficulty_id = str(data.difficulty_id)
	archetype_id = str(data.archetype_id)
	_strategy_id = strategy
	_intel_day = scout_day
	_player_opening.assign(opening.rows)
	_odds = shop._rules.get("odds_by_level", {})
	_tactics = TACTICS.new(shop._catalog)
	_combat_values.clear()
	_tier_values.clear()
	_skill_values.clear()
	_kit_tags.clear()
	_wave = wave
	decided_day = lock
	_report = data.get("report", {}).duplicate(true)
	_units.clear()
	_qualities.clear()
	_tiers.clear()
	return true
