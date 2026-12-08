extends RefCounted
## Runtime lighting and water for the B1 geometry authored in Blender.

const WATER_SHADER := preload("res://shaders/render/b1_spa_water.gdshader")
const STONE_SHADER := preload("res://shaders/render/b1_spa_pool_stone.gdshader")
const CAUSTICS := preload("res://assets/clover_island/b1_spa_caustics.png")
const SURFACE_NORMAL := preload("res://assets/clover_island/b1_spa_surface_normal.tres")
const SURFACE_COLOR := preload("res://assets/clover_island/b1_spa_surface_color.png")
const CEILING_FIXTURES := preload("res://assets/clover_island/b1_spa_ceiling_fixtures.glb")
const FLOATING_DUCKS := preload("res://assets/clover_island/b1_spa_floating_ducks.glb")
const BASIN := "B1_Spa_Basin_And_Submerged_Seat"
const CONTACT_LIMIT := 8
const CONTACT_LIFETIME := 1.8
const CONTACT_REACH := 2.05
const SPA_DAYLIGHT_RECEIVER_LAYER := 8
const COVE_FOLD_RECEIVER_LAYER := 9
const RECEIVER_LAYER := 20
const SEASIDE_RECEIVER_LAYER := 18
const CEILING_RECEIVER_LAYER := 13
const MASK_SIZE := 192
const SEA_MASK_SIZE := 768
const TREAD_LEVEL_EPSILON := 0.001
const POOL_STEPS := "10_B1PoolSteps"
const CENTER := Vector3(15.0, 0.0, 15.0)
const POD_ANGLES := [246.5, 262.0, 278.0, 294.0]
const WARM := Color(1.0, 0.83, 0.66)
const CEILING_WARM := Color(1.0, 0.90, 0.77)

var _water_material: ShaderMaterial
var _contacts := PackedVector4Array()
var _contact_count := 0
var _duck_rest_poses: Dictionary[MeshInstance3D, Transform3D] = {}
var _duck_layout: Node3D


static func is_non_colliding_detail(mesh_name: String) -> bool:
	return (mesh_name in [
		"B1_Spa_WaterSurface", "B1_Spa_Pod_Water_Columns", "B1_Spa_Fixture_Opal",
		"B1_Spa_Concealed_Amber", "B1_Spa_Champagne_Profiles",
		"B1_Spa_Stair_Limestone_Treads", "B1_Spa_Planter_Pebbles", "B1_Spa_Reef_Soffit_Closure",
	] or mesh_name.begins_with("B1_Spa_Plant_") or mesh_name.begins_with("B1_Spa_Ceiling_")
		or mesh_name.begins_with("B1_Spa_Float_Duck_"))


