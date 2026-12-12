extends RefCounted

const MAX_SHIELD_SHARE := 0.95
const IMMEDIATE_TEMPO := [
	"attack_add", "ap_add", "damage_add", "crit_chance", "crit_damage_add", "true_fraction", "on_hit_dot", "dot_duration",
]
const DEFERRED_TEMPO := ["move_add", "basic_hits", "basic_hit", "basic_splash", "basic_lifesteal", "next_hit"]
const DIRECTIONS := [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN,
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]

var turrets: Dictionary = {}
var _effects: Array[Dictionary] = []
var _pending: Array[Dictionary] = []
var _zones: Array[Dictionary] = []
var _shots: Array[Dictionary] = []
var _next_turret := 1000000000
var _tick := 0
var _rng: RandomNumberGenerator
var _next_effect := 1
var _detonated: Dictionary = {}
var _on_hit_used: Dictionary = {}


func reset(rng: RandomNumberGenerator) -> void:
	_rng = rng
	_tick = 0
	_detonated.clear()
	_on_hit_used.clear()
	_next_effect = 1
	turrets.clear()
	_effects.clear()
	_pending.clear()
	_zones.clear()
	_shots.clear()
	_next_turret = 1000000000


func get_turrets() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for turret in turrets.values():
		result.append({"id": turret.id, "cell": turret.cell, "side": turret.owner.side})
	return result


# Read-only handoff: snapshot only the authored status families. A future
# freeze is not an active effect yet. Cleanse, refresh and death are authoritative.
func readable_statuses(units: Array = []) -> Array[Dictionary]:
	var facts: Array[Dictionary] = []
	# Charge can be spent and rebuilt on the same beat. Increment-only meter
	# events cannot represent a reset or a full meter held through a freeze.
	for unit: Dictionary in units:
		if unit.alive and unit.char_id==&"furina":
			# Live audience meter, independent of an earlier cast's locked bonus.
			facts.append({"character":unit.char_id,"target_id":unit.id,"source_id":unit.id,
				"vfx_activity":unit.activity,"end_tick":_tick})
		if unit.alive and unit.char_id in [&"acheron",&"feixiao"]:
			facts.append({"character":unit.char_id,"target_id":unit.id,"source_id":unit.id,
				"vfx_meter":unit.skill_charge,"vfx_ready":ready(unit),"end_tick":_tick})
	for effect: Dictionary in _effects:
		if not effect.target.alive or effect.start > _tick or effect.end < _tick:
			continue
		var character := StringName(effect.source.char_id)
		# Borrowed shock is owned by the attacker, even when that attacker is
		# otherwise outside the readability roster. Preserve *all* providers.
		if effect.has("vfx_effect"):
			facts.append({"source_id":effect.source.id,"target_id":effect.target.id,
				"character":character,"end_tick":effect.end,"vfx_effect":effect.vfx_effect,
				"vfx_id":effect.id,"vfx_originator":effect.get("vfx_originator",[])})
			continue
		match character:
			&"faruzan":
				if not effect.values.has("ap_add") and not effect.values.has("reduction_subtract"):
					continue
				facts.append({"source_id":effect.source.id,"target_id":effect.target.id,"character":character,
					"end_tick":effect.end,"vfx_effect":&"wind_ap" if effect.values.has("ap_add") else &"wind_break"})
				continue
			&"furina":
				if not effect.values.has("damage_add"):
					continue
				facts.append({"source_id":effect.source.id,"target_id":effect.target.id,"character":character,
					"end_tick":effect.end,"vfx_effect":&"fanfare","vfx_bonus":effect.values.damage_add})
				continue
			&"yukong":
				if not effect.values.has("crit_chance") or not effect.values.has("attack_add"):
					continue
			&"yoimiya":
				if not effect.values.has("basic_hits"):
					continue
			&"rosaria":
				if not effect.values.has("crit_chance"):
					continue
			&"xianyun",&"bronya":
				# Attack is immediate; the crane's movement is a separate deferred effect.
				if not effect.values.has("attack_add") and not effect.values.has("move_add"):
					continue
				facts.append({"source_id":effect.source.id,"target_id":effect.target.id,"character":character,
					"end_tick":effect.end,"vfx_effect":&"haste" if effect.values.has("move_add") else &"attack"})
				continue
			&"noelle":
				if not effect.values.has("next_basic_heal"):
					continue
			&"miyabi":
				if not effect.values.has("frozen"):
					continue
			&"mona":
				if not effect.values.has("vulnerability"):
					continue
			&"nicole":
				if not effect.values.has("reduction_subtract"):
					continue
			&"silver_wolf":
				if not effect.values.has("reduction_subtract"):
					continue
			&"yanagi":
				if not effect.values.has("on_hit_dot"):
					continue
			&"stelle":
				if not effect.values.has("taunt") or taunt_target(effect.target)!=effect.source.id:
					continue
			&"caesar":
				if effect.event!=&"shield_tempo" or effect.target.shield<=0.0:
					continue
			&"huahuo":
				if not effect.values.has("crit_damage_add"):
					continue
			&"layla":
				if effect.target.shield<=0.0 or not effect.values.has("retaliate"):
					continue
			&"firefly":
				if not effect.values.has("basic_splash"):
					continue
			&"tingyun",&"shenhe":
				if not effect.values.has("next_hit"):
					continue
			&"ruan_mei":
				if not effect.values.has("true_fraction"):
					continue
			&"kokomi",&"barbara":
				if not effect.values.has("hot"):
					continue
			&"fu_xuan":
				if not effect.values.has("share") or not effect.source.alive:
					continue
				var link := sharing_for(effect.target)
				if link.is_empty() or link.target.id != effect.source.id:
					continue
			_:
				continue
		facts.append({"source_id":effect.source.id,"target_id":effect.target.id,
			"character":character,"end_tick":effect.end,"vfx_effect":effect.get("vfx_effect",&"")})
	for zone: Dictionary in _zones:
		if zone.source.char_id==&"eula":
			facts.append({"character":&"eula","source_id":zone.source.id,"target_id":zone.source.id,
				"vfx_id":zone.id,"cell":zone.cell,"end_tick":zone.first,"vfx_charge":zone.actions})
	return facts


