extends SceneTree

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")

var _passed := 0
var _failed := 0
var _catalog := CATALOG.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "load battle catalog"):
		_test_stats()
		_test_waves()
		_test_movement()
		_test_skills_and_snapshot()
		_test_overdrive_and_end()
		_test_settlement()
		_test_clip_interpolation()
		await _test_director()
	print("Autochess checkpoint 04: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_stats() -> void:
	var profiles := [
		["kirara", 1060, 220, 92, 1.0, 1, 2, 0.05, 0.12, 3, 4],
		["ellen", 940, 0, 146, 1.0, 1, 2, 0.08, 0.08, 3, 4],
		["lynette", 780, 0, 150, 1.0, 1, 3, 0.20, 0.0, 2, 3],
		["fischl", 580, 0, 136, 1.0, 5, 1, 0.05, 0.0, 3, 4],
		["ningguang", 560, 0, 92, 1.2, 4, 1, 0.05, 0.0, 3, 4],
		["barbara", 640, 90, 80, 1.15, 4, 1, 0.05, 0.0, 3, 4],
	]
	for row in profiles:
		var engine := _duel(row[0], "kirara", 11)
		var unit := _piece(engine, 1)
		var actual := [unit.max_hp, unit.shield, unit.atk, unit.ap, unit.range, unit.move, unit.dodge, unit.reduction, unit.cd, unit.loop_cd]
		var matches := true
		for i in actual.size():
			matches = matches and is_equal_approx(float(actual[i]), float(row[i + 1]))
		_check(matches, "base stats and cooldown for " + str(row[0]))
	var growth := ENGINE.new(_catalog, false)
	_check(growth.start_battle([_row("fu_xuan", 1, 4, 4, 3), _row("raiden_shogun", 2, 5, 4, 2)], [], 1), "start growth fixture")
	var heavy := _piece(growth, 1)
	var warrior := _piece(growth, 2)
	_check(is_equal_approx(heavy.max_hp, 1060.0 * 1.52 * 2.75) and is_equal_approx(heavy.shield, 220.0 * 1.52 * 2.75), "cost and star HP and shield factors multiply")
	_check(is_equal_approx(heavy.atk, 92.0 * 1.52 * 2.95) and is_equal_approx(warrior.atk, 146.0 * 1.78 * 1.75), "attack uses its own star multiplier")
	var bonuses := [
		["kirara", "shield", 240.0, 520.0],
		["ellen", "atk", 174.0, 211.0],
		["lynette", "dodge", 0.20, 0.38],
		["fischl", "range", 2.0, 3.0],
		["ningguang", "ap", 1.30, 1.75],
		["barbara", "loop_cd", 3.0, 2.0],
	]
	for spec in bonuses:
		for tier in [3, 6]:
			var troops := [_row("ellen", 1, 0, 4)]
			for i in tier:
				troops.append(_row(spec[0], 2 + i, 1 + i, 4))
			var engine := ENGINE.new(_catalog, false)
			engine.start_battle(troops, [], 1)
			var value: float = _piece(engine, 1)[spec[1]]
			if spec[0] == "kirara":
				_check(is_equal_approx(value, minf(940 * 0.35, spec[2 if tier == 3 else 3])), "non-deduplicated defender tier %d caps shields" % tier)
			else:
				_check(is_equal_approx(value, spec[2 if tier == 3 else 3]), "allied bonus from %s tier %d" % [spec[0], tier])
			if spec[0] == "barbara":
				_check(_piece(engine, 1).cd == 2, "support first cast floor two")
	var rejected := ENGINE.new(_catalog, false)
	_check(not rejected.start_battle([_row("kirara", 1, 4, 5)], [], 7), "reject deployment on opposing half")
	_check(not rejected.start_battle([_row("kirara", 1, 4, 4), _row("ellen", 2, 4, 4)], [], 7), "reject duplicate spawn cell")


func _test_waves() -> void:
	var shop := SHOP.new(_catalog)
	shop.start_new_run(42)
	var before := shop.pool_counts.duplicate(true)
	var engine := ENGINE.new(_catalog, false)
	for day in range(1, 6):
		var wave := engine.get_wave(day)
		var two_stars := 0
		var cells := {}
		var ids := {}
		var valid := true
		for row in wave:
			var cell := Vector2i(row.x, row.y)
			valid = valid and not shop.get_unit_config(row.char_id).is_empty() and row.y in range(5, 10) and row.x in range(10) and row.instance_id < 0 and not cells.has(cell) and not ids.has(row.instance_id)
			cells[cell] = true
			ids[row.instance_id] = true
			two_stars += int(row.star == 2)
		_check(wave.size() == day + 2 and two_stars == maxi(0, day - 2) and valid, "valid fixed roster for day %d" % day)
	_check(engine.get_wave(6).size() == 7 and engine.get_wave(7).size() == 8 and engine.get_wave(9).size() == 9, "late waves reinforce gradually")
	var late := engine.get_wave(22)
	_check(late == engine.get_wave(22) and late.size() == 9 and late[0].star == 3, "late star scaling is deterministic and bounded")
	_check(engine.start_battle([], late, 2) and shop.pool_counts == before, "PVE instances leave shop inventory untouched")


func _test_movement() -> void:
	var diagonal := ENGINE.new(_catalog, false)
	diagonal.start_battle([_row("kirara", 1, 4, 4)], [_row("kirara", -1, 5, 5)], 11)
	var encounter := diagonal.step_tick()
	_check(ENGINE.distance(Vector2i(4, 4), Vector2i(5, 5)) == 1 and encounter.moves.is_empty() and encounter.actions.size() == 2, "diagonal adjacency permits melee attacks at range one")
	var move := ENGINE.new(_catalog, false)
	move.start_battle([_row("kirara", 1, 4, 2)], [_row("kirara", -1, 4, 5)], 21)
	var close := move.step_tick()
	_check(close.moves.size() >= 1 and _event(close.actions, "unit_id", 1).get("target_id") == -1, "unit walks into range and attacks in the same Tick")

	var block := {Vector2i.ZERO: true, Vector2i(1, 0): true, Vector2i(0, 1): true, Vector2i(1, 1): true, Vector2i(3, 1): true}
	var walk := move._walk_path(Vector2i.ZERO, Vector2i(3, 1), 1, 2, block, false)
	var phase := move._walk_path(Vector2i.ZERO, Vector2i(3, 1), 1, 2, block, true)
	_check(walk.is_empty() and phase.size() == 2 and block.has(phase[0]) and not block.has(phase.back()), "phase traversal crosses an occupant and reserves only an empty endpoint")
	for y in 3:
		for x in 3:
			block[Vector2i(x, y)] = true
	_check(move._walk_path(Vector2i.ZERO, Vector2i(3, 1), 1, 2, block, true).is_empty(), "phase-step cannot land when every reachable cell is occupied")

	var roster := [_row("lynette", 5, 4, 4), _row("ellen", 1, 2, 3), _row("ellen", 2, 6, 3)]
	var enemy := [_row("kirara", -1, 4, 5), _row("fischl", -2, 4, 8)]
	var first := ENGINE.new(_catalog, false)
	var second := ENGINE.new(_catalog, false)
	first.start_battle(roster, enemy, 16)
	var reversed := roster.duplicate()
	reversed.reverse()
	second.start_battle(reversed, enemy, 16)
	var first_tick := first.step_tick()
	var second_tick := second.step_tick()
	_check(first_tick.moves == second_tick.moves and first_tick.actions == second_tick.actions and first_tick.damages == second_tick.damages, "stable grid priority is independent of roster order")
	_check(not first_tick.moves.is_empty() and first_tick.moves[0].unit_id == 5 and _event(first_tick.actions, "unit_id", 5).get("target_id") == -2, "striker moves first and prefers backline within four cells over an adjacent defender")
	var occupied_cells := {}
	for unit in first_tick.units:
		if unit.alive:
			occupied_cells[unit.cell] = true
	_check(occupied_cells.size() == first_tick.player_alive + first_tick.enemy_alive, "movement reservations prevent overlap")

	var corpse := ENGINE.new(_catalog, false)
	corpse.start_battle([_row("kirara", 1, 0, 4)], [_row("kirara", -1, 0, 5), _row("kirara", -2, 0, 7)], 5)
	_piece(corpse, -1).alive = false
	_piece(corpse, -1).hp = 0.0
	_piece(corpse, -2).move = 0
	var cleared := corpse.step_tick()
	var local_move := _event(cleared.moves, "unit_id", 1)
	_check(Vector2i(0, 5) in local_move.get("path", []) and _piece(corpse, -1).cell == Vector2i(0, 5), "corpse stays at its recorded cell while living unit walks through")


func _test_skills_and_snapshot() -> void:
	var seed := 0
	var rng := RandomNumberGenerator.new()
	for i in 100:
		rng.seed = i
		if rng.randf() < 0.50:
			seed = i
			break
	var engine := _duel("ellen", "kirara", seed)
	_piece(engine, -1).dodge = 0.55
	var basic := _event(engine.step_tick().damages, "source_id", 1)
	_check(basic.get("dodged", false) and basic.amount == 0 and basic.absorbed == 0, "normal attack dodges before shields")
	engine = _duel("ellen", "kirara", seed)
	_piece(engine, -1).dodge = 0.55
	_piece(engine, 1).cd = 1
	var skill := _event(engine.step_tick().damages, "source_id", 1)
	_check(skill.get("skill", false) and not skill.dodged and is_equal_approx(skill.absorbed + skill.amount, 146.0 * 1.72 * 0.88), "skill bypasses dodge and damage reduction applies before shielding")

	engine = _duel("kirara", "ellen", 9)
	var defender := _piece(engine, 1)
	defender.shield = defender.max_hp * ENGINE.SHIELD_CAP - 10.0
	defender.cd = 1
	var guard := engine.step_tick()
	_check(is_equal_approx(guard.shields[0].amount, 10.0) and _event(guard.damages, "source_id", 1).get("skill", false), "defender grants shield up to 35 percent then strikes")

	engine = ENGINE.new(_catalog, false)
	engine.start_battle([_row("fischl", 1, 4, 1)], [_row("kirara", -1, 4, 5), _row("ellen", -2, 4, 7)], 9)
	_piece(engine, 1).cd = 1
	_piece(engine, -2).hp = 40.0
	_piece(engine, -2).move = 0
	var sniper_tick := engine.step_tick()
	var bolt := _event(sniper_tick.actions, "unit_id", 1)
	_check(bolt.get("target_id") == -2 and bolt.get("kind") == &"skill", "sniper skill finds lowest-HP enemy at range plus one")
	_check(is_equal_approx(_event(sniper_tick.damages, "source_id", 1).amount, 136.0 * 2.15 * 0.92), "sniper skill applies its damage multiplier")

	engine = _duel("lynette", "ellen", seed)
	_piece(engine, 1).cd = 1
	var charge := engine.step_tick()
	_check(is_equal_approx(_event(charge.damages, "source_id", 1).amount, 150.0 * 2.05 * 0.92), "striker cast is a single 2.05 attack hit")

	engine = ENGINE.new(_catalog, false)
	engine.start_battle([_row("ellen", 1, 4, 4)], [_row("kirara", -1, 4, 5), _row("ellen", -2, 4, 6)], seed)
	_piece(engine, 1).cd = 1
	_piece(engine, -2).move = 0
	var cleave := engine.step_tick()
	_check(is_equal_approx(_event(cleave.damages, "target_id", -2).amount, 146.0 * 1.72 * 0.70 * 0.92), "warrior secondary target receives a 70 percent cleave")

	engine = ENGINE.new(_catalog, false)
	engine.start_battle([_row("ningguang", 1, 4, 4)], [_row("kirara", -1, 4, 5), _row("ellen", -2, 5, 6), _row("ellen", -3, 8, 7)], 9)
	_piece(engine, 1).cd = 1
	for enemy in engine._units:
		if enemy.side == &"enemy":
			enemy.move = 0
	var aoe := engine.step_tick()
	var splash: Array = aoe.damages.filter(func(event: Dictionary) -> bool: return event.source_id == 1)
	_check(splash.size() == 2 and aoe.actions.filter(func(action: Dictionary) -> bool: return action.unit_id == 1).size() == 1, "caster covers 3 by 3 with one active cast")
	_check(is_equal_approx(_event(splash, "target_id", -2).amount, 92.0 * 2.15 * 1.2 * 0.92), "caster uses AP before target mitigation")

	engine = ENGINE.new(_catalog, false)
	engine.start_battle([_row("kirara", 1, 4, 4), _row("barbara", 2, 4, 3)], [_row("ellen", -1, 4, 5)], 22)
	var wounded := _piece(engine, 1)
	wounded.hp = 20.0
	wounded.shield = 0.0
	_piece(engine, -1).atk = 80.0
	_piece(engine, -1).cd = 1
	_piece(engine, 2).cd = 1
	var recovery := engine.step_tick()
	_check(not recovery.heals.is_empty() and recovery.heals[0].target_id == 1 and is_equal_approx(recovery.heals[0].amount, 1060.0 * 0.15 * 1.15), "support heals lowest HP percentage with AP scaling")
	_check(wounded.alive and wounded.hp > 0.0 and recovery.deaths.is_empty(), "heal phase can save unit before unified death check")

	engine = _duel("ellen", "ellen", 52)
	_piece(engine, 1).hp = 1.0
	_piece(engine, -1).hp = 1.0
	_piece(engine, 1).cd = 1
	_piece(engine, -1).cd = 1
	var mutual := engine.step_tick()
	_check(mutual.actions.size() == 2 and mutual.deaths.size() == 2 and mutual.finished and mutual.winner == &"player", "mutual lethal actions resolve together with player winning exact tie")
	_check(engine.step_tick() == mutual and mutual.enemies_defeated == 1 and mutual.bounty_gold == 0, "finished Tick cannot play twice")


func _test_overdrive_and_end() -> void:
	_check(not ENGINE.overdrive_at(9).active and is_equal_approx(ENGINE.overdrive_at(10).damage, 1.22) and is_equal_approx(ENGINE.overdrive_at(10).sustain, 0.78), "Overdrive starts at Tick 10")
	_check(is_equal_approx(ENGINE.overdrive_at(15).damage, 2.32) and is_equal_approx(ENGINE.overdrive_at(15).sustain, 0.20), "linear damage growth and sustain floor")
	var overtime := ENGINE.new(_catalog, false)
	overtime.start_battle([_row("kirara", 1, 4, 4), _row("barbara", 2, 4, 3)], [_row("ellen", -1, 4, 5)], 70)
	overtime.tick = 9
	var tank := _piece(overtime, 1)
	tank.shield = 0.0
	tank.hp *= 0.5
	for unit in overtime._units:
		unit.cd = 1
	var surge := overtime.step_tick()
	_check(is_equal_approx(surge.shields[0].amount, 1060.0 * 0.16 * 0.78) and is_equal_approx(surge.heals[0].amount, 1060.0 * 0.15 * 1.15 * 0.78), "Tick 10 attenuates both applied sustain events")
	var blow := _event(surge.damages, "source_id", -1)
	_check(is_equal_approx(blow.amount + blow.absorbed, 146.0 * 1.72 * 0.88 * 1.22), "Tick 10 scales actual damage before shield absorption")

	for variant in 3:
		var engine := ENGINE.new(_catalog, false)
		var enemies := [_row("kirara", -1, 4, 9)]
		if variant == 0:
			enemies.append(_row("kirara", -2, 5, 9))
		engine.start_battle([_row("kirara", 1, 4, 0)], enemies, 3)
		for unit in engine._units:
			unit.move = 0
		if variant == 1:
			_piece(engine, 1).hp = 100.0
		var script := {}
		for i in ENGINE.MAX_TICKS:
			script = engine.step_tick()
			if script.finished:
				break
		var expected: StringName = &"enemy" if variant < 2 else &"player"
		_check(script.tick == 15 and script.finished and script.winner == expected, "Tick 15 tie-break case %d" % variant)
	_check(ENGINE.bounty_for(0) == 0 and ENGINE.bounty_for(3) == 1 and ENGINE.bounty_for(9) == 4, "bounty is one gold per pair, capped at four")


func _test_settlement() -> void:
	var shop := SHOP.new(_catalog)
	shop.start_new_run(4)
	_check(not shop.record_battle_outcome(2, true, 2, 1).ok and not shop.record_battle_outcome(1, true, 2, 4).ok and shop.gold == 10, "future day and inconsistent bounty denied")
	var loss := shop.record_battle_outcome(1, false, 3, 1)
	var duplicate := shop.record_battle_outcome(1, true, 9, 4)
	_check(loss.ok and loss.applied and loss.loss_streak == 1 and shop.gold == 11, "loss pays bounty and advances loss streak")
	_check(not duplicate.applied and not duplicate.won and duplicate.bounty_gold == 1 and shop.gold == 11, "duplicate cannot replace first outcome or pay again")
	var day := DAY.new()
	day.set_phase(DAY.Phase.POST_BATTLE_REST)
	day.advance_phase(shop)
	_check(shop.day == 2 and shop.gold == 17 and not shop.record_battle_outcome(1, false, 3, 1).applied, "loss advances into next morning without retry payout")
	_check(shop.record_battle_outcome(2, false, 2, 1).streak_gold == 1 and shop.loss_streak == 2, "second loss earns configured streak subsidy")
	var dawn := shop.advance_to_next_day()
	_check(dawn.streak_gold == 1 and dawn.income == 7 and shop.gold == 25, "streak subsidy joins the next dawn once")
	var victory := shop.record_battle_outcome(3, true, 9, 4)
	_check(victory.win_streak == 1 and victory.loss_streak == 0 and shop.advance_to_next_day().ok and shop.day == 4, "win resets loss streak and advances normally")
	shop.start_new_run(4)
	_check(shop.get_battle_outcome(1).is_empty() and shop.win_streak == 0 and shop.loss_streak == 0, "new run resets settlement and streak ledger")


func _test_clip_interpolation() -> void:
	for clip: Animation in [DIRECTOR.MELEE, DIRECTOR.BOW, DIRECTOR.AURA, DIRECTOR.DOWN, DIRECTOR.WALK]:
		var linear := true
		var intermediate_pose := false
		for track in clip.get_track_count():
			var kind := clip.track_get_type(track)
			linear = linear and kind in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D]
			linear = linear and clip.track_get_interpolation_type(track) == Animation.INTERPOLATION_LINEAR
			if kind != Animation.TYPE_ROTATION_3D or intermediate_pose:
				continue
			for key in range(1, clip.track_get_key_count(track)):
				var t0 := clip.track_get_key_time(track, key - 1)
				var t1 := clip.track_get_key_time(track, key)
				var a := clip.rotation_track_interpolate(track, t0)
				var b := clip.rotation_track_interpolate(track, (t0 + t1) * 0.5)
				var c := clip.rotation_track_interpolate(track, t1)
				if absf(a.dot(b)) < 0.999999 and absf(b.dot(c)) < 0.999999:
					intermediate_pose = true
					break
		_check(linear and intermediate_pose, clip.resource_name + " interpolates rotation and position between keys")
	var key_spacing := DIRECTOR.WALK.track_get_key_time(0, 1) - DIRECTOR.WALK.track_get_key_time(0, 0)
	_check(is_equal_approx(key_spacing, 1.0 / 120.0), "shared walk has actual 120 Hz keys independent of editor step")