func configure(pavilion: Node3D, sea: ShaderMaterial) -> MeshInstance3D:
	if pavilion == null:
		return null
	var pool := pavilion.find_child("B1_Spa_WaterSurface", true, false) as MeshInstance3D
	if pool == null:
		return null
	_water_material = ShaderMaterial.new()
	_water_material.shader = WATER_SHADER
	_water_material.set_shader_parameter("surface_normal_tex", SURFACE_NORMAL)
	_water_material.set_shader_parameter("surface_color_tex", SURFACE_COLOR)
	_water_material.set_shader_parameter("sky_panorama", sea.get_shader_parameter("sky_panorama"))
	_water_material.set_shader_parameter("sky_yaw", sea.get_shader_parameter("sky_yaw"))
	_water_material.set_shader_parameter("pool_contact_lifetime", CONTACT_LIFETIME)
	_water_material.set_shader_parameter("pool_contact_count", 0)
	_contacts.resize(CONTACT_LIMIT)
	var world_center := pavilion.to_global(CENTER)
	var pool_center := Vector2(world_center.x, world_center.z)
	_water_material.set_shader_parameter("pool_center", pool_center)
	pool.material_override = _water_material
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var box := pool.global_transform * pool.get_aabb()
	var pool_bounds := Rect2(Vector2(box.position.x, box.position.z), Vector2(box.size.x, box.size.z))
	var pool_faces := pool.global_transform * pool.mesh.get_faces()
	var pool_mask := Image.create_empty(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_L8)
	_rasterize_footprint(pool_mask, pool_bounds, pool_faces)
	pool.set_meta("spa_water_mask", pool_mask)
	pool.set_meta("spa_water_bounds", pool_bounds)

	var sea_bounds := pool_bounds
	var sea_mask := pool_mask
	var steps := pavilion.find_child(POOL_STEPS, true, false) as MeshInstance3D
	var basin := pavilion.find_child(BASIN, true, false) as MeshInstance3D
	var water_height := box.get_center().y
	_configure_pool_stone(basin, pool_center, water_height)
	_configure_pool_stone(steps, pool_center, water_height)
	if steps != null:
		var tread := _lowest_tread(steps, water_height)
		if not tread.is_empty():
			for vertex in tread:
				sea_bounds = sea_bounds.expand(Vector2(vertex.x, vertex.z))
			sea_mask = Image.create_empty(SEA_MASK_SIZE, SEA_MASK_SIZE, false, Image.FORMAT_L8)
			_rasterize_footprint(sea_mask, sea_bounds, pool_faces)
			# Cover the tread edge conservatively when the ocean samples the nearest mask texel.
			_rasterize_footprint(sea_mask, sea_bounds, tread, 1)
	sea.set_shader_parameter("spa_water_mask", ImageTexture.create_from_image(sea_mask))
	sea.set_shader_parameter("spa_water_bounds", Vector4(sea_bounds.position.x, sea_bounds.position.y, sea_bounds.size.x, sea_bounds.size.y))

	for mesh: MeshInstance3D in pavilion.find_children("*", "MeshInstance3D", true, false):
		var mesh_name := String(mesh.name)
		if mesh_name.begins_with("B1_Spa_") or mesh_name in ["02_TeakDeck", "02_TeakDeck_B1_Spa", POOL_STEPS]:
			mesh.set_layer_mask_value(RECEIVER_LAYER, true)

	var lighting := Node3D.new()
	lighting.name = "B1SpaIndirectLighting"
	pavilion.add_child(lighting)
	_configure_ceiling(pavilion, lighting)
	_configure_seaside_fill(pavilion, lighting)
	for angle: float in POD_ANGLES:
		_wash(lighting, _polar(angle, 8.45, 2.79), _polar(angle, 7.64, 1.74),
			Vector2(0.72, 0.35), 0.43, 1.83)
	_wash(lighting, _polar(225.0, 8.34, 3.605), _polar(226.0, 8.85, 1.94),
		Vector2(1.28, 0.36), 0.76, 2.40)
	_wash(lighting, _polar(317.0, 8.75, 3.31), _polar(317.0, 10.28, 1.0),
		Vector2(1.82, 0.34), 0.53, 2.91)
	_pulse_pod_opal(pavilion)
	_duck_layout = FLOATING_DUCKS.instantiate() as Node3D
	_duck_layout.name = "B1SpaFloatingDucks"
	pavilion.add_child(_duck_layout)
	for duck: MeshInstance3D in _duck_layout.find_children("B1_Spa_Float_Duck_*", "MeshInstance3D", true, false):
		_duck_rest_poses[duck] = duck.transform
	return pool


static func _configure_ceiling(pavilion: Node3D, parent: Node3D) -> void:
	var teak_soffit := pavilion.find_child("02_TeakDeck", true, false) as MeshInstance3D
	if teak_soffit != null:
		teak_soffit.set_layer_mask_value(CEILING_RECEIVER_LAYER, true)

	var ceiling := Node3D.new()
	ceiling.name = "B1SpaCeilingLighting"
	parent.add_child(ceiling)
	var fixtures := CEILING_FIXTURES.instantiate() as Node3D
	ceiling.add_child(fixtures)
	for fixture: MeshInstance3D in fixtures.find_children("*", "MeshInstance3D", true, false):
		fixture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Overlapping cove washes lift the teak, with a softer second row over the pool.
	for angle: float in [231.0, 249.0, 267.0, 285.0, 303.0, 318.0]:
		_wash(ceiling, _polar(angle, 8.43, 2.94), _polar(angle, 9.72, 3.63),
			Vector2(2.90, 0.96), 1.24, 2.77, CEILING_RECEIVER_LAYER, CEILING_WARM)
	for angle: float in [244.0, 274.0, 303.0]:
		_wash(ceiling, _polar(angle, 11.68, 2.35), _polar(angle, 12.17, 3.63),
			Vector2(4.7, 1.68), 1.22, 3.24, CEILING_RECEIVER_LAYER, CEILING_WARM)

	for marker: Node3D in fixtures.find_children("B1SpaDownlight*", "Node3D", true, false):
		var spot := SpotLight3D.new()
		spot.name = "WarmSpot"
		spot.rotation_degrees.x = -90.0
		spot.light_color = CEILING_WARM
		spot.light_energy = 0.48
		spot.light_specular = 0.0
		spot.light_volumetric_fog_energy = 0.0
		spot.light_bake_mode = Light3D.BAKE_DISABLED
		spot.light_cull_mask = 1 << (RECEIVER_LAYER - 1)
		spot.spot_range = 3.88
		spot.spot_attenuation = 1.16
		spot.spot_angle = 24.0
		marker.add_child(spot)



