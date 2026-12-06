extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const PEERS := {
	"faruzan": ["herta", "black_swan"],
	"ruan_mei": ["ganyu", "eula"],
	"mona": ["herta", "black_swan"],
	"nicole": ["ningguang"],
	"fu_xuan": ["firefly"],
	"furina": ["ganyu", "eula"],
	"yukong": ["fischl"],
	"bronya": ["zhu_yuan"],
	"xianyun": ["kokomi"],
}
const FORMATION := [
	Vector2i(4, 4), Vector2i(5, 4), Vector2i(3, 4), Vector2i(6, 4),
	Vector2i(4, 3), Vector2i(5, 3), Vector2i(3, 2), Vector2i(6, 2),
]
const CENTER_BACK := Vector2i(5, 2)
const TRIALS_PER_SIZE := 24

var _catalog := CATALOG.new()
var _passes := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "catalog loads"):
		_test_tick_three_modifiers()
		_test_share_and_prediction()
		_test_deferred_statuses()
		_benchmark()
	print("Same-Tick skills and balance: %d/%d PASS" % [_passes, _passes + _failures])
	quit(0 if _failures == 0 else 1)


func _test_tick_three_modifiers() -> void:
	var fp: Dictionary = _catalog.get_skill("faruzan").parameters
	var rp: Dictionary = _catalog.get_skill("ruan_mei").parameters
	var mp: Dictionary = _catalog.get_skill("mona").parameters
	var np: Dictionary = _catalog.get_skill("nicole").parameters
	var furp: Dictionary = _catalog.get_skill("furina").parameters
	var yp: Dictionary = _catalog.get_skill("yukong").parameters
	var bp: Dictionary = _catalog.get_skill("bronya").parameters
	var xp: Dictionary = _catalog.get_skill("xianyun").parameters
	var factors := {
		"faruzan": 100.0 * 1.7 * (1.2 + float(fp.ap_add)) * (1.0 + float(fp.reduction_subtract)),
		"ruan_mei": 100.0 * (1.0 + float(rp.attack_add)) * 1.7 * (1.2 + float(rp.ap_add)) * (1.0 + float(rp.true_fraction)),
		"mona": 100.0 * 1.7 * 1.2 * 0.8 * (1.0 + float(mp.vulnerability)),
		"nicole": 100.0 * 1.7 * 1.2 * (1.0 - (0.2 - float(np.reduction_subtract))),
		"furina": 100.0 * 1.7 * 1.2 * (1.0 + float(furp.damage_add) + float(furp.activity_gain) * 4.0),
		"yukong": 100.0 * (1.0 + float(yp.attack_add)) * 1.7 * 1.2,
		"bronya": 100.0 * (1.0 + float(bp.attack_add)) * 1.7 * 1.2,
		"xianyun": 100.0 * 1.25 * (1.0 + float(xp.attack_add)),
	}
	for buffer in factors:
		for order in [[1, 2, -1, -2], [-2, 2, 1, -1]]:
			var ally := "noelle" if buffer == "xianyun" else "ningguang"
			var e := _fixture(ally, buffer)
			_unit(e, 1).cd = 0
			_unit(e, 2).cd = 0
			if buffer in ["mona", "nicole"]:
				_unit(e, -1).reduction = 0.2
				_unit(e, -2).reduction = 0.2
			if buffer == "furina":
				_unit(e, 2).activity = 4
			var result := _ordered_wave(e, order)
			_check(is_equal_approx(_damage_from(result, 1, -1), factors[buffer]),
				"%s modifies the ally's Tick-3 cast with order %s" % [buffer, order])
			if buffer in ["mona", "nicole", "faruzan"]:
				var key := "vulnerability" if buffer == "mona" else "reduction_subtract"
				var expected := {"mona": float(mp.vulnerability), "nicole": float(np.reduction_subtract), "faruzan": float(fp.reduction_subtract)}
				_check(is_equal_approx(e._skills.mod_value(_unit(e, -2), key), expected[buffer])
					and _has_status(result, 2, -2, &"debuff", 3, int(_unit(e, 2).skill.parameters.duration) + 2),
					"%s commits its entire area on Tick 3 with the correct duration" % buffer)
			if buffer == "yukong":
				_check(is_equal_approx(e._skills.mod_value(_unit(e, 1), "crit_chance"), float(yp.crit_chance)), "Yukong's critical chance is live on Tick 3")
			if buffer == "xianyun":
				_check(is_zero_approx(e._skills.mod_value(_unit(e, 1), "move_add")), "Xianyun's move bonus waits for the next movement pass")
	effect_retains_rank()


