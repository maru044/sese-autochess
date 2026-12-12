extends Node3D

signal projection_visibility_changed
signal enemy_difficulty_changed

@export var headless_logic_only := false

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const PLAN_SHADER := preload("res://shaders/render/autochess_plan_crystal.gdshader")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const AI := preload("res://scripts/autochess/autochess_ai_opponent.gd")
const ARRIVAL_SHADER := preload("res://shaders/render/shop_summon_volume.gdshader")
const CACHE_LIMIT := 20
const PARKED_LIMIT := 2
const IDLE_STEP := 1.0 / 30.0
const NO_CELL := Vector2i(-1, -1)
const CARRY_LOGIC := preload("res://scripts/autochess/autochess_board_carry_logic.gd")


class Piece:
	var instance_id := 0
	var char_id := ""
	var enemy := false
	var anchor: Node3D
	var avatar: MOTION
	var label: Label3D


var _shop: SHOP
var _courtyard: COURTYARD
var _day_phase: DAY_PHASE
var _arrived_cells: Dictionary = {}
var _ring_meshes: Dictionary[bool, TorusMesh] = {}
var _engine := ENGINE.new()
var _ai_opponent: AI
var _wave_day := -1
var _enemy_wave: Array[Dictionary] = []
var _enemy_cells: Dictionary[Vector2i, Dictionary] = {}
var _enemy_stats: Dictionary = {}
var _arrival_pulses: Array[MeshInstance3D] = []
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
var _carried_projection := 0
var _carry_drop := NO_CELL
var _carry_range: Array[Vector2i] = []
var _morning_draft: Thread
var _morning_input: Dictionary = {}
var _morning_day := 0


func bind(shop: SHOP, courtyard: COURTYARD, day_phase: DAY_PHASE = null, opponent: AI = null) -> void:
	_shop = shop
	_courtyard = courtyard
	_day_phase = day_phase
	if opponent != null:
		_ai_opponent = opponent
	_initialize_opponent_if_needed()
	_shop.board_changed.connect(_sync_board)
	_shop.transaction_finished.connect(_on_transaction)
	if _day_phase != null:
		_day_phase.phase_changed.connect(_on_phase_changed)
	_sync_board()
	_prepare_morning_draft()


func set_ai_opponent(opponent: AI) -> void:
	_finish_morning_draft()
	_ai_opponent = opponent
	_clear_enemy_wave()
	if _shop != null:
		_initialize_opponent_if_needed()
		_sync_board()
		_prepare_morning_draft()
		projection_visibility_changed.emit()


func get_ai_opponent() -> AI:
	return _ai_opponent


func is_enemy_intel_hidden() -> bool:
	return _ai_opponent != null and (_shop == null or _day_phase == null
		or _day_phase.get_phase() < DAY_PHASE.Phase.ENEMY_ARRIVAL
		or _ai_opponent.decided_day != _shop.day)


func set_ai_difficulty(id: String) -> bool:
	if _ai_opponent == null or not _ai_opponent.set_difficulty(id):
		return false
	refresh_enemy_difficulty()
	_prepare_morning_draft()
	return true


func refresh_enemy_difficulty() -> void:
	_refresh_wave()
	if _courtyard != null:
		_update_highlights()
	enemy_difficulty_changed.emit()


func _initialize_opponent_if_needed() -> void:
	if _ai_opponent == null or _shop == null or _shop.day <= 0:
		return
	var ai_shop := _ai_opponent.get_shop()
	if ai_shop == null or ai_shop.day <= 0:
		_start_new_opponent()


func _start_new_opponent() -> void:
	# Seed, not advancing RNG state: player's rolls never change the AI stream.
	var result := _ai_opponent.start_new_run(_shop._rng.seed, _ai_opponent.get_difficulty_id())
	if not result.get("ok", false):
		push_error("Could not start the isolated autochess opponent.")


func _clear_enemy_wave() -> void:
	_wave_day = -1
	_enemy_wave.clear()
	_enemy_cells.clear()
	_enemy_stats.clear()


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


func cell_to_world(cell: Vector2i) -> Vector3:
	if not is_instance_valid(_courtyard) or not CARRY_LOGIC.is_board_cell(cell):
		return Vector3.INF
	return _courtyard.grid_to_world(cell.x, cell.y)