static func _configure_seaside_fill(pavilion: Node3D, parent: Node3D) -> void:
	# Separate the shaded room surfaces from the shared white shell. No
	# daylight fill is routed to the sea, pool water, characters or board.
	for mesh_name in ["01_WhiteShell", "02_TeakDeck_B1_Spa", "B1_Spa_Layered_Reef_Facing",
			"B1_Spa_Arched_Niches", "B1_Spa_Reef_Soffit_Closure", "B1_Spa_Stair_Limestone_Treads",
			"B1_Spa_Stair_Stone_Edge", "B1_Spa_Landing_Stone_Fascia", "B1_Spa_Furniture_Teak",
			"B1_Spa_Furniture_Linen", "B1_Spa_Furniture_Limestone"]:
		var mesh := pavilion.find_child(mesh_name, true, false) as MeshInstance3D
		if mesh != null:
			mesh.set_layer_mask_value(SEASIDE_RECEIVER_LAYER, true)
	for mesh_name in ["B1_Spa_Layered_Reef_Facing", "B1_Spa_Reef_Soffit_Closure", "B1_Spa_Arched_Niches",
			"02_TeakDeck_B1_Spa", "B1_Spa_Furniture_Teak", "B1_Spa_Furniture_Linen",
			"B1_Spa_Furniture_Limestone", "B1_Spa_Stair_Limestone_Treads", "B1_Spa_Stair_Stone_Edge"]:
		var mesh := pavilion.find_child(mesh_name, true, false) as MeshInstance3D
		if mesh != null:
			mesh.set_layer_mask_value(SPA_DAYLIGHT_RECEIVER_LAYER, true)

	var fill := _light_group(parent, "B1SeasideFill")
	var ceiling := _light_group(fill, "DaylightCeilingBounce")
	var facade := _light_group(fill, "ReefAndJoineryBounce")
	var piers := _light_group(fill, "PoolPierGrazing")
	var edge := _light_group(fill, "FoldedFasciaReturn")

	# The lower cloud-shaped bounce fields make the timber a big bright
	# surface, instead of asking bright trims to carry the whole room.
	for angle: float in [255.0, 271.0, 287.0]:
		_wash(ceiling, _polar(angle, 14.0, 1.96), _polar(angle, 13.05, 3.64),
			Vector2(4.2, 1.55), 1.48, 3.30, CEILING_RECEIVER_LAYER, Color("#fff2de"))
	_wash(ceiling, Vector3(11.85, 2.54, 24.0), Vector3(11.91, 3.64, 24.05),
		Vector2(4.85, 2.40), 1.57, 2.07, CEILING_RECEIVER_LAYER, Color("#fff8ec"), true)
	_wash(ceiling, Vector3(16.0, 2.43, 24.55), Vector3(16.1, 3.64, 24.45),
		Vector2(5.86, 2.77), 1.58, 2.11, CEILING_RECEIVER_LAYER, Color("#fff9f3"), true)
	_wash(ceiling, Vector3(20.56, 2.52, 23.30), Vector3(20.51, 3.64, 23.19),
		Vector2(5.24, 2.41), 1.52, 2.08, CEILING_RECEIVER_LAYER, Color("#fff8ef"), true)
	_wash(ceiling, Vector3(15.1, 2.50, 27.64), Vector3(15.2, 3.64, 27.57),
		Vector2(9.0, 3.25), 1.34, 2.07, CEILING_RECEIVER_LAYER, Color("#fff9f4"), true)

	# Overlap broad fields through the reef recesses and past the outer deck.
	# Lights aimed at the reef cannot reach the separate blue-green water.
	for angle: float in [231.0, 253.0, 274.0, 295.0, 317.0]:
		var energy := 2.65 if angle > 245.0 and angle < 305.0 else 2.72
		_wash(facade, _polar(angle, 10.2, 1.98), _polar(angle, 7.20, 1.85),
			Vector2(4.90, 2.20), energy, 4.45, SPA_DAYLIGHT_RECEIVER_LAYER, Color("#fff5e9"))
	_wash(facade, Vector3(8.2, 2.05, 23.0), Vector3(6.35, 2.01, 21.46),
		Vector2(3.36, 2.04), 1.04, 2.72, SEASIDE_RECEIVER_LAYER, Color("#fff7ec"))
	_wash(facade, Vector3(22.42, 1.97, 24.05), Vector3(24.36, 2.04, 21.75),
		Vector2(3.85, 1.94), 1.38, 3.08, SEASIDE_RECEIVER_LAYER, Color("#fff5e8"))

	# Tall off-axis emitters graze the inward faces of the two pool columns;
	# the opposite edge and the side-wing columns use weaker returns.
	_wash(piers, Vector3(12.21, 1.94, 27.15), Vector3(11.094, 1.95, 28.315),
		Vector2(0.72, 2.78), 0.98, 2.23, SEASIDE_RECEIVER_LAYER, Color("#fff2e4"))
	_wash(piers, Vector3(17.20, 1.94, 27.30), Vector3(18.286, 1.95, 28.544),
		Vector2(0.72, 2.78), 0.95, 2.25, SEASIDE_RECEIVER_LAYER, Color("#fff4e8"))
	_wash(piers, Vector3(9.96, 2.31, 28.53), Vector3(11.094, 2.20, 28.315),
		Vector2(0.37, 1.42), 0.19, 1.53, SEASIDE_RECEIVER_LAYER, Color("#edf5ff"))
	_wash(piers, Vector3(19.39, 2.31, 28.73), Vector3(18.286, 2.20, 28.544),
		Vector2(0.37, 1.42), 0.19, 1.53, SEASIDE_RECEIVER_LAYER, Color("#edf5ff"))
	_wash(piers, Vector3(9.15, 1.95, 24.32), Vector3(8.05, 1.84, 24.45),
		Vector2(0.62, 2.56), 0.46, 1.86, SEASIDE_RECEIVER_LAYER, Color("#fff4e8"))
	_wash(piers, Vector3(20.30, 1.95, 24.66), Vector3(21.465, 1.84, 24.73),
		Vector2(0.62, 2.56), 0.46, 1.91, SEASIDE_RECEIVER_LAYER, Color("#fff4e8"))

	# One broad return is smoother across the outside beam than two hotspots.
	_wash(edge, Vector3(15.2, 2.27, 29.87), Vector3(15.15, 3.31, 31.17),
		Vector2(8.10, 0.70), 1.48, 2.35, SEASIDE_RECEIVER_LAYER, Color("#fff8ef"))

	# The inner fold is the underside of the courtyard shell, not the teak.
	# The short upward washes touch the fold and fixture only, not the board.
	var courtyard_shell := pavilion.get_node_or_null("08_Courtyard") as MeshInstance3D
	var fixture := pavilion.find_child("B1_Spa_Ceiling_Cove", true, false) as MeshInstance3D
	if courtyard_shell != null:
		courtyard_shell.set_layer_mask_value(COVE_FOLD_RECEIVER_LAYER, true)
	if fixture != null:
		fixture.set_layer_mask_value(COVE_FOLD_RECEIVER_LAYER, true)
	if courtyard_shell != null or fixture != null:
		_wash(edge, Vector3(13.72, 2.96, 23.68), Vector3(13.74, 3.56, 22.92),
			Vector2(3.63, 0.28), 1.55, 1.55, COVE_FOLD_RECEIVER_LAYER, Color("#fff4e6"))
		_wash(edge, Vector3(17.38, 2.96, 23.48), Vector3(17.40, 3.56, 22.68),
			Vector2(3.65, 0.28), 1.55, 1.55, COVE_FOLD_RECEIVER_LAYER, Color("#fff5e9"))


