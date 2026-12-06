extends Node3D

const WATER_CELLS := 256
const CELL_SIZE := 0.08
const SIZE := WATER_CELLS * CELL_SIZE
const WALK_MIN := Vector2(2.3, 4.7)
const WALK_MAX := Vector2(18.0, 16.5)
const WALK_LIMIT_LAYER := 8
const WATER_CONTACT_LIMIT := 12
const WATER_CONTACT_LIFETIME := 3.0
const WATER_CONTACT_REACH := 5.0
const PLAYER_SCENE := preload("res://scenes/characters/world_lumine.tscn")
const WORLD_CONTROLLER := preload("res://scripts/world_character_controller.gd")
const ESCAPE_MENU := preload("res://scripts/island/island_escape_menu.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const WETNESS := preload("res://scripts/characters/character_wetness.gd")
const SKY_PANORAMA := preload("res://assets/environment/sky/acg_summer_panorama_v3.png")
const SKY_YAW := 0.07
const CAMERA_PRESETS := [
	[Vector3(14.5, 4.15, 13.0), Vector3(4.4, -1.9, -9.0), 68.0],
	[Vector3(12.8, 1.47, 9.9), Vector3(11.1, 0.10, -10.0), 62.0],
]

var simulation: BeachSim
var shore_water: ShaderMaterial
var review_camera: Camera3D
var player: WORLD_CONTROLLER
var _escape_menu: ESCAPE_MENU
var wetness: Node
var player_ready := false
var animation_time := 0.0
var ripple_events := PackedVector4Array()
var ripple_count := 0
var capture_dir := ""
var capture_stage := 0
var capture_busy := false
var frame_samples := PackedFloat32Array()
var gpu_samples := PackedFloat32Array()
var exercise_player := false
var footsteps_detected := 0
var footprints_stamped := Vector2i.ZERO


func _ready() -> void:
	if RenderingServer.get_rendering_device() == null:
		push_error("The cove requires Forward+ with a rendering device.")
		get_tree().quit(1)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture="):
			capture_dir = argument.trim_prefix("--capture=")
		elif argument == "--exercise-player":
			exercise_player = true
	Engine.max_fps = 60
	ripple_events.resize(WATER_CONTACT_LIMIT)
	_build_lighting()
	_build_coast()
	_build_scenery()
	_build_player()
	_escape_menu = ESCAPE_MENU.new()
	_escape_menu.name = "IslandEscapeMenu"
	add_child(_escape_menu)
	_escape_menu.bind(player)
	review_camera = get_node_or_null("Views/ReviewCamera") as Camera3D
	if review_camera == null:
		review_camera = Camera3D.new()
		review_camera.far = 420.0
		review_camera.near = 0.06
		add_child(review_camera)
	if not capture_dir.is_empty():
		_set_review_camera(0)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func _scene_section(path: NodePath) -> Node3D:
	var section := get_node_or_null(path) as Node3D
	return section if section != null else self


func _build_lighting() -> void:
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/render/summer_sky.gdshader")
	sky_material.set_shader_parameter("panorama", SKY_PANORAMA)
	sky_material.set_shader_parameter("yaw", SKY_YAW)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d6e6ff")
	environment.ambient_light_energy = 0.48
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.fog_enabled = true
	environment.fog_light_color = Color("#b2def4")
	environment.fog_density = 0.002
	environment.fog_sky_affect = 0.0
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_light := WorldEnvironment.new()
	world_light.name = "WorldEnvironment"
	world_light.environment = environment
	var lighting := _scene_section("Lighting")
	lighting.add_child(world_light)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-47.0, 143.0, 0.0)
	sun.light_color = Color("#fff6e8")
	sun.light_energy = 0.99
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 42.0
	sun.shadow_blur = 1.5
	lighting.add_child(sun)