func world_to_cell(point: Vector3) -> Vector2i:
	var origin := cell_to_world(Vector2i.ZERO)
	if not origin.is_finite():
		return NO_CELL
	return CARRY_LOGIC.world_to_cell(point, origin,
		cell_to_world(Vector2i.RIGHT) - origin, cell_to_world(Vector2i.DOWN) - origin)


func get_carry_projection(instance_id: int) -> Dictionary:
	if instance_id <= 0 or not is_plan_visible_for(instance_id):
		return {}
	var piece: Piece = _active.get(instance_id)
	if piece == null:
		var row: Dictionary = _wanted[instance_id]
		var character := String(row.char_id)
		piece = _find_cached(character, false)
		if piece == null:
			var path: String = _shop.get_unit_config(character).vrm_path
			piece = _create_piece(character, load(path) as PackedScene, false)
		if piece == null:
			return {}
		_activate(piece, row)
	return {"avatar": piece.avatar, "anchor": piece.anchor}


func set_carried_projection(instance_id: int) -> void:
	if _carried_projection == instance_id:
		return
	var previous := _carried_projection
	_carried_projection = instance_id
	_update_piece_visibility(previous)
	_update_piece_visibility(instance_id)
	_update_highlights()
	projection_visibility_changed.emit()


func set_carry_drop_preview(cell: Vector2i, ranges: Array[Vector2i]) -> void:
	if _carry_drop == cell and _carry_range == ranges:
		return
	_carry_drop = cell
	_carry_range = ranges
	_update_highlights()


func clear_carry_drop_preview() -> void:
	set_carry_drop_preview(NO_CELL, [])


func is_plan_visible_for(instance_id: int) -> bool:
	if instance_id == _carried_projection or not _wanted.has(instance_id):
		return false
	if instance_id < 0 and (is_enemy_intel_hidden() or (_day_phase != null and _day_phase.get_phase() == DAY_PHASE.Phase.BATTLE)):
		return false
	if _day_phase == null or _day_phase.is_plan_projection_phase():
		return true
	return _arrived_cells.get(instance_id) != _cell_of(_wanted[instance_id])


func get_enemy_wave() -> Array[Dictionary]:
	_refresh_wave()
	return _enemy_wave.duplicate(true)


func get_enemy_unit(cell: Vector2i) -> Dictionary:
	_refresh_wave()
	return _enemy_cells.get(cell, {}).duplicate(true)


func get_enemy_stats(id: int) -> Dictionary:
	_refresh_wave()
	return _enemy_stats.get(id, {}).duplicate(true)


func get_inspection_range(cell: Vector2i) -> Array[Vector2i]:
	if cell.y < SHOP.DEPLOY_ROWS:
		return _shop.get_board_range_cells(cell.x, cell.y)
	var enemy := get_enemy_unit(cell)
	if enemy.is_empty():
		return []
	return SHOP.range_cells(cell.x, cell.y, int(_enemy_stats.get(int(enemy.instance_id), {}).get("range", 0)))


func _refresh_wave() -> void:
	if _shop == null or _day_phase == null:
		return
	var multiplier := 1.0
	if _ai_opponent != null:
		if is_enemy_intel_hidden():
			_clear_enemy_wave()
			return
		multiplier = _ai_opponent.get_stat_multiplier()
	if _wave_day == _shop.day and is_equal_approx(_engine.enemy_stat_multiplier, multiplier):
		return
	if _wave_day != _shop.day:
		_wave_day = _shop.day
		if _ai_opponent == null:
			_enemy_wave = _engine.get_wave(_wave_day)
		else:
			# Scouting/lookups must never run the AI, even in a late-phase UI.
			_enemy_wave = _ai_opponent.get_locked_wave_for_day(_wave_day).duplicate(true)
		_enemy_cells.clear()
		for row in _enemy_wave:
			_enemy_cells[_cell_of(row)] = row
	_engine.enemy_stat_multiplier = multiplier
	_enemy_stats = _engine.preview_enemy_stats(_enemy_wave)


func _on_transaction(operation: StringName, result: Dictionary) -> void:
	if not result.ok or operation not in [&"start_new_run", &"advance_to_next_day"]:
		return
	if _ai_opponent != null:
		_clear_enemy_wave()
		if operation == &"start_new_run":
			_finish_morning_draft()
			_start_new_opponent()
		if _day_phase != null:
			_day_phase.reset_to_morning(_shop.day)
	_sync_board()
	_prepare_morning_draft()