static func _light_group(parent: Node3D, name_: String) -> Node3D:
	var group := Node3D.new()
	group.name = name_
	parent.add_child(group)
	return group


func add_water_contact(pool: MeshInstance3D, feet: Vector3, time: float, amplitude: float) -> bool:
	if not contains_water_point(pool, feet):
		return false
	var depth := pool.global_position.y + pool.get_aabb().position.y - feet.y
	if depth < 0.014:
		return false
	var strength := amplitude * lerpf(0.3, 1.0, smoothstep(0.014, 0.18, depth))
	_contact_count = mini(_contact_count + 1, CONTACT_LIMIT)
	for index in range(_contact_count - 1, 0, -1):
		_contacts[index] = _contacts[index - 1]
	_contacts[0] = Vector4(feet.x, feet.z, time, strength)
	_water_material.set_shader_parameter("pool_contacts", _contacts)
	_update_contact_bounds()
	return true


func update_water_motion(time: float) -> void:
	var previous_count := _contact_count
	while _contact_count > 0 and time - _contacts[_contact_count - 1].z >= CONTACT_LIFETIME:
		_contact_count -= 1
	if _contact_count != previous_count:
		_update_contact_bounds()
	_update_floating_ducks(time)


func _update_floating_ducks(time: float) -> void:
	var index := 0
	for duck in _duck_rest_poses:
		var rest := _duck_rest_poses[duck]
		var phase := index * 2.39996
		var sway := sin(time * 1.08 + phase)
		var drift := Vector3(sin(time * 0.31 + phase) * 0.030, 0.0045 * sway,
			cos(time * 0.38 + phase) * 0.026)
		var world := _duck_layout.to_global(rest.origin + drift)
		var wave := _float_response(Vector2(world.x, world.z), time)
		drift.y += clampf(wave.x, -0.023, 0.023)
		var tilt := Vector3(
			sway * 0.026 - clampf(wave.z * 0.22, -0.13, 0.13),
			sin(time * 0.38 + phase) * 0.05,
			cos(time * 0.89 + phase) * 0.023 + clampf(wave.y * 0.22, -0.13, 0.13)
		)
		duck.transform = Transform3D(Basis.from_euler(tilt) * rest.basis, rest.origin + drift)
		index += 1


