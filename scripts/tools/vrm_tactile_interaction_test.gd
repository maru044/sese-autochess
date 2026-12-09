extends Node3D
## Standalone tactile chest & crotch fondling test scene across all 59 VRM avatars.
## Left-drag directly on chest or crotch to trigger physical deformation + Koikatsu
## dodge/yield reaction clips + VRM 1.0 expressions. Right-drag to orbit, scroll to zoom.

const ROSTER_PATH := "res://assets/characters/vrm_roster/roster_manifest.json"
const SHARED_ACTOR := preload("res://scripts/characters/shared_humanoid_motion.gd")
const TACTILE := preload("res://scripts/characters/tactile_interaction_component.gd")
const LUMINE_POSER := preload("res://scripts/characters/lumine_tactile_poser.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const DEFAULT_IDLE := "res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres"
const LUMINE_VRM := "res://assets/characters/vrm_roster/lumine/lumine.vrm"

var _models: Array[Dictionary] = []
var _current_index := 0
var _loading := false

var _actor: Node3D = null
var _lumine_actor: Node3D = null
var _lumine_poser: LUMINE_POSER = null
var _tactile: TACTILE = null
var _camera: Camera3D = null

# Orbit camera state (3/4 front-side view showing both Lumine and the target girl cleanly)
var _cam_target := Vector3(0.06, 0.98, 0.24)
var _cam_dist := 1.65
var _cam_yaw := -0.62
var _cam_pitch := -0.06
var _orbiting := false
var _panning := false

# UI controls
var _model_select: OptionButton = null
var _status_label: Label = null
var _arousal_bar: ProgressBar = null
var _guides_btn: CheckButton = null
var _lumine_btn: CheckButton = null


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_studio()
	_load_roster()
	_build_ui()
	await _spawn_lumine()
	if not _models.is_empty():
		await _select_model(0)


func _spawn_lumine() -> void:
	if not ResourceLoader.exists(LUMINE_VRM):
		return
	var lum := SHARED_ACTOR.new()
	lum.name = "LumineGropingActor"
	lum.model_resource = LUMINE_VRM
	lum.motion_resource = DEFAULT_IDLE
	lum.auto_play = true
	lum.environment_collision_enabled = false
	lum.position = Vector3(0.0, 0.0, 0.48)
	lum.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	add_child(lum)
	if not lum.ready_for_review:
		await lum.initialized
	MTOON.apply(lum.character, "lumine", true)
	_lumine_actor = lum
	_lumine_poser = LUMINE_POSER.new()
	_lumine_poser.name = "LumineTactilePoser"
	_lumine_poser.attach_to(_lumine_actor)


func _build_studio() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.84, 0.90, 0.94, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.92, 0.96, 1.0, 1.0)
	env.ambient_light_energy = 0.55
	env_node.environment = env
	add_child(env_node)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-28, -24, 0)
	key.light_color = Color(1.0, 0.96, 0.93)
	key.light_energy = 1.15
	key.shadow_enabled = true
	add_child(key)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12, 46, 0)
	fill.light_color = Color(0.78, 0.90, 1.0)
	fill.light_energy = 0.42
	add_child(fill)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(6.0, 6.0)
	floor_mesh.mesh = plane
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.78, 0.86, 0.90)
	fmat.roughness = 0.85
	floor_mesh.material_override = fmat
	add_child(floor_mesh)

	_camera = Camera3D.new()
	_camera.fov = 38.0
	_camera.current = true
	add_child(_camera)
	_update_camera()


func _load_roster() -> void:
	_models.clear()
	if not FileAccess.file_exists(ROSTER_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROSTER_PATH))
	if not (parsed is Dictionary):
		return
	for row: Dictionary in parsed.get("characters", []):
		if ResourceLoader.exists(row.vrm_path):
			_models.append({
				"id": row.char_id,
				"label": row.display_name,
				"vrm_path": row.vrm_path,
			})


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# Top bar
	var top := PanelContainer.new()
	top.anchor_left = 0.5
	top.anchor_right = 0.5
	top.offset_left = -380.0
	top.offset_top = 14.0
	top.offset_right = 380.0
	top.offset_bottom = 62.0
	layer.add_child(top)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	top.add_child(hbox)

	var prev_btn := Button.new()
	prev_btn.text = "< [Q]"
	prev_btn.pressed.connect(func(): _switch_relative(-1))
	hbox.add_child(prev_btn)

	_model_select = OptionButton.new()
	_model_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in _models.size():
		_model_select.add_item("[%d/%d] %s (%s)" % [i + 1, _models.size(), _models[i].label, _models[i].id], i)
	_model_select.item_selected.connect(func(idx: int): _select_model(idx))
	hbox.add_child(_model_select)

	var next_btn := Button.new()
	next_btn.text = "[E] >"
	next_btn.pressed.connect(func(): _switch_relative(1))
	hbox.add_child(next_btn)

	_guides_btn = CheckButton.new()
	_guides_btn.text = "命中区 [H]"
	_guides_btn.toggled.connect(func(on: bool):
		if _tactile != null:
			_tactile.set_guides_visible(on)
	)
	hbox.add_child(_guides_btn)

	_lumine_btn = CheckButton.new()
	_lumine_btn.text = "荧 [L]"
	_lumine_btn.button_pressed = true
	_lumine_btn.toggled.connect(func(on: bool):
		if is_instance_valid(_lumine_actor):
			_lumine_actor.visible = on
	)
	hbox.add_child(_lumine_btn)

	# Bottom info panel
	var bot := PanelContainer.new()
	bot.anchor_left = 0.5
	bot.anchor_right = 0.5
	bot.anchor_top = 1.0
	bot.anchor_bottom = 1.0
	bot.offset_left = -390.0
	bot.offset_top = -110.0
	bot.offset_right = 390.0
	bot.offset_bottom = -16.0
	bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bot)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot.add_child(vbox)

	var hint := Label.new()
	hint.text = "左键按住揉胸 / 揉胯下 · 右键旋转镜头 · 中键平移 · 滚轮缩放 · [Q/E] 换人 · [H] 命中区 · [Space] 重置"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(hint)

	_status_label = Label.new()
	_status_label.text = "正在加载角色"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_status_label)

	_arousal_bar = ProgressBar.new()
	_arousal_bar.min_value = 0.0
	_arousal_bar.max_value = 100.0
	_arousal_bar.custom_minimum_size = Vector2(0, 18)
	_arousal_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_arousal_bar)