func effect_retains_rank() -> void:
	# Tingyun's carry selection uses the pre-cast attack snapshot even next to a new attack buff.
	for order in [[1, 2, 3, 4, -1], [4, 3, 2, 1, -1]]:
		var e := ENGINE.new(_catalog)
		e.start_battle([
			_row("noelle", 1, Vector2i(3, 4)), _row("ningguang", 2, Vector2i(4, 4)),
			_row("tingyun", 3, Vector2i(5, 4)), _row("xianyun", 4, Vector2i(6, 4)),
		], [_row("layla", -1, Vector2i(4, 5))], 18)
		for id in order:
			var unit := _unit(e, id)
			unit.cd = 0 if id >= 3 else 8
			unit.dodge = 0.0
		_unit(e, 1).atk = 90.0
		_unit(e, 2).atk = 100.0
		_unit(e, 4).atk = 60.0
		var result := _ordered_wave(e, order)
		_check(result.buffs.any(func(event: Dictionary) -> bool:
			return event.kind == &"cd" and event.source_id == 3 and event.target_id == 2 and event.next_tick == 4),
			"recipient selection ignores newly committed attack buffs regardless of order")


func _test_share_and_prediction() -> void:
	var share_fraction := float(_catalog.get_skill("fu_xuan").parameters.share)
	for order in [[-1, 1, 2, -2], [2, -2, 1, -1]]:
		var e := _fixture("noelle", "fu_xuan")
		_unit(e, 1).hp = 700.0
		_unit(e, 2).cd = 0
		_unit(e, -1).atk = 100.0
		_unit(e, -1).range = 1
		_unit(e, 1).reduction = 0.2
		var result := _ordered_wave(e, order)
		_check(result.buffs.any(func(event: Dictionary) -> bool:
			return (event.kind == &"damage_share" and event.source_id == 1 and event.target_id == 2
				and is_equal_approx(float(event.amount), 80.0 * share_fraction))),
			"Fu Xuan transfers configured share even when the enemy queues its attack first")
		_check(_has_status(result, 2, 1, &"share", 3, 5), "share spans the current Tick plus the next two")

	for debuffer in ["mona", "nicole"]:
		var e := ENGINE.new(_catalog)
		e.start_battle([
			_row("fischl", 1, Vector2i(3, 4)), _row("fischl", 2, Vector2i(4, 4)), _row(debuffer, 3, Vector2i(5, 4)),
		], [_row("layla", -1, Vector2i(4, 5)), _row("caesar", -2, Vector2i(5, 5))], 11)
		for unit in e._units:
			unit.move = 0
			unit.cd = 0 if unit.id == 3 else 12
			unit.atk = 100.0 if unit.id in [1, 2, 3] else 0.0
			unit.reduction = 0.2
			unit.dodge = 0.0
			unit.shield = 0.0
		_unit(e, -1).hp = 90.0
		var result := _ordered_wave(e, [1, 2, 3, -1, -2])
		_check(_target(result, 1) == -1 and _target(result, 2) == -2 and _target(result, 3) == -1,
			"%s lets earlier predictions split fire while keeping its committed debuff center" % debuffer)


