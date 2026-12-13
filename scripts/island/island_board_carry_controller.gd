class_name IslandBoardCarryController
extends Node3D

const HUD := preload("res://scripts/ui/sea_glass_hud.gd")

const STYLE := preload("res://scripts/ui/sea_glass_tactics.gd")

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

var _prompt: HUD.Strip
var _shield: Control
var _picker: HUD.Strip
var _close: Button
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
		_prompt.hide()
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
		if cell == LOGIC.NO_CELL:
			text = "[Q / X] 撤回 | [右键] 取消"
		elif LOGIC.is_friendly_cell(cell):
			var occupant := _shop.get_board_unit(cell.x, cell.y)
			var action := "落位" if occupant.is_empty() or cell == logic.source else "换位"
			text = "[Q] %s | [X] 撤回 | [右键] 取消" % action
		else:
			text = "请回己方半场 | [X] 撤回 | [右键] 取消"
	elif LOGIC.is_friendly_cell(cell):
		var unit := _shop.get_board_unit(cell.x, cell.y)
		if unit.is_empty():
			text = "[Q] 上阵"
		else:
			text = "[Q] 搬起 %s %d★" % [_unit_name(unit), unit.star]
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
		&"board_full": return "上阵人口已满（%d/%d）" % [_shop.board.size(), _shop.level]
		&"bench_full": return "备战席已满"
		&"enemy_half": return "只能在己方半场落位。"
		&"tile_occupied": return "这格已有棋子，请关闭菜单后重新选择。"
		&"battle_roster_locked": return "战斗期间不能调整阵容。"
		_: return "棋子已变更，请重新选择。"


func _refresh_picker() -> void:
	var cell := logic.picker_cell
	_picker_title.text = "第 %d 列 / 第 %d 排" % [cell.x + 1, cell.y + 1]
	var blocker := logic.deploy_blocker()
	_picker_notice.text = _message(blocker) if not blocker.is_empty() else "还可上阵 %d 人（%d/%d）" % [_shop.level-_shop.board.size(), _shop.board.size(), _shop.level]
	_picker_notice.add_theme_color_override("font_color",STYLE.TEAL if blocker.is_empty() else STYLE.FOE)
	for child: Node in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	var count := _shop.bench.size()
	var cols := clampi(count, 1, 4)
	var notice_width := HUD.GLASS.font().get_string_size(_picker_notice.text,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x
	var width := maxf(maxf(650, ceilf(notice_width)+464), 36 + cols * 198 + (cols-1) * 10)
	var height := 62 if count == 0 else 146 if count <= 4 else 222
	_picker.offset_left = -width * 0.5
	_picker.offset_right = width * 0.5
	_picker.size.y = height
	_close.position.x = width - 118
	_picker_notice.size.x = width - 464
	_cards.visible = count > 0
	_cards.columns = cols
	var card_width := 338.0 if cols == 1 else 302.0 if cols == 2 else 198.0
	_cards.position = Vector2((width-cols*card_width-(cols-1)*10)*0.5,60)
	_cards.size = Vector2.ZERO
	for index in count:
		var unit := _shop.bench[index]
		var config := _shop.get_unit_config(unit.char_id)
		_add_picker_card(index, unit, config, card_width, not blocker.is_empty())
	# This strip owns the board lane while the prompt is hidden. Keep other lanes stacked.
	get_tree().call_group(HUD.STRIPS, "reposition")


func _add_picker_card(index: int, unit: Dictionary, config: Dictionary, width: float, blocked: bool) -> void:
	var key := "[%d]" % (index + 1) if index < 8 else ""
	var card := STYLE.button(_cards, key, Rect2(0,0,width,68), _deploy.bind(int(unit.instance_id)))
	card.custom_minimum_size = Vector2(width,68)
	card.alignment = HORIZONTAL_ALIGNMENT_LEFT
	card.disabled = blocked
	card.mouse_default_cursor_shape = Control.CURSOR_ARROW if blocked else Control.CURSOR_POINTING_HAND
	card.add_theme_color_override("font_color",STYLE.TEAL)
	for state in ["normal","hover","pressed","disabled","focus","hover_pressed"]:
		var inset := StyleBoxEmpty.new()
		inset.content_margin_left = 17
		card.add_theme_stylebox_override(state,inset)
	var face: ShaderMaterial = card.get_child(0).material
	if blocked:
		face.set_shader_parameter("top_tint",Color("#deedf0db"))
		face.set_shader_parameter("low_tint",Color("#cadfe7db"))
		face.set_shader_parameter("edge_tint",Color("#b0cbd3"))
	else:
		card.mouse_entered.connect(HUD.GLASS.tint.bind(face, HUD.GLASS.SELECTED))
		card.mouse_exited.connect(HUD.GLASS.tint.bind(face, HUD.GLASS.CLEAR))
	var cost := int(config.cost)
	if cost > 0 and cost <= STYLE.COLORS.size():
		STYLE.line(card,Rect2(6,17,6,34))
		var stripe := ColorRect.new()
		stripe.color = STYLE.COLORS[cost-1]
		HUD.GLASS.place(card,stripe,Rect2(7,18,4,32))
	STYLE.line(card,Rect2(50,12,1,44))
	var stars := "★".repeat(int(unit.star))
	var title := String(config.display_name)
	var font_size := 21
	var available := width-67.0
	var star_width := 16.0*stars.length()
	while font_size>14 and HUD.GLASS.font().get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x + star_width + 6 > available:
		font_size -= 1
	var name_width := ceilf(HUD.GLASS.font().get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x)+2
	var start := 55.0+(width-60-name_width-star_width-5)*0.5
	STYLE.title(card,title,start,5,name_width,31,font_size,STYLE.SUB if blocked else STYLE.INK)
	STYLE.title(card,stars,start+name_width+5,5,star_width+3,31,16,STYLE.GOLD)
	HUD.GLASS.label(card,"%s · %s" % [config.faction_name,config["class_name"]],Rect2(55,35,width-60,25),16,true,STYLE.SUB)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	_prompt = HUD.strip(layer, HUD.Lane.BOARD)

	_shield = Control.new()
	_shield.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(_shield)
	_shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shield.hide()

	_picker = HUD.strip(layer,HUD.Lane.BOARD,650)
	_picker.name = "QuickBenchPicker"
	_picker.size.y = 146
	HUD.GLASS.hud_surface(_picker,24)
	STYLE.mark(_picker,"board",20,18,25)
	STYLE.title(_picker,"备战席速选",53,10,122,40,22)
	_picker_title = STYLE.title(_picker,"",181,11,162,39,18,STYLE.SUB)
	_picker_notice = STYLE.title(_picker,"",328,11,201,39,18,STYLE.TEAL,true)
	_close = STYLE.button(_picker,"关闭 [Q]",Rect2(532,13,100,35),interrupt)
	_close.add_theme_font_size_override("font_size",17)
	_cards = GridContainer.new()
	_cards.add_theme_constant_override("h_separation",10)
	_cards.add_theme_constant_override("v_separation",8)
	_picker.add_child(_cards)


func _exit_tree() -> void:
	interrupt()