func begin_tick(tick: int, script: Dictionary) -> void:
	_tick = tick
	_shots.clear()
	_detonated.clear()
	_on_hit_used.clear()
	_effects = _effects.filter(func(effect: Dictionary) -> bool: return effect.end >= tick and effect.target.alive)
	for turret_id in turrets.keys():
		if turrets[turret_id].end < tick:
			_remove_turret(turret_id, script)
	for change in _pending:
		var target: Dictionary = change.target
		if not target.alive:
			continue
		match change.kind:
			&"cd":
				var prior := int(target.cd) # After natural decay and any earlier provider.
				target.cd = 0 if change.get("reset", false) else maxi(0, int(target.cd) - int(change.reduction))
				if change.has("vfx_provider") and target.cd<prior:
					script.get_or_add("vfx_cooldowns",[]).append({"source_id":change.vfx_provider,
						"target_id":target.id,"before":prior,"after":target.cd,"reset":change.reset})
			&"follow_up":
				target.follow_up = change.hit
			&"status":
				_commit_effect(change.effect)
	_pending.clear()


func mod_value(unit: Dictionary, key: String) -> float:
	var amount := 0.0
	for effect in _effects:
		if effect.target.id == unit.id and effect.start <= _tick and (not effect.values.has("while_shield") or unit.shield > 0.0):
			amount += float(effect.values.get(key, 0.0))
	return amount


func attack(unit: Dictionary) -> float:
	return float(unit.atk) * (1.0 + mod_value(unit, "attack_add"))


func power(unit: Dictionary) -> float:
	return float(unit.ap) + mod_value(unit, "ap_add")


func taunt_target(unit: Dictionary) -> int:
	for effect in _effects:
		if effect.target.id == unit.id and effect.start <= _tick and effect.values.has("taunt") and effect.source.alive:
			return int(effect.source.id)
	return 0


func choose_target(source: Dictionary, initial: Dictionary, candidates: Array, reach: int, excluded: Dictionary = {}) -> Dictionary:
	var p: Dictionary = source.skill.get("parameters", {})
	var order := str(p.get("target_order_enemy", ""))
	if order.is_empty() and not p.get("dense", false) and not p.get("backline", false):
		return initial
	var chosen := initial
	var best := -INF
	for unit in candidates:
		if unit.side == source.side or excluded.has(unit.id) or _distance(unit.cell, source.cell) > reach:
			continue
		var score := 0.0
		if p.get("dense", false):
			for nearby in candidates:
				if nearby.side != source.side and _distance(nearby.cell, unit.cell) <= int(p.radius):
					score += 1.0
		elif order == "max_hp":
			score = unit.max_hp
		else:
			score = _distance(unit.cell, source.cell) + (20.0 if unit.class_id in ["sniper", "caster", "support"] else 0.0)
		if score > best:
			chosen = unit
			best = score
	return chosen


func ready(unit: Dictionary) -> bool:
	var p: Dictionary = unit.skill.get("parameters", {})
	return int(unit.skill_charge) >= int(p.get("charge_required", 0)) and (unit.cd == 0 or p.get("charge_triggers", false))


func reposition(source: Dictionary, target: Dictionary, units: Array, script: Dictionary, mode: String) -> void:
	var from: Vector2i = source.cell
	var center: Vector2i = target.cell
	var direction := (center - from).sign()
	var behind := mode in ["behind", "flank"]
	var preferred := center + (direction if behind else -direction)
	if mode == "retreat":
		preferred = from - direction
	var occupied := _occupied(units)
	var destination := from
	if _valid_cell(preferred) and not occupied.has(preferred):
		destination = preferred
	elif behind:
		for offset: Vector2i in DIRECTIONS:
			var cell := center + offset
			if offset.x * direction.x + offset.y * direction.y > 0 and _valid_cell(cell) and not occupied.has(cell):
				destination = cell
				break
	if destination == from and mode in ["adjacent", "flank"] and _distance(from, center) > 1:
		for offset: Vector2i in DIRECTIONS:
			var cell := center + offset
			if _valid_cell(cell) and not occupied.has(cell):
				destination = cell
				break
	if destination != from:
		source.cell = destination
		script.buffs.append({"kind": &"blink", "source_id": source.id, "target_id": source.id, "from": from, "cell": destination})


func prepare_cast(source: Dictionary, target: Dictionary, units: Array) -> Dictionary:
	var skill: Dictionary = source.skill
	var p: Dictionary = skill.parameters
	var allies := _allies(source, units)
	var enemies := _enemies(source, units)
	var tempo_targets := []
	var shield_targets := []
	match skill.archetype:
		"buff_tempo":
			tempo_targets = _tempo_targets(source, allies, p)
		"group_heal":
			if p.has("ally_classes"):
				tempo_targets = _tempo_targets(source, allies, p)
		"line_cleave":
			if (
				p.has("cd_reduction") or p.get("cd_reset", false)
				or IMMEDIATE_TEMPO.any(func(key: String) -> bool: return p.has(key))
			):
				tempo_targets = allies
		"burst_execute":
			tempo_targets = [source]
		"dot_debuff":
			if p.has("on_hit_dot") or p.has("ally_radius"):
				tempo_targets = _tempo_targets(source, allies, p)
		"team_shield":
			shield_targets = _shield_targets(source, allies, p)
	var offensive: bool = not p.has("delay_ticks") and not p.get("decoy", false) and _has_offensive_debuff(p)
	return {
		"source": source, "allies": allies, "enemies": enemies, "tempo_targets": tempo_targets,
		"shield_targets": shield_targets,
		"debuff_targets": _debuff_targets(source, target, enemies, skill.archetype, p) if offensive else [],
		"target_locked": offensive and p.get("center") != "self",
	}


