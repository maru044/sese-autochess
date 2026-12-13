class_name AutochessBattleStats
extends RefCounted

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const COUNTERS := {
	"damage_basic": 0.0, "damage_skill": 0.0, "damage_dot": 0.0, "damage_extra": 0.0,
	"damage_total": 0.0, "overkill": 0.0, "kills": 0, "skill_casts": 0,
	"taken_hp": 0.0, "taken_shield": 0.0, "taken_total": 0.0,
	"mitigated": 0.0, "avoided": 0.0, "dodge_count": 0, "decoy_count": 0,
	"heal_effective": 0.0, "overheal": 0.0, "shield_effective": 0.0, "overshield": 0.0, "sustain_total": 0.0,
	"cd_reduced": 0, "cd_resets": 0, "damage_shared": 0.0, "cleanses": 0, "knockbacks": 0,
	"buffs_applied": 0, "debuffs_applied": 0, "turret_shots": 0, "turret_damage": 0.0, "utility_score": 0.0,
}
const DAMAGE_BUCKET := {&"basic": "damage_basic", &"skill": "damage_skill", &"dot": "damage_dot", &"detonate": "damage_dot"}
const FRIENDLY_EFFECTS := [&"tempo", &"shield_tempo", &"hot", &"share", &"retaliate", &"heal_ready", &"next_hit"]
const HOSTILE_EFFECTS := [&"debuff", &"dot", &"taunt"]
const BURST_FRACTION := 0.30
const SUSTAIN_FRACTION := 0.22

var support := preload("res://scripts/autochess/autochess_battle_support.gd").new()
var latest_tick := 0
var _units: Dictionary[int, Dictionary] = {}
var _starting_hp: Dictionary = {}
var _seen: Dictionary = {}
var _turret_streaks: Dictionary = {}
var _highlights: Array[Dictionary] = []


func reset(initial_units: Array, catalog: CATALOG = null) -> void:
	latest_tick = 0
	_units.clear()
	_starting_hp.clear()
	_seen.clear()
	_turret_streaks.clear()
	_highlights.clear()
	for unit: Dictionary in initial_units:
		var id := int(unit.get("id", unit.get("instance_id", 0)))
		if id == 0 or _units.has(id):
			continue
		var char_id := String(unit.get("char_id", str(id)))
		var config := {} if catalog == null else catalog.get_unit(char_id)
		var row := COUNTERS.duplicate()
		row.merge({
			"id": id, "char_id": char_id, "side": StringName(unit.get("side", &"")),
			"display_name": String(config.get("display_name", unit.get("display_name", char_id))),
			"star": int(unit.get("star", 1)), "skill_name": String(unit.get("skill_name", "")),
		})
		_units[id] = row
		if not _starting_hp.has(row.side):
			_starting_hp[row.side] = {"hp": 0.0, "count": 0}
		var total: Dictionary = _starting_hp[row.side]
		total.hp += float(unit.get("max_hp", unit.get("hp", 0.0)))
		total.count += 1
	support.reset(_units)


func ingest_tick(script: Dictionary) -> bool:
	var tick := int(script.get("tick", -1))
	if tick < 0 or _seen.has(tick):
		return false
	_seen[tick] = true
	support.ingest(script)
	latest_tick = maxi(latest_tick, tick)

	# Each combatant has at most one action per tick. Persistent skill packets also
	# resolve here and are grouped with the same owner's skill payoff for the tick.
	var impacts := {}
	for action: Dictionary in script.get("actions", []):
		var id := int(action.unit_id)
		if action.kind == &"skill" and _units.has(id):
			_units[id].skill_casts += 1
			_impact(impacts, id).skill_name = String(action.get("skill_name", _units[id].skill_name))
	for hit: Dictionary in script.get("damages", []):
		_record_hit(hit, impacts)
	for event_key: String in ["heals", "shields"]:
		for grant: Dictionary in script.get(event_key, []):
			_record_grant(grant, event_key == "heals", impacts)
	for event: Dictionary in script.get("buffs", []):
		_record_utility(event, impacts)
	for summon: Dictionary in script.get("summons", []):
		var id := int(summon.get("source_id", 0))
		if summon.kind == &"fire" and _units.has(id):
			_units[id].turret_shots += 1
			_impact(impacts, id).turret_shots += 1
	for death: Dictionary in script.get("deaths", []):
		var id := int(death.get("killer_id", 0))
		if _units.has(id) and _units[id].side != death.get("side", _units.get(int(death.unit_id), {}).get("side")):
			_units[id].kills += 1
			var payoff := _impact(impacts, id)
			payoff.kills += 1
			payoff.executed += int(payoff.execute_targets.has(int(death.unit_id)))
	for unit in _units.values():
		_update_totals(unit)
	for id: int in impacts:
		_detect_highlights(tick, _units[id], impacts[id])
	return true


