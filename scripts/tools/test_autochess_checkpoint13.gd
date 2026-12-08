extends SceneTree

const EXECUTION := preload("res://scripts/autochess/autochess_battle_execution.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const CARRY_CONTACT := preload("res://scripts/autochess/autochess_carry_contact.gd")
const SPA := preload("res://scripts/b1_spa.gd")
const CORPSE := preload("res://scripts/characters/corpse_ragdoll_controller.gd")
const FACE := preload("res://scripts/characters/vrm_expression_driver.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const STEP := 0.05

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var baseline := _orphans()
	await _test_assets()
	_test_selection()
	await _test_floor_clips()
	await _test_director()
	await _test_carry()
	await _test_live_carry()
	await _test_carry_contact()
	await process_frame
	_check(_orphans() == baseline, "checkpoint restores the initial orphan node count")
	print("Autochess checkpoint 13: %d/%d PASS" % [_pass, _pass + _fail])
	quit(int(_fail > 0))


func _test_assets() -> void:
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXECUTION.CATALOG_PATH))
	var expressions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FACE.MMD_EXPRESSIONS_PATH))
	_check(catalog.packs.size() == 16, "all 16 approved animation packs are published")
	var units := CATALOG.new()
	units.load_data()
	var actor := MOTION.new()
	actor.preview_pose_only = true
	actor.model_resource = units.get_unit("keqing").vrm_path
	actor.motion_resource = EXECUTION.path(EXECUTION.BREATHING)
	root.add_child(actor)
	await process_frame
	await process_frame
	var roles := 0
	for pack: Dictionary in catalog.packs:
		for role: Dictionary in pack.roles:
			var victim: bool = pack.roles.size() == 2 and role.id == "A"
			var clip := EXECUTION.clip(pack.id, victim)
			if not _check(clip != null and clip.get_meta("shared_humanoid_schema", 0) == 1
					and clip.resource_path == role.motion, "catalog role and baked schema match " + role.motion.get_file()):
				continue
			roles += 1
			var key := clip.resource_path.get_file().get_basename()
			if not _check(FACE.has_vmd_track(key), "VMD lookup resolves " + key):
				continue
			var channels: Dictionary = expressions.tracks[key].channels
			actor.set_motion(clip.resource_path, false, false)
			var applied := false
			var authored_neutral := true
			for channel: String in channels:
				for keyframe: Array in channels[channel]:
					if float(keyframe[1]) > 0.01:
						authored_neutral = false
						actor.sample_time(float(keyframe[0]))
						applied = applied or is_equal_approx(float(actor.expression_driver.get_last_weights().get(channel, 0)), float(keyframe[1]))
					if applied:
						break
				if applied:
					break
			if authored_neutral:
				actor.sample_time(0.5)
				applied = actor.expression_driver.get_last_weights().is_empty()
			_check(applied, "SharedHumanoidMotion samples the authored facial track " + key)
	_check(roles == 25 and EXECUTION.duration("exec_birdy_kiss", true) == 12.0, "all 25 roles load and the long pack is capped")
	actor.queue_free()
	await process_frame


func _unit(id: int, x: int, y: int, star := 1, alive := true) -> Dictionary:
	return {"id": id, "cell": Vector2i(x, y), "star": star, "alive": alive, "side": &"player" if id > 0 else &"enemy"}


func _death(killer: int, victim: Dictionary) -> Dictionary:
	return {"killer_id": killer, "unit_id": victim.id, "cell": victim.cell, "side": victim.side}