func cleanse_before_cast(cast_plan: Dictionary, script: Dictionary) -> void:
	var source: Dictionary = cast_plan.source
	if source.skill.parameters.get("cleanse", false):
		for ally in cast_plan.allies:
			_cleanse(source, ally, script)


func commit_cast_statuses(cast_plan: Dictionary, script: Dictionary) -> void:
	var source: Dictionary = cast_plan.source
	var p: Dictionary = source.skill.parameters
	_tempo(source, cast_plan.tempo_targets, p, script, true)
	var duration := int(p.get("duration", 1))
	for ally in cast_plan.shield_targets:
		if ally.id != source.id and p.has("share"):
			_status(source, ally, {"share": p.share}, duration, script, &"share", true)
		if p.has("shield_attack"):
			_status(source, ally, {"attack_add": p.shield_attack, "while_shield": true}, 15, script, &"shield_tempo", true)
	for foe in cast_plan.debuff_targets:
		_apply_offensive_debuff(source, foe, p, script)


func commit_zone_statuses(units: Array, script: Dictionary) -> void:
	for zone in _zones:
		var p: Dictionary = zone.params
		if zone.first <= _tick and _has_offensive_debuff(p):
			var targets := _area_targets(zone.cell, int(p.get("radius", 1)), _enemies(zone.source, units), int(p.get("targets", 99)))
			for foe in targets:
				_apply_offensive_debuff(zone.source, foe, p, script)


func _has_offensive_debuff(p: Dictionary) -> bool:
	return p.has("reduction_subtract") or p.has("vulnerability")


func _debuff_targets(source: Dictionary, target: Dictionary, enemies: Array, archetype: String, p: Dictionary) -> Array:
	if archetype == "line_cleave":
		return enemies.filter(func(foe: Dictionary) -> bool:
			return foe.id == target.id or _in_cleave(source.cell, target.cell, foe.cell, p))
	if archetype == "aoe_blast" or (archetype in ["buff_tempo", "dot_debuff"] and p.has("radius")):
		var center: Vector2i = source.cell if p.get("center") == "self" else target.cell
		return _area_targets(center, int(p.get("radius", 1)), enemies, int(p.get("targets", 99)), target)
	return [target]


func _shield_targets(source: Dictionary, allies: Array, p: Dictionary) -> Array:
	var chosen := [source]
	var radius := int(p.get("radius", 1))
	var limit := int(p.get("targets", 99))
	for ally in allies:
		if chosen.size() >= limit:
			break
		if ally.id != source.id and _distance(source.cell, ally.cell) <= radius:
			chosen.append(ally)
	return chosen


func cast(cast_plan: Dictionary, target: Dictionary, units: Array, script: Dictionary, hits: Array, heals: Array, shields: Array) -> void:
	var source: Dictionary = cast_plan.source
	var skill: Dictionary = source.skill
	var p: Dictionary = skill.parameters
	var atk := attack(source)
	var ap := power(source)
	var raw := atk * float(p.get("hit", 0.0)) * (ap if p.get("ap", false) else 1.0)
	var duration := int(p.get("duration", 1))
	var allies: Array = cast_plan.allies
	var enemies: Array = cast_plan.enemies
	if p.has("charge_required"):
		source.skill_charge = 0
	if p.has("self_shield"):
		_grant(shields, source, source, source.max_hp * ap * p.self_shield)
	if p.has("delay_ticks"):
		_schedule_area(source, target.cell, raw, p, script)
		return
	_tempo(source, cast_plan.tempo_targets, p, script, false)
	match skill.archetype:
		"aoe_blast":
			var center: Vector2i = source.cell if p.get("center") == "self" else target.cell
			_area_cast(source, center, target, raw, p, enemies, script, hits)
			if int(p.get("repeat_ticks", 1)) > 1:
				_schedule_area(source, center, raw, p, script)
		"line_cleave":
			_cleave(source, target, allies, enemies, raw, p, script, hits)
		"group_heal":
			allies.sort_custom(_hp_before)
			for i in mini(allies.size(), int(p.get("targets", allies.size()))):
				var ally: Dictionary = allies[i]
				_grant(heals, source, ally, ally.max_hp * ap * float(p.get("heal", 0.0)), &"cast")
				if p.has("hot"):
					_status(source, ally, {"hot": ally.max_hp * ap * p.hot}, duration, script, &"hot")
			_hit(hits, source, target, raw)
		"team_shield":
			_team_shield(source, target, cast_plan.shield_targets, enemies, raw, p, script, hits, shields)
		"buff_tempo":
			if p.has("heal"):
				allies.sort_custom(_hp_before)
				var ally: Dictionary = allies[0]
				_grant(heals, source, ally, ally.max_hp * ap * p.heal, &"cast")
			if p.has("radius"):
				_area_cast(source, target.cell, target, raw, p, enemies, script, hits)
			else:
				_hit(hits, source, target, raw)
		"burst_execute":
			_burst(source, target, enemies, raw, p, hits)
		"summon_turret":
			_summon(source, source.cell, units, raw, p, script)
		"dot_debuff":
			var new_dot := {}
			if p.get("decoy", false):
				var origin: Vector2i = source.cell
				for event in script.buffs:
					if event.kind == &"blink" and event.source_id == source.id:
						origin = event.from
						break
				_summon(source, origin, units, raw, p, script)
			elif p.has("radius"):
				_area_cast(source, target.cell, target, raw, p, enemies, script, hits)
			else:
				_hit(hits, source, target, raw)
				new_dot = _apply_deferred_debuff(source, target, p, script)
			if p.get("detonate", false):
				_detonate(source, target, p, hits, new_dot)


