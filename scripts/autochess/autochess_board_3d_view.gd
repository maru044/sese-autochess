extends Node3D

signal projection_visibility_changed

@export var headless_logic_only := false

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const PLAN_SHADER := preload("res://shaders/render/autochess_plan_crystal.gdshader")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const CACHE_LIMIT := 16
const IDLE_STEP := 1.0 / 30.0
const NO_CELL := Vector2i(-1, -1)


class Piece:
	var instance_id := 0
	var char_id := ""
	var anchor: Node3D
	var avatar: MOTION
	var label: Label3D


var _shop: SHOP
var _courtyard: COURTYARD
var _day_phase: DAY_PHASE
var _arrived_cells: Dictionary = {}
var _ring_mesh: TorusMesh
var _hidden_outline: ShaderMaterial
var _pieces: Array[Piece] = []
var _active: Dictionary = {}
var _wanted: Dictionary = {}
var _failed_assets: Dictionary = {}
var _loading_id := 0
var _loading_path := ""
var _selected := NO_CELL
var _deploy_mode := false
var _idle_elapsed := 0.0
var _idle_clock := 0.0


func bind(shop: SHOP, courtyard: COURTYARD, day_phase: DAY_PHASE = null) -> void:
	_shop = shop
	_courtyard = courtyard
	_day_phase = day_phase
	_shop.board_changed.connect(_sync_board)
	if _day_phase != null:
		_day_phase.phase_changed.connect(_on_phase_changed)
	_sync_board()


func set_unit_arrived_on_board(instance_id: int, arrived: bool) -> void:
	if arrived:
		if _day_phase == null or not _day_phase.is_board_live_phase() or not _wanted.has(instance_id):
			return
		var cell := _cell_of(_wanted[instance_id])
		if _arrived_cells.get(instance_id) == cell:
			return
		_arrived_cells[instance_id] = cell
	elif not _arrived_cells.erase(instance_id):
		return
	_update_piece_visibility(instance_id)
	projection_visibility_changed.emit()


func clear_arrived_units() -> void:
	if _arrived_cells.is_empty():
		return
	_arrived_cells.clear()
	for id in _active:
		_update_piece_visibility(id)
	projection_visibility_changed.emit()


func is_plan_visible_for(instance_id: int) -> bool:
	if not _wanted.has(instance_id):
		return false
	if _day_phase == null or _day_phase.is_plan_projection_phase():
		return true
	return _arrived_cells.get(instance_id) != _cell_of(_wanted[instance_id])


func _cell_of(unit: Dictionary) -> Vector2i:
	return Vector2i(unit.x, unit.y)


func _on_phase_changed(_old_phase: int, _new_phase: int, _day_index: int) -> void:
	if _day_phase.is_plan_projection_phase():
		clear_arrived_units()


func set_inspection(cell: Vector2i, deploy_mode: bool) -> void:
	if cell == _selected and deploy_mode == _deploy_mode:
		return
	_selected = cell
	_deploy_mode = deploy_mode
	_update_highlights()


func _sync_board() -> void:
	_wanted.clear()
	for unit in _shop.board:
		_wanted[int(unit.instance_id)] = unit
	for id in _arrived_cells.keys():
		if not _wanted.has(id) or _arrived_cells[id] != _cell_of(_wanted[id]):
			_arrived_cells.erase(id)
	for id in _active.keys():
		if not _wanted.has(id):
			var released: Piece = _active[id]
			released.instance_id = 0
			released.anchor.hide()
			_touch(released)
			_active.erase(id)
	for id in _wanted:
		if _active.has(id):
			_place(_active[id], _wanted[id])
			_update_piece_visibility(id)
	_update_highlights()


func _update_piece_visibility(id: int) -> void:
	var piece: Piece = _active.get(id)
	if piece != null:
		piece.anchor.visible = is_plan_visible_for(id)