func _setup_simulation() -> void:
	simulation = BeachSim.new()
	simulation.nw = WATER_CELLS
	simulation.dxw = CELL_SIZE
	simulation.dt = 0.0028
	simulation.relax_cells = 25
	simulation.max_substeps = 12
	simulation.flags = BeachSim.FLAG_SEA | BeachSim.FLAG_INFILTRATION
	simulation.foam_particle_rate = 4.25
	simulation.thermal_iterations = 0
	simulation.waves = _incident_waves()
	simulation.setup(Scenario.build(WATER_CELLS * 2, CELL_SIZE * 0.5, "cove"), 0.0, 8.5)


func _build_coast() -> void:
	_setup_simulation()
	var world_size := simulation.nw * simulation.dxw
	var water_cell := simulation.dxw
	var grain := _noise_texture(FastNoiseLite.TYPE_VALUE, 0.105, 256, false)
	var ripple := _noise_texture(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.025, 256, true)
	var cells := _noise_texture(FastNoiseLite.TYPE_CELLULAR, 0.038, 256, false)
	var sand_palette := {
		"grain_tex": grain, "cell_tex": cells, "size": world_size,
		"sand_grain_normal": preload("res://assets/environment/beach_sand/sand_03/sand_03_nor_gl_2k.png"),
		"sand_ripple_normal": preload("res://assets/environment/beach_sand/aerial_beach_01/aerial_beach_01_nor_gl_2k.png"),
		"dry_color": Color("#f8e5c6"), "damp_color": Color("#e5c7a1"), "wet_color": Color("#cbaa86"),
	}
	var sand := _material(preload("res://shaders/render/terrain.gdshader"), sand_palette.merged({
		"sand_tex": simulation.sand_tex, "water_tex": simulation.water_tex,
		"bed_tex": simulation.bed_tex, "fx_tex": simulation.fx_tex,
		"foam_tex": simulation.foam_tex, "caustic_tex": simulation.caustic_tex,
		"footprint_tex": simulation.footprint_tex,
		"lace_tex": cells, "texel": water_cell * 0.5,
		"footprint_texel": water_cell / simulation.footprint_subdivisions,
		"caustic_strength": 1.08, "caustic_falloff": 2.05,
	}))
	_build_ground(sand, sand_palette)

	var water_palette := {
		"size": world_size, "ripple_tex": ripple,
		"edge_color": Color("#a6f3db"), "turquoise": Color("#27c5ba"),
		"mid_blue": Color("#148cba"), "deep_blue": Color("#1154a6"),
		"sky_horizon": Color("#a5d9fb"), "sky_zenith": Color("#529de7"),
		"absorption": Vector3(3.2, 1.05, 0.65), "water_tint": Vector3(0.92, 1.04, 1.09),
		"shallow_body": 0.045, "max_reflection": 0.45,
	}
	var environment: Environment = _scene_section("Lighting").get_node("WorldEnvironment").environment
	shore_water = _material(preload("res://shaders/render/water.gdshader"), water_palette.merged({
		"water_tex": simulation.water_tex, "bed_tex": simulation.bed_tex, "fx_tex": simulation.fx_tex,
		"foam_tex": simulation.foam_tex, "grain_tex": grain, "texel": water_cell,
		"refraction": 0.029, "line_px": 1.25, "ripple_strength": 0.13,
		"offshore_depth": simulation.offshore_depth,
		"waves": PackedVector4Array(simulation.waves),
		"water_fog_color": environment.fog_light_color, "water_fog_energy": environment.fog_light_energy,
		"water_fog_density": environment.fog_density if environment.fog_enabled else 0.0,
	}))
	_configure_water_material()
	_build_water_surface()


func _configure_water_material() -> void:
	pass


func _build_ground(sand: ShaderMaterial, sand_palette: Dictionary) -> void:
	var center := Vector3(SIZE * 0.5, 0.0, SIZE * 0.5)
	_build_sand_surface(sand)
	_build_sand_collision()
	var outer_ground := _material(preload("res://shaders/render/terrain_outer.gdshader"), sand_palette.merged({"cove": true}))
	_surface(245.76, 480, center, outer_ground, false)


