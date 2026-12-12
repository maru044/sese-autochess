class_name AutochessAiOpponent
extends RefCounted

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const PRESET_PATH := "res://data/autochess/ai_opponent_presets.json"
const MAX_ACTIONS := 64
const CENTRE := [4, 5, 3, 6, 2, 7, 1, 8, 0, 9]
const FLANK := [1, 8, 0, 9, 2, 7, 3, 6, 4, 5]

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
	shop = SHOP.new()
	# Do not let the shop's -1 randomization sentinel make a single split seed nondeterministic.
	var shop_seed := run_seed ^ 0x21A7C3
	var result := shop.start_new_run(0x7AC319 if shop_seed == -1 else shop_seed)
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
	return get_locked_wave_for_day(day)


func _decide_current() -> void:
	var d: Dictionary = _difficulties[difficulty_id]
	var a: Dictionary = _archetypes[archetype_id]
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
	line = _final_line()
	_deploy(line)
	_wave = _position(line)
	decided_day = day
	_report.merge({"gold_after": shop.gold, "level_after": shop.level, "pop": _wave.size(), "steps": steps})


func _level_node(d: Dictionary, a: Dictionary, reserve: float) -> void:
	var next := shop.get_exp_to_next()
	if next <= 0:
		return
	var extra := maxi(0, next - shop.exp)
	var buys := ceili(float(extra) / shop.get_exp_purchase_amount())
	var owned := shop.board.size() + shop.bench.size()
	var ready := owned >= shop.level or (shop.day == 1 and (bool(d.prioritize_level) or float(a.level_priority) > 1.1))
	var cushion := maxf(4.0, shop.level) if shop.day == 1 else (1.5 if owned > shop.level else 2.8)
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
	if not _tiers.has(id):
		var thresholds: Array[int] = []
		for t: Dictionary in shop.get_synergy_config(id).get("tiers", []):
			thresholds.append(int(t.count))
		_tiers[id] = thresholds
	return _tiers[id].has(n)


func _front(id: String) -> bool:
	return id == "defender" or id == "warrior"


func _select_line() -> Array[Dictionary]:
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
	var score := 4.7 if ones >= 2 else (1.35 if ones == 1 else 0.0)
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
				if shop.board.size() + shop.bench.size() >= shop.level + 3:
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

# Purchases use a greedy estimate. Once per locked day, search all legal subsets,
# scoring roster quality, both kinds of active tiers, partial synergies and role coverage.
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
	var current: Array[int] = []
	var best: Array[int] = []
	var high := -INF

	func visit(i: int, total: float, nf: int, nb: int) -> void:
		var pending := size - current.size()
		if pending == 0:
			var final := total
			if size > 1:
				final += (0.42 if nf > 0 else 0.0) + (0.32 if nb > 0 else 0.0)
			if final > high + 0.000001:
				high = final
				best = current.duplicate()
			return
		# Only enter branches with enough remaining candidates to finish.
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


func _final_line() -> Array[Dictionary]:
	var solver := LineSearch.new()
	solver.units.append_array(shop.board)
	solver.units.append_array(shop.bench)
	var result: Array[Dictionary] = []
	solver.size = mini(shop.level, solver.units.size())
	if solver.size == 0:
		return result
	if solver.units.size() == solver.size:
		return _select_line()
	solver.units.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.instance_id) < int(b.instance_id))
	var tags := {}
	var easy := difficulty_id == "casual"
	var pref: Array = _archetypes[archetype_id].preferred_classes
	for u: Dictionary in solver.units:
		var id := str(u.char_id)
		var cfg := _unit(id)
		var cl := str(cfg.class_id)
		var fac := str(cfg.faction_id)
		for tag: String in [cl, fac]:
			if tags.has(tag):
				continue
			tags[tag] = tags.size()
			var table := PackedFloat64Array()
			table.resize(solver.size + 1)
			for n in range(1, solver.size + 1):
				table[n] = (0.04 if easy else 0.12) * mini(2, n - 1)
				if _breakpoint(tag, n):
					table[n] += 0.10 if easy else 0.49
			solver.bonuses.append(table)
		solver.roles.append(int(tags[cl]))
		solver.factions.append(int(tags[fac]))
		solver.front.append(_front(cl))
		solver.back.append(cl in ["sniper", "caster", "support"])
		solver.strength.append(_quality(id, int(u.star)) + (0.14 if cl in pref else 0.0))
	solver.counts.resize(tags.size())
	solver.visit(0, 0.0, 0, 0)
	for i in solver.best:
		result.append(solver.units[i])
	# Put the highest-quality chosen piece in the central seat of its lane.
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var qa := _quality(str(a.char_id), int(a.star))
		var qb := _quality(str(b.char_id), int(b.star))
		return int(a.instance_id) < int(b.instance_id) if is_equal_approx(qa, qb) else qa > qb)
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
	return {"schema": 1, "run_seed": str(_seed), "rng_seed": str(_rng.seed), "rng_state": str(_rng.state),
		"difficulty_id": difficulty_id, "archetype_id": archetype_id, "decided_day": decided_day,
		"locked_wave": _wave.duplicate(true), "report": _report.duplicate(true),
		"shop": {"day": shop.day, "level": shop.level, "exp": shop.exp, "gold": shop.gold,
			"free_refreshes": shop.free_refreshes, "pool_counts": shop.pool_counts.duplicate(true),
			"offers": shop.offers.duplicate(true), "bench": shop.bench.duplicate(true), "board": shop.board.duplicate(true),
			"win_streak": shop.win_streak, "loss_streak": shop.loss_streak, "next_id": shop._next_instance_id,
			"outcomes": shop._battle_outcomes.duplicate(true), "rng_seed": str(shop._rng.seed), "rng_state": str(shop._rng.state)}}


func restore_snapshot(data: Dictionary) -> bool:
	if int(data.get("schema", 0)) != 1 or not _difficulties.has(str(data.get("difficulty_id", ""))) or not _archetypes.has(str(data.get("archetype_id", ""))):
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
	_wave = wave
	decided_day = lock
	_report = data.get("report", {}).duplicate(true)
	_units.clear()
	_qualities.clear()
	_tiers.clear()
	return true
