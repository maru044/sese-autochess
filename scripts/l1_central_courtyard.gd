extends Node3D
## Sunken 10x10 sea-glass acrylic courtyard with local 512x512 3D footprint sand,
## frosted sea-glass pebbles, project fern clusters, orange pin-lights, and circular step LED strips.

const BOARD_SHADER := preload("res://shaders/render/courtyard_board.gdshader")
const SAND_SHADER := preload("res://shaders/render/courtyard_sand.gdshader")
const SEAGLASS_SHADER := preload("res://shaders/render/courtyard_seaglass.gdshader")

const COURTYARD_CENTER := Vector2(66.2, 66.2)
const COURTYARD_SPAN := 15.0
const FP_RES := 1024
const GRID_SIZE := 10
const PLAYER_ROWS := 5
const TILE_AVAILABLE := Color(0.40, 0.78, 0.85, 0.10)
const TILE_OCCUPIED := Color(0.20, 0.74, 0.90, 0.47)
const TILE_SELECTED := Color(1.0, 0.67, 0.23, 0.92)
const TILE_RANGE := Color(0.98, 0.60, 0.72, 0.25)

var _board_material: ShaderMaterial
var _board_mesh: MeshInstance3D
var _board_center := Vector3.ZERO
var _grid_step_x := Vector3.ZERO
var _grid_step_y := Vector3.ZERO
var _sand_material: ShaderMaterial
var _tile_state_image: Image
var _tile_state_tex: ImageTexture
var _fp_image: Image
var _fp_tex: ImageTexture


func _ready() -> void:
	_setup_materials()
	_spawn_pin_lights()
	_spawn_step_rim_lights()


func _setup_materials() -> void:
	_tile_state_image = Image.create_empty(GRID_SIZE, GRID_SIZE, false, Image.FORMAT_RGBA8)
	_tile_state_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	_tile_state_tex = ImageTexture.create_from_image(_tile_state_image)

	_board_material = ShaderMaterial.new()
	_board_material.shader = BOARD_SHADER
	_board_material.set_shader_parameter("tile_state_tex", _tile_state_tex)
	_board_material.set_shader_parameter("board_fx_strength", 0.0)

	_fp_image = Image.create_empty(FP_RES, FP_RES, false, Image.FORMAT_RF)
	_fp_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	_fp_tex = ImageTexture.create_from_image(_fp_image)

	_sand_material = ShaderMaterial.new()
	_sand_material.shader = SAND_SHADER
	_sand_material.set_shader_parameter("footprint_tex", _fp_tex)
	_sand_material.set_shader_parameter("courtyard_center", COURTYARD_CENTER)
	_sand_material.set_shader_parameter("courtyard_span", COURTYARD_SPAN)
	_sand_material.set_shader_parameter("footprint_texel", COURTYARD_SPAN / float(FP_RES))
	_sand_material.set_shader_parameter("ivory_sand_color", preload("res://assets/environment/beach_sand/ivory_shore/ivory_sand_col.png"))
	_sand_material.set_shader_parameter("ivory_grain_normal", preload("res://assets/environment/beach_sand/ivory_shore/ivory_grain_nor.png"))
	_sand_material.set_shader_parameter("shore_relief_roughness", preload("res://assets/environment/beach_sand/ivory_shore/shore_relief_roughness.png"))

	var mat_brass := StandardMaterial3D.new()
	mat_brass.albedo_color = Color(0.76, 0.65, 0.44)
	mat_brass.metallic = 0.85
	mat_brass.roughness = 0.30

	var mat_limestone := StandardMaterial3D.new()
	mat_limestone.albedo_color = Color(0.90, 0.86, 0.79)
	mat_limestone.roughness = 0.56

	var mat_step_led := StandardMaterial3D.new()
	mat_step_led.albedo_color = Color(1.0, 0.56, 0.14)
	mat_step_led.emission_enabled = true
	mat_step_led.emission = Color(1.0, 0.45, 0.08)
	mat_step_led.emission_energy_multiplier = 2.1

	var mat_pin_glow := StandardMaterial3D.new()
	mat_pin_glow.albedo_color = Color(1.0, 0.60, 0.18)
	mat_pin_glow.emission_enabled = true
	mat_pin_glow.emission = Color(1.0, 0.48, 0.10)
	mat_pin_glow.emission_energy_multiplier = 2.3

	var mat_sg_mint := _seaglass_mat(Color(0.68, 0.89, 0.83))
	var mat_sg_milk := _seaglass_mat(Color(0.94, 0.96, 0.94))
	var mat_sg_aqua := _seaglass_mat(Color(0.72, 0.87, 0.94))

	for mesh: MeshInstance3D in $CourtyardJoinery.find_children("*", "MeshInstance3D", true, false):
		var mname := str(mesh.name)
		if mname.contains("Courtyard_Board_Tiles"):
			_configure_board_grid(mesh)
			mesh.material_override = _board_material
		elif mname.contains("Courtyard_Crescent_Sand"):
			mesh.material_override = _sand_material
		elif mname.contains("Courtyard_Board_BrassGrid") or mname.contains("Courtyard_Board_FrameBrass") or mname.contains("Courtyard_PinLights_Brass"):
			mesh.material_override = mat_brass
		elif mname.contains("Courtyard_Board_Frame"):
			mesh.material_override = mat_limestone
		elif mname.contains("Courtyard_Step_LED_Strips"):
			mesh.material_override = mat_step_led
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname.contains("Courtyard_PinLights_Glow"):
			mesh.material_override = mat_pin_glow
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname.contains("Courtyard_SeaGlass_Pebbles_Mint"):
			mesh.material_override = mat_sg_mint
		elif mname.contains("Courtyard_SeaGlass_Pebbles_Milk"):
			mesh.material_override = mat_sg_milk
		elif mname.contains("Courtyard_SeaGlass_Pebbles_Aqua"):
			mesh.material_override = mat_sg_aqua


