class_name AutochessShopSystem
extends RefCounted

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const BOARD_SIZE := 10
const DEPLOY_ROWS := 5

signal state_changed
signal board_changed
signal tutorial_seen(id: String)
var tutorial_flags: Dictionary = {}
var token_store := preload("res://scripts/autochess/autochess_token_store.gd").new()

signal transaction_finished(operation: StringName, result: Dictionary)

var day := 0
var level := 0
var exp := 0
var gold := 0
var free_refreshes := 0
var pool_counts: Dictionary = {}
# An empty dictionary marks a sold or unfilled stand.
var offers: Array[Dictionary] = []
var bench: Array[Dictionary] = []
var board: Array[Dictionary] = []
var battle_roster_locked := false
var win_streak := 0
var loss_streak := 0

var _catalog: CATALOG
var _rules: Dictionary = {}
var _cost_ids: Array[Array] = []
var _rng := RandomNumberGenerator.new()
var _next_instance_id := 1
var _battle_outcomes: Dictionary = {}


func _init(catalog: CATALOG = null) -> void:
	_catalog = catalog if catalog != null else CATALOG.new()


func mark_tutorial_seen(id: String) -> bool:
	if id.strip_edges().is_empty() or has_tutorial_seen(id):
		return false
	tutorial_flags[id] = true
	tutorial_seen.emit(id)
	return true


func has_tutorial_seen(id: String) -> bool:
	return tutorial_flags.get(id, false) == true


func start_new_run(seed := -1) -> Dictionary:
	if not _catalog.loaded and not _catalog.load_data():
		return _finish(&"start_new_run", false, &"invalid_catalog", {"detail": _catalog.last_error})
	_rules = _catalog.get_economy_rules()
	if seed == -1:
		_rng.randomize()
	else:
		_rng.seed = seed
	day = int(_rules.starting_day)
	level = int(_rules.starting_level)
	exp = 0
	gold = int(_rules.starting_gold)
	free_refreshes = int(_rules.daily_free_refreshes)
	pool_counts.clear()
	bench.clear()
	board.clear()
	_cost_ids.clear()
	_next_instance_id = 1
	battle_roster_locked = false
	win_streak = 0
	loss_streak = 0
	_battle_outcomes.clear()
	tutorial_flags.clear()
	for cost in range(1, 6):
		var ids: Array[String] = []
		for unit in _catalog.get_units_by_cost(cost):
			var char_id: String = unit.char_id
			ids.append(char_id)
			pool_counts[char_id] = int(_rules.pool_copies_by_cost[cost - 1])
		_cost_ids.append(ids)
	_draw_offers()
	token_store.restore_snapshot({})
	return _finish(&"start_new_run", true, &"", {}, true)


func refresh_shop(free := false) -> Dictionary:
	if not _has_run():
		return _finish(&"refresh_shop", false, &"no_run")
	var use_token := not free and free_refreshes > 0
	var price := 0 if free or use_token else int(_rules.refresh_cost)
	if gold < price:
		return _finish(&"refresh_shop", false, &"not_enough_gold")
	if not _has_drawable_stock():
		return _finish(&"refresh_shop", false, &"out_of_stock")
	if use_token:
		free_refreshes -= 1
	gold -= price
	_return_offers_to_pool()
	_draw_offers()
	return _finish(&"refresh_shop", true, &"", {"gold_paid": price, "used_free_refresh": use_token})


func advance_to_next_day() -> Dictionary:
	if not _has_run():
		return _finish(&"advance_to_next_day", false, &"no_run")
	var interest: Dictionary = _rules.interest
	@warning_ignore("integer_division")
	var brackets := gold / int(interest.gold_step)
	var interest_gold := mini(int(interest.cap), brackets * int(interest.gold_per_step))
	var outcome := get_battle_outcome(day)
	var streak_gold := int(outcome.get("streak_gold", 0))
	var base_gold := int(_rules.base_daily_gold)
	var income := base_gold + interest_gold + streak_gold
	gold += income
	_add_exp(int(_rules.daily_exp))
	day += 1
	free_refreshes = int(_rules.daily_free_refreshes) + int(outcome.get("faction_free_refreshes", 0))
	if _rules.daily_auto_refresh:
		_return_offers_to_pool()
		_draw_offers()
	return _finish(&"advance_to_next_day", true, &"", {
		"day": day, "income": income, "base_gold": base_gold, "interest": interest_gold,
		"streak_gold": streak_gold, "win_streak": int(outcome.get("win_streak", 0)),
		"loss_streak": int(outcome.get("loss_streak", 0)),
	})


