extends "res://scripts/cove.gd"
## Clover Island Pavilion with gentle expanded sandy beach, base limestone reefs,
## Clearwater Cove ocean/sand/grass simulation, and Lumine player controller.

const ISLAND_BED := "res://assets/clover_island/clover_island_bed.f32"
const ISLAND_CELLS := 512
const ISLAND_CELL := 0.20
const ISLAND_SIZE := ISLAND_CELLS * ISLAND_CELL
const ISLAND_CENTER := ISLAND_SIZE * 0.5
const GROUND_SAMPLES := ISLAND_CELLS * 2
const TERRAIN_GRID_CELLS := 256
const TERRAIN_GRID_STEP := ISLAND_SIZE / TERRAIN_GRID_CELLS
const FOOTPRINT_SURFACE_CELLS := 20
const FOOTPRINT_SURFACE_SIZE := FOOTPRINT_SURFACE_CELLS * TERRAIN_GRID_STEP
const OFFSHORE_DEPTH := 1.75
const OFFSHORE_RETURN_DEPTH := 1.55
const OFFSHORE_RETURN_DELAY := 0.65
const TREE_SHADOW_RECEIVER_LAYER := 19
const CEILING_WASH_RECEIVER_LAYER := 13
const INTERIOR_WALL_WASH_RECEIVER_LAYER := 12
const REEF_SHADER := preload("res://shaders/render/limestone.gdshader")
const CEDAR_SHADER := preload("res://shaders/render/cedar_planks.gdshader")
const CLEAR_GLASS := preload("res://assets/island/sunroom_glass.tres")
const ISLAND_VEGETATION := preload("res://scripts/island_vegetation.gd")
const TREE_SHADOW_CASTER := preload("res://scripts/tree_shadow_caster.gd")
const SAND_GRAINS := preload("res://scripts/characters/sand_grains.gd")
const B1_SPA := preload("res://scripts/b1_spa.gd")

var ground_samples: PackedFloat32Array
var footprint_surface: MeshInstance3D
var island_sand_material: ShaderMaterial
var coast_paint: Image
var pavilion_colliders: Array[Node] = []
var b1_pool_water: MeshInstance3D
var _time_in_deep_water := 0.0

@onready var island_model: Node3D = $Landscape/IslandGeometry
@onready var vegetation: ISLAND_VEGETATION = $Landscape/Vegetation
@onready var pavilion: Node3D = $Landscape/Structures/Pavilion
@onready var shore_spawn: Marker3D = $Landscape/Structures/ShoreSpawn
@onready var central_courtyard: Node3D = get_node_or_null("Landscape/Structures/CentralCourtyard")
@onready var sand_grains: SAND_GRAINS = $Gameplay/SandGrains


func _ready() -> void:
	ground_samples = FileAccess.get_file_as_bytes(ISLAND_BED).to_float32_array()
	if ground_samples.size() != GROUND_SAMPLES * GROUND_SAMPLES or island_model == null:
		push_error("Missing Blender island geometry or baked seabed.")
		get_tree().quit(1)
		return
	super._ready()
	if player != null:
		vegetation.set_grass_actor(player)
		player.respawned.connect(vegetation.reset_grass_interaction)
		player.braked.connect(_on_player_braked)
		player.water_surface = _mean_water_level
		player.actor.enable_sand_foot_contact(player)
		player.respawned.connect(player.actor.sand_foot_contact.clear_footprints)
	_update_footprint_surface()
	_build_tree_shadows()


