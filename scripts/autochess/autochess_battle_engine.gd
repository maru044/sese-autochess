class_name AutochessBattleEngine
extends RefCounted

const SKILLS := preload("res://scripts/autochess/autochess_skill_runtime.gd")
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
var _skills := SKILLS.new()
var _extended_rules := true
var smart_retargeting := true
var enemy_stat_multiplier := 1.0
var _player_factions: Dictionary = {}
var _enemy_factions: Dictionary = {}
var _first_death_tick := 0
var _first_kill_side: StringName = &""
var _savings := 0
var _neighbors: Array[PackedInt32Array] = []


func _init(catalog: CATALOG = null, extended_rules := true) -> void:
	_catalog = catalog if catalog != null else CATALOG.new()
	_extended_rules = extended_rules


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


func preview_enemy_stats(rows: Array[Dictionary]) -> Dictionary:
	if not _ensure_catalog():
		return {}
	var team: Array[Dictionary] = []
	for row in rows:
		var unit := _build_unit(row, &"enemy")
		if not unit.is_empty():
			team.append(unit)
	_apply_synergies(team)
	var stats := {}
	for unit in team:
		stats[unit.id] = unit
	return stats


func start_battle(player_units: Array, enemy_units: Array, seed := -1, savings := 0, prediction := false) -> bool:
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
		var factions := _apply_synergies(team)
		if side == &"player":
			_player_factions = factions
		else:
			_enemy_factions = factions
		built.append_array(team)
	if _extended_rules:
		for unit in built:
			var opposing := _enemy_factions if unit.side == &"player" else _player_factions
			unit.reduction = float(unit.reduction) - float(_combine_bonuses(opposing).get("enemy_damage_reduction_subtract", 0.0))
	built.sort_custom(_grid_before)
	_units = built
	_skills.reset(_rng)
	_savings = maxi(0, savings)
	_first_death_tick = 0
	_first_kill_side = &""
	tick = 0
	finished = false
	winner = &""
	if seed == -1:
		_rng.randomize()
	else:
		_rng.seed = seed
	_check_end()
	_last_tick = {"tick": tick} if prediction else _script_for_state()
	return true


func clear_battle() -> void:
	_skills.reset(_rng)
	_units.clear()
	_last_tick.clear()
	_player_factions.clear()
	_enemy_factions.clear()
	_first_death_tick = 0
	_first_kill_side = &""
	_savings = 0
	tick = 0
	finished = false
	winner = &""


func get_units() -> Array[Dictionary]:
	return _units.duplicate(true)


func get_battle_status() -> Dictionary:
	return _last_tick.duplicate(true)


func get_post_battle_roster() -> Dictionary:
	if not finished:
		return {}
	return _last_tick.post_battle_roster.duplicate(true)


func _build_post_battle_roster() -> Dictionary:
	var roster := {"fallen_allies": [], "fallen_enemies": [], "surviving_allies": [], "surviving_enemies": []}
	for unit in _units:
		var allied: bool = unit.side == &"player"
		if allied and unit.alive:
			roster.surviving_allies.append(unit.id)
			continue
		var row := {
			"char_id": unit.char_id, "cell": unit.cell, "star": unit.star,
			"vrm_path": _catalog.get_unit(unit.char_id).vrm_path,
		}
		row["instance_id" if allied else "enemy_id"] = unit.id
		var group := "fallen_allies" if allied else ("surviving_enemies" if unit.alive else "fallen_enemies")
		roster[group].append(row)
	return roster


func step_tick() -> Dictionary:
	if finished or _last_tick.is_empty():
		return get_battle_status()
	var script := _step_combat(true)
	_write_outcome(script)
	_last_tick = script
	return get_battle_status()


# The opponent's isolated engine only needs the outcome, never a presentation snapshot.
func resolve_prediction() -> Vector3:
	if _last_tick.is_empty():
		return Vector3.ZERO
	while not finished:
		_step_combat(false)
	var counts := _alive_counts()
	return Vector3(1.0 if winner == &"player" else -1.0, counts.x - counts.y,
		_team_health(&"player") - _team_health(&"enemy"))


