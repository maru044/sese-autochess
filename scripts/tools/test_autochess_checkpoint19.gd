extends SceneTree

const LOGIC := preload("res://scripts/autochess/autochess_signal_magazine_logic.gd")
const CTRL := preload("res://scripts/island/island_signal_magazine_controller.gd")
const ANCHORS := preload("res://scripts/autochess/autochess_h_anchor_catalog.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const HOME := CTRL.RESIDENTS
const H := CTRL.H_CTRL
const PLAYER := CTRL.PLAYER
const DAILY := CTRL.DAILY
const FOLLOW := CTRL.FOLLOW
const AUTO := CTRL.AUTONOMOUS
const SPEECH := CTRL.SPEECH
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const RUN := preload("res://scripts/autochess/autochess_run_state.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const BOARD_CARRY := preload("res://scripts/island/island_board_carry_controller.gd")
const TERM := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const ESCAPE := preload("res://scripts/island/island_escape_menu.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const MASTER := preload("res://scenes/characters/world_lumine.tscn")
const SPOT := Vector3(66, 4, 57.2)

var _passed := 0
var _failed := 0


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + msg)
	return cond


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_magazine_entries_and_no_intercourse()
	_test_candidate_scoring()
	await _test_live_villa()
	print("Autochess checkpoint 19: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_magazine_entries_and_no_intercourse() -> void:
	var logic := LOGIC.new(42)
	var standing := logic.build_magazine_entries(false, false)
	var seated := logic.build_magazine_entries(true, true)
	_check(standing.size() == 5 and seated.size() == 5, "magazine exposes 5 slots in both standing and seated modes")
	_check(str(standing[0].label).contains("站姿口交") and str(seated[0].label).contains("坐姿"),
		"slot 1 adapts label between standing and seated oral")
	_check(str(standing[1].label).contains("素股") and str(seated[1].label).contains("坐姿把玩"),
		"slot 2 adapts label between standing thigh service and seated lap fondle")
	_check(str(standing[4].label).contains("集合") and str(seated[4].label).contains("解散"),
		"slot 5 switches cleanly between gather and dismiss")

	_check(logic.get_animation_pool(LOGIC.SIGNAL_DAILY_FONDLE, false) == ["mmd_86e40adc8f14_all"],
		"standing daily fondle uses mmd_86e40adc8f14_all thigh service")
	_check(logic.get_animation_pool(LOGIC.SIGNAL_DAILY_FONDLE, true) == ["mmd_beee0d2eb57b_all"],
		"seated daily fondle uses mmd_beee0d2eb57b_all lap fondle")
	_check(logic.get_animation_pool(LOGIC.SIGNAL_FRONT_SOLO, false) == ["kk_tachi_onani_all"],
		"front solo exhibition uses kk_tachi_onani_all")
	_check(logic.get_animation_pool(LOGIC.SIGNAL_THREESOME, false).size() == 2,
		"threesome signal exposes 2 light 3P animations")

	# Verify against real h_animations_profile.json that all animations exist and NONE are intercourse
	var catalog := ANCHORS.new()
	_check(catalog.load_data(), "loads real H anchor catalog")
	for anim_id: String in LOGIC.all_signal_animation_ids():
		var prof := catalog.get_animation_profile(anim_id)
		_check(not prof.is_empty(), "signal animation exists in catalog: " + anim_id)
		_check(str(prof.get("category", "")) != "intercourse", "signal animation is strictly non-intercourse: " + anim_id)


func _test_candidate_scoring() -> void:
	var logic := LOGIC.new(7)
	var candidates: Array[Dictionary] = [
		{"instance_id": 1, "display_name": "贤者", "position": Vector3(1.5, 0.5, 0.0), "desire": 90.0, "is_sage": true, "is_bitch_duty": false, "is_follower": false, "busy": false},
		{"instance_id": 2, "display_name": "平静", "position": Vector3(2.0, 0.5, 0.0), "desire": 20.0, "is_sage": false, "is_bitch_duty": false, "is_follower": false, "busy": false},
		{"instance_id": 3, "display_name": "高欲", "position": Vector3(4.0, 0.5, 0.0), "desire": 82.0, "is_sage": false, "is_bitch_duty": false, "is_follower": false, "busy": false},
		{"instance_id": 4, "display_name": "当番", "position": Vector3(5.0, 0.5, 0.0), "desire": 65.0, "is_sage": false, "is_bitch_duty": true, "is_follower": false, "busy": false},
		{"instance_id": 5, "display_name": "忙碌", "position": Vector3(1.0, 0.5, 0.0), "desire": 95.0, "is_sage": false, "is_bitch_duty": true, "is_follower": false, "busy": true},
		{"instance_id": 6, "display_name": "跨层", "position": Vector3(1.0, 4.5, 0.0), "desire": 95.0, "is_sage": false, "is_bitch_duty": true, "is_follower": false, "busy": false},
	]
	var top2 := logic.select_best_candidates(candidates, Vector3(0.0, 0.5, 0.0), 2)
	_check(top2.size() == 2, "selects top 2 eligible candidates")
	_check(int(top2[0].instance_id) == 4, "bitch-duty + desire outranks non-duty")
	_check(int(top2[1].instance_id) == 3, "high-desire non-sage ranks second")

	var all_picked := logic.select_best_candidates(candidates, Vector3(0.0, 0.5, 0.0), 10)
	_check(all_picked.size() == 4, "excludes busy and cross-floor candidates")
	_check(int(all_picked.back().instance_id) == 1, "sage candidate ranks strictly behind all nearby non-sage candidates")
	var far := candidates[4].duplicate()
	far.busy = false
	far.position = Vector3(14, 0.5, 0)
	candidates.append(far)
	var near_picked := logic.select_best_candidates(candidates, Vector3(0, 0.5, 0), 5)
	_check(int(near_picked.back().instance_id) == int(far.instance_id), "18 meter fallback cannot outrank a nearby eligible candidate")


var _world: Node3D
var _home: HOME
var _h: H
var _player: PLAYER
var _daily: DAILY
var _shop := SHOP.new()
var _slots := SLOTS.new()
var _phase := DAY_PHASE.new()
var _mag: CTRL
var _f: FOLLOW
var _auto: AUTO
var _speech: SPEECH
var _terminal: TERM
var _carry: BOARD_CARRY
var _ids: Array[int] = []
var _published: Array[Dictionary] = []


func _test_live_villa() -> void:
	if await _fixture():
		_test_input_and_handoffs()
		await _test_solo_and_gather()
		await _test_standing()
		await _test_seated()
		await _test_modal_and_phase()
	_world.queue_free()
	await process_frame
	await process_frame
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == 0, "live signals, their stages and ripples free every node")


func _fixture() -> bool:
	_world = Node3D.new()
	root.add_child(_world)
	if not _check(_shop.start_new_run(19).ok and _slots.load_data(), "loads live shop and furniture data"):
		return false
	_shop.gold = 200
	for character: String in ["keqing", "ganyu", "noelle"]:
		_shop.offers[0] = {"char_id": StringName(character), "cost": int(_shop.get_unit_config(character).cost)}
		var result := _shop.buy_offer(0)
		if not result.ok:
			return _check(false, "fixture purchases all three live actors")
		_ids.append(int(result.instance_id))
	var courtyard: BOARD.COURTYARD = COURT.instantiate()
	courtyard.position = HOME.L1_ORIGIN
	_world.add_child(courtyard)
	var floor := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(32, 0.2, 32)
	collider.shape = box
	floor.add_child(collider)
	_world.add_child(floor)
	floor.position = Vector3(66, 3.9, 65)
	var board := BOARD.new()
	board.headless_logic_only = true
	_world.add_child(board)
	board.bind(_shop, courtyard, _phase)
	_home = HOME.new()
	_world.add_child(_home)
	_home.bind(_shop, courtyard, board, _phase, _slots)
	_home.set_process(false)
	_player = MASTER.instantiate()
	_world.add_child(_player)
	_player.set_physics_process(false)
	_player.camera.make_current()
	_aim_at_residents()
	_daily = DAILY.new()
	_world.add_child(_daily)
	_daily.bind(_player, _slots)
	_daily.set_process(false)
	_terminal = TERM.new()
	_world.add_child(_terminal)
	_terminal.bind(_shop, board, _player, _phase, _home)
	_h = H.new()
	_world.add_child(_h)
	if not _check(_h.bind(RUN.new(_shop), _phase, _home, _player, _terminal), "binds the real H playback controller"):
		return false
	_h.daily_slots = _slots
	_h.set_process(false)
	_h.speech_performance_started.connect(func(_uid: String, speakers: Array[Dictionary], category: String, zone: String):
		_published.append({"cast": speakers, "category": category, "zone": zone}))
	_f = FOLLOW.new()
	_world.add_child(_f)
	_f.set_process(false)
	_f.set_physics_process(false)
	var tactile := FOLLOW.TACTILE.new()
	_world.add_child(tactile)
	tactile.bind(_player, _home, _phase, [_home, _h], Callable())
	tactile.set_process(false)
	tactile.set_physics_process(false)
	_auto = AUTO.new()
	_world.add_child(_auto)
	_auto.bind(_home, _h, tactile, _phase, _shop, _player)
	_auto.set_process(false)
	_speech = SPEECH.new()
	_world.add_child(_speech)
	_speech.set_process(false)
	_speech.bind(_home, _auto, _h, tactile, null, _player, _phase, _shop, Callable())
	_carry = BOARD_CARRY.new()
	_world.add_child(_carry)
	_carry.bind(_shop, board, _home, _phase, _player)
	_carry.set_process(false)
	_mag = CTRL.new()
	_world.add_child(_mag)
	_mag.set_physics_process(false)
	_mag.bind(_player, _home, _h, _auto, _phase, _daily, _f,
		func() -> bool: return _terminal.is_open() or _h.assignment_active or _f.is_ui_open() or _carry.is_busy(), _speech)
	_f.bind(_player, _home, _h, _auto, _phase, _shop, null, null, tactile, _speech, _mag.is_open)
	_terminal.open_changed.connect(func(open: bool):
		if open:
			_mag.cancel_all(true, true)
			_daily.interrupt())
	_f.world_modal_opening.connect(func(): _mag.cancel_all())
	_carry.busy_changed.connect(func(active: bool):
		if active:
			_mag.cancel_all(_carry.is_picker_open(), _carry.is_picker_open()))
	_h.assignment_changed.connect(func(active: bool):
		if active:
			_mag.cancel_all(false, true))
	var escape := ESCAPE.new()
	_world.add_child(escape)
	escape.bind(_player, _terminal, _h)
	escape.daily_interaction = _daily
	escape.board_carry = _carry
	escape.f_interaction = _f
	escape.signal_magazine = _mag
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline and not _ids.all(func(id: int) -> bool: return is_instance_valid(_home.autonomous_avatar(id))):
		_home._poll_actor_load()
		await process_frame
	await physics_frame
	await physics_frame
	return _check(_ids.all(func(id: int) -> bool: return is_instance_valid(_home.autonomous_avatar(id))), "real resident VRMs are loaded")


func _aim_at_residents() -> void:
	_player.global_position = SPOT
	_player.visual.rotation.y = 0.0
	_player.camera.global_position = SPOT + Vector3(0, 1.5, -2.0)
	_player.camera.look_at(SPOT + Vector3(0, 1.25, 1.8))


func _reset_positions(center := SPOT) -> void:
	for i in _ids.size():
		var id := _ids[i]
		_home.release_daily_slot(id)
		var resident: HOME.Resident = _home._residents[id]
		resident.position = center + Vector3(-1.50 + i * 1.4, 0.0, 2.10 + i * 0.34)
		resident.yaw = 0.0
		resident.state = HOME.ResidentState.HOME_IDLE
		resident.route.clear()
		resident.entry_points.clear()
		_home._update_actor_pose(id, resident, 0.0)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event)


func _mouse(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	root.push_input(event)


func _step_until(stage: String, simulate_master_walk := false) -> bool:
	for i in 160:
		_daily.step_logic(0.09)
		_mag.step_task(0.09)
		if simulate_master_walk and _player.daily_walk_target.is_finite():
			_player.global_position = _player.global_position.move_toward(_player.daily_walk_target, 0.28)
		if str(_mag._active_task.get("stage", "")) == stage:
			return true
		if not _mag.has_active_task():
			return false
	return false


func _start_visible_stage() -> bool:
	for i in 20:
		_h._step_performances(0.02)
		var anchor := _h.get_master_anchor()
		if not anchor.is_empty() and _h._groups[anchor].ready:
			return true
		await process_frame
	return false


func _test_input_and_handoffs() -> void:
	_reset_positions()
	_mouse(MOUSE_BUTTON_MIDDLE)
	_check(_mag.is_open() and _player.tactical_input_locked, "middle click through Escape router opens the magazine")
	_mouse(MOUSE_BUTTON_RIGHT)
	_check(not _mag.is_open() and not _player.tactical_input_locked, "right click closes and restores movement")
	var id := _ids[0]
	_home.begin_autonomous_control(id, HOME.CONTROL_FOLLOWER)
	_f.logic.add_follower(id)
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_1)
	var picked: Array = _mag._active_task.get("ids", [])
	_check(not _mag.is_open() and picked == [id] and _home.owns_resident_control(id, HOME.CONTROL_SIGNAL)
		and not _f.logic.is_follower(id), "numeric oral converts the real follower lease without leaving a follower entry")
	_check(_mag.get_children().any(func(node: Node) -> bool: return node is MeshInstance3D), "ripple is owned by the magazine scene node")
	var before := _home.get_resident_position(id)
	_mag.step_task(0.07)
	_check(_home.get_resident_position(id).distance_to(before) > 0.1, "owner-scoped movement advances the live resident immediately")
	_key(KEY_ESCAPE)
	_check(not _mag.has_active_task() and _f.is_signal_follower(id), "Escape restores the follower from an interrupted approach")
	_f.release_all_followers()
	_home.begin_autonomous_control(id, HOME.CONTROL_F_MENU)
	var fallback := _mag.dispatch_signal(LOGIC.SIGNAL_ORAL)
	_check(fallback.ok and id not in fallback.get("picked_ids", []) and _home.owns_resident_control(id, HOME.CONTROL_F_MENU),
		"candidate search skips a conflicting resident without interrupting their existing owner")
	if fallback.ok:
		var replacement: int = fallback.picked_ids[0]
		_home.end_autonomous_control(replacement, HOME.CONTROL_SIGNAL)
		_mag.step_task(0.08)
		_check(not _mag.has_active_task() and _h.get_master_anchor().is_empty(), "lost signal ownership cancels the approach without a false arrival")
	_home.end_autonomous_control(id, HOME.CONTROL_F_MENU)


func _test_solo_and_gather() -> void:
	_reset_positions()
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_3)
	if _check(_step_until("solo"), "front solo walks, faces and hands off to the existing solo player"):
		var id: int = _mag._active_task.ids[0]
		var point := _home.get_resident_position(id)
		_auto.step_logic(0.02)
		_check(point.distance_to(SPOT + Vector3.BACK * 1.5) < 0.08 and _home.is_facing_resident_target(id, SPOT),
			"front solo stands 1.5 meters ahead and faces Master")
		_check(_home.autonomous_avatar(id).motion_resource == AUTO.STANDING_SOLO, "real avatar plays the standing solo clip")
	_key(KEY_ESCAPE)
	_reset_positions()
	_speech.director.step(22.0)
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_5)
	if _check(_step_until("gather_hold"), "numeric 5 gathers two live actors"):
		_check(_mag._active_task.ids.size() == 2 and _mag._active_task.ids.all(func(id: int) -> bool:
			return _home.owns_resident_control(id, HOME.CONTROL_SIGNAL) and _home.is_facing_resident_target(id, SPOT)),
			"gather holds two signal leases and faces both actors toward Master")
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_5)
	_check(not _mag.has_active_task() and _ids.all(func(id: int) -> bool: return _home.resident_control_owner(id).is_empty()),
		"dismiss releases every gathered resident")
	await process_frame