func record_battle_outcome(day_index: int, won: bool, enemies_defeated: int, bounty_gold: int, faction_rewards: Dictionary = {}) -> Dictionary:
	var operation := &"record_battle_outcome"
	if _battle_outcomes.has(day_index):
		var previous := get_battle_outcome(day_index)
		previous["applied"] = false
		return previous
	if not _has_run() or day_index != day:
		return _finish(operation, false, &"invalid_battle_day")
	var rules: Dictionary = _rules.bounty
	@warning_ignore("integer_division")
	var expected := mini(int(rules.cap), (enemies_defeated / int(rules.enemy_knockouts_per_reward)) * int(rules.gold_per_reward))
	if enemies_defeated < 0 or enemies_defeated > 9 or expected != bounty_gold:
		return _finish(operation, false, &"invalid_bounty")
	var faction_gold := int(faction_rewards.get("gold", 0))
	var faction_refreshes := int(faction_rewards.get("free_refreshes", 0))
	var faction_details: Variant = faction_rewards.get("details", [])
	if faction_gold < 0 or faction_refreshes < 0 or not faction_details is Array:
		return _finish(operation, false, &"invalid_faction_reward")
	var consecutive := _battle_outcomes.has(day_index - 1)
	win_streak = (win_streak if consecutive else 0) + 1 if won else 0
	loss_streak = (loss_streak if consecutive else 0) + 1 if not won else 0
	var streak := maxi(win_streak, loss_streak)
	var streak_gold := 0
	for tier in _rules.streak_gold:
		if streak >= int(tier.minimum_days):
			streak_gold = int(tier.gold)
	gold += bounty_gold + faction_gold
	var outcome := {
		"day": day_index, "won": won, "enemies_defeated": enemies_defeated,
		"bounty_gold": bounty_gold, "win_streak": win_streak, "loss_streak": loss_streak,
		"streak_gold": streak_gold, "applied": true, "faction_gold": faction_gold,
		"faction_free_refreshes": faction_refreshes, "faction_details": faction_details.duplicate(true),
	}
	# Commit before signaling so reentrant presentation calls cannot pay twice.
	_battle_outcomes[day_index] = outcome.merged({"ok": true, "reason": &""})
	return _finish(operation, true, &"", outcome)


func get_battle_outcome(day_index: int) -> Dictionary:
	var recorded: Dictionary = _battle_outcomes.get(day_index, {})
	return recorded.duplicate(true)


func buy_offer(slot_index: int) -> Dictionary:
	if battle_roster_locked:
		return _finish(&"buy_offer", false, &"battle_roster_locked")
	if not _has_run():
		return _finish(&"buy_offer", false, &"no_run")
	if slot_index < 0 or slot_index >= offers.size() or offers[slot_index].is_empty():
		return _finish(&"buy_offer", false, &"offer_unavailable")
	var offer := offers[slot_index]
	var cost := int(offer.cost)
	var char_id: String = offer.char_id
	if gold < cost:
		return _finish(&"buy_offer", false, &"not_enough_gold")
	var merge_size := int(_rules.merge.copies_per_star)
	if bench.size() >= get_bench_capacity():
		var matches := _merge_matches(char_id, 1, 0, merge_size - 1)
		if not _rules.merge.allow_full_bench or matches.size() < merge_size - 1:
			return _finish(&"buy_offer", false, &"bench_full")
	gold -= cost
	offers[slot_index] = {}
	var result := _place_and_merge(char_id, merge_size)
	return _finish(&"buy_offer", true, &"", {
		"slot_index": slot_index, "char_id": char_id, "cost": cost,
		"stars": result.unit.star, "instance_id": result.unit.instance_id,
	}, result.on_board)


