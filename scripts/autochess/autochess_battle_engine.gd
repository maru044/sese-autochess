class_name AutochessBattleEngine
extends RefCounted

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const WAVE_PATH := "res://data/autochess/pve_placeholder_waves.json"
const SIZE := 10
const MAX_TICKS := 15
const OVERDRIVE_START := 10
const SHIELD_CAP := 0.35
const DODGE_CAP := 0.55
const COST_SCALE := [1.0, 1.15, 1.32, 1.52, 1.78]
const STAR_HP := [1.0, 1.68, 2.75]
const STAR_ATK := [1.0, 1.75, 2.95]
const PRIORITY := {"striker": 0, "warrior": 1, "defender": 2}
const BACKLINE := ["sniper", "caster", "support"]
const SKILL_NAMES := {
	"defender": "护盾重击", "warrior": "顺劈", "striker": "必杀斩",
	"sniper": "精准处决", "caster": "范围轰炸", "support": "支援治疗",
}
const DIRECTIONS := [
	Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
	Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1),
]

var tick := 0
var finished := false
var winner: StringName = &""
var last_error := ""

var _catalog: CATALOG
var _rng := RandomNumberGenerator.new()
var _units: Array[Dictionary] = []
var _wave_data: Dictionary = {}
var _last_tick: Dictionary = {}


func _init(catalog: CATALOG = null) -> void:
	_catalog = catalog if catalog != null else CATALOG.new()


func get_wave(day: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if day < 1 or not _ensure_catalog():
		return result
	if _wave_data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(WAVE_PATH))
		if not parsed is Dictionary or not _valid_wave_data(parsed):
			last_error = "Invalid PVE wave configuration"
			return result
		_wave_data = parsed
	var rules: Dictionary = _wave_data.scaling
	var template := int(rules.template_day)
	var rows: Array = _wave_data.waves[str(mini(day, template))].duplicate(true)
	if day > template:
		for reinforcement in rules.reinforcements:
			if day >= int(reinforcement.day) and rows.size() < int(rules.max_units):
				rows.append(reinforcement.duplicate(true))
		@warning_ignore("integer_division")
		var promotions := mini(rows.size() * int(rules.max_star), (day - template) / int(rules.promotion_interval_days))
		for i in promotions:
			var row: Dictionary = rows[i % rows.size()]
			row.star = mini(int(rules.max_star), int(row.star) + 1)
	for i in rows.size():
		var row: Dictionary = rows[i]
		row.erase("day")
		row.x = int(row.x)
		row.y = int(row.y)
		row.star = int(row.star)
		row.instance_id = -i - 1
		result.append(row)
	return result


func start_battle(player_units: Array, enemy_units: Array, seed := -1) -> bool:
	last_error = ""
	if not _ensure_catalog():
		return false
	var built: Array[Dictionary] = []
	var used_ids := {}
	var used_cells := {}
	for side in [&"player", &"enemy"]:
		var roster: Array = player_units if side == &"player" else enemy_units
		var team: Array[Dictionary] = []
		if roster.size() > 9:
			last_error = "A battle side cannot exceed nine units"
			return false
		for row in roster:
			var unit := _build_unit(row, side)
			if unit.is_empty() or used_ids.has(unit.id) or used_cells.has(unit.cell):
				last_error = "Invalid battle unit, duplicate ID or occupied deployment cell"
				return false
			used_ids[unit.id] = true
			used_cells[unit.cell] = true
			team.append(unit)
		_apply_synergies(team)
		built.append_array(team)
	built.sort_custom(_grid_before)
	_units = built
	tick = 0
	finished = false
	winner = &""
	if seed == -1:
		_rng.randomize()
	else:
		_rng.seed = seed
	_check_end()
	_last_tick = _script_for_state()
	return true


func get_units() -> Array[Dictionary]:
	return _units.duplicate(true)


func get_battle_status() -> Dictionary:
	return _last_tick.duplicate(true)


func step_tick() -> Dictionary:
	if finished or _last_tick.is_empty():
		return get_battle_status()
	tick += 1
	var acting: Array[Dictionary] = []
	for unit in _units:
		if unit.alive:
			unit.cd = maxi(0, int(unit.cd) - 1)
			acting.append(unit)
	acting.sort_custom(_move_before)
	var script := _script_for_state()
	_move_units(acting, script.moves)
	var hits: Array[Dictionary] = []
	var heals: Array[Dictionary] = []
	var shields: Array[Dictionary] = []
	_collect_actions(acting, script.actions, hits, heals, shields)
	_resolve(acting, script, hits, heals, shields)
	_check_end()
	_write_outcome(script)
	_last_tick = script
	return get_battle_status()


static func distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


