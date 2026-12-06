extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const VFX := preload("res://scripts/autochess/autochess_battle_vfx.gd")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")
const BATTLES_PER_FACTION := 24

var _catalog := CATALOG.new()
var _passed := 0
var _failed := 0
var _roster: Array[Dictionary]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "validated catalog: " + _catalog.last_error):
		_roster = _catalog.get_units()
		_test_catalog()
		_test_every_cast()
		_test_phase_and_follow_up()
		_test_sustain_and_tempo()
		_test_dots_and_summons()
		_test_battle_batch()
		_test_render_cues()
		await process_frame
	print("Autochess checkpoint 05B: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_catalog() -> void:
	var skills: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG.SKILLS_PATH)).skills
	_check(_roster.size() == 48 and skills.size() == 48, "48 unit rows and 48 custom skills")
	var types := {}
	for row in _roster:
		var skill := _catalog.get_skill(row.char_id)
		_check(_catalog._valid_skill(skill, row.skill_archetype), "valid skill schema for " + row.char_id)
		types[skill.archetype] = true
	_check(types.size() == 8, "all eight archetypes represented")
	var wrong := _catalog.get_skill("yae_miko")
	wrong.parameters.duration = 0
	_check(not _catalog._valid_skill(wrong, "summon_turret"), "reject invalid turret duration")
	var incomplete := skills.duplicate()
	incomplete.erase("himeko")
	_check(not _catalog._index_skills(incomplete), "reject incomplete roster even with valid remaining entries")
	var substituted := skills.duplicate()
	substituted["unregistered"] = substituted.himeko
	substituted.erase("himeko")
	_check(not _catalog._index_skills(substituted), "reject unregistered characters at correct row count")


func _test_every_cast() -> void:
	for row in _roster:
		var id: String = row.char_id
		var engine := _fixture([_row(id, 1, 4, 4), _row("yukong", 2, 5, 4)], [
			_row("firefly", -1, 4, 5), _row("fischl", -2, 5, 5),
		])
		var caster := _unit(engine, 1)
		var enemy := _unit(engine, -1)
		caster.cd = 1
		caster.skill_charge = int(caster.skill.parameters.get("charge_required", 0))
		caster.hp *= 0.65
		_unit(engine, 2).hp *= 0.55
		enemy.shield = 100.0
		var result := engine.step_tick()
		var casts := _filter(result.actions, "unit_id", 1)
		_check(casts.size() == 1 and casts[0].kind == &"skill" and casts[0].get("skill_name") == row.skill_name
			and casts[0].get("skill_archetype") == row.skill_archetype, "custom cast with no fallback for " + id)
		_check(_has_effect(result, 1) and _valid_tick(result), "valid events, shields and positions for " + id)
		var legal := true
		while not engine.finished and engine.tick < ENGINE.MAX_TICKS:
			legal = _valid_tick(engine.step_tick()) and legal
		_check(engine.finished and legal, "terminates within 15 valid Ticks for " + id)


