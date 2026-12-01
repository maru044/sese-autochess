extends "res://scripts/cove.gd"
## Blender-authored graybox with an open shallow-water domain on all four sides.

const ISLAND_BED := "res://assets/island/island_bed.f32"
const ISLAND_CELLS := 512
const ISLAND_CELL := 0.16
const ISLAND_SIZE := ISLAND_CELLS * ISLAND_CELL
const ISLAND_CENTER := ISLAND_SIZE * 0.5
const GROUND_SAMPLES := ISLAND_CELLS * 2
const TERRAIN_GRID_CELLS := 256 # Blender export grid from tools/build_island.py.
const TERRAIN_GRID_STEP := ISLAND_SIZE / TERRAIN_GRID_CELLS
const FOOTPRINT_SURFACE_CELLS := 20 # Coarse cells across the detailed surface.
const FOOTPRINT_SURFACE_SIZE := FOOTPRINT_SURFACE_CELLS * TERRAIN_GRID_STEP
const OFFSHORE_DEPTH := 1.75
const OFFSHORE_RETURN_DEPTH := 1.55
const OFFSHORE_RETURN_DELAY := 0.65
const REEF_SHADER := preload("res://shaders/render/limestone.gdshader")
const ISLAND_VEGETATION := preload("res://scripts/island_vegetation.gd")
const SAND_GRAINS := preload("res://scripts/characters/sand_grains.gd")

var ground_samples: PackedFloat32Array
var footprint_surface: MeshInstance3D
var island_sand_material: ShaderMaterial
var _time_in_deep_water := 0.0
@onready var island_model: Node3D = $Landscape/IslandGeometry
@onready var vegetation: ISLAND_VEGETATION = $Landscape/Vegetation
@onready var sunroom: Node3D = $Landscape/Structures/Sunroom
@onready var sunroom_surfaces: StaticBody3D = $Landscape/Structures/Sunroom/SolidSurfaces
@onready var sand_grains: SAND_GRAINS = $Gameplay/SandGrains


func _ready() -> void:
	ground_samples = FileAccess.get_file_as_bytes(ISLAND_BED).to_float32_array()
	if ground_samples.size() != GROUND_SAMPLES * GROUND_SAMPLES or island_model == null:
		push_error("Missing Blender island geometry or baked seabed.")
		get_tree().quit(1)
		return
	super._ready()
	if player != null:
		player.braked.connect(_on_player_braked)
		player.water_surface = _mean_water_level
		player.actor.enable_sand_foot_contact(player)
		player.respawned.connect(player.actor.sand_foot_contact.clear_footprints)
	_update_footprint_surface()


func _setup_simulation() -> void:
	simulation = BeachSim.new()
	simulation.nw = ISLAND_CELLS
	simulation.dxw = ISLAND_CELL
	simulation.dt = 0.005
	simulation.max_substeps = 8
	simulation.offshore_depth = OFFSHORE_DEPTH
	# Finish the visual handoff inside the absorbing band, offshore of the slopes.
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
	# The screen-reading sea is composed before ordinary alpha-blended glass.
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
	sand.set_shader_parameter("ivory_shore_region", Vector4(37.6, 22.5, 8.6, 6.6))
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


func _build_footprint_surface(terrain: MeshInstance3D, sand: ShaderMaterial) -> void:
	# Keep the detailed triangles on the exported terrain's exact planes at the seam.
	var side := TERRAIN_GRID_CELLS + 1
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	for surface in terrain.mesh.get_surface_count():
		var vertices: PackedVector3Array = terrain.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var world := terrain.global_transform * vertex
			var cell := Vector2i((Vector2(world.x, world.z) / TERRAIN_GRID_STEP).round())
			heights[cell.y * side + cell.x] = world.y
	var height_image := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	island_sand_material = sand
	sand.set_shader_parameter("island_vertex_heights", ImageTexture.create_from_image(height_image))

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
	vegetation.build(_ground_height, ISLAND_SIZE, island_sand_material)


func _player_spawn() -> Vector2:
	var marker: Marker3D = sunroom.get_node("ShoreSpawn")
	return Vector2(marker.global_position.x, marker.global_position.z)