static func overdrive_at(current_tick: int) -> Dictionary:
	var rounds := maxi(0, current_tick - OVERDRIVE_START + 1)
	return {"active": rounds > 0, "damage": 1.0 + 0.22 * rounds, "sustain": maxf(0.20, 1.0 - 0.22 * rounds)}


static func bounty_for(enemies_defeated: int) -> int:
	@warning_ignore("integer_division")
	return clampi(enemies_defeated / 2, 0, 4)


func _ensure_catalog() -> bool:
	if _catalog.loaded or _catalog.load_data():
		return true
	last_error = _catalog.last_error
	return false


func _valid_wave_data(data: Dictionary) -> bool:
	var rules: Variant = data.get("scaling")
	var waves: Variant = data.get("waves")
	if data.get("schema") != 1 or not rules is Dictionary or not waves is Dictionary:
		return false
	if rules.get("template_day") != 5 or rules.get("max_units") != 9 or rules.get("max_star") != 3 or int(rules.get("promotion_interval_days", 0)) < 1:
		return false
	for day in range(1, 6):
		var rows: Variant = waves.get(str(day))
		if not rows is Array or rows.size() != day + 2:
			return false
		var cells := {}
		for row in rows:
			if not _valid_wave_row(row, cells):
				return false
		if day == 5:
			var extras: Variant = rules.get("reinforcements")
			if not extras is Array or rows.size() + extras.size() > 9:
				return false
			for row in extras:
				if not _valid_wave_row(row, cells) or int(row.get("day", 0)) <= 5:
					return false
	return true


func _valid_wave_row(row: Variant, cells: Dictionary) -> bool:
	if not row is Dictionary or _catalog.get_unit(str(row.get("char_id", ""))).is_empty():
		return false
	var cell := Vector2i(int(row.get("x", -1)), int(row.get("y", -1)))
	if not _valid_cell(cell) or cell.y < 5 or cells.has(cell) or int(row.get("star", 0)) not in [1, 2, 3]:
		return false
	cells[cell] = true
	return true


func _build_unit(row: Variant, side: StringName) -> Dictionary:
	if not row is Dictionary:
		return {}
	var cell := Vector2i(int(row.get("x", -1)), int(row.get("y", -1)))
	var id := int(row.get("instance_id", 0))
	var star := int(row.get("star", row.get("stars", 1)))
	var data := _catalog.get_unit(str(row.get("char_id", "")))
	if data.is_empty() or id == 0 or star not in [1, 2, 3] or not _valid_cell(cell) or (cell.y < 5) != (side == &"player"):
		return {}
	var growth: float = COST_SCALE[int(data.cost) - 1]
	var health: float = float(data.base_hp) * growth * STAR_HP[star - 1]
	return {
		"id": id, "char_id": data.char_id, "class_id": data.class_id, "side": side,
		"cell": cell, "star": star, "alive": true, "hp": health, "max_hp": health,
		"shield": float(data.base_shield) * growth * STAR_HP[star - 1],
		"atk": float(data.base_atk) * growth * STAR_ATK[star - 1], "ap": float(data.base_ap),
		"range": int(data.range), "move": int(data.move), "dodge": float(data.dodge),
		"reduction": float(data.dmg_reduction), "cd": int(data.init_cd), "loop_cd": int(data.loop_cd),
	}


func _apply_synergies(team: Array[Dictionary]) -> void:
	var counts := {}
	for unit in team:
		counts[unit.class_id] = int(counts.get(unit.class_id, 0)) + 1
	var bonuses := {}
	for role in counts:
		var synergy := _catalog.get_synergy(role)
		for tier in synergy.tiers:
			if int(tier.count) <= int(counts[role]):
				bonuses.merge(tier.combat, true)
	for unit in team:
		unit.shield = minf(unit.max_hp * SHIELD_CAP, unit.shield + float(bonuses.get("opening_shield", 0.0)))
		unit.atk += float(bonuses.get("attack_flat", 0.0))
		unit.ap += float(bonuses.get("ap_add", 0.0))
		unit.range += int(bonuses.get("range_add", 0))
		unit.dodge = minf(DODGE_CAP, unit.dodge + float(bonuses.get("dodge_add", 0.0)))
		if bonuses.has("skill_cd_reduction"):
			unit.cd = maxi(int(bonuses.skill_cd_min), unit.cd - int(bonuses.skill_cd_reduction))
			unit.loop_cd = maxi(int(bonuses.skill_cd_min), unit.loop_cd - int(bonuses.skill_cd_reduction))


