extends Node3D

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const DEPTH_PREPASS := preload("res://shaders/render/hologram_test_depth_prepass.gdshader")
const BAYER_DITHER := preload("res://shaders/render/hologram_test_bayer_dither.gdshader")
const SUBVIEWPORT_CARD := preload("res://shaders/render/hologram_test_subviewport_card.gdshader")
const CRYSTAL_OPAQUE := preload("res://shaders/render/hologram_test_crystal_opaque.gdshader")

const MODEL_IDS := ["furina", "hutao", "fischl", "noelle"]
const MODEL_NAMES := ["Furina", "Hu Tao", "Fischl", "Noelle"]
const VRM_ROOT := "res://assets/characters/vrm_roster"
const HEADERS := ["A: DepthPrepass", "B: BayerDither", "C: SubViewport", "D: CrystalOpaque"]
const STATION_X := [-2.475, -0.825, 0.825, 2.475]
const COLOR_SHADERS := [DEPTH_PREPASS, BAYER_DITHER, CRYSTAL_OPAQUE, CRYSTAL_OPAQUE]
const SOLE_OFFSETS := [0.012, 0.0151, 0.0137, 0.012]
const PLINTH_TOP := 0.044
const CARD_CENTER := Vector3(0.0, 1.08, 0.0)
const CARD_HEIGHT := 2.44
const CARD_WIDTH := CARD_HEIGHT * 768.0 / 1024.0
const CAMERA_FOV := 38.0
const IDLE_STEP := 1.0 / 30.0