func _step_combat(presentation: bool) -> Dictionary:
	tick += 1
	var script := _new_script()
	for unit in _units:
		if unit.alive:
			unit.cd = maxi(0, int(unit.cd) - 1)
			unit.follow_up = 0.0
	_skills.begin_tick(tick, script)
	if presentation:
		script["vfx_opening"] = _skills.readable_statuses(_units)
	var acting: Array[Dictionary] = []
	for unit in _units:
		if unit.alive:
			acting.append(unit)
	acting.sort_custom(_move_before)
	_move_units(acting, script.moves)
	var skill_targets := _position_skills(acting, script)
	var hits: Array[Dictionary] = []
	var heals: Array[Dictionary] = []
	var shields: Array[Dictionary] = []
	_skills.periodic(acting, script, hits, heals)
	_collect_actions(acting, skill_targets, script, hits, heals, shields)
	_skills.resolve_zones(acting, script, hits)
	_resolve(acting, script, hits, heals, shields)
	if presentation:
		script["vfx_active"] = _skills.readable_statuses(_units)
	_check_end()
	return script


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
	var unit := scaled_stats(data, star)
	if side == &"enemy":
		# Apply difficulty once, after star/cost scaling and before team bonuses.
		unit.max_hp = maxf(1.0, float(unit.max_hp) * enemy_stat_multiplier)
		unit.atk = maxf(1.0, float(unit.atk) * enemy_stat_multiplier)
	var skill := _catalog.get_skill(data.char_id) if _extended_rules else {}
	unit.merge({
		"id": id, "char_id": data.char_id, "class_id": data.class_id, "faction_id": data.faction_id,
		"side": side, "cell": cell, "star": star, "alive": true, "hp": unit.max_hp,
		"skill": skill, "skill_name": data.skill_name, "skill_charge": 0, "activity": 0,
		"recovered": false, "follow_up": 0.0, "bonuses": {},
	})
	return unit


static func scaled_stats(data: Dictionary, star: int) -> Dictionary:
	if data.is_empty() or star not in [1, 2, 3]:
		return {}
	var growth: float = COST_SCALE[int(data.cost) - 1]
	return {
		"max_hp": float(data.base_hp) * growth * STAR_HP[star - 1],
		"shield": float(data.base_shield) * growth * STAR_HP[star - 1],
		"atk": float(data.base_atk) * growth * STAR_ATK[star - 1], "ap": float(data.base_ap),
		"range": int(data.range), "move": int(data.move), "dodge": float(data.dodge),
		"reduction": float(data.dmg_reduction), "cd": int(data.init_cd), "loop_cd": int(data.loop_cd),
	}


func _active_tiers(team: Array[Dictionary], key: String) -> Dictionary:
	var counts := {}
	for unit in team:
		var id: String = unit[key]
		counts[id] = int(counts.get(id, 0)) + 1
	var tiers := {}
	for id in counts:
		for tier in _catalog.get_synergy(id).tiers:
			if int(tier.count) <= int(counts[id]):
				tiers[id] = tier
	return tiers


func _combine_bonuses(tiers: Dictionary) -> Dictionary:
	var bonuses := {}
	for tier in tiers.values():
		for key in tier.combat:
			var value: float = tier.combat[key]
			bonuses[key] = maxf(value, float(bonuses.get(key, 0.0))) if key.ends_with("_min") or key.ends_with("_cap") else value + float(bonuses.get(key, 0.0))
	return bonuses


func _apply_synergies(team: Array[Dictionary]) -> Dictionary:
	var tiers := _active_tiers(team, "class_id")
	var factions := _active_tiers(team, "faction_id") if _extended_rules else {}
	tiers.merge(factions)
	var bonuses := _combine_bonuses(tiers)
	for unit in team:
		unit.max_hp *= 1.0 + float(bonuses.get("max_hp_add", 0.0))
		unit.hp = unit.max_hp
		unit.shield = minf(unit.max_hp * SHIELD_CAP, unit.shield + float(bonuses.get("opening_shield", 0.0)))
		unit.atk += float(bonuses.get("attack_flat", 0.0))
		unit.ap += float(bonuses.get("ap_add", 0.0))
		unit.range += int(bonuses.get("range_add", 0))
		unit.dodge = minf(DODGE_CAP, unit.dodge + float(bonuses.get("dodge_add", 0.0)))
		unit.reduction += float(bonuses.get("damage_reduction_add", 0.0))
		if bonuses.has("skill_cd_reduction"):
			unit.cd = maxi(int(bonuses.skill_cd_min), unit.cd - int(bonuses.skill_cd_reduction))
			unit.loop_cd = maxi(int(bonuses.skill_cd_min), unit.loop_cd - int(bonuses.skill_cd_reduction))
		if bonuses.has("initial_cd_reduction"):
			unit.cd = maxi(int(bonuses.get("initial_cd_min", 1)), unit.cd - int(bonuses.initial_cd_reduction))
		unit.bonuses = bonuses
	return factions


