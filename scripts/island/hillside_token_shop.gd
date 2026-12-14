extends Node3D
## Spawn-side shop shell, linked to the half-emerged Blender variant.
## Coordinates are world metres in the same island reference as ShoreSpawn.
const ORIGIN := Vector2(40.05, 28.05)
const ACROSS := Vector2(-0.866025404, 0.5)
const INLAND := Vector2(0.5, 0.866025404)
const SHOP_FLOOR := 1.3844

var grass_roots_moved := 0
var grass_roots_cleared := 0
var ground_vertices_cut := 0


func _ready() -> void:
	var turf := StandardMaterial3D.new()
	turf.albedo_color = Color(0.50, 0.65, 0.30)
	turf.roughness = 0.96
	turf.cull_mode = BaseMaterial3D.CULL_DISABLED

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.72, 0.85, 0.79, 0.18)
	glass.roughness = 0.13
	glass.metallic_specular = 0.60
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var stone := _finish(Color("#D1BFA3"), 0.78)
	var paving := _finish(Color("#C3AD8A"), 0.88)
	var timber := _finish(Color("#A97545"), 0.69)
	var plaster := _finish(Color("#D0BB9C"), 0.83)
	var frame := _finish(Color("#75573C"), 0.42, 0.20)
	var coin := _finish(Color("#BB792A"), 0.39, 0.31)
	var relief := _finish(Color("#E1AE52"), 0.41, 0.27)

	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var part := str(mesh.name)
		if part == "RoofTurf":
			mesh.material_override = turf
		elif part == "Solid_Glass":
			mesh.material_override = glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif part == "Solid_Canopy" or part == "Solid_Counter" or part == "Solid_Sill" or part == "Solid_Transom":
			mesh.material_override = timber
		elif part.begins_with("Trim_Frame"):
			mesh.material_override = frame
		elif part.begins_with("Trim_cloverrelief") or part == "Trim_innerrelieffield":
			mesh.material_override = relief
		elif part.begins_with("Trim_clovercoin") or part.begins_with("Trim_brushedinset"):
			mesh.material_override = coin
		elif part.begins_with("Solid_Step") or part in ["Solid_Landing", "Solid_InteriorFloor"]:
			mesh.material_override = paving
		elif part in ["Solid_LeftRetaining", "Solid_RightRetaining", "Solid_Back"]:
			mesh.material_override = plaster
		else:
			mesh.material_override = stone

		# The six visible treads share one imported -colonly ramp; never collide with risers.
		if part.begins_with("Solid_Step"):
			continue
		if part == "RoofTurf" or part.begins_with("Solid_"):
			mesh.create_trimesh_collision()
			for shape_node: CollisionShape3D in mesh.find_children("*", "CollisionShape3D", true, false):
				var shape := shape_node.shape as ConcavePolygonShape3D
				if shape != null:
					shape.backface_collision = true



	_trim_threshold_floor()

	# Fit-out is local to this building; the shell and stair collision are already built.
	var interior := preload("res://scripts/island/token_shop_interior_fitout.gd").new()
	interior.name = "InteriorFitout"
	add_child(interior)
	var exterior := preload("res://scripts/island/token_shop_exterior_fitout.gd").new()
	exterior.name = "ExteriorFitout"
	add_child(exterior)


## The imported floor collider has a rectangular apron underneath the landing.
## Keep that collider intact; make the visible indoor top own only the uncovered footprint.
func _trim_threshold_floor() -> void:
	var model := get_node("Model")
	var floor_mesh := model.find_child("Solid_InteriorFloor", true, false) as MeshInstance3D
	var landing := model.find_child("Solid_Landing", true, false) as MeshInstance3D
	if floor_mesh == null or landing == null:
		return
	var outline := _top_outline(landing)
	if outline.size() < 3:
		push_warning("Token shop: landing top outline could not be read.")
		return

	var bounds := AABB()
	var bounds_ready := false
	for mesh_index in floor_mesh.mesh.get_surface_count():
		var verts: PackedVector3Array = floor_mesh.mesh.surface_get_arrays(mesh_index)[Mesh.ARRAY_VERTEX]
		for vertex in verts:
			var wp := floor_mesh.global_transform * vertex
			if absf(wp.y - SHOP_FLOOR) > .0002:
				continue
			var p := shop_coords(Vector2(wp.x, wp.z))
			var point := Vector3(p.x, 0, p.y)
			if bounds_ready:
				bounds = bounds.expand(point)
			else:
				bounds = AABB(point, Vector3.ZERO)
				bounds_ready = true
	if not bounds_ready:
		return
	var room := PackedVector2Array()
	for i in range(49):
		var u := lerpf(bounds.position.x, bounds.end.x, i / 48.0)
		# At both ends the box used to protrude in front of the curved facade.
		room.append(Vector2(u, maxf(bounds.position.z, _front(u) + .025)))
	room.append(Vector2(bounds.end.x, bounds.end.z))
	room.append(Vector2(bounds.position.x, bounds.end.z))

	var visible_top := Geometry2D.clip_polygons(room, outline)
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := (floor_mesh.global_transform.basis.transposed() * Vector3.UP).normalized()
	var world_to_floor := floor_mesh.global_transform.affine_inverse()
	var count := 0
	for patch in visible_top:
		var faces := Geometry2D.triangulate_polygon(patch)
		for j in range(0, faces.size(), 3):
			var a := patch[faces[j]]
			var b := patch[faces[j + 1]]
			var c := patch[faces[j + 2]]
			# Godot front faces are clockwise. The (u,d) basis maps +cross to +Y.
			if (b - a).cross(c - a) > 0.0:
				var tmp := b
				b = c
				c = tmp
			for p: Vector2 in [a, b, c]:
				builder.set_normal(n)
				builder.set_uv(p)
				builder.add_vertex(world_to_floor * world_point(p.x, p.y))
				count += 1
	if count == 0:
		push_warning("Token shop: visible indoor slab could not be triangulated.")
		return
	builder.index()
	var trimmed := builder.commit()
	trimmed.resource_name = "TokenShopIndoorFloor_VisibleTrim"
	floor_mesh.mesh = trimmed