func _test_deferred_statuses() -> void:
	for caster in ["raiden_shogun", "huahuo"]:
		var e := _fixture("fischl", caster)
		_unit(e, 1).cd = 2
		_unit(e, 1).atk = 130.0
		_unit(e, 2).cd = 0
		var result := _ordered_wave(e, [1, 2, -1, -2])
		var first := _actions(result, 1)
		_check(first.size() == 1 and first[0].kind == &"basic" and _unit(e, 1).cd == 2 and result.buffs.any(func(event: Dictionary) -> bool:
			return event.kind == &"cd" and event.source_id == 2 and event.target_id == 1 and event.next_tick == 4),
			"%s cannot reduce or reset cooldown on its casting Tick" % caster)
		var next := _actions(e.step_tick(), 1)
		_check(next.size() == 1 and next[0].kind == &"skill", "%s enables just one cast on Tick 4" % caster)
	var e := _fixture("noelle", "stelle")
	_unit(e, 2).cd = 0
	var result := _ordered_wave(e, [2, 1, -1, -2])
	_check(_has_status(result, 2, -1, &"taunt", 4, 4) and e._skills.taunt_target(_unit(e, -1)) == 0,
		"Stelle's taunt is absent on Tick 3")
	_check(_target(e.step_tick(), -1) == 2, "taunt forces targeting on Tick 4")
	e = _fixture("noelle", "miyabi")
	_unit(e, 2).cd = 0
	result = _ordered_wave(e, [2, 1, -1, -2])
	_check(not _actions(result, -1).is_empty() and _has_status(result, 2, -1, &"debuff", 4, 4)
		and is_zero_approx(e._skills.mod_value(_unit(e, -1), "frozen")), "freeze neither cancels nor marks a Tick-3 action")
	_check(_actions(e.step_tick(), -1).is_empty(), "freeze suppresses action on Tick 4")
	e = _fixture("noelle", "kafka")
	_unit(e, 2).cd = 0
	result = _ordered_wave(e, [2, 1, -1, -2])
	_check(_has_status(result, 2, -1, &"dot", 4, 6) and result.dots.size() == 1 and result.dots[0].kind == &"detonate",
		"Kafka detonates her newly queued layer immediately while regular damage waits")
	var later := e.step_tick()
	_check(later.dots.any(func(event: Dictionary) -> bool: return event.kind == &"dot" and event.source_id == 2),
		"Kafka's regular DOT first pulses on Tick 4")
	e = _fixture("noelle", "yanagi")
	_unit(e, 2).cd = 0
	result = _ordered_wave(e, [1, 2, -1, -2])
	_check(_has_status(result, 1, -1, &"dot", 4, 5) and result.dots.is_empty(),
		"Yanagi enables an earlier attack to apply DOT now and damage begins next Tick")


func _fixture(ally: String, buffer: String) -> ENGINE:
	var e := ENGINE.new(_catalog)
	e.start_battle([_row(ally, 1, Vector2i(4, 4)), _row(buffer, 2, Vector2i(5, 4))],
		[_row("layla", -1, Vector2i(4, 5)), _row("caesar", -2, Vector2i(5, 5))], 200)
	for unit in e._units:
		unit.cd = 20
		unit.atk = 100.0 if unit.id > 0 else 0.0
		unit.shield = 0.0
		unit.dodge = 0.0
		unit.reduction = 0.0
		unit.move = 0
		unit.max_hp = 4000.0
		unit.hp = 3000.0 if unit.id != -2 else 3500.0
	return e


func _ordered_wave(e: ENGINE, order: Array) -> Dictionary:
	e.tick = 3
	var result := e._new_script()
	e._skills.begin_tick(e.tick, result)
	var acting: Array[Dictionary] = []
	for id in order:
		acting.append(_unit(e, id))
	var hits: Array[Dictionary] = []
	var heals: Array[Dictionary] = []
	var shields: Array[Dictionary] = []
	e._collect_actions(acting, {}, result, hits, heals, shields)
	e._resolve(acting, result, hits, heals, shields)
	return result


func _unit(e: ENGINE, id: int) -> Dictionary:
	for unit in e._units:
		if unit.id == id:
			return unit
	return {}


func _damage_from(tick: Dictionary, source: int, target: int) -> float:
	var amount := 0.0
	for hit in tick.damages:
		if hit.source_id == source and hit.target_id == target:
			amount += float(hit.amount) + float(hit.absorbed)
	return amount


func _has_status(tick: Dictionary, source: int, target: int, kind: StringName, start: int, end: int) -> bool:
	return tick.buffs.any(func(event: Dictionary) -> bool:
		return (event.kind == kind and event.source_id == source and event.target_id == target
			and event.get("start_tick") == start and event.get("end_tick") == end))


func _actions(tick: Dictionary, id: int) -> Array:
	return tick.actions.filter(func(action: Dictionary) -> bool: return action.unit_id == id)


func _target(tick: Dictionary, id: int) -> int:
	var entries := _actions(tick, id)
	return int(entries[0].target_id) if not entries.is_empty() else 0