static func faction_rewards(tiers: Dictionary, won: bool, savings: int, kills: int, deaths: int, first_kill: bool) -> Dictionary:
	var result := {"gold": 0, "free_refreshes": 0, "details": []}
	for id in tiers:
		var tier: Dictionary = tiers[id]
		var rules: Dictionary = tier.economy
		var gold := int(rules.get("fixed_gold", 0))
		if won:
			gold += int(rules.get("win_gold", 0))
		if first_kill:
			gold += int(rules.get("first_kill_gold", 0))
		for bonus in rules.get("savings_bonuses", []):
			if savings >= int(bonus.minimum_gold):
				gold += int(bonus.gold)
		gold += _tier_count_reward(rules.get("enemy_knockouts", {}), kills)
		gold += _tier_count_reward(rules.get("ally_deaths", {}), deaths)
		for key in ["enemy_knockout_bonus", "ally_death_bonus"]:
			var bonus: Dictionary = rules.get(key, {})
			var count := kills if key == "enemy_knockout_bonus" else deaths
			if not bonus.is_empty() and count >= int(bonus.minimum):
				gold += int(bonus.gold)
		var refreshes := int(rules.get("free_refreshes_per_day", 0))
		result.gold += gold
		result.free_refreshes += refreshes
		result.details.append({"faction_id": id, "tier": int(tier.count), "gold": gold, "free_refreshes": refreshes})
	return result


static func _tier_count_reward(rule: Dictionary, count: int) -> int:
	if rule.is_empty():
		return 0
	@warning_ignore("integer_division")
	var gold := (count / int(rule.per)) * int(rule.gold)
	if count > 0:
		gold = maxi(gold, int(rule.get("first_death_minimum_gold", 0)))
	return mini(gold, int(rule.cap))


func _move_units(units: Array[Dictionary], events: Array) -> void:
	var occupied := {}
	for unit in units:
		occupied[unit.cell] = true
	for turret in _skills.turrets.values():
		occupied[turret.cell] = true
	for unit in units:
		if _skills.mod_value(unit, "frozen") > 0.0:
			continue
		var reach := _action_range(unit)
		var target := _pick_target(unit, units, reach)
		if target.is_empty() or unit.class_id == "striker":
			target = _pick_target(unit, units, SIZE)
		if target.is_empty() or distance(unit.cell, target.cell) <= reach:
			continue
		var from: Vector2i = unit.cell
		var phase_step: bool = unit.class_id == "striker"
		var budget := int(unit.move) + int(_skills.mod_value(unit, "move_add"))
		if budget <= 0:
			continue
		var path := _walk_path(from, target.cell, reach, budget, occupied, phase_step)
		if path.is_empty():
			continue
		occupied.erase(from)
		unit.cell = path.back()
		occupied[unit.cell] = true
		events.append({"unit_id": unit.id, "from": from, "to": unit.cell, "path": path, "phase_step": phase_step})



func _walk_path(origin: Vector2i, goal: Vector2i, reach: int, budget: int, occupied: Dictionary, phase_step: bool) -> Array[Vector2i]:
	if _neighbors.is_empty():
		_build_neighbors()
	var start := origin.x + origin.y * SIZE
	var blocked := PackedByteArray()
	blocked.resize(SIZE * SIZE)
	for cell: Vector2i in occupied:
		blocked[cell.x + cell.y * SIZE] = 1
	var queue := PackedInt32Array([start])
	var parent := PackedInt32Array()
	parent.resize(SIZE * SIZE)
	parent.fill(-1)
	parent[start] = start
	var depth := PackedInt32Array()
	depth.resize(SIZE * SIZE)
	var best := start
	var best_distance := distance(origin, goal)
	var cursor := 0
	while cursor < queue.size():
		var current := queue[cursor]
		cursor += 1
		if blocked[current] == 0:
			@warning_ignore("integer_division")
			var spacing := maxi(absi(current % SIZE - goal.x), absi(current / SIZE - goal.y))
			if spacing < best_distance:
				best = current
				best_distance = spacing
			if spacing <= reach:
				break
		if phase_step and depth[current] >= budget:
			continue
		for next in _neighbors[current]:
			if parent[next] >= 0 or (not phase_step and blocked[next] != 0):
				continue
			depth[next] = depth[current] + 1
			parent[next] = current
			queue.append(next)
	var path: Array[Vector2i] = []
	while best != start:
		path.push_front(_path_cell(best))
		best = parent[best]
	if path.size() > budget:
		path.resize(budget)
	return path