func _update_highlights() -> void:
	var occupied: Array[Vector2i] = []
	for unit in _shop.board:
		occupied.append(Vector2i(unit.x, unit.y))
	var ranges := _shop.get_board_range_cells(_selected.x, _selected.y)
	_courtyard.set_board_highlights(occupied, _selected, ranges, _deploy_mode)


func _process(delta: float) -> void:
	if _shop == null or headless_logic_only:
		return
	_poll_load()
	_idle_clock = fmod(_idle_clock + delta, IDLE.length)
	_idle_elapsed += delta
	if _idle_elapsed < IDLE_STEP:
		return
	_idle_elapsed = fmod(_idle_elapsed, IDLE_STEP)
	for id in _active:
		var piece: Piece = _active[id]
		if piece.anchor.visible:
			piece.avatar.sample_time(fmod(_idle_clock + float(id) * 0.19, IDLE.length))


func _poll_load() -> void:
	if not _loading_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_loading_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var model: PackedScene
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			model = ResourceLoader.load_threaded_get(_loading_path) as PackedScene
		var id := _loading_id
		_loading_path = ""
		_loading_id = 0
		if is_plan_visible_for(id):
			var row: Dictionary = _wanted[id]
			var char_id := String(row.char_id)
			var piece := _create_piece(char_id, model)
			if piece == null:
				_failed_assets[char_id] = true
				push_error("Could not prepare board piece " + char_id)
			else:
				_activate(piece, row)
		return
	for id in _wanted:
		if _active.has(id) or not is_plan_visible_for(id):
			continue
		var row: Dictionary = _wanted[id]
		var char_id := String(row.char_id)
		if _failed_assets.has(char_id):
			continue
		var piece := _find_cached(char_id)
		if piece != null:
			_activate(piece, row)
			return
		var path: String = _shop.get_unit_config(char_id).vrm_path
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			_failed_assets[char_id] = true
			push_error("Could not request board piece " + char_id)
			return
		_loading_id = id
		_loading_path = path
		return


func _activate(piece: Piece, row: Dictionary) -> void:
	piece.instance_id = int(row.instance_id)
	_active[piece.instance_id] = piece
	_touch(piece)
	_place(piece, row)
	_update_piece_visibility(piece.instance_id)


func _place(piece: Piece, row: Dictionary) -> void:
	piece.anchor.global_position = _courtyard.grid_to_world(row.x, row.y)
	piece.anchor.look_at(_courtyard.grid_to_world(row.x, SHOP.BOARD_SIZE - 1), Vector3.UP, true)
	piece.label.text = "★".repeat(int(row.star))


func _touch(piece: Piece) -> void:
	_pieces.erase(piece)
	_pieces.append(piece)


func _find_cached(char_id: String) -> Piece:
	for index in range(_pieces.size() - 1, -1, -1):
		var piece := _pieces[index]
		if piece.instance_id == 0 and piece.char_id == char_id:
			return piece
	return null


func _create_piece(char_id: String, model: PackedScene) -> Piece:
	if model == null:
		return null
	if _pieces.size() >= CACHE_LIMIT:
		var victim: Piece
		for piece in _pieces:
			if piece.instance_id == 0:
				victim = piece
				break
		if victim == null:
			return null
		_pieces.erase(victim)
		_dispose_anchor(victim.anchor)

	var anchor := Node3D.new()
	anchor.name = "BoardPiece_" + char_id
	anchor.hide()
	add_child(anchor, true)
	var avatar := MOTION.new()
	avatar.preview_model = model
	avatar.motion_resource = IDLE.resource_path
	avatar.preview_pose_only = true
	avatar.horizontal_motion_enabled = false
	anchor.add_child(avatar)
	if not avatar.ready_for_review:
		_dispose_anchor(anchor)
		return null
	avatar.position.y = float(_shop.get_unit_config(char_id).sole_offset)
	_apply_crystal(avatar.character)
	_add_plan_ring(anchor)

	var label := Label3D.new()
	label.name = "StarRank"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 54
	label.outline_size = 10
	label.pixel_size = 0.006
	label.modulate = Color("#ffe59b")
	label.outline_modulate = Color("#21323e")
	label.position = Vector3(0.0, 0.27, 0.52)
	anchor.add_child(label)
	var piece := Piece.new()
	piece.char_id = char_id
	piece.anchor = anchor
	piece.avatar = avatar
	piece.label = label
	_pieces.append(piece)
	return piece