func _test_phase_and_follow_up() -> void:
	var e := _fixture([_row("keqing", 1, 4, 4)], [_row("firefly", -1, 4, 6), _row("firefly", -2, 4, 7)])
	_unit(e, 1).cd = 1
	var first := e.step_tick()
	var jumps := _filter(first.buffs, "kind", &"blink")
	_check(jumps.size() == 1 and jumps[0].cell != Vector2i(4, 7) and _valid_tick(first), "blink reserves a free cell when the preferred tile is blocked")
	e = _fixture([_row("keqing", 1, 0, 4)], [
		_row("firefly", -1, 0, 5), _row("firefly", -2, 0, 6), _row("firefly", -3, 1, 6),
	])
	_unit(e, 1).cd = 1
	first = e.step_tick()
	_check(_filter(first.buffs, "kind", &"blink").is_empty() and _unit(e, 1).cell == Vector2i(0, 4)
		and _has_effect(first, 1), "blocked blink leaves caster in place and still resolves attack")

	e = _fixture([_row("miyabi", 1, 4, 1)], [_row("firefly", -1, 4, 5), _row("fischl", -2, 4, 9)])
	_unit(e, 1).cd = 1
	first = e.step_tick()
	jumps = _filter(first.buffs, "kind", &"blink")
	_check(jumps.size() == 1 and first.actions[0].target_id == -2 and ENGINE.distance(jumps[0].cell, Vector2i(4, 9)) == 1
		and _valid_tick(first), "Miyabi flanks the furthest backline at the board edge")
	e = _fixture([_row("kirara", 1, 4, 4)], [_row("firefly", -1, 4, 5), _row("firefly", -2, 4, 6)])
	_unit(e, 1).cd = 1
	first = e.step_tick()
	_check(_filter(first.buffs, "kind", &"knockback").is_empty() and _unit(e, -1).cell == Vector2i(4, 5),
		"knockback never pushes into an occupied tile")

	e = _fixture([_row("seele", 1, 4, 4), _row("noelle", 2, 3, 4)], [_row("firefly", -1, 4, 5), _row("firefly", -2, 5, 5)])
	_unit(e, 1).cd = 1
	_unit(e, 2).atk = 4000.0
	_unit(e, -1).hp = 550.0
	_unit(e, -1).dodge = 0.0
	first = e.step_tick()
	_check(not _unit(e, -1).alive and _filter(first.buffs, "kind", &"cd_reset").size() == 1 and _unit(e, 1).cd == _unit(e, 1).loop_cd,
		"Seele receives kill assist credit after unified death check")
	var later := e.step_tick()
	_check(_filter(later.damages, "kind", &"follow_up").size() == 1 and _filter(later.actions, "unit_id", 1).size() == 1,
		"Seele adds one next-Tick follow-up without a second active cast")
	_check(_filter(e.step_tick().damages, "kind", &"follow_up").is_empty(), "follow-up expires after the entitled Tick")

	e = _fixture([_row("eula", 1, 4, 4)], [_row("firefly", -1, 4, 5)])
	_unit(e, 1).cd = 1
	var charge := _filter(e.step_tick().buffs, "kind", &"charge")
	var quiet := _filter(e.step_tick().buffs, "kind", &"charge_end")
	var burst := e.step_tick()
	var ended := _filter(burst.buffs, "kind", &"charge_end")
	_check(charge.size() == 1 and quiet.is_empty() and ended.size() == 1 and charge[0].zone_id == ended[0].zone_id
		and _filter(burst.buffs, "kind", &"aoe").size() == 1, "delayed AOE marker resolves its matching zone after two Ticks")