func _test_selection() -> void:
	var selector := EXECUTION.new()
	selector.reset()
	var red := _unit(-1, 4, 5, 1, false)
	var blue := _unit(2, 7, 4, 1, false)
	var far := _unit(-3, 1, 6, 1, false)
	var mutual := _unit(4, 8, 4, 1, false)
	var tick := {"units": [_unit(1, 5, 4), _unit(-2, 7, 5, 2), red, blue, far, mutual],
		"deaths": [_death(1, red), _death(-2, blue), _death(1, far), _death(-3, mutual)],
		"moves": [{"unit_id": -2, "phase_step": true}]}
	var selected := selector.plan(tick, {-1: {"forward": Vector3.FORWARD}})
	_check(selected.pairs.size() == 2 and selected.solo.size() == 2, "Chebyshev diagonal and direct adjacent kills pair, while ranged and mutual kills play solo")
	_check(selected.pairs.any(func(p): return p.killer == 1 and p.pack in EXECUTION.FRONT)
		and selected.pairs.any(func(p): return p.killer == -2 and p.pack in EXECUTION.BACK),
		"both sides trigger and a phase step selects the flank pool")
	var behind := selector.plan({"units": [_unit(1, 4, 4), red], "deaths": [_death(1, red)]}, {})
	_check(behind.pairs.size() == 1 and behind.pairs[0].behind and behind.pairs[0].pack in EXECUTION.BACK,
		"negative victim-facing dot selects a back clip")
	var extra := _unit(-4, 4, 3, 1, false)
	var finish := {"units": [_unit(1, 5, 4), _unit(3, 3, 3, 3), _unit(-2, 7, 5, 2), red, blue, extra],
		"deaths": [_death(3, extra), _death(-2, blue), _death(1, red)], "finished": true, "winner": &"player", "enemy_alive": 0}
	selected = selector.plan(finish, {})
	_check(selected.pairs.size() == 2 and selected.pairs[0].killer == 3 and selected.pairs[-1].pack == EXECUTION.FINAL
		and selected.pairs[-1].victim == -1 and selected.solo[0].victim == 2, "final blow reserves a slot and runs last, with the highest star in the other slot")
	selector.reset()
	var indirect := {"units": [_unit(1, 5, 4), red], "deaths": [_death(1, red)],
		"damages": [{"source_id": 1, "target_id": -1, "amount": 40.0, "kind": &"dot"}]}
	selected = selector.plan(indirect, {})
	_check(selected.pairs.is_empty() and selected.solo[0].pack == "death_tranquilized", "adjacent DOT death remains solo and prefers the magic fall")
	indirect.damages[0].kind = &"skill"
	indirect.buffs = [{"kind": &"aoe", "source_id": 1}]
	_check(selector.plan(indirect, {}).pairs.is_empty(), "an adjacent AOE kill remains solo")
	var drawn := {}
	var last := ""
	for i in EXECUTION.FRONT.size() + 1:
		var pick := selector._pick("front", EXECUTION.FRONT)
		_check(pick != last and (i == EXECUTION.FRONT.size() or not drawn.has(pick)), "front pool avoids repeats at draw %d" % i)
		drawn[pick] = true
		last = pick


func _test_floor_clips() -> void:
	var catalog := CATALOG.new()
	catalog.load_data()
	var stage := Node3D.new()
	root.add_child(stage)
	var floor_y := 3.455
	var rigs: Array[Dictionary] = []
	for id in ["fu_xuan", "keqing", "raiden_shogun"]:
		var unit := catalog.get_unit(id)
		var anchor := Node3D.new()
		stage.add_child(anchor)
		anchor.position.y = floor_y
		var avatar := MOTION.new()
		avatar.preview_pose_only = true
		avatar.model_resource = unit.vrm_path
		avatar.motion_resource = EXECUTION.path(EXECUTION.BREATHING)
		anchor.add_child(avatar)
		avatar.position.y = float(unit.sole_offset)
		rigs.append({"id": id, "avatar": avatar, "anchor": anchor, "probe": EXECUTION.CONTACT.new(avatar)})
	await process_frame
	await process_frame
	for rig: Dictionary in rigs:
		for pack: String in [EXECUTION.BREATHING] + EXECUTION.SOLO:
			_test_solo_floor(rig, pack, floor_y)
	for pack: String in EXECUTION.FRONT + EXECUTION.BACK + [EXECUTION.FINAL]:
		for i in rigs.size():
			_test_pair_floor(rigs[i], rigs[(i + 1) % rigs.size()], pack, floor_y)
	stage.queue_free()
	await process_frame
	await process_frame