func _build_scenery() -> void:
	var scenery := preload("res://scripts/cove_scenery.gd").new()
	add_child(scenery)
	scenery.build(simulation.caustic_tex)


func _incident_waves() -> Array[Vector4]:
	# Four frequency bins sampled from a JONSWAP spectrum around a 4.7 s peak.
	# Feed identical phases to the open sea mesh and to the solver boundary.
	var periods := [6.2, 5.05, 4.45, 3.35]
	var peaks := [0.25, 0.4, 1.85, 3.15]
	var directions := [-0.16, -0.04, 0.09, 0.23]
	var variance := PackedFloat32Array()
	var total := 0.0
	var peak_frequency := 1.0 / 4.7
	for period: float in periods:
		var f := 1.0 / period
		var sigma := 0.07 if f <= peak_frequency else 0.09
		var peak := exp(-0.5 * pow((f - peak_frequency) / (sigma * peak_frequency), 2.0))
		var energy := pow(f, -5.0) * exp(-1.25 * pow(peak_frequency / f, 4.0)) * pow(3.3, peak)
		variance.append(energy)
		total += energy
	var waves: Array[Vector4] = []
	for index in periods.size():
		waves.append(Vector4(0.105 * sqrt(variance[index] / total), periods[index], peaks[index], directions[index]))
	return waves


func _noise_texture(kind: int, frequency: float, pixels: int, as_normal: bool) -> NoiseTexture2D:
	var source := FastNoiseLite.new()
	source.noise_type = kind
	source.frequency = frequency
	source.fractal_octaves = 3
	if kind == FastNoiseLite.TYPE_CELLULAR:
		source.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		source.fractal_type = FastNoiseLite.FRACTAL_NONE
	var texture := NoiseTexture2D.new()
	texture.width = pixels
	texture.height = pixels
	texture.seamless = true
	texture.generate_mipmaps = true
	texture.as_normal_map = as_normal
	texture.bump_strength = 4.4
	texture.noise = source
	return texture


func _material(shader: Shader, params: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for key in params:
		material.set_shader_parameter(key, params[key])
	return material


func _surface(width: float, cells: int, origin: Vector3, material: ShaderMaterial, shadows: bool) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, width)
	plane.subdivide_width = cells - 1
	plane.subdivide_depth = cells - 1
	var surface := MeshInstance3D.new()
	surface.mesh = plane
	surface.material_override = material
	surface.position = origin
	surface.custom_aabb = AABB(Vector3(-width * 0.5, -9.0, -width * 0.5), Vector3(width, 18.0, width))
	if not shadows:
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)


func _build_sand_surface(material: ShaderMaterial) -> void:
	var x := _sand_axis(WALK_MIN.x, WALK_MAX.x)
	var z := _sand_axis(WALK_MIN.y, WALK_MAX.y)
	var terrain := MeshInstance3D.new()
	terrain.mesh = _grid_surface(x, z, true)
	terrain.material_override = material
	terrain.custom_aabb = AABB(Vector3(0.0, -2.0, 0.0), Vector3(SIZE, 4.0, SIZE))
	add_child(terrain)


func _sand_axis(walk_min: float, walk_max: float) -> PackedFloat32Array:
	# The walkable area has the same 2 cm spacing as the footprint field.
	var coordinates := PackedFloat32Array()
	for index in WATER_CELLS:
		var start := index * CELL_SIZE
		coordinates.append(start)
		if start >= walk_min - 0.64 and start <= walk_max + 0.64:
			for subcell in range(1, 4):
				coordinates.append(start + subcell * CELL_SIZE * 0.25)
	coordinates.append(SIZE)
	return coordinates