func _test_sustain_and_tempo() -> void:
	var e := _fixture([_row("hutao", 1, 4, 4)], [_row("firefly", -1, 4, 5)])
	_unit(e, 1).cd = 1
	var start: float = _unit(e, 1).max_hp * 0.8
	_unit(e, 1).hp = start
	var result := e.step_tick()
	var costs := _filter(result.damages, "kind", &"hp_cost")
	var healing := _filter(result.heals, "source_id", 1)
	_check(costs.size() == 1 and is_equal_approx(costs[0].amount, start * 0.2) and healing.size() == 1 and healing[0].amount > 0.0,
		"Hu Tao spends 20 percent of current HP and heals from actual HP damage")
	e = _fixture([_row("layla", 1, 4, 4)], [_row("ellen", -1, 4, 5)])
	_unit(e, 1).cd = 1
	_unit(e, -1).atk = 80.0
	_check(_filter(e.step_tick().damages, "kind", &"retaliation").size() == 1, "Layla retaliates when a hit is absorbed")
	e = _fixture([_row("caesar", 1, 4, 4)], [_row("ellen", -1, 4, 5)])
	_unit(e, 1).cd = 1
	e.step_tick()
	_check(is_equal_approx(e._skills.attack(_unit(e, 1)), _unit(e, 1).atk * 1.2), "Caesar buffs attack while the shield is up")
	_unit(e, -1).atk = 3000.0
	e.step_tick()
	_unit(e, 1).shield = 100.0
	_check(is_equal_approx(e._skills.attack(_unit(e, 1)), _unit(e, 1).atk), "broken shield ends Caesar buff even after another grant")
	e = _fixture([_row("yoimiya", 1, 4, 4)], [_row("firefly", -1, 4, 5)])
	_unit(e, 1).cd = 1
	e.step_tick()
	var shots := PackedInt32Array()
	for i in 3:
		shots.append(_filter(e.step_tick().damages, "source_id", 1).size())
	_check(shots == PackedInt32Array([2, 2, 1]), "Yoimiya enhances two future basic attacks, each to two shots")
	e = _fixture([_row("huahuo", 1, 4, 4), _row("tingyun", 2, 3, 4), _row("zhu_yuan", 3, 5, 4)], [_row("firefly", -1, 4, 5)])
	_unit(e, 1).cd = 1
	_unit(e, 2).cd = 1
	_unit(e, 3).atk = 260.0
	_unit(e, 3).cd = 8
	result = e.step_tick()
	var tempo := _filter(result.buffs, "kind", &"cd")
	_check(tempo.size() == 2 and tempo.all(func(buff: Dictionary) -> bool: return buff.target_id == 3 and buff.next_tick == 2)
		and _unit(e, 3).cd == 7, "both support skills defer cooldown and target the same carry")
	result = e.step_tick()
	var carry := _filter(result.actions, "unit_id", 3)
	_check(carry.size() == 1 and carry[0].kind == &"skill" and _filter(result.damages, "kind", &"enchanted_hit").size() == 1,
		"next-Tick reset gives one cast and consumes Tingyun's bonus once")
	e = _fixture([_row("feixiao", 1, 4, 4), _row("zhu_yuan", 2, 3, 4), _row("fischl", 3, 5, 4),
		_row("ganyu", 4, 3, 3), _row("barbara", 5, 5, 3)], [_row("firefly", -1, 4, 5)])
	e.step_tick()
	_check(_unit(e, 1).skill_charge == 4 and _unit(e, 1).cd > 0, "four teammate actions fill Feixiao's charge")
	var chase := _filter(e.step_tick().actions, "unit_id", 1)
	_check(chase.size() == 1 and chase[0].kind == &"skill", "full charge grants Feixiao one cast on the next Tick")


func _test_dots_and_summons() -> void:
	var e := _fixture([_row("black_swan", 1, 4, 4), _row("kafka", 2, 3, 4), _row("kafka", 3, 5, 4)], [
		_row("firefly", -1, 4, 5), _row("caesar", -2, 5, 5),
	])
	_unit(e, 1).cd = 1
	_check(_filter(e.step_tick().buffs, "kind", &"dot").size() == 2, "Black Swan applies an area DOT")
	_unit(e, 2).atk = 110.0
	_unit(e, 3).atk = 110.0
	_unit(e, 2).cd = 1
	_unit(e, 3).cd = 1
	var result := e.step_tick()
	var detonation := _filter(result.dots, "kind", &"detonate")
	var layers := {}
	for entry in detonation:
		layers[entry.layer_id] = true
	_check(detonation.size() == 4 and layers.size() == detonation.size(), "each DOT layer may detonate only once per Tick")
	_check(_filter(e.step_tick().dots, "kind", &"dot").size() == 4, "detonation leaves all original DOT layers active")

	e = _fixture([_row("yae_miko", 1, 4, 4)], [_row("firefly", -1, 4, 5), _row("caesar", -2, 5, 5)])
	var live := PackedInt32Array()
	var fires := PackedInt32Array()
	for i in 4:
		_unit(e, 1).cd = 1
		result = e.step_tick()
		live.append(result.turrets.size())
		fires.append(_filter(result.summons, "kind", &"fire").size())
	_check(live == PackedInt32Array([1, 2, 2, 2]) and fires == PackedInt32Array([0, 1, 2, 2]),
		"Yae caps active totems at two with individual attacks")
	_check(_valid_tick(result) and result.player_alive == 1, "totems occupy empty cells without counting as population")

	e = _fixture([_row("bronya", 1, 4, 4)], [_row("silver_wolf", -1, 4, 5)])
	_unit(e, -1).cd = 1
	e.step_tick()
	_check(is_equal_approx(e._skills.mod_value(_unit(e, 1), "reduction_subtract"), 0.35), "Silver Wolf applies weakness on the casting Tick")
	e.step_tick()
	_check(is_equal_approx(e._skills.mod_value(_unit(e, 1), "reduction_subtract"), 0.35), "Silver Wolf's weakness lasts beyond the first Tick")
	_unit(e, 1).cd = 1
	result = e.step_tick()
	_check(_filter(result.buffs, "kind", &"cleanse").size() == 1 and is_zero_approx(e._skills.mod_value(_unit(e, 1), "reduction_subtract")),
		"Bronya cleanses one active negative status")