func buy_exp() -> Dictionary:
	if not _has_run():
		return _finish(&"buy_exp", false, &"no_run")
	if level >= int(_rules.max_level):
		return _finish(&"buy_exp", false, &"max_level")
	var price := int(_rules.exp_purchase.gold)
	if gold < price:
		return _finish(&"buy_exp", false, &"not_enough_gold")
	gold -= price
	_add_exp(int(_rules.exp_purchase.exp))
	return _finish(&"buy_exp", true, &"", {"gold_paid": price, "exp_added": int(_rules.exp_purchase.exp)})


func _add_exp(amount: int) -> void:
	exp += amount
	while level < int(_rules.max_level) and exp >= get_exp_to_next():
		exp -= get_exp_to_next()
		level += 1
	if level == int(_rules.max_level):
		exp = 0


func sell_bench_unit(bench_index: int) -> Dictionary:
	if battle_roster_locked:
		return _finish(&"sell_bench_unit", false, &"battle_roster_locked")
	if not _has_run():
		return _finish(&"sell_bench_unit", false, &"no_run")
	if bench_index < 0 or bench_index >= bench.size():
		return _finish(&"sell_bench_unit", false, &"unit_unavailable")
	return _sell_unit(bench, bench_index, &"sell_bench_unit", false)


func deploy_from_bench(bench_index: int, x: int, y: int) -> Dictionary:
	if battle_roster_locked:
		return _finish(&"deploy_from_bench", false, &"battle_roster_locked")
	var operation := &"deploy_from_bench"
	if not _valid_deploy_cell(x, y):
		return _finish(operation, false, &"invalid_cell")
	if bench_index < 0 or bench_index >= bench.size():
		return _finish(operation, false, &"unit_unavailable")
	var index := _board_index(x, y)
	if index < 0 and board.size() >= level:
		return _finish(operation, false, &"board_full")
	var incoming := bench[bench_index]
	_set_coordinates(incoming, x, y)
	if index < 0:
		bench.remove_at(bench_index)
		board.append(incoming)
	else:
		var outgoing := board[index]
		_clear_coordinates(outgoing)
		bench[bench_index] = outgoing
		board[index] = incoming
	return _finish(operation, true, &"", {"instance_id": incoming.instance_id}, true)


# A mask only identifies pieces in the exact order in which it was computed.
# Include positions: a move can leave the roster IDs/level entirely unchanged.
func lineup_snapshot() -> Array:
	var snapshot := [level, board.size(), get_bench_capacity()]
	for piece in board + bench:
		snapshot.append([piece.instance_id, piece.char_id, piece.star, piece.get("x", -1), piece.get("y", -1)])
	return snapshot


func apply_lineup(plan: Dictionary) -> Dictionary:
	const OP := &"apply_lineup"
	if battle_roster_locked:
		return _finish(OP, false, &"battle_roster_locked")
	if plan.get("snapshot", []) != lineup_snapshot():
		return _finish(OP, false, &"stale_lineup")
	var wanted: Array = plan.get("ids", [])
	if wanted.size() != mini(level, board.size() + bench.size()) or wanted.size() < 3:
		return _finish(OP, false, &"invalid_lineup")
	var used := {}
	var ids := {}
	var next_board: Array[Dictionary] = []
	var next_bench: Array[Dictionary] = []
	var leaving: Array[Dictionary] = []
	for source in board + bench:
		var id := int(source.instance_id)
		if id < 1 or ids.has(id) or get_unit_config(source.char_id).is_empty():
			return _finish(OP, false, &"invalid_lineup")
		ids[id] = true
		if not source.has("x"):
			continue
		if not _valid_deploy_cell(source.x, source.y):
			return _finish(OP, false, &"invalid_cell")
		var piece: Dictionary = source.duplicate(true)
		if id in wanted:
			var pos := Vector2i(piece.x, piece.y)
			if used.has(pos):
				return _finish(OP, false, &"invalid_cell")
			used[pos] = true
			next_board.append(piece)
		else:
			_clear_coordinates(piece)
			leaving.append(piece)
	for source in bench:
		var piece: Dictionary = source.duplicate(true)
		if piece.instance_id not in wanted:
			next_bench.append(piece)
			continue
		var cell := _lineup_cell(get_unit_config(piece.char_id).class_id, used)
		if cell.x < 0:
			return _finish(OP, false, &"invalid_cell")
		used[cell] = true
		_set_coordinates(piece, cell.x, cell.y)
		next_board.append(piece)
		if not leaving.is_empty():
			next_bench.append(leaving.pop_front())
	next_bench.append_array(leaving)
	if next_board.size() != wanted.size() or next_bench.size() > get_bench_capacity() or next_board.size() + next_bench.size() != ids.size():
		return _finish(OP, false, &"invalid_lineup")
	# Single transaction: never buy, sell, merge or emit intermediate rosters.
	board.assign(next_board)
	bench.assign(next_bench)
	return _finish(OP, true, &"", {}, true)