func _schedule_area(source: Dictionary, cell: Vector2i, raw: float, p: Dictionary, script: Dictionary) -> void:
	var delay := int(p.get("delay_ticks", 0))
	var first := _tick + maxi(1, delay)
	var repeats := int(p.get("repeat_ticks", 1)) - int(delay == 0)
	var zone_id := _next_effect
	_next_effect += 1
	_zones.append({"id": zone_id, "source": source, "cell": cell, "raw": raw, "first": first, "end": first + repeats - 1,
		"gain": attack(source) * float(p.get("charge_per_action", 0.0)), "actions": 0, "cast_tick": _tick, "params": p})
	if delay > 0:
		script.buffs.append({"source_id": source.id, "target_id": source.id, "kind": &"charge", "ticks": delay, "cell": cell, "zone_id": zone_id,
			"vfx_cells": area_footprint(cell, int(p.get("radius", 1)))})
	else:
		for i in range(script.buffs.size()-1,-1,-1):
			var row: Dictionary = script.buffs[i]
			if row.kind == &"aoe" and row.source_id == source.id and row.cell == cell:
				row["vfx_zone"] = zone_id
				row["vfx_zone_end"] = first + repeats - 1
				break


func _area_cast(source: Dictionary, center: Vector2i, target: Dictionary, raw: float, p: Dictionary, enemies: Array, script: Dictionary, hits: Array, visual: Dictionary = {}) -> void:
	var radius := int(p.get("radius", 1))
	if p.has("area_low_hp") and enemies.any(func(foe: Dictionary) -> bool:
		return _distance(foe.cell, center) <= radius and foe.hp < foe.max_hp * p.area_low_hp):
		raw *= 1.0 + float(p.area_low_hp_bonus)
		if script.has("vfx_opening"):
			# All targets share this cast-time test, even if the injured one dies.
			visual=visual.duplicate(false)
			visual["low_hp"]=true
	if p.get("crit_per_cast", false):
		var straight := raw
		raw = _critical(source, raw, p)
		visual = visual.duplicate(false)
		visual["critical"] = raw > straight
	_area_hits(source, center, radius, raw, enemies, script, hits, int(p.get("targets", 99)), p, target, visual)


func _cleave(source: Dictionary, target: Dictionary, allies: Array, enemies: Array, raw: float, p: Dictionary, script: Dictionary, hits: Array) -> void:
	if p.has("drain"):
		for ally in allies:
			if ally.id == source.id or _distance(ally.cell, source.cell) > int(p.length):
				continue
			var cost := float(ally.hp) * float(p.drain)
			_hit(hits, source, ally, cost, &"hp_cost")
			raw += cost * float(p.get("drain_power", 0.0))
	var landed := PackedInt32Array([int(target.id)])
	_strike(source, target, raw, p, hits)
	_apply_deferred_debuff(source, target, p, script)
	for foe in enemies:
		if foe.id == target.id or not _in_cleave(source.cell, target.cell, foe.cell, p):
			continue
		_strike(source, foe, raw * float(p.get("cleave", 0.7)), p, hits)
		_apply_deferred_debuff(source, foe, p, script)
		landed.append(foe.id)
	if script.has("vfx_shapes"):
		var brush: Array[Vector2i] = []
		for y in 10:
			for x in 10:
				var tile := Vector2i(x,y)
				if tile == target.cell or _in_cleave(source.cell,target.cell,tile,p):
					brush.append(tile)
		script.vfx_shapes.append({"source_id":source.id,"origin":source.cell,"cell":target.cell,
			"shape":p.get("shape","fan"),"cells":brush,"target_ids":landed})


func _team_shield(source: Dictionary, target: Dictionary, shield_targets: Array, enemies: Array, raw: float, p: Dictionary, script: Dictionary, hits: Array, shields: Array) -> void:
	var radius := int(p.get("radius", 1))
	var duration := int(p.get("duration", 1))
	for ally in shield_targets:
		_grant(shields, source, ally, ally.max_hp * power(source) * float(p.get("shield", 0.0)))
	if p.has("retaliate"):
		_status(source, source, {"retaliate": p.retaliate, "while_shield": true}, 15, script, &"retaliate", true)
	if p.has("next_basic_heal"):
		_status(source, source, {"next_basic_heal": p.next_basic_heal, "radius": radius}, 15, script, &"heal_ready")
	if p.has("taunt_radius"):
		for foe in enemies:
			if _distance(foe.cell, source.cell) <= int(p.taunt_radius):
				_status(source, foe, {"taunt": true}, duration, script, &"taunt")
	_strike(source, target, raw, p, hits)
	if p.has("knockback"):
		_shots.append({"source": source, "target": target, "distance": int(p.knockback)})


func _burst(source: Dictionary, target: Dictionary, enemies: Array, raw: float, p: Dictionary, hits: Array) -> void:
	var cost := float(source.hp) * float(p.get("self_hp_cost", 0.0))
	_hit(hits, source, source, cost, &"hp_cost")
	raw *= 1.0 + (1.0 - (source.hp - cost) / source.max_hp) * float(p.get("missing_hp_bonus", 0.0))
	for foe in enemies:
		if foe.id == target.id or _distance(foe.cell, target.cell) <= int(p.get("radius", 0)):
			_strike(source, foe, raw, p, hits)


func _strike(source: Dictionary, target: Dictionary, raw: float, p: Dictionary, hits: Array) -> void:
	if p.has("execute_below") and target.hp / target.max_hp <= float(p.execute_below):
		_hit(hits, source, target, float(target.hp), &"execute")
		return
	for hit_index in int(p.get("hits", 1)):
		var adjusted := _critical(source, raw, p)
		var options := p
		if adjusted > raw:
			options = p.duplicate(false)
			options["vfx_critical"] = true
		_hit(hits, source, target, adjusted, &"skill", options)