func _test_solo_floor(rig: Dictionary, pack: String, floor_y: float) -> void:
	var avatar: MOTION = rig.avatar
	var anchor: Node3D = rig.anchor
	var probe: EXECUTION.CONTACT = rig.probe
	avatar.translation_policy = "height_scaled"
	avatar.horizontal_motion_enabled = false
	avatar.set_motion(EXECUTION.path(pack), false, false)
	var baseline := INF
	var fitted_min := INF
	var fitted_max := -INF
	var frames := ceili(avatar.duration * 30.0)
	for i in range(frames + 1):
		anchor.global_position.y = floor_y
		avatar.sample_time(minf(avatar.duration, i / 30.0))
		baseline = minf(baseline, probe.lowest_y() - floor_y)
		EXECUTION.fit_board_pose(floor_y, anchor, probe)
		var fitted := probe.lowest_y() - floor_y
		fitted_min = minf(fitted_min, fitted)
		fitted_max = maxf(fitted_max, fitted)
	_check(_on_board(fitted_min) and _on_board(fitted_max), "%s %s stays flush at all baked frames" % [rig.id, pack])
	print("FLOOR %s %s raw_min=%.4f fitted=%.4f to %.4f" % [rig.id, pack, baseline, fitted_min, fitted_max])


func _test_pair_floor(first: Dictionary, second: Dictionary, pack: String, floor_y: float) -> void:
	var attacker: MOTION = first.avatar
	var victim: MOTION = second.avatar
	var a: Node3D = first.anchor
	var b: Node3D = second.anchor
	var a_skin: EXECUTION.CONTACT = first.probe
	var b_skin: EXECUTION.CONTACT = second.probe
	for actor: MOTION in [attacker, victim]:
		actor.translation_policy = "shared_world"
		actor.horizontal_motion_enabled = true
	attacker.set_motion(EXECUTION.path(pack), false, false)
	victim.set_motion(EXECUTION.path(pack, true), false, false)
	var end := minf(attacker.duration, victim.duration)
	var a_baseline := INF
	var b_baseline := INF
	var fitted_min := INF
	var fitted_max := -INF
	var roles_aligned := true
	for i in range(ceili(end * 30.0) + 1):
		a.global_position.y = floor_y
		b.global_position.y = floor_y
		var time := minf(end, i / 30.0)
		attacker.sample_time(time)
		victim.sample_time(time)
		var a_raw := a_skin.lowest_y() - floor_y
		var b_raw := b_skin.lowest_y() - floor_y
		a_baseline = minf(a_baseline, a_raw)
		b_baseline = minf(b_baseline, b_raw)
		EXECUTION.fit_board_pose(floor_y, a, a_skin, b, b_skin)
		var a_fit := a_skin.lowest_y() - floor_y
		var b_fit := b_skin.lowest_y() - floor_y
		var fitted := minf(a_fit, b_fit)
		fitted_min = minf(fitted_min, fitted)
		fitted_max = maxf(fitted_max, fitted)
		roles_aligned = roles_aligned and absf((a_fit - b_fit) - (a_raw - b_raw)) < 0.001
	_check(roles_aligned and _on_board(fitted_min) and _on_board(fitted_max),
		"%s %s and %s keep the authored separation with one board offset" % [pack, first.id, second.id])
	print("FLOOR %s %s/%s raw_a=%.4f raw_b=%.4f fitted=%.4f to %.4f" % [
		pack, first.id, second.id, a_baseline, b_baseline, fitted_min, fitted_max])


func _on_board(clearance: float) -> bool:
	return clearance >= 0.001 and clearance <= 0.008


func _fixture() -> Dictionary:
	var world := Node3D.new()
	root.add_child(world)
	var shop := SHOP.new()
	shop.start_new_run(140)
	shop.gold = 100
	shop.buy_offer(0)
	shop.deploy_from_bench(0, 4, 4)
	var phase := PHASE.new()
	var slots := SLOTS.new()
	slots.load_data()
	var court := COURT.instantiate()
	court.position = HOME.L1_ORIGIN
	world.add_child(court)
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	world.add_child(home)
	home.bind(shop, court, board, phase, slots)
	return {"world": world, "shop": shop, "phase": phase, "slots": slots, "court": court, "board": board, "home": home}


