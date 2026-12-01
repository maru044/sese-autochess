extends Node3D

const STONE := preload("res://shaders/render/limestone.gdshader")

var random := RandomNumberGenerator.new()
var canopy_mesh: SphereMesh
var canopy_colors: Array[StandardMaterial3D] = []
var bark: StandardMaterial3D
var grass: StandardMaterial3D


func build(caustics: Texture2D) -> void:
	random.seed = 37201
	canopy_mesh = SphereMesh.new()
	canopy_mesh.radial_segments = 9
	canopy_mesh.rings = 5
	for tint in ["#628f34", "#7cab39", "#8db943", "#9fc748", "#b5d053"]:
		canopy_colors.append(_mat(Color(tint)))
	bark = _mat(Color("#69513c"))
	grass = _mat(Color("#839f39"))
	var cool_stone := _stone(caustics, Color("#8d9aa9"))
	var pale_stone := _stone(caustics, Color("#a5a7a5"))
	var warm_stone := _stone(caustics, Color("#a39d89"))
	var coastal_grass := _mat(Color("#86ab48"))

	# The cliff-side mass frames the left-hand shoreline while a low reef lets the bay open.
	for index in 21:
		var p := Vector2(random.randf_range(-15.0, 0.4), random.randf_range(-4.5, 10.8))
		var elevation := Scenario.outer_height(p.x, p.y)
		var scale_hint := remap(p.x, -15.0, 0.4, 1.2, 0.66)
		_rock(Vector3(p.x, elevation - 0.12, p.y), Vector3(
			random.randf_range(1.1, 3.7), random.randf_range(0.6, 2.2), random.randf_range(1.3, 3.3)
		) * scale_hint, cool_stone if index % 3 != 0 else pale_stone)

	for item in [
		[Vector3(-1.2, 1.05, 11.0), Vector3(3.8, 2.2, 3.3)],
		[Vector3(-4.9, 1.64, 7.1), Vector3(4.1, 2.74, 4.3)],
		[Vector3(-4.6, 0.95, 4.4), Vector3(3.0, 2.0, 4.3)],
		[Vector3(11.45, 0.36, 12.45), Vector3(1.73, 0.79, 1.33)],
		[Vector3(9.77, 0.32, 13.6), Vector3(1.0, 0.73, 1.53)],
		[Vector3(1.65, 0.18, 12.1), Vector3(2.3, 1.18, 1.74)],
		[Vector3(2.9, 0.27, 10.35), Vector3(1.46, 0.62, 1.15)],
		[Vector3(5.6, 0.14, 13.6), Vector3(0.91, 0.46, 0.63)],
		[Vector3(15.0, -0.33, 4.9), Vector3(1.8, 0.36, 1.15)],
		[Vector3(17.6, -0.43, 5.0), Vector3(2.2, 0.42, 1.65)],
		[Vector3(13.1, -0.24, 6.18), Vector3(0.87, 0.24, 0.73)],
		[Vector3(8.95, -0.25, 6.37), Vector3(0.61, 0.24, 0.54)],
		[Vector3(17.7, -0.14, 7.2), Vector3(1.3, 0.18, 0.8)],
		[Vector3(19.4, -0.2, 6.0), Vector3(1.25, 0.45, 1.0)],
		[Vector3(22.2, 0.07, 3.8), Vector3(1.85, 0.56, 1.43)],
		[Vector3(25.1, 0.34, 3.1), Vector3(2.5, 1.02, 2.9)],
	]:
		_rock(item[0], item[1], warm_stone if item[0].y < 0.0 else cool_stone)

	_rock(Vector3(-1.9, 2.25, 11.72), Vector3(3.6, 0.91, 3.06), coastal_grass)
	_rock(Vector3(-5.2, 3.01, 7.45), Vector3(3.4, 1.01, 2.95), coastal_grass)
	_tree(Vector3(-2.2, 2.62, 11.5), 3.3)
	_tree(Vector3(-4.9, 3.49, 7.29), 3.05)
	_tree(Vector3(-6.1, 3.35, 8.2), 2.8)
	for point in [
		Vector2(-13, 8), Vector2(-10, 12), Vector2(-9, 6.7), Vector2(-6, 10),
		Vector2(-6.1, 3.5), Vector2(-4, 7.5), Vector2(-3.9, 13), Vector2(-1.8, 11.2),
		Vector2(-0.1, 15.4), Vector2(-1.0, 17.0), Vector2(-7.4, 15.9),
	]:
		_tree(Vector3(point.x, Scenario.outer_height(point.x, point.y), point.y), random.randf_range(1.7, 3.7))
	_tree(Vector3(0.9, 0.57, 14.8), 3.6)
	for index in 40:
		var point := Vector2(random.randf_range(-12.0, 3.2), random.randf_range(8.8, 16.5))
		var elevation := Scenario.outer_height(point.x, point.y) if point.x < 0.0 else Scenario.cove_height(point.x, point.y)
		_grass_tuft(Vector3(point.x, elevation + 0.02, point.y), random.randf_range(0.13, 0.42))

	var near_island := _mat(Color("#5b8bac"))
	var far_island := _mat(Color("#628ab0"))
	_island(Vector3(49, -0.8, -125), Vector3(16.0, 5.3, 6.4), near_island)
	_island(Vector3(85, -0.9, -165), Vector3(27.0, 8.5, 9.3), far_island)
	_island(Vector3(14, -1.1, -146), Vector3(12.5, 3.6, 5.5), far_island)