func _build_water_surface() -> void:
	# One mesh crosses the solver boundary. Dense samples cover the beach, and
	# the grid grows gradually coarser toward the horizon.
	var before := PackedFloat32Array()
	var after := PackedFloat32Array()
	var spacing := simulation.dxw
	var sea_size := simulation.nw * spacing
	var collar := ceili(3.0 / spacing)
	var offset := (collar + 1) * spacing
	while offset < 440.0:
		before.append(-offset)
		after.append(sea_size + offset)
		spacing = minf(spacing * 1.20, 8.0)
		offset += spacing
	before.reverse()
	var coordinates := before
	for i in range(-collar, simulation.nw + collar + 1):
		coordinates.append(i * simulation.dxw)
	coordinates.append_array(after)
	var water := MeshInstance3D.new()
	water.mesh = _grid_surface(coordinates, coordinates, false)
	water.material_override = shore_water
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.name = "ContinuousSea"
	water.custom_aabb = AABB(Vector3(-450, -3, -450), Vector3(sea_size + 900.0, 6, sea_size + 900.0))
	_scene_section("Ocean").add_child(water)


func _grid_surface(xs: PackedFloat32Array, zs: PackedFloat32Array, with_normals: bool, sand_height := false) -> ArrayMesh:
	var width := xs.size()
	var depth := zs.size()
	var vertices := PackedVector3Array()
	vertices.resize(width * depth)
	var indices := PackedInt32Array()
	indices.resize((width - 1) * (depth - 1) * 6)
	for z in depth:
		for x in width:
			var point := Vector3(xs[x], 0.0, zs[z])
			if sand_height:
				var in_cove := point.x >= 0.0 and point.x <= SIZE and point.z >= 0.0 and point.z <= SIZE
				point.y = Scenario.cove_height(point.x, point.z) if in_cove else Scenario.outer_height(point.x, point.z)
			vertices[z * width + x] = point
	for z in depth - 1:
		for x in width - 1:
			var vertex := z * width + x
			var face := (z * (width - 1) + x) * 6
			indices[face] = vertex
			indices[face + 1] = vertex + 1
			indices[face + 2] = vertex + width
			indices[face + 3] = vertex + 1
			indices[face + 4] = vertex + width + 1
			indices[face + 5] = vertex + width
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	if with_normals:
		var normals := PackedVector3Array()
		normals.resize(vertices.size())
		normals.fill(Vector3.UP)
		arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_sand_collision() -> void:
	var coordinates := PackedFloat32Array()
	# Extend the floor into the surrounding terrain for the 10 m camera arm.
	var margin := ceili(10.0 / (CELL_SIZE * 2.0)) * 2
	for index in range(-margin, WATER_CELLS + margin + 1, 2):
		coordinates.append(index * CELL_SIZE)
	var ground := StaticBody3D.new()
	ground.name = "SandFloor"
	ground.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = _grid_surface(coordinates, coordinates, false, true).create_trimesh_shape()
	ground.add_child(shape)
	add_child(ground)

	# Use body-only collision to keep the former play area limits.
	var boundary := StaticBody3D.new()
	boundary.name = "PlayAreaBoundary"
	boundary.collision_layer = WALK_LIMIT_LAYER
	boundary.collision_mask = 0
	var center := (WALK_MIN + WALK_MAX) * 0.5
	var span := WALK_MAX - WALK_MIN
	var offset := 0.74 # 0.24 m capsule radius + half the 1 m wall thickness.
	for wall in [
		[Vector3(WALK_MIN.x - offset, 0.0, center.y), Vector3(1.0, 12.0, span.y + 4.0)],
		[Vector3(WALK_MAX.x + offset, 0.0, center.y), Vector3(1.0, 12.0, span.y + 4.0)],
		[Vector3(center.x, 0.0, WALK_MIN.y - offset), Vector3(span.x + 4.0, 12.0, 1.0)],
		[Vector3(center.x, 0.0, WALK_MAX.y + offset), Vector3(span.x + 4.0, 12.0, 1.0)],
	]:
		var box := BoxShape3D.new()
		box.size = wall[1]
		var collider := CollisionShape3D.new()
		collider.position = wall[0]
		collider.shape = box
		boundary.add_child(collider)
	add_child(boundary)