func _move_units(units: Array[Dictionary], events: Array) -> void:
	var occupied := {}
	for unit in units:
		occupied[unit.cell] = true
	for unit in units:
		var reach := _action_range(unit)
		var target := _pick_target(unit, units, reach)
		if target.is_empty() or unit.class_id == "striker":
			target = _pick_target(unit, units, SIZE)
		if target.is_empty() or distance(unit.cell, target.cell) <= reach:
			continue
		var from: Vector2i = unit.cell
		var phase_step: bool = unit.class_id == "striker"
		var path := _walk_path(from, target.cell, reach, unit.move, occupied, phase_step)
		if path.is_empty():
			continue
		occupied.erase(from)
		unit.cell = path.back()
		occupied[unit.cell] = true
		events.append({"unit_id": unit.id, "from": from, "to": unit.cell, "path": path, "phase_step": phase_step})


func _walk_path(origin: Vector2i, goal: Vector2i, reach: int, budget: int, occupied: Dictionary, phase_step: bool) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [origin]
	var parent := {}
	var depth := {origin: 0}
	var best := origin
	var cursor := 0
	while cursor < queue.size():
		var current := queue[cursor]
		cursor += 1
		var steps := int(depth[current])
		if not occupied.has(current):
			if distance(current, goal) < distance(best, goal):
				best = current
			if distance(current, goal) <= reach:
				break
		if phase_step and steps >= budget:
			continue
		for offset in DIRECTIONS:
			var next: Vector2i = current + offset
			if not _valid_cell(next) or depth.has(next) or (not phase_step and occupied.has(next)):
				continue
			depth[next] = steps + 1
			parent[next] = current
			queue.append(next)
	var path: Array[Vector2i] = []
	while best != origin:
		path.push_front(best)
		best = parent[best]
	if path.size() > budget:
		path.resize(budget)
	return path


func _action_range(unit: Dictionary) -> int:
	return int(unit.range) + int(unit.class_id == "sniper" and unit.cd == 0)


func _pick_target(unit: Dictionary, units: Array[Dictionary], limit: int) -> Dictionary:
	var chosen := {}
	var best_score := Vector3(INF, INF, INF)
	for target in units:
		if target.side == unit.side:
			continue
		var spacing := distance(unit.cell, target.cell)
		if spacing > limit:
			continue
		var score := Vector3(0.0, spacing, target.hp)
		if unit.class_id == "striker" and not (spacing <= 4 and target.class_id in BACKLINE):
			score.x = 1.0
		if unit.class_id == "sniper" and unit.cd == 0 and limit != SIZE:
			score = Vector3(0.0, target.hp, spacing)
		if chosen.is_empty() or _target_before(target, score, chosen, best_score):
			chosen = target
			best_score = score
	return chosen


func _target_before(a: Dictionary, score: Vector3, b: Dictionary, best: Vector3) -> bool:
	if score.x != best.x:
		return score.x < best.x
	if score.y != best.y:
		return score.y < best.y
	if score.z != best.z:
		return score.z < best.z
	return _grid_before(a, b)


func _collect_actions(units: Array[Dictionary], actions: Array, hits: Array[Dictionary], heals: Array[Dictionary], shields: Array[Dictionary]) -> void:
	for unit in units:
		var target := _pick_target(unit, units, _action_range(unit))
		if target.is_empty():
			continue
		var skill: bool = unit.cd == 0
		var action := {"unit_id": unit.id, "target_id": target.id, "class_id": unit.class_id, "kind": &"skill" if skill else &"basic"}
		actions.append(action)
		if not skill:
			_add_hit(hits, unit, target, unit.atk, false)
			continue
		unit.cd = unit.loop_cd
		action.skill_name = SKILL_NAMES[unit.class_id]
		match unit.class_id:
			"defender":
				shields.append({"source_id": unit.id, "target": unit, "raw": unit.max_hp * 0.16 * unit.ap})
				_add_hit(hits, unit, target, unit.atk * 1.45, true)
			"warrior":
				var main: float = unit.atk * 1.72
				_add_hit(hits, unit, target, main, true)
				_add_splash(hits, units, unit, target, main * 0.70, false)
			"striker": _add_hit(hits, unit, target, unit.atk * 2.05, true)
			"sniper": _add_hit(hits, unit, target, unit.atk * 2.15, true)
			"caster": _add_splash(hits, units, unit, target, unit.atk * 2.15 * unit.ap, true)
			"support":
				var ally := _lowest_ally(unit, units)
				heals.append({"source_id": unit.id, "target": ally, "raw": ally.max_hp * 0.15 * unit.ap})
				_add_hit(hits, unit, target, unit.atk * 1.15 * unit.ap, true)


func _lowest_ally(unit: Dictionary, units: Array[Dictionary]) -> Dictionary:
	var chosen := unit
	for ally in units:
		if ally.side != unit.side:
			continue
		var share: float = ally.hp / ally.max_hp
		var previous: float = chosen.hp / chosen.max_hp
		if share < previous or (share == previous and _grid_before(ally, chosen)):
			chosen = ally
	return chosen


