extends Node

const STAGE := preload("res://scripts/ui/menu_lounge_stage.gd")
const TITLE := preload("res://scripts/ui/sea_glass_title.gd")
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const SETTINGS := preload("res://scripts/ui/game_settings_drawer.gd")
const API := preload("res://scripts/ui/title_api_settings.gd")
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const ISLAND := "res://scenes/clover_island.tscn"
const DESIGN := Vector2(1664, 936)
const NAV := ["继续游戏", "新开局", "读档", "系统设置", "API 设置", "退出"]

var active := -1
var drawer: Control
var navigation: Array[Button] = []
var slots := {}
var selected_slot := ""
var difficulty := "standard"
var _layout: Control
var _launching := false
var _slide: Tween
var _confirming := false
var _api: API
var _save_cards := {}
var _difficulty_buttons := {}
var _delete: Button
var _read: Button
var _notice: Label
var _previous_size: Vector2i
var _previous_aa: Viewport.ScreenSpaceAA


func _ready() -> void:
	var audio := preload("res://scripts/audio/island_audio_manager.gd").new()
	add_child(audio)
	audio.add_to_group(&"sea_glass_audio")
	audio.set_environment("inside")
	var args := OS.get_cmdline_user_args()
	var startup := get_node("/root/DisplayStartup")
	var skip := "--skip-menu" in args or "--skip-menu" in OS.get_cmdline_args() or "--autochess-continue" in args
	if not startup.title_seen and (skip or Array(args).any(func(flag): return "-preview" in flag)):
		startup.title_seen = true
		get_tree().change_scene_to_file.call_deferred(ISLAND)
		return
	startup.title_seen = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_previous_size = get_window().content_scale_size
	_previous_aa = get_window().screen_space_aa
	get_window().content_scale_size = Vector2i(DESIGN)
	if RenderingServer.get_rendering_device() != null:
		get_window().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		add_child(STAGE.new())
	var layer := CanvasLayer.new()
	layer.layer = 110
	add_child(layer)
	_layout = Control.new()
	UI.place(layer, _layout, Rect2(Vector2.ZERO, DESIGN))
	get_viewport().size_changed.connect(_resize)
	_resize()
	UI.sheet(_layout, Rect2(0,0,462,936), UI.BANNER)
	UI.place(_layout, TITLE.new(), Rect2(0,0,462,207))
	for i in NAV.size():
		var y: int = [242,338,434,518,602,686][i]
		var rect := Rect2(23, y, 320 if i < 2 else 302, 73 if i < 2 else 66)
		var item := UI.button(_layout, NAV[i], rect, select.bind(i), 38 if i < 2 else 33,
			UI.PINK if i == 0 else UI.FROST, true, 28)
		navigation.append(item)
	_notice = UI.label(_layout, "", Rect2(15, 765, 390, 45), 21)
	_refresh_slots()
	if startup.has_meta(&"checkpoint_history_trimmed"):
		startup.remove_meta(&"checkpoint_history_trimmed")
		_notice.text = "自动存档已裁剪部分对话记录"


func _exit_tree() -> void:
	if _previous_size != Vector2i.ZERO:
		get_window().content_scale_size = _previous_size
		get_window().screen_space_aa = _previous_aa


func _resize() -> void:
	var extent := get_viewport().get_visible_rect().size
	_layout.scale = Vector2.ONE * minf(extent.x / DESIGN.x, extent.y / DESIGN.y)
	_layout.position = (extent - _layout.scale * DESIGN) * 0.5


func _refresh_slots() -> void:
	slots = SAVE.list_slots()
	selected_slot = SAVE.latest_slot(slots)
	var resume := navigation[0]
	resume.disabled = slots.is_empty()
	resume.tooltip_text = "暂无可继续的存档" if resume.disabled else ""
	resume.mouse_default_cursor_shape = Control.CURSOR_ARROW if resume.disabled else Control.CURSOR_POINTING_HAND
	UI.tint(resume.face, UI.FROST if resume.disabled else UI.PINK)
	resume.caption.modulate.a = 0.48 if resume.disabled else 1.0


func select(index: int) -> void:
	if _launching:
		return
	_notice.text = ""
	if index == 0:
		_refresh_slots()
		if not selected_slot.is_empty():
			_launch("load_slot")
		return
	if index == 5:
		get_tree().quit()
		return
	if index == active:
		index = -1
	if is_instance_valid(drawer):
		_retire()
	active = index
	for i in navigation.size():
		navigation[i].highlight(i == active)
	if active < 0:
		return
	var rect := Rect2(1156, 138, 472, 642) if active == 1 else Rect2(1130, 66, 516, 782)
	drawer = Control.new()
	UI.place(_layout, drawer, rect)
	UI.sheet(drawer, Rect2(Vector2.ZERO, rect.size), UI.DRAWER, 27 if active == 1 else 33)
	match active:
		1:
			_build_new()
		2:
			_refresh_slots()
			_build_load()
		3:
			drawer.add_child(SETTINGS.new())
		4:
			_api = API.new()
			_api.embedded = true
			_api.escape_managed = true
			drawer.add_child(_api)
	drawer.position.x += 110
	drawer.modulate.a = 0
	_slide = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_property(drawer, "position:x", rect.position.x, 0.22)
	_slide.tween_property(drawer, "modulate:a", 1.0, 0.22)