func _float_response(point: Vector2, time: float) -> Vector3:
	# Match the wavefront and phase in b1_spa_water.gdshader so a duck reacts
	# when the visible ripple reaches it. Y and Z are world X/Z surface slopes.
	var response := Vector3.ZERO
	for index in _contact_count:
		var contact := _contacts[index]
		var age := time - contact.z
		if age <= 0.0 or age >= CONTACT_LIFETIME:
			continue
		var offset := point - Vector2(contact.x, contact.y)
		var radius := sqrt(offset.length_squared() + 0.0016)
		var front := radius - (0.09 + 0.90 * age)
		var width := 0.092 + 0.035 * age
		var packet := front / width
		if absf(packet) >= 2.0:
			continue
		var fade := smoothstep(0.0, 0.065, age) * (1.0 - smoothstep(0.92, CONTACT_LIFETIME, age))
		var envelope := contact.w * fade * exp(-1.1 * packet * packet - 0.52 * age)
		var phase := front * 31.0
		var height := cos(phase)
		var slope := -31.0 * sin(phase) - height * (2.2 * packet / width)
		response += envelope * Vector3(height, slope * offset.x / radius, slope * offset.y / radius)
	return response


func _update_contact_bounds() -> void:
	_water_material.set_shader_parameter("pool_contact_count", _contact_count)
	if _contact_count == 0:
		return
	var bounds := Rect2(Vector2(_contacts[0].x, _contacts[0].y), Vector2.ZERO)
	for index in range(1, _contact_count):
		bounds = bounds.expand(Vector2(_contacts[index].x, _contacts[index].y))
	bounds = bounds.grow(CONTACT_REACH)
	_water_material.set_shader_parameter("pool_contact_bounds",
		Vector4(bounds.position.x, bounds.position.y, bounds.end.x, bounds.end.y))


static func _configure_pool_stone(mesh: MeshInstance3D, pool_center: Vector2, water_height: float) -> void:
	if mesh == null:
		return
	for surface in mesh.mesh.get_surface_count():
		var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if source == null:
			continue
		var material := ShaderMaterial.new()
		material.shader = STONE_SHADER
		var stone_color := source.albedo_color
		var is_basin_lining := source.resource_name.contains("Warm aqua pool lining")
		if is_basin_lining:
			stone_color = Color(0.84, 0.81, 0.73)
		material.set_shader_parameter("stone_color", stone_color)
		material.set_shader_parameter("show_limestone_joints", is_basin_lining)
		material.set_shader_parameter("stone_roughness", source.roughness)
		material.set_shader_parameter("pool_center", pool_center)
		material.set_shader_parameter("water_height", water_height)
		material.set_shader_parameter("caustic_tex", CAUSTICS)
		mesh.set_surface_override_material(surface, material)