func _build_lighting() -> void:
	super._build_lighting()
	for path in [^"Landscape/Structures/Pavilion/02_TeakDeck", ^"Landscape/Structures/PublicLounge/Joinery/Ceiling_Teak_Slats"]:
		var wood := get_node_or_null(path) as MeshInstance3D
		if wood != null:
			wood.set_layer_mask_value(CEILING_WASH_RECEIVER_LAYER, true)
	for path in [^"01_WhiteShell", ^"11_Partitions"]:
		var wall := pavilion.get_node_or_null(path) as MeshInstance3D
		if wall != null:
			wall.set_layer_mask_value(INTERIOR_WALL_WASH_RECEIVER_LAYER, true)
	var lighting := _scene_section("Lighting")
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	sun.light_energy = 0.85
	sun.shadow_opacity = 0.33
	sun.shadow_blur = 1.7
	sun.directional_shadow_max_distance = 78.0

	var world_light := lighting.get_node("WorldEnvironment") as WorldEnvironment
	var environment := world_light.environment
	environment.ambient_light_color = Color("#e0ebfb")
	environment.ambient_light_energy = 0.66
	environment.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
	environment.tonemap_exposure = 1.10
	environment.tonemap_white = 1.16
	environment.adjustment_color_correction = _make_daylight_grade()
	environment.adjustment_enabled = environment.adjustment_color_correction != null
	environment.ssao_enabled = true
	environment.ssao_radius = 0.4
	environment.ssao_intensity = 0.55


func _make_daylight_grade() -> ImageTexture3D:
	const SIZE := 33
	const SRGB_LUMA := Vector3(0.2126, 0.7152, 0.0722)
	var slices: Array[Image] = []
	for b in SIZE:
		var slice := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for g in SIZE:
			for r in SIZE:
				var rgb := Vector3(r, g, b) / float(SIZE - 1)
				var luma := rgb.dot(SRGB_LUMA)
				var lift := 0.075 * smoothstep(0.0, 0.18, luma) * (1.0 - smoothstep(0.28, 0.84, luma))
				# Raise the channels together, with a ceiling at the brightest channel.
				var peak := maxf(rgb.x, maxf(rgb.y, rgb.z))
				var gain := minf(1.0 + lift / maxf(luma, 0.001), 1.0 / maxf(peak, 0.001))
				var graded := rgb * gain
				slice.set_pixel(r, g, Color(graded.x, graded.y, graded.z))
		slices.append(slice)
	var lut := ImageTexture3D.new()
	if lut.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, slices) != OK:
		return null
	return lut


func _build_tree_shadows() -> void:
	if footprint_surface == null:
		return
	for receiver: GeometryInstance3D in $Landscape.find_children("*", "GeometryInstance3D", true, false):
		receiver.set_layer_mask_value(TREE_SHADOW_RECEIVER_LAYER, true)

	var lighting := _scene_section("Lighting")
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	# The two contributions cancel except where a tree blocks the positive light.
	var tree_light := sun.duplicate() as DirectionalLight3D
	tree_light.name = "TreeShadowLight"
	tree_light.light_energy = sun.light_energy * (1.0 - sun.shadow_opacity)
	tree_light.light_cull_mask = 1 << (TREE_SHADOW_RECEIVER_LAYER - 1)
	tree_light.shadow_caster_mask = 1 << (TREE_SHADOW_CASTER.LAYER - 1)
	tree_light.shadow_opacity = 1.0
	tree_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	tree_light.light_bake_mode = Light3D.BAKE_DISABLED
	tree_light.light_volumetric_fog_energy = 0.0

	var tree_light_balance := tree_light.duplicate() as DirectionalLight3D
	tree_light_balance.name = "TreeShadowBalance"
	tree_light_balance.shadow_enabled = false
	tree_light_balance.light_negative = true
	lighting.add_child(tree_light)
	lighting.add_child(tree_light_balance)


func _setup_simulation() -> void:
	simulation = BeachSim.new()
	simulation.nw = ISLAND_CELLS
	simulation.dxw = ISLAND_CELL
	simulation.dt = 0.005
	simulation.max_substeps = 8
	simulation.offshore_depth = OFFSHORE_DEPTH
	simulation.relax_cells = 56
	simulation.flags = BeachSim.FLAG_SEA | BeachSim.FLAG_INFILTRATION | BeachSim.FLAG_OPEN_OCEAN
	simulation.thermal_iterations = 0
	simulation.swash_wetness_time = 2.8
	simulation.foam_particle_rate = 4.25
	simulation.footprint_subdivisions = 8
	simulation.waves = _incident_waves()

	var sand := PackedFloat32Array()
	sand.resize(ground_samples.size() * 4)
	for i in ground_samples.size():
		var height := ground_samples[i]
		var texel := i * 4
		sand[texel] = height
		sand[texel + 1] = 1.0 if height < 0.0 else clampf(1.0 - height / 0.45, 0.0, 1.0) * 0.9
		sand[texel + 2] = 0.9 if height < 0.1 else 0.6
	simulation.setup(sand, 0.0)