func _add_hit(hits: Array[Dictionary], source: Dictionary, target: Dictionary, raw: float, skill: bool) -> void:
	hits.append({"source_id": source.id, "target": target, "raw": raw, "skill": skill})


func _add_splash(hits: Array[Dictionary], units: Array[Dictionary], source: Dictionary, center: Dictionary, damage: float, include_center: bool) -> void:
	for target in units:
		if target.side != source.side and (include_center or target.id != center.id) and distance(center.cell, target.cell) <= 1:
			_add_hit(hits, source, target, damage, true)


func _resolve(units: Array[Dictionary], script: Dictionary, hits: Array[Dictionary], heals: Array[Dictionary], shields: Array[Dictionary]) -> void:
	# Every action was selected before defenses, damage or healing mutate the snapshot.
	var sustain := float(script.overdrive.sustain)
	for grant in shields:
		var unit: Dictionary = grant.target
		var amount := minf(unit.max_hp * SHIELD_CAP - unit.shield, grant.raw * sustain)
		unit.shield += amount
		script.shields.append({"source_id": grant.source_id, "target_id": unit.id, "amount": amount})
	for hit in hits:
		var unit: Dictionary = hit.target
		var dodged := not bool(hit.skill) and _rng.randf() < minf(DODGE_CAP, unit.dodge)
		var incoming: float = 0.0 if dodged else hit.raw * (1.0 - unit.reduction) * float(script.overdrive.damage)
		# There is no damage transfer effect among the six prototype templates.
		var absorbed := minf(unit.shield, incoming)
		var health_damage := incoming - absorbed
		unit.shield -= absorbed
		unit.hp -= health_damage
		script.damages.append({
			"source_id": hit.source_id, "target_id": unit.id, "amount": health_damage,
			"absorbed": absorbed, "dodged": dodged, "skill": hit.skill,
		})
	for heal in heals:
		var unit: Dictionary = heal.target
		var amount := minf(unit.max_hp - unit.hp, heal.raw * sustain)
		unit.hp += amount
		script.heals.append({"source_id": heal.source_id, "target_id": unit.id, "amount": amount})
	for unit in units:
		if unit.hp <= 0.0:
			unit.hp = 0.0
			unit.alive = false
			script.deaths.append({"unit_id": unit.id, "cell": unit.cell, "side": unit.side})


func _check_end() -> void:
	var counts := _alive_counts()
	if counts.x > 0 and counts.y > 0 and tick < MAX_TICKS:
		return
	finished = true
	if counts.x != counts.y:
		winner = &"player" if counts.x > counts.y else &"enemy"
	else:
		var player_health := _team_health(&"player")
		var enemy_health := _team_health(&"enemy")
		winner = &"player" if player_health >= enemy_health or is_equal_approx(player_health, enemy_health) else &"enemy"


func _team_health(side: StringName) -> float:
	# Compare each side's remaining total HP against its starting HP budget.
	var current := 0.0
	var starting := 0.0
	for unit in _units:
		if unit.side == side:
			starting += unit.max_hp
			current += unit.hp
	return current / starting if starting > 0.0 else 0.0


func _alive_counts() -> Vector2i:
	var counts := Vector2i.ZERO
	for unit in _units:
		if unit.alive:
			if unit.side == &"player":
				counts.x += 1
			else:
				counts.y += 1
	return counts


func _script_for_state() -> Dictionary:
	var script := {
		"tick": tick, "overdrive": overdrive_at(tick), "moves": [], "actions": [],
		"damages": [], "heals": [], "shields": [], "deaths": [],
	}
	_write_outcome(script)
	return script


func _write_outcome(script: Dictionary) -> void:
	var kills := 0
	for unit in _units:
		if unit.side == &"enemy" and not unit.alive:
			kills += 1
	var alive := _alive_counts()
	script.merge({
		"finished": finished, "winner": winner, "enemies_defeated": kills, "bounty_gold": bounty_for(kills),
		"player_alive": alive.x, "enemy_alive": alive.y, "units": get_units(),
	}, true)


func _move_before(a: Dictionary, b: Dictionary) -> bool:
	var pa := int(PRIORITY.get(a.class_id, 3))
	var pb := int(PRIORITY.get(b.class_id, 3))
	return _grid_before(a, b) if pa == pb else pa < pb


func _grid_before(a: Dictionary, b: Dictionary) -> bool:
	var ac: Vector2i = a.cell
	var bc: Vector2i = b.cell
	return ac.x < bc.x if ac.y == bc.y else ac.y < bc.y


func _valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < SIZE and cell.y >= 0 and cell.y < SIZE