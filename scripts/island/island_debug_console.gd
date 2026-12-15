extends ColorRect
## Local debug-build console. Commands mutate the same store the merchant uses.
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const STORE := preload("res://scripts/autochess/autochess_token_store.gd")
const PANEL_SIZE := Vector2(752, 484)
const AUDIO := preload("res://scripts/audio/island_audio_manager.gd")
var preview := AUDIO.new()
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
	add_child(preview)
	preview.process_mode = Node.PROCESS_MODE_ALWAYS
	preview.played.connect(func(_key,path,db): _status.text = "%s    %.1f dB" % [path.get_file(),db])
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
	var lines := UI.label(_panel, _sfx_list(), Rect2(25,233,706,232), 16, false, UI.SECONDARY)
	lines.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	_status.text = "输入 sfx list 查看试听命令，或输入 token 查询余额。"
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
	if words[0] == "sfx":
		_sfx(words)
	elif words.size() == 1 and words[0] == "help":
		_status.text = "token 查余额；token add 1–9999 增加令牌；sfx list 试听。"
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


func _sfx_list() -> String:
	var lines := PackedStringArray()
	for family in ["ambient","step","ui","battle","h"]:
		var options := AUDIO.keys_for(family)
		if family=="ambient":
			options.append_array(PackedStringArray(AUDIO.AMBIENCE.keys()))
		lines.append("sfx %s   %s" % [family,"  ".join(options)])
	lines.append("sfx voice   <角色ID> [句ID]  例如 sfx voice keqing")
	return "\n".join(lines)


func _sfx(words: PackedStringArray) -> void:
	if words.size()==2 and words[1]=="stop":
		preview.stop_all()
		_status.text = "试听已停止。"
	elif words.size()==2 and words[1]=="list":
		_status.text = "从下方任选一项，例如 sfx step sand 或 sfx voice keqing。输入 sfx stop 停止试听。"
	elif words.size() in [3,4] and words[1]=="voice":
		var line_id := preview.preview_voice(words[2], words[3] if words.size()==4 else "")
		_status.text = ("正在试听语音：%s / %s" % [words[2], line_id]) if not line_id.is_empty() else "没找到该角色语音。请输入角色 ID，例如 sfx voice keqing。"
	elif words.size()==3 and words[1]=="ambient" and words[2] in AUDIO.AMBIENCE:
		preview.preview(words[2])
		var gains: Vector2 = AUDIO.AMBIENCE[words[2]]
		_status.text = "海浪 %.1f dB    风吹树叶 %.1f dB" % [gains.x,gains.y]
	elif words.size()==3 and words[2] in AUDIO.keys_for(words[1]):
		preview.preview(words[2])
	else:
		_status.text = "没找到这条音效。输入 sfx list 查看用法。"
