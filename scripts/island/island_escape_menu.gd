extends CanvasLayer
## Owns the roam hotkeys and consumes Escape before gameplay or GUI shortcuts.

const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const INTERACTION := preload("res://scripts/island/island_h_interaction_controller.gd")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const SPA_RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const BOARD_CARRY := preload("res://scripts/island/island_board_carry_controller.gd")
const SIGNAL_MAGAZINE := preload("res://scripts/island/island_signal_magazine_controller.gd")

signal save_requested(id: String)
signal title_requested
signal assistant_requested

var daily_interaction: DAILY
var spa_recovery: SPA_RECOVERY
var board_carry: BOARD_CARRY
const KEEPER := preload("res://scripts/island/token_shop_keeper.gd")
var token_shop_keeper: KEEPER
const DEBUG_CONSOLE := preload("res://scripts/island/island_debug_console.gd")
var _debug_console: DEBUG_CONSOLE
const MOUNT := preload("res://scripts/island/island_centaur_mount_controller.gd")
var mount: MOUNT
var f_interaction: Node = null
var signal_magazine: SIGNAL_MAGAZINE
var _player: PLAYER
var _terminal: TERMINAL
var _interaction: INTERACTION
var _screen: ColorRect
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const STYLE := preload("res://scripts/ui/sea_glass_tactics.gd")
const SETTINGS := preload("res://scripts/ui/pause_settings.gd")
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const SIZE := Vector2(808,624)
const TAB_CAPTIONS := ["暂停", "保存", "游戏设置", "帮助"]
const TAB_NAMES := ["PauseTab", "SaveTab", "SettingsTab", "HelpTab"]

var _panel: Control
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _index := 0
var _settings: SETTINGS
var _slots: Array[Control] = []
var _cover: Control
var _time: Label
var _economy: Label
var _aroma: Button
var _status: Label
var _save_status: Label
var _save_toast: Control
var _save_message: Label
var _save_fade: Tween
var _help_scroll: ScrollContainer
var _prior_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _was_paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 40
	_build_ui()


func bind(player: PLAYER, terminal: TERMINAL = null, interaction: INTERACTION = null) -> void:
	_player = player
	_terminal = terminal
	_interaction = interaction
	if is_instance_valid(_interaction):
		for popup in _interaction.get_selector_popups():
			var route := _route_cancel.bind(popup)
			if not popup.window_input.is_connected(route):
				popup.window_input.connect(route)


func is_open() -> bool:
	return is_instance_valid(_screen) and _screen.visible


func bind_debug_console(store) -> void:
	if not OS.is_debug_build():
		return
	_debug_console = DEBUG_CONSOLE.new()
	_debug_console.name = "DebugConsole"
	# Stay above the merchant modal (110) while keeping one hotkey router.
	var overlay := CanvasLayer.new()
	overlay.name = "DebugConsoleOverlay"
	overlay.layer = 150
	add_child(overlay)
	overlay.add_child(_debug_console)
	_debug_console.bind(store)


func blocks_world_input() -> bool:
	return is_open() or token_shop_open() or (is_instance_valid(_debug_console) and _debug_console.visible)


func token_shop_open() -> bool:
	return is_instance_valid(token_shop_keeper) and token_shop_keeper.is_open()


func toggle_tactics() -> void:
	if token_shop_open():
		return
	if not is_instance_valid(_terminal) or is_open():
		return
	if not _terminal.is_open():
		if is_instance_valid(f_interaction) and f_interaction.is_ui_open():
			return
		if is_instance_valid(signal_magazine) and signal_magazine.is_open():
			return
		if is_instance_valid(_interaction) and _interaction.assignment_active:
			return
		if is_instance_valid(board_carry):
			board_carry.interrupt()
	_terminal.set_open(not _terminal.is_open())