func _test_director() -> void:
	var fixture := _fixture()
	var home: HOME = fixture.home
	var shop: SHOP = fixture.shop
	var phase: PHASE = fixture.phase
	phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var id := int(shop.board[0].instance_id)
	var enemy_id := int(fixture.board.get_enemy_wave()[0].instance_id)
	var enemy_second := int(fixture.board.get_enemy_wave()[1].instance_id)
	var solo_id := int(fixture.board.get_enemy_wave()[2].instance_id)
	for resident_id: int in [id, HOME.enemy_visitor_id(enemy_id), HOME.enemy_visitor_id(enemy_second), HOME.enemy_visitor_id(solo_id)]:
		var resident: HOME.Resident = home._residents[resident_id]
		var actor := home._create_actor(resident.char_id, load(shop.get_unit_config(resident.char_id).vrm_path) as PackedScene)
		home._activate_actor(resident_id, resident, actor)
	var director := DIRECTOR.new()
	fixture.world.add_child(director)
	director.bind(shop, phase, home, fixture.board, fixture.court)
	director.set_process(false)
	phase.set_phase(PHASE.Phase.BATTLE)
	director._prepare_roster()
	await process_frame
	await process_frame
	var killer: DIRECTOR.Fighter = director._fighters[id]
	var victim: DIRECTOR.Fighter = director._fighters[enemy_id]
	var settled := director._engine.get_battle_status()
	settled.units = director._engine.get_units()
	var first := _stage_death(director, settled, id, enemy_id)
	var solo: DIRECTOR.Fighter = director._fighters[solo_id]
	var distant := {}
	for unit: Dictionary in settled.units:
		if unit.id == solo_id:
			unit.alive = false
			unit.cell = Vector2i(0, 8)
			distant = _death(id, unit)
	settled.deaths = [first, distant]
	director._tick_script = settled
	director._finish_tick()
	var tile: Vector3 = director._execution_pair.home
	_check(director.state == DIRECTOR.State.EXECUTION_RESOLVE and director._next.disabled
		and not director.next_tick() and director._execution_banner.visible, "death queues a nonblocking presentation and locks Tick advancement")
	_check(not killer.weapon._visible and not victim.weapon._visible, "paired presentation hides both weapons")
	_check(solo.fall_duration > 0.0 and not solo.downed and solo.avatar.motion_resource.get_file().begins_with("death_"),
		"an out-of-range death starts its solo clip in parallel")
	director.advance_playback(EXECUTION.ALIGN_TIME)
	var pack := String(director._execution_pair.pack)
	director.auto_play = true
	var locked_tick := director._engine.tick
	director.advance_playback(0.7)
	_check(director.auto_play and director._engine.tick == locked_tick, "auto-play waits through the execution")
	director.auto_play = false
	_check(killer.avatar.motion_resource == EXECUTION.path(pack) and victim.avatar.motion_resource == EXECUTION.path(pack, true)
		and killer.avatar.translation_policy == "shared_world" and victim.avatar.translation_policy == "shared_world"
		and is_equal_approx(killer.avatar.time, victim.avatar.time) and killer.anchor.global_transform == victim.anchor.global_transform,
		"paired VMD actors share stage, time, and authored role order")
	var floor_y := killer.floor_y
	var paired_low := minf(killer.board_contact.lowest_y(), victim.board_contact.lowest_y())
	_check(absf(paired_low - floor_y - EXECUTION.BOARD_CLEARANCE) < 0.002,
		"the live pair stage keeps its lowest contact above the tile with a shared root")
	var skip := InputEventKey.new()
	skip.physical_keycode = KEY_SPACE
	skip.pressed = true
	root.push_input(skip, true)
	director.advance_playback(DIRECTOR.EXECUTION_RETURN_TIME + 0.01)
	director.advance_playback(solo.fall_duration + STEP)
	_check(solo.downed and solo.avatar.motion_resource == EXECUTION.path(EXECUTION.BREATHING), "solo death transitions to breathing")
	_check(director.state == DIRECTOR.State.AWAITING_NEXT_TICK and killer.weapon._visible and not victim.weapon._visible
		and killer.anchor.global_position.is_equal_approx(tile), "Space skips safely, returns attacker and restores only their weapon")
	_check(_on_board(victim.board_contact.lowest_y() - victim.floor_y) and _on_board(solo.board_contact.lowest_y() - solo.floor_y),
		"paired and solo defeats settle onto the real tile surface without hovering")
	var down_time := victim.avatar.time
	director.advance_playback(victim.avatar.duration + 0.3)
	_check(victim.downed and victim.avatar.motion_resource == EXECUTION.path(EXECUTION.BREATHING)
		and is_equal_approx(victim.avatar.time, down_time + 0.3), "defeated victim continues the breathing loop while waiting for the next Tick")
	var final_victim: DIRECTOR.Fighter = director._fighters[enemy_second]
	settled.deaths = [_stage_death(director, settled, id, enemy_second)]
	settled.finished = true
	settled.winner = &"player"
	settled.enemy_alive = 0
	settled.won = true
	for unit: Dictionary in settled.units:
		if unit.side == &"enemy":
			unit.alive = false
	director._engine.finished = true
	director._engine.winner = &"player"
	director._engine._units.assign(settled.units)
	settled.post_battle_roster = director._engine._build_post_battle_roster()
	director._engine._last_tick = settled.duplicate(true)
	director._finish_tick()
	_check(director._execution_pair.pack == EXECUTION.FINAL, "elimination chooses the final hold pack")
	director.advance_playback(EXECUTION.ALIGN_TIME)
	var skip_button := director._execution_banner.find_children("*", "Button", true, false)[0] as Button
	skip_button.pressed.emit()
	director.advance_playback(STEP)
	_check(director.state == DIRECTOR.State.REPORT and not killer.weapon._visible and not final_victim.weapon._visible
		and killer.avatar.motion_resource == EXECUTION.path(EXECUTION.FINAL)
		and final_victim.avatar.motion_resource == EXECUTION.path(EXECUTION.FINAL, true)
		and is_equal_approx(killer.avatar.time, killer.avatar.duration),
		"final carry holds its synchronized end pose into the report")
	var ending_hips := final_victim.avatar._daily_bone_world("Hips")
	var ending_chest := killer.avatar._daily_bone_world("Chest")
	var ending_hand := killer.avatar._daily_bone_world("RightHand")
	var held: Dictionary = director.post_battle_roster.get("held_princess", {})
	_check(held.get("carrier_id") == id and held.get("victim_id") == enemy_second, "report identifies the exact final carry pair")
	var pool := MeshInstance3D.new()
	fixture.world.add_child(pool)
	var mask := Image.create_empty(SPA.MASK_SIZE, SPA.MASK_SIZE, false, Image.FORMAT_L8)
	mask.fill(Color.WHITE)
	pool.set_meta("spa_water_mask", mask)
	pool.set_meta("spa_water_bounds", Rect2(63.2, 76.55, 6.5, 2.2))
	var recovery := RECOVERY.new()
	fixture.world.add_child(recovery)
	recovery.set_physics_process(false)
	recovery.bind(shop, phase, home, fixture.slots, null, pool)
	director.post_battle_roster_ready.connect(recovery.set_roster)
	director.enter_rest()
	var transferred: RECOVERY.Body = recovery.bodies.get(enemy_second)
	var walking_carrier: RECOVERY.Hauler = recovery.haulers.get(id)
	if _check(transferred != null and walking_carrier != null and transferred.carried,
			"15:00 adopts the held pair directly into recovery"):
		var avatar := home.get_spa_recovery_avatar(id)
		_check(avatar == killer.avatar and walking_carrier.carrying == enemy_second and transferred.hauler == id
			and walking_carrier.state == RECOVERY.HaulState.CARRY_TO_SPA
			and walking_carrier.anchor.global_transform.is_equal_approx(held.frame)
			and avatar.motion_resource == HOME.WALK.resource_path
			and transferred.carry_actor.motion_resource == EXECUTION.path("carry_princess_walk_victim")
			and not transferred.model.simulator.is_simulating_physics(),
			"the same carrier immediately owns the walking carry with no ragdoll activation or lift replay")
		_check(transferred.model.get_hips_world_position().distance_to(ending_hips) < 0.002
			and avatar._daily_bone_world("Chest").distance_to(ending_chest) < 0.002
			and avatar._daily_bone_world("RightHand").distance_to(ending_hand) < 0.002,
			"both VRMs keep their world-space hold through the phase boundary")
		var kept_carry := true
		var kept_pose := true
		var held_fit := Vector2.ZERO
		var stepped_forward := 0
		for i in 1600:
			var previous := walking_carrier.position
			var hips := transferred.model.get_hips_world_position()
			recovery.step_logic(STEP)
			if transferred.transfer_from.is_finite() or not recovery.bodies.has(enemy_second):
				break
			var travel := (walking_carrier.position - previous).slide(Vector3.UP)
			if travel.length_squared() > 0.00000001:
				stepped_forward += 1
				kept_carry = kept_carry and travel.normalized().dot(walking_carrier.anchor.global_basis.z) > 0.5
			kept_carry = kept_carry and walking_carrier.state == RECOVERY.HaulState.CARRY_TO_SPA \
				and not transferred.model.simulator.is_simulating_physics()
			if i < 8:
				kept_pose = kept_pose and hips.distance_to(transferred.model.get_hips_world_position()) < 0.25
			elif transferred.carry_fit != null:
				for gap in transferred.carry_fit.gaps(walking_carrier.anchor.global_basis.z):
					held_fit = held_fit.max(gap.abs())
		_check(kept_pose, "the held victim blends into walking without a first-frame drop")
		_check(held_fit.x <= 0.01 and held_fit.y <= 0.01, "the transferred report pose settles onto both forearms on the route")
		_check(kept_carry and stepped_forward > 100 and walking_carrier.position.distance_to(RECOVERY.POOL_ENTRY) < 0.5,
			"the already-held pair walks forward all the way onto the B1 entry steps")
		for i in 60:
			recovery.step_logic(STEP)
		_check(not recovery.bodies.has(enemy_second) and recovery.haulers.has(enemy_second)
			and recovery.haulers[enemy_second].seat_token > 0, "the final victim joins B1 SPA after the walking carry")
		var report := director.post_battle_roster.duplicate(true)
		phase.set_phase(PHASE.Phase.MORNING_SHOP)
		await process_frame
		recovery.set_roster(report)
		phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
		var held_body: RECOVERY.Body = recovery.bodies.get(enemy_second)
		if _check(held_body != null and held_body.carried, "the real held-pair fixture can be staged again after dawn reset"):
			var hand := held_body.model.bone_world_position("RightHand")
			recovery.update_aim(hand, hand + Vector3.UP, Vector3.DOWN)
			_check(recovery.press_interact() and recovery.master_body == enemy_second and not held_body.carried
				and recovery.haulers[id].carrying == 0 and held_body.model.simulator.is_simulating_physics(),
				"Master can take over the final carry immediately through the normal grab interaction")
			recovery.release_master()

	await process_frame
	await process_frame
	_check(director.state == DIRECTOR.State.INACTIVE and director._execution_pair.is_empty(), "leaving battle clears the presentation queue")
	fixture.world.queue_free()
	await process_frame
	await process_frame