func _cell_of(unit: Dictionary) -> Vector2i:
	return Vector2i(unit.x, unit.y)


func _on_phase_changed(old_phase: int, new_phase: int, _day_index: int) -> void:
	if _ai_opponent != null and old_phase < DAY_PHASE.Phase.ENEMY_ARRIVAL and new_phase >= DAY_PHASE.Phase.ENEMY_ARRIVAL:
		_lock_morning_draft()
	elif new_phase == DAY_PHASE.Phase.MORNING_SHOP:
		_prepare_morning_draft()
	if _day_phase.is_plan_projection_phase():
		clear_arrived_units()
	_clear_arrival_pulses()
	_sync_board()
	if new_phase == DAY_PHASE.Phase.ENEMY_ARRIVAL and not headless_logic_only:
		_play_arrival_pulses()
	projection_visibility_changed.emit()


# Speculative work only touches a copy of the opponent. The locked wave becomes
# available at arrival, after verifying that the underlying run state still matches.
func _prepare_morning_draft() -> void:
	if (_ai_opponent == null or _shop == null or _day_phase == null
			or _day_phase.get_phase() != DAY_PHASE.Phase.MORNING_SHOP or _ai_opponent.decided_day >= _shop.day
			or not _ai_opponent.uses_lookahead()):
		return
	if _morning_draft != null:
		if _morning_day == _shop.day and _morning_input == _ai_opponent.snapshot():
			return
		if _morning_draft.is_alive():
			return
		_finish_morning_draft()
	_morning_day = _shop.day
	_morning_input = _ai_opponent.snapshot()
	_morning_draft = Thread.new()
	if _morning_draft.start(_simulate_morning.bind(_morning_input, _morning_day), Thread.PRIORITY_LOW) != OK:
		_morning_draft = null
		_morning_input.clear()


static func _simulate_morning(input: Dictionary, day: int) -> Dictionary:
	var opponent := AI.new()
	if not opponent.restore_snapshot(input):
		return {}
	opponent.decide_day(day)
	return opponent.snapshot() if opponent.decided_day == day else {}


func _finish_morning_draft() -> Dictionary:
	if _morning_draft == null:
		return {}
	var result: Dictionary = _morning_draft.wait_to_finish()
	_morning_draft = null
	_morning_input = {}
	_morning_day = 0
	return result


func _lock_morning_draft() -> void:
	if _morning_draft != null and _morning_day == _shop.day and _morning_input == _ai_opponent.snapshot():
		var result := _finish_morning_draft()
		if not result.is_empty() and _ai_opponent.restore_snapshot(result):
			return
	_ai_opponent.decide_day(_shop.day)


func _play_arrival_pulses() -> void:
	var bounds := BoxMesh.new()
	bounds.size = Vector3(1.48, 2.7, 1.48)
	for i in _enemy_wave.size():
		var row := _enemy_wave[i]
		var pulse := MeshInstance3D.new()
		pulse.name = "EnemyArrivalPulse"
		pulse.mesh = bounds
		var material := ShaderMaterial.new()
		material.shader = ARRIVAL_SHADER
		material.set_shader_parameter("light_color", Color("#ff2c56"))
		material.set_shader_parameter("radius", bounds.size.x * 0.5)
		material.set_shader_parameter("height", bounds.size.y)
		pulse.material_override = material
		pulse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pulse.hide()
		add_child(pulse, true)
		_arrival_pulses.append(pulse)
		pulse.global_position = _courtyard.grid_to_world(row.x, row.y) + Vector3.UP * (bounds.size.y * 0.5)
		pulse.transparency = 1.0
		var animation := pulse.create_tween()
		animation.tween_interval(float(i) * 0.18)
		animation.tween_callback(pulse.show)
		animation.tween_method(_sample_arrival_pulse.bind(pulse, material), 0.0, 1.0, 1.9)
		animation.tween_callback(_remove_arrival_pulse.bind(pulse))


func _sample_arrival_pulse(amount: float, pulse: MeshInstance3D, material: ShaderMaterial) -> void:
	var strength := smoothstep(0.0, 0.17, amount) * (1.0 - smoothstep(0.63, 1.0, amount))
	pulse.transparency = 1.0 - strength
	material.set_shader_parameter("sweep_progress", amount)
	material.set_shader_parameter("sweep_strength", strength)