func _impact(impacts: Dictionary, id: int) -> Dictionary:
	if not impacts.has(id):
		impacts[id] = {
			"skill_name": _units[id].skill_name, "burst": 0.0, "hit_targets": {}, "execute_targets": {},
			"sustain": 0.0, "shared": 0.0, "cd_targets": {}, "cd_resets": 0,
			"kills": 0, "executed": 0, "cleanses": 0, "knockbacks": 0, "turret_shots": 0, "turret_damage": 0.0,
		}
	return impacts[id]


func _record_hit(hit: Dictionary, impacts: Dictionary) -> void:
	var kind := StringName(hit.get("kind", &"skill" if hit.get("skill", false) else &"basic"))
	# HP spent by a skill is a resource cost and is excluded from both combat sides.
	if kind == &"hp_cost":
		return
	var hp := maxf(0.0, float(hit.get("amount", 0.0)) - float(hit.get("overkill", 0.0)))
	var absorbed := float(hit.get("absorbed", 0.0))
	var target_id := int(hit.target_id)
	var defender: Dictionary = _units.get(target_id, {})
	if not defender.is_empty():
		defender.taken_hp += hp
		defender.taken_shield += absorbed
		defender.mitigated += float(hit.get("mitigated", 0.0))
		defender.avoided += float(hit.get("avoided", 0.0))
		defender.dodge_count += int(hit.get("dodged", false))
		defender.decoy_count += int(hit.get("decoy", false))
	var id := int(hit.source_id)
	if not _units.has(id):
		return
	var unit := _units[id]
	var effective := hp + absorbed
	unit[DAMAGE_BUCKET.get(kind, "damage_extra")] += effective
	unit.overkill += float(hit.get("overkill", 0.0))
	if effective <= 0.0:
		return
	match kind:
		&"skill", &"detonate":
			var payoff := _impact(impacts, id)
			payoff.burst += effective
			payoff.hit_targets[target_id] = true
		&"execute":
			_impact(impacts, id).execute_targets[target_id] = true
		&"turret":
			unit.turret_damage += effective
			_impact(impacts, id).turret_damage += effective


func _record_grant(grant: Dictionary, healing: bool, impacts: Dictionary) -> void:
	var id := int(grant.source_id)
	if not _units.has(id):
		return
	var unit := _units[id]
	var amount := float(grant.amount)
	if healing:
		unit.heal_effective += amount
		unit.overheal += float(grant.get("overheal", 0.0))
	else:
		unit.shield_effective += amount
		unit.overshield += float(grant.get("overshield", 0.0))
	_impact(impacts, id).sustain += amount


func _record_utility(event: Dictionary, impacts: Dictionary) -> void:
	var kind := StringName(event.kind)
	# The share event's target is the protector that actually takes the packet.
	var id := int(event.get("target_id", 0) if kind == &"damage_share" else event.get("source_id", 0))
	if not _units.has(id):
		return
	var unit := _units[id]
	if kind in FRIENDLY_EFFECTS:
		unit.buffs_applied += 1
	elif kind in HOSTILE_EFFECTS:
		unit.debuffs_applied += 1
	match kind:
		&"cd", &"cd_reset":
			var payoff := _impact(impacts, id)
			if kind == &"cd_reset" or event.get("reset", false):
				unit.cd_resets += 1
				payoff.cd_resets += 1
			else:
				unit.cd_reduced += 1
			payoff.cd_targets[int(event.target_id)] = true
		&"damage_share":
			var amount := float(event.get("amount", 0.0))
			unit.damage_shared += amount
			_impact(impacts, id).shared += amount
		&"cleanse":
			unit.cleanses += 1
			_impact(impacts, id).cleanses += 1
		&"knockback":
			unit.knockbacks += 1
			_impact(impacts, id).knockbacks += 1


