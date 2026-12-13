extends SceneTree

const COORDINATOR := preload("res://scripts/island/island_tactile_interaction_controller.gd")
const TACTILE := COORDINATOR.TACTILE
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const SHOP_CONTROLLER := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const H := preload("res://scripts/island/island_h_interaction_controller.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const STATE := preload("res://scripts/autochess/autochess_run_state.gd")
const PLAYER_SCENE := preload("res://scenes/characters/world_lumine.tscn")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")
const SHOP_SCENE := preload("res://scenes/island/l1_summoning_shop.tscn")
const STEP := 1.0 / 60.0

var _ok := 0
var _failed := 0
var _ui_open := false
var _world: Node3D
var _player: COORDINATOR.PLAYER
var _camera: Camera3D
var _shop: SHOP
var _controller: SHOP_CONTROLLER
var _home: HOME
var _phase := PHASE.new()
var _slots := SLOTS.new()
var _director: DIRECTOR
var _performance: H
var _tactile: COORDINATOR


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var baseline := _orphans()
	_test_flat_rig()
	if await _setup():
		var ally := int(_shop.board[0].instance_id)
		await _test_walking_resident(ally)
		await _test_overlay(_controller._slots[0].actor.node, "shop pedestal")
		await _test_reserved_walk(ally)
		await _test_seated_resident(ally)
		await _test_performer(ally)
		await _test_battle(ally)
		_phase.set_phase(PHASE.Phase.MORNING_SHOP)
		await _test_parking()
	_world.queue_free()
	await process_frame
	await process_frame
	_check(_orphans() == baseline, "fixture and all tactile attachments free with zero orphan nodes")
	print("Autochess checkpoint 15: %d/%d PASS" % [_ok, _ok + _failed])
	quit(int(_failed > 0))


func _setup() -> bool:
	_world = Node3D.new()
	root.add_child(_world)
	var stall := SHOP_SCENE.instantiate() as Node3D
	stall.position = HOME.L1_ORIGIN
	_world.add_child(stall)
	_controller = stall.get_node("ShopController")
	_controller.set_process(false)
	_controller._preview = true
	_controller.bind_day_phase(_phase)
	_shop = _controller.shop_system
	_shop.start_new_run(148)
	_shop.gold = 100
	_shop.offers[0] = {"char_id": &"keqing", "cost": int(_shop.get_unit_config("keqing").cost)}
	if not _check(_shop.buy_offer(0).ok and _shop.deploy_from_bench(0, 4, 4).ok, "fixture deploys a real VRM"):
		return false
	_shop.offers[0] = {"char_id": &"noelle", "cost": int(_shop.get_unit_config("noelle").cost)}
	_controller.sync_initial_offers()
	var court := COURTYARD.instantiate() as Node3D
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
	_controller.bind_home_residents(_home)
	_player = PLAYER_SCENE.instantiate()
	_world.add_child(_player)
	_player.set_physics_process(false)
	_controller.bind_player(_player)
	_camera = Camera3D.new()
	_world.add_child(_camera)
	_camera.make_current()
	_director = DIRECTOR.new()
	_world.add_child(_director)
	_director.bind(_shop, _phase, _home, board, court)
	_director.set_process(false)
	_performance = H.new()
	_world.add_child(_performance)
	if not _check(_performance.bind(STATE.new(_shop), _phase, _home, _player), "loads villa performance controller"):
		return false
	_performance.daily_slots = _slots
	_tactile = COORDINATOR.new()
	_world.add_child(_tactile)
	_tactile.bind(_player, _home, _phase, [_home, _controller, _director, _performance], func() -> bool: return _ui_open)
	_tactile.set_process(false)
	_tactile.set_physics_process(false)
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_home._poll_actor_load()
		_controller._process(STEP)
		if _home._active.size() == 1 and _controller._slots[0].actor != null:
			_tactile._sync_targets()
			return _check(_tactile._targets.size() >= 2 and _tactile._targets.values().all(
				func(target): return not target.component.is_processing_unhandled_input() and not target.component.is_physics_processing()),
				"registers resident and pedestal VRMs without giving their components input ownership")
		await process_frame
	return _check(false, "live resident and pedestal load before the deadline")


func _test_flat_rig() -> void:
	var actor := Node3D.new()
	root.add_child(actor)
	var skeleton := Skeleton3D.new()
	actor.add_child(skeleton)
	skeleton.add_bone("Hips")
	skeleton.add_bone("Chest")
	skeleton.add_bone("UpperChest")
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_parent(2, 1)
	var component := TACTILE.new()
	component.externally_driven = true
	actor.add_child(component)
	component.setup(actor, skeleton)
	var resolved := TACTILE._resolve_chest_bones(skeleton)
	_check(resolved.pairs.size() == 2 and resolved.pairs.all(func(row): return not row.deformable)
		and component.targets.size() == 3 and component.target_bone_slot[0] == -1 and component.target_bone_slot[1] == -1
		and 1 not in component.pose.bones and 2 not in component.pose.bones, "flat rigs keep both chest pick zones and exclude Chest and UpperChest from drag")
	actor.queue_free()


func _test_walking_resident(id: int) -> void:
	var resident: HOME.Resident = _home._residents[id]
	_home._start_home_walk(id, resident, true)
	_home._update_actor_pose(id, resident, 0.0)
	var route := resident.route.duplicate()
	var start := resident.position
	var avatar: COORDINATOR.MOTION = _home._active[id].avatar
	var target: COORDINATOR.Target = _tactile._targets[avatar.get_instance_id()]
	var chest := await _aim(target, "chest_l")
	# Test the real ray and player range before taking ownership of the pose.
	var close_point := _player.global_position
	_player.global_position += Vector3.BACK * 6.0
	_check(not _tactile._press_at(chest, _camera), "camera hit outside player reach cannot start contact")
	_player.global_position = close_point
	var camera_point := _camera.global_position
	_camera.global_position += _camera.global_basis.z * 16.0
	_check(not _tactile._press_at(chest, _camera), "camera rays stop at 14.0 metres")
	_camera.global_position = camera_point
	_ui_open = true
	_check(not _tactile._press_at(chest, _camera), "blocking UI prevents contact")
	_ui_open = false
	_player.set_corpse_dragging(true)
	_check(not _tactile._press_at(chest, _camera), "corpse dragging prevents contact")
	_player.set_corpse_dragging(false)

	if not _check(_tactile._press_at(chest, _camera), "real chest ray enters managed contact"):
		return
	var component := target.component
	_check(_home.tactile_resident_id == id and component.auto_drive_actor
		and avatar.motion_resource == TACTILE.CLIP_CHEST_TOUCH, "walking resident enters the approved standing reaction")
	for i in 30:
		_home.step_logic(STEP)
		_tactile._process(STEP)
	_player._apply_tactile_pose()
	var toward := (_player.global_position - start).slide(Vector3.UP).normalized()
	_check(resident.position == start and resident.route == route and _home._active[id].anchor.global_basis.z.dot(toward) > 0.97,
		"held resident stays at the same spot, faces Lumine, and keeps the suspended route")
	_check(is_instance_valid(_player._tactile_poser) and _player._tactile_poser._reach_weight > 0.0,
		"world Lumine applies the approved poser on the animation mixer")
	_tactile._release_button()
	_tactile._process(1.5)
	_home.step_logic(1.5)
	_check(resident.position == start and _home.tactile_resident_id == id
		and is_equal_approx(_tactile._sticky_remaining, 2.5) and avatar.motion_resource == TACTILE.CLIP_IDLE,
		"at 1.5 seconds after release, the resident still waits in the approved idle")
	var crotch := await _aim(target, "crotch")
	if _check(_tactile._press_at(crotch, _camera) and _tactile._current == target and _home.tactile_resident_id == id
			and avatar.motion_resource == TACTILE.CLIP_CROTCH_TOUCH and _tactile._sticky_remaining == 4.0,
			"switching zones preserves the same hold and refreshes the four-second timer"):
		component.arousal = 0.995
		_tactile._process(0.08)
		_check(avatar.motion_resource == TACTILE.CLIP_CLIMAX_START, "the standing reaction enters the first climax clip")
		_tactile._process(0.72)
		_check(avatar.motion_resource == TACTILE.CLIP_CLIMAX_AFTERGLOW, "the first clip proceeds to the authored afterglow")
		_tactile._release_button()
		_tactile._process(3.99)
		_home.step_logic(0.1)
		_check(resident.position == start and _home.tactile_resident_id == id, "regrabbing keeps the resident stationary for a new full grace period")
		_tactile._process(0.02)
		_home._process(0.1)
		_check(_home.tactile_resident_id == 0 and resident.position != start and avatar.motion_resource == HOME.WALK.resource_path,
			"four seconds expires and the original walk resumes")
	var again := await _aim(target, "chest_r")
	if _check(_tactile._press_at(again, _camera), "reacquires the other chest side"):
		_player.global_position += Vector3.BACK * 3.0
		_tactile._process(STEP)
		_check(_tactile._current == null and _home.tactile_resident_id == 0 and not _player._tactile_point.is_finite(),
			"walking out of range immediately clears the resident and player locks")
	again = await _aim(target, "chest_r")
	if _check(_tactile._press_at(again, _camera), "reacquires a contact before advancing the clock"):
		_phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
		_check(_tactile._current == null and _home.tactile_resident_id == 0, "phase advance immediately clears the active and sticky contact")
		_phase.set_phase(PHASE.Phase.MORNING_SHOP)


func _test_reserved_walk(id: int) -> void:
	_home.release_daily_slot(id)
	var seat := "lounge_sofa_01"
	if not _check(_home.assign_daily_slot(id, seat), "walking resident starts with a furniture reservation"):
		return
	var resident: HOME.Resident = _home._residents[id]
	var actor: HOME.Actor = _home._active[id]
	_home._update_actor_pose(id, resident, 0.0)
	var target: COORDINATOR.Target = _tactile._targets[actor.avatar.get_instance_id()]
	var point := await _aim(target, "chest_l")
	var token := resident.daily_token
	if _check(_tactile._press_at(point, _camera), "contact also pauses a resident walking to furniture"):
		var ttl: float = _slots._claims[seat].ttl
		_home.step_logic(1.0)
		_check(_slots.has_claim(id, token) and is_equal_approx(_slots._claims[seat].ttl, ttl),
			"the held resident keeps the suspended furniture reservation")
		_tactile.interrupt()
		_home.step_logic(0.1)
		_check(_slots.has_claim(id, token) and _slots._claims[seat].ttl < ttl, "reservation time resumes with navigation")
	_home.release_daily_slot(id)


func _test_seated_resident(id: int) -> void:
	_home.release_daily_slot(id)
	if not _check(_home.assign_daily_slot(id, "lounge_sofa_01", true), "stages an authored villa seat"):
		return
	_home.step_logic(2.0)
	_home._update_actor_pose(id, _home._residents[id], 0.1)
	await _test_overlay(_home._active[id].avatar, "seated resident")
	_home.release_daily_slot(id)


func _test_overlay(avatar: COORDINATOR.MOTION, context: String) -> void:
	_tactile._sync_targets()
	var target: COORDINATOR.Target = _tactile._targets.get(avatar.get_instance_id())
	if not _check(target != null and target.component.targets.size() == 3, context + " has three coordinated zones"):
		return
	var point := await _aim(target, "chest_l")
	var clip := avatar.motion_resource
	var root_pose := avatar.global_transform
	var weights := avatar.expression_driver.get_last_weights()
	if context == "shop pedestal":
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = point
		root.push_input(press, true)
		_check(not _shop.offers[0].is_empty(), "an actual tactile mouse press takes precedence over purchasing the offer")
	else:
		_tactile._press_at(point, _camera)
	if not _check(_tactile._current == target and target.component.held == 0,
			context + " accepts a live ray on its own chest zone"):
		return
	_tactile._process(0.1)
	var overlaid := avatar.expression_driver.get_last_weights()
	if context in ["shop pedestal", "battle pause unit"]:
		_check(avatar.motion_resource == TACTILE.CLIP_CHEST_TOUCH and avatar.global_transform == root_pose
			and target.component.auto_drive_actor
			and float(overlaid.get("blush", 0.0)) > 0.2
			and float(overlaid.get("surprised", 0.0)) > 0.0
			and float(overlaid.get("wince", 0.0)) == 0.0,
			context + " plays standing tactile reaction and open-eyed blush in place")
	else:
		_check(avatar.motion_resource == clip and avatar.global_transform == root_pose
			and not target.component.auto_drive_actor
			and float(overlaid.get("blush", 0.0)) > 0.2
			and float(overlaid.get("surprised", 0.0)) > 0.0
			and float(overlaid.get("wince", 0.0)) == 0.0,
			context + " overlays open-eyed blush without replacing the active pose")
	if target.component.target_bone_slot[0] >= 0:
		var slot := int(target.component.target_bone_slot[0])
		var modifier := target.component.pose
		var bone := modifier.bones[slot]
		var base_pose := avatar.skeleton.get_bone_pose_position(bone)
		var applied := [false]
		var measure := func():
			var delta := avatar.skeleton.get_bone_pose_position(bone) - base_pose
			applied[0] = applied[0] or delta.distance_to(modifier.offsets[slot]) < 0.001
		modifier.modification_processed.connect(measure)
		avatar.skeleton.force_update_all_bone_transforms()
		for i in 3:
			await process_frame
		modifier.modification_processed.disconnect(measure)
		_check(modifier.offsets[slot].length_squared() > 0.0 and applied[0],
			context + " applies its dedicated chest-bone offset in the running skeleton modifier")
	_ui_open = true
	_tactile._process(STEP)
	_ui_open = false
	_check(_tactile._current == null and avatar.expression_driver.get_last_weights() == weights
		and target.component.pose.offsets.count(Vector3.ZERO) == target.component.pose.offsets.size(),
		context + " clears offsets and restores its original expression on interruption")


func _test_performer(ally: int) -> void:
	var result := _performance.start_performance("l1_dining_table", "kk_tsukue_back_all", [H.MASTER_ID, ally])
	if not _check(result.ok, "stages an existing villa performance using the real actor path"):
		return
	var played := false
	for i in 20:
		await process_frame
		if _performance._groups.get("l1_dining_table", {}).get("ready", false):
			played = true
			break
	if _check(played, "performance actors finish initializing"):
		var row: Dictionary = _performance._groups["l1_dining_table"]
		_performance.set_process(false)
		await _test_overlay(row.actors[1], "villa performer")
		_performance.set_process(true)
	_performance.stop_all_performances()
	_tactile._sync_targets()


func _test_battle(ally: int) -> void:
	_phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var deadline := Time.get_ticks_msec() + 12000
	while _home._active.size() < _home.get_enemy_visitors().size() + 1 and Time.get_ticks_msec() < deadline:
		_home._poll_actor_load()
		await process_frame
	_home.step_logic(STEP)
	_tactile._sync_targets()
	_check(_home.get_enemy_visitors().any(func(row):
		return _home._active.has(row.instance_id) and _tactile._targets.has(_home._active[row.instance_id].avatar.get_instance_id())),
		"arriving guest VRMs participate once visible")
	_phase.set_phase(PHASE.Phase.BATTLE)
	_director._toggle_auto()
	_director._prepare_roster()
	if not _check(_director.state == DIRECTOR.State.AWAITING_NEXT_TICK, "the real battle reaches its idle Tick pause"):
		return
	var avatar: COORDINATOR.MOTION = _director._fighters[ally].avatar
	await _test_overlay(avatar, "battle pause unit")
	var target: COORDINATOR.Target = _tactile._targets.get(avatar.get_instance_id())
	var point := await _aim(target, "chest_l")
	if _check(_tactile._press_at(point, _camera) and _director.next_tick(), "an active board contact yields to the next Tick"):
		_tactile._process(STEP)
		_tactile._sync_targets()
		_check(_tactile._current == null and not _tactile._targets.has(avatar.get_instance_id())
			and not _tactile._press_at(point, _camera), "Tick playback removes board targets and clears contact")
	var previous := _director.state
	_director.state = DIRECTOR.State.EXECUTION_RESOLVE
	_tactile._sync_targets()
	_check(not _tactile._targets.has(avatar.get_instance_id()), "execution resolution also excludes board targets")
	_director.state = previous
	_director.resolve_remaining()
	_director.enter_rest()


func _test_parking() -> void:
	if not _check(_controller.purchase_slot(0), "pedestal recruit transfers to the resident pool"):
		return
	var id := int(_shop.bench[-1].instance_id)
	var avatar: COORDINATOR.MOTION = _home._active[id].avatar
	_tactile._sync_targets()
	var key := avatar.get_instance_id()
	_check(_tactile._targets[key].source == _home, "a purchased avatar has one resident registration")
	var target: COORDINATOR.Target = _tactile._targets[key]
	var point := await _aim(target, "chest_l")
	_check(_tactile._press_at(point, _camera), "a recruit can be selected before parking")
	_shop.sell_bench_unit(_shop.bench.size() - 1)
	_tactile._sync_targets()
	await process_frame
	_check(not _tactile._targets.has(key) and _tactile._current == null and _home.tactile_resident_id == 0
		and avatar.skeleton.find_child("TactileGrabPose", false, false) == null,
		"selling parks the VRM without retaining tactile targets or a pose modifier")


func _aim(target: COORDINATOR.Target, kind: String) -> Vector2:
	var area: Area3D = target.component.targets[target.component.target_kinds.find(kind)]
	var forward := target.avatar.global_basis.z.slide(Vector3.UP).normalized()
	_player.global_position = target.avatar.global_position + forward * 1.25 + Vector3.RIGHT * 0.25
	await physics_frame
	await process_frame
	_camera.global_position = area.global_position + forward * 0.85 + Vector3.UP * 0.08
	_camera.look_at(area.global_position)
	await physics_frame
	await process_frame
	return _camera.unproject_position(area.global_position)


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, description: String) -> bool:
	if ok:
		_ok += 1
	else:
		_failed += 1
		push_error("FAIL: " + description)
	return ok
