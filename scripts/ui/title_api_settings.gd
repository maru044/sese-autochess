extends Control

signal closed
signal profiles_saved

const Client := preload("res://scripts/ai/game_llm_client.gd")
const UI := preload("res://scripts/ui/sea_glass_theme.gd")

var embedded := false
var _test_button: Button
var _lamp: Panel
var _started := 0
var _testing := false
var _client := Client.new()
var escape_managed := false
var _channel := Client.DIALOGUE
var _routes := {}
var _url := LineEdit.new()
var _model := LineEdit.new()
var _key := LineEdit.new()
var _stream_usage := Button.new()
var _model_transport := Client.Transport.new()
var _model_menu := PopupMenu.new()
var _fetch_button: Button
var _status: Label



func _ready() -> void:
	add_child(_client)
	add_child(_model_transport)
	_model_transport.finished.connect(_models_received)
	add_child(_model_menu)
	_model_menu.max_size.y = 360
	UI.popup(_model_menu)
	_model_menu.index_pressed.connect(_choose_model)
	var page := Control.new()
	add_child(page)
	page.size = Vector2(516, 782)
	page.mouse_filter = MOUSE_FILTER_IGNORE
	if not embedded:
		set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		page.set_anchors_and_offsets_preset(PRESET_CENTER, PRESET_MODE_KEEP_SIZE)
		UI.sheet(page, Rect2(Vector2.ZERO, page.size), UI.DRAWER, 32)
		UI.button(page, "×", Rect2(437, 26, 53, 47), close_panel, 28)
	UI.label(page, "API 设置", Rect2(0, 12, 516, 72), 48)
	for entry in [[Client.DIALOGUE, "自由对话", 24], [Client.ASSISTANT, "游戏助手", 266]]:
		_routes[entry[0]] = UI.button(page, entry[1], Rect2(entry[2], 100, 227, 54), _load_route.bind(entry[0]), 27)
	UI.label(page, "API 基础地址", Rect2(32, 178, 440, 43), 26, false)
	UI.field(page, _url, Rect2(30, 230, 464, 50), "https://api.openai.com/v1")
	_url.drag_and_drop_selection_enabled = false
	_url.tooltip_text = "服务地址自带 /v1 或其他路径时，请一并填入。"
	UI.label(page, "模型 ID", Rect2(32, 296, 440, 43), 26, false)
	UI.field(page, _model, Rect2(30, 347, 298, 50), "填写或选择模型")
	_fetch_button = UI.button(page, "拉取模型", Rect2(345, 347, 149, 50), _fetch_models, 24)
	UI.label(page, "API 密钥", Rect2(32, 416, 440, 43), 26, false)
	UI.field(page, _key, Rect2(30, 468, 464, 49))
	_key.secret = true
	_key.secret_character = "*"
	_stream_usage.toggle_mode = true
	_stream_usage.flat = true
	_stream_usage.tooltip_text = "仅在服务支持流式用量统计时开启。"
	UI.place(page, _stream_usage, Rect2(33, 539, 460, 46))
	_stream_usage.mouse_filter = MOUSE_FILTER_STOP
	_stream_usage.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	UI.label(_stream_usage, "请求流式用量统计", Rect2(58, 0, 397, 46), 25, false)
	_stream_usage.draw.connect(_draw_check)
	for edit in [_url, _key, _model]:
		edit.text_changed.connect(_connection_edited)
	UI.sheet(page, Rect2(30, 605, 464, 50))
	_lamp = Panel.new()
	UI.place(page, _lamp, Rect2(56, 615, 30, 30))
	_status = UI.label(page, "", Rect2(104, 605, 377, 50), 22, false)
	_status.mouse_filter = MOUSE_FILTER_PASS
	_test_button = UI.button(page, "测试连接", Rect2(23, 682, 221, 62), _test_connection, 28)
	UI.button(page, "保存配置", Rect2(261, 682, 233, 62), _save, 28, UI.PINK, false, 19)
	_load_route(_channel)