func _test_battle_batch() -> void:
	var distinct_costs := {}
	var turns: Array[int] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 67731
	var seed := 1000
	for faction: String in CATALOG.FACTION_IDS:
		var faction_units := _catalog.get_units_by_faction(faction)
		for trial in BATTLES_PER_FACTION:
			seed += 1
			var player: Array[Dictionary] = []
			var enemy: Array[Dictionary] = []
			var common := 3 if trial % 2 == 0 else 5
			var count := 5 + trial % 5
			for index in count:
				var pool := faction_units if index < common else _roster
				var ally: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
				var foe := _roster[rng.randi_range(0, _roster.size() - 1)]
				distinct_costs[int(ally.cost)] = true
				distinct_costs[int(foe.cost)] = true
				player.append(_row(ally.char_id, index + 1, index, 4 - trial % 3, rng.randi_range(1, 3)))
				enemy.append(_row(foe.char_id, -index - 1, (index + trial) % 10, 5 + trial % 3, rng.randi_range(1, 3)))
			var e := ENGINE.new(_catalog)
			if not _check(e.start_battle(player, enemy, seed), "start battle seed %d" % seed):
				continue
			var valid := true
			var status := e.get_battle_status()
			var twin: ENGINE
			if trial == 0:
				twin = ENGINE.new(_catalog)
				twin.start_battle(player, enemy, seed)
			while not e.finished and e.tick < ENGINE.MAX_TICKS:
				status = e.step_tick()
				valid = _valid_tick(status) and valid
				if twin != null:
					valid = twin.step_tick() == status and valid
			turns.append(e.tick)
			_check(valid and e.finished and status.winner in [&"player", &"enemy"] and e._player_factions.has(faction),
				"seed %d ends with valid actions and no cell conflicts for %s" % [seed, faction])
	_check(turns.size() == 192 and turns.max() <= ENGINE.MAX_TICKS and distinct_costs.size() == 5,
		"192 battles cover all five costs and finish within 15 Ticks")