func _input(event: InputEvent) -> void:
	if is_instance_valid(_debug_console):
		if event is InputEventKey:
			var toggle: bool = event.physical_keycode == KEY_QUOTELEFT or event.keycode in [KEY_QUOTELEFT, KEY_ASCIITILDE] or event.unicode == 126
			if toggle or (_debug_console.visible and event.is_action("ui_cancel")):
				get_viewport().set_input_as_handled()
				if event.pressed and not event.echo:
					if _debug_console.visible:
						_debug_console.close()
					elif not is_instance_valid(f_interaction) or not f_interaction.is_ui_open():
						if is_instance_valid(_player):
							_player.dragging_camera = false
						_debug_console.open()
				return
		if _debug_console.visible:
			return # Let the console's text field and buttons handle GUI input.
	if _route_cancel(event, get_viewport()):
		return
	if token_shop_open():
		if event is InputEventKey or (event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT):
			get_viewport().set_input_as_handled()
		return
	if is_open():
		_menu_input(event)
		return
	if is_instance_valid(mount) and mount.active():
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
			get_viewport().set_input_as_handled()
			return
		if event is InputEventKey and not _terminal.is_open() and not f_interaction.is_ui_open():
			var hotkey: Key = event.physical_keycode if event.physical_keycode else event.keycode
			if hotkey in [KEY_F, KEY_Q, KEY_H, KEY_E, KEY_SPACE, KEY_R, KEY_G, KEY_X]:
				if event.pressed and not event.echo:
					if hotkey == KEY_E:
						mount.interact()
					elif hotkey == KEY_SPACE:
						mount.jump()
				get_viewport().set_input_as_handled()
				return
	if is_instance_valid(signal_magazine) and signal_magazine.route_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if is_instance_valid(board_carry) and board_carry.is_carrying() and board_carry.interrupt():
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if is_instance_valid(f_interaction) and f_interaction.has_method("is_ui_open") and bool(f_interaction.call("is_ui_open")):
		return
	var terminal_open := is_instance_valid(_terminal) and _terminal.is_open()
	if event.pressed and not event.echo:
		if key == KEY_TAB and is_instance_valid(_terminal):
			toggle_tactics()
			get_viewport().set_input_as_handled()
			return
		if key == KEY_H and not terminal_open and is_instance_valid(_interaction) and _interaction.can_assign():
			if is_instance_valid(board_carry):
				board_carry.interrupt()
			if _interaction.set_assignment_mode(not _interaction.assignment_active):
				get_viewport().set_input_as_handled()
				return
	if terminal_open:
		if key == KEY_T and event.pressed and not event.echo:
			_terminal._on_advance_phase()
		get_viewport().set_input_as_handled()
		return
	if not event.pressed or event.echo:
		return
	if key == KEY_M:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		assistant_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if key == KEY_E and is_instance_valid(mount) and mount.interact():
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(board_carry) and board_carry.handle_key(key):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(spa_recovery):
		if key == KEY_E and (not is_instance_valid(daily_interaction) or not daily_interaction.has_activity()) and spa_recovery.press_interact():
			get_viewport().set_input_as_handled()
			return
		if key == KEY_Q and spa_recovery.master_body != 0:
			get_viewport().set_input_as_handled()
			return
	if key == KEY_E and is_instance_valid(token_shop_keeper) and token_shop_keeper.press_interact():
		get_viewport().set_input_as_handled()
		return
	if not is_instance_valid(daily_interaction):
		return
	if is_instance_valid(_interaction) and (_interaction.assignment_active or not _interaction.get_master_anchor().is_empty()):
		return
	if key == KEY_Q:
		daily_interaction.press_daily()
		get_viewport().set_input_as_handled()
	elif key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE] and daily_interaction.try_exit():
		get_viewport().set_input_as_handled()
	elif key == KEY_R:
		daily_interaction.interrupt()


func _route_cancel(event: InputEvent, viewport: Viewport) -> bool:
	var key := event as InputEventKey
	var escape_key := key != null and (key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE)
	if not escape_key and not event.is_action(&"ui_cancel"):
		return false
	viewport.set_input_as_handled()
	if event.is_pressed() and not event.is_echo():
		_back()
	return true


