extends ColorRect
## Local debug-build console. Commands mutate the same store the merchant uses.
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const STORE := preload("res://scripts/autochess/autochess_token_store.gd")
const PANEL_SIZE := Vector2(752, 246)
var _store: STORE
var _panel: Control
var _line: LineEdit
var _balance: Label
var _status: Label
var _prior_focus: Control
var _prior_mouse := Input.MOUSE_MODE_VISIBLE
var _prior_pause := false


func bind(store: STORE) -> void:
	_store = store
	color = Color("#0b24447b")
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()
	_panel = Control.new()
	_panel.size = PANEL_SIZE
	add_child(_panel)
	UI.sheet(_panel, Rect2(Vector2.ZERO, PANEL_SIZE), UI.FROST, 24)
	UI.label(_panel, "测试控制台", Rect2(24, 10, 220, 42), 30, false)
	_balance = UI.label(_panel, "", Rect2(241, 10, 370, 42), 23, false)
	UI.button(_panel, "关闭 [Esc]", Rect2(604, 12, 124, 38), close, 20)
	UI.label(_panel, "测试余额写入当前存档。仅 Debug 构建可用。", Rect2(24, 55, 704, 32), 21, false, UI.SECONDARY)
	_line = LineEdit.new()
	_line.name = "Command"
	_line.max_length = 64
	UI.field(_panel, _line, Rect2(24, 94, 566, 42), "输入 token add 10，回车执行")
	_line.text_submitted.connect(_submit)
	UI.button(_panel, "执行", Rect2(604, 94, 124, 42), func(): _submit(_line.text), 22, UI.PINK)
	UI.button(_panel, "+1 令牌", Rect2(24, 146, 121, 38), _submit.bind("token add 1"), 20)
	UI.button(_panel, "+10 令牌", Rect2(156, 146, 130, 38), _submit.bind("token add 10"), 20)
	UI.button(_panel, "命令帮助", Rect2(297, 146, 128, 38), _submit.bind("help"), 20)
	_status = UI.label(_panel, "", Rect2(24, 194, 704, 33), 21, false)
	_store.changed.connect(_refresh)
	resized.connect(_layout)
	_layout()
	_refresh()


func _layout() -> void:
	var ratio := minf(1.0, minf(size.x / (PANEL_SIZE.x + 24), size.y / (PANEL_SIZE.y + 24)))
	_panel.scale = Vector2.ONE * ratio
	_panel.position = (size - PANEL_SIZE * ratio) * 0.5


func _refresh() -> void:
	_balance.text = "四叶草令牌：%d" % _store.tokens


func open() -> void:
	if visible:
		return
	_prior_pause = get_tree().paused
	_prior_mouse = Input.mouse_mode
	_prior_focus = get_viewport().gui_get_focus_owner()
	_refresh()
	_status.text = "命令：help、token、token add <数量>。"
	_line.clear()
	show()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_line.grab_focus()


func close() -> void:
	if not visible:
		return
	_line.release_focus()
	hide()
	get_tree().paused = _prior_pause
	Input.mouse_mode = _prior_mouse
	if is_instance_valid(_prior_focus) and _prior_focus.is_visible_in_tree():
		_prior_focus.grab_focus()
	_prior_focus = null


func _exit_tree() -> void:
	if visible and get_tree() != null:
		get_tree().paused = _prior_pause
		Input.mouse_mode = _prior_mouse


func _submit(command: String) -> void:
	var words := command.strip_edges().to_lower().replace("\t", " ").split(" ", false)
	if words.is_empty():
		return
	_line.clear()
	_line.grab_focus()
	if words.size() == 1 and words[0] == "help":
		_status.text = "token 查余额；token add 1–9999 增加令牌。"
	elif words.size() == 1 and words[0] == "token":
		_status.text = "当前余额：%d 枚。" % _store.tokens
	elif words.size() == 3 and words[0] == "token" and words[1] == "add":
		var raw := words[2]
		if raw.length() > 4 or not raw.is_valid_int() or not _store.debug_grant_tokens(raw.to_int()):
			_status.text = "未增加令牌。请输入 1–9999 的整数，并确认余额未达上限。"
		else:
			_status.text = "已增加 %d 枚令牌，余额 %d 枚。" % [raw.to_int(), _store.tokens]
	else:
		_status.text = "未知命令。输入 help 查看可用命令。"