func _test_render_cues() -> void:
	var courtyard := COURTYARD.instantiate()
	root.add_child(courtyard)
	var director := DIRECTOR.new()
	courtyard.add_child(director)
	director._courtyard = courtyard
	director._build_hud()
	director._effects = VFX.new()
	director.add_child(director._effects)
	director._render_skill_events({"buffs": [{"kind": &"charge", "zone_id": 1, "cell": Vector2i(4, 5)}]})
	director._tick_script = {"actions": [], "buffs": [{"kind": &"aoe", "cell": Vector2i(4, 5), "radius": 1}]}
	director._begin_actions()
	_check(director._action_duration > DIRECTOR.IMPACT_TIME, "periodic-only Tick stays active through impact")

	var marker := director._effects.get_charge(1)
	_check(is_instance_valid(marker) and marker.get_child(0).mesh is ArrayMesh, "delayed charge creates a persistent low-poly marker")
	var before := director._effects.get_child_count()
	director._render_skill_events({"buffs": [
		{"kind": &"aoe", "cell": Vector2i(4, 5), "radius": 1},
		{"kind": &"charge_end", "zone_id": 1},
	]})
	_check(director._effects.get_charge(1) == null and director._effects.get_child(before).material_override.shader == VFX.AOE,
		"matching detonation frees marker and creates the AOE pulse")
	var slash := director._effects.slash_arc(Vector3.ZERO, Vector3.RIGHT, DIRECTOR.ALLY)
	var heal := director._effects.heal_wave(Vector3.ZERO, DIRECTOR.HEALTH)
	var shield := director._effects.shield_dome(Vector3.ONE, DIRECTOR.SHIELD)
	_check(slash.material_override.shader == VFX.SLASH and heal.material_override.shader == VFX.HEAL and shield.material_override.shader == VFX.SHIELD,
		"slash, heal and shield cues use distinct shaders")
	director._render_skill_events({"summons": [{"kind": &"spawn", "id": 44, "side": &"player", "cell": Vector2i(1, 1)}]})
	_check(director._effects.get_turret(44) != null, "turret cue lives on its occupied cell")
	director._effects.clear_markers()
	_check(director._effects.get_turret(44) == null and director._effects.get_charge(1) == null, "battle cleanup clears persistent markers")
	courtyard.queue_free()


func _fixture(player: Array, enemy: Array) -> ENGINE:
	var e := ENGINE.new(_catalog)
	e.start_battle(player, enemy, 991)
	for unit in e._units:
		unit.move = 0
		unit.cd = 90
		unit.atk = 0.0 if unit.side == &"enemy" or unit.id > 1 else unit.atk
		unit.dodge = 0.55 if unit.side == &"enemy" else 0.0
		if unit.side == &"enemy":
			unit.max_hp = 50000.0
			unit.hp = 50000.0
			unit.shield = 0.0
	return e


func _has_effect(result: Dictionary, source_id: int) -> bool:
	for key in ["damages", "heals", "shields", "buffs", "summons"]:
		if not _filter(result[key], "source_id", source_id).is_empty():
			return true
	return false


func _valid_tick(result: Dictionary) -> bool:
	var cells := {}
	var ids := {}
	for unit in result.units:
		if not is_finite(unit.hp) or not is_finite(unit.shield) or unit.shield < 0.0 or unit.shield > unit.max_hp * ENGINE.SHIELD_CAP + 0.00001:
			return false
		ids[unit.id] = true
		if unit.alive and not _reserve(unit.cell, cells):
			return false
	for turret in result.turrets:
		if not _reserve(turret.cell, cells) or ids.has(turret.id):
			return false
	var acted := {}
	for action in result.actions:
		if acted.has(action.unit_id) or not ids.has(action.target_id):
			return false
		acted[action.unit_id] = true
	for hit in result.damages:
		if not ids.has(hit.source_id) or not ids.has(hit.target_id) or not is_finite(hit.amount) or hit.amount < 0.0 or hit.skill and hit.dodged:
			return false
	for key in ["heals", "shields", "dots"]:
		for event in result[key]:
			if not ids.has(event.target_id) or not is_finite(event.amount) or event.amount < 0.0:
				return false
	return true


func _reserve(cell: Vector2i, cells: Dictionary) -> bool:
	if cell.x < 0 or cell.x >= ENGINE.SIZE or cell.y < 0 or cell.y >= ENGINE.SIZE or cells.has(cell):
		return false
	cells[cell] = true
	return true


func _unit(engine: ENGINE, id: int) -> Dictionary:
	for unit in engine._units:
		if unit.id == id:
			return unit
	return {}


func _filter(rows: Array, key: String, value: Variant) -> Array:
	return rows.filter(func(row: Dictionary) -> bool: return row.get(key) == value)


func _row(id: String, instance_id: int, x: int, y: int, star := 1) -> Dictionary:
	return {"char_id": id, "instance_id": instance_id, "x": x, "y": y, "star": star}


func _check(condition: bool, message: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL: ", message)
	return condition
