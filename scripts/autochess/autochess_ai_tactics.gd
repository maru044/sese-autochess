extends RefCounted
## Generates legal enemy formations and ranks a small shortlist with isolated battles.

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const MODES := ["compact", "spread", "guard", "flank"]
const CENTRE := [4, 5, 3, 6, 2, 7, 1, 8, 0, 9]
const SPREAD := [2, 7, 0, 9, 4, 5, 1, 8, 3, 6]

var trials_run := 0
var _catalog: CATALOG
var _reference_engine: ENGINE
var _unit_cache: Dictionary = {}
var _skill_cache: Dictionary = {}


func _init(catalog: CATALOG) -> void:
	_catalog = catalog
	_reference_engine = ENGINE.new(_catalog)



func references(day: int, yesterday: Array[Dictionary], forecast := false) -> Array[Array]:
	var scenarios: Array[Array] = []
	if not yesterday.is_empty():
		scenarios.append(yesterday)
		if forecast:
			scenarios.append(_project_opening(day, yesterday))
	var wave := as_side(_reference_engine.get_wave(day), false)
	if not wave.is_empty():
		if not yesterday.is_empty():
			wave.resize(mini(wave.size(), yesterday.size() + 1))
		scenarios.append(wave)
	if not forecast or yesterday.is_empty():
		var alternative := as_side(yesterday if not yesterday.is_empty() else _reference_engine.get_wave(maxi(2, day - 1)), false)
		if not alternative.is_empty():
			for row: Dictionary in alternative:
				row.x = 9 - int(row.x)
			scenarios.insert(1 if not yesterday.is_empty() else scenarios.size(), alternative)
	return scenarios


func _project_opening(day: int, yesterday: Array[Dictionary]) -> Array[Dictionary]:
	var expected := clampi(3 + ceili(float(day) / 2.0), 3, 9)
	var projected := as_side(yesterday, false)
	var anchor := {}
	var best := -INF
	var used := {}
	for row: Dictionary in projected:
		var cell := Vector2i(row.x, row.y)
		used[cell] = true
		var cfg := _unit(str(row.char_id))
		var score := (4.0 - float(cfg.cost)) * 0.27 + int(row.star == 1) * 0.45
		score += 0.38 if cfg.class_id in ["sniper", "caster", "defender"] else 0.0
		if score > best:
			anchor = row
			best = score
	if anchor.is_empty():
		return projected
	if projected.size() >= expected:
		if int(anchor.star) == 1 and day >= 4:
			anchor.star = 2
		return projected
	# One credible reinforcement from the observed composition, limited to one
	# extra legal cell. It never reads the actual player's current treasury or shop.
	var x := int(anchor.x)
	var y := int(anchor.y)
	for col: int in _columns(x):
		if not used.has(Vector2i(col, y)):
			projected.append({"char_id": anchor.char_id, "star": 1,
				"instance_id": projected.size() + 1, "x": col, "y": y})
			break
	return projected


func formations(line: Array, rating: float, scenarios: Array[Array]) -> Array[Dictionary]:
	var plans: Array[Dictionary] = []
	for mode: String in MODES:
		var target := _enemy_core(scenarios[0]) if not scenarios.is_empty() else Vector2i(4, 1)
		var wave := _layout(line, mode, target.x)
		var score := _scenario_score(wave, scenarios, mode)
		if mode == "flank":
			var other := _layout(line, mode, 9 - target.x)
			var other_score := _scenario_score(other, scenarios, mode)
			if other_score > score:
				wave = other
				score = other_score
		plans.append({"name": mode, "line": line, "wave": wave, "score": rating * 2.1 + score})
	return plans


func _scenario_score(wave: Array[Dictionary], scenarios: Array[Array], mode: String) -> float:
	var score := 0.0
	for i in scenarios.size():
		score += (1.7 if i == 0 else 1.0) * _position_score(wave, scenarios[i], mode)
	return score / maxf(1.0, scenarios.size() + 0.7)