func _incident_waves() -> Array[Vector4]:
	var args := OS.get_cmdline_user_args()
	if "--island-still" in args:
		return []
	if "--island-single-wave" in args:
		return [Vector4(0.13, 4.6, 0.25, 0.64)]
	return [
		Vector4(0.13, 4.8, 0.25, 0.16),
		Vector4(0.083, 4.2, 2.05, PI + 0.29),
		Vector4(0.075, 3.6, 3.41, -1.44),
		Vector4(0.055, 5.7, 1.21, 1.24),
	]


func _configure_water_material() -> void:
	shore_water.render_priority = -1
	var shader_waves := PackedVector4Array(simulation.waves)
	shader_waves.resize(4)
	shore_water.set_shader_parameter("waves", shader_waves)
	shore_water.set_shader_parameter("use_common_bed", true)
	shore_water.set_shader_parameter("draw_waterline", false)
	shore_water.set_shader_parameter("ocean_blend_width", 4.4)
	shore_water.set_shader_parameter("offshore_shimmer", 0.28)
	shore_water.set_shader_parameter("water_contact_gain", 1.9)
	shore_water.set_shader_parameter("sky_panorama", SKY_PANORAMA)
	shore_water.set_shader_parameter("sky_yaw", SKY_YAW)
	shore_water.set_shader_parameter("sky_panorama_strength", 0.23)
	b1_pool_water = B1_SPA.configure(pavilion, shore_water, simulation.caustic_tex)


func _build_ground(sand: ShaderMaterial, _sand_palette: Dictionary) -> void:
	sand.set_shader_parameter("use_mesh_height", true)
	sand.set_shader_parameter("island_grass", true)
	sand.set_shader_parameter("sand_color_bands", false)
	sand.set_shader_parameter("sand_ripple_strength", 0.0)
	sand.set_shader_parameter("sand_wet_color_strength", 0.58)
	sand.set_shader_parameter("swash_wetness_tex", simulation.swash_wetness_tex)
	sand.set_shader_parameter("swash_wetness_strength", 0.20)
	sand.set_shader_parameter("ivory_sand_color", preload("res://assets/environment/beach_sand/ivory_shore/ivory_sand_col.png"))
	sand.set_shader_parameter("ivory_grain_normal", preload("res://assets/environment/beach_sand/ivory_shore/ivory_grain_nor.png"))
	sand.set_shader_parameter("shore_ripples_normal", preload("res://assets/environment/beach_sand/ivory_shore/shore_ripples_nor.png"))
	sand.set_shader_parameter("shore_relief_roughness", preload("res://assets/environment/beach_sand/ivory_shore/shore_relief_roughness.png"))
	sand.set_shader_parameter("ivory_sand_color_gain", Vector3(0.90, 1.105, 1.42))
	sand.set_shader_parameter("ivory_shore_warmth", 1.0)
	sand.set_shader_parameter("ivory_shore_region", Vector4(48.0, 56.0, 26.0, 26.0))
	sand.set_shader_parameter("ivory_shore_amount", 1.0)

	var reef_material := _material(REEF_SHADER, {
		"caustic_tex": simulation.caustic_tex,
		"water_tex": simulation.water_tex,
		"water_domain": ISLAND_SIZE,
		"dynamic_water": true,
	})
	for mesh: MeshInstance3D in island_model.find_children("*", "MeshInstance3D", true, false):
		mesh.create_trimesh_collision()
		if mesh.name == &"IslandTerrain":
			mesh.material_override = sand
			_build_footprint_surface(mesh, sand)
		elif str(mesh.name).begins_with("Reef_"):
			mesh.material_override = reef_material

	_setup_pavilion_materials_and_collision(reef_material)