func _critical(source: Dictionary, raw: float, p: Dictionary) -> float:
	var chance := float(p.get("skill_crit", 0.0))
	if chance > 0.0 and _rng.randf() < clampf(chance + mod_value(source, "crit_chance"), 0.0, 1.0):
		return raw * (float(p.get("skill_crit_multiplier", 1.5)) + mod_value(source, "crit_damage_add"))
	return raw


func _tempo_targets(source: Dictionary, allies: Array, p: Dictionary) -> Array:
	var chosen := allies.duplicate()
	if p.get("exclude_self", false):
		chosen.erase(source)
	match p.get("target_order"):
		"attack", "frontline_and_carry":
			chosen.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.id < b.id if is_equal_approx(attack(a), attack(b)) else attack(a) > attack(b))
	if p.get("target_order") == "frontline_and_carry" and not chosen.is_empty():
		var carry: Dictionary = chosen[0]
		chosen = chosen.filter(func(ally: Dictionary) -> bool: return ally.id == carry.id or ally.class_id in ["defender", "warrior", "striker"])
	if p.has("ally_radius"):
		chosen = chosen.filter(func(ally: Dictionary) -> bool: return _distance(ally.cell, source.cell) <= int(p.ally_radius))
	if p.has("ally_classes"):
		chosen = chosen.filter(func(ally: Dictionary) -> bool: return ally.class_id in p.ally_classes)
	chosen.resize(mini(chosen.size(), int(p.get("targets", chosen.size()))))
	return chosen


func _cleanse(source: Dictionary, target: Dictionary, script: Dictionary) -> void:
	var choices := []
	for i in _effects.size():
		var effect := _effects[i]
		if effect.target.id == target.id and effect.event in [&"debuff", &"dot", &"taunt"]:
			choices.append(i)
	if not choices.is_empty():
		# Record the actual random selection before removal. Never draw again or
		# infer it from the end snapshot: a new status can land later this tick.
		var selected: int = choices[_rng.randi_range(0, choices.size() - 1)]
		var removed := _effects[selected]
		_effects.remove_at(selected)
		script.buffs.append({"kind": &"cleanse", "source_id": source.id, "target_id": target.id})
		if script.has("vfx_opening"):
			script.buffs.back()["vfx_removed"] = {"id":removed.id,"source_id":removed.source.id,
				"character":removed.source.char_id,"kind":removed.event,"effect":removed.get("vfx_effect",&""),
				"tags":removed.values.keys()}


func basic(source: Dictionary, target: Dictionary, units: Array, script: Dictionary, hits: Array, heals: Array) -> void:
	var shots := maxi(1, int(mod_value(source, "basic_hits")))
	var multiplier := mod_value(source, "basic_hit") if shots > 1 else 1.0
	var chance := clampf(mod_value(source, "crit_chance"), 0.0, 1.0)
	var lifesteal := mod_value(source, "basic_lifesteal")
	for shot in shots:
		var critical := chance > 0.0 and _rng.randf() < chance
		var raw := attack(source) * multiplier * (1.5 + mod_value(source, "crit_damage_add") if critical else 1.0)
		_hit(hits, source, target, raw, &"basic", {"lifesteal": lifesteal, "vfx_critical": critical})
	var splash := mod_value(source, "basic_splash")
	if splash > 0.0:
		for foe in _enemies(source, units):
			if foe.id != target.id and _distance(foe.cell, target.cell) <= 1:
				_hit(hits, source, foe, attack(source) * splash, &"splash", {"lifesteal": lifesteal, "basic": true})
	for index in range(_effects.size() - 1, -1, -1):
		var effect := _effects[index]
		if effect.target.id != source.id or effect.start > _tick or not effect.values.has("next_basic_heal"):
			continue
		for ally in _allies(source, units):
			if _distance(ally.cell, source.cell) <= int(effect.values.radius):
				_grant(heals, source, ally, attack(source) * effect.values.next_basic_heal, &"reaction")
		_effects.remove_at(index)
		script.buffs.append({"source_id": source.id, "target_id": source.id, "kind": &"heal_ready_used"})
		break


func follow_up(source: Dictionary, target: Dictionary, hits: Array) -> void:
	_hit(hits, source, target, attack(source) * float(source.follow_up), &"follow_up")


func periodic(units: Array, script: Dictionary, hits: Array, heals: Array) -> void:
	for effect in _effects:
		if effect.start > _tick:
			continue
		if effect.values.has("dot"):
			_hit(hits, effect.source, effect.target, effect.values.dot, &"dot", {"layer_id": effect.id, "vfx_effect":effect.get("vfx_effect",&"")})
		if effect.values.has("hot"):
			_grant(heals, effect.source, effect.target, effect.values.hot, &"hot")
	for turret in turrets.values():
		if turret.next > _tick or turret.decoy:
			continue
		var targets := _enemies(turret.owner, units)
		targets = targets.filter(func(foe: Dictionary) -> bool: return _distance(turret.cell, foe.cell) <= turret.range)
		if targets.is_empty():
			continue
		var target: Dictionary = targets[0]
		if turret.random_target:
			target = targets[_rng.randi_range(0, targets.size() - 1)]
		else:
			for foe in targets:
				if _distance(foe.cell, turret.cell) < _distance(target.cell, turret.cell):
					target = foe
		script.summons.append({"kind": &"fire", "id": turret.id, "target_id": target.id, "cell": turret.cell, "side": turret.owner.side, "source_id": turret.owner.id})
		var visual := {"vfx_summon":turret.id} if turret.owner.char_id==&"yae_miko" else {}
		_hit(hits, turret.owner, target, turret.raw, &"turret", visual)