func _build_neighbors() -> void:
	for index in SIZE * SIZE:
		var cells := PackedInt32Array()
		var origin := _path_cell(index)
		for offset in DIRECTIONS:
			var cell: Vector2i = origin + offset
			if _valid_cell(cell):
				cells.append(cell.x + cell.y * SIZE)
		_neighbors.append(cells)


@warning_ignore("integer_division")
static func _path_cell(index: int) -> Vector2i:
	return Vector2i(index % SIZE, index / SIZE)


func _action_range(unit: Dictionary) -> int:
	var range_cells := int(unit.range)
	if not _skills.ready(unit):
		return range_cells
	if unit.skill.is_empty():
		return range_cells + int(unit.class_id == "sniper")
	return range_cells + int(unit.skill.parameters.get("range_bonus", 0))


func _pick_target(unit: Dictionary, units: Array[Dictionary], limit: int, excluded: Dictionary = {}) -> Dictionary:
	var chosen := {}
	var best_score := Vector3(INF, INF, INF)
	var taunt := _skills.taunt_target(unit)
	for target in units:
		if target.side == unit.side:
			continue
		var spacing := distance(unit.cell, target.cell)
		if spacing > limit:
			continue
		if taunt != 0 and target.id == taunt:
			return target
		if excluded.has(target.id):
			continue
		var score := Vector3(0.0, spacing, target.hp)
		if unit.class_id == "striker" and not (spacing <= 4 and target.class_id in BACKLINE):
			score.x = 1.0
		if unit.class_id == "sniper" and unit.cd == 0 and unit.skill.is_empty() and limit != SIZE:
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


func _position_skills(units: Array[Dictionary], script: Dictionary) -> Dictionary:
	var targets := {}
	for unit in units:
		var mode := str(unit.skill.get("parameters", {}).get("blink", ""))
		if mode.is_empty() or not _skills.ready(unit) or _skills.mod_value(unit, "frozen") > 0.0:
			continue
		var reach := _action_range(unit)
		var target := _pick_target(unit, units, reach)
		if not target.is_empty():
			targets[unit.id] = _skill_primary(unit, target, units, reach)
	for unit in units:
		if targets.has(unit.id):
			_skills.reposition(unit, targets[unit.id], units, script, unit.skill.parameters.blink)
	return targets


func _skill_primary(unit: Dictionary, target: Dictionary, units: Array[Dictionary], reach: int, excluded: Dictionary = {}) -> Dictionary:
	if unit.skill.is_empty() or target.id == _skills.taunt_target(unit):
		return target
	return _skills.choose_target(unit, target, units, reach, excluded)


func _plan_actions(units: Array[Dictionary], skill_targets: Dictionary) -> Array[Dictionary]:
	var plans: Array[Dictionary] = []
	for unit in units:
		if _skills.mod_value(unit, "frozen") > 0.0:
			continue
		var reach := _action_range(unit)
		var target: Dictionary = skill_targets.get(unit.id, {})
		var locked := not target.is_empty()
		if not locked:
			target = _pick_target(unit, units, reach)
		if target.is_empty():
			continue
		var skill := _skills.ready(unit)
		if skill and not locked:
			target = _skill_primary(unit, target, units, reach)
		var cast_plan := _skills.prepare_cast(unit, target, units) if skill and not unit.skill.is_empty() else {}
		plans.append({"unit": unit, "target": target, "reach": reach, "skill": skill, "cast": cast_plan})
	return plans