func _build_player() -> void:
	player = PLAYER_SCENE.instantiate() as WORLD_CONTROLLER
	_scene_section("Gameplay").add_child(player)
	_place_player(_player_spawn())
	player.actor.foot_planted.connect(_on_foot_planted)
	player.landed.connect(_on_player_landed)
	player.camera.make_current()
	player.automation_enabled = exercise_player
	if exercise_player:
		player.test_move = Vector2(0.0, -1.0)
	_bind_player_materials()


func _bind_player_materials() -> void:
	var character := player.actor.character
	var report := MTOON.apply(character, "lumine")
	var variants := {}
	var standard_surfaces := 0
	for surface in report.surfaces:
		var key: String = surface.get("target_shader", "")
		variants[key] = int(variants.get(key, 0)) + 1
	for mesh: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		for index in mesh.mesh.get_surface_count() if mesh.mesh != null else 0:
			if mesh.get_active_material(index) is StandardMaterial3D:
				standard_surfaces += 1
	print("Lumine MToon: %d surfaces, %d skipped, %d StandardMaterial3D. %s" % [
		report.converted, report.skipped.size(), standard_surfaces, variants,
	])
	player_ready = player.actor.animation_player != null and int(report.converted) > 0 and standard_surfaces == 0
	wetness = WETNESS.new()
	wetness.water_surface = _mean_water_level
	player.add_child(wetness)
	wetness.bind(player, character)
	player.respawned.connect(wetness.reset)


func _mean_water_level(_point: Vector3) -> float:
	return simulation.tide


func _player_spawn() -> Vector2:
	return Vector2(10.3, 9.8)


func _ground_height(point: Vector2) -> float:
	return Scenario.cove_height(point.x, point.y)


func _place_player(point: Vector2, heading := 0.0) -> void:
	var elevation := _ground_height(point)
	player.set_spawn(Vector3(point.x, elevation + 0.01, point.y), heading)


func _set_review_camera(index: int) -> void:
	var shot: Array = CAMERA_PRESETS[index]
	review_camera.position = shot[0]
	review_camera.look_at(shot[1])
	review_camera.fov = shot[2]
	review_camera.make_current()


func _place_review_player() -> void:
	_place_player(Vector2(11.3, 6.75), 0.56 - PI)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		player.camera.make_current()
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _set_review_camera(0)
			KEY_2: _set_review_camera(1)
			KEY_3: player.camera.make_current()


func _on_foot_planted(point: Vector2, yaw: float, left: bool, running: bool) -> void:
	var water_depth := _contact_water_depth(point)
	if water_depth < 0.085 and _allows_footprints(point):
		_stamp_footprint(point, yaw, left, _footprint_depth(running))
		footprints_stamped[int(not left)] += 1
		if exercise_player:
			print("Sand footprint ", "L" if left else "R", " at ", point)
	if water_depth > 0.014:
		footsteps_detected += 1
		_add_water_contact(point, water_depth, 0.036 if running else 0.024)
		if exercise_player:
			print("Wading ripple at ", point)


func _on_player_landed(impact_speed: float) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	var depth := _contact_water_depth(point)
	if depth > 0.014:
		_add_water_contact(point, depth, lerpf(0.040, 0.053, smoothstep(2.0, 7.0, impact_speed)))


func _contact_water_depth(point: Vector2) -> float:
	var depth := simulation.pick_depth(point.x, point.y)
	return maxf(simulation.tide - _ground_height(point), 0.0) if is_nan(depth) else depth


func _allows_footprints(_point: Vector2) -> bool:
	return true


func _footprint_depth(running: bool) -> float:
	return 0.021 if running else 0.017


func _stamp_footprint(point: Vector2, yaw: float, left: bool, depth: float) -> void:
	simulation.stamp_footprint(point, yaw, left, depth)