func _test_director() -> void:
	var shop := SHOP.new(_catalog)
	shop.start_new_run(140)
	var bought := shop.buy_offer(0)
	if not _check(bought.ok and shop.deploy_from_bench(0, 4, 4).ok, "stage a real allied actor"):
		return
	var day := DAY.new()
	var scene := COURTYARD.instantiate()
	root.add_child(scene)
	var board := BOARD.new()
	board.headless_logic_only = true
	scene.add_child(board)
	board.bind(shop, scene, day)
	var home := HOME.new()
	scene.add_child(home)
	home.bind(shop, scene, board, day)
	var director := DIRECTOR.new()
	scene.add_child(director)
	director.bind(shop, day, home, board, scene)
	var ally_id: int = bought.instance_id
	var timeout := Time.get_ticks_msec() + 10000
	while home.get_battle_actor(ally_id).is_empty() and Time.get_ticks_msec() < timeout:
		await process_frame
	var native := home.get_battle_actor(ally_id)
	if not _check(not native.is_empty(), "resident VRM loads before march fixture"):
		scene.queue_free()
		return
	day.set_phase(DAY.Phase.BATTLE_PREP)
	var resident: MOTION = native.avatar
	var start := home.get_resident_position(ally_id)
	var frame := 1.0 / 120.0
	home._process(frame)
	var first_pose := resident.time
	var first_position := home.get_resident_position(ally_id)
	home._process(frame)
	_check(is_equal_approx(first_pose, frame) and is_equal_approx(resident.time, frame * 2.0), "L1 walk samples a new pose at 1x on each 120 Hz frame")
	_check(is_equal_approx(start.distance_to(first_position), HOME.WALK_SPEED * frame), "L1 walk retains the fixed world-space pace")
	day.set_phase(DAY.Phase.BATTLE)
	director._toggle_auto()
	timeout = Time.get_ticks_msec() + 10000
	while director.state == DIRECTOR.State.LOADING and Time.get_ticks_msec() < timeout:
		await process_frame
	if not _check(director.state == DIRECTOR.State.AWAITING_NEXT_TICK and director._fighters.size() == 4, "director loads one ally and three real enemies and awaits manual Tick"):
		scene.queue_free()
		return
	_check(director._fighters[ally_id].avatar == resident, "director reuses owned resident VRM")
	_check(not board.is_plan_visible_for(ally_id) and shop.battle_roster_locked and not shop.sell_board_unit(4, 4).ok, "battle hides projections and freezes the roster")
	_check(not day.can_advance_phase() and day.advance_phase(shop) == DAY.Phase.BATTLE, "live battle prevents manual phase advancement")
	_check(director.pose_scheduling_enabled, "battle starts with pose scheduling enabled")
	director.set_pose_scheduling(false)
	_check(not director.pose_scheduling_enabled, "script switches to original pose playback")
	_test_variable_move_playback(director, ally_id, resident)
	director.set_pose_scheduling(true)
	_check(director.pose_scheduling_enabled, "script restores scheduled poses")
	_check(director.next_tick(), "manual Next starts the Tick")
	if director.state == DIRECTOR.State.MOVING:
		director.advance_playback(director._move_duration)
	_check(director.state == DIRECTOR.State.ACTING, "real Tick starts its action beat as soon as the final unit arrives")
	var flight := DIRECTOR.LAUNCH_TIME + 0.26
	director.advance_playback(flight)
	_check(director.is_capture_ready(0) and not director.is_capture_ready(1), "first preview cue lands during projectile flight")
	director.advance_playback(DIRECTOR.IMPACT_TIME + 0.16 - flight)
	_check(director._impacted and director._effects.get_child_count() > 0 and director.is_capture_ready(1), "impact publishes bars and enables the floating-number preview cue")
	var effects_before := director._effects.get_child_count()
	director._render_skill_events({
		"summons": [{"kind": &"spawn", "id": 1000, "cell": Vector2i(3, 4), "side": &"player"}],
		"buffs": [{"kind": &"aoe", "cell": Vector2i(4, 5), "radius": 1}, {"kind": &"tempo", "target_id": ally_id}],
		"dots": [{"kind": &"dot", "target_id": ally_id}],
	})
	var cues := director._effects.get_children().slice(effects_before)
	var rings := cues.filter(func(cue): return cue is MeshInstance3D)
	var words := cues.filter(func(cue): return cue is Label3D).map(func(cue): return cue.text)
	var expected_rings := 2 if director._roster_owns_id(ally_id) else 3
	var turret := director._effects.get_turret(1000)
	_check(turret != null and turret.get_parent() == director._effects._markers and rings.size() == expected_rings
		and words == ["强化", "持续伤害"], "turret, area, status and DOT cues respect roster effects")
	director._render_skill_events({"summons": [{"kind": &"expire", "id": 1000}]})
	_check(director._effects.get_turret(1000) == null, "director releases expired turret")
	director.advance_playback(DIRECTOR.ACTION_BEAT - DIRECTOR.IMPACT_TIME - 0.159)
	_check(director.state in [DIRECTOR.State.AWAITING_NEXT_TICK, DIRECTOR.State.REPORT], "variable-duration Tick respects manual pause")
	if director.state == DIRECTOR.State.AWAITING_NEXT_TICK:
		for unit in director._engine._units:
			unit.move = 0
		_check(director.next_tick() and director.state == DIRECTOR.State.ACTING and director._age == 0.0, "stationary Tick enters the action beat immediately")
	var gold := shop.gold
	director.resolve_remaining()
	_check(director.state == DIRECTOR.State.REPORT and shop.gold == gold and shop.get_battle_outcome(1).is_empty(), "direct settlement shows report before accepting reward")
	_check(day.can_advance_phase(), "battle report unlocks phase advancement")
	director.enter_rest()
	_check(day.get_phase() == DAY.Phase.POST_BATTLE_REST and not shop.get_battle_outcome(1).is_empty(), "report confirmation commits one day and enters rest")
	_check(director.state == DIRECTOR.State.INACTIVE and director._fighters.is_empty() and board.is_plan_visible_for(ally_id) and not shop.battle_roster_locked, "rest clears battle objects and restores plan")
	scene.queue_free()
	await process_frame
	await process_frame