func _collect_actions(units: Array[Dictionary], skill_targets: Dictionary, script: Dictionary, hits: Array[Dictionary], heals: Array[Dictionary], shields: Array[Dictionary]) -> void:
	# Choose every primary and recipient against the same pre-cast snapshot.
	var plans := _plan_actions(units, skill_targets)
	for plan in plans:
		if not plan.cast.is_empty():
			_skills.cleanse_before_cast(plan.cast, script)
	for plan in plans:
		if not plan.cast.is_empty():
			_skills.commit_cast_statuses(plan.cast, script)
	_skills.commit_zone_statuses(units, script)

	# Build every packet from the completed status batch. Forecasting does not change HP.
	var predicted_damage := {}
	var predicted_shields := {}
	var next_hit := 0
	var next_shield := 0
	var overdrive := float(script.overdrive.damage)
	for plan in plans:
		var unit: Dictionary = plan.unit
		var target: Dictionary = plan.target
		var skill: bool = plan.skill
		var cast_plan: Dictionary = plan.cast
		if smart_retargeting:
			for i in range(next_shield, shields.size()):
				var grant := shields[i]
				var receiver: Dictionary = grant.target
				var shield := float(predicted_shields.get(receiver.id, receiver.shield))
				predicted_shields[receiver.id] = minf(receiver.max_hp * SHIELD_CAP,
					shield + float(grant.raw) * float(script.overdrive.sustain) * _sustain_bonus(grant.source))
			next_shield = shields.size()
			for i in range(next_hit, hits.size()):
				_predict_hit(hits[i], overdrive, predicted_damage, predicted_shields)
			next_hit = hits.size()
			# An offensive status and its damage share the center chosen in the first pass.
			if not cast_plan.get("target_locked", false):
				target = _retarget(unit, target, units, int(plan.reach), skill, predicted_damage, predicted_shields)
		if unit.follow_up > 0.0:
			_skills.follow_up(unit, target, hits)
		var action := {"unit_id": unit.id, "target_id": target.id, "class_id": unit.class_id, "kind": &"skill" if skill else &"basic"}
		# The pre-cast snapshot precedes cleanse/retargeting. Only the actual final
		# target can receive a taunt direction cue. Never run target selection twice.
		if target.get("char_id",&"")==&"stelle" and _skills.taunt_target(unit)==target.id:
			for fact: Dictionary in script.get("vfx_opening",[]):
				if fact.character==&"stelle" and fact.source_id==target.id and fact.target_id==unit.id:
					fact["vfx_selected"] = true
		script.actions.append(action)
		if not skill:
			_skills.basic(unit, target, units, script, hits, heals)
			continue
		unit.cd = unit.loop_cd
		if not unit.skill.is_empty():
			action.skill_name = unit.skill_name
			action.skill_archetype = unit.skill.archetype
			action.delayed = unit.skill.parameters.has("delay_ticks")
			_skills.cast(cast_plan, target, units, script, hits, heals, shields)
			continue
		action.skill_name = SKILL_NAMES[unit.class_id]
		var atk := _skills.attack(unit)
		var ap := _skills.power(unit)
		match unit.class_id:
			"defender":
				shields.append({"source_id": unit.id, "source": unit, "target": unit, "raw": unit.max_hp * 0.16 * ap})
				_add_hit(hits, unit, target, atk * 1.45, true)
			"warrior":
				var main := atk * 1.72
				_add_hit(hits, unit, target, main, true)
				_add_splash(hits, units, unit, target, main * 0.70, false)
			"striker": _add_hit(hits, unit, target, atk * 2.05, true)
			"sniper": _add_hit(hits, unit, target, atk * 2.15, true)
			"caster": _add_splash(hits, units, unit, target, atk * 2.15 * ap, true)
			"support":
				var ally := _lowest_ally(unit, units)
				heals.append({"source_id": unit.id, "source": unit, "target": ally, "raw": ally.max_hp * 0.15 * ap})
				_add_hit(hits, unit, target, atk * 1.15 * ap, true)


func _retarget(unit: Dictionary, primary: Dictionary, units: Array[Dictionary], reach: int, skill: bool,
		predicted_damage: Dictionary, predicted_shields: Dictionary) -> Dictionary:
	var taunt := _skills.taunt_target(unit)
	if taunt != 0:
		for foe in units:
			if foe.id == taunt and distance(unit.cell, foe.cell) <= reach:
				return foe
	if not _predicted_lethal(primary, predicted_damage, predicted_shields):
		return primary
	var excluded := {}
	for foe in units:
		if foe.side != unit.side and _predicted_lethal(foe, predicted_damage, predicted_shields):
			excluded[foe.id] = true
	var alternative := _pick_target(unit, units, reach, excluded)
	if alternative.is_empty():
		return primary
	return _skill_primary(unit, alternative, units, reach, excluded) if skill else alternative


func _predicted_lethal(target: Dictionary, predicted_damage: Dictionary, predicted_shields: Dictionary) -> bool:
	var damage: Vector2 = predicted_damage.get(target.id, Vector2.ZERO)
	var shield := float(predicted_shields.get(target.id, target.shield))
	return maxf(0.0, damage.x - shield) + damage.y >= float(target.hp)