func _setup_pavilion_materials_and_collision(reef_material: ShaderMaterial) -> void:
	if pavilion == null:
		return
	var mat_shell := StandardMaterial3D.new()
	mat_shell.albedo_color = Color(0.95, 0.95, 0.94)
	mat_shell.roughness = 0.28

	var mat_cedar := _material(CEDAR_SHADER, {
		"plank_albedo": preload("res://assets/clover_island/cedar_planks_albedo.png"),
		"plank_normal": preload("res://assets/clover_island/cedar_planks_normal.png"),
		"plank_color_gain": Vector3(1.34, 1.13, 0.76),
	})
	var mat_bridge := mat_cedar.duplicate() as ShaderMaterial
	mat_bridge.set_shader_parameter("bridge_boards", true)

	var mat_plaster := StandardMaterial3D.new()
	mat_plaster.albedo_color = Color(0.86, 0.82, 0.77)
	mat_plaster.roughness = 0.55

	var mat_stone := StandardMaterial3D.new()
	mat_stone.albedo_color = Color(0.90, 0.86, 0.79)
	mat_stone.roughness = 0.56

	var mat_turf := StandardMaterial3D.new()
	mat_turf.albedo_color = Color(0.28, 0.48, 0.18)
	mat_turf.roughness = 0.85

	var mat_pool := StandardMaterial3D.new()
	mat_pool.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_pool.albedo_color = Color(0.08, 0.68, 0.76, 0.62)
	mat_pool.roughness = 0.06

	var mat_glass := CLEAR_GLASS.duplicate()
	mat_glass.set_shader_parameter("local_reflection_weight", 0.0)
	var mat_framed_glass := mat_glass.duplicate() as ShaderMaterial
	mat_framed_glass.set_shader_parameter("face_reflectance", 0.09)
	var mat_b1_reef := reef_material.duplicate() as ShaderMaterial
	mat_b1_reef.set_shader_parameter("natural_bedding", 0.74)
	var reef_center := pavilion.to_global(B1_SPA.CENTER)
	mat_b1_reef.set_shader_parameter("bedding_center", Vector2(reef_center.x, reef_center.z))

	pavilion_colliders.clear()
	for mesh: MeshInstance3D in pavilion.find_children("*", "MeshInstance3D", true, false):
		var mname := str(mesh.name)
		if mname.contains("03_Glass"):
			mesh.material_override = mat_glass if mname.contains("Pods") else mat_framed_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname.contains("02_TeakDeck"):
			mesh.material_override = mat_cedar
		elif mname.contains("05_Bridges"):
			mesh.material_override = mat_bridge
		elif mname.contains("01_WhiteShell") or mname.contains("09_Guardrails") or mname.contains("11_Partitions"):
			mesh.material_override = mat_shell
		elif mname.contains("04_InteriorStairs"):
			mesh.material_override = mat_plaster
		elif mname.contains("08_Courtyard"):
			mesh.material_override = mat_stone
		elif mname.contains("07_RoofLawn"):
			mesh.material_override = mat_turf
		elif mname.contains("06_PoolWater"):
			mesh.material_override = mat_pool
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname in ["B1_Spa_Stair_Glass", "B1_Spa_Landing_Glass"]:
			mesh.material_override = mat_framed_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname in ["B1_Spa_Layered_Reef_Facing", "B1_Spa_Reef_Soffit_Closure"]:
			mesh.material_override = mat_b1_reef

		if B1_SPA.is_non_colliding_detail(mname):
			continue

		# The imported -colonly ramps supply continuous footing under the visible treads.
		if mname.contains("04_InteriorStairs") or mname.contains("08_Courtyard") or mname.contains("10_B1PoolSteps"):
			continue
		# The glazing already supplies collision along the mullions and handrails.
		if mname.contains("12_CurtainWallFrames") or mname.contains("13_GlassRailingFrames"):
			continue
		mesh.create_trimesh_collision()
		if mname.begins_with("03_Glass") or mname in ["B1_Spa_Stair_Glass", "B1_Spa_Landing_Glass", "B1_Spa_Layered_Reef_Facing"]:
			for shape_node: CollisionShape3D in mesh.find_children("*", "CollisionShape3D", true, false):
				var glazing_shape := shape_node.shape as ConcavePolygonShape3D
				if glazing_shape != null:
					glazing_shape.backface_collision = true

	for collider: StaticBody3D in pavilion.find_children("*", "StaticBody3D", true, false):
		pavilion_colliders.append(collider)