func _back() -> void:
	if token_shop_open():
		token_shop_keeper.dismiss()
		return
	if is_open():
		_resume()
		return
	if is_instance_valid(signal_magazine) and signal_magazine.handle_escape():
		return
	if is_instance_valid(f_interaction) and f_interaction.has_method("handle_escape") and bool(f_interaction.call("handle_escape")):
		return
	if is_instance_valid(_terminal) and _terminal.is_open():
		_terminal.set_open(false)
		return
	if is_instance_valid(mount) and mount.active():
		_show_confirmation()
		return
	if is_instance_valid(board_carry) and board_carry.interrupt():
		return
	if is_instance_valid(_interaction):
		if not _interaction.selected_anchor.is_empty():
			_interaction.close_selector()
			return
		if _interaction.assignment_active:
			_interaction.set_assignment_mode(false)
			return
	if is_instance_valid(spa_recovery) and spa_recovery.release_master():
		return
	if is_instance_valid(_interaction) and _interaction.stop_priority_performance():
		return
	if is_instance_valid(daily_interaction) and daily_interaction.try_exit():
		return
	_show_confirmation()


func _show_confirmation() -> void:
	_was_paused = get_tree().paused
	_prior_mouse_mode = Input.mouse_mode
	if is_instance_valid(_player):
		_player.dragging_camera = false
	_status.text = ""
	_save_status.text = ""
	_update_pause()
	_select(0)
	_settings.reset_draft()
	_screen.show()
	_help_scroll.scroll_vertical = 0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true


func show_status(message: String) -> void:
	if _index == 1:
		_save_status.text = message
		_refresh_slots()
	else:
		_status.text = message


func show_checkpoint_notice(message: String) -> void:
	# Sibling of the normally hidden pause screen. Never capture focus or pause play.
	if not is_instance_valid(_save_toast):
		_save_toast = Control.new()
		_save_toast.name = "CheckpointNotice"
		UI.place(self, _save_toast, Rect2(0, 0, 600, 54))
		_save_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_KEEP_SIZE)
		_save_toast.offset_top = 36
		_save_toast.offset_bottom = 90
		var rect := Rect2(Vector2.ZERO, _save_toast.size)
		UI.sheet(_save_toast, rect, UI.BANNER)
		_save_message = UI.label(_save_toast, "", rect, 21, true, STYLE.FOE)
	if _save_fade and _save_fade.is_valid():
		_save_fade.kill()
	_save_message.text = message
	_save_toast.modulate.a = 1.0
	_save_toast.show()
	_save_fade = create_tween()
	_save_fade.tween_interval(4.5)
	_save_fade.tween_property(_save_toast, "modulate:a", 0.0, 0.35)
	_save_fade.tween_callback(_save_toast.hide)


func dismiss() -> void:
	_resume()


func _resume() -> void:
	if not is_open():
		return
	_screen.hide()
	Input.mouse_mode = _prior_mouse_mode
	get_tree().paused = _was_paused


func _exit_tree() -> void:
	_resume()


func _confirm_exit() -> void:
	if is_open():
		get_tree().quit()


func _build_ui() -> void:
	_screen = ColorRect.new()
	_screen.name = "Confirmation"
	_screen.color = Color("#0b244456")
	_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	_screen.hide()
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = Control.new()
	UI.place(_screen, _panel, Rect2(Vector2.ZERO, SIZE))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.position = (_screen.size - SIZE)*0.5
	UI.hud_surface(_panel, 32)
	for i in TAB_CAPTIONS.size():
		var button := UI.button(_panel, TAB_CAPTIONS[i], Rect2(30+i*149, 26, 137, 58), _select.bind(i), 26)
		button.name = TAB_NAMES[i]
		_tabs.append(button)
		var page := Control.new()
		UI.place(_panel, page, Rect2(30, 104, 748, 490))
		_pages.append(page)
	STYLE.line(_panel, Rect2(30, 96, 748, 1))
	UI.button(_panel, "关闭 [Esc]", Rect2(630, 29, 148, 51), _resume, 22).name = "CloseMenu"
	_build_pause(_pages[0])
	_build_saves(_pages[1])
	_settings = SETTINGS.new()
	UI.place(_pages[2], _settings, Rect2(Vector2.ZERO, _pages[2].size))
	_settings.settings_saved.connect(_update_camera)
	_build_help(_pages[3])
	_select(0)