func _lineup_cell(role: String, used: Dictionary) -> Vector2i:
	var preferred := 4
	match role:
		"striker": preferred = 3
		"caster", "support": preferred = 2
		"sniper": preferred = 1
	var columns := [1,8,0,9,2,7,3,6,4,5] if role == "striker" else [4,5,3,6,2,7,1,8,0,9]
	for distance in DEPLOY_ROWS:
		for y in DEPLOY_ROWS:
			if absi(y - preferred) == distance:
				for x in columns:
					var cell := Vector2i(x, y)
					if not used.has(cell):
						return cell
	return Vector2i(-1, -1)


func move_board_unit(from_x: int, from_y: int, to_x: int, to_y: int) -> Dictionary:
	if battle_roster_locked:
		return _finish(&"move_board_unit", false, &"battle_roster_locked")
	var operation := &"move_board_unit"
	if not _valid_deploy_cell(from_x, from_y) or not _valid_deploy_cell(to_x, to_y):
		return _finish(operation, false, &"invalid_cell")
	var from_index := _board_index(from_x, from_y)
	if from_index < 0:
		return _finish(operation, false, &"unit_unavailable")
	var moving := board[from_index]
	if from_x == to_x and from_y == to_y:
		return _finish(operation, true, &"", {"instance_id": moving.instance_id})
	var to_index := _board_index(to_x, to_y)
	if to_index >= 0:
		_set_coordinates(board[to_index], from_x, from_y)
	_set_coordinates(moving, to_x, to_y)
	return _finish(operation, true, &"", {"instance_id": moving.instance_id}, true)


func recall_to_bench(x: int, y: int) -> Dictionary:
	if battle_roster_locked:
		return _finish(&"recall_to_bench", false, &"battle_roster_locked")
	var operation := &"recall_to_bench"
	if not _valid_deploy_cell(x, y):
		return _finish(operation, false, &"invalid_cell")
	var index := _board_index(x, y)
	if index < 0:
		return _finish(operation, false, &"unit_unavailable")
	if bench.size() >= get_bench_capacity():
		return _finish(operation, false, &"bench_full")
	var unit := board[index]
	board.remove_at(index)
	_clear_coordinates(unit)
	bench.append(unit)
	return _finish(operation, true, &"", {"instance_id": unit.instance_id}, true)


func sell_board_unit(x: int, y: int) -> Dictionary:
	if battle_roster_locked:
		return _finish(&"sell_board_unit", false, &"battle_roster_locked")
	var operation := &"sell_board_unit"
	if not _valid_deploy_cell(x, y):
		return _finish(operation, false, &"invalid_cell")
	var index := _board_index(x, y)
	if index < 0:
		return _finish(operation, false, &"unit_unavailable")
	return _sell_unit(board, index, operation, true)


func get_board_unit(x: int, y: int) -> Dictionary:
	var index := _board_index(x, y)
	return board[index].duplicate() if index >= 0 else {}


func preview_purchase_merge(char_id: String) -> Dictionary:
	var copies_per_star := int(_rules.merge.copies_per_star)
	var max_stars := int(_rules.merge.max_stars)
	var counts := PackedInt32Array()
	counts.resize(max_stars + 1)
	var copies := 0
	for roster in [board, bench]:
		for unit in roster:
			if unit.char_id == char_id:
				var star := int(unit.star)
				counts[star] += 1
				copies += int(pow(copies_per_star, star - 1))
	var result_star := 1
	while result_star < max_stars and counts[result_star] >= copies_per_star - 1:
		result_star += 1
	return {
		"owned_copies": copies, "result_star": result_star, "copies_per_star": copies_per_star,
		"remaining_to_two": maxi(0, copies_per_star - counts[1]),
		"roster_delta": 1 - (result_star - 1) * (copies_per_star - 1),
	}