func _detect_highlights(tick: int, unit: Dictionary, payoff: Dictionary) -> void:
	var opposing := &"enemy" if unit.side == &"player" else &"player"
	var foe_hp := _average_hp(opposing)
	var ally_hp := _average_hp(unit.side)
	var hits: int = payoff.hit_targets.size()
	if hits >= 3 or (foe_hp > 0.0 and payoff.burst >= foe_hp * BURST_FRACTION):
		_highlight(tick, unit, payoff, &"burst", payoff.burst, hits)
	if payoff.executed > 0:
		_highlight(tick, unit, payoff, &"execute", payoff.executed)
	if payoff.kills >= 2:
		_highlight(tick, unit, payoff, &"multi_kill", payoff.kills)
	if payoff.cd_resets > 0:
		_highlight(tick, unit, payoff, &"cd_reset", payoff.cd_resets)
	if ally_hp > 0.0 and payoff.sustain >= ally_hp * SUSTAIN_FRACTION:
		_highlight(tick, unit, payoff, &"sustain", payoff.sustain)
	if ally_hp > 0.0 and payoff.shared >= ally_hp * SUSTAIN_FRACTION:
		_highlight(tick, unit, payoff, &"damage_share", payoff.shared)
	if payoff.cd_targets.size() >= 2:
		_highlight(tick, unit, payoff, &"group_cd", payoff.cd_targets.size())
	if payoff.cleanses > 0:
		_highlight(tick, unit, payoff, &"cleanse", payoff.cleanses)
	if payoff.knockbacks > 0:
		_highlight(tick, unit, payoff, &"knockback", payoff.knockbacks)
	if payoff.turret_shots > 0 or payoff.turret_damage > 0.0:
		var streak: Vector2 = _turret_streaks.get(unit.id, Vector2.ZERO)
		streak += Vector2(payoff.turret_damage, payoff.turret_shots)
		if streak.y >= 3 or (foe_hp > 0.0 and streak.x >= foe_hp * BURST_FRACTION):
			_highlight(tick, unit, payoff, &"turret", streak.x, int(streak.y))
			streak = Vector2.ZERO
		_turret_streaks[unit.id] = streak


func _average_hp(side: StringName) -> float:
	var total: Dictionary = _starting_hp.get(side, {})
	return 0.0 if total.is_empty() else float(total.hp) / int(total.count)


func _highlight(tick: int, unit: Dictionary, payoff: Dictionary, kind: StringName, amount: float, targets := 0) -> void:
	_highlights.append({
		"tick": tick, "order": _highlights.size(), "source_id": unit.id, "side": unit.side, "kind": kind,
		"display_name": unit.display_name, "skill_name": payoff.skill_name, "amount": amount, "targets": targets,
	})


static func utility_breakdown(unit: Dictionary) -> Array[float]:
	# Utility points cover managed cooldowns, protection, disruption, statuses, and turret activity.
	return [
		18.0 * unit.cd_reduced + 35.0 * unit.cd_resets,
		0.35 * unit.damage_shared + 10.0 * (unit.dodge_count + unit.decoy_count),
		24.0 * unit.cleanses + 14.0 * unit.knockbacks,
		8.0 * (unit.buffs_applied + unit.debuffs_applied),
		6.0 * unit.turret_shots,
	]


static func _update_totals(unit: Dictionary) -> void:
	unit.damage_total = unit.damage_basic + unit.damage_skill + unit.damage_dot + unit.damage_extra
	unit.taken_total = unit.taken_hp + unit.taken_shield
	unit.sustain_total = unit.heal_effective + unit.shield_effective
	unit.utility_score = 0.0
	for points in utility_breakdown(unit):
		unit.utility_score += points


static func metric_value(unit: Dictionary, metric: StringName) -> float:
	match metric:
		&"damage": return unit.damage_total
		&"taken": return unit.taken_total + unit.mitigated + unit.avoided
		&"sustain": return unit.sustain_total
		&"utility": return unit.utility_score
	return 0.0


func get_unit_summary(id: int) -> Dictionary:
	return _units.get(id, {}).duplicate()


func get_side_totals(side: StringName) -> Dictionary:
	var totals := COUNTERS.duplicate()
	for unit in _units.values():
		if unit.side != side:
			continue
		for key in COUNTERS:
			totals[key] += unit[key]
	_update_totals(totals)
	return totals


func get_ranked(side: StringName, metric: StringName) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for unit in _units.values():
		if unit.side == side:
			rows.append(unit.duplicate())
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var x := metric_value(a, metric)
		var y := metric_value(b, metric)
		return a.id < b.id if x == y else x > y)
	return rows


func get_mvp(side: StringName) -> Dictionary:
	var best: Dictionary = {}
	var top := -INF
	for unit in get_ranked(side, &"damage"):
		var points: float = unit.damage_total + unit.sustain_total + unit.mitigated + unit.avoided + unit.utility_score
		if points > top:
			best = unit
			top = points
	return best


func get_highlights() -> Array[Dictionary]:
	var events := _highlights.duplicate(true)
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.order < b.order if a.tick == b.tick else a.tick < b.tick)
	return events
