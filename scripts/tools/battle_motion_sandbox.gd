extends Node3D

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const ROSTER_FILE := "res://assets/characters/vrm_roster/roster_manifest.json"
const CLIP_FILE := "res://assets/animations/koikatsu_battle/manifest.json"
const INK := Color("#e8f4f5")
const MUTED := Color("#a0b9bf")
const PANEL := Color("#152a30")
const ACCENT := Color("#8ed8c3")
const SPEEDS := [0.25, 0.5, 1.0, 1.5, 2.0]

@onready var _camera: Camera3D = $Camera
@onready var _actors: Node3D = $Actors

var _roster: Array = []
var _clips: Array = []
var _visible_clips: Array[int] = []
var _actor: MOTION
var _requested_character := -1
var _loading_character := -1
var _active_character := -1
var _clip_index := -1
var _time := 0.0
var _speed := 1.0
var _playing := false
var _dragging_timeline := false
var _yaw := 0.22
var _pitch := 0.16
var _distance := 4.4
var _target := Vector3(0, 0.92, 0)
var _rest_target_y := 0.92
var _drag_button := 0

var _ui: Control
var _characters: ItemList
var _motions: ItemList
var _category: OptionButton
var _character_search: LineEdit
var _motion_search: LineEdit
var _stage_title: Label
var _stage_motion: Label
var _status: Label
var _time_readout: Label
var _timeline: HSlider
var _play: Button
var _loop: CheckButton
var _in_place: CheckButton


func _ready() -> void:
	_roster = _read_catalog(ROSTER_FILE, "characters")
	_clips = _read_catalog(CLIP_FILE, "clips")
	_build_grid()
	_build_interface()
	_reset_camera()
	if _roster.is_empty() or _clips.is_empty():
		_status.text = "缺少角色名册或动作清单。"
		return
	var first_clip := _find_id(_clips, "id", "idle")
	select_motion(first_clip if first_clip >= 0 else 0)
	var first_actor := _find_id(_roster, "char_id", "lumine")
	select_character(first_actor if first_actor >= 0 else 0)