func _test_standing() -> void:
	for code: Key in [KEY_1, KEY_2, KEY_4]:
		_reset_positions()
		_mouse(MOUSE_BUTTON_MIDDLE)
		_key(code)
		if _check(_step_until("performance") and await _start_visible_stage(), "standing signal %s reaches an actual stage" % OS.get_keycode_string(code)):
			var last: Dictionary = _published.back() if not _published.is_empty() else {}
			_check(last.get("cast", []).size() == (3 if code == KEY_4 else 2) and not str(last.get("zone", "")).is_empty(),
				"visible stage publishes the full cast and a valid zone")
		_key(KEY_ESCAPE)
		_check(not _player.is_h_performance_view_active() and not _h._anchor_rows.has(H.SIGNAL_ANCHOR)
			and not _slots._active_h.has(H.SIGNAL_ANCHOR), "Escape removes the synthetic row, stage and daily lock")


func _test_seated() -> void:
	var slot_id := "lounge_sofa_06"
	var row: Dictionary = _slots.slots[slot_id]
	_reset_positions(Vector3(row.seat_pos.x, 4.0, row.seat_pos.z))
	if not _check(_daily.request_slot(slot_id, true), "Master claims the far sofa cushion"):
		return
	_check(not _mag.open_magazine(), "seat entry does not qualify as occupied")
	for i in 55:
		_daily.step_logic(0.09)
		if _daily.state == DAILY.State.OCCUPY:
			break
	var seat := _daily.occupied_signal_seat()
	if not _check(not seat.is_empty() and _daily.state == DAILY.State.OCCUPY, "the real daily sampler reaches occupied seating"):
		return
	var neighbor_id := _ids[2]
	var neighbor_token := _slots.reserve("lounge_sofa_05", neighbor_id)
	_slots.occupy(neighbor_id, neighbor_token)
	_check(_slots.signal_furniture_available(seat.position, seat.mutex, seat.slot_id),
		"adjacent sofa neighbor does not block seated signal service")
	for code: Key in [KEY_1, KEY_2]:
		_mouse(MOUSE_BUTTON_MIDDLE)
		_key(code)
		_check(_daily._signal_wave_remaining > 0.0, "seated dispatch queues the upper-body wave on the daily sampler")
		if _check(_step_until("performance") and await _start_visible_stage(), "seated signal %s stages successfully" % OS.get_keycode_string(code)):
			var surface: Dictionary = _h._anchor_rows[H.SIGNAL_ANCHOR]
			_check(absf(surface.world_origin[0] - float(row.seat_pos.x)) < 0.01 and surface.surface_rel_y > 0.45,
				"fixed-height stage uses the exact cushion and support height")
		_key(KEY_ESCAPE)
		_check(_daily.occupied_signal_seat().get("token", 0) == seat.token and not _player.is_h_performance_view_active(),
			"seated playback returns to the same reserved cushion")
		_reset_positions(Vector3(row.seat_pos.x, 4.0, row.seat_pos.z))
	_slots.release(neighbor_id, neighbor_token)
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_4)
	if _check(_mag.has_active_task() and not str(_mag._active_task.anchor).is_empty(), "seated 3P chooses an authored open-floor point"):
		_check(_step_until("performance", true) and await _start_visible_stage(),
			"seated 3P completes the daily exit and Master route before it stages")
	_key(KEY_ESCAPE)
	_daily.interrupt()