func _stage_death(director: DIRECTOR, tick: Dictionary, killer: int, victim: int) -> Dictionary:
	var death := {}
	for unit: Dictionary in tick.units:
		if unit.id == killer:
			unit.cell = Vector2i(4, 4)
			director._position(director._fighters[killer], director._world(unit.cell))
		elif unit.id == victim:
			unit.cell = Vector2i(4, 5)
			unit.alive = false
			director._position(director._fighters[victim], director._world(unit.cell))
			death = _death(killer, unit)
	return death


func _test_carry() -> void:
	var fixture := _fixture()
	var phase: PHASE = fixture.phase
	var recovery := RECOVERY.new()
	recovery.headless_logic_only = true
	fixture.world.add_child(recovery)
	recovery.bind(fixture.shop, phase, fixture.home, fixture.slots)
	var floor_point := Vector3(65.8, 3.455, 61.5)
	for mode: StringName in [EXECUTION.PRINCESS, EXECUTION.OTS]:
		var fallen := _enemy_row(fixture.shop, -21, "keqing", floor_point)
		fallen.transport = mode
		var carrier := _enemy_row(fixture.shop, -22, "ganyu", floor_point + Vector3(0.8, 0.0, 0.0))
		recovery.set_roster({"fallen_allies": [], "fallen_enemies": [fallen], "surviving_allies": [], "surviving_enemies": [carrier]})
		phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
		var body: RECOVERY.Body = recovery.bodies[-21]
		var hauler: RECOVERY.Hauler = recovery.haulers[-22]
		var lifted := false
		var moving := false
		var forward := true
		var grabbed := false
		var reached_water := false
		for i in 1600:
			var before := hauler.position
			var carry_before := hauler.state == RECOVERY.HaulState.CARRY_TO_SPA
			var stride := hauler.stride
			recovery.step_logic(STEP)
			lifted = lifted or hauler.state == RECOVERY.HaulState.LIFT_CORPSE
			if carry_before and hauler.state == RECOVERY.HaulState.CARRY_TO_SPA:
				var travel := (hauler.position - before).slide(Vector3.UP)
				if travel.length_squared() > 0.00000001:
					var heading := Vector3(sin(hauler.yaw), 0.0, cos(hauler.yaw))
					forward = forward and travel.normalized().dot(heading) > 0.5 and hauler.stride > stride
					moving = true
			if moving and not grabbed:
				recovery.update_aim(body.model.get_hips_world_position(), body.model.get_hips_world_position() + Vector3.UP, Vector3.DOWN)
				grabbed = recovery.press_interact() and recovery.master_body == -21
				if grabbed:
					_check(not body.carried and body.model.current_state == CORPSE.State.DRAGGING, String(mode) + " yields to Master manual dragging")
					recovery.release_master()
			if recovery.bodies.has(-21):
				reached_water = reached_water or body.wet_time > 0.0
			else:
				break
		_check(lifted and moving and forward and grabbed, String(mode) + " lifts and walks forward via distance-driven A05")
		_check(reached_water and not recovery.bodies.has(-21) and recovery.haulers.has(-21)
			and recovery.haulers[-21].seat_token > 0, String(mode) + " rejoins the normal B1 immersion and SPA seating flow")
		phase.set_phase(PHASE.Phase.MORNING_SHOP)
		_check(recovery.haulers.is_empty() and recovery.bodies.is_empty() and recovery.master_body == 0, String(mode) + " cleans up at dawn")
	fixture.world.queue_free()
	await process_frame
	await process_frame