func _build_help(page: Control) -> void:
	STYLE.title(page, "操作指南", 0, 0, 185, 48, 29)
	STYLE.title(page, "同一个键在不同场合可能有不同用途。", 187, 2, 555, 45, 21, UI.SECONDARY)
	STYLE.line(page, Rect2(0, 52, 748, 1))
	_help_scroll = ScrollContainer.new()
	_help_scroll.name = "HelpScroll"
	_help_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UI.place(page, _help_scroll, Rect2(0, 65, 748, 386))
	_help_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 5)
	_help_scroll.add_child(stack)

	_help_group(stack, "01  探索与镜头", [
		["W / A / S / D", "前进、左移、后退、右移"],
		["Shift", "移动时按住奔跑"],
		["Space", "探索时跳跃"],
		["右键拖动", "转动镜头；参演第一人称时转动视线"],
		["鼠标滚轮", "调整第三人称镜头远近；第一人称不缩放"],
		["G / R", "G 打招呼；R 返回出生点"],
	])
	_help_group(stack, "02  角色与场景互动", [
		["F", "靠近角色时打开互动面板；再按 F 可关闭"],
		["Q", "按场景提示使用座位等设施；坐着时可切换坐姿"],
		["H / 左键", "H 进入或退出互动指派；左键选择家具"],
		["C", "主角参演就位后，切换第一 / 第三人称"],
		["E", "花园浇水或收种；战后按提示拖动或放下倒地角色"],
		["鼠标中键", "打开或关闭信号菜单；打开后用 1–5 选择"],
		["Ctrl + Enter", "打开自由对话时发送消息"],
	])
	_help_group(stack, "03  商店、布阵与战斗", [
		["T", "进入下一时段；也可点击右上角按钮"],
		["骑乘安柏", "E 上下马，S 倒退，W / A / D 移动，Shift 疾驰，空格跳跃"],
		["令牌商店：E", "在柜台外面向砂糖，打开四叶草令牌商店"],
		["商店：E / F", "刷新台：E 刷新，F 买经验；对准商品按 E 购买"],
		["Tab", "打开或关闭布阵面板；也可点击右上的「布阵」"],
		["棋盘：Q", "空棋格打开备战席速选；有棋子则搬起，再按 Q 放置"],
		["1–8 / X", "速选时按 1–8 选备战席；搬棋时按 X 撤回备战席"],
		["右键 / Esc", "取消搬棋并恢复原位"],
		["Space / V", "战斗中 Space 暂停或继续自动战斗，V 展开或收起数据栏"],
		["Enter", "结算报告出现后进入休息时段"],
	])
	_help_group(stack, "04  菜单与显示", [
		["Esc", "优先关闭当前面板或结束互动；平时暂停，暂停时继续"],
		["Tab / ← →", "在暂停菜单切换标签；Shift + Tab 反向切换"],
		["F3", "显示或隐藏性能信息"],
	])
	STYLE.title(page, "滚轮 / ↑ ↓ 滚动查看  ·  Page Up / Page Down 翻页", 0, 455, 748, 36, 19, UI.SECONDARY)