func get_unit_config(char_id: String) -> Dictionary:
	return _catalog.get_unit(char_id)


func get_unit_skill(char_id: String) -> Dictionary:
	return _catalog.get_skill(char_id)


func get_unit_motion(char_id: String) -> Dictionary:
	return _catalog.get_unit_motion(char_id)


func get_synergy_config(id: String) -> Dictionary:
	return _catalog.get_synergy(id)


func get_board_synergies() -> Dictionary:
	return compute_active_synergies(board)


func get_board_range_cells(x: int, y: int) -> Array[Vector2i]:
	return range_cells(x, y, get_board_unit_attack_range(x, y))


func get_board_unit_attack_range(x: int, y: int) -> int:
	var unit := get_board_unit(x, y)
	if unit.is_empty():
		return 0
	var stats := get_unit_config(String(unit.char_id))
	var sniper: Dictionary = get_board_synergies().classes.get("sniper", {})
	return int(stats.range) + int(sniper.get("combat", {}).get("range_add", 0))


static func range_cells(x: int, y: int, radius: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row in range(maxi(0, y - radius), mini(BOARD_SIZE, y + radius + 1)):
		for column in range(maxi(0, x - radius), mini(BOARD_SIZE, x + radius + 1)):
			if column != x or row != y:
				cells.append(Vector2i(column, row))
	return cells


func get_sell_refund(unit: Dictionary) -> int:
	if unit.is_empty():
		return 0
	var cost := int(_catalog.get_unit(String(unit.char_id)).cost)
	var stars := int(unit.star)
	var copies := int(_rules.sell.copies_by_star[stars - 1])
	var penalties: Array = _rules.sell.one_cost_penalty_by_star if cost == 1 else _rules.sell.other_cost_penalty_by_star
	return cost * copies - int(penalties[stars - 1])


func _sell_unit(units: Array[Dictionary], index: int, operation: StringName, on_board: bool) -> Dictionary:
	var unit := units[index]
	var char_id := String(unit.char_id)
	var copies := int(_rules.sell.copies_by_star[int(unit.star) - 1])
	var refund := get_sell_refund(unit)
	units.remove_at(index)
	gold += refund
	pool_counts[char_id] += copies
	return _finish(operation, true, &"", {
		"char_id": char_id, "gold_refunded": refund, "copies_returned": copies, "instance_id": unit.instance_id,
	}, on_board)


func _valid_deploy_cell(x: int, y: int) -> bool:
	return x >= 0 and x < BOARD_SIZE and y >= 0 and y < DEPLOY_ROWS


func _board_index(x: int, y: int) -> int:
	for i in board.size():
		if board[i].x == x and board[i].y == y:
			return i
	return -1


func _set_coordinates(unit: Dictionary, x: int, y: int) -> void:
	unit["x"] = x
	unit["y"] = y


func _clear_coordinates(unit: Dictionary) -> void:
	unit.erase("x")
	unit.erase("y")


func compute_active_synergies(unit_list: Array) -> Dictionary:
	var class_counts := {}
	var faction_counts := {}
	for unit in unit_list:
		var char_id := str(unit.get("char_id", "")) if unit is Dictionary else str(unit)
		var config := _catalog.get_unit(char_id)
		if config.is_empty():
			continue
		var role: String = config.class_id
		var faction: String = config.faction_id
		class_counts[role] = int(class_counts.get(role, 0)) + 1
		faction_counts[faction] = int(faction_counts.get(faction, 0)) + 1
	return {
		"classes": _active_tiers(class_counts), "factions": _active_tiers(faction_counts),
		"class_counts": class_counts, "faction_counts": faction_counts,
	}


func get_exp_to_next() -> int:
	if not _has_run() or level >= int(_rules.max_level):
		return 0
	return int(_rules.exp_to_next[level - int(_rules.starting_level)])


func get_exp_price() -> int:
	return int(_rules.get("exp_purchase", {}).get("gold", 0))


func get_exp_purchase_amount() -> int:
	return int(_rules.get("exp_purchase", {}).get("exp", 0))


func get_refresh_price() -> int:
	return int(_rules.get("refresh_cost", 0))


func get_bench_capacity() -> int:
	return int(_rules.get("bench_size", 0))


func _return_offers_to_pool() -> void:
	for offer in offers:
		if not offer.is_empty():
			pool_counts[offer.char_id] += 1


func _draw_offers() -> void:
	offers.clear()
	for slot_index in int(_rules.shop_size):
		var char_id := _draw_unit_id()
		if char_id.is_empty():
			offers.append({})
			continue
		pool_counts[char_id] -= 1
		var unit := _catalog.get_unit(char_id)
		offers.append({"char_id": char_id, "cost": int(unit.cost)})


func _draw_unit_id() -> String:
	var odds: Array = _rules.odds_by_level[str(level)]
	var available_weight := 0
	var remaining: Array[int] = [0, 0, 0, 0, 0]
	for tier in odds.size():
		if int(odds[tier]) == 0:
			continue
		for char_id in _cost_ids[tier]:
			remaining[tier] += int(pool_counts[char_id])
		if remaining[tier] > 0:
			available_weight += int(odds[tier])
	if available_weight == 0:
		return ""
	# Renormalize over stocked, unlocked tiers and weight names by remaining copies.
	var tier_roll := _rng.randi_range(1, available_weight)
	for tier in odds.size():
		if remaining[tier] <= 0:
			continue
		tier_roll -= int(odds[tier])
		if tier_roll > 0:
			continue
		var copy_roll := _rng.randi_range(1, remaining[tier])
		for char_id in _cost_ids[tier]:
			copy_roll -= int(pool_counts[char_id])
			if copy_roll <= 0:
				return char_id
	return ""


func _has_drawable_stock() -> bool:
	var odds: Array = _rules.odds_by_level[str(level)]
	for offer in offers:
		if not offer.is_empty() and int(odds[int(offer.cost) - 1]) > 0:
			return true
	for tier in odds.size():
		if int(odds[tier]) == 0:
			continue
		for char_id in _cost_ids[tier]:
			if int(pool_counts[char_id]) > 0:
				return true
	return false


func _place_and_merge(char_id: String, merge_size: int) -> Dictionary:
	# Keep the legacy stars field aligned with star for checkpoint 01 consumers.
	var unit := {"instance_id": _next_instance_id, "char_id": StringName(char_id), "star": 1, "stars": 1}
	_next_instance_id += 1
	var on_board := false
	var insert_at := bench.size()
	while int(unit.star) < int(_rules.merge.max_stars):
		var matches := _merge_matches(char_id, int(unit.star), int(unit.instance_id), merge_size - 1)
		if matches.size() < merge_size - 1:
			break
		var anchor: Dictionary = unit
		var upgrade: int = int(unit.star) + 1
		if not on_board and matches[0].has("x"):
			anchor = matches[0]
			on_board = true
		for material in matches:
			if material.has("x"):
				if material.instance_id != anchor.instance_id:
					board.erase(material)
			else:
				var index := bench.find(material)
				insert_at = mini(insert_at, index)
				bench.remove_at(index)
		unit = anchor
		unit["star"] = upgrade
		unit["stars"] = upgrade
	if not on_board:
		bench.insert(mini(insert_at, bench.size()), unit)
	return {"unit": unit, "on_board": on_board}


func _merge_matches(char_id: String, star: int, excluded_id: int, limit: int) -> Array[Dictionary]:
	var matches: Array[Dictionary] = []
	# Prefer an existing board anchor before consuming matching bench pieces.
	for units in [board, bench]:
		for unit in units:
			if unit.char_id == char_id and unit.star == star and unit.instance_id != excluded_id:
				matches.append(unit)
				if matches.size() == limit:
					return matches
	return matches


func _active_tiers(counts: Dictionary) -> Dictionary:
	var active := {}
	for id in counts:
		var synergy := _catalog.get_synergy(id)
		for tier in synergy.tiers:
			if int(tier.count) <= int(counts[id]):
				var activation: Dictionary = tier.duplicate(true)
				activation["unit_count"] = counts[id]
				active[id] = activation
	return active


func _has_run() -> bool:
	return day > 0


func _finish(operation: StringName, ok: bool, reason: StringName = &"", details: Dictionary = {}, changes_board := false) -> Dictionary:
	var result := {"ok": ok, "reason": reason}
	result.merge(details)
	if ok:
		if changes_board:
			board_changed.emit()
		state_changed.emit()
	transaction_finished.emit(operation, result.duplicate(true))
	return result