func _test_live_carry() -> void:
	var fixture := _fixture()
	var phase: PHASE = fixture.phase
	var recovery := RECOVERY.new()
	fixture.world.add_child(recovery)
	recovery.set_physics_process(false)
	recovery.bind(fixture.shop, phase, fixture.home, fixture.slots)
	var point := Vector3(65.8, 3.455, 61.5)
	var ground := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(6.0, 0.2, 6.0)
	floor_shape.shape = slab
	ground.add_child(floor_shape)
	fixture.world.add_child(ground)
	ground.global_position = point - Vector3.UP * 0.1
	var fallen := _enemy_row(fixture.shop, -31, "keqing", point)
	fallen.transport = EXECUTION.PRINCESS
	var carrier_row := _enemy_row(fixture.shop, -32, "ganyu", point + Vector3(0.5, 0.0, 0.0))
	recovery.set_roster({"fallen_allies": [], "fallen_enemies": [fallen], "surviving_allies": [], "surviving_enemies": [carrier_row]})
	phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	await process_frame
	await process_frame
	var body: RECOVERY.Body = recovery.bodies.get(-31)
	var hauler: RECOVERY.Hauler = recovery.haulers.get(-32)
	if _check(body != null and hauler != null and hauler.avatar != null, "real carrier and physical victim load"):
		hauler.carrying = -31
		body.hauler = -32
		if _check(recovery._start_carry(hauler, body), "princess pickup reuses the defeated unit's physical VRM"):
			recovery._step_carry(hauler, body, 0.35, STEP)
			_check(not body.model.simulator.is_simulating_physics()
				and body.carry_actor.motion_resource == EXECUTION.path(EXECUTION.LIFT, true)
				and hauler.avatar.motion_resource == EXECUTION.path(EXECUTION.LIFT)
				and is_equal_approx(hauler.avatar.time, body.carry_actor.time)
				and not body.carry_actor.expression_driver.get_last_weights().is_empty(),
				"real pickup synchronizes both roles and the victim VMD face")
			recovery._step_carry(hauler, body, EXECUTION.duration(EXECUTION.LIFT, true), STEP)
			hauler.route = PackedVector3Array([hauler.position + hauler.anchor.global_basis.z])
			hauler.route_index = 0
			recovery._step_carry(hauler, body, 0.40, STEP)
			_check(hauler.state == RECOVERY.HaulState.CARRY_TO_SPA
				and hauler.avatar.motion_resource == HOME.WALK.resource_path and not hauler.carry_upper.is_empty()
				and body.carry_actor.motion_resource == EXECUTION.path("carry_princess_walk_victim")
				and body.carry_fit.gaps(hauler.anchor.global_basis.z)[0].abs().length() < 0.025,
				"live walking uses A05 legs, the upper-body hold, and a mounted victim")
			recovery._drop_body(-31)
			_check(not body.carried and body.carry_actor == null and body.model.simulator.is_simulating_physics(),
				"releasing the live pickup restores the original physical ragdoll")
	phase.set_phase(PHASE.Phase.MORNING_SHOP)
	fixture.world.queue_free()
	await process_frame
	await process_frame


