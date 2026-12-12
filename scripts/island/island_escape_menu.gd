extends CanvasLayer
## Owns the roam hotkeys and consumes Escape before gameplay or GUI shortcuts.

const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const INTERACTION := preload("res://scripts/island/island_h_interaction_controller.gd")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const SPA_RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const BOARD_CARRY := preload("res://scripts/island/island_board_carry_controller.gd")
const SIGNAL_MAGAZINE := preload("res://scripts/island/island_signal_magazine_controller.gd")

signal api_configuration_requested

var daily_interaction: DAILY
var spa_recovery: SPA_RECOVERY
var board_carry: BOARD_CARRY
var f_interaction: Node = null
var signal_magazine: SIGNAL_MAGAZINE
var _player: PLAYER
var _terminal: TERMINAL
var _interaction: INTERACTION
var _screen: ColorRect
var _api_button: Button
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


func _input(event: InputEvent) -> void:
	if _route_cancel(event, get_viewport()):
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
	if is_open():
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(f_interaction) and f_interaction.has_method("is_ui_open") and bool(f_interaction.call("is_ui_open")):
		return
	var terminal_open := is_instance_valid(_terminal) and _terminal.is_open()
	if event.pressed and not event.echo:
		if key == KEY_TAB and is_instance_valid(_terminal):
			if is_instance_valid(board_carry):
				board_carry.interrupt()
			_terminal.set_open(not terminal_open)
			get_viewport().set_input_as_handled()
			return
		if key == KEY_H and not terminal_open and is_instance_valid(_interaction) and _interaction.can_assign():
			if is_instance_valid(board_carry):
				board_carry.interrupt()
			if _interaction.set_assignment_mode(not _interaction.assignment_active):
				get_viewport().set_input_as_handled()
				return
	if terminal_open:
		get_viewport().set_input_as_handled()
		return
	if not event.pressed or event.echo:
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
	_api_button.visible = is_instance_valid(f_interaction)
	_screen.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true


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
	_screen.color = Color("#07122282")
	_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	_screen.hide()
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 448.0
	var glass := StyleBoxFlat.new()
	glass.bg_color = Color("#121e30f5")
	glass.border_color = Color("#65c9d288")
	glass.set_border_width_all(1)
	glass.set_corner_radius_all(15)
	glass.content_margin_left = 24.0
	glass.content_margin_right = 24.0
	glass.content_margin_top = 22.0
	glass.content_margin_bottom = 22.0
	panel.add_theme_stylebox_override("panel", glass)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 18
	panel.theme = theme
	center.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	panel.add_child(content)
	var title := Label.new()
	title.text = "退出游戏确认弹窗（占位 UI）"
	title.add_theme_font_size_override("font_size", 24)
	content.add_child(title)
	var prompt := Label.new()
	prompt.text = "确定要退出游戏吗？"
	prompt.modulate = Color("#c1dce9")
	content.add_child(prompt)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	content.add_child(buttons)
	_add_button(buttons, "ContinueGame", "继续游戏 (Esc)", Color("#ace9ea"), _resume)
	_api_button = _add_button(buttons, "ApiSettings", "API 配置", Color("#ace9ea"), _open_api_configuration)
	_api_button.hide()
	_add_button(buttons, "ExitGame", "退出游戏", Color("#ffc3b4"), _confirm_exit)


func _open_api_configuration() -> void:
	_resume()
	api_configuration_requested.emit()


func _add_button(parent: HBoxContainer, id: String, label: String, tint: Color, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = label
	button.custom_minimum_size.y = 44.0
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_color_override("font_color", tint)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