func _top_outline(instance: MeshInstance3D) -> PackedVector2Array:
	var edges: Dictionary = {}
	var points: Dictionary = {}
	for section in instance.mesh.get_surface_count():
		var a := instance.mesh.surface_get_arrays(section)
		var positions: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var count := indices.size() if not indices.is_empty() else positions.size()
		for i in range(0, count, 3):
			var ids: Array[Vector2i] = []
			for k in range(3):
				var v := positions[indices[i+k] if not indices.is_empty() else i+k]
				var p := instance.global_transform * v
				if absf(p.y - SHOP_FLOOR) > .0002:
					break
				var plan := shop_coords(Vector2(p.x, p.z))
				var id := Vector2i((plan * 10000.0).round())
				points[id] = plan
				ids.append(id)
			if ids.size() != 3:
				continue
			for k in range(3):
				var p := ids[k]
				var q := ids[(k + 1) % 3]
				var key := Vector4i(p.x, p.y, q.x, q.y) if p < q else Vector4i(q.x, q.y, p.x, p.y)
				edges[key] = int(edges.get(key, 0)) + 1
	var border: Dictionary = {}
	for edge: Vector4i in edges:
		if edges[edge] != 1:
			continue
		var a := Vector2i(edge.x, edge.y)
		var b := Vector2i(edge.z, edge.w)
		if not border.has(a):
			border[a] = []
		if not border.has(b):
			border[b] = []
		border[a].append(b)
		border[b].append(a)
	if border.is_empty():
		return PackedVector2Array()
	var start: Vector2i = border.keys()[0]
	var current := start
	var previous := start
	var result := PackedVector2Array()
	for i in border.size():
		var adjacent: Array = border[current]
		if adjacent.size() != 2:
			return PackedVector2Array()
		result.append(points[current])
		var next: Vector2i = adjacent[0] if adjacent[0] != previous else adjacent[1]
		previous = current
		current = next
		if current == start:
			break
	return result if current == start and result.size() == border.size() else PackedVector2Array()


static func _finish(tint: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var finish := StandardMaterial3D.new()
	finish.albedo_color = tint
	finish.roughness = roughness
	finish.metallic = metallic
	return finish



static func shop_coords(world: Vector2) -> Vector2:
	var delta := world - ORIGIN
	return Vector2(delta.dot(ACROSS), delta.dot(INLAND))


static func world_point(u: float, d: float, y: float = SHOP_FLOOR) -> Vector3:
	var point := ORIGIN + ACROSS * u + INLAND * d
	return Vector3(point.x, y, point.y)


static func _front(u: float) -> float:
	return 4.12 + 0.061 * u * u


static func _cut_y(uv: Vector2, y: float) -> float:
	var u := uv.x
	var d := uv.y
	var result := y
	var edge := minf(minf(4.25 - absf(u), d - _front(u) + 0.04), 9.76 - d)
	if edge > -0.40:
		result = minf(result, lerpf(y, SHOP_FLOOR - 0.24, smoothstep(-0.40, 0.0, edge)))
	if d > -0.91 and d < 4.26 and absf(u - 1.28) < 2.28:
		var step_y := 0.4844 + 0.15 * clampi(1 + floori((d - 0.52) / 0.38), 0, 6)
		var weight := smoothstep(0.0, 0.40, 2.28 - absf(u - 1.28)) * smoothstep(0.0, 0.55, d + 0.82)
		result = minf(result, lerpf(y, minf(y, maxf(0.485, step_y - 0.09)), weight))
	return result


func fit_footprint_height(point: Vector2, natural: float) -> float:
	if absf(point.x - ORIGIN.x) > 12.0 or absf(point.y - ORIGIN.y) > 13.0:
		return natural
	return _cut_y(shop_coords(point), natural)



func cut_terrain_mesh(terrain: MeshInstance3D) -> void:
	# Leave the on-disk whole-island GLB, coast paint and all other terrain nodes untouched.
	var source := terrain.mesh as ArrayMesh
	if source == null:
		push_error("HillsideTokenShop: missing island ArrayMesh")
		return
	var replacement := ArrayMesh.new()
	replacement.resource_name = "IslandTerrain with hillside shop excavation"
	var transform := terrain.global_transform
	var inverse := transform.affine_inverse()
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for j in verts.size():
			var original := transform * verts[j]
			var p := Vector2(original.x, original.z)
			if absf(p.x - ORIGIN.x) > 12.0 or absf(p.y - ORIGIN.y) > 13.0:
				continue
			var y := _cut_y(shop_coords(p), original.y)
			if absf(y - original.y) > 0.00001:
				verts[j] = inverse * Vector3(original.x, y, original.z)
				ground_vertices_cut += 1
		arrays[Mesh.ARRAY_VERTEX] = verts
		replacement.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays)
		replacement.surface_set_material(i, source.surface_get_material(i))
	if ground_vertices_cut > 0:
		terrain.mesh = replacement