func _help_group(stack: VBoxContainer, heading: String, rows: Array) -> void:
	var header := Control.new()
	header.custom_minimum_size.y = 44
	stack.add_child(header)
	STYLE.title(header, heading, 9, 0, 680, 42, 23, STYLE.TEAL)
	for row: Array in rows:
		var item := Control.new()
		item.custom_minimum_size.y = 41
		stack.add_child(item)
		UI.sheet(item, Rect2(0, 0, 726, 41), UI.CLEAR, 8)
		UI.sheet(item, Rect2(9, 6, 147, 29), UI.FROST, 7)
		UI.label(item, row[0], Rect2(12, 5, 141, 30), 18)
		UI.label(item, row[1], Rect2(171, 0, 543, 41), 20, false)


func _build_pause(page: Control) -> void:
	_cover = Control.new()
	UI.place(page, _cover, Rect2(0, 22, 394, 268))
	STYLE.mark(page, "board", 425, 36, 30)
	STYLE.title(page, "游戏已暂停", 466, 24, 275, 52, 29)
	_time = STYLE.title(page, "", 425, 85, 320, 46, 26)
	_economy = STYLE.title(page, "", 425, 135, 320, 42, 22, UI.SECONDARY)
	UI.button(page, "继续游戏", Rect2(425,195,323,58), _resume, 28, UI.PINK, false, 19).name = "ContinueGame"
	UI.button(page, "游戏助手 [M]", Rect2(425,260,323,50), _resume_assistant, 23).name = "OpenAssistant"
	_aroma = UI.button(page, "", Rect2(8,245,192,44), _toggle_aroma, 19)
	_aroma.hide()
	STYLE.line(page, Rect2(0,318,748,1))
	STYLE.title(page, "返回标题时会自动保存进度", 0,335,720,40,21,UI.SECONDARY)
	UI.button(page, "返回标题界面", Rect2(0,390,370,68), title_requested.emit, 26).name = "ReturnTitle"
	var exit := STYLE.button(page, "退出游戏", Rect2(514,390,234,68), _confirm_exit, "sale")
	exit.name = "ExitGame"
	exit.add_theme_font_size_override("font_size", 24)
	_status = STYLE.title(page, "", 0,461,740,34,20,STYLE.FOE)


func _resume_assistant() -> void:
	_resume()
	assistant_requested.emit()


func _toggle_aroma() -> void:
	if not is_instance_valid(token_shop_keeper):
		return
	var store := token_shop_keeper.store
	store.set_aroma_enabled(not store.aroma_enabled)
	_update_pause()


func _update_pause() -> void:
	_aroma.visible = is_instance_valid(token_shop_keeper) and token_shop_keeper.store.is_unlocked("aphrodisiac_aroma")
	if _aroma.visible:
		_aroma.text = "关闭催情香薰" if token_shop_keeper.store.aroma_enabled else "开启催情香薰"
	var phase := 0
	if is_instance_valid(_terminal) and _terminal._shop and _terminal._day_phase:
		var shop := _terminal._shop
		phase = _terminal._day_phase.get_phase()
		_time.text = "第 %d 天  ·  %s  %s" % [shop.day, SAVE.DAY.CLOCK_TEXT[phase], SAVE.DAY.PHASE_LABELS[phase]]
		_economy.text = "Lv.%d    ·    金币 %dG" % [shop.level, shop.gold]
	_photo(_cover, SAVE.thumbnail(phase))


func _photo(frame: Control, source: String) -> void:
	if frame.get_meta("photo", "") == source:
		return
	frame.set_meta("photo", source)
	for child in frame.get_children():
		child.hide()
		child.queue_free()
	if not source.is_empty():
		UI.sheet(frame, Rect2(Vector2.ZERO, frame.size), UI.CLEAR, 18, true, source)