func _add_water_contact(point: Vector2, depth: float, amplitude: float) -> void:
	ripple_count = mini(ripple_count + 1, WATER_CONTACT_LIMIT)
	for index in range(ripple_count - 1, 0, -1):
		ripple_events[index] = ripple_events[index - 1]
	var depth_weight := lerpf(0.22, 1.0, smoothstep(0.014, 0.12, depth))
	ripple_events[0] = Vector4(point.x, point.y, animation_time, amplitude * depth_weight)
	shore_water.set_shader_parameter("water_contacts", ripple_events)
	_update_water_contact_bounds()


func _update_water_contact_bounds() -> void:
	shore_water.set_shader_parameter("water_contact_count", ripple_count)
	if ripple_count == 0:
		return
	var bounds := Rect2(Vector2(ripple_events[0].x, ripple_events[0].y), Vector2.ZERO)
	for index in range(1, ripple_count):
		bounds = bounds.expand(Vector2(ripple_events[index].x, ripple_events[index].y))
	bounds = bounds.grow(WATER_CONTACT_REACH)
	shore_water.set_shader_parameter("water_contact_bounds", Vector4(bounds.position.x, bounds.position.y, bounds.end.x, bounds.end.y))


func _process(delta: float) -> void:
	if simulation == null:
		return
	var frame_delta := minf(delta, 0.04)
	animation_time += frame_delta
	var previous_count := ripple_count
	while ripple_count > 0 and animation_time - ripple_events[ripple_count - 1].z >= WATER_CONTACT_LIFETIME:
		ripple_count -= 1
	if ripple_count != previous_count:
		_update_water_contact_bounds()
	RenderingServer.global_shader_parameter_set("anim_time", animation_time)
	simulation.update_caustics(animation_time)
	shore_water.set_shader_parameter("sim_time", simulation.sim_time)
	shore_water.set_shader_parameter("ramp", clampf(simulation.sim_time / simulation.wave_ramp, 0.0, 1.0))
	simulation.step(frame_delta)
	if exercise_player and animation_time >= 4.1:
		player.test_move = Vector2.ZERO
	if capture_dir.is_empty():
		return
	if animation_time > 3.0:
		frame_samples.append(delta * 1000.0)
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		if gpu_ms > 0.0:
			gpu_samples.append(gpu_ms)
	if not capture_busy and animation_time > (5.5 if capture_stage == 0 else 6.4):
		_capture()


func _capture() -> void:
	capture_busy = true
	await RenderingServer.frame_post_draw
	var filename := "01-cove.png" if capture_stage == 0 else "02-waterline.png"
	var frame := get_viewport().get_texture().get_image()
	var status := frame.save_png(capture_dir.path_join(filename))
	print("Capture ", filename, " ", frame.get_size(), " status=", status)
	if capture_stage == 0:
		capture_stage = 1
		_set_review_camera(1)
		if not exercise_player:
			_place_review_player()
		capture_busy = false
		return
	frame_samples.sort()
	gpu_samples.sort()
	var p95_frame := frame_samples[int((frame_samples.size() - 1) * 0.95)] if not frame_samples.is_empty() else 0.0
	var p95_gpu := gpu_samples[int((gpu_samples.size() - 1) * 0.95)] if not gpu_samples.is_empty() else 0.0
	print("Review performance: %d frames, p95 frame %.2f ms, p95 viewport GPU %.2f ms." % [
		frame_samples.size(), p95_frame, p95_gpu,
	])
	var exercised := true
	if exercise_player:
		var metrics: Dictionary = wetness.metrics() if wetness != null else {}
		exercised = footprints_stamped.x > 0 and footprints_stamped.y > 0
		exercised = exercised and footsteps_detected > 0 and float(metrics.get("max_wetness", 0.0)) > 0.0
		print("Wading verification: %s footprints L/R, %d ripples, wetness %.2f, %d wet shader surfaces." % [
			footprints_stamped, footsteps_detected, metrics.get("max_wetness", 0.0), metrics.get("materials", 0),
		])
	get_tree().quit(0 if status == OK and player_ready and exercised else 1)


func _exit_tree() -> void:
	if simulation != null:
		RenderingServer.call_on_render_thread(simulation.free_rt)