func _switch_relative(step: int) -> void:
	if _models.is_empty() or _loading:
		return
	var next_idx := (_current_index + step + _models.size()) % _models.size()
	_select_model(next_idx)


func _select_model(index: int) -> void:
	if _loading or index < 0 or index >= _models.size():
		return
	_loading = true
	_current_index = index
	if _model_select != null and _model_select.selected != index:
		_model_select.select(index)

	if is_instance_valid(_tactile):
		_tactile.cleanup()
		_tactile.queue_free()
		_tactile = null
	if is_instance_valid(_actor):
		_actor.queue_free()
		_actor = null

	var row: Dictionary = _models[index]
	var inst := SHARED_ACTOR.new()
	inst.name = "TactileTestActor"
	inst.model_resource = row.vrm_path
	inst.motion_resource = DEFAULT_IDLE
	inst.auto_play = true
	inst.environment_collision_enabled = false
	add_child(inst)
	if not inst.ready_for_review:
		await inst.initialized
	MTOON.apply(inst.character, row.id, true)
	_actor = inst

	_tactile = TACTILE.new()
	_tactile.name = "TactileInteraction"
	_tactile.return_idle_clip = DEFAULT_IDLE
	_tactile.guides_visible = _guides_btn != null and _guides_btn.button_pressed
	add_child(_tactile)
	_tactile.setup(_actor, _actor.skeleton)
	_loading = false


func _process(_delta: float) -> void:
	if _tactile == null or _status_label == null:
		return
	if _lumine_poser != null and is_instance_valid(_lumine_actor):
		_lumine_poser.set_contact(_tactile.get_active_contact_point() if _lumine_actor.visible else {"active": false})
	var st := _tactile.get_status_summary()
	var zone_zh := "无"
	match st.zone:
		"chest_l": zone_zh = "左胸"
		"chest_r": zone_zh = "右胸"
		"crotch": zone_zh = "胯下"
	_status_label.text = "骨骼: %s  |  区域: %s  |  状态: %s  |  动作: %s" % [st.scheme, zone_zh, st.stage, st.clip if not st.clip.is_empty() else "待机"]
	_arousal_bar.value = st.arousal * 100.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q:
				_switch_relative(-1)
			KEY_E:
				_switch_relative(1)
			KEY_H:
				if _guides_btn != null:
					_guides_btn.button_pressed = not _guides_btn.button_pressed
			KEY_L:
				if _lumine_btn != null:
					_lumine_btn.button_pressed = not _lumine_btn.button_pressed
			KEY_R:
				_cam_target = Vector3(0.06, 0.98, 0.24)
				_cam_dist = 1.65
				_cam_yaw = -0.62
				_cam_pitch = -0.06
				_update_camera()
			KEY_SPACE:
				if _tactile != null:
					_tactile.reset_arousal()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = event.pressed
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_dist = clampf(_cam_dist * 0.90, 0.45, 3.6)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_dist = clampf(_cam_dist * 1.11, 0.45, 3.6)
			_update_camera()
	elif event is InputEventMouseMotion:
		if _orbiting:
			_cam_yaw -= event.relative.x * 0.0065
			_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.0065, -0.75, 0.65)
			_update_camera()
		elif _panning:
			var right := _camera.global_basis.x
			var up := _camera.global_basis.y
			_cam_target -= right * (event.relative.x * 0.0018 * _cam_dist)
			_cam_target += up * (event.relative.y * 0.0018 * _cam_dist)
			_cam_target.y = clampf(_cam_target.y, 0.25, 1.75)
			_update_camera()


func _update_camera() -> void:
	if _camera == null:
		return
	var offset := Vector3(
		sin(_cam_yaw) * cos(_cam_pitch),
		-sin(_cam_pitch),
		cos(_cam_yaw) * cos(_cam_pitch)
	) * _cam_dist
	_camera.position = _cam_target + offset
	_camera.look_at(_cam_target, Vector3.UP)