func _build_footprint_surface(terrain: MeshInstance3D, sand: ShaderMaterial) -> void:
	var side := TERRAIN_GRID_CELLS + 1
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	for row in side:
		for column in side:
			heights[row * side + column] = _ground_height(Vector2(column, row) * TERRAIN_GRID_STEP)
	for surface in terrain.mesh.get_surface_count():
		var arrays := terrain.mesh.surface_get_arrays(surface)
		if arrays[Mesh.ARRAY_COLOR] == null:
			continue
		if coast_paint == null:
			coast_paint = Image.create_empty(side, side, false, Image.FORMAT_RGBAF)
		_rasterize_coast_paint(arrays, terrain.global_transform)
	var height_image := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	island_sand_material = sand
	sand.set_shader_parameter("island_vertex_heights", ImageTexture.create_from_image(height_image))
	if coast_paint != null:
		sand.set_shader_parameter("island_coast_paint", ImageTexture.create_from_image(coast_paint))
		sand.set_shader_parameter("use_island_coast_paint", true)

	var step_size := simulation.dxw / simulation.footprint_subdivisions
	var coordinates := PackedFloat32Array()
	coordinates.resize(roundi(FOOTPRINT_SURFACE_SIZE / step_size) + 1)
	for i in coordinates.size():
		coordinates[i] = i * step_size
	footprint_surface = MeshInstance3D.new()
	footprint_surface.name = "FootprintSurface"
	footprint_surface.mesh = _grid_surface(coordinates, coordinates, true)
	footprint_surface.material_override = sand
	footprint_surface.set_instance_shader_parameter("detailed_footprint_surface", true)
	var terrain_box := terrain.get_aabb()
	footprint_surface.custom_aabb = AABB(Vector3(0.0, terrain_box.position.y - 0.1, 0.0),
		Vector3(FOOTPRINT_SURFACE_SIZE, terrain_box.size.y + 0.2, FOOTPRINT_SURFACE_SIZE))
	footprint_surface.hide()
	$Landscape.add_child(footprint_surface)


func _rasterize_coast_paint(arrays: Array, placement: Transform3D) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var grid := PackedVector2Array()
	grid.resize(vertices.size())
	for i in vertices.size():
		var world := placement * vertices[i]
		grid[i] = Vector2(world.x, world.z) / TERRAIN_GRID_STEP
	for i in range(0, indices.size(), 3):
		var ca := colors[indices[i]]
		var cb := colors[indices[i + 1]]
		var cc := colors[indices[i + 2]]
		if maxf(ca.a, maxf(cb.a, cc.a)) < 0.001:
			continue
		var a := grid[indices[i]]
		var b := grid[indices[i + 1]]
		var c := grid[indices[i + 2]]
		var ab := b - a
		var ac := c - a
		var area := ab.cross(ac)
		if is_zero_approx(area):
			continue
		var first := Vector2i((a.min(b).min(c) - Vector2.ONE * 0.0001).ceil()).max(Vector2i.ZERO)
		var last := Vector2i((a.max(b).max(c) + Vector2.ONE * 0.0001).floor()).min(Vector2i.ONE * TERRAIN_GRID_CELLS)
		for row in range(first.y, last.y + 1):
			for column in range(first.x, last.x + 1):
				var delta := Vector2(column, row) - a
				var u := delta.cross(ac) / area
				var v := ab.cross(delta) / area
				if minf(u, v) >= -0.0001 and u + v <= 1.0001:
					coast_paint.set_pixel(column, row, ca + (cb - ca) * u + (cc - ca) * v)


func _update_footprint_surface() -> void:
	if footprint_surface == null or player == null:
		return
	var point := Vector2(player.global_position.x, player.global_position.z)
	var center := (point / TERRAIN_GRID_STEP).round() * TERRAIN_GRID_STEP
	var corner := (center - Vector2.ONE * FOOTPRINT_SURFACE_SIZE * 0.5).clamp(
		Vector2.ZERO, Vector2.ONE * (ISLAND_SIZE - FOOTPRINT_SURFACE_SIZE))
	var origin := Vector3(corner.x, 0.0, corner.y)
	if footprint_surface.visible and footprint_surface.position.is_equal_approx(origin):
		return
	footprint_surface.position = origin
	var end := corner + Vector2.ONE * FOOTPRINT_SURFACE_SIZE
	island_sand_material.set_shader_parameter("footprint_surface_bounds", Vector4(corner.x, corner.y, end.x, end.y))
	footprint_surface.show()