func _stone(caustics: Texture2D, tint: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = STONE
	material.set_shader_parameter("caustic_tex", caustics)
	material.set_shader_parameter("stone", tint)
	return material


func _mat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	material.metallic_specular = 0.08
	return material


func _place(mesh: Mesh, center: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = center
	instance.scale = size
	add_child(instance)
	return instance


func _rock(center: Vector3, size: Vector3, material: Material, solid := true) -> void:
	var ring_size := 7
	var vertices: Array[PackedVector3Array] = []
	var phases := PackedFloat32Array()
	for side in ring_size:
		phases.append(TAU * float(side) / ring_size + random.randf_range(-0.12, 0.12))
	for ring in 3:
		var row := PackedVector3Array()
		var height: float = [-0.56, 0.18, 0.73][ring]
		var radius: float = [0.82, 1.0, 0.66][ring]
		for side in ring_size:
			var phi := phases[side]
			var reach := radius * random.randf_range(0.82, 1.13)
			row.append(Vector3(cos(phi) * reach + (0.12 * ring), height + random.randf_range(-0.12, 0.12), sin(phi) * reach))
		vertices.append(row)
	var faces := SurfaceTool.new()
	faces.begin(Mesh.PRIMITIVE_TRIANGLES)
	faces.set_smooth_group(-1)
	for ring in 2:
		for side in ring_size:
			var next := (side + 1) % ring_size
			_triangle(faces, vertices[ring][side], vertices[ring][next], vertices[ring + 1][side])
			_triangle(faces, vertices[ring][next], vertices[ring + 1][next], vertices[ring + 1][side])
	for side in ring_size:
		_triangle(faces, vertices[2][side], vertices[2][(side + 1) % ring_size], Vector3(0.26, 0.79, 0.04))
	faces.generate_normals()
	var rock := _place(faces.commit(), center, size, material)
	rock.rotation.y = random.randf_range(-PI, PI)
	if solid:
		rock.create_trimesh_collision()


func _triangle(mesh: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	mesh.add_vertex(a)
	mesh.add_vertex(b)
	mesh.add_vertex(c)


func _island(center: Vector3, size: Vector3, material: Material) -> void:
	for index in 5:
		var t := (index - 2.0) / 2.0
		var high := (1.0 - absf(t) * 0.46) * random.randf_range(0.7, 1.1)
		_rock(center + Vector3(t * size.x * 0.57, 0.0, random.randf_range(-2.0, 2.0)),
			Vector3(size.x * 0.44, size.y * high, size.z), material, false)


func _tree(base: Vector3, height: float) -> void:
	var crown := base + Vector3(height * 0.13, height * 0.83, -height * 0.07)
	_branch(base, crown, height * 0.059)
	for branch in 6:
		var phi := TAU * (float(branch) / 6.0 + random.randf_range(0.0, 0.13))
		var end := crown + Vector3(cos(phi), random.randf_range(-0.03, 0.28), sin(phi)) * height * 0.34
		_branch(base.lerp(crown, 0.57), end, height * 0.032)
		for leaf in 4:
			var offset := Vector3(random.randf_range(-0.16, 0.16), random.randf_range(0.01, 0.17), random.randf_range(-0.16, 0.16)) * height
			var foliage := Vector3(random.randf_range(0.32, 0.52), random.randf_range(0.19, 0.30), random.randf_range(0.31, 0.54)) * height
			var canopy := _place(canopy_mesh, end + offset, foliage, canopy_colors[random.randi_range(0, canopy_colors.size() - 1)])
			canopy.rotation.y = random.randf_range(-PI, PI)


func _branch(base: Vector3, tip: Vector3, radius: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 7
	mesh.rings = 0
	mesh.height = tip.distance_to(base)
	mesh.bottom_radius = radius
	mesh.top_radius = radius * 0.59
	var branch := _place(mesh, (base + tip) * 0.5, Vector3.ONE, bark)
	var direction := (tip - base).normalized()
	branch.basis = Basis(Quaternion(Vector3.UP, direction))


func _grass_tuft(center: Vector3, height: float) -> void:
	var blades := SurfaceTool.new()
	blades.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in 6:
		var angle := random.randf() * TAU
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-dir.z, 0.0, dir.x) * height * 0.12
		var stem := dir * height * 0.20
		var bend := dir * height * 0.34 + Vector3.UP * height * 0.64
		var tip := dir * height * 0.67 + Vector3.UP * height
		_triangle(blades, stem - side, bend + side * 0.5, stem + side)
		_triangle(blades, stem - side, bend - side * 0.5, bend + side * 0.5)
		_triangle(blades, bend - side * 0.5, tip, bend + side * 0.5)
	blades.generate_normals()
	grass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tuft := _place(blades.commit(), center, Vector3.ONE, grass)
	tuft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