func _dispose_anchor(anchor: Node3D) -> void:
	anchor.hide()
	for mesh: MeshInstance3D in anchor.find_children("*", "MeshInstance3D", true, false):
		mesh.mesh = null
	anchor.queue_free()


func _exit_tree() -> void:
	for piece in _pieces:
		if is_instance_valid(piece.anchor):
			for mesh: MeshInstance3D in piece.anchor.find_children("*", "MeshInstance3D", true, false):
				mesh.mesh = null


func _add_plan_ring(anchor: Node3D) -> void:
	if _ring_mesh == null:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color("#5cd9df")
		material.emission_enabled = true
		material.emission = Color("#36b7c5")
		material.emission_energy_multiplier = 0.45
		_ring_mesh = TorusMesh.new()
		_ring_mesh.inner_radius = 0.31
		_ring_mesh.outer_radius = 0.35
		_ring_mesh.rings = 24
		_ring_mesh.ring_segments = 8
		_ring_mesh.material = material
	var ring := MeshInstance3D.new()
	ring.name = "PlanRing"
	ring.mesh = _ring_mesh
	ring.position.y = 0.023
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	anchor.add_child(ring)


func _apply_crystal(character: Node3D) -> void:
	var materials := {}
	for mesh: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		var original: Array[Material] = []
		for surface in mesh.mesh.get_surface_count():
			original.append(mesh.get_active_material(surface))
		if mesh.material_override != null:
			mesh.material_override = null
		if mesh.material_overlay != null:
			mesh.material_overlay = null
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in original.size():
			var source := original[surface]
			if not materials.has(source):
				materials[source] = _crystal_material(source)
			mesh.set_surface_override_material(surface, materials[source])


func _crystal_material(source: Material) -> ShaderMaterial:
	var texture: Texture2D
	var tint := Color.WHITE
	var uv := Vector4(1.0, 1.0, 0.0, 0.0)
	if source is BaseMaterial3D:
		texture = source.albedo_texture
		tint = source.albedo_color
		uv = Vector4(source.uv1_scale.x, source.uv1_scale.y, source.uv1_offset.x, source.uv1_offset.y)
	elif source is ShaderMaterial:
		if source.shader != null and source.shader.resource_path.get_file().to_lower().contains("outline"):
			if _hidden_outline == null:
				var shader := Shader.new()
				shader.code = "shader_type spatial; void fragment() { discard; }"
				_hidden_outline = ShaderMaterial.new()
				_hidden_outline.shader = shader
			return _hidden_outline
		for key in [&"albedo_texture", &"_MainTex", &"main_tex"]:
			var sampled: Variant = source.get_shader_parameter(key)
			if sampled is Texture2D:
				texture = sampled
				break
		for key in [&"albedo_color", &"_Color", &"main_color"]:
			var value: Variant = source.get_shader_parameter(key)
			if value is Color:
				tint = value
				break
			if value is Vector4:
				tint = Color(value.x, value.y, value.z, value.w)
				break
		var transform: Variant = source.get_shader_parameter(&"_MainTex_ST")
		if transform is Vector4:
			uv = transform
	var material := ShaderMaterial.new()
	material.shader = PLAN_SHADER
	material.set_shader_parameter("has_albedo_tex", texture != null)
	if texture != null:
		material.set_shader_parameter("albedo_texture", texture)
	material.set_shader_parameter("albedo_color", tint)
	material.set_shader_parameter("albedo_uv_transform", uv)
	return material