func _retire() -> void:
	_confirming = false
	if _slide:
		_slide.kill()
	if is_instance_valid(_api):
		_api._connection_edited()
		_api = null
	_save_cards.clear()
	_difficulty_buttons.clear()
	drawer.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	drawer.process_mode = Node.PROCESS_MODE_DISABLED
	var out := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	out.tween_property(drawer, "position:x", drawer.position.x + 110, 0.22)
	out.tween_property(drawer, "modulate:a", 0.0, 0.22)
	out.chain().tween_callback(drawer.queue_free)
	drawer = null


func _build_new() -> void:
	UI.sheet(drawer, Rect2(28,32,416,154), UI.CLEAR, 20, true, SAVE.thumbnail(0))
	UI.label(drawer, "选择难度", Rect2(0,201,472,65), 43)
	var presets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE.AI.PRESET_PATH))
	for i in presets.difficulties.size():
		var preset: Dictionary = presets.difficulties[i]
		var rect := Rect2(32 + (i%2)*215, 282 + floori(i/2.0)*87, 194, 70)
		var item := UI.button(drawer, preset.name, rect, _choose_level.bind(preset.id), 33, UI.CLEAR, false, 20)
		item.face.set_shader_parameter("cuts", Vector4(20, 6, 20, 6))
		var star := UI.label(item, "★", Rect2(27,-1,39,69), 32, true, UI.GOLD)
		_difficulty_buttons[preset.id] = {"item": item, "star": star}
	UI.button(drawer, "开始新旅程", Rect2(38,488,400,73), _launch.bind("new_game"), 37, UI.PINK, false, 27)
	_choose_level(difficulty)


func _choose_level(id: String) -> void:
	difficulty = id
	for key in _difficulty_buttons:
		var row: Dictionary = _difficulty_buttons[key]
		var selected: bool = id == key
		UI.tint(row.item.face, UI.SELECTED if selected else UI.CLEAR)
		row.star.visible = selected
		row.item.caption.position.x = 17 if selected else 0


func _build_load() -> void:
	UI.label(drawer, "读取存档", Rect2(0, 12, 516, 72), 48)
	for i in SAVE.SLOTS.size():
		var id: String = SAVE.SLOTS[i]
		var rect := Rect2(18,100+i*146,484,128)
		if not slots.has(id):
			UI.sheet(drawer, rect, UI.CLEAR, 16)
			UI.label(drawer, "空存档槽", rect, 29)
			continue
		var data: Dictionary = slots[id]
		var item := UI.button(drawer, "", rect, _choose_save.bind(id), 28, UI.CLEAR, false, 16)
		UI.sheet(item, Rect2(15,12,157,104), UI.CLEAR, 11, true, SAVE.thumbnail(data.phase))
		var auto := id == "auto"
		if auto:
			UI.label(item, "★", Rect2(184,6,37,45), 28, true, UI.GOLD)
		UI.label(item, data.label, Rect2(224 if auto else 188, 6, 255, 45), 28, false)
		var detail := "第%d天 %s · %s · Lv.%d · %dG" % [data.day,data.clock_text,data.difficulty_name,data.level,data.gold]
		UI.label(item, detail, Rect2(188,50,292,31), 18 if detail.length() < 29 else 16, false)
		UI.label(item, data.saved_at, Rect2(188,80,290,31), 19, false)
		_save_cards[id] = item
	_delete = UI.button(drawer, "删除存档", Rect2(23,682,221,62), _delete_slot, 28)
	_read = UI.button(drawer, "读取存档", Rect2(261,682,233,62), _launch.bind("load_slot"), 28, UI.PINK, false, 19)
	_choose_save(selected_slot)


func _choose_save(id: String) -> void:
	_confirming = false
	selected_slot = id
	_delete.caption.text = "删除存档"
	for key in _save_cards:
		_save_cards[key].highlight(key == id)
	for item in [_delete, _read]:
		item.disabled = id.is_empty()
		item.modulate.a = 0.48 if item.disabled else 1.0


func _delete_slot() -> void:
	if not _confirming:
		_confirming = true
		_delete.caption.text = "确认删除？"
		return
	if not SAVE.delete_slot(selected_slot):
		_notice.text = "删除失败，请重试"
		return
	_retire()
	active = -1
	select(2)


func _launch(mode: String) -> void:
	if _launching:
		return
	if mode == "load_slot" and not SAVE.list_slots().has(selected_slot):
		_refresh_slots()
		if active == 2:
			_retire()
			active = -1
			select(2)
		_notice.text = "存档已失效，请重新选择"
		return
	_launching = true
	var startup := get_node("/root/DisplayStartup")
	startup.pending_launch_mode = mode
	startup.pending_slot_id = selected_slot
	startup.pending_difficulty = difficulty
	if get_tree().change_scene_to_file(ISLAND) != OK:
		startup.consume_launch()
		_notice.text = "海岛载入失败"
		_launching = false


func _input(event: InputEvent) -> void:
	if active < 0 or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _confirming:
		_choose_save(selected_slot)
	else:
		select(-1)