func _build_scenery() -> void:
	vegetation.build(_ground_height, ISLAND_SIZE, island_sand_material, pavilion, coast_paint)


func _player_spawn() -> Vector2:
	if shore_spawn != null:
		return Vector2(shore_spawn.global_position.x, shore_spawn.global_position.z)
	return Vector2(53.94, 48.29)


func _ground_height(point: Vector2) -> float:
	var texels := GROUND_SAMPLES - 1
	var uv := (point / ISLAND_SIZE * GROUND_SAMPLES - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2.ONE * texels)
	var cell := Vector2i(uv.floor()).min(Vector2i.ONE * (texels - 1))
	var fraction := uv - Vector2(cell)
	var top := cell.y * GROUND_SAMPLES + cell.x
	return lerpf(lerpf(ground_samples[top], ground_samples[top + 1], fraction.x),
		lerpf(ground_samples[top + GROUND_SAMPLES], ground_samples[top + GROUND_SAMPLES + 1], fraction.x), fraction.y)


func _in_courtyard_sand(point: Vector2) -> bool:
	var d := point - Vector2(66.2, 66.2)
	var r := d.length()
	const INV_SQ2 := 0.70710678
	var u := absf((d.x + d.y) * INV_SQ2)
	var v := absf((-d.x + d.y) * INV_SQ2)
	return r <= 7.18 and maxf(u, v) >= 5.10


func _allows_footprints(point: Vector2) -> bool:
	if _in_courtyard_sand(point) and player != null and absf(player.global_position.y - 3.40) <= 0.35:
		return true
	return _ground_height(point) < 0.90 and vegetation.coverage_at(point) < 0.40


func _footprint_depth(running: bool) -> float:
	return 0.036 if running else 0.030


func _stamp_footprint(point: Vector2, yaw: float, left: bool, depth: float) -> void:
	super._stamp_footprint(point, yaw, left, depth)
	player.actor.sand_foot_contact.mark_footprint(int(not left), point, depth)


func _mean_water_level(point: Vector3) -> float:
	if B1_SPA.contains_water_point(b1_pool_water, point):
		return b1_pool_water.global_position.y + b1_pool_water.get_aabb().position.y
	var depth := simulation.pick_depth(point.x, point.z)
	if is_nan(depth):
		return simulation.tide
	return _ground_height(Vector2(point.x, point.z)) + depth if depth > 0.002 else -10000.0


func _on_foot_planted(point: Vector2, yaw: float, left: bool, running: bool) -> void:
	if _in_courtyard_sand(point) and player != null and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, yaw, left, _footprint_depth(running))
		player.actor.sand_foot_contact.mark_footprint(int(not left), point, _footprint_depth(running))
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		sand_grains.kick(Vector3(point.x, 3.406, point.y), trailing, 0.65 if running else 0.22, 8 if running else 3)
	elif not _on_pavilion_surface():
		super._on_foot_planted(point, yaw, left, running)
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		_emit_sand_grains(point, trailing, 0.65 if running else 0.22, 8 if running else 3)


func _on_player_landed(impact_speed: float) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	if _in_courtyard_sand(point) and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, player.rotation.y, true, 0.036)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		var grains := roundi(lerpf(3.0, 12.0, strength))
		if grains > 0:
			sand_grains.kick(Vector3(point.x, 3.406, point.y), Vector2.ZERO, strength, grains)
	elif not _on_pavilion_surface():
		super._on_player_landed(impact_speed)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		_emit_sand_grains(point, Vector2.ZERO, strength, roundi(lerpf(3.0, 12.0, strength)))


func _on_player_braked(travel: Vector2) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	if _in_courtyard_sand(point) and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, player.rotation.y, true, 0.036)
		sand_grains.kick(Vector3(point.x, 3.406, point.y), travel.normalized(), 0.82, 9)
	elif not _on_pavilion_surface():
		_emit_sand_grains(point, travel.normalized(), 0.82, 9)