func _build_saves(page: Control) -> void:
	STYLE.title(page, "手动存档", 0,7,200,50,27)
	_save_status = STYLE.title(page, "", 202,8,546,48,21,STYLE.TEAL,true)
	for i in 3:
		var row := Control.new()
		UI.place(page, row, Rect2(0, 64 + i*146, 748, 132))
		_slots.append(row)
		UI.sheet(row, Rect2(Vector2.ZERO,row.size), UI.CLEAR, 18)
		var frame := Control.new()
		frame.name = "Frame"
		UI.place(row, frame, Rect2(14,12,159,108))
		var empty := Control.new()
		empty.name = "Empty"
		UI.place(row, empty, Rect2(14,12,159,108))
		UI.sheet(empty, Rect2(0,0,159,108), UI.FROST, 12)
		STYLE.mark(empty,"box",53,29,52,UI.SECONDARY)
		STYLE.title(row,"手动存档 0%d" % (i+1),192,8,338,42,25)
		STYLE.title(row,"",192,50,377,37,20,UI.SECONDARY).name = "Progress"
		STYLE.title(row,"",192,85,377,37,19,UI.SECONDARY).name = "SavedAt"
		var item := STYLE.button(row, "保存", Rect2(578,36,149,60), save_requested.emit.bind("slot_%d" % (i+1)))
		item.name = "Save%d" % (i+1)
		item.add_theme_font_size_override("font_size", 23)


func _refresh_slots() -> void:
	var entries := SAVE.list_slots()
	for i in 3:
		var id := "slot_%d" % (i+1)
		var row := _slots[i]
		var button: Button = row.get_node("Save%d" % (i+1))
		var occupied := FileAccess.file_exists(SAVE.slot_path(id))
		button.text = "覆盖保存" if occupied else "保存"
		row.get_node("Empty").visible = not entries.has(id)
		if entries.has(id):
			var data: Dictionary = entries[id]
			_photo(row.get_node("Frame"), SAVE.thumbnail(data.phase))
			row.get_node("Progress").text = "第 %d 天  ·  %s  ·  %s  ·  Lv.%d" % [data.day, data.clock_text, data.difficulty_name, data.level]
			row.get_node("SavedAt").text = data.saved_at
		else:
			_photo(row.get_node("Frame"), "")
			row.get_node("Progress").text = "存档无法读取" if occupied else "空槽位"
			row.get_node("SavedAt").text = ""


func _select(index: int) -> void:
	_index = index
	for i in _pages.size():
		_pages[i].visible = i == index
		_tabs[i].highlight(i == index)
	if index == 1:
		_refresh_slots()


func _update_camera(values: Dictionary) -> void:
	if is_instance_valid(_player):
		_player.apply_camera_settings(values)


func _menu_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	var focused := get_viewport().gui_get_focus_owner()
	if focused and _panel.is_ancestor_of(focused):
		if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] or (focused is HSlider and key in [KEY_LEFT, KEY_RIGHT]):
			return # let the focused control handle activation / slider steps
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	match key:
		KEY_TAB:
			_select(posmod(_index + (-1 if event.shift_pressed else 1), _pages.size()))
		KEY_LEFT, KEY_RIGHT:
			_select(posmod(_index + (-1 if key == KEY_LEFT else 1), _pages.size()))
		KEY_PAGEUP, KEY_PAGEDOWN:
			if _index == 3:
				_help_scroll.scroll_vertical += (1 if key == KEY_PAGEDOWN else -1) * int(_help_scroll.size.y - 46)
		KEY_UP, KEY_DOWN:
			if _index == 3:
				_help_scroll.scroll_vertical += 46 if key == KEY_DOWN else -46
				return
			var targets: Array[Control] = []
			for item in _pages[_index].find_children("*", "Control", true, false):
				if item.is_visible_in_tree() and (item is HSlider or (item is Button and not item.disabled)):
					targets.append(item)
			if not targets.is_empty():
				var at := targets.find(focused)
				var next := posmod(at + (-1 if key == KEY_UP else 1), targets.size()) if at >= 0 else 0
				var item := targets[next]
				item.focus_mode = Control.FOCUS_ALL
				item.add_theme_stylebox_override("focus", UI.box(Color.TRANSPARENT, STYLE.GOLD))
				item.grab_focus()