func resolve_zones(units: Array, script: Dictionary, hits: Array) -> void:
	for zone in _zones:
		if zone.cast_tick < _tick and zone.gain > 0.0:
			for action in script.actions:
				zone.actions += int(action.unit_id == zone.source.id)
		if zone.first <= _tick:
			_area_cast(zone.source, zone.cell, {}, zone.raw + zone.gain * zone.actions, zone.params, _enemies(zone.source, units), script, hits,
				{"zone": zone.id, "zone_end": zone.end})
			if zone.first == _tick and zone.params.has("delay_ticks"):
				script.buffs.append({"kind": &"charge_end", "zone_id": zone.id, "vfx_source_id":zone.source.id})
	_zones = _zones.filter(func(zone: Dictionary) -> bool: return zone.end > _tick)


func finish_effects(units: Array, script: Dictionary, killers: Dictionary) -> void:
	var occupied := _occupied(units)
	for push in _shots:
		var target: Dictionary = push.target
		if not target.alive:
			continue
		var direction: Vector2i = (target.cell - push.source.cell).sign()
		var original: Vector2i = target.cell
		for i in push.distance:
			var next: Vector2i = target.cell + direction
			if not _valid_cell(next) or occupied.has(next):
				break
			occupied.erase(target.cell)
			target.cell = next
			occupied[next] = true
		if original != target.cell:
			script.buffs.append({"kind": &"knockback", "source_id": push.source.id, "target_id": target.id, "from": original, "cell": target.cell})
	var acting_ids := {}
	for action in script.actions:
		acting_ids[action.unit_id] = true
	for unit in units:
		if not unit.alive:
			continue
		var p: Dictionary = unit.skill.get("parameters", {})
		if p.has("charge_required"):
			var gain := 0
			if p.get("ally_action_charge", false):
				for ally in units:
					gain += int(ally.id != unit.id and ally.side == unit.side and acting_ids.has(ally.id))
			else:
				var hits_by_layer := {}
				for dot in script.dots:
					if dot.get("side") != unit.side:
						hits_by_layer[Vector3i(dot.source_id, dot.target_id, int(dot.get("layer_id", 0)))] = true
				gain += hits_by_layer.size()
				for buff in script.buffs:
					gain += int(buff.kind in [&"debuff", &"dot"] and buff.get("side") != unit.side)
				for death in script.deaths:
					gain += int(death.side != unit.side)
			var before_charge := int(unit.skill_charge)
			unit.skill_charge = mini(int(p.charge_required), int(unit.skill_charge) + mini(gain, int(p.get("charge_per_tick", gain))))
			if script.has("vfx_meters") and before_charge != unit.skill_charge:
				script.vfx_meters.append({"kind":&"charge_meter","source_id":unit.id,"level":unit.skill_charge,"maximum":p.charge_required})
		if p.has("activity_gain"):
			var changed := {}
			for hit in script.damages:
				if hit.amount > 0:
					changed[hit.target_id] = true
			for heal in script.heals:
				if heal.amount > 0:
					changed[heal.target_id] = true
			var before_activity := int(unit.activity)
			unit.activity = mini(int(p.get("activity_max", 12)), int(unit.activity) + mini(changed.size(), int(p.activity_limit)))
			if script.has("vfx_meters") and before_activity != unit.activity:
				script.vfx_meters.append({"kind":&"activity","source_id":unit.id,"level":unit.activity,"maximum":p.get("activity_max",12)})
		if p.get("kill_refresh", false):
			for death in script.deaths:
				if death.side == unit.side:
					continue
				var earned: bool = killers.get(death.unit_id) == unit.id
				if not earned and p.get("kill_assist", false):
					earned = script.damages.any(func(hit: Dictionary) -> bool:
						return hit.source_id == unit.id and hit.target_id == death.unit_id and hit.amount + hit.absorbed > 0.0)
				if not earned:
					continue
				_pending.append({"kind": &"cd", "target": unit, "reset": true})
				if script.has("vfx_opening") and unit.char_id in [&"seele",&"acheron"]:
					_pending.back()["vfx_provider"]=unit.id
				if p.has("follow_up"):
					_pending.append({"kind": &"follow_up", "target": unit, "hit": p.follow_up})
				script.buffs.append({"kind": &"cd_reset", "source_id": unit.id, "target_id": unit.id, "next_tick": _tick + 1})
				break


func sharing_for(target: Dictionary) -> Dictionary:
	var chosen := {}
	var fraction := 0.0
	for effect in _effects:
		if effect.target.id != target.id or effect.start > _tick or not effect.values.has("share") or not effect.source.alive:
			continue
		var amount := minf(MAX_SHIELD_SHARE, effect.values.share)
		if chosen.is_empty() or amount > fraction or (amount == fraction and absi(effect.source.id) < absi(chosen.id)):
			chosen = effect.source
			fraction = amount
	return {"target": chosen, "fraction": fraction} if not chosen.is_empty() else {}


func consume_decoy(target: Dictionary, script: Dictionary) -> bool:
	for id in turrets.keys():
		var turret: Dictionary = turrets[id]
		if turret.decoy and turret.next <= _tick and turret.owner.side == target.side and _distance(turret.cell, target.cell) <= turret.range:
			_remove_turret(id, script, &"consumed")
			return true
	return false


func _remove_turret(id: int, script: Dictionary, visual_reason: StringName = &"expired") -> void:
	var turret: Dictionary = turrets[id]
	script.summons.append({"kind": &"expire", "id": id, "cell": turret.cell,
		"vfx_source_id":turret.owner.id, "vfx_decoy":turret.decoy, "vfx_reason":visual_reason})
	turrets.erase(id)