static func _pulse_pod_opal(pavilion: Node3D) -> void:
	var opal := pavilion.find_child("B1_Spa_Fixture_Opal", true, false) as MeshInstance3D
	if opal == null:
		return
	for surface in opal.mesh.get_surface_count():
		var source := opal.mesh.surface_get_material(surface) as StandardMaterial3D
		if source == null or not source.resource_name.contains("Sea glass opal"):
			continue
		var lens := source.duplicate() as StandardMaterial3D
		opal.set_surface_override_material(surface, lens)
		var energy := lens.emission_energy_multiplier
		var pulse := opal.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		pulse.tween_property(lens, "emission_energy_multiplier", energy * 0.82, 3.2)
		pulse.tween_property(lens, "emission_energy_multiplier", energy, 3.2)


static func contains_water_point(pool: MeshInstance3D, point: Vector3) -> bool:
	if pool == null or point.y > 0.65:
		return false
	var bounds: Rect2 = pool.get_meta("spa_water_bounds")
	var xz := Vector2(point.x, point.z)
	if not bounds.has_point(xz):
		return false
	var mask: Image = pool.get_meta("spa_water_mask")
	var pixel := Vector2i((xz - bounds.position) / bounds.size * MASK_SIZE)
	return mask.get_pixelv(pixel).r > 0.5


static func _lowest_tread(steps: MeshInstance3D, water_height: float) -> PackedVector3Array:
	var faces := steps.global_transform * steps.mesh.get_faces()
	var lowest_height := INF
	var tread := PackedVector3Array()
	for index in range(0, faces.size(), 3):
		var a := faces[index]
		var b := faces[index + 1]
		var c := faces[index + 2]
		if a.y <= water_height or a.y > lowest_height + TREAD_LEVEL_EPSILON:
			continue
		if absf(a.y - b.y) > TREAD_LEVEL_EPSILON or absf(a.y - c.y) > TREAD_LEVEL_EPSILON:
			continue
		# Godot front faces use clockwise winding. Skip the bottom of each step.
		if (c - a).cross(b - a).y <= 0.0:
			continue
		if a.y < lowest_height - TREAD_LEVEL_EPSILON:
			lowest_height = a.y
			tread.clear()
		tread.append(a)
		tread.append(b)
		tread.append(c)
	return tread


static func _rasterize_footprint(image: Image, bounds: Rect2, triangles: PackedVector3Array, padding := 0) -> void:
	var pixels := Vector2(image.get_size())
	var image_rect := Rect2i(Vector2i.ZERO, image.get_size())
	for index in range(0, triangles.size(), 3):
		var projected := PackedVector2Array()
		for offset in 3:
			var vertex := triangles[index + offset]
			projected.append((Vector2(vertex.x, vertex.z) - bounds.position) / bounds.size * pixels)
		var top := maxi(0, ceili(minf(projected[0].y, minf(projected[1].y, projected[2].y)) - 0.5))
		var bottom := mini(image.get_height(), ceili(maxf(projected[0].y, maxf(projected[1].y, projected[2].y)) - 0.5))
		for y in range(top, bottom):
			var sample_y := y + 0.5
			var left := INF
			var right := -INF
			for edge in 3:
				var a := projected[edge]
				var b := projected[(edge + 1) % 3]
				if (a.y > sample_y) == (b.y > sample_y):
					continue
				var x := lerpf(a.x, b.x, (sample_y - a.y) / (b.y - a.y))
				left = minf(left, x)
				right = maxf(right, x)
			if left >= right:
				continue
			var start := maxi(0, ceili(left - 0.5))
			var end := mini(image.get_width(), ceili(right - 0.5))
			if end > start:
				var padded := Rect2i(start, y, end - start, 1).grow(padding)
				image.fill_rect(padded.intersection(image_rect), Color.WHITE)


static func _polar(angle: float, radius: float, height: float) -> Vector3:
	var radians := deg_to_rad(angle)
	return CENTER + Vector3(radius * cos(radians), height, -radius * sin(radians))


static func _wash(parent: Node3D, origin: Vector3, target: Vector3, size: Vector2, energy: float,
		reach: float, receiver_layer := RECEIVER_LAYER, tint := WARM, upward_mount := false) -> void:
	var light := AreaLight3D.new()
	light.light_color = tint
	light.light_energy = energy
	light.light_specular = 0.0
	light.light_volumetric_fog_energy = 0.0
	light.light_bake_mode = Light3D.BAKE_DISABLED
	light.light_cull_mask = 1 << (receiver_layer - 1)
	light.area_size = size
	light.area_range = reach
	light.area_attenuation = 0.82
	parent.add_child(light)
	light.position = origin
	light.look_at(parent.to_global(target), Vector3.FORWARD if upward_mount else Vector3.UP)