func _layout(line: Array, mode: String, target_x: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var used := {}
	var anchor := clampi(target_x, 2, 7) if mode in ["guard", "flank"] else 4
	for row: Dictionary in line:
		var role := str(_unit(str(row.char_id)).class_id)
		var y := 7
		var center := anchor
		var order: Array = CENTRE
		match role:
			"defender", "warrior":
				y = 5
			"striker":
				y = 6 if mode in ["spread", "guard"] else 5
				center = target_x if mode == "flank" else (1 if target_x < 5 else 8)
			"sniper":
				y = 8
		if mode == "spread":
			order = SPREAD
		elif mode in ["guard", "flank"] or role == "striker":
			order = _columns(center)
		var index := 0
		var x := int(order[index])
		while used.has(Vector2i(x, y)):
			index += 1
			x = int(order[index])
		used[Vector2i(x, y)] = true
		result.append({"char_id": str(row.char_id), "star": int(row.star),
			"instance_id": -1 - result.size(), "x": x, "y": y})
	return result


static func _columns(center: int) -> Array[int]:
	var order: Array[int] = [center]
	for delta in range(1, 10):
		if center + delta < 10:
			order.append(center + delta)
		if center - delta >= 0:
			order.append(center - delta)
	return order


func _enemy_core(opponent: Array) -> Vector2i:
	var best := -INF
	var cell := Vector2i(4, 1)
	for row: Dictionary in opponent:
		var cfg := _unit(str(row.char_id))
		var score := float(row.star) + float(cfg.cost) * 0.26
		score += 1.6 if str(cfg.class_id) in ENGINE.BACKLINE and str(cfg.class_id) != "support" else 0.0
		if score > best:
			best = score
			cell = Vector2i(int(row.x), int(row.y))
	return cell


func _position_score(wave: Array[Dictionary], opponent: Array, mode: String) -> float:
	var score := 0.0
	var friends: Array[Dictionary] = []
	var foes: Array[Dictionary] = []
	for row in wave:
		friends.append(_piece(row))
	for row: Dictionary in opponent:
		foes.append(_piece(row))
	var focus := {}
	for piece in friends:
		var target := _target(piece, foes)
		if not target.is_empty():
			var steps := _reach_ticks(piece, target)
			var threat := 1.0 + 0.25 * float(piece.star - 1)
			var pressure := float(piece.attack) / (130.0 * (1.0 + 0.54 * steps))
			var prior := float(focus.get(target.cell, 0.0))
			focus[target.cell] = prior + pressure
			var effective_hp := float(target.hp) / 900.0
			if prior < effective_hp * 4.0:
				score += 0.24 * pressure * minf(prior, effective_hp * 4.0) / effective_hp
			score -= 0.29 * steps * threat
			if piece.role == "striker" and target.role in ENGINE.BACKLINE:
				score += 0.42 * threat
		if int(piece.ally_radius) > 0:
			var nearby := 0
			for other in friends:
				if other != piece and ENGINE.distance(piece.cell, other.cell) <= int(piece.ally_radius):
					nearby += 1
			score += 0.09 * mini(4, nearby)
	for foe in foes:
		var target := _target(foe, friends)
		if target.is_empty():
			continue
		var steps := _reach_ticks(foe, target)
		var durable: bool = target.role in ["defender", "warrior"]
		score += 0.21 * steps + (0.29 if durable else -0.18 * float(target.star))
		if int(foe.aoe_radius) > 0:
			for other in friends:
				if other != target and ENGINE.distance(target.cell, other.cell) <= int(foe.aoe_radius):
					score -= 0.15 / (1.0 + 0.35 * steps)
	# Equal estimates keep the conventional formation reproducible.
	return score + (0.00001 if mode == "compact" else 0.0)


func _piece(row: Dictionary) -> Dictionary:
	var id := str(row.char_id)
	var cfg := _unit(id)
	if not _skill_cache.has(id):
		_skill_cache[id] = _catalog.get_skill(id)
	var skill: Dictionary = _skill_cache[id]
	var params: Dictionary = skill.get("parameters", {})
	var role := str(cfg.class_id)
	var kind := str(cfg.skill_archetype)
	var aoe := int(params.get("radius", 1)) if kind in ["aoe_blast", "line_cleave", "dot_debuff"] else 0
	var ally_radius := int(params.get("ally_radius", params.get("radius", 0))) if role in ["support", "defender"] else 0
	return {"cell": Vector2i(int(row.x), int(row.y)), "star": int(row.star), "role": role,
		"hp": (float(cfg.base_hp) + float(cfg.base_shield)) * ENGINE.COST_SCALE[int(cfg.cost) - 1] * ENGINE.STAR_HP[int(row.star) - 1],
		"attack": float(cfg.base_atk) * ENGINE.COST_SCALE[int(cfg.cost) - 1] * ENGINE.STAR_ATK[int(row.star) - 1],
		"range": int(cfg.range), "move": int(cfg.move), "aoe_radius": aoe, "ally_radius": ally_radius}


static func _target(piece: Dictionary, targets: Array[Dictionary]) -> Dictionary:
	var best := {}
	var rank := INF
	for target in targets:
		var distance := ENGINE.distance(piece.cell, target.cell)
		var priority := float(distance) + float(target.hp) * 0.00003
		if piece.role == "striker" and distance <= 4 and target.role in ENGINE.BACKLINE:
			priority -= 12.0
		if priority < rank:
			best = target
			rank = priority
	return best


static func _reach_ticks(piece: Dictionary, target: Dictionary) -> float:
	return maxf(0.0, float(ENGINE.distance(piece.cell, target.cell) - int(piece.range))) / maxf(1.0, float(piece.move))




class Trial:
	var wave: Array
	var opponent: Array
	var seed: int
	var mirrored: bool
	var rank := Vector3.ZERO


static func _run_trial(job: Trial, catalog: CATALOG, neighbors: Array[PackedInt32Array]) -> void:
	var engine := ENGINE.new(catalog)
	engine._neighbors = neighbors
	if job.mirrored:
		job.rank = -play(engine, as_side(job.opponent, false, true), as_side(job.wave, true, true), job.seed)
	else:
		job.rank = play(engine, as_side(job.wave, false), as_side(job.opponent, true), job.seed)


func choose(plans: Array[Dictionary], scenarios: Array[Array], trial_limit: int, seed: int) -> Dictionary:
	trials_run = 0
	if plans.is_empty():
		return {}
	if trial_limit < 4 or scenarios.is_empty():
		return plans[0]
	var scenario_count := mini(scenarios.size(), 3 if trial_limit >= 18 else 2)
	var shortlist := _shortlist(plans, floori(float(trial_limit) / (2.0 * scenario_count)))
	var jobs: Array[Trial] = []
	for plan: Dictionary in shortlist:
		for i in scenario_count:
			for mirrored: bool in [false, true]:
				var job := Trial.new()
				job.wave = plan.wave
				job.opponent = scenarios[i]
				job.seed = hash([seed, i])
				job.mirrored = mirrored
				jobs.append(job)
	# Jobs own their engines and output. The loaded catalog and inputs are read-only.
	var catalog := _catalog
	if _reference_engine._neighbors.is_empty():
		_reference_engine._build_neighbors()
	var neighbors := _reference_engine._neighbors
	var work := WorkerThreadPool.add_group_task(func(i: int): _run_trial(jobs[i], catalog, neighbors), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(work)
	trials_run = jobs.size()
	var best_index := 0
	var best_rank := Vector3(-INF, -INF, -INF)
	for index in shortlist.size():
		var rank := Vector3.ZERO
		for i in scenario_count:
			var j := 2 * (index * scenario_count + i)
			rank += (jobs[j].rank + jobs[j + 1].rank) * (1.5 if i == 0 else (1.0 if i == 1 else 0.75))
		if (rank.x > best_rank.x or (is_equal_approx(rank.x, best_rank.x) and rank.y > best_rank.y)
				or (is_equal_approx(rank.x, best_rank.x) and is_equal_approx(rank.y, best_rank.y) and rank.z > best_rank.z)):
			best_index = index
			best_rank = rank
	return shortlist[best_index]


func _shortlist(plans: Array[Dictionary], limit: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var modes := {}
	var keys := {}
	# Preserve the highest-rated formation of each type and a real alternate lineup when one exists.
	var different: Dictionary = {}
	for plan: Dictionary in plans:
		if plan.line == plans[0].line:
			continue
		if different.is_empty():
			different = plan
		if int(plan.get("offer", -1)) >= 0 and int(plans[0].get("offer", -1)) < 0:
			different = plan
			break
	for plan: Dictionary in plans:
		var key := str(plan.wave)
		if result.size() >= limit or modes.has(plan.name) or keys.has(key):
			continue
		if not different.is_empty() and limit >= 3 and result.size() == limit - 1:
			break
		modes[plan.name] = true
		keys[key] = true
		result.append(plan)
	if not different.is_empty() and result.size() < limit and not keys.has(str(different.wave)):
		result.append(different)
		keys[str(different.wave)] = true
	for plan: Dictionary in plans:
		if result.size() >= limit:
			break
		if not keys.has(str(plan.wave)):
			result.append(plan)
			keys[str(plan.wave)] = true
	return result





static func as_side(rows: Array, enemy: bool, flip_columns := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for row: Dictionary in rows:
		var y := int(row.y)
		var x := 9 - int(row.x) if flip_columns else int(row.x)
		if (y >= 5) != enemy:
			y = 9 - y
		result.append({"char_id": str(row.char_id), "star": int(row.get("star", row.get("stars", 1))),
			"x": x, "y": y, "instance_id": (result.size() + 1) * (-1 if enemy else 1)})
	return result


static func play(engine: ENGINE, player: Array, enemy: Array, seed: int) -> Vector3:
	if not engine.start_battle(player, enemy, 1 if seed == -1 else seed, 0, true):
		return Vector3.ZERO
	return engine.resolve_prediction()


func _unit(id: String) -> Dictionary:
	if not _unit_cache.has(id):
		_unit_cache[id] = _catalog.get_unit(id)
	return _unit_cache[id]
