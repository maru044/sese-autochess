extends SceneTree

const CTRL := preload("res://scripts/island/island_board_carry_controller.gd")
const LOGIC := CTRL.LOGIC
const BOARD := CTRL.BOARD
const HOME := CTRL.HOME
const PHASE := CTRL.PHASE
const SHOP := CTRL.SHOP
const PLAYER := CTRL.PLAYER
const TERM := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const ESCAPE := preload("res://scripts/island/island_escape_menu.gd")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const COURT_SCENE := preload("res://scenes/island/l1_central_courtyard.tscn")
const PLAYER_SCENE := preload("res://scenes/characters/world_lumine.tscn")
const A := Vector2i(2, 2)
const B := Vector2i(3, 2)
const C := Vector2i(4, 2)
const D := Vector2i(5, 2)
const ENEMY := Vector2i(4, 7)

var _passed := 0
var _failed := 0
var _world: Node3D
var _board: BOARD
var _court: BOARD.COURTYARD
var _home: HOME
var _player: PLAYER
var _shop := SHOP.new()
var _phase := PHASE.new()
var _slots := SLOTS.new()
var _terminal: TERM
var _ctrl: CTRL
var _escape: ESCAPE
var _daily: DAILY
var _outsider_modal := false
var _phase_was_clean := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if _fixture():
		await process_frame
		_test_coordinates()
		_test_picker()
		_test_projection_transport()
		_test_modal_and_terminal()
		await _test_real_vrm_and_phase()
		_test_daily_fallback()
		_phase.set_phase(PHASE.Phase.MORNING_SHOP)
		_stand(B)
		_send_key(KEY_Q)
		_check(_ctrl.is_carrying(), "teardown starts with a live carried projection")
	_world.queue_free()
	await process_frame
	await process_frame
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == 0, "board carry teardown leaves zero orphan nodes")
	print("Autochess checkpoint 18: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))


func _fixture() -> bool:
	_world = Node3D.new()
	root.add_child(_world)
	if not _check(_shop.start_new_run(818).ok and _slots.load_data(), "shop and live furniture data load"):
		return false
	_shop.gold = 500
	_court = COURT_SCENE.instantiate()
	_court.position = HOME.L1_ORIGIN
	_world.add_child(_court)
	_board = BOARD.new()
	_board.headless_logic_only = true
	_world.add_child(_board)
	_board.bind(_shop, _court, _phase)
	_home = HOME.new()
	_world.add_child(_home)
	_home.bind(_shop, _court, _board, _phase, _slots)
	_home.set_process(false)
	_player = PLAYER_SCENE.instantiate()
	_world.add_child(_player)
	_player.set_physics_process(false)
	_player.camera.make_current()
	_daily = DAILY.new()
	_world.add_child(_daily)
	_daily.bind(_player, _slots, true)
	_daily.set_process(false)
	_terminal = TERM.new()
	_world.add_child(_terminal)
	_terminal.bind(_shop, _board, _player, _phase, _home)
	_ctrl = CTRL.new()
	_world.add_child(_ctrl)
	_ctrl.bind(_shop, _board, _home, _phase, _player, func() -> bool:
		return _terminal.is_open() or _daily.has_activity() or _outsider_modal)
	_ctrl.set_process(false)
	_escape = ESCAPE.new()
	_world.add_child(_escape)
	_escape.bind(_player, _terminal)
	_escape.board_carry = _ctrl
	_escape.daily_interaction = _daily
	_terminal.open_changed.connect(func(open: bool):
		if open:
			_ctrl.interrupt(true, true))
	return true


func _test_coordinates() -> void:
	var passed := true
	for y in SHOP.BOARD_SIZE:
		for x in SHOP.BOARD_SIZE:
			var cell := Vector2i(x, y)
			passed = passed and _board.world_to_cell(_board.cell_to_world(cell)) == cell
	_check(passed, "all 100 rotated board centers round-trip through the real lattice")
	var origin := _board.cell_to_world(Vector2i.ZERO)
	var step := _board.cell_to_world(Vector2i.RIGHT) - origin
	_check(_board.world_to_cell(origin - step * 0.51) == LOGIC.NO_CELL
		and _board.world_to_cell(origin + step * 9.51) == LOGIC.NO_CELL, "half-tile boundaries detect the actual board edge")
	_check(_board.world_to_cell(origin + Vector3.UP * 3.6) == LOGIC.NO_CELL, "an upper-floor position cannot target the board")
	_check(LOGIC.is_friendly_cell(A) and not LOGIC.is_friendly_cell(ENEMY)
		and LOGIC.is_board_cell(ENEMY), "enemy half stays distinct from outside the board")
	_stand(ENEMY)
	_check(not _ctrl.handle_key(KEY_Q) and not _ctrl.is_busy(), "enemy cells do not consume normal Q when idle")


func _test_picker() -> void:
	_stand(A)
	_send_key(KEY_Q)
	_check(_ctrl.is_picker_open() and _ctrl._picker_notice.text.contains("暂无"),
		"empty bench opens the picker with a helpful notice")
	_send_key(KEY_Q)
	_check(not _ctrl.is_busy() and not _player.tactical_input_locked, "second Q closes picker and restores walk control")
	var ids: Array[int] = []
	for char_id: String in ["keqing", "ganyu", "noelle", "barbara"]:
		var data := _shop.get_unit_config(char_id)
		_shop.offers[0] = {"char_id": StringName(char_id), "cost": int(data.cost)}
		var bought := _shop.buy_offer(0)
		_check(bought.ok, "fixture buys a roster unit")
		ids.append(int(bought.get("instance_id", 0)))
	_send_key(KEY_Q)
	_check(_ctrl.is_picker_open() and _ctrl._cards.get_child_count() == 4
		and _ctrl._cards.get_child(0).text.contains("[1]"), "picker lists actual bench units with number shortcuts")
	_send_key(KEY_2)
	_check(_id(A) == ids[1] and _shop.bench.size() == 3 and not _ctrl.is_picker_open(),
		"number key deploys the intended current bench slot")
	_stand(B)
	_send_key(KEY_Q)
	var button: Button = _ctrl._cards.get_child(0)
	button.pressed.emit()
	_check(_id(B) == ids[0] and not _ctrl.is_busy(), "mouse card dispatches deploy to the selected empty tile")
	_stand(C)
	_send_key(KEY_Q)
	_send_key(KEY_1)
	_stand(D)
	_send_key(KEY_Q)
	_check(_ctrl.is_picker_open() and _ctrl._picker_notice.text.contains("人口已满")
		and _ctrl._cards.get_child(0).disabled, "population-full picker gives a clear reason and disables its cards")
	_send_key(KEY_1)
	_check(_id(D) == 0 and _ctrl.is_picker_open(), "population cap also blocks keyboard placement")
	_send_key(KEY_ESCAPE)
	_check(not _ctrl.is_busy() and not _escape.is_open(), "Escape closes the picker before opening the pause menu")


func _test_projection_transport() -> void:
	var first := _id(A)
	var second := _id(B)
	var projection := _board.get_carry_projection(first)
	_stand(A)
	_send_key(KEY_Q)
	_check(_ctrl.is_carrying() and _ctrl._avatar == projection.get("avatar")
		and _player.has_board_ots_pose() and not _board.is_plan_visible_for(first), 		"Q lifts the exact projection and suppresses its original tile without changing the shop")
	if not _check(_ctrl.is_carrying() and is_instance_valid(_ctrl._avatar), "real projection avatar is mounted"):
		return
	var glass := false
	for mesh: MeshInstance3D in _ctrl._avatar.character.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh != null and mesh.mesh.get_surface_count() > 0:
			var material := mesh.get_active_material(0) as ShaderMaterial
			if material != null and material.shader == BOARD.PLAN_SHADER and not material.get_shader_parameter("enemy_plan"):
				glass = true
				break
	_check(glass and _ctrl._avatar.motion_resource == CTRL.EXECUTION.path("carry_ots_walk_victim")
		and _id(A) == first, "carried avatar retains the blue glass material and authored OTS clip")
	_stand(D)
	_ctrl._process(0.32)
	var gap := _ctrl._fit.gaps(_player.visual.global_basis.z)[0]
	_check(gap.length() < 0.025 and _ctrl._avatar.get_parent() == _ctrl._mount, "mounted projection stays in contact with the player's shoulder")
	_check(_board._carry_drop == D and _board._carry_range == SHOP.range_cells(D.x, D.y, _shop.get_board_unit_attack_range(A.x, A.y))
		and not _board._carry_range.is_empty(), "drop preview covers the piece's live attack radius at the destination")
	_stand(ENEMY)
	_send_key(KEY_Q)
	_check(_ctrl.is_carrying() and _id(A) == first, "enemy-side Q keeps the carry active and preserves the roster")
	_stand(D)
	_send_key(KEY_Q)
	_check(_id(A) == 0 and _id(D) == first and _board.is_plan_visible_for(first)
		and not _player.has_board_ots_pose() and _board._carry_drop == LOGIC.NO_CELL, "empty drop commits once and restores projection and input")
	_send_key(KEY_TAB)
	_check(_terminal.is_open() and _terminal._board_buttons[D].caption.contains(_name_at(D))
		and _terminal._board_buttons[A].caption.is_empty(), "Tab immediately reflects both cells after the 3D move")
	_send_key(KEY_TAB)

	_stand(D)
	_send_key(KEY_Q)
	_stand(B)
	_send_key(KEY_Q)
	_check(_id(B) == first and _id(D) == second, "dropping on a friendly piece swaps the actual shop entries")
	_stand(B)
	_send_key(KEY_Q)
	_stand(D)
	_send_key(KEY_ESCAPE)
	_check(_id(B) == first and _id(D) == second and _board.is_plan_visible_for(first)
		and not _ctrl.is_busy() and not _escape.is_open(), "Escape restores the original standing projection without a move")
	_stand(B)
	_send_key(KEY_Q)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mouse.pressed = true
	root.push_input(mouse)
	_check(_id(B) == first and not _ctrl.is_busy() and not _player.dragging_camera,
		"right click cancels the carry without starting camera drag")

	_stand(C)
	var recalled := _id(C)
	_send_key(KEY_Q)
	_player.global_position = Vector3(60.0, 4.0, 56.0)
	_ctrl._process(0.01)
	_check(_ctrl._prompt.text.contains("撤回") and _board._carry_drop == LOGIC.NO_CELL, "walking off the board switches to the recall prompt")
	_send_key(KEY_Q)
	_check(_id(C) == 0 and _shop.bench.any(func(row: Dictionary) -> bool: return row.instance_id == recalled),
		"off-board Q recalls the carried unit to the real bench")
	_stand(D)
	_send_key(KEY_Q)
	_send_key(KEY_X)
	_check(_id(D) == 0 and _shop.bench.any(func(row: Dictionary) -> bool: return row.instance_id == second),
		"X recalls from a valid tile without leaving the board")


func _test_modal_and_terminal() -> void:
	var unchanged := _id(B)
	_stand(B)
	_send_key(KEY_Q)
	_send_key(KEY_TAB)
	_check(_terminal.is_open() and not _ctrl.is_busy() and _player.tactical_input_locked
		and _id(B) == unchanged, "Tab interrupts a carry before locking terminal input")
	_check(not _ctrl.handle_key(KEY_Q), "standalone board action is also blocked by an open terminal")
	_terminal._select(unchanged)
	_terminal._bench_buttons[_shop.bench.size()].pressed.emit()
	_check(_id(B) == 0 and _terminal._board_buttons[B].caption.is_empty(), "terminal recalls through the same board source")
	_send_key(KEY_TAB)
	_stand(A)
	_send_key(KEY_Q)
	_check(_ctrl.is_picker_open() and _ctrl._cards.get_child_count() == _shop.bench.size(),
		"Q picker reflects a terminal transaction without a reload")
	_terminal.set_open(true)
	_check(not _ctrl.is_busy() and _player.tactical_input_locked, "programmatic Tab opening keeps the terminal's input lock")
	_terminal.set_open(false)
	_outsider_modal = true
	_check(not _ctrl.handle_key(KEY_Q) and not _ctrl.is_busy(), "external villa UI suppresses the board picker")
	_outsider_modal = false
	_send_key(KEY_Q)
	_send_key(KEY_1)
	_check(_id(A) > 0, "re-enabled picker deploys from the reconciled bench")


func _test_real_vrm_and_phase() -> void:
	var id := _id(A)
	_stand(A)
	_phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	_send_key(KEY_Q)
	_check(_ctrl.is_carrying() and not _ctrl._held.get("live", true), "11:00 carries the projection while visitors arrive")
	_phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
	_check(_ctrl.is_carrying() and not _board.is_plan_visible_for(id), "12:00 transition keeps the same planned piece in hand")
	_phase.set_phase(PHASE.Phase.BATTLE_PREP)
	_home.complete_board_arrivals_immediately()
	var deadline := Time.get_ticks_msec() + 12000
	while not is_instance_valid(_home.autonomous_avatar(id)) and Time.get_ticks_msec() < deadline:
		_home._poll_actor_load()
		await process_frame
	var avatar := _home.autonomous_avatar(id)
	if not _check(is_instance_valid(avatar), "13:00 loads the real resident on the authored cell"):
		_ctrl.interrupt()
		return
	_ctrl._process(0.40)
	_check(_ctrl.is_carrying() and _ctrl._held.live and _ctrl._avatar == avatar, "prep upgrades an in-progress projection carry to the exact resident VRM")
	_stand(B)
	_send_key(KEY_Q)
	var actor := _home.get_battle_actor(id)
	_check(_id(B) == id and actor.avatar == avatar and avatar.get_parent() == actor.anchor
		and _home.get_resident_position(id).distance_to(_board.cell_to_world(B)) < 0.02
		and avatar.motion_resource == HOME.IDLE.resource_path, "13:00 place settles the same standing actor on the destination")
	_send_key(KEY_Q)
	_check(_ctrl.is_carrying() and _ctrl._avatar == avatar and _home._held_board_actor == id,
		"13:00 pickup borrows the real resident from her tile")
	_phase.phase_changed.connect(func(_old: int, next: int, _day: int):
		if next == PHASE.Phase.BATTLE:
			_phase_was_clean = not _ctrl.is_busy() and avatar.get_parent() == actor.anchor and not _player.has_board_ots_pose())
	_phase.set_phase(PHASE.Phase.BATTLE)
	_check(_phase_was_clean and _id(B) == id and _home._held_board_actor == 0 and not _ctrl.handle_key(KEY_Q),
		"14:00 restores the pose and actor before ordinary battle phase listeners run")
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	_check(not _ctrl.handle_key(KEY_Q) and not _ctrl.is_busy(), "post-battle board edits stay disabled")


func _test_daily_fallback() -> void:
	var sofa: Dictionary = _slots.slots.lounge_sofa_01
	_player.global_position = sofa.approach_pos
	var focus: Vector3 = sofa.seat_pos
	_player.camera.global_position = sofa.approach_pos + Vector3.UP * 1.25
	_player.camera.look_at(focus)
	_check(_board.world_to_cell(_player.global_position) == LOGIC.NO_CELL, "the lounge furniture approach is off the board")
	_send_key(KEY_Q)
	_check(_daily.has_activity() and not _ctrl.is_busy() and not _slots.claim_slot(SLOTS.PLAYER_ID).is_empty(),
		"off-board Q reaches the existing authored furniture interaction")
	_daily.interrupt()


func _stand(cell: Vector2i) -> void:
	_player.global_position = _board.cell_to_world(cell) + Vector3.UP * 0.02


func _id(cell: Vector2i) -> int:
	return int(_shop.get_board_unit(cell.x, cell.y).get("instance_id", 0))


func _name_at(cell: Vector2i) -> String:
	var unit := _shop.get_board_unit(cell.x, cell.y)
	return str(_shop.get_unit_config(String(unit.char_id)).display_name)


func _send_key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event)


func _check(condition: bool, message: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + message)
	return condition