func _test_modal_and_phase() -> void:
	_aim_at_residents()
	_reset_positions()
	_mouse(MOUSE_BUTTON_MIDDLE)
	_terminal.set_open(true)
	_check(not _mag.is_open() and _player.tactical_input_locked, "terminal takeover keeps its own movement lock")
	_mouse(MOUSE_BUTTON_MIDDLE)
	_check(not _mag.is_open(), "middle click during terminal UI is ignored")
	_terminal.set_open(false)
	var prior_mouse := Input.mouse_mode
	_mouse(MOUSE_BUTTON_MIDDLE)
	_f.open_api_settings()
	_check(not _mag.is_open() and _f.is_ui_open() and _player.tactical_input_locked,
		"opening API settings directly takes over the signal modal")
	_key(KEY_ESCAPE)
	_check(not _f.is_ui_open() and not _player.tactical_input_locked and Input.mouse_mode == prior_mouse,
		"closing API settings restores gameplay and the original pointer mode")
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_1)
	_check(_mag.has_active_task(), "overlap test begins with an actual pending lease")
	_h.set_assignment_mode(true)
	_check(not _mag.has_active_task() and _h.assignment_active, "assignment opening cancels an approach and owns its own mode")
	_h.set_assignment_mode(false)
	var tile := Vector2i(2, 2)
	_player.global_position = _carry._board.cell_to_world(tile)
	_key(KEY_Q)
	_mouse(MOUSE_BUTTON_MIDDLE)
	_check(_carry.is_picker_open() and not _mag.is_open(), "the real board picker blocks the magazine")
	_key(KEY_ESCAPE)
	_aim_at_residents()
	_reset_positions()
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_1)
	_check(_mag.has_active_task(), "phase cancellation begins with an actual pending lease")
	_phase.set_phase(DAY_PHASE.Phase.BATTLE)
	_check(not _mag.has_active_task() and not _mag.is_open() and _ids.all(func(id: int) -> bool:
		return _home.resident_control_owner(id).is_empty()), "battle cancels the task and returns every resident")
	_mouse(MOUSE_BUTTON_MIDDLE)
	_check(not _mag.is_open(), "battle middle click stays blocked")
	_phase.set_phase(DAY_PHASE.Phase.MORNING_SHOP)
	_reset_positions()
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_4)
	if _check(_step_until("performance") and await _start_visible_stage(), "an active signal stage is ready before a forced battle transition"):
		_phase.set_phase(DAY_PHASE.Phase.ENEMY_ARRIVAL)
		_check(_mag.has_active_task() and _player.is_h_performance_view_active(),
			"legal non-battle phase advance preserves an active signal stage")
		_phase.set_phase(DAY_PHASE.Phase.BATTLE)
		_mag.step_task(0.1)
		_check(_mag.has_active_task() and _player.is_h_performance_view_active(),
			"undeployed bench participants keep their legal signal service running through 14:00 battle")
		_mag.cancel_all()
		_check(not _h._anchor_rows.has(H.SIGNAL_ANCHOR) and not _player.is_h_performance_view_active()
			and not _mag.has_active_task(), "manual cancel cleanly tears down the committed signal stage")
	_phase.set_phase(DAY_PHASE.Phase.MORNING_SHOP)
	_reset_positions()
	_mouse(MOUSE_BUTTON_MIDDLE)
	_key(KEY_5)
	_mouse(MOUSE_BUTTON_MIDDLE)
	_check(_mag.is_open() and _mag.has_active_task(), "teardown begins with the modal and gather task alive")
	_mag.queue_free()
	await process_frame
	_check(not _player.tactical_input_locked and _ids.all(func(id: int) -> bool:
		return _home.resident_control_owner(id).is_empty()), "removing the magazine restores gameplay and releases its leases")