func _predict_hit(hit: Dictionary, overdrive: float, predicted_damage: Dictionary, predicted_shields: Dictionary) -> void:
	var source: Dictionary = hit.source
	var target: Dictionary = hit.target
	if source.side == target.side or float(hit.raw) <= 0.0:
		return
	# Normal damage spends shields first. The second component bypasses shields.
	var committed: Vector2 = predicted_damage.get(target.id, Vector2.ZERO)
	if hit.kind == &"execute":
		committed.y = INF
		predicted_damage[target.id] = committed
		return
	var shielded := committed.x < float(predicted_shields.get(target.id, target.shield))
	var expected := 1.0 if hit.skill else 1.0 - minf(DODGE_CAP, float(target.dodge))
	var scaled := _scaled_hit(hit, overdrive, shielded)
	var incoming := _mitigated_hit(hit, scaled) * expected
	var share := _skills.sharing_for(target)
	if not share.is_empty():
		var transferred: float = incoming * share.fraction
		incoming -= transferred
		var receiver_id: int = share.target.id
		var receiver: Vector2 = predicted_damage.get(receiver_id, Vector2.ZERO)
		receiver.x += transferred
		predicted_damage[receiver_id] = receiver
	if hit.kind in [&"basic", &"skill", &"follow_up"]:
		committed.y += scaled * _skills.mod_value(source, "true_fraction") * expected
	committed.x += incoming
	predicted_damage[target.id] = committed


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
	hits.append({"source_id": source.id, "source": source, "target": target, "raw": raw, "skill": skill, "kind": &"skill" if skill else &"basic"})


func _add_splash(hits: Array[Dictionary], units: Array[Dictionary], source: Dictionary, center: Dictionary, damage: float, include_center: bool) -> void:
	for target in units:
		if target.side != source.side and (include_center or target.id != center.id) and distance(center.cell, target.cell) <= 1:
			_add_hit(hits, source, target, damage, true)


func _resolve(units: Array[Dictionary], script: Dictionary, hits: Array[Dictionary], heals: Array[Dictionary], shields: Array[Dictionary]) -> void:
	# All actions and defensive grants exist before any damage packet is applied.
	var sustain := float(script.overdrive.sustain)
	var killers := {}
	for grant in shields:
		var unit: Dictionary = grant.target
		var raw := float(grant.raw) * sustain * _sustain_bonus(grant.source)
		var amount := maxf(0.0, minf(unit.max_hp * SHIELD_CAP - unit.shield, raw))
		unit.shield += amount
		script.shields.append({"source_id": grant.source_id, "target_id": unit.id, "amount": amount,
			"overshield": maxf(0.0, raw - amount)})
	var reactions: Array[Dictionary] = []
	for hit in hits:
		_resolve_hit(hit, script, killers, heals, reactions)
	for hit in reactions:
		_resolve_hit(hit, script, killers, heals, [])
	for heal in heals:
		_heal(heal.source, heal.target, heal.raw, script, heal.get("vfx_kind", &"other"))
		if heal.has("vfx_drain") and script.heals.back().amount>0.0:
			script.heals.back()["vfx_drain"]=heal.vfx_drain
	for unit in units:
		var p: Dictionary = unit.skill.get("parameters", {})
		if p.has("recovery_below") and not unit.recovered and unit.hp / unit.max_hp < p.recovery_below:
			unit.recovered = true
			_heal(unit, unit, unit.max_hp * p.recovery, script, &"self_recovery")
	var deaths := _mark_deaths(units, script, killers)
	while not deaths.is_empty():
		for source in deaths:
			var fraction := float(source.bonuses.get("ally_death_splash_hp_fraction", 0.0))
			if fraction <= 0.0:
				continue
			for target in units:
				if target.alive and target.side != source.side and distance(source.cell, target.cell) <= 1:
					_resolve_hit({"source_id": source.id, "source": source, "target": target, "raw": source.max_hp * fraction, "skill": true, "kind": &"death_splash"}, script, killers, [], [])
		deaths = _mark_deaths(units, script, killers)
	if _first_death_tick == 0 and not script.deaths.is_empty():
		_first_death_tick = tick
		# Opposing deaths in the same synchronous Tick contest first kill.
		var allied := false
		var opposing := false
		for dead in script.deaths:
			allied = allied or dead.side == &"player"
			opposing = opposing or dead.side == &"enemy"
		if opposing != allied:
			_first_kill_side = &"player" if opposing else &"enemy"
	_skills.finish_effects(units, script, killers)


func _sustain_bonus(source: Dictionary) -> float:
	return 1.0 + float(source.bonuses.get("healing_and_shield_add", 0.0))


func _heal(source: Dictionary, unit: Dictionary, raw: float, script: Dictionary, cue_kind: StringName) -> void:
	var effective_raw := raw * float(script.overdrive.sustain) * _sustain_bonus(source)
	var amount := minf(unit.max_hp - unit.hp, effective_raw)
	unit.hp += amount
	script.heals.append({"source_id": source.id, "target_id": unit.id, "amount": amount,
		"overheal": maxf(0.0, effective_raw - amount), "vfx_kind": cue_kind})