func _configure_board_grid(mesh: MeshInstance3D) -> void:
	_board_mesh = mesh
	var bounds := mesh.get_aabb()
	_board_center = bounds.get_center()
	_board_center.y = bounds.end.y
	_grid_step_x = Vector3(bounds.size.x / GRID_SIZE, 0.0, 0.0)
	_grid_step_y = Vector3(0.0, 0.0, bounds.size.z / GRID_SIZE)

	# The authored tiles are diamond-aligned inside the AABB. Their top-center UVs
	# give the two exact lattice vectors and use the same axes as tile_state_tex.
	var centers := {}
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		for i in mini(vertices.size(), uv.size()):
			if not is_equal_approx(vertices[i].y, bounds.end.y):
				continue
			var cell := uv[i] * GRID_SIZE - Vector2(0.5, 0.5)
			var grid := Vector2i(cell.round())
			if cell.distance_squared_to(Vector2(grid)) < 0.000001:
				centers[grid] = vertices[i]
	var first := Vector2i.ZERO
	var end_x := Vector2i(GRID_SIZE - 1, 0)
	var end_y := Vector2i(0, GRID_SIZE - 1)
	if centers.has(first) and centers.has(end_x) and centers.has(end_y):
		_grid_step_x = (centers[end_x] - centers[first]) / float(GRID_SIZE - 1)
		_grid_step_y = (centers[end_y] - centers[first]) / float(GRID_SIZE - 1)


func grid_to_world(x: int, y: int) -> Vector3:
	var mesh_cell := _mesh_cell(Vector2i(x, y))
	var middle := (GRID_SIZE - 1) * 0.5
	var center := _board_center + _grid_step_x * (mesh_cell.x - middle) + _grid_step_y * (mesh_cell.y - middle)
	return _board_mesh.to_global(center)


func _mesh_cell(cell: Vector2i) -> Vector2i:
	# Rows start at the southeast stand. Columns follow its left-to-right view.
	return Vector2i(cell.x, GRID_SIZE - 1 - cell.y)


func set_board_highlights(occupied_cells: Array[Vector2i], selected_cell: Vector2i, range_cells: Array[Vector2i], deploy_mode: bool) -> void:
	if _tile_state_image == null:
		return
	_tile_state_image.fill(Color.TRANSPARENT)
	if deploy_mode:
		for row in PLAYER_ROWS:
			for col in GRID_SIZE:
				_write_board_cell(Vector2i(col, row), TILE_AVAILABLE)
	for cell in range_cells:
		_write_board_cell(cell, TILE_RANGE)
	for cell in occupied_cells:
		_write_board_cell(cell, TILE_OCCUPIED)
	_write_board_cell(selected_cell, TILE_SELECTED)
	_tile_state_tex.update(_tile_state_image)
	var active := deploy_mode or selected_cell.x >= 0 or not occupied_cells.is_empty() or not range_cells.is_empty()
	_board_material.set_shader_parameter("board_fx_strength", 0.85 if active else 0.0)


func _write_board_cell(cell: Vector2i, color: Color) -> void:
	if cell.x >= 0 and cell.x < GRID_SIZE and cell.y >= 0 and cell.y < GRID_SIZE:
		_tile_state_image.set_pixelv(_mesh_cell(cell), color)