func _emit_sand_grains(point: Vector2, direction: Vector2, strength: float, count: int) -> void:
	if not _allows_footprints(point):
		return
	var wet := simulation.pick_wetness(point.x, point.y)
	if is_nan(wet):
		return
	var dry := (1.0 - smoothstep(0.24, 0.78, wet)) * (1.0 - smoothstep(0.001, 0.012, _contact_water_depth(point)))
	var grains := roundi(count * dry)
	if grains == 0:
		return
	var ground := _ground_height(point)
	if absf(player.global_position.y - ground) <= 0.22:
		sand_grains.kick(Vector3(point.x, ground, point.y), direction, strength * dry, grains)


func _on_pavilion_surface() -> bool:
	var feet := player.global_position
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.08,
		feet - Vector3.UP * 0.14, player.collision_mask, [player.get_rid()])
	var support := get_world_3d().direct_space_state.intersect_ray(query)
	return support.get("collider") in pavilion_colliders


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_4:
			review_camera.position = Vector3(95.0, 22.0, 95.0)
			review_camera.look_at(Vector3(64.0, 5.0, 64.0))
			review_camera.fov = 48.0
			review_camera.make_current()
		elif event.keycode == KEY_5:
			review_camera.position = Vector3(24.0, 19.0, 24.0)
			review_camera.look_at(Vector3(58.0, 4.5, 58.0))
			review_camera.fov = 52.0
			review_camera.make_current()
		elif event.keycode == KEY_6:
			review_camera.position = Vector3(45.0, 4.5, 94.0)
			review_camera.look_at(Vector3(66.2, 4.2, 66.2))
			review_camera.fov = 50.0
			review_camera.make_current()
		elif event.keycode == KEY_7:
			var amount: float = island_sand_material.get_shader_parameter("ivory_shore_amount")
			island_sand_material.set_shader_parameter("ivory_shore_amount", 1.0 - amount)
	super._unhandled_input(event)


func _set_review_camera(index: int) -> void:
	if "--courtyard-preview" in OS.get_cmdline_user_args():
		if index == 0:
			if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
				var preview_steps := [
					Vector2(61.4, 70.2),
					Vector2(61.9, 70.6),
					Vector2(62.2, 71.1),
					Vector2(62.7, 71.4),
					Vector2(63.1, 71.8),
					Vector2(63.6, 72.1),
				]
				for s_i in preview_steps.size():
					central_courtyard.stamp_courtyard_footprint(preview_steps[s_i], 0.95, s_i % 2 == 0, 0.036)
			review_camera.position = Vector3(61.5, 10.6, 71.8)
			review_camera.look_at(Vector3(66.2, 3.45, 66.2))
			review_camera.fov = 58.0
		else:
			review_camera.position = Vector3(59.8, 4.45, 70.2)
			review_camera.look_at(Vector3(64.8, 3.42, 68.5))
			review_camera.fov = 52.0
		review_camera.make_current()
		return
	if index == 0:
		review_camera.position = Vector3(94.0, 23.0, 92.0)
		review_camera.look_at(Vector3(58.0, 4.5, 58.0))
		review_camera.fov = 52.0
	else:
		var spawn := _player_spawn()
		var cam_x := spawn.x + 3.8
		var cam_z := spawn.y + 4.8
		var cam_y := maxf(2.3, _ground_height(Vector2(cam_x, cam_z)) + 1.8)
		review_camera.position = Vector3(cam_x, cam_y, cam_z)
		review_camera.look_at(Vector3(spawn.x, 1.0, spawn.y))
		review_camera.fov = 54.0
	review_camera.make_current()


func _place_review_player() -> void:
	_place_player(_player_spawn())


func _process(delta: float) -> void:
	super._process(delta)
	_update_offshore_return(delta)
	_update_footprint_surface()


func _update_offshore_return(delta: float) -> void:
	if player == null:
		return
	var feet_y := player.global_position.y
	if simulation.tide - feet_y <= OFFSHORE_RETURN_DEPTH:
		_time_in_deep_water = 0.0
		return
	_time_in_deep_water += delta
	if _time_in_deep_water >= OFFSHORE_RETURN_DELAY or feet_y < -OFFSHORE_DEPTH - 0.45:
		_time_in_deep_water = 0.0
		player.reset_to_respawn()