func _summon(source: Dictionary, origin: Vector2i, units: Array, raw: float, p: Dictionary, script: Dictionary) -> void:
	var owned := 0
	for turret in turrets.values():
		owned += int(turret.owner.id == source.id)
	if owned >= int(p.get("max_summons", 9)):
		return
	var occupied := _occupied(units)
	var cell := origin
	if occupied.has(origin):
		cell = Vector2i(-1, -1)
		for offset: Vector2i in DIRECTIONS:
			var candidate := origin + offset
			if _valid_cell(candidate) and not occupied.has(candidate):
				cell = candidate
				break
	if cell.x < 0:
		return
	var decoy := bool(p.get("decoy", false))
	var turret := {"id": _next_turret, "owner": source, "cell": cell, "range": int(p.get("range", 4)),
		"next": _tick + int(not decoy), "end": _tick + int(p.duration) - int(decoy), "raw": raw,
		"decoy": decoy, "random_target": bool(p.get("random_target", false))}
	_next_turret += 1
	turrets[turret.id] = turret
	script.summons.append({"kind": &"spawn", "id": turret.id, "cell": cell, "source_id": source.id, "side": source.side, "vfx_decoy":decoy})


func _occupied(units: Array) -> Dictionary:
	var occupied := {}
	for unit in units:
		if unit.alive:
			occupied[unit.cell] = true
	for turret in turrets.values():
		occupied[turret.cell] = true
	return occupied


func _tempo(source: Dictionary, allies: Array, p: Dictionary, script: Dictionary, immediate: bool) -> void:
	var values := {}
	for key in IMMEDIATE_TEMPO if immediate else DEFERRED_TEMPO:
		if p.has(key):
			values[key] = p[key]
	if immediate and p.has("activity_gain"):
		values.damage_add = float(values.get("damage_add", 0.0)) + p.activity_gain * source.activity
	for ally in allies:
		if not values.is_empty():
			_status(source, ally, values, int(p.get("duration", 1)), script, &"tempo", immediate)
			if immediate and p.has("activity_gain") and source.id==ally.id and script.has("vfx_opening"):
				script.buffs.back()["vfx_encore"]={"level":source.activity,"bonus":values.damage_add}
		if not immediate and (p.has("cd_reduction") or p.get("cd_reset", false)):
			_pending.append({"kind": &"cd", "target": ally, "reduction": int(p.get("cd_reduction", 0)), "reset": bool(p.get("cd_reset", false))})
			if script.has("vfx_opening") and source.char_id in [&"huahuo",&"tingyun",&"raiden_shogun"]:
				_pending.back()["vfx_provider"]=source.id
			script.buffs.append({"kind": &"cd", "source_id": source.id, "target_id": ally.id, "next_tick": _tick + 1,
				"reset": bool(p.get("cd_reset", false))})


func _apply_offensive_debuff(source: Dictionary, target: Dictionary, p: Dictionary, script: Dictionary) -> void:
	if p.has("reduction_subtract"):
		_status(source, target, {"reduction_subtract": p.reduction_subtract}, int(p.get("duration", 1)), script, &"debuff", true)
	if p.has("vulnerability"):
		_status(source, target, {"vulnerability": p.vulnerability}, int(p.get("duration", 1)), script, &"debuff", true)


func _apply_deferred_debuff(source: Dictionary, target: Dictionary, p: Dictionary, script: Dictionary) -> Dictionary:
	if p.has("freeze"):
		_status(source, target, {"frozen": 1.0}, int(p.freeze), script, &"debuff")
	if p.has("dot"):
		var applied := _status(source, target, {"dot": attack(source) * float(p.dot)}, int(p.get("duration", 1)), script, &"dot")
		if source.char_id in [&"kafka",&"black_swan"]:
			_mark_layer(applied,script,&"thread" if source.char_id==&"kafka" else &"arcana")
		return applied
	return {}


func _mark_layer(effect: Dictionary, script: Dictionary, tag: StringName, providers: Array = []) -> void:
	effect["vfx_effect"] = tag
	effect["vfx_originator"] = providers
	var event: Dictionary = script.buffs.back()
	event["vfx_effect"] = tag
	event["vfx_originator"] = providers
	event["vfx_id"] = effect.id


func _status(source: Dictionary, target: Dictionary, values: Dictionary, duration: int, script: Dictionary, event: StringName, immediate := false) -> Dictionary:
	var start := _tick + int(not immediate)
	var effect := {"source": source, "target": target, "values": values, "event": event, "start": start, "end": start + maxi(1, duration) - 1, "id": _next_effect}
	_next_effect += 1
	if immediate:
		_commit_effect(effect)
	else:
		_pending.append({"kind": &"status", "target": target, "effect": effect})
	script.buffs.append({"kind": event, "source_id": source.id, "target_id": target.id, "side": target.side,
		"start_tick": start, "end_tick": effect.end, "vfx_tags":values.keys()})
	return effect


func _detonate(source: Dictionary, target: Dictionary, p: Dictionary, hits: Array, new_dot: Dictionary) -> void:
	var effects := _effects.duplicate()
	if not new_dot.is_empty():
		# The newly applied layer can detonate once immediately, then ticks at its normal cadence.
		effects.append(new_dot)
	for effect in effects:
		var foe: Dictionary = effect.target
		if foe.side == source.side or not foe.alive or not effect.values.has("dot") or _detonated.has(effect.id):
			continue
		if p.get("detonate_scope") == "target" and foe.id != target.id:
			continue
		_detonated[effect.id] = true
		_hit(hits, source, foe, effect.values.dot, &"detonate", {"layer_id":effect.id,
			"vfx_owner":effect.source.id,"vfx_effect":effect.get("vfx_effect",&"")})


# A separate lookup preserves the strike owner even on a simultaneous KO.
func plum_providers(attacker: int) -> Array[int]:
	var ids: Array[int] = []
	for effect: Dictionary in _effects:
		if effect.target.id==attacker and effect.start<=_tick and effect.source.char_id==&"ruan_mei" and effect.values.has("true_fraction"):
			ids.append(effect.source.id)
	return ids


