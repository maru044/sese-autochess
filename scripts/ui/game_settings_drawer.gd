extends Control

const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const STORE := preload("res://scripts/ui/game_settings_store.gd")

signal settings_saved(values: Dictionary)

var draft := STORE.new()
var _tabs: Array[Button] = []
var _content: Control
var _status: Label
var _tab := 0
var _startup: Node


func _ready() -> void:
	_startup = get_node("/root/DisplayStartup")
	draft.values = _startup.settings.values.duplicate()
	UI.label(self, "系统设置", Rect2(0, 12, 516, 72), 48)
	for index in 3:
		var caption: String = ["画面显示","音频","操作视角"][index]
		_tabs.append(UI.button(self, caption, Rect2(22 + index * 162, 96, 151, 53), _show_tab.bind(index), 23))
	_status = UI.label(self, "", Rect2(12, 637, 492, 38), 20)
	UI.button(self, "恢复默认", Rect2(23, 682, 221, 62), _defaults, 28)
	UI.button(self, "保存设置", Rect2(261, 682, 233, 62), _save, 28, UI.PINK, false, 19)
	_show_tab(0)


func _show_tab(index: int) -> void:
	_tab = index
	_status.text = ""
	for i in 3:
		_tabs[i].highlight(i == index)
	if _content:
		_content.hide()
		_content.queue_free()
	_content = Control.new()
	UI.place(self, _content, Rect2(0, 0, 516, 640))
	for y in [166, 653]:
		var line := ColorRect.new()
		line.color = Color("#ffffff80")
		UI.place(_content, line, Rect2(32, y, 452, 1))
	match index:
		0:
			_segments("显示模式", "mode", ["窗口", "无边框全屏", "独占全屏"], 176)
			_resolution()
			_segments("画质预设", "quality", ["中", "高", "极致"], 360)
			_slider("主音量", "master", 470)
			_slider("音乐音量", "music", 527)
			_toggle("垂直同步", "vsync", 585)
		1:
			_slider("主音量", "master", 206)
			_slider("音乐音量", "music", 296)
			_slider("音效音量", "sfx", 386)
			_slider("语音音量", "voice", 476)
		2:
			_slider("鼠标灵敏度", "sensitivity", 214)
			_toggle("反转 Y 轴", "invert_y", 315)
			_toggle("镜头平滑", "smooth", 416)


func _segments(caption: String, key: String, options: Array, y: int) -> void:
	UI.label(_content, caption, Rect2(30, y, 450, 40), 25, false)
	for i in options.size():
		var button := UI.button(_content, options[i], Rect2(27 + i*156, y+46, 155, 46), func():
			draft.values[key] = i
			_show_tab(_tab), 22)
		button.highlight(draft.values[key] == i)


func _resolution(y := 290) -> void:
	UI.label(_content, "分辨率", Rect2(30, y, 134, 50), 25, false)
	var menu := PopupMenu.new()
	_content.add_child(menu)
	UI.popup(menu)
	for resolution in STORE.RESOLUTIONS:
		menu.add_item("%d × %d" % [resolution.x, resolution.y])
	var current := menu.get_item_text(draft.values.resolution)
	var field := UI.button(_content, current + "      ▾", Rect2(167, y+5, 328, 46), Callable(), 24)
	field.pressed.connect(UI.show_popup.bind(menu, field))
	menu.index_pressed.connect(func(index):
		draft.values.resolution = index
		_show_tab(_tab))


func _toggle(caption: String, key: String, y: int) -> void:
	UI.label(_content, caption, Rect2(30, y, 300, 46), 25, false)
	var toggle := Button.new()
	toggle.toggle_mode = true
	toggle.flat = true
	toggle.button_pressed = draft.values[key]
	UI.place(_content, toggle, Rect2(396, y+4, 86, 38))
	toggle.mouse_filter = MOUSE_FILTER_STOP
	toggle.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	toggle.draw.connect(func():
		var active := toggle.button_pressed
		toggle.draw_style_box(UI.box(Color("#28dcdc") if active else Color("#91adb9"),Color.WHITE,19),Rect2(0,0,86,38))
		toggle.draw_circle(Vector2(66 if active else 20,19),16,Color.WHITE,true,-1,true))
	toggle.toggled.connect(func(active): draft.values[key] = active)


func _slider(caption: String, key: String, y: int) -> void:
	var sensitivity := key == "sensitivity"
	UI.label(_content, caption, Rect2(30, y, 140, 46), 24, false)
	var readout := UI.label(_content, "", Rect2(428, y, 76, 46), 22)
	var slider := HSlider.new()
	slider.min_value = 0.2 if sensitivity else 0.0
	slider.max_value = 2.0 if sensitivity else 100.0
	slider.step = 0.1 if sensitivity else 1.0
	slider.value = draft.values[key]
	for state in ["slider","grabber_area","grabber_area_highlight"]:
		slider.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var blank := ImageTexture.create_from_image(Image.create(28,28,false,Image.FORMAT_RGBA8))
	for icon in ["grabber","grabber_highlight"]:
		slider.add_theme_icon_override(icon, blank)
	UI.place(_content, slider, Rect2(158, y, 270, 46))
	slider.mouse_filter = MOUSE_FILTER_STOP
	slider.draw.connect(func():
		var x := 14 + slider.ratio * 242
		slider.draw_style_box(UI.box(Color("#afd4df")), Rect2(0,15,270,16))
		slider.draw_style_box(UI.box(Color("#24eef4")), Rect2(0,15,x+8,16))
		slider.draw_circle(Vector2(x,24),16,Color("#5399a966"),true,-1,true)
		slider.draw_circle(Vector2(x,22),14,Color.WHITE,true,-1,true))
	var update := func(value: float):
		if sensitivity:
			draft.values[key] = value
			readout.text = "%.1f" % value
		else:
			draft.values[key] = int(value)
			readout.text = "%d%%" % value
	slider.value_changed.connect(update)
	update.call(slider.value)


func _defaults() -> void:
	draft.reset()
	_show_tab(_tab)
	_status.text = "已恢复默认值，保存后生效"


func _save() -> void:
	if not draft.save():
		_status.text = "保存失败，请检查磁盘空间"
		return
	_startup.settings.values = draft.values.duplicate()
	_startup.settings.apply(get_window())
	settings_saved.emit(_startup.settings.values)
	_status.text = "设置已保存"