func _ground_height(point: Vector2) -> float:
	var texels := GROUND_SAMPLES - 1
	var uv := (point / ISLAND_SIZE * GROUND_SAMPLES - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2.ONE * texels)
	var cell := Vector2i(uv.floor()).min(Vector2i.ONE * (texels - 1))
	var fraction := uv - Vector2(cell)
	var top := cell.y * GROUND_SAMPLES + cell.x
	return lerpf(lerpf(ground_samples[top], ground_samples[top + 1], fraction.x),
		lerpf(ground_samples[top + GROUND_SAMPLES], ground_samples[top + GROUND_SAMPLES + 1], fraction.x), fraction.y)


func _allows_footprints(point: Vector2) -> bool:
	return _ground_height(point) < 0.90 and vegetation.coverage_at(point) < 0.40


func _footprint_depth(running: bool) -> float:
	return 0.036 if running else 0.030


func _stamp_footprint(point: Vector2, yaw: float, left: bool, depth: float) -> void:
	super._stamp_footprint(point, yaw, left, depth)
	player.actor.sand_foot_contact.mark_footprint(int(not left), point, depth)


func _mean_water_level(point: Vector3) -> float:
	var depth := simulation.pick_depth(point.x, point.z)
	if is_nan(depth):
		return simulation.tide
	return _ground_height(Vector2(point.x, point.z)) + depth if depth > 0.002 else -10000.0


func _on_foot_planted(point: Vector2, yaw: float, left: bool, running: bool) -> void:
	if not _on_sunroom_surface():
		super._on_foot_planted(point, yaw, left, running)
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		_emit_sand_grains(point, trailing, 0.65 if running else 0.22, 8 if running else 3)


func _on_player_landed(impact_speed: float) -> void:
	if not _on_sunroom_surface():
		super._on_player_landed(impact_speed)
		var point := Vector2(player.global_position.x, player.global_position.z)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		_emit_sand_grains(point, Vector2.ZERO, strength, roundi(lerpf(3.0, 12.0, strength)))


func _on_player_braked(travel: Vector2) -> void:
	if not _on_sunroom_surface():
		var point := Vector2(player.global_position.x, player.global_position.z)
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


func _on_sunroom_surface() -> bool:
	var feet := player.global_position
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.08,
		feet - Vector3.UP * 0.12, player.collision_mask, [player.get_rid()])
	var support := get_world_3d().direct_space_state.intersect_ray(query)
	return support.get("collider") == sunroom_surfaces


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_4:
			_show_sunroom("Exterior", 44.0)
		elif event.keycode == KEY_5:
			_show_sunroom("Interior", 50.0)
		elif event.keycode == KEY_6:
			_show_sunroom("Shower", 54.0)
		elif event.keycode == KEY_7:
			var amount: float = island_sand_material.get_shader_parameter("ivory_shore_amount")
			island_sand_material.set_shader_parameter("ivory_shore_amount", 1.0 - amount)
	super._unhandled_input(event)


func _show_sunroom(view: String, fov: float) -> void:
	var views := sunroom.get_node("ReviewViews")
	var eye: Marker3D = views.get_node(view)
	var aim: Marker3D = views.get_node(view + "Aim")
	review_camera.global_position = eye.global_position
	review_camera.look_at(aim.global_position)
	review_camera.fov = fov
	review_camera.make_current()


func _set_review_camera(index: int) -> void:
	if index == 0:
		review_camera.position = Vector3(69, 50, 7)
		review_camera.look_at(Vector3(ISLAND_CENTER, 0.0, ISLAND_CENTER))
		review_camera.fov = 61.0
	else:
		var spawn := _player_spawn()
		review_camera.position = Vector3(spawn.x + 6.2, 3.0, spawn.y + 0.5)
		review_camera.look_at(Vector3(spawn.x - 4.5, -0.3, spawn.y - 5.0))
		review_camera.fov = 58.0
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
	# A drop below the modeled seabed still returns the player immediately.
	if _time_in_deep_water >= OFFSHORE_RETURN_DELAY or feet_y < -OFFSHORE_DEPTH - 0.45:
		_time_in_deep_water = 0.0
		player.reset_to_respawn()
