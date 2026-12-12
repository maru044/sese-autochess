class_name IslandBoardCarryController
extends Node3D

signal busy_changed(active: bool)
signal unit_placed(id: int)

const LOGIC := preload("res://scripts/autochess/autochess_board_carry_logic.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const EXECUTION := preload("res://scripts/autochess/autochess_battle_execution.gd")
const CONTACT := preload("res://scripts/autochess/autochess_carry_contact.gd")
const PICKUP_TIME := 0.28

var logic: LOGIC
var _shop: SHOP
var _board: BOARD
var _home: HOME
var _phase: PHASE
var _player: PLAYER
var _external_blocked: Callable
var _committing := false
var _mount: Node3D
var _held: Dictionary = {}
var _avatar: MOTION
var _fit: CONTACT
var _pickup_from := Vector3.ZERO
var _carry_time := 0.0

var _prompt: Label
var _shield: Control
var _picker: CenterContainer
var _picker_title: Label
var _picker_notice: Label
var _cards: GridContainer
var _prior_mouse := Input.MOUSE_MODE_VISIBLE
var _notice := ""
var _notice_time := 0.0
var _preview_cell := LOGIC.NO_CELL
var _preview_dirty := true


func _ready() -> void:
	_mount = Node3D.new()
	_mount.name = "BoardShoulderMount"
	add_child(_mount)
	_build_ui()


func bind(shop: SHOP, board: BOARD, home: HOME, phase: PHASE, player: PLAYER, external_blocked := Callable()) -> void:
	_shop = shop
	_board = board
	_home = home
	_phase = phase
	_player = player
	_external_blocked = external_blocked
	logic = LOGIC.new(shop)
	phase.phase_changing.connect(_before_phase_change)
	shop.board_changed.connect(_on_board_changed)
	shop.state_changed.connect(_on_shop_changed)
	shop.transaction_finished.connect(_on_transaction)
	player.respawned.connect(interrupt)


func is_carrying() -> bool:
	return logic != null and logic.state == LOGIC.State.CARRYING


func is_picker_open() -> bool:
	return logic != null and logic.state == LOGIC.State.BENCH_PICKER


func is_busy() -> bool:
	return logic != null and logic.state != LOGIC.State.IDLE


func _blocked() -> bool:
	if logic == null or not is_instance_valid(_player) or not is_instance_valid(_board):
		return true
	return (_phase.get_phase() >= PHASE.Phase.BATTLE or _shop.battle_roster_locked or _player.corpse_dragging
		or _player.is_h_performance_view_active() or _player.daily_walk_target.is_finite()
		or (_player.tactical_input_locked and not is_picker_open())
		or (_external_blocked.is_valid() and bool(_external_blocked.call())))


func handle_key(key: Key) -> bool:
	if _blocked():
		interrupt()
		return false
	if is_picker_open():
		if key == KEY_Q:
			interrupt()
		elif key >= KEY_1 and key <= KEY_8:
			var index := int(key - KEY_1)
			if index < _shop.bench.size():
				_deploy(int(_shop.bench[index].instance_id))
		return true
	if is_carrying():
		if key == KEY_Q or key == KEY_X:
			_put_down(_feet_cell() if key == KEY_Q else LOGIC.NO_CELL)
			return true
		return false
	if key != KEY_Q:
		return false
	var cell := _feet_cell()
	if not logic.begin(cell):
		return false
	_notice = ""
	if is_picker_open():
		_prior_mouse = Input.mouse_mode
		_player.set_tactical_input_locked(true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_shield.show()
		_picker.show()
		_refresh_picker()
	else:
		var live := _phase.get_phase() == PHASE.Phase.BATTLE_PREP
		if not _take_actor(live) or not _player.begin_board_ots_pose(_apply_carrier_support):
			_restore_actor()
			logic.cancel()
			_show_notice("棋子还没就位，请稍后再试。" if live else "棋子正在显形，请稍后再试。")
			return true
	busy_changed.emit(true)
	_update_preview(cell)
	return true


func _feet_cell() -> Vector2i:
	return _board.world_to_cell(_player.global_position)


func interrupt(preserve_mouse := false, preserve_player_lock := false) -> bool:
	var busy := is_busy()
	if busy:
		var picker_was_open := is_picker_open()
		_restore_actor()
		logic.cancel()
		_finish_interaction(picker_was_open, preserve_mouse, preserve_player_lock)
	elif is_instance_valid(_prompt):
		_prompt.hide()
	_notice = ""
	return busy


func _finish_interaction(picker_was_open: bool, preserve_mouse := false, preserve_player_lock := false) -> void:
	if is_instance_valid(_player):
		_player.end_board_ots_pose()
		if picker_was_open:
			if not preserve_player_lock:
				_player.set_tactical_input_locked(false)
			if not preserve_mouse:
				Input.mouse_mode = _prior_mouse
	if is_instance_valid(_board) and _board.is_inside_tree():
		_board.clear_carry_drop_preview()
	_preview_cell = LOGIC.NO_CELL
	_preview_dirty = true
	_shield.hide()
	_picker.hide()
	_prompt.hide()
	busy_changed.emit(false)


func _put_down(cell: Vector2i) -> void:
	var source := logic.source
	var id := logic.carried_id
	_committing = true
	var result := logic.put_down(cell, _restore_actor)
	_committing = false
	if not result.ok:
		if result.reason == &"unit_unavailable":
			interrupt()
		elif not is_carrying():
			_finish_interaction(false)
		_show_notice(_message(result.reason))
		return
	_finish_interaction(false)
	if cell == LOGIC.NO_CELL:
		_show_notice("已撤回备战席。")
	elif cell != source and _phase.get_phase() == PHASE.Phase.BATTLE_PREP:
		_home.settle_board_carry_cells([source, cell])
		unit_placed.emit(id)


func _deploy(id: int) -> void:
	if not is_picker_open() or _blocked():
		return
	_committing = true
	var result := logic.deploy(id)
	_committing = false
	if result.ok:
		_finish_interaction(true)
	else:
		_refresh_picker()
		_picker_notice.text = _message(result.reason)
		_picker_notice.show()


func _on_board_changed() -> void:
	_preview_dirty = true
	if not _committing and is_carrying() and logic.carried_unit().is_empty():
		interrupt()


func _on_shop_changed() -> void:
	if not _committing and is_picker_open():
		_refresh_picker()


func _on_transaction(operation: StringName, result: Dictionary) -> void:
	if result.ok and operation in [&"start_new_run", &"advance_to_next_day"]:
		interrupt()


func _before_phase_change(next: int) -> void:
	if next >= PHASE.Phase.BATTLE:
		interrupt()


func _take_actor(live: bool) -> bool:
	var id := logic.carried_id
	var actor := _home.hold_board_actor(id) if live else _board.get_carry_projection(id)
	if actor.is_empty():
		return false
	var previous_hips := _avatar._daily_bone_world("Hips") if is_instance_valid(_avatar) else Vector3.INF
	_restore_actor()
	_avatar = actor.avatar
	_held = {
		"id": id, "live": live, "anchor": actor.anchor, "transform": _avatar.transform,
		"motion": _avatar.motion_resource, "time": _avatar.time, "translation": _avatar.translation_policy,
		"horizontal": _avatar.horizontal_motion_enabled, "environment": _avatar.environment_collision_enabled,
	}
	_mount.global_transform = _player.visual.global_transform.orthonormalized()
	var initial_hips := previous_hips if previous_hips.is_finite() else _avatar._daily_bone_world("Hips")
	_pickup_from = _mount.to_local(initial_hips)
	_avatar.reparent(_mount, false)
	_avatar.transform = Transform3D.IDENTITY
	_avatar.environment_collision_enabled = false
	EXECUTION.switch_pose(_avatar, EXECUTION.path("carry_ots_walk_victim"), true, false, PICKUP_TIME)
	_avatar.sample_time(0.0)
	_avatar.apply_pose_blend(0.0)
	_fit = CONTACT.new(null, _avatar, false, _player.actor.skeleton, _player.actor._rig.semantic_bones)
	_carry_time = 0.0
	_board.set_carried_projection(id)
	_align_payload()
	return true


func _restore_actor() -> void:
	if _held.is_empty():
		return
	if is_instance_valid(_avatar) and not _avatar.is_queued_for_deletion():
		if is_instance_valid(_held.anchor) and not _held.anchor.is_queued_for_deletion():
			_avatar.reparent(_held.anchor, false)
			_avatar.transform = _held.transform
			_avatar.environment_collision_enabled = _held.environment
			_avatar.begin_pose_blend()
			_avatar.translation_policy = _held.translation
			_avatar.horizontal_motion_enabled = _held.horizontal
			_avatar.set_motion(_held.motion, false, false)
			_avatar.sample_time(float(_held.time))
			_avatar.apply_pose_blend(0.0)
		else:
			_avatar.queue_free()
	if _held.live and is_instance_valid(_home):
		_home.release_board_actor(_held.id)
	if is_instance_valid(_board) and _board.is_inside_tree():
		_board.set_carried_projection(0)
	_avatar = null
	_fit = null
	_held.clear()


func _align_payload() -> void:
	_mount.global_transform = _player.visual.global_transform.orthonormalized()
	var hips := _avatar._daily_bone_world("Hips")
	var shoulder := _fit.target_hips(_mount.global_basis.z)
	var weight := smoothstep(0.0, PICKUP_TIME, _carry_time)
	_avatar.global_position += _mount.to_global(_pickup_from).lerp(shoulder, weight) - hips


func _apply_carrier_support() -> void:
	if _fit != null and is_instance_valid(_avatar):
		_align_payload()
		_fit.fit_arms(_mount.global_basis.z, smoothstep(0.0, PICKUP_TIME, _carry_time))


func _process(delta: float) -> void:
	if _blocked():
		interrupt()
		return
	_notice_time = maxf(0.0, _notice_time - delta)
	if is_picker_open():
		return
	var cell := _feet_cell()
	if is_carrying():
		if not is_instance_valid(_avatar) or logic.carried_unit().is_empty():
			interrupt()
			return
		if not _held.live and _phase.get_phase() == PHASE.Phase.BATTLE_PREP:
			_take_actor(true)
		_carry_time += delta
		_avatar.sample_time(fposmod(_carry_time, _avatar.duration))
		_avatar.apply_pose_blend(delta)
		_align_payload()
	_update_preview(cell)
	_update_prompt(cell)


func _update_preview(cell: Vector2i) -> void:
	var desired := LOGIC.NO_CELL
	if is_picker_open():
		desired = logic.picker_cell
	elif is_carrying() and LOGIC.is_friendly_cell(cell):
		desired = cell
	if desired == _preview_cell and not _preview_dirty:
		return
	_preview_dirty = false
	_preview_cell = desired
	if desired == LOGIC.NO_CELL:
		_board.clear_carry_drop_preview()
	else:
		_board.set_carry_drop_preview(desired, logic.drop_range(desired))


func _update_prompt(cell: Vector2i) -> void:
	var text := ""
	if _notice_time > 0.0 and not _notice.is_empty():
		text = _notice
	elif is_carrying():
		var unit := logic.carried_unit()
		if cell == LOGIC.NO_CELL:
			text = "[Q / X] 撤回 %s 至备战席   [Esc / 右键] 放回原格" % _unit_name(unit)
		elif LOGIC.is_friendly_cell(cell):
			var occupant := _shop.get_board_unit(cell.x, cell.y)
			var action := "放下" if occupant.is_empty() or cell == logic.source else "换位"
			text = "[Q] %s   [X] 撤回备战席   [Esc / 右键] 放回原格" % action
		else:
			text = "请回己方半场落位   [X] 撤回备战席   [Esc / 右键] 放回原格"
	elif LOGIC.is_friendly_cell(cell):
		var unit := _shop.get_board_unit(cell.x, cell.y)
		if unit.is_empty():
			text = "[Q] 在此格上阵（备战席 %d）" % _shop.bench.size()
		else:
			text = "[Q] 肩扛搬起 %s %d★" % [_unit_name(unit), unit.star]
	_prompt.text = text
	_prompt.visible = not text.is_empty()


func _show_notice(text: String) -> void:
	_notice = text
	_notice_time = 2.8
	_prompt.text = text
	_prompt.show()


func _unit_name(unit: Dictionary) -> String:
	var char_id := str(unit.get("char_id", ""))
	return str(_shop.get_unit_config(char_id).get("display_name", char_id))


func _message(reason: StringName) -> String:
	match reason:
		&"bench_empty": return "备战席暂无棋子。"
		&"board_full": return "上阵人口已满（%d/%d），可先肩扛棋子按 X 撤回。" % [_shop.board.size(), _shop.level]
		&"bench_full": return "备战席已满。可以先落位，或按 Esc 放回原格。"
		&"enemy_half": return "只能在己方半场落位。"
		&"tile_occupied": return "这格已有棋子，请关闭菜单后重新选择。"
		&"battle_roster_locked": return "战斗期间不能调整阵容。"
		_: return "棋子已变更，请重新选择。"


func _refresh_picker() -> void:
	var cell := logic.picker_cell
	_picker_title.text = "备战席速选   ·   第 %d 列 / 第 %d 排" % [cell.x + 1, cell.y + 1]
	var blocker := logic.deploy_blocker()
	_picker_notice.visible = not blocker.is_empty()
	_picker_notice.text = _message(blocker) if not blocker.is_empty() else ""
	for child: Node in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	for index in _shop.bench.size():
		var unit := _shop.bench[index]
		var config := _shop.get_unit_config(unit.char_id)
		var prefix := "[%d] " % (index + 1) if index < 8 else ""
		var card := Button.new()
		card.text = "%s%s %d★\n%s · %s" % [prefix, config.display_name, unit.star, config.faction_name, config["class_name"]]
		card.custom_minimum_size = Vector2(142, 51)
		card.focus_mode = Control.FOCUS_NONE
		card.disabled = not blocker.is_empty()
		card.pressed.connect(_deploy.bind(int(unit.instance_id)))
		_cards.add_child(card)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 15
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("#102132ee")
	panel_style.border_color = Color("#72d3dcaa")
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(13)
	for margin: StringName in [&"content_margin_left", &"content_margin_right", &"content_margin_top", &"content_margin_bottom"]:
		panel_style.set(margin, 12.0)

	var hint := CenterContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -72
	hint.offset_bottom = -30
	_prompt = Label.new()
	_prompt.theme = theme
	_prompt.add_theme_color_override("font_color", Color("#e6fafa"))
	_prompt.add_theme_stylebox_override("normal", panel_style)
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_child(_prompt)
	_prompt.hide()

	_shield = Control.new()
	_shield.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(_shield)
	_shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shield.hide()

	_picker = CenterContainer.new()
	_picker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_picker)
	_picker.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_picker.offset_top = -250
	_picker.offset_bottom = -44
	var panel := PanelContainer.new()
	panel.theme = theme
	panel.add_theme_stylebox_override("panel", panel_style)
	_picker.add_child(panel)
	var stack := VBoxContainer.new()
	stack.custom_minimum_size.x = 440
	panel.add_child(stack)
	var header := HBoxContainer.new()
	stack.add_child(header)
	_picker_title = Label.new()
	_picker_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_picker_title)
	var close := Button.new()
	close.text = "关闭"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(interrupt)
	header.add_child(close)
	_picker_notice = Label.new()
	_picker_notice.add_theme_color_override("font_color", Color("#ffe0a1"))
	stack.add_child(_picker_notice)
	_cards = GridContainer.new()
	_cards.columns = 4
	stack.add_child(_cards)
	_picker.hide()


func _exit_tree() -> void:
	interrupt()