func _resolve_hit(hit: Dictionary, script: Dictionary, killers: Dictionary, heals: Array[Dictionary], reactions: Array[Dictionary]) -> void:
	var unit: Dictionary = hit.target
	var source: Dictionary = hit.source
	var kind: StringName = hit.kind
	var dodged := not bool(hit.skill) and _rng.randf() < minf(DODGE_CAP, float(unit.dodge))
	var decoy: bool = not hit.skill and not dodged and _skills.consume_decoy(unit, script)
	var raw := float(hit.raw)
	var options: Dictionary = hit.get("options", {})
	if dodged or decoy:
		var avoided := _mitigated_hit(hit, _scaled_hit(hit, float(script.overdrive.damage), unit.shield > 0.0))
		_damage_packet(hit, unit, 0.0, script, killers, false, 0.0, dodged, decoy, avoided)
		if decoy:
			# consume_decoy just appended this exact expiration; never guess by proximity.
			var removal: Dictionary = script.summons.back()
			var packet: Dictionary = script.damages.back()
			packet["vfx_decoy_id"] = removal.id
			packet["vfx_decoy_cell"] = removal.cell
		return
	if kind == &"execute" or kind == &"hp_cost":
		var amount := maxf(0.0, float(unit.hp)) if kind == &"execute" else clampf(float(unit.hp) - 1.0, 0.0, raw)
		_damage_packet(hit, unit, amount, script, killers, true)
		return
	var scaled := _scaled_hit(hit, float(script.overdrive.damage), unit.shield > 0.0)
	var incoming := _mitigated_hit(hit, scaled)
	var mitigated := maxf(0.0, scaled - incoming)
	var share := _skills.sharing_for(unit)
	if not share.is_empty():
		var transferred: float = incoming * share.fraction
		incoming -= transferred
		_damage_packet(hit, share.target, transferred, script, killers, false)
		script.buffs.append({"kind": &"damage_share", "source_id": unit.id, "target_id": share.target.id, "amount": transferred,
			"vfx_origin":share.target.id})
	var before_hp := maxf(0.0, float(unit.hp))
	var before_shield := float(unit.shield)
	var retaliate := _skills.mod_value(unit, "retaliate")
	var actual := _damage_packet(hit, unit, incoming, script, killers, false, mitigated)
	var direct := kind in [&"basic", &"skill", &"follow_up"]
	if options.has("vfx_summon"):
		script.damages.back()["vfx_summon"] = options.vfx_summon
	if kind in [&"dot", &"detonate"]:
		if options.get("vfx_effect",&"")!=&"":
			script.damages.back()["vfx_effect"] = options.vfx_effect
		if kind==&"detonate" or options.get("vfx_effect",&"")!=&"":
			script.damages.back()["vfx_id"] = options.get("layer_id",0)
			script.damages.back()["vfx_owner"] = options.get("vfx_owner",source.id)
		script.dots.append({"kind": kind, "source_id": source.id, "target_id": unit.id, "side": unit.side,
			"amount": actual, "layer_id": options.get("layer_id", 0)})
	if direct:
		var true_damage := scaled * _skills.mod_value(source, "true_fraction")
		if true_damage > 0.0:
			_damage_packet(hit, unit, true_damage, script, killers, true)
			if script.has("vfx_opening"):
				var providers := _skills.plum_providers(source.id)
				if not providers.is_empty():
					script.damages.back()["vfx_plum"]=providers
		if incoming > 0.0:
			var extra := _skills.on_hit(source, unit, script)
			if extra > 0.0:
				reactions.append({"source_id": source.id, "source": source, "target": unit, "raw": extra, "skill": true, "kind": &"enchanted_hit"})
		if retaliate > 0.0 and before_shield > float(unit.shield):
			reactions.append({"source_id": unit.id, "source": unit, "target": source, "raw": _skills.attack(unit) * retaliate, "skill": true, "kind": &"retaliation"})
	var stolen := (before_hp - maxf(0.0, float(unit.hp))) * float(options.get("lifesteal", 0.0))
	if stolen > 0.0:
		heals.append({"source_id": source.id, "source": source, "target": source, "raw": stolen, "vfx_kind": &"lifesteal"})
		if script.has("vfx_opening") and source.char_id==&"firefly":
			heals.back()["vfx_drain"]=unit.id


func _scaled_hit(hit: Dictionary, overdrive: float, shielded: bool) -> float:
	var source: Dictionary = hit.source
	var kind: StringName = hit.kind
	var bonus := float(source.bonuses.get("damage_add", 0.0)) + _skills.mod_value(source, "damage_add")
	if hit.skill and kind != &"death_splash":
		bonus += float(source.bonuses.get("skill_and_dot_damage_add", 0.0))
		if kind not in [&"dot", &"detonate"]:
			bonus += float(source.bonuses.get("skill_damage_add", 0.0))
	var raw := float(hit.raw)
	if shielded:
		raw *= 1.0 + float(hit.get("options", {}).get("shielded_bonus", 0.0))
	return raw * (1.0 + bonus) * overdrive