func _remove_arrival_pulse(pulse: MeshInstance3D) -> void:
	_arrival_pulses.erase(pulse)
	pulse.hide()
	pulse.queue_free()


func _clear_arrival_pulses() -> void:
	for pulse in _arrival_pulses.duplicate():
		_remove_arrival_pulse(pulse)


func set_inspection(cell: Vector2i, deploy_mode: bool) -> void:
	if cell == _selected and deploy_mode == _deploy_mode:
		return
	_selected = cell
	_deploy_mode = deploy_mode
	_update_highlights()


func _sync_board() -> void:
	_refresh_wave()
	_wanted.clear()
	for unit in _shop.board:
		_wanted[int(unit.instance_id)] = unit
	if _day_phase != null and _day_phase.get_phase() != DAY_PHASE.Phase.POST_BATTLE_REST:
		for enemy in _enemy_wave:
			_wanted[int(enemy.instance_id)] = enemy
	for id in _arrived_cells.keys():
		if not _wanted.has(id) or _arrived_cells[id] != _cell_of(_wanted[id]):
			_arrived_cells.erase(id)
	for id in _active.keys():
		var released: Piece = _active[id]
		if not _wanted.has(id) or _wanted[id].char_id != released.char_id:
			_active.erase(id)
			if released.enemy:
				_pieces.erase(released)
				_dispose_anchor(released.anchor)
			else:
				released.instance_id = 0
				released.anchor.hide()
				released.anchor.process_mode = Node.PROCESS_MODE_DISABLED
				_touch(released)
	_trim_parked_pieces()
	for id in _wanted:
		if _active.has(id):
			_place(_active[id], _wanted[id])
			_update_piece_visibility(id)
	_update_highlights()


func _update_piece_visibility(id: int) -> void:
	var piece: Piece = _active.get(id)
	if piece != null:
		var visible := is_plan_visible_for(id)
		piece.anchor.visible = visible
		piece.anchor.process_mode = Node.PROCESS_MODE_INHERIT if visible else Node.PROCESS_MODE_DISABLED


func _update_highlights() -> void:
	var occupied: Array[Vector2i] = []
	for unit in _shop.board:
		var cell := _cell_of(unit)
		if unit.instance_id != _carried_projection and (_carry_drop == NO_CELL or cell not in _carry_range):
			occupied.append(cell)
	if _carry_drop != NO_CELL:
		_courtyard.set_board_highlights(occupied, _carry_drop, _carry_range, false)
	else:
		_courtyard.set_board_highlights(occupied, _selected, get_inspection_range(_selected), _deploy_mode)


func _process(delta: float) -> void:
	if _shop == null or headless_logic_only:
		return
	_poll_load()
	_idle_clock = fmod(_idle_clock + delta, IDLE.length)
	_idle_elapsed += delta
	if _idle_elapsed < IDLE_STEP:
		return
	_idle_elapsed = fmod(_idle_elapsed, IDLE_STEP)
	var camera := get_viewport().get_camera_3d()
	for id in _active:
		var piece: Piece = _active[id]
		if piece.anchor.visible and MOTION.pose_in_view(camera, piece.anchor.global_position):
			piece.avatar.sample_time(fposmod(_idle_clock + float(id) * 0.19, IDLE.length))


func _poll_load() -> void:
	if not _loading_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_loading_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var path := _loading_path
		var model := ResourceLoader.load_threaded_get(path) as PackedScene
		var id := _loading_id
		_loading_path = ""
		_loading_id = 0
		if is_plan_visible_for(id) and not _active.has(id):
			var row: Dictionary = _wanted[id]
			var char_id := String(row.char_id)
			if path != String(_shop.get_unit_config(char_id).vrm_path):
				return
			_install_loaded_piece(row, model)
		return
	for id in _wanted:
		if _active.has(id) or not is_plan_visible_for(id):
			continue
		var row: Dictionary = _wanted[id]
		var char_id := String(row.char_id)
		if _failed_assets.has(char_id):
			continue
		var piece := _find_cached(char_id, id < 0)
		if piece != null:
			_activate(piece, row)
			return
		var path: String = _shop.get_unit_config(char_id).vrm_path
		# The headless dummy renderer cannot safely initialize VRM RIDs concurrently.
		if DisplayServer.get_name() == "headless":
			_install_loaded_piece(row, load(path) as PackedScene)
			return
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			_failed_assets[char_id] = true
			push_error("Could not request board piece " + char_id)
			return
		_loading_id = id
		_loading_path = path
		return


