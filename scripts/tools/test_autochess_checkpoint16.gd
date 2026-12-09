extends SceneTree

const DESIRE := preload("res://scripts/autochess/autochess_desire_system.gd")
const AUTO := preload("res://scripts/island/island_autonomous_h_controller.gd")
const HOME := AUTO.HOME
const H := AUTO.H
const TACTILE := AUTO.TACTILE
const SHOP := AUTO.SHOP
const PHASE := AUTO.PHASE
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const DAILY := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const RUN := preload("res://scripts/autochess/autochess_run_state.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const FLOOR := "l1_lounge_floor"
const PAIR_CLIP := "mmd_86e40adc8f14_all"

var _pass := 0
var _fail := 0
var _world: Node3D
var _shop := SHOP.new()
var _phase := PHASE.new()
var _slots := DAILY.new()
var _home: HOME
var _h: H
var _auto: AUTO
var _tactile: TACTILE
var _player: AUTO.PLAYER
var _camera: Camera3D
var _ui_blocked := true
var _ally: int
var _other: int
var _enemy: int


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var baseline := _orphans()
	_test_simulation()
	_test_capacity()
	_test_attraction_at_capacity()
	if await _setup_villa():
		await _test_roster()
		_test_anchor_filter()
		_test_water_paths()
		_test_endure_and_seated_solo()
		await _test_solo_attraction_and_pair()
		await _test_approach()
		await _test_live_paired_takeover()
		await _test_preemption()
		_test_manual_capacity()
	_world.queue_free()
	await process_frame
	await process_frame
	_check(_orphans() == baseline, "the villa and every autonomous stage release all nodes")
	print("Autochess checkpoint 16: %d/%d PASS" % [_pass, _pass + _fail])
	quit(int(_fail > 0))


func _test_simulation() -> void:
	var model := DESIRE.new(164)
	var a := model.register_actor("1", "ally")
	var b := model.register_actor("-1", "enemy")
	var positions := {"1": Vector3.ZERO, "-1": Vector3(4, 0, 0)}
	var eligible := {"1": true, "-1": true}
	_check(a.faction == "ally" and b.faction == "enemy" and a.base_rate >= 0.42 and b.base_rate <= 0.62
		and a.check_cooldown >= 10.2 and b.check_cooldown <= 13.8, "both factions receive real-time clocks and independent seeded rates")
	model.step(4.0, positions, eligible, {})
	_check(a.desire >= a.base_rate * 4.0 and b.desire >= b.base_rate * 4.0, "both factions gain desire from elapsed seconds")
	var before := a.desire
	model.step(300.0, positions, eligible, {}, {}, 0, true)
	_check(a.desire == before, "active battle suspends real-time desire and autonomous state timers")
	model.apply_tactile_boost("1", 1.5)
	_check(is_equal_approx(a.desire - before, 9.0), "tactile boost adds exactly six points per second")
	for i in 3:
		var test := [Vector2(60.0, 0.119202922), Vector2(80.0, 0.476208456), Vector2(100.0, 0.859305873)][i] as Vector2
		_check(absf(DESIRE.failure_probability(test.x) - test.y) < 0.0001, "logistic curve matches the specified value at %d" % int(test.x))
	_check(DESIRE.crowd_scale(8, 1) == 1.0 and DESIRE.crowd_scale(9, 2) == 0.65
		and DESIRE.crowd_scale(14, 3) == 0.0 and DESIRE.crowd_scale(15, 3) == 0.65, "adaptive cap and damping match all population boundaries")
	var passes := []
	model.endurance_passed.connect(func(id): passes.append(id))
	a.desire = 81.0
	a.check_cooldown = 0.0
	model.step(0.01, positions, eligible, {}, {}, 2)
	_check(a.state == DESIRE.State.ENDURE_PAUSE and a.state_timer == 1.8 and passes == ["1"],
		"a crowded endurance pass emits the pause hook and counts manual groups")
	model.step(1.81, positions, eligible, {})
	_check(a.state == DESIRE.State.IDLE and a.check_cooldown >= 10.2 and a.check_cooldown <= 13.8, "endure pause ends with a newly jittered check clock")
	a.state = DESIRE.State.SOLO_MASTURBATE
	a.state_timer = 0.01
	model.step(0.02, positions, eligible, {})
	_check(a.state == DESIRE.State.SAGE and a.desire == 0.0 and a.sage_timer >= 70.0 and a.sage_timer <= 110.0,
		"natural solo completion clears desire and starts the 70 to 110 second sage period")
	model.apply_tactile_boost("1", 10.0)
	_check(a.desire == 0.0, "sage is immune to tactile boost")
	model.step(3.0, positions, eligible, {})
	_check(is_equal_approx(a.desire, 0.6 * a.base_rate), "sage gains exactly 20 percent of the base rate")
	a.desire = 60.0
	a.check_cooldown = 0.0
	b.state = DESIRE.State.SOLO_MASTURBATE
	b.state_timer = 20.0
	model.step(2.0, positions, eligible, {"free": Vector3.ONE})
	_check(a.state == DESIRE.State.SAGE and a.desire == 30.0 and model.reservations.is_empty(), "sage stays capped and cannot be attracted or checked")
	model.step(a.sage_timer + 0.01, positions, eligible, {})
	_check(a.state == DESIRE.State.IDLE and a.check_cooldown >= 10.2, "sage expiration returns to idle with a fresh check")


func _test_capacity() -> void:
	for n: int in [6, 12, 20]:
		var model := DESIRE.new(945)
		var positions := {}
		var eligible := {}
		for i in n:
			var id := str(i + 1)
			model.register_actor(id, "ally" if i % 2 == 0 else "enemy")
			positions[id] = Vector3(float(i % 5) * 1.3, 0, float(i) / 5.0)
			eligible[id] = true
		var anchors := {"a": Vector3(1, 0, 1), "b": Vector3(2, 0, 2), "c": Vector3(3, 0, 3), "d": Vector3(4, 0, 4)}
		var peak := 0
		var low := INF
		var minutes_high := 0
		for i in 2400:
			model.step(0.5, positions, eligible, anchors)
			for actor: DESIRE.ActorState in model.actors.values():
				if actor.state == DESIRE.State.PAIR_WALK_TO_ANCHOR and DESIRE.is_pair_leader(actor):
					model.start_paired(actor.actor_id)
			var groups := model.group_count()
			peak = maxi(peak, groups)
			if i >= 240:
				low = minf(low, float(groups))
				minutes_high += int(groups >= 3)
		_check(peak == DESIRE.group_cap(n) and low < peak and (n != 20 or minutes_high > 100),
			"%d actors fluctuate below the cap and reach peak %d" % [n, peak])


func _test_attraction_at_capacity() -> void:
	var model := DESIRE.new(170)
	var a := model.register_actor("a", "enemy")
	var b := model.register_actor("b", "enemy")
	var c := model.register_actor("c", "ally")
	var outside := model.register_actor("outside", "ally")
	var positions := {"a": Vector3.ZERO, "b": Vector3.RIGHT * 3.0,
		"c": Vector3.BACK * 14.0, "outside": Vector3.LEFT * 7.0}
	var eligible := {"a": true, "b": true, "c": true, "outside": true}
	a.state = DESIRE.State.SOLO_MASTURBATE
	a.state_timer = 32.0
	b.desire = 53.0
	c.state = DESIRE.State.SOLO_MASTURBATE
	c.state_timer = 32.0
	model.step(0.02, positions, eligible, {"far": Vector3(9, 0, 5), "near": Vector3(2, 0, 1)})
	_check(a.state == DESIRE.State.PAIR_WALK_TO_ANCHOR and a.partner_id == "b" and b.anchor_id == "near"
		and model.group_count() == 2 and outside.pending_attracted_by.is_empty(),
		"two enemies can upgrade a solo at the group cap, selecting the closest anchor with no aura past six metres")
	model.step(25.0, positions, eligible, {})
	_check(a.state == DESIRE.State.IDLE and b.state == DESIRE.State.IDLE and model.reservations.is_empty(),
		"a pair that never reaches furniture times out and releases both actors and the anchor")


func _setup_villa() -> bool:
	_world = Node3D.new()
	root.add_child(_world)
	_shop.start_new_run(148)
	_shop.gold = 100
	_ally = _buy("keqing")
	_other = _buy("noelle")
	var court := COURT.instantiate()
	court.position = HOME.L1_ORIGIN
	_world.add_child(court)
	var board := BOARD.new()
	board.headless_logic_only = true
	_world.add_child(board)
	board.bind(_shop, court, _phase)
	_home = HOME.new()
	_world.add_child(_home)
	_slots.load_data()
	_home.bind(_shop, court, board, _phase, _slots)
	_home.set_process(false)
	_player = PLAYER.instantiate()
	_world.add_child(_player)
	_player.set_physics_process(false)
	_camera = Camera3D.new()
	_world.add_child(_camera)
	_camera.make_current()
	_h = H.new()
	_world.add_child(_h)
	if not _check(_h.bind(RUN.new(_shop), _phase, _home, _player), "loads the 60-motion H catalog and authored anchors"):
		return false
	_h.daily_slots = _slots
	_h.set_process(false)
	_tactile = TACTILE.new()
	_world.add_child(_tactile)
	_tactile.bind(_player, _home, _phase, [_home, _h], Callable())
	_tactile.set_process(false)
	_tactile.set_physics_process(false)
	_auto = AUTO.new()
	_world.add_child(_auto)
	_auto.bind(_home, _h, _tactile, _phase, _shop, _player, func() -> bool: return _ui_blocked)
	_auto.set_process(false)
	return _check(_ally > 0 and _other > 0 and await _load_residents(2), "the villa stages real resident VRMs")


func _test_roster() -> void:
	_auto.step_logic(2.0)
	var a: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
	var morning := a.desire
	_phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var rows := _home.get_enemy_visitors()
	if not _check(not rows.is_empty() and await _load_residents(2 + rows.size()), "loads the actual guest wave"):
		return
	_enemy = int(rows[0].instance_id)
	for i in 5:
		_home.step_logic(1.0)
	_auto.step_logic(1.0)
	var b: DESIRE.ActorState = _auto.desire.actors[str(_enemy)]
	_check(a.desire > morning and b.faction == "enemy" and b.desire >= b.base_rate, "visitor and allied desire advance at 11:00")
	var guest_desire := b.desire
	_phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
	_auto.step_logic(1.0)
	_check(b.desire > guest_desire, "noon neither resets guest desire nor gates the real-time clock")
	_phase.set_phase(PHASE.Phase.BATTLE_PREP)
	var prep := a.desire
	_auto.step_logic(1.0)
	_check(a.desire > prep, "preparation keeps the real-time clock active")
	_phase.set_phase(PHASE.Phase.BATTLE)
	var frozen := a.desire
	_auto.step_logic(8.0)
	_check(a.desire == frozen, "battle phase freezes the villa scheduler")
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	var row: Dictionary = rows[0]
	_home.adopt_postbattle_enemy_visitor({"enemy_id": row.enemy_id, "char_id": row.char_id, "vrm_path": row.vrm_path, "star": row.star},
		Vector3(65.6, 4, 56), 0.0)
	if _check(await _load_residents(3), "SPA-returned enemy joins the real resident pool"):
		_auto.step_logic(1.0)
		_check(_auto.desire.actors[str(_enemy)] == b and b.desire > guest_desire and a.desire > frozen,
			"the post-battle guest keeps the same desire record and resumes growth")


func _test_anchor_filter() -> void:
	var anchors := _h.get_autonomous_pair_anchors()
	_check(H.MAX_ACTIVE_GROUPS == 4 and anchors.size() >= 10, "the H stage supports four groups and offers authored 2-person anchors")
	for bad: String in ["l1_dining_chair", "l2_suite_01_stool", "b1_shower_glass"]:
		_check(not anchors.has(bad) and not _h.reserve_autonomous_anchor(bad, [_ally, _enemy]),
			bad + " rejects paired reservations")
	_check(anchors.keys().all(func(id):
		return int(_h.catalog.get_anchor(id).max_actors) >= 2 and _h.catalog.list_compatible_animations_for_anchor(id, 2).any(
			func(profile): return int(profile.actor_count) == 2 and profile.roles.size() == 2)),
		"every offered anchor has a compatible two-role animation")
	_check(_h.reserve_autonomous_anchor(FLOOR, [_ally, _enemy]) and not _h.reserve_autonomous_anchor(FLOOR, [_other, _enemy])
		and not _h.get_autonomous_pair_anchors().has(FLOOR), "a walking reservation removes the anchor from other pairs")
	_h.release_autonomous_anchor(FLOOR)
	_check(_h.get_autonomous_pair_anchors().has(FLOOR), "released walking reservation becomes available again")


func _test_water_paths() -> void:
	var access := _home.autonomous_water_access(_h.catalog.get_anchor("b1_spa_shallow_water"))
	var terrace := _home.autonomous_water_access(_h.catalog.get_anchor("l2_round_pool_shallow"))
	_check(access.size() == 6 and access[-1].y < 0.0 and terrace.size() == 3 and terrace[1].y > terrace[0].y,
		"both pools use the surveyed step paths for autonomous arrivals")
	_stage(_ally, access[0])
	_home.begin_autonomous_control(_ally)
	_home.set_autonomous_destination(_ally, _h.autonomous_anchor_point("b1_spa_shallow_water"), access)
	for i in 90:
		if _home.step_autonomous_walk(_ally, 0.1):
			break
	_home.end_autonomous_control(_ally)
	var resident: HOME.Resident = _home._residents[_ally]
	_check(resident.route.size() >= access.size() and resident.route[0] == access[-1]
		and resident.route[access.size() - 1] == access[0],
		"leaving a pool encounter routes forward back through the same steps")
	_stage(_ally, Vector3(65.6, 4, 56))


func _test_endure_and_seated_solo() -> void:
	_stage(_ally, Vector3(65.6, 4, 56))
	_clear_desire()
	var actor: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
	actor.state = DESIRE.State.ENDURE_PAUSE
	actor.state_timer = DESIRE.ENDURE_TIME
	_auto.step_logic(0.8)
	var avatar := _home.autonomous_avatar(_ally)
	_check(_home._autonomous_control.has(_ally) and avatar.expression_driver.get_last_weights().get("wince", 0.0) > 0.12
		and avatar.expression_driver.get_last_weights().get("blush", 0.0) > 0.1, "the villa endure hook pauses and applies a soft facial pulse")
	_auto.step_logic(1.01)
	_check(not _home._autonomous_control.has(_ally), "enduring resident resumes normal control after 1.8 seconds")
	if not _check(_home.assign_daily_slot(_ally, "lounge_sofa_01", true), "stages a real sofa for the seated animation"):
		return
	for i in 80:
		_home._step_resident(_ally, _home._residents[_ally], 0.1)
		if _home.get_resident_state(_ally) == HOME.ResidentState.DAILY_OCCUPY:
			break
	if not _check(_home.get_resident_state(_ally) == HOME.ResidentState.DAILY_OCCUPY, "the resident finishes sitting before solo playback"):
		return
	_home._update_actor_pose(_ally, _home._residents[_ally], 0.0)
	var seat := _home.get_resident_position(_ally)
	var hips := avatar._daily_bone_world("Hips")
	actor.state = DESIRE.State.SOLO_MASTURBATE
	actor.state_timer = 35.0
	_auto.step_logic(0.3)
	_check(avatar.motion_resource == AUTO.SEATED_SOLO and _home.get_resident_position(_ally) == seat
		and avatar._daily_bone_world("Hips").distance_to(hips) < 0.005
		and _slots.claim_slot(_ally) == "lounge_sofa_01", "seated solo uses the authored clip while preserving the occupied cushion")
	_auto.interrupt_actor(_ally)
	_home.release_daily_slot(_ally)


func _test_solo_attraction_and_pair() -> void:
	_clear_desire()
	var first := Vector3(65.1, 4, 55.85)
	_stage(_ally, first)
	_stage(_enemy, Vector3(67.0, 4, 55.85))
	_stage(_other, Vector3(74.4, 4, 64))
	var ally: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
	var enemy: DESIRE.ActorState = _auto.desire.actors[str(_enemy)]
	ally.desire = 100.0
	ally.check_cooldown = 0.0
	_auto.desire.rng.seed = 7
	if not _check(_force_decision(_ally, DESIRE.State.SOLO_MASTURBATE), "an actual failed check selects on-the-spot solo"):
		return
	var solo_avatar := _home.autonomous_avatar(_ally)
	_check(solo_avatar.motion_resource == AUTO.STANDING_SOLO and _home.get_resident_position(_ally) == first
		and ally.state_timer >= 28.0 and ally.state_timer <= 42.0
		and solo_avatar.expression_driver.get_last_weights().get("blush", 0.0) >= 0.25,
		"standing solo plays its real asset and expression layer without moving")
	var before := enemy.desire
	_auto.step_logic(0.5)
	_check(enemy.desire >= before + (enemy.base_rate + 0.55) * 0.5 - 0.000001,
		"the nearby enemy receives the specified 6 metre aura")
	enemy.desire = 53.0
	_auto.desire._attraction_time = 0.0
	_auto.step_logic(0.01)
	var anchor := ally.anchor_id
	if not _check(ally.state == DESIRE.State.PAIR_WALK_TO_ANCHOR and enemy.partner_id == str(_ally)
			and not anchor.is_empty() and _h._autonomous_reservations.has(anchor) and _auto.desire.group_count() == 1,
			"nearby enemy upgrades the solo to one reserved cross-faction pair"):
		return
	if not _check(await _wait_for_pair(ally), "both residents walk to the reservation and the real H cast becomes ready"):
		return
	var group: Dictionary = _h._groups[anchor]
	_check(group.actors.size() == 2 and _h.catalog.get_animation_profile(group.animation).actor_count == 2
		and _home.is_h_performance_borrowed(_ally) and _home.is_h_performance_borrowed(_enemy)
		and ally.state_timer >= 48.0 and ally.state_timer <= 68.0, "paired playback uses the existing stage and borrows both resident actors")
	_auto.step_logic(ally.state_timer + 0.02)
	_check(ally.state == DESIRE.State.SAGE and enemy.state == DESIRE.State.SAGE and ally.desire == 0.0 and enemy.desire == 0.0
		and not _h.is_autonomous_group(anchor) and not _h._autonomous_reservations.has(anchor)
		and not _home.is_h_performance_borrowed(_ally) and not _home.is_h_performance_borrowed(_enemy),
		"natural paired completion returns both actors to sage and frees the reservation")


func _test_approach() -> void:
	for walk_away in [false, true]:
		_clear_desire()
		_stage(_ally, Vector3(64.0, 4, 55.0))
		_player.global_position = Vector3(65.7, 4, 55.5)
		_player.visual.rotation.y = -PI / 2.0
		_ui_blocked = false
		if not _check(_force_decision(_ally, DESIRE.State.APPROACH_PLAYER), "the 25 percent branch invites an available nearby Master"):
			_ui_blocked = true
			return
		var actor: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
		var start := _home.get_resident_position(_ally)
		for i in 100:
			_auto.step_logic(0.1)
			if actor.invitation_reached:
				break
		var arrived := _home.get_resident_position(_ally)
		_auto.step_logic(0.5)
		var toward := (_player.global_position - arrived).normalized()
		_check(actor.invitation_reached and arrived.distance_to(start) > 0.1 and absf(arrived.distance_to(_player.global_position) - 1.2) < 0.025
			and _home._active[_ally].anchor.global_basis.z.dot(toward) > 0.95,
			"the invite walks to 1.2 metres, stops, and faces Master")
		if walk_away:
			_player.global_position += Vector3.BACK * 7.0
			_auto.step_logic(0.1)
		else:
			_auto.step_logic(9.6)
		_check(actor.state == DESIRE.State.SOLO_MASTURBATE and _home.get_resident_position(_ally) == arrived,
			"the invitation falls back in place after Master leaves" if walk_away else "the invitation falls back in place after ten seconds")
	_ui_blocked = true


func _test_live_paired_takeover() -> void:
	_clear_desire()
	_stage(_ally, Vector3(65.35, 4, 55.7))
	_stage(_enemy, Vector3(66.7, 4, 55.7))
	_auto.desire.actors[str(_enemy)].desire = 70.0
	_h._rng.seed = 12
	var actor: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
	if not _check(_force_decision(_ally, DESIRE.State.PAIR_WALK_TO_ANCHOR) and await _wait_for_pair(actor),
			"stages another live ally and enemy pair for player takeover"):
		return
	var anchor := actor.anchor_id
	var group: Dictionary = _h._groups[anchor]
	var role: int = group.slots.find(_ally)
	var avatar: AUTO.MOTION = group.actors[role]
	_tactile._sync_targets()
	var target: TACTILE.Target = _tactile._targets.get(avatar.get_instance_id())
	if not _check(target != null and target.owner_id == _ally, "an autonomous stage exposes the same resident identity to tactile"):
		return
	var area: Area3D = target.component.targets[0]
	var forward := avatar.global_basis.z
	_player.global_position = _home.get_resident_position(_ally)
	await physics_frame
	await process_frame
	_camera.global_position = area.global_position + forward * 0.65
	_camera.look_at(area.global_position)
	await physics_frame
	await process_frame
	_check(_tactile._press_at(_camera.unproject_position(area.global_position), _camera)
		and _tactile.get_contact_resident_id() == _ally and _tactile._current.avatar == _home.autonomous_avatar(_ally)
		and not _h.is_autonomous_group(anchor) and not _h._autonomous_reservations.has(anchor)
		and not _home._autonomous_control.has(_enemy), "tactile takes over a live paired role and returns the partner and anchor")
	_tactile.interrupt()


func _test_preemption() -> void:
	_clear_desire()
	_stage(_ally, Vector3(65.5, 4, 56.0))
	_check(_force_decision(_ally, DESIRE.State.SOLO_MASTURBATE) and _h.set_assignment_mode(true)
		and not _home._autonomous_control.has(_ally), "opening manual H immediately ends ongoing autonomy")
	_h.set_assignment_mode(false)
	_check(_force_decision(_ally, DESIRE.State.SOLO_MASTURBATE) and _h.start_performance(FLOOR, PAIR_CLIP, [_ally, _other]).ok
		and not _home._autonomous_control.has(_ally), "direct manual assignment can take an autonomous resident")
	_h.stop_all_performances()
	_stage(_ally, Vector3(65.5, 4, 56.0))
	if _check(_force_decision(_ally, DESIRE.State.SOLO_MASTURBATE), "starts a real solo for mouse takeover"):
		_tactile._sync_targets()
		var avatar := _home.autonomous_avatar(_ally)
		var target: TACTILE.Target = _tactile._targets.get(avatar.get_instance_id())
		if _check(target != null, "solo resident keeps the existing tactile targets"):
			var area: Area3D = target.component.targets[0]
			var forward := avatar.global_basis.z
			_player.global_position = avatar.global_position + forward * 1.0
			await physics_frame
			await process_frame
			_camera.global_position = area.global_position + forward * 1.0
			_camera.look_at(area.global_position)
			await physics_frame
			await process_frame
			var actor: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
			actor.desire = 50.0
			if _check(_tactile._press_at(_camera.unproject_position(area.global_position), _camera)
					and _home.tactile_resident_id == _ally and not _home._autonomous_control.has(_ally),
					"the real mouse pick cancels solo and transfers pose ownership to tactile"):
				_tactile._process(0.5)
				_check(is_equal_approx(actor.desire, 53.0), "the actual hold signal applies six desire points per second")
			_tactile.interrupt()
	_clear_desire()
	_stage(_ally, Vector3(65.1, 4, 55.85))
	_stage(_other, Vector3(67, 4, 55.85))
	var first: DESIRE.ActorState = _auto.desire.actors[str(_ally)]
	_auto.desire.actors[str(_other)].desire = 75.0
	if _check(_force_decision(_ally, DESIRE.State.PAIR_WALK_TO_ANCHOR), "stages an ally pair in transit before battle"):
		var anchor := first.anchor_id
		_phase.set_phase(PHASE.Phase.BATTLE)
		_check(_auto._pairs.is_empty() and _home._autonomous_control.is_empty() and _h._autonomous_reservations.is_empty()
			and not _slots._active_h.has(anchor), "battle immediately clears walking pairs, solo control and furniture locks")
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	_clear_desire()
	_stage(_other, Vector3(66.0, 4.0, 57.0))
	if _check(_force_decision(_other, DESIRE.State.SOLO_MASTURBATE), "starts autonomy on a removable operator"):
		var index := _shop.bench.find_custom(func(row): return int(row.instance_id) == _other)
		_shop.sell_bench_unit(index)
		_auto.step_logic(0.01)
		_check(not _auto.desire.actors.has(str(_other)) and not _home._autonomous_control.has(_other),
			"selling immediately releases the presentation and removes the simulation actor")


func _test_manual_capacity() -> void:
	_clear_desire()
	_h.logic_only = true
	var ids := [_ally, _buy("ningguang"), _buy("ganyu"), _buy("keqing"), _buy("fischl")]
	var seats := ["l1_lounge_sofa", "l1_dining_chair", "l2_terrace_sofa", "l2_suite_01_stool", "l2_suite_03_sofa"]
	var all_four := true
	for i in 4:
		var clips := _h.catalog.list_compatible_animations_for_anchor(seats[i], 1)
		var result := _h.start_performance(seats[i], clips[0].id, [ids[i]]) if not clips.is_empty() else {}
		all_four = result.get("ok", false) and all_four
	_check(all_four and _h.get_active_group_count() == 4 and _h.get_manual_group_count() == 4, "the existing playback stage runs four independent groups")
	var fifth := _h.catalog.list_compatible_animations_for_anchor(seats[4], 1)
	_check(not fifth.is_empty() and _h.start_performance(seats[4], fifth[0].id, [ids[4]]).get("reason") == "capacity",
		"the stage rejects a fifth group")
	_h.stop_all_performances()


func _wait_for_pair(actor: DESIRE.ActorState) -> bool:
	for i in 250:
		_auto.step_logic(0.08)
		_h._step_performances(0.08)
		if actor.state == DESIRE.State.PAIRED_H:
			return true
		if actor.state != DESIRE.State.PAIR_WALK_TO_ANCHOR:
			return false
		await process_frame
	return false


func _force_decision(id: int, expected: int) -> bool:
	var actor: DESIRE.ActorState = _auto.desire.actors[str(id)]
	for trial in 80:
		_auto.interrupt_actor(id)
		actor.desire = 100.0
		actor.check_cooldown = 0.0
		_auto.desire.rng.seed = trial
		_auto.step_logic(0.001)
		if actor.state == expected:
			return true
	return false


func _clear_desire() -> void:
	_auto._interrupt_all()
	for actor: DESIRE.ActorState in _auto.desire.actors.values():
		actor.state = DESIRE.State.IDLE
		actor.desire = 0.0
		actor.check_cooldown = 12.0


func _stage(id: int, point: Vector3) -> void:
	_home.release_daily_slot(id)
	var resident: HOME.Resident = _home._residents[id]
	resident.position = point
	resident.graph_anchor = _home._spa_route_node(point)
	resident.entry_points.clear()
	resident.route.clear()
	resident.state = HOME.ResidentState.HOME_IDLE
	resident.idle_remaining = 100.0
	_home._update_actor_pose(id, resident, 0.0)


func _buy(char_id: String) -> int:
	_shop.offers[0] = {"char_id": StringName(char_id), "cost": int(_shop.get_unit_config(char_id).cost)}
	var result := _shop.buy_offer(0)
	return int(result.get("instance_id", 0)) if result.ok else 0


func _load_residents(count: int) -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_home._poll_actor_load()
		if _home._active.size() >= count:
			return true
		await process_frame
	return false


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, description: String) -> bool:
	if ok:
		_pass += 1
	else:
		_fail += 1
		push_error("FAIL: " + description)
	return ok
