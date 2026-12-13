extends RefCounted

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")

class Synergy:
	var title: String
	var tiers: Array
	var mask: int
	var low: int
	var high: int
	var current_rank: int


var _unit_labels := PackedStringArray()
var _unit_stars := PackedInt32Array()
var _traits: Array[Synergy] = []
var _bit_counts := PackedByteArray()
var _board_mask := 0
var _best_by_result: Dictionary = {}


func recommend(shop: SHOP, current: Dictionary) -> Array[Dictionary]:
	_unit_labels.clear()
	_unit_stars.clear()
	_traits.clear()
	_best_by_result.clear()
	var available := shop.board + shop.bench
	var population := mini(shop.level, available.size())
	if population < 3 or shop.bench.is_empty():
		return []

	var trait_masks: Dictionary = {}
	for i in available.size():
		var row: Dictionary = available[i]
		var unit := shop.get_unit_config(str(row.char_id))
		var star := int(row.star)
		_unit_labels.append("%s %s" % [unit.display_name, "★".repeat(star)])
		_unit_stars.append(star)
		for id in [unit.class_id, unit.faction_id]:
			trait_masks[id] = int(trait_masks.get(id, 0)) | (1 << i)
	_board_mask = (1 << shop.board.size()) - 1
	_build_bit_counts(available.size())
	var active: Dictionary = current.classes.duplicate()
	active.merge(current.factions)
	for id in Array(CATALOG.CLASS_IDS) + Array(CATALOG.FACTION_IDS):
		var mask := int(trait_masks.get(id, 0))
		var config := shop.get_synergy_config(id)
		var low := int(config.tiers[0].count)
		if _bit_counts[mask] < low:
			continue
		var synergy := Synergy.new()
		synergy.title = config.name
		synergy.tiers = config.tiers
		synergy.mask = mask
		synergy.low = low
		synergy.high = int(config.tiers[1].count)
		var current_threshold: int = active.get(id, {}).get("count", 0)
		synergy.current_rank = _rank(current_threshold, synergy.low, synergy.high)
		_traits.append(synergy)
	if _traits.is_empty():
		return []

	_search(0, population, 0, 0)
	var results: Array[Dictionary] = []
	for signature in _best_by_result:
		var candidate: Dictionary = _best_by_result[signature]
		var plan := _describe(candidate, signature)
		if not plan.is_empty():
			var ids: Array[int] = []
			for i in available.size():
				if int(candidate.mask) & (1 << i):
					ids.append(int(available[i].instance_id))
			plan.ids = ids
			plan.snapshot = shop.lineup_snapshot()
			results.append(plan)
	results.sort_custom(_prefer)
	return results


func _build_bit_counts(size: int) -> void:
	var needed := 1 << size
	var previous := _bit_counts.size()
	if needed <= previous:
		return
	_bit_counts.resize(needed)
	for mask in range(maxi(1, previous), needed):
		_bit_counts[mask] = _bit_counts[mask >> 1] + (mask & 1)


func _search(start: int, remaining: int, mask: int, stars: int) -> void:
	if remaining == 0:
		_consider(mask, stars)
		return
	for i in range(start, _unit_stars.size() - remaining + 1):
		_search(i + 1, remaining - 1, mask | (1 << i), stars + _unit_stars[i])


func _rank(count: int, low: int, high: int) -> int:
	if count >= high:
		return 2
	return 1 if count >= low else 0


func _consider(mask: int, stars: int) -> void:
	var signature := 0
	for i in _traits.size():
		var synergy := _traits[i]
		var count := _bit_counts[mask & synergy.mask]
		var rank := 2 if count >= synergy.high else int(count >= synergy.low)
		signature |= rank << (2 * i)
	var changes := _bit_counts[mask & ~_board_mask]
	var previous: Dictionary = _best_by_result.get(signature, {})
	if not previous.is_empty():
		if changes > int(previous.changes) or (changes == int(previous.changes) and stars <= int(previous.stars)):
			return
	_best_by_result[signature] = {"mask": mask, "changes": changes, "stars": stars}


func _describe(candidate: Dictionary, signature: int) -> Dictionary:
	var gained := PackedStringArray()
	var improvements: Array[Dictionary] = []
	var lost := PackedStringArray()
	var gain_steps := 0
	var loss_steps := 0
	for i in _traits.size():
		var synergy := _traits[i]
		var rank := (signature >> (2 * i)) & 3
		if rank > synergy.current_rank:
			var threshold: int = synergy.high if rank == 2 else synergy.low
			var action := "升至" if synergy.current_rank > 0 else "激活"
			gained.append("%s %s %d 人档" % [synergy.title, action, threshold])
			improvements.append({"name": synergy.title, "before": _bit_counts[synergy.mask & _board_mask],
				"after": _bit_counts[synergy.mask & int(candidate.mask)], "tier": synergy.tiers[rank-1], "action": action})
			gain_steps += rank - synergy.current_rank
		elif rank < synergy.current_rank:
			lost.append("%s %s" % [synergy.title, "降至 %d 人档" % synergy.low if rank == 1 else "失效"])
			loss_steps += synergy.current_rank - rank
	if gain_steps == 0:
		return {}

	var incoming := PackedStringArray()
	var outgoing := PackedStringArray()
	var mask: int = candidate.mask
	for i in _unit_labels.size():
		var bit := 1 << i
		if (mask & bit) != 0 and (_board_mask & bit) == 0:
			incoming.append(_unit_labels[i])
		elif (mask & bit) == 0 and (_board_mask & bit) != 0:
			outgoing.append(_unit_labels[i])
	candidate.merge({
		"signature": signature, "gained": gained, "lost": lost, "improvements": improvements,
		"gains": gain_steps, "losses": loss_steps,
		"incoming": incoming, "outgoing": outgoing,
	})
	return candidate


func _prefer(left: Dictionary, right: Dictionary) -> bool:
	if left.losses != right.losses:
		return left.losses < right.losses
	if left.gains != right.gains:
		return left.gains > right.gains
	if left.changes != right.changes:
		return left.changes < right.changes
	if left.stars != right.stars:
		return left.stars > right.stars
	return left.signature < right.signature