func reseat_planting(vegetation: Node3D, natural_height: Callable) -> void:
	# Reposition just the instances that intersected the new building in Blender.
	var group := vegetation.get_node_or_null("Plants/Palms/BeachRise")
	if group == null:
		return
	var local_targets := {
		"Palm_01": Vector2(-6.48, 4.61),
		"Fern_01": Vector2(-4.86, 4.22),
		"Broadleaf_02": Vector2(-5.19, 7.38),
		"Fern_03": Vector2(4.89, 4.72),
		"Fern_05": Vector2(-6.00, 7.66),
	}
	for key: String in local_targets:
		var plant := group.get_node_or_null(key) as Node3D
		if plant == null:
			continue
		var uv: Vector2 = local_targets[key]
		var old := plant.global_position
		var p := world_point(uv.x, uv.y, 0.0)
		var prior_ground: float = natural_height.call(Vector2(old.x, old.z))
		var next_ground: float = natural_height.call(Vector2(p.x, p.z))
		p.y = next_ground + clampf(old.y - prior_ground, -0.08, 0.16)
		plant.global_position = p


static func _roof_height(uv: Vector2, natural: float) -> float:
	var u := uv.x
	if absf(u) >= 5.85:
		return -INF
	var nose := _front(clampf(u, -4.73, 4.73)) - 0.68
	if uv.y < nose or uv.y >= 11.55:
		return -INF
	var t := inverse_lerp(nose, 11.55, uv.y)
	var target := SHOP_FLOOR + 3.02 - 1.87 * pow(absf(u) / 4.72, 3.15)
	target += 0.231 + 0.163 * smoothstep(0.0, 0.16, t) + 0.10 * pow(sin(PI * t), 2.0) - 0.26 * t
	var h := maxf(0.29 - absf(natural - target), 0.0) / 0.29
	var blend := smoothstep(0.0, 1.18, 5.85 - absf(u)) * (1.0 - smoothstep(0.71, 1.0, t))
	return natural + 0.014 + blend * (maxf(natural, target) + h * h * 0.29 * 0.25 - natural)


func fit_existing_grass(grass_root: Node3D, natural_height: Callable) -> void:
	# Keep the existing game's mesh, wind and random planting. Only alter roots on site.
	for tile: Node in grass_root.get_children():
		if not tile is MultiMeshInstance3D:
			continue
		var chunk := tile as MultiMeshInstance3D
		var origin := chunk.global_position
		if origin.x > 53.0 or origin.x + 8.0 < 34.0 or origin.z > 43.0 or origin.z + 8.0 < 26.0:
			continue
		var batch := chunk.multimesh
		for i in batch.instance_count:
			var placement := batch.get_instance_transform(i)
			var p := Vector2(origin.x + placement.origin.x, origin.z + placement.origin.z)
			var uv := shop_coords(p)
			if absf(uv.x) > 6.0 or uv.y < -0.42 or uv.y > 11.65:
				continue
			var natural: float = natural_height.call(p)
			var roof := _roof_height(uv, natural)
			if not is_inf(roof):
				placement.origin.y = roof - 0.025 - origin.y
				grass_roots_moved += 1
			elif absf(uv.x) < 4.17 and uv.y > 2.60 \
					or absf(uv.x - 1.27) < 1.83 and uv.y > 0.10 and uv.y < 3.25:
				placement.basis = placement.basis.scaled(Vector3.ONE * 0.002)
				placement.origin.y -= 1.0
				grass_roots_cleared += 1
			else:
				continue
			batch.set_instance_transform(i, placement)