func _test_variable_move_playback(director: DIRECTOR, ally_id: int, avatar: MOTION) -> void:
	var initial := director._tick_script
	var events := [
		{"unit_id": ally_id, "from": Vector2i(4, 4), "to": Vector2i(5, 4), "path": [Vector2i(5, 4)], "phase_step": false},
		{"unit_id": -1, "from": Vector2i(4, 5), "to": Vector2i(6, 6), "path": [Vector2i(5, 6), Vector2i(6, 6)], "phase_step": false},
	]
	director._tick_script = {
		"moves": events,
		"actions": [{"unit_id": ally_id, "target_id": -1, "class_id": "sniper", "kind": &"basic"}],
	}
	director._age = 0.0
	director.state = DIRECTOR.State.MOVING
	director._prepare_moves()
	var start := director._world(Vector2i(4, 4))
	var short_end := director._world(Vector2i(5, 4))
	var longer_hop := director._world(Vector2i(5, 6))
	var long_end := director._world(Vector2i(6, 6))
	var long_distance := director._world(Vector2i(4, 5)).distance_to(longer_hop) + longer_hop.distance_to(long_end)
	var speed := HOME.WALK_SPEED
	var short_time := start.distance_to(short_end) / speed
	var duration := long_distance / speed
	_check(is_equal_approx(director._move_duration, duration) and duration < 2.5, "longest world-space path determines movement time, including mixed diagonals")
	var dt := 1.0 / 120.0
	director.advance_playback(dt)
	var first_pose := avatar.time
	var bone: int = avatar.semantic_bones.LeftUpperLeg
	var first_bone := avatar.skeleton.get_bone_pose_rotation(bone)
	director.advance_playback(dt)
	var next_bone := avatar.skeleton.get_bone_pose_rotation(bone)
	var position: Vector3 = director._fighters[ally_id].anchor.global_position
	_check(is_equal_approx(first_pose, dt) and is_equal_approx(avatar.time, dt * 2.0) and not next_bone.is_equal_approx(first_bone), "each 120 Hz step updates the sampled battle walk pose at 1x")
	_check(is_equal_approx(start.distance_to(position), speed * 2.0 * dt), "battle walk advances by world distance equal to L1 speed times frame time")
	director.advance_playback(short_time - 2.0 * dt + 0.001)
	_check(director.state == DIRECTOR.State.MOVING and director._fighters[ally_id].anchor.global_position == short_end and avatar.motion_resource == DIRECTOR.IDLE.resource_path, "short move snaps and idles independently of longer moves")
	director.advance_playback(duration - short_time - 0.001 + dt)
	_check(director.state == DIRECTOR.State.ACTING and director._fighters[-1].anchor.global_position == long_end and is_equal_approx(avatar.time, dt), "last arrival opens action beat and carries fractional frame time")
	director.advance_playback(dt)
	_check(avatar.motion_resource == director._fighters[ally_id].basic_clips[0].resource_path and is_equal_approx(avatar.time, 2.0 * dt), "attack samples consecutive 120 Hz frames at authored speed")
	director._start_fall(director._fighters[ally_id])
	director._update_falls(dt)
	_check(is_equal_approx(avatar.time, dt), "defeat clip stays at authored speed")
	director._fighters[ally_id].fall_elapsed = -1.0
	director._tick_script = initial
	director._apply_results(initial, true)
	director.state = DIRECTOR.State.AWAITING_NEXT_TICK


func _row(char_id: String, id: int, x: int, y: int, star := 1) -> Dictionary:
	return {"char_id": char_id, "instance_id": id, "x": x, "y": y, "star": star}


func _duel(player: String, enemy: String, seed: int) -> ENGINE:
	var engine := ENGINE.new(_catalog, false)
	engine.start_battle([_row(player, 1, 4, 4)], [_row(enemy, -1, 4, 5)], seed)
	return engine


func _piece(engine: ENGINE, id: int) -> Dictionary:
	return _event(engine._units, "id", id)


func _event(events: Array, field: String, id: int) -> Dictionary:
	for item in events:
		if item[field] == id:
			return item
	return {}


func _check(condition: bool, label: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: ", label)
	return condition