func _draw_check() -> void:
	var active := _stream_usage.button_pressed
	_stream_usage.draw_style_box(UI.box(Color("#23e0e8") if active else Color("#d8edf0")), Rect2(0,4,38,38))
	if active:
		_stream_usage.draw_polyline(PackedVector2Array([Vector2(8,22), Vector2(16,31), Vector2(31,15)]), Color.WHITE, 5, true)


func open() -> void:
	show()
	_client.reload_profiles()
	_load_route(_channel)
	_url.grab_focus()


func _load_route(channel: String) -> void:
	_connection_edited()
	_channel = channel
	for route in _routes:
		_routes[route].highlight(channel == route)
	var profile: Dictionary = _client.profiles[channel]
	_url.text = profile.url
	_model.text = profile.model
	_key.text = profile.key
	_stream_usage.visible = channel == Client.DIALOGUE
	_stream_usage.set_pressed_no_signal(profile.get("include_stream_usage", false))
	_stream_usage.queue_redraw()


func _message(text: String, color := Color("#ffb944")) -> void:
	_lamp.add_theme_stylebox_override("panel", UI.box(color, Color.WHITE, 16))
	_status.text = text
	_status.tooltip_text = text


func _connection_edited(_text := "") -> void:
	_model_transport.cancel()
	_model_menu.hide()
	_model_menu.clear()
	_fetch_button.disabled = false
	_test_button.disabled = false
	_testing = false
	_message("尚未测试连接")


func _test_connection() -> void:
	_connection_edited()
	if _model.text.strip_edges().is_empty():
		_message("请先填写模型 ID")
		return
	_started = Time.get_ticks_msec()
	_testing = true
	var error := _model_transport.start(_url.text.strip_edges(), _key.text.strip_edges(), {
		"model": _model.text.strip_edges(), "messages": [{"role": "user", "content": "Reply OK"}],
		"stream": false, "max_tokens": 32})
	_pending(error, "正在测试连接")


func _fetch_models() -> void:
	_connection_edited()
	_pending(_model_transport.fetch_models(_url.text.strip_edges(), _key.text.strip_edges()), "正在获取模型")


func _pending(error: String, message: String) -> void:
	_test_button.disabled = error.is_empty()
	_fetch_button.disabled = error.is_empty()
	if error.is_empty():
		_message(message)
	else:
		_message(error, Color("#ff566b"))


func _models_received(result: Dictionary, error: String) -> void:
	_fetch_button.disabled = false
	_test_button.disabled = false
	if not error.is_empty():
		_message(error, Color("#ff566b"))
	elif _testing:
		_message("连接正常 · 延迟 %d ms" % (Time.get_ticks_msec() - _started), Color("#46ed98"))
	else:
		for id in result.models:
			_model_menu.add_item(id)
		_message("找到 %d 个模型，请选择" % result.models.size(), Color("#46ed98"))
		UI.show_popup(_model_menu, _model)


func _choose_model(index: int) -> void:
	_model.text = _model_menu.get_item_text(index)
	_message("已选择模型，保存后生效")


func _save() -> void:
	_connection_edited()
	var result := _client.save_profile(_channel, _url.text, _model.text, _key.text, _stream_usage.button_pressed, Client.SOURCE_CLOUD_API)
	if result.is_empty():
		_message("连接配置已保存", Color("#46ed98"))
		profiles_saved.emit()
	else:
		_message(result, Color("#ff566b"))


func close_panel() -> void:
	_connection_edited()
	get_viewport().gui_release_focus()
	hide()
	closed.emit()


func handle_escape() -> bool:
	if not visible:
		return false
	if _model_menu.visible:
		_model_menu.hide()
	else:
		close_panel()
	return true


func _input(event: InputEvent) -> void:
	if not escape_managed and visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		handle_escape()