func _install_loaded_piece(row: Dictionary, model: PackedScene) -> void:
	var char_id := str(row.char_id)
	var piece := _create_piece(char_id, model, int(row.instance_id) < 0)
	if piece == null:
		_failed_assets[char_id] = true
		push_error("Could not prepare board piece " + char_id)
	else:
		_activate(piece, row)


func _activate(piece: Piece, row: Dictionary) -> void:
	piece.instance_id = int(row.instance_id)
	_active[piece.instance_id] = piece
	_touch(piece)
	_place(piece, row)
	_update_piece_visibility(piece.instance_id)


func _place(piece: Piece, row: Dictionary) -> void:
	piece.anchor.global_position = _courtyard.grid_to_world(row.x, row.y)
	piece.anchor.look_at(_courtyard.grid_to_world(row.x, 0 if piece.enemy else SHOP.BOARD_SIZE - 1), Vector3.UP, true)
	piece.label.text = "★".repeat(int(row.star))


func _touch(piece: Piece) -> void:
	_pieces.erase(piece)
	_pieces.append(piece)


func _trim_parked_pieces() -> void:
	var parked := 0
	for index in range(_pieces.size() - 1, -1, -1):
		var piece := _pieces[index]
		if piece.instance_id != 0:
			continue
		parked += 1
		if parked > PARKED_LIMIT:
			_pieces.remove_at(index)
			_dispose_anchor(piece.anchor)


func _find_cached(char_id: String, enemy: bool) -> Piece:
	for index in range(_pieces.size() - 1, -1, -1):
		var piece := _pieces[index]
		if piece.instance_id == 0 and piece.char_id == char_id and piece.enemy == enemy:
			return piece
	return null


func _create_piece(char_id: String, model: PackedScene, enemy: bool) -> Piece:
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
	_apply_crystal(avatar.character, enemy)
	_add_plan_ring(anchor, enemy)

	var label := Label3D.new()
	label.name = "StarRank"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 54
	label.outline_size = 10
	label.pixel_size = 0.006
	label.modulate = Color("#ff9eb1") if enemy else Color("#ffe59b")
	label.outline_modulate = Color("#21323e")
	label.position = Vector3(0.0, 0.27, 0.52)
	anchor.add_child(label)
	var piece := Piece.new()
	piece.char_id = char_id
	piece.enemy = enemy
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
	_finish_morning_draft()
	if not _loading_path.is_empty():
		ResourceLoader.load_threaded_get(_loading_path)
		_loading_path = ""
	for piece in _pieces:
		if is_instance_valid(piece.anchor):
			for mesh: MeshInstance3D in piece.anchor.find_children("*", "MeshInstance3D", true, false):
				mesh.mesh = null


func _add_plan_ring(anchor: Node3D, enemy: bool) -> void:
	if not _ring_meshes.has(enemy):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color("#ff597c") if enemy else Color("#5cd9df")
		material.emission_enabled = true
		material.emission = Color("#df254e") if enemy else Color("#36b7c5")
		material.emission_energy_multiplier = 0.45
		var mesh := TorusMesh.new()
		mesh.inner_radius = 0.31
		mesh.outer_radius = 0.35
		mesh.rings = 24
		mesh.ring_segments = 8
		mesh.material = material
		_ring_meshes[enemy] = mesh
	var ring := MeshInstance3D.new()
	ring.name = "PlanRing"
	ring.mesh = _ring_meshes[enemy]
	ring.position.y = 0.023
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	anchor.add_child(ring)


func _apply_crystal(character: Node3D, enemy: bool) -> void:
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
				materials[source] = _crystal_material(source, enemy)
			mesh.set_surface_override_material(surface, materials[source])


func _crystal_material(source: Material, enemy: bool) -> ShaderMaterial:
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
	material.set_shader_parameter("enemy_plan", enemy)
	material.set_shader_parameter("has_albedo_tex", texture != null)
	if texture != null:
		material.set_shader_parameter("albedo_texture", texture)
	material.set_shader_parameter("albedo_color", tint)
	material.set_shader_parameter("albedo_uv_transform", uv)
	return material
