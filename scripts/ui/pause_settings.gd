extends "res://scripts/ui/game_settings_drawer.gd"
## Same draft, widgets and commit path as the title. Only the layout is different.
const STYLE := preload("res://scripts/ui/sea_glass_tactics.gd")
var _scroll: ScrollContainer
var _groups := [0, 2]


func _ready() -> void:
	_startup = get_node("/root/DisplayStartup")
	if AudioServer.get_bus_index("Master") >= 0:
		_groups.insert(1, 1)
	for i in _groups.size():
		var index: int = _groups[i]
		var caption: String = ["画面显示", "音频", "操作视角"][index]
		var tab := UI.button(self, caption, Rect2(0, 16 + i*76, 194, 60), _select.bind(index), 25)
		tab.name = ["Display", "Audio", "Camera"][index]
		_tabs.append(tab)
	STYLE.line(self, Rect2(210, 10, 1, 380))
	_scroll = ScrollContainer.new()
	UI.place(self, _scroll, Rect2(222, 4, 526, 390))
	_scroll.mouse_filter = MOUSE_FILTER_STOP
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	STYLE.line(self, Rect2(0, 405, 748, 1))
	_status = UI.label(self, "", Rect2(0, 423, 362, 58), 21, false, STYLE.TEAL)
	UI.button(self, "恢复默认", Rect2(365, 423, 170, 58), _defaults, 24)
	UI.button(self, "保存设置", Rect2(549, 423, 199, 58), _save, 25, UI.PINK, false, 17)
	reset_draft()


func reset_draft() -> void:
	draft.values = _startup.settings.values.duplicate()
	_select(0)


func _select(index: int) -> void:
	_scroll.scroll_vertical = 0
	_show_tab(index)


func _show_tab(index: int) -> void:
	_tab = index
	_status.text = "更改将在保存后生效"
	_status.add_theme_color_override("font_color", UI.SECONDARY)
	for i in _tabs.size():
		_tabs[i].highlight(_groups[i] == index)
	if _content:
		_scroll.remove_child(_content)
		_content.queue_free()
	_content = Control.new()
	_content.mouse_filter = MOUSE_FILTER_IGNORE
	_content.custom_minimum_size = Vector2(510, 382)
	_scroll.add_child(_content)
	match index:
		0:
			_segments("显示模式", "mode", ["窗口", "无边框全屏", "独占全屏"], 4)
			_resolution(115)
			_segments("画质预设", "quality", ["中", "高", "极致"], 184)
			_toggle("垂直同步", "vsync", 306)
		1:
			var y := 18
			for bus: String in ["Master", "Music", "SFX", "Voice"]:
				if AudioServer.get_bus_index(bus) >= 0:
					var caption: String = {"Master":"主音量", "Music":"音乐音量", "SFX":"音效音量", "Voice":"语音音量"}[bus]
					_slider(caption, bus.to_lower(), y)
					y += 88
		2:
			_slider("鼠标灵敏度", "sensitivity", 22)
			_toggle("反转 Y 轴", "invert_y", 116)
			_toggle("镜头平滑", "smooth", 210)
	for child in _content.get_children():
		if child is HSlider:
			child.scrollable = false
			child.value_changed.connect(_draft_changed)
		elif child is Button and child.toggle_mode:
			child.toggled.connect(_draft_changed)


func _draft_changed(_value: Variant) -> void:
	_status.text = "更改将在保存后生效"