func _test_carry_contact() -> void:
	var catalog := CATALOG.new()
	catalog.load_data()
	var stage := Node3D.new()
	root.add_child(stage)
	var ids := ["fu_xuan", "keqing", "raiden_shogun"]
	var worst_before := [Vector2.ZERO, Vector2.ZERO]
	var worst_after := [Vector2.ZERO, Vector2.ZERO]
	for carrier_id: String in ids:
		var carrier := _contact_avatar(stage, catalog.get_unit(carrier_id))
		EXECUTION.switch_pose(carrier, EXECUTION.path(EXECUTION.LIFT), true, true)
		carrier.sample_time(carrier.duration)
		var upper := EXECUTION.carry_upper_body(carrier)
		EXECUTION.switch_pose(carrier, HOME.WALK.resource_path, false, false)
		for victim_id: String in ids:
			var victim := _contact_avatar(stage, catalog.get_unit(victim_id))
			for mode in 2:
				var princess := mode == 0
				var clip := "carry_princess_walk_victim" if princess else "carry_ots_walk_victim"
				EXECUTION.switch_pose(victim, EXECUTION.path(clip), true, false)
				var fit := CARRY_CONTACT.new(carrier, victim, princess)
				var before := Vector2.ZERO
				var after := Vector2.ZERO
				var no_chest_overlap := true
				for i in 13:
					var fraction := i / 13.0
					carrier.rotation.y = 0.7 * (i % 3)
					victim.rotation.y = carrier.rotation.y
					var forward := carrier.global_basis.z
					carrier.sample_time(fraction * carrier.duration)
					EXECUTION.apply_carry_upper_body(carrier, upper)
					victim.sample_time(fraction * victim.duration)
					var old_mount := RECOVERY.PRINCESS_MOUNT if princess else RECOVERY.SHOULDER_MOUNT
					var hips := stage.to_global(carrier.basis * old_mount)
					victim.global_position += hips - victim._daily_bone_world("Hips")
					if not princess:
						carrier.fit_palm_to_surface("Right", stage.to_global(carrier.basis * Vector3(-0.16, 1.08, 0.23)), forward, 0.0)
					for gap in fit.gaps(forward):
						before = before.max(gap.abs())
					EXECUTION.apply_carry_upper_body(carrier, upper)
					victim.global_position += fit.target_hips(forward) - victim._daily_bone_world("Hips")
					fit.fit_arms(forward, 1.0)
					for gap in fit.gaps(forward):
						after = after.max(gap.abs())
					if princess:
						no_chest_overlap = no_chest_overlap and fit.chest_clearance(forward) >= 0.006
				worst_before[mode] = worst_before[mode].max(before)
				worst_after[mode] = worst_after[mode].max(after)
				_check(after.x <= 0.004 and after.y <= 0.004 and no_chest_overlap,
					"%s / %s: %s supports stay within 4 mm vertically and forward" % [carrier_id, victim_id, clip])
			victim.queue_free()
			await process_frame
		carrier.queue_free()
		await process_frame
	for mode in 2:
		var before_mm: Vector2 = worst_before[mode] * 1000.0
		var after_mm: Vector2 = worst_after[mode] * 1000.0
		print("%s max |vertical| / |forward| mm: %.2f / %.2f -> %.2f / %.2f" % [
			"Princess" if mode == 0 else "OTS", before_mm.x, before_mm.y, after_mm.x, after_mm.y])
	stage.queue_free()
	await process_frame


func _contact_avatar(parent: Node3D, unit: Dictionary) -> MOTION:
	var avatar := MOTION.new()
	avatar.model_resource = unit.vrm_path
	avatar.motion_resource = HOME.WALK.resource_path
	avatar.preview_pose_only = true
	avatar.horizontal_motion_enabled = false
	parent.add_child(avatar)
	avatar.position.y = float(unit.sole_offset)
	return avatar


func _enemy_row(shop: SHOP, id: int, char_id: String, point: Vector3) -> Dictionary:
	return {"enemy_id": id, "char_id": char_id, "position": point, "yaw": 0.0, "vrm_path": shop.get_unit_config(char_id).vrm_path}


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, description: String) -> bool:
	if ok:
		_pass += 1
	else:
		_fail += 1
		push_error("FAIL: " + description)
	return ok