func on_hit(source: Dictionary, target: Dictionary, script: Dictionary) -> float:
	var extra := 0.0
	for i in range(_effects.size() - 1, -1, -1):
		var effect := _effects[i]
		if effect.target.id != source.id or effect.start > _tick:
			continue
		if effect.values.has("next_hit"):
			extra += attack(source) * float(effect.values.next_hit)
			effect.values.erase("next_hit")
			script.buffs.append({"kind": &"next_hit", "source_id": source.id, "target_id": target.id, "vfx_origin":effect.source.id})
	var dot := mod_value(source, "on_hit_dot")
	if dot > 0.0 and not _on_hit_used.has(source.id):
		_on_hit_used[source.id] = true
		var status := _status(source, target, {"dot": attack(source) * dot}, int(mod_value(source, "dot_duration")), script, &"dot")
		var providers: Array = []
		for buff: Dictionary in _effects:
			if buff.target.id==source.id and buff.start<=_tick and buff.values.has("on_hit_dot") and buff.source.char_id==&"yanagi":
				providers.append(buff.source.id)
		if not providers.is_empty():
			_mark_layer(status,script,&"shock",providers)
	return extra


func break_shield(unit: Dictionary) -> void:
	_effects = _effects.filter(func(effect: Dictionary) -> bool:
		return effect.target.id != unit.id or not effect.values.has("while_shield"))


func _commit_effect(effect: Dictionary) -> void:
	# A caster refreshes its own status. DOT layers retain independent durations.
	if effect.event != &"dot":
		for i in range(_effects.size() - 1, -1, -1):
			var previous := _effects[i]
			if previous.source.id == effect.source.id and previous.target.id == effect.target.id and previous.values.keys() == effect.values.keys():
				_effects.remove_at(i)
	_effects.append(effect)


func _area_hits(source: Dictionary, center: Vector2i, radius: int, raw: float, enemies: Array, script: Dictionary, hits: Array, limit: int, p: Dictionary, main: Dictionary = {}, visual: Dictionary = {}) -> void:
	var selected := _area_targets(center, radius, enemies, limit, main)
	var affected := PackedInt32Array()
	for foe in selected:
		affected.append(int(foe.id))
	script.buffs.append({"kind": &"aoe", "source_id": source.id, "cell": center, "radius": radius,
		"vfx_cells": area_footprint(center, radius), "vfx_target_ids": affected,
		"vfx_zone": visual.get("zone", 0), "vfx_zone_end": visual.get("zone_end", _tick),
		"vfx_critical": visual.get("critical", false), "vfx_damage": raw > 0.0})
	if visual.get("low_hp",false):
		script.buffs.back()["vfx_low_hp"]=true
	if script.has("vfx_opening") and source.char_id==&"rosaria" and p.has("ally_radius"):
		# Cast-time cell, including a blocked blink. Post-hit knockback is too late.
		script.buffs.back()["vfx_aura"] = {"origin":source.cell,
			"cells":area_footprint(source.cell,int(p.ally_radius))}
	for foe in selected:
		_hit(hits, source, foe, raw)
		var applied := _apply_deferred_debuff(source, foe, p, script)
		# A second DoT on the very same target may come from Yanagi's on-hit buff.
		# Never classify all packets from the attacker as fire.
		if source.get("char_id",&"")==&"himeko" and applied.has("values") and applied.values.has("dot"):
			_mark_layer(applied,script,&"burn")


# The visible board boundary uses the same distance and clipping as _area_targets.
static func area_footprint(center: Vector2i, radius: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(maxi(0, center.y - radius), mini(9, center.y + radius) + 1):
		for x in range(maxi(0, center.x - radius), mini(9, center.x + radius) + 1):
			var tile := Vector2i(x, y)
			if _valid_cell(tile) and _distance(center, tile) <= radius:
				cells.append(tile)
	return cells


func _area_targets(center: Vector2i, radius: int, enemies: Array, limit: int, main: Dictionary = {}) -> Array:
	var result := []
	if not main.is_empty() and _distance(main.cell, center) <= radius:
		result.append(main)
	for foe in enemies:
		if result.size() >= limit:
			break
		if (main.is_empty() or foe.id != main.id) and _distance(foe.cell, center) <= radius:
			result.append(foe)
	return result


func _in_cleave(origin: Vector2i, center: Vector2i, cell: Vector2i, p: Dictionary) -> bool:
	var length := int(p.get("length", 2))
	match p.get("shape", "fan"):
		"global":
			return true
		"cross":
			return _distance(center, cell) <= length and (cell.x == center.x or cell.y == center.y)
		"line":
			var step := (center - origin).sign()
			for i in range(1, length + 1):
				if origin + step * i == cell:
					return true
			return false
	return _distance(center, cell) <= length - 1 and _distance(origin, cell) <= length


func _grant(events: Array, source: Dictionary, target: Dictionary, value: float, cue_kind: StringName = &"") -> void:
	var packet := {"source_id": source.id, "source": source, "target": target, "raw": value}
	if cue_kind != &"":
		packet["vfx_kind"] = cue_kind
	events.append(packet)


func _hit(hits: Array, source: Dictionary, target: Dictionary, amount: float, kind := &"skill", options: Dictionary = {}) -> void:
	if amount > 0.0 or kind == &"basic":
		hits.append({"source_id": source.id, "source": source, "target": target, "raw": amount, "kind": kind,
			"skill": kind != &"basic" and not options.get("basic", false), "options": options})


func _allies(source: Dictionary, units: Array) -> Array:
	return units.filter(func(unit: Dictionary) -> bool: return unit.alive and unit.side == source.side)


func _enemies(source: Dictionary, units: Array) -> Array:
	return units.filter(func(unit: Dictionary) -> bool: return unit.alive and unit.side != source.side)


func _hp_before(a: Dictionary, b: Dictionary) -> bool:
	return a.hp / a.max_hp < b.hp / b.max_hp


static func _distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


static func _valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < 10 and cell.y >= 0 and cell.y < 10