func _seaglass_mat(tint: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SEAGLASS_SHADER
	mat.set_shader_parameter("base_color", tint)
	return mat


func _spawn_pin_lights() -> void:
	var pin_angles := [26.0, 64.0, 116.0, 154.0, 206.0, 244.0, 296.0, 334.0]
	for i in pin_angles.size():
		var rad := deg_to_rad(pin_angles[i])
		var light := OmniLight3D.new()
		light.name = "PinLight_%02d" % (i + 1)
		light.position = Vector3(15.0 + 6.38 * cos(rad), 3.48, 15.0 - 6.38 * sin(rad))
		light.light_color = Color(1.0, 0.58, 0.18)
		light.light_energy = 0.28
		light.omni_range = 1.55
		light.omni_attenuation = 1.35
		light.shadow_enabled = false
		add_child(light)


func _spawn_step_rim_lights() -> void:
	for i in 12:
		var rad := deg_to_rad(i * 30.0 + 15.0)
		var light := OmniLight3D.new()
		light.name = "StepRimLight_%02d" % (i + 1)
		light.position = Vector3(15.0 + 7.35 * cos(rad), 3.72, 15.0 - 7.35 * sin(rad))
		light.light_color = Color(1.0, 0.52, 0.12)
		light.light_energy = 0.30
		light.omni_range = 2.4
		light.omni_attenuation = 1.4
		light.shadow_enabled = false
		add_child(light)


func stamp_courtyard_footprint(point: Vector2, yaw: float, left: bool, depth: float) -> void:
	if _fp_image == null:
		return
	var uv := (point - COURTYARD_CENTER) / COURTYARD_SPAN + Vector2(0.5, 0.5)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return
	var cx_px := uv.x * float(FP_RES)
	var cy_px := uv.y * float(FP_RES)
	var ix0 := maxi(0, int(floor(cx_px - 14.0)))
	var ix1 := mini(FP_RES - 1, int(ceil(cx_px + 14.0)))
	var iy0 := maxi(0, int(floor(cy_px - 14.0)))
	var iy1 := mini(FP_RES - 1, int(ceil(cy_px + 14.0)))

	var side_sign := 1.0 if left else -1.0
	var forward := Vector2(sin(yaw), cos(yaw))
	var right := Vector2(forward.y, -forward.x)

	for iy in range(iy0, iy1 + 1):
		var wy := COURTYARD_CENTER.y + ((float(iy) + 0.5) / float(FP_RES) - 0.5) * COURTYARD_SPAN
		for ix in range(ix0, ix1 + 1):
			var wx := COURTYARD_CENTER.x + ((float(ix) + 0.5) / float(FP_RES) - 0.5) * COURTYARD_SPAN
			var offset := Vector2(wx, wy) - point
			var p := Vector2(offset.dot(right) * side_sign, offset.dot(forward))
			var forefoot := ((p - Vector2(0.003, 0.047)) / Vector2(0.055, 0.076)).length()
			var heel := ((p - Vector2(-0.006, -0.068)) / Vector2(0.041, 0.053)).length()
			var arch := ((p - Vector2(-0.013, -0.016)) / Vector2(0.034, 0.069)).length()
			var outline := minf(minf(forefoot, heel), arch)
			if outline >= 1.22:
				continue
			var cover := 1.0 - smoothstep(0.68, 1.01, outline)
			var pressure := 0.60 + 0.40 * (1.0 - smoothstep(0.15, 0.95, minf(forefoot, heel)))
			var rim := smoothstep(0.94, 1.05, outline) * (1.0 - smoothstep(1.05, 1.22, outline))
			var relief := depth * (0.16 * rim - cover * pressure)
			var old := _fp_image.get_pixel(ix, iy).r
			var res := minf(old, relief)
			if old >= 0.0 and relief >= 0.0:
				res = maxf(old, relief)
			if not is_equal_approx(res, old):
				_fp_image.set_pixel(ix, iy, Color(res, 0.0, 0.0, 1.0))
	_fp_tex.update(_fp_image)


func clear_courtyard_footprints() -> void:
	if _fp_image == null:
		return
	_fp_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	_fp_tex.update(_fp_image)


func set_tile_state(col: int, row: int, color: Color) -> void:
	if _tile_state_image == null or col < 0 or col >= GRID_SIZE or row < 0 or row >= GRID_SIZE:
		return
	_write_board_cell(Vector2i(col, row), color)
	_tile_state_tex.update(_tile_state_image)


func clear_tile_states() -> void:
	if _tile_state_image == null:
		return
	_tile_state_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	_tile_state_tex.update(_tile_state_image)
