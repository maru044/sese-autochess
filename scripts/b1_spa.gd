extends RefCounted
## Runtime lighting and water for the B1 geometry authored in Blender.

const WATER_SHADER := preload("res://shaders/render/b1_spa_water.gdshader")
const RECEIVER_LAYER := 20
const MASK_SIZE := 192
const CENTER := Vector3(15.0, 0.0, 15.0)
const POD_ANGLES := [246.5, 262.0, 278.0, 294.0]
const WARM := Color(1.0, 0.83, 0.66)

static func is_non_colliding_detail(mesh_name: String) -> bool:
	return (mesh_name in [
		"B1_Spa_WaterSurface", "B1_Spa_Pod_Water_Columns", "B1_Spa_Fixture_Opal",
		"B1_Spa_Concealed_Amber", "B1_Spa_Champagne_Profiles",
		"B1_Spa_Stair_Limestone_Treads", "B1_Spa_Planter_Pebbles", "B1_Spa_Reef_Soffit_Closure",
	] or mesh_name.begins_with("B1_Spa_Plant_"))


static func configure(pavilion: Node3D, sea: ShaderMaterial, caustics: Texture2D) -> MeshInstance3D:
	if pavilion == null:
		return null
	var pool := pavilion.find_child("B1_Spa_WaterSurface", true, false) as MeshInstance3D
	if pool == null:
		return null
	var water_material := ShaderMaterial.new()
	water_material.shader = WATER_SHADER
	water_material.set_shader_parameter("caustic_tex", caustics)
	pool.material_override = water_material
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var box := pool.global_transform * pool.get_aabb()
	var minimum := Vector2(box.position.x, box.position.z)
	var size := Vector2(box.size.x, box.size.z)
	var image := _pool_mask(pool, minimum, size)
	pool.set_meta("spa_water_mask", image)
	pool.set_meta("spa_water_bounds", Rect2(minimum, size))
	sea.set_shader_parameter("spa_water_mask", ImageTexture.create_from_image(image))
	sea.set_shader_parameter("spa_water_bounds", Vector4(minimum.x, minimum.y, size.x, size.y))

	for mesh: MeshInstance3D in pavilion.find_children("*", "MeshInstance3D", true, false):
		var mesh_name := String(mesh.name)
		if mesh_name.begins_with("B1_Spa_") or mesh_name in ["02_TeakDeck", "02_TeakDeck_B1_Spa", "10_B1PoolSteps"]:
			mesh.set_layer_mask_value(RECEIVER_LAYER, true)

	var lighting := Node3D.new()
	lighting.name = "B1SpaIndirectLighting"
	pavilion.add_child(lighting)
	for angle: float in [221.0, 244.0, 260.0, 277.0, 294.0, 313.0]:
		_wash(lighting, _polar(angle, 8.13, 3.13), _polar(angle, 9.75, 3.66),
			Vector2(2.12, 0.27), 0.97, 1.98)
	for angle: float in POD_ANGLES:
		_wash(lighting, _polar(angle, 8.45, 2.79), _polar(angle, 7.64, 1.74),
			Vector2(0.72, 0.35), 0.43, 1.83)
	_wash(lighting, _polar(225.0, 8.34, 3.605), _polar(226.0, 8.85, 1.94),
		Vector2(1.28, 0.36), 0.76, 2.40)
	_wash(lighting, _polar(317.0, 8.75, 3.31), _polar(317.0, 10.28, 1.0),
		Vector2(1.82, 0.34), 0.53, 2.91)
	_pulse_pod_opal(pavilion)
	return pool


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


static func _pool_mask(pool: MeshInstance3D, minimum: Vector2, size: Vector2) -> Image:
	var image := Image.create_empty(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_L8)
	var triangles := pool.mesh.get_faces()
	for index in range(0, triangles.size(), 3):
		var projected := PackedVector2Array()
		for offset in 3:
			var vertex := pool.global_transform * triangles[index + offset]
			projected.append((Vector2(vertex.x, vertex.z) - minimum) / size * MASK_SIZE)
		var triangle_bounds := Rect2(projected[0], Vector2.ZERO).expand(projected[1]).expand(projected[2])
		var start := Vector2i(triangle_bounds.position.floor()).max(Vector2i.ZERO)
		var end := Vector2i(triangle_bounds.end.ceil()).min(Vector2i(MASK_SIZE - 1, MASK_SIZE - 1))
		for y in range(start.y, end.y + 1):
			for x in range(start.x, end.x + 1):
				if Geometry2D.point_is_inside_triangle(Vector2(x + 0.5, y + 0.5), projected[0], projected[1], projected[2]):
					image.set_pixel(x, y, Color.WHITE)
	return image


static func _polar(angle: float, radius: float, height: float) -> Vector3:
	var radians := deg_to_rad(angle)
	return CENTER + Vector3(radius * cos(radians), height, -radius * sin(radians))


static func _wash(parent: Node3D, origin: Vector3, target: Vector3, size: Vector2, energy: float, reach: float) -> void:
	var light := AreaLight3D.new()
	light.light_color = WARM
	light.light_energy = energy
	light.light_specular = 0.0
	light.light_volumetric_fog_energy = 0.0
	light.light_bake_mode = Light3D.BAKE_DISABLED
	light.light_cull_mask = 1 << (RECEIVER_LAYER - 1)
	light.area_size = size
	light.area_range = reach
	light.area_attenuation = 0.82
	parent.add_child(light)
	light.position = origin
	light.look_at(parent.to_global(target))