func _mitigated_hit(hit: Dictionary, scaled: float) -> float:
	var unit: Dictionary = hit.target
	var reduction := clampf(float(unit.reduction) - _skills.mod_value(unit, "reduction_subtract"), -1.0, 0.95)
	reduction -= maxf(0.0, reduction) * float(hit.get("options", {}).get("armor_pierce", 0.0))
	return scaled * (1.0 - reduction) * (1.0 + _skills.mod_value(unit, "vulnerability"))


func _damage_packet(hit: Dictionary, unit: Dictionary, incoming: float, script: Dictionary, killers: Dictionary,
		bypass: bool, mitigated := 0.0, dodged := false, decoy := false, avoided := 0.0) -> float:
	var shield_before := float(unit.shield)
	var absorbed := 0.0 if bypass else minf(unit.shield, incoming)
	var damage := incoming - absorbed
	unit.shield -= absorbed
	if absorbed > 0.0 and unit.shield <= 0.0:
		_skills.break_shield(unit)
	var before: float = unit.hp
	unit.hp -= damage
	if before > 0.0 and unit.hp <= 0.0:
		killers[unit.id] = hit.source_id
	script.damages.append({"source_id": hit.source_id, "target_id": unit.id, "amount": damage,
		"absorbed": absorbed, "dodged": dodged, "skill": hit.skill, "kind": hit.kind,
		"mitigated": mitigated, "avoided": avoided, "decoy": decoy,
		"overkill": maxf(0.0, damage - maxf(0.0, before)),
		"vfx_shield_before": shield_before, "vfx_shield_after": float(unit.shield),
		"vfx_redirected": int(hit.target.id) != int(unit.id), "vfx_bypass": bypass,
		"vfx_critical": hit.get("options", {}).get("vfx_critical", false),
		"vfx_piercing": float(hit.get("options", {}).get("armor_pierce",0.0)) > 0.0})
	return damage


func _mark_deaths(units: Array[Dictionary], script: Dictionary, killers: Dictionary) -> Array[Dictionary]:
	var deaths: Array[Dictionary] = []
	for unit in units:
		if unit.alive and unit.hp <= 0.0:
			unit.hp = 0.0
			unit.alive = false
			deaths.append(unit)
			script.deaths.append({"unit_id": unit.id, "cell": unit.cell, "side": unit.side,
				"killer_id": int(killers.get(unit.id, 0))})
	return deaths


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


func _new_script() -> Dictionary:
	return {
		"tick": tick, "overdrive": overdrive_at(tick), "moves": [], "actions": [],
		"damages": [], "heals": [], "shields": [], "deaths": [], "dots": [], "buffs": [], "summons": [],
		"vfx_shapes": [], "vfx_meters": [],
	}


func _script_for_state() -> Dictionary:
	var script := _new_script()
	_write_outcome(script)
	return script


func _write_outcome(script: Dictionary) -> void:
	var kills := 0
	for unit in _units:
		if unit.side == &"enemy" and not unit.alive:
			kills += 1
	var alive := _alive_counts()
	var player_deaths := 0
	for unit in _units:
		player_deaths += int(unit.side == &"player" and not unit.alive)
	var rewards := faction_rewards(_player_factions, winner == &"player", _savings, kills, player_deaths, _first_kill_side == &"player") if finished else {"gold": 0, "free_refreshes": 0, "details": []}
	var enemy_rewards := {}
	if finished and _catalog.enemy_receives_faction_economy:
		enemy_rewards = faction_rewards(_enemy_factions, winner == &"enemy", 0, player_deaths, kills, _first_kill_side == &"enemy")
	script.merge({
		"finished": finished, "winner": winner, "enemies_defeated": kills, "bounty_gold": bounty_for(kills),
		"player_alive": alive.x, "enemy_alive": alive.y, "units": get_units(),
		"player_deaths": player_deaths, "first_kill_by_player": _first_kill_side == &"player", "won": winner == &"player",
		"faction_gold": rewards.gold, "faction_free_refreshes": rewards.free_refreshes, "faction_rewards": rewards,
		"enemy_faction_rewards": enemy_rewards, "turrets": _skills.get_turrets(),
	}, true)
	if finished:
		script.post_battle_roster = _build_post_battle_roster()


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