# Godot's built-in alpha prepass rejects low-opacity fragments. Seed identical
# surface depth in an invisible pass before the visibly translucent candidate.
const DEPTH_SEED_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, unshaded, shadows_disabled;
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform bool has_albedo_tex = false;
uniform vec4 albedo_uv_transform = vec4(1.0, 1.0, 0.0, 0.0);
void fragment() {
	vec2 uv = UV * albedo_uv_transform.xy + albedo_uv_transform.zw;
	if (has_albedo_tex && texture(albedo_texture, uv).a < 0.35) {
		discard;
	}
	ALPHA = 0.0;
}
"""
const HIDE_OUTLINE_CODE := """
shader_type spatial;
void fragment() {
	discard;
}
"""

var _camera: Camera3D
var _subcamera: Camera3D
var _subviewport: SubViewport
var _card: MeshInstance3D
var _backdrops: Node3D
var _stations: Array[Node3D] = []
var _actors: Array[MOTION] = []
var _model_label: Label
var _depth_seed := Shader.new()
var _hidden_outline := ShaderMaterial.new()
var _focus := Vector3(0.0, 1.05, 0.0)
var _yaw := 0.0
var _pitch := 0.08
var _distance := 6.0
var _pose_clock := 0.34
var _pose_accumulator := 0.0
var _model_id := ""
var _capture_directory := ""


func _ready() -> void:
	var initial_model := "furina"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--model="):
			initial_model = argument.trim_prefix("--model=").to_lower()
		elif argument.begins_with("--capture="):
			var path := argument.trim_prefix("--capture=")
			if path.is_empty():
				_stop_with_error("The capture directory is empty.")
				return
			_capture_directory = _absolute_path(path)
	if initial_model not in MODEL_IDS:
		_stop_with_error("Unknown VRM '%s'. Choose furina, hutao, fischl or noelle." % initial_model)
		return
	if not _capture_directory.is_empty() and DisplayServer.get_name() == "headless":
		_stop_with_error("PNG capture requires a rendering window.")
		return

	_depth_seed.code = DEPTH_SEED_CODE
	var hide_shader := Shader.new()
	hide_shader.code = HIDE_OUTLINE_CODE
	_hidden_outline.shader = hide_shader
	_add_daylight(self, false)
	_build_stage()
	_build_card()
	_build_hud()
	_camera = Camera3D.new()
	_camera.name = "ComparisonCamera"
	_camera.near = 0.04
	_camera.far = 50.0
	_camera.fov = CAMERA_FOV
	add_child(_camera)
	_camera.make_current()
	_reset_view()
	if not _load_model(initial_model):
		_stop_with_error("Could not prepare all four '%s' VRMs." % initial_model)
		return
	if not _capture_directory.is_empty():
		_capture_shots()


func _build_stage() -> void:
	_add_floor_grid()
	_backdrops = Node3D.new()
	_backdrops.name = "ContrastPanels"
	add_child(_backdrops)
	var dark := _flat_material(Color("#143e50"))
	var light := _flat_material(Color("#eef7f4"))
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("#b4dbdb")
	glass.roughness = 0.22
	var ring_material := _flat_material(Color("#55d9e7"))
	ring_material.emission_enabled = true
	ring_material.emission = Color("#37b7d0")
	ring_material.emission_energy_multiplier = 0.44

	for i in STATION_X.size():
		var x := float(STATION_X[i])
		_box(_backdrops, Vector3(0.70, 2.10, 0.045), Vector3(x - 0.36, 1.065, -1.02), dark)
		_box(_backdrops, Vector3(0.70, 2.10, 0.045), Vector3(x + 0.36, 1.065, -1.02), light)
		var base := CylinderMesh.new()
		base.top_radius = 0.52
		base.bottom_radius = 0.54
		base.height = PLINTH_TOP
		_mesh(self, base, Vector3(x, PLINTH_TOP * 0.5, 0.0), glass)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.43
		ring.outer_radius = 0.46
		var ring_node := _mesh(self, ring, Vector3(x, PLINTH_TOP + 0.007, 0.0), ring_material)
		ring_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var station := Node3D.new()
		station.name = "Station" + ["A", "B", "C", "D"][i]
		station.position = Vector3(x, PLINTH_TOP, 0.0)
		add_child(station)
		_stations.append(station)

		var label := Label3D.new()
		label.text = HEADERS[i]
		label.font_size = 46
		label.outline_size = 8
		label.pixel_size = 0.00355
		label.modulate = Color("#f4ffff")
		label.outline_modulate = Color("#123b50")
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(x, 2.18, 0.04)
		add_child(label)


func _add_floor_grid() -> void:
	var tile := BoxMesh.new()
	tile.size = Vector3(0.488, 0.017, 0.488)
	var surface := StandardMaterial3D.new()
	surface.vertex_color_use_as_albedo = true
	surface.roughness = 0.33
	tile.material = surface
	var floor_grid := MultiMesh.new()
	floor_grid.transform_format = MultiMesh.TRANSFORM_3D
	floor_grid.use_colors = true
	floor_grid.mesh = tile
	floor_grid.instance_count = 16 * 12
	for row in 12:
		for column in 16:
			var center := Vector3((column - 7.5) * 0.5, -0.0085, (row - 5.5) * 0.5)
			var index := row * 16 + column
			floor_grid.set_instance_transform(index, Transform3D(Basis.IDENTITY, center))
			var tint := Color("#f0faf8") if (row + column) % 2 == 0 else Color("#a9d9d8")
			floor_grid.set_instance_color(index, tint)
	var grid_node := MultiMeshInstance3D.new()
	grid_node.name = "SeaGlassGrid"
	grid_node.multimesh = floor_grid
	add_child(grid_node)
	_box(self, Vector3(8.0, 0.07, 6.0), Vector3(0.0, -0.053, 0.0), _flat_material(Color("#759c9e")))


func _add_daylight(parent: Node, transparent: bool) -> void:
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#cfeafd")
	environment.ambient_light_energy = 0.72
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	if transparent:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	else:
		var material := ProceduralSkyMaterial.new()
		material.sky_top_color = Color("#69b6e6")
		material.sky_horizon_color = Color("#deeff8")
		material.ground_horizon_color = Color("#d1e6e9")
		material.ground_bottom_color = Color("#769aa5")
		var sky := Sky.new()
		sky.sky_material = material
		environment.sky = sky
		environment.background_mode = Environment.BG_SKY

	var world := WorldEnvironment.new()
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -30.0, 0.0)
	sun.light_color = Color("#fff0d9")
	sun.light_energy = 0.82
	sun.shadow_enabled = false
	parent.add_child(sun)


func _build_card() -> void:
	_subviewport = SubViewport.new()
	_subviewport.name = "OpaqueVRMBuffer"
	_subviewport.size = Vector2i(768, 1024)
	_subviewport.transparent_bg = true
	_subviewport.own_world_3d = true
	_subviewport.msaa_3d = Viewport.MSAA_4X
	_subviewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_subviewport)
	_add_daylight(_subviewport, true)

	_subcamera = Camera3D.new()
	_subcamera.name = "SyncedCardCamera"
	_subcamera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_subcamera.size = CARD_HEIGHT
	_subcamera.near = 0.05
	_subcamera.far = 14.0
	_subviewport.add_child(_subcamera)
	_subcamera.make_current()

	var quad := QuadMesh.new()
	quad.size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	var card_material := ShaderMaterial.new()
	card_material.shader = SUBVIEWPORT_CARD
	card_material.set_shader_parameter("avatar_texture", _subviewport.get_texture())
	_card = _mesh(_stations[2], quad, CARD_CENTER, card_material)
	_card.name = "CameraFacingHologramCard"
	_card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _load_model(id: String) -> bool:
	if id == _model_id:
		return true
	var path := "%s/%s/%s.vrm" % [VRM_ROOT, id, id]
	var packed := load(path) as PackedScene
	if packed == null:
		_model_label.text = "Could not load " + id
		return false
	var index := MODEL_IDS.find(id)
	var replacement: Array[MOTION] = []
	for scheme in HEADERS.size():
		var avatar := MOTION.new()
		avatar.preview_model = packed
		avatar.motion_resource = IDLE.resource_path
		avatar.preview_pose_only = true
		avatar.horizontal_motion_enabled = false
		avatar.position.y = float(SOLE_OFFSETS[index])
		var parent: Node = _subviewport if scheme == 2 else _stations[scheme]
		parent.add_child(avatar)
		replacement.append(avatar)
		if not avatar.ready_for_review:
			for candidate in replacement:
				_detach_avatar_meshes(candidate)
				candidate.queue_free()
			_model_label.text = "Invalid humanoid rig: " + id
			return false
		_apply_hologram_materials(avatar, scheme)
		avatar.sample_time(_pose_clock)
	for avatar in _actors:
		_detach_avatar_meshes(avatar)
		avatar.queue_free()
	_actors = replacement
	_model_id = id
	_model_label.text = "VRM hologram comparison  |  " + MODEL_NAMES[index]
	return true


func _exit_tree() -> void:
	for avatar in _actors:
		if is_instance_valid(avatar):
			_detach_avatar_meshes(avatar)


func _detach_avatar_meshes(avatar: MOTION) -> void:
	avatar.hide()
	if is_instance_valid(avatar.character):
		for mesh: MeshInstance3D in avatar.character.find_children("*", "MeshInstance3D", true, false):
			mesh.mesh = null


func _apply_hologram_materials(avatar: MOTION, scheme: int) -> void:
	var converted := {}
	for mesh: MeshInstance3D in avatar.character.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		var source_materials: Array[Material] = []
		for surface in mesh.mesh.get_surface_count():
			source_materials.append(mesh.get_active_material(surface))
		if mesh.material_override != null:
			mesh.material_override = null
		if mesh.material_overlay != null:
			mesh.material_overlay = null
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in source_materials.size():
			var source := source_materials[surface]
			if not converted.has(source):
				converted[source] = _make_hologram_material(source, scheme)
			mesh.set_surface_override_material(surface, converted[source])


func _make_hologram_material(source: Material, scheme: int) -> ShaderMaterial:
	if _is_pure_outline(source):
		return _hidden_outline
	var properties := _read_albedo(source)
	var result := ShaderMaterial.new()
	result.shader = COLOR_SHADERS[scheme]
	_set_texture_parameters(result, properties)
	result.set_shader_parameter("albedo_color", properties.tint)
	if scheme == 1:
		result.set_shader_parameter("guide_center_world", _stations[scheme].global_position + Vector3.UP * 0.98)
	if scheme == 2:
		result.set_shader_parameter("cyan", Color("#85d9e9"))
		result.set_shader_parameter("sakura", Color("#c2dfe9"))
	if scheme != 0:
		return result
	var depth_only := ShaderMaterial.new()
	depth_only.shader = _depth_seed
	_set_texture_parameters(depth_only, properties)
	depth_only.render_priority = -90
	result.render_priority = -89
	depth_only.next_pass = result
	return depth_only


func _read_albedo(source: Material) -> Dictionary:
	var texture: Texture2D
	var tint := Color.WHITE
	var uv := Vector4(1.0, 1.0, 0.0, 0.0)
	if source is BaseMaterial3D:
		texture = source.albedo_texture
		tint = source.albedo_color
		uv = Vector4(source.uv1_scale.x, source.uv1_scale.y, source.uv1_offset.x, source.uv1_offset.y)
	elif source is ShaderMaterial:
		for key in [&"albedo_texture", &"_MainTex", &"main_tex"]:
			var sampled: Variant = source.get_shader_parameter(key)
			if sampled is Texture2D:
				texture = sampled
				break
		for key in [&"albedo_color", &"_Color", &"main_color"]:
			var factor: Variant = source.get_shader_parameter(key)
			if factor is Color:
				tint = factor
				break
			if factor is Vector4:
				tint = Color(factor.x, factor.y, factor.z, factor.w)
				break
		var transform: Variant = source.get_shader_parameter(&"_MainTex_ST")
		if transform is Vector4:
			uv = transform
	return {"texture": texture, "tint": tint, "uv": uv}


func _is_pure_outline(source: Material) -> bool:
	if source is ShaderMaterial and source.shader != null:
		return source.shader.resource_path.get_file().to_lower().contains("outline")
	return false


func _set_texture_parameters(material: ShaderMaterial, properties: Dictionary) -> void:
	material.set_shader_parameter("has_albedo_tex", properties.texture != null)
	if properties.texture != null:
		material.set_shader_parameter("albedo_texture", properties.texture)
	material.set_shader_parameter("albedo_uv_transform", properties.uv)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(20.0, 18.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#122c3be8")
	style.set_corner_radius_all(9)
	style.content_margin_left = 13
	style.content_margin_right = 13
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lines)
	_model_label = _hud_label(19, Color("#eeffff"))
	lines.add_child(_model_label)
	var controls := _hud_label(15, Color("#cde7ef"))
	controls.text = "1 Furina  2 Hu Tao  3 Fischl  4 Noelle\nLeft drag orbit  |  Right or middle drag pan  |  Wheel zoom  |  R reset"
	lines.add_child(controls)


func _hud_label(size: int, tint: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	return label


func _process(delta: float) -> void:
	if _camera == null:
		return
	_sync_card_camera()
	if _actors.is_empty() or not _capture_directory.is_empty():
		return
	_pose_clock = fmod(_pose_clock + delta, IDLE.length)
	_pose_accumulator += delta
	if _pose_accumulator >= IDLE_STEP:
		_pose_accumulator = fmod(_pose_accumulator, IDLE_STEP)
		for avatar in _actors:
			avatar.sample_time(_pose_clock)


func _unhandled_input(event: InputEvent) -> void:
	if _camera == null or not _capture_directory.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if key >= KEY_1 and key <= KEY_4:
			_load_model(MODEL_IDS[key - KEY_1])
		elif key == KEY_R:
			_reset_view()
	elif event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			var viewport_height := maxf(get_viewport().get_visible_rect().size.y, 1.0)
			var meters_per_pixel := 2.0 * _distance * tan(deg_to_rad(_camera.fov * 0.5)) / viewport_height
			_focus += (-_camera.global_basis.x * event.relative.x + _camera.global_basis.y * event.relative.y) * meters_per_pixel
			_update_camera()
		elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= event.relative.x * 0.008
			_pitch = clampf(_pitch + event.relative.y * 0.007, -0.34, 1.15)
			_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(1.15, _distance * 0.88)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(19.0, _distance * 1.14)
			_update_camera()


func _reset_view() -> void:
	_frame_shot(Vector3(0.0, 1.04, 0.0), 0.0, 0.08, 6.65, 2.72)


func _frame_shot(focus: Vector3, yaw: float, pitch: float, width: float, height: float) -> void:
	var size := get_viewport().get_visible_rect().size
	var aspect := size.x / maxf(size.y, 1.0)
	_focus = focus
	_yaw = yaw
	_pitch = pitch
	_distance = maxf(height, width / maxf(aspect, 0.1)) / (2.0 * tan(deg_to_rad(_camera.fov * 0.5)))
	_update_camera()


func _update_camera() -> void:
	var direction := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	_camera.global_position = _focus + direction * _distance
	_camera.look_at(_focus)
	_backdrops.visible = _camera.global_position.z > 0.6
	_sync_card_camera()


func _sync_card_camera() -> void:
	var toward_viewer := (_camera.global_position - _card.global_position).normalized()
	var camera_up := _camera.global_basis.y
	_card.look_at(_camera.global_position, camera_up, true)
	_subcamera.position = CARD_CENTER + toward_viewer * 5.0
	_subcamera.look_at(CARD_CENTER, camera_up)


func _capture_shots() -> void:
	var status := DirAccess.make_dir_recursive_absolute(_capture_directory)
	if status != OK:
		_stop_with_error("Could not create capture directory: %s (%s)" % [_capture_directory, error_string(status)])
		return
	for i in 12:
		await get_tree().process_frame
	var left_pair := (STATION_X[0] + STATION_X[1]) * 0.5
	var right_pair := (STATION_X[2] + STATION_X[3]) * 0.5
	var shots := [
		["01-wide.png", Vector3(0.0, 1.04, 0.0), 0.0, 0.08, 6.65, 2.72],
		["02-closeup-ab.png", Vector3(left_pair, 1.36, 0.0), 0.0, 0.035, 2.72, 1.53],
		["03-closeup-cd.png", Vector3(right_pair, 1.36, 0.0), 0.0, 0.035, 2.72, 1.53],
		["04-angle.png", Vector3(0.0, 1.05, 0.0), deg_to_rad(45.0), 0.19, 6.15, 2.80],
	]
	for shot in shots:
		_frame_shot(shot[1], shot[2], shot[3], shot[4], shot[5])
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var target := _capture_directory.path_join(shot[0])
		var frame := get_viewport().get_texture().get_image()
		if frame == null or frame.is_empty():
			_stop_with_error("Viewport returned an empty image for " + target)
			return
		status = frame.save_png(target)
		if status != OK:
			_stop_with_error("Could not save %s (%s)" % [target, error_string(status)])
			return
		print("Captured ", target, " ", frame.get_size())
	get_tree().quit(0)


func _absolute_path(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	if path.is_absolute_path():
		return path
	return ProjectSettings.globalize_path("res://").path_join(path)


func _flat_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


func _box(parent: Node, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return _mesh(parent, shape, position, material)


func _mesh(parent: Node, shape: Mesh, position: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.material_override = material
	node.position = position
	parent.add_child(node)
	return node


func _stop_with_error(message: String) -> void:
	push_error(message)
	get_tree().quit(1)