func _read_catalog(path: String, field: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var content = JSON.parse_string(FileAccess.get_file_as_string(path))
	if content is Dictionary and content.get(field) is Array:
		return content[field]
	push_error("Invalid sandbox catalog: " + path)
	return []


func _find_id(entries: Array, field: String, id: String) -> int:
	for index in entries.size():
		if entries[index].get(field) == id:
			return index
	return -1


func _process(delta: float) -> void:
	if _loading_character >= 0:
		_poll_character()
	if not _playing or _dragging_timeline or _actor == null or not _actor.ready_for_review:
		return
	var next := _time + delta * _speed
	if next >= _actor.duration:
		if _loop.button_pressed and _actor.duration > 0:
			var seamless: bool = _clip_index >= 0 and bool(_clips[_clip_index].get("loop_recommended", false))
			_seek(fposmod(next, _actor.duration), not seamless)
			return
		_set_playing(false)
	_seek(next)


func select_character(index: int) -> void:
	if index < 0 or index >= _roster.size():
		return
	_requested_character = index
	_select_metadata(_characters, index)
	if _loading_character < 0:
		_begin_character_load()


func _begin_character_load() -> void:
	if _requested_character == _active_character or _clip_index < 0:
		return
	_loading_character = _requested_character
	var entry: Dictionary = _roster[_loading_character]
	_status.text = "正在载入 %s~" % entry.display_name
	_status.show()
	var error := ResourceLoader.load_threaded_request(entry.vrm_path, "PackedScene", false, ResourceLoader.CACHE_MODE_IGNORE)
	if error != OK:
		_status.text = "角色载入失败 · %s" % entry.display_name
		_loading_character = -1


func _poll_character() -> void:
	var index := _loading_character
	var entry: Dictionary = _roster[index]
	var status := ResourceLoader.load_threaded_get_status(entry.vrm_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_loading_character = -1
	var model: PackedScene
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		model = ResourceLoader.load_threaded_get(entry.vrm_path) as PackedScene
	if index != _requested_character:
		_begin_character_load()
		return
	if model == null:
		_status.text = "角色载入失败 · %s" % entry.display_name
		return

	if _actor != null:
		_actor.free()
	_actor = MOTION.new()
	_actor.visible = false
	_actor.model_resource = entry.vrm_path
	_actor.preview_model = model
	_actor.motion_resource = _clips[_clip_index].tres_path
	_actor.horizontal_motion_enabled = not _in_place.button_pressed
	_actor.environment_collision_enabled = false
	_actor.initialized.connect(_character_initialized.bind(_actor, index), CONNECT_ONE_SHOT)
	_active_character = index
	_play.disabled = true
	_actors.add_child(_actor)


func _character_initialized(actor: MOTION, index: int) -> void:
	if _actor != actor:
		return
	var entry: Dictionary = _roster[index]
	MTOON.apply(actor.character, entry.char_id, true)
	_stage_title.text = entry.display_name
	_rest_target_y = clampf(actor.target_height * 0.89, 0.68, 1.12)
	_reset_camera()
	if actor.motion_resource != _clips[_clip_index].tres_path:
		actor.set_motion(_clips[_clip_index].tres_path, false)
	actor.horizontal_motion_enabled = not _in_place.button_pressed
	_timeline.max_value = actor.duration
	_seek(_time, true)
	await get_tree().process_frame
	if _actor != actor or not is_instance_valid(actor):
		return
	actor.visible = true
	_play.disabled = false
	if _loading_character < 0:
		_status.hide()


func select_motion(index: int) -> void:
	if index < 0 or index >= _clips.size():
		return
	var entry: Dictionary = _clips[index]
	var already_reset := false
	if _actor != null and _actor.ready_for_review:
		if not _actor.set_motion(entry.tres_path, true):
			_status.text = "动作载入失败 · %s" % entry.display_name
			_status.show()
			return
		already_reset = true
	_clip_index = index
	_time = 0.0
	_stage_motion.text = "%s  /  %s" % [entry.category_cn, entry.display_name]
	_stage_motion.tooltip_text = entry.clip_name
	_timeline.max_value = entry.duration
	_loop.set_pressed_no_signal(entry.loop_recommended)
	_select_metadata(_motions, index)
	if already_reset:
		_timeline.set_value_no_signal(0.0)
		var fps: float = entry.fps
		_time_readout.text = "%.2f / %.2f s   ·   第 %d 帧" % [0.0, _timeline.max_value, 0]
	else:
		_seek(0, true)
	_set_playing(true)


func _seek(value: float, reset_physics := false) -> void:
	_time = clampf(value, 0.0, _timeline.max_value)
	if _actor != null and _actor.ready_for_review:
		if reset_physics:
			_actor.seek(_time)
		else:
			_actor.sample_time(_time)
	_timeline.set_value_no_signal(_time)
	if _clip_index >= 0:
		var fps: float = _clips[_clip_index].fps
		_time_readout.text = "%.2f / %.2f s   ·   第 %d 帧" % [_time, _timeline.max_value, roundi(_time * fps)]


func _set_playing(value: bool) -> void:
	_playing = value
	_play.text = "暂停" if value else "播放"


func _toggle_play() -> void:
	if _clip_index < 0:
		return
	if not _playing and _time >= _timeline.max_value:
		_seek(0, true)
	_set_playing(not _playing)


func _restart() -> void:
	_seek(0, true)
	_set_playing(true)


func _cycle_motion(step: int) -> void:
	if _visible_clips.is_empty():
		return
	var current := _visible_clips.find(_clip_index)
	var target := posmod(current + step, _visible_clips.size()) if current >= 0 else (0 if step > 0 else _visible_clips.size() - 1)
	select_motion(_visible_clips[target])
	_motions.ensure_current_is_visible()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed and event.button_index == _drag_button:
		_drag_button = 0
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	match event.keycode:
		KEY_SPACE: _toggle_play()
		KEY_R: _restart()
		KEY_Q: _cycle_motion(-1)
		KEY_E: _cycle_motion(1)
		KEY_F: _reset_camera()
		_: return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_drag_button = event.button_index
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = clampf(_distance * 0.90, 1.15, 22.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = clampf(_distance / 0.90, 1.15, 22.0)
		else:
			return
	elif event is InputEventMouseMotion and _drag_button != 0:
		if _drag_button == MOUSE_BUTTON_RIGHT:
			_yaw -= event.relative.x * 0.007
			_pitch = clampf(_pitch + event.relative.y * 0.006, -0.08, 1.52)
		else:
			_target += (-_camera.global_basis.x * event.relative.x + _camera.global_basis.y * event.relative.y) * _distance * 0.0014
	else:
		return
	_update_camera()
	get_viewport().set_input_as_handled()


func _reset_camera() -> void:
	_yaw = 0.22
	_pitch = 0.16
	_distance = maxf(4.65, _rest_target_y * 5.3)
	_target = Vector3(0, _rest_target_y, 0)
	_update_camera()


func _update_camera() -> void:
	var offset := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	_camera.position = _target + offset * _distance
	_camera.look_at(_target)


func _build_grid() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for i in range(-15, 16):
		var color := Color("#7f9aa1") if i == 0 else Color("#a8bec2")
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(Vector3(i, 0, -15))
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(Vector3(i, 0, 15))
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(Vector3(-15, 0, i))
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(Vector3(15, 0, i))
	mesh.surface_end()
	$Grid.mesh = mesh


func _skin(color: Color, radius := 10, margin := 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin
	style.content_margin_bottom = margin
	return style


func _label(value: String, size := 16, color := INK) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _panel(anchors: Vector4, offsets: Vector4) -> VBoxContainer:
	var panel := PanelContainer.new()
	_ui.add_child(panel)
	panel.anchor_left = anchors.x
	panel.anchor_top = anchors.y
	panel.anchor_right = anchors.z
	panel.anchor_bottom = anchors.w
	panel.offset_left = offsets.x
	panel.offset_top = offsets.y
	panel.offset_right = offsets.z
	panel.offset_bottom = offsets.w
	panel.add_theme_stylebox_override("panel", _skin(PANEL, 12, 17))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	return column


func _search(parent: Control, placeholder: String, refresh: Callable) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.text_changed.connect(func(_value: String) -> void: refresh.call())
	parent.add_child(field)
	return field


func _item_list(parent: Control) -> ItemList:
	var items := ItemList.new()
	items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	items.add_theme_constant_override("v_separation", 12)
	parent.add_child(items)
	return items


func _build_interface() -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	_ui = Control.new()
	_ui.name = "ReviewControls"
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var theme := Theme.new()
	theme.default_font_size = 16
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC", "Noto Sans"])
	theme.default_font = font
	for type in [&"Label", &"Button", &"OptionButton", &"CheckButton", &"LineEdit", &"ItemList"]:
		theme.set_color("font_color", type, INK)
	theme.set_color("font_selected_color", &"ItemList", ACCENT)
	theme.set_color("font_placeholder_color", &"LineEdit", MUTED)
	theme.set_stylebox("panel", &"ItemList", _skin(Color("#101f25"), 6, 10))
	theme.set_stylebox("selected", &"ItemList", _skin(Color("#315350"), 5, 5))
	theme.set_stylebox("selected_focus", &"ItemList", _skin(Color("#3c665d"), 5, 5))
	theme.set_stylebox("normal", &"LineEdit", _skin(Color("#101f25"), 6, 9))
	for type in [&"Button", &"OptionButton"]:
		theme.set_stylebox("normal", type, _skin(Color("#29474e"), 6, 9))
		theme.set_stylebox("hover", type, _skin(Color("#365b61"), 6, 9))
		theme.set_stylebox("pressed", type, _skin(Color("#3c665d"), 6, 9))
	_ui.theme = theme

	var title := _panel(Vector4(0, 0, 1, 0), Vector4(18, 15, -18, 87))
	var heading := HBoxContainer.new()
	title.add_child(heading)
	heading.add_child(_label("战斗动作测试", 24, ACCENT))
	var hint := _label("地面网格 1 m   ·   右键环绕   ·   中键平移   ·   滚轮缩放   ·   F 重置", 15, MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_child(hint)

	var left := _panel(Vector4(0, 0, 0, 1), Vector4(18, 101, 280, -16))
	left.add_child(_label("角色  ·  %d" % _roster.size(), 21))
	_character_search = _search(left, "搜索中文名或 ID", _refresh_characters)
	_characters = _item_list(left)
	_characters.item_selected.connect(func(index: int) -> void: select_character(_characters.get_item_metadata(index)))

	var right := _panel(Vector4(1, 0, 1, 1), Vector4(-362, 101, -18, -16))
	right.add_child(_label("动作  ·  %d" % _clips.size(), 21))
	_category = OptionButton.new()
	right.add_child(_category)
	_category.add_item("全部分类")
	_category.set_item_metadata(0, "")
	var categories := {}
	for entry: Dictionary in _clips:
		if not categories.has(entry.category):
			var index := _category.item_count
			categories[entry.category] = index
			_category.add_item(entry.category_cn)
			_category.set_item_metadata(index, entry.category)
	_category.select(0)
	_category.item_selected.connect(func(_index: int) -> void: _refresh_motions())
	_motion_search = _search(right, "搜索动作、武器或 Clip", _refresh_motions)
	_motions = _item_list(right)
	_motions.item_selected.connect(func(index: int) -> void: select_motion(_motions.get_item_metadata(index)))
	right.add_child(_label("Q  上一个     E  下一个", 14, MUTED))

	var info := _panel(Vector4(0, 0, 0, 0), Vector4(296, 101, 610, 192))
	_stage_title = _label("角色预览", 23)
	info.add_child(_stage_title)
	_stage_motion = _label("选择动作", 15, MUTED)
	_stage_motion.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(_stage_motion)
	_status = _label("", 14, ACCENT)
	info.add_child(_status)

	var playback := _panel(Vector4(0, 1, 1, 1), Vector4(296, -132, -378, -16))
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 12)
	playback.add_child(controls)
	_play = Button.new()
	_play.text = "播放"
	_play.disabled = true
	_play.tooltip_text = "空格"
	_play.pressed.connect(_toggle_play)
	controls.add_child(_play)
	var restart := Button.new()
	restart.text = "重播"
	restart.tooltip_text = "R"
	restart.pressed.connect(_restart)
	controls.add_child(restart)
	var speed := OptionButton.new()
	for value in SPEEDS:
		speed.add_item(str(value) + "x")
	speed.select(2)
	speed.item_selected.connect(func(index: int) -> void: _speed = SPEEDS[index])
	controls.add_child(speed)
	_loop = CheckButton.new()
	_loop.text = "循环"
	controls.add_child(_loop)
	_in_place = CheckButton.new()
	_in_place.text = "原地"
	_in_place.tooltip_text = "归零水平根位移，保留跳跃和下蹲的高度"
	_in_place.toggled.connect(_change_in_place)
	controls.add_child(_in_place)
	_time_readout = _label("0.00 / 0.00 s", 15, MUTED)
	_time_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_time_readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	controls.add_child(_time_readout)
	_timeline = HSlider.new()
	_timeline.step = 0.001
	_timeline.custom_minimum_size.y = 23
	_timeline.value_changed.connect(func(value: float) -> void: _seek(value, true))
	_timeline.drag_started.connect(func() -> void: _dragging_timeline = true)
	_timeline.drag_ended.connect(func(_changed: bool) -> void: _dragging_timeline = false)
	playback.add_child(_timeline)
	_refresh_characters()
	_refresh_motions()


func _change_in_place(enabled: bool) -> void:
	if _actor != null:
		_actor.horizontal_motion_enabled = not enabled
	_seek(_time, true)


func _refresh_characters() -> void:
	var query := _character_search.text.strip_edges().to_lower()
	_characters.clear()
	for index in _roster.size():
		var entry: Dictionary = _roster[index]
		if _matches(query, [entry.display_name, entry.char_id]):
			var item := _characters.add_item(entry.display_name)
			_characters.set_item_metadata(item, index)
			_characters.set_item_tooltip(item, entry.char_id)
	_select_metadata(_characters, _requested_character)


func _refresh_motions() -> void:
	var query := _motion_search.text.strip_edges().to_lower()
	var group: String = _category.get_selected_metadata()
	_visible_clips.clear()
	_motions.clear()
	for index in _clips.size():
		var entry: Dictionary = _clips[index]
		if (group.is_empty() or entry.category == group) and _matches(query, [entry.category, entry.category_cn, entry.display_name, entry.clip_name]):
			var title: String = entry.display_name
			if group.is_empty():
				title = "%s  ·  %s" % [entry.category_cn, title]
			var item := _motions.add_item(title)
			_motions.set_item_metadata(item, index)
			_motions.set_item_tooltip(item, "%s   %.2f s" % [entry.clip_name, entry.duration])
			_visible_clips.append(index)
	_select_metadata(_motions, _clip_index)


func _matches(query: String, words: Array) -> bool:
	return query.is_empty() or " ".join(words).to_lower().contains(query)


func _select_metadata(list: ItemList, id: int) -> void:
	for item in list.item_count:
		if list.get_item_metadata(item) == id:
			list.select(item)
			list.ensure_current_is_visible()
			return