func _benchmark() -> void:
	var engine := ENGINE.new(_catalog)
	var pool := _catalog.get_units().filter(func(unit: Dictionary) -> bool:
		return not PEERS.has(unit.char_id) and unit.skill_archetype != "buff_tempo")
	for focus in PEERS:
		var rng := RandomNumberGenerator.new()
		rng.seed = 602406
		var wins := 0
		var ticks := 0
		var battles := 0
		var opponents: Array = PEERS[focus]
		for size in [5, 7]:
			for trial in TRIALS_PER_SIZE:
				var peer: String = opponents[trial % opponents.size()]
				var shell := _draft_shell(pool, size - 1, focus, peer, rng)
				var rank := 1 if trial % 3 == 0 else 2
				var focus_team := _formation(shell, focus, rank)
				var peer_team := _formation(shell, peer, rank)
				var seed := rng.randi()
				for swap in [false, true]:
					var blue := peer_team if swap else focus_team
					var red := focus_team if swap else peer_team
					if not engine.start_battle(blue, _mirror(red), seed):
						_check(false, "valid matched deployment for " + focus)
						continue
					while not engine.finished and engine.tick < ENGINE.MAX_TICKS:
						engine.step_tick()
					wins += int(engine.winner == (&"enemy" if swap else &"player"))
					ticks += engine.tick
					battles += int(engine.finished)
		var focus_data := _catalog.get_unit(focus)
		_check(battles == TRIALS_PER_SIZE * 4 and opponents.all(func(id: String) -> bool:
			return _catalog.get_unit(id).cost == focus_data.cost), "96 completed equal-cost battles for " + focus)
		if battles > 0:
			print("Target balance %s | n=%d wins=%d rate=%.2f%% avg_ticks=%.3f peers=%s" % [
				focus, battles, wins, 100.0 * float(wins) / battles, float(ticks) / battles, ", ".join(opponents),
			])


func _draft_shell(pool: Array, count: int, focus: String, peer: String, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var used := {}
	var faction_counts := {}
	var class_counts := {}
	var focus_data := _catalog.get_unit(focus)
	var peer_data := _catalog.get_unit(peer)
	var faction_ids := [focus_data.faction_id, peer_data.faction_id]
	var class_ids := [focus_data.class_id, peer_data.class_id]
	for i in count:
		var front := i < 2
		var candidates := pool.filter(func(unit: Dictionary) -> bool:
			return (unit.char_id != peer and not used.has(unit.char_id) and (unit.class_id not in ENGINE.BACKLINE) == front
				and (unit.faction_id not in faction_ids or int(faction_counts.get(unit.faction_id, 0)) < 1)
				and (unit.class_id not in class_ids or int(class_counts.get(unit.class_id, 0)) < 1)))
		# The fixture reserves two frontliners and at least two backliners.
		assert(not candidates.is_empty())
		var unit: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
		used[unit.char_id] = true
		faction_counts[unit.faction_id] = int(faction_counts.get(unit.faction_id, 0)) + 1
		class_counts[unit.class_id] = int(class_counts.get(unit.class_id, 0)) + 1
		result.append({"char_id": unit.char_id, "star": 1 + int(i % 3 != 1)})
	return result


func _formation(shell: Array[Dictionary], focus: String, rank: int) -> Array[Dictionary]:
	var team: Array[Dictionary] = []
	var front: bool = _catalog.get_unit(focus).class_id not in ENGINE.BACKLINE
	var focus_cell: Vector2i = FORMATION[0] if front else CENTER_BACK
	team.append(_row(focus, 1, focus_cell, rank))
	for i in shell.size():
		var cell: Vector2i
		if i < 2:
			cell = FORMATION[i + int(front)]
		else:
			cell = FORMATION[i + 2]
		team.append(_row(shell[i].char_id, i + 2, cell, shell[i].star))
	return team


func _mirror(team: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in team:
		result.append(_row(unit.char_id, -unit.instance_id, Vector2i(9 - unit.x, 9 - unit.y), unit.star))
	return result


func _row(id: String, instance: int, cell: Vector2i, star := 1) -> Dictionary:
	return {"char_id": id, "instance_id": instance, "x": cell.x, "y": cell.y, "star": star}


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passes += 1
	else:
		_failures += 1
		print("FAIL: ", label)
	return ok
