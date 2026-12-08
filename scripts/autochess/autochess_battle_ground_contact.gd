class_name AutochessBattleGroundContact
extends RefCounted
## CPU support query for the posed body. Garment and hair bones do not set board height.

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")


class BodyGroup:
	var points := PackedVector4Array()
	var weights := PackedFloat32Array()
	var joints := PackedInt32Array()
	var palette: Array[int] = []
	var bounds := AABB()

	func add_vertex(vertex: Vector3, ids: PackedInt32Array, amounts: PackedFloat32Array, start: int, width: int) -> void:
		bounds = AABB(vertex, Vector3.ZERO) if points.is_empty() else bounds.expand(vertex)
		points.append(Vector4(vertex.x, vertex.y, vertex.z, 1.0))
		var combined := 0.0
		for i in range(start, start + width):
			combined += amounts[i]
		for i in range(start, start + width):
			joints.append(ids[i])
			weights.append(amounts[i] / combined)
			if amounts[i] > 0.0 and ids[i] not in palette:
				palette.append(ids[i])

	func lower_bound(rows: PackedVector4Array) -> float:
		var low := INF
		var half := bounds.size * 0.5
		var center := bounds.position + half
		for bind in palette:
			var row := rows[bind]
			var axis := Vector3(row.x, row.y, row.z)
			low = minf(low, axis.dot(center) + row.w - axis.abs().dot(half))
		return low

	func lowest_vertex(rows: PackedVector4Array, low: float) -> float:
		@warning_ignore("integer_division")
		var width := joints.size() / points.size()
		for i in points.size():
			var p := points[i]
			var start := i * width
			var y := 0.0
			for j in range(start, start + width):
				if weights[j] > 0.0:
					y += weights[j] * rows[joints[j]].dot(p)
			low = minf(low, y)
		return low


class BodySkin:
	var mesh: MeshInstance3D
	var skeleton: Skeleton3D
	var groups: Array[BodyGroup] = []
	var bones := PackedInt32Array()
	var binds: Array[Transform3D] = []
	var palette := PackedInt32Array()
	var rows := PackedVector4Array()
	var bounds := PackedFloat32Array()
	var _by_key := {}

	func _init(instance: MeshInstance3D, rig: Skeleton3D, anatomy: Dictionary, region_only: bool) -> void:
		mesh = instance
		skeleton = rig
		var skin := mesh.skin
		for i in skin.get_bind_count():
			var bone := skin.get_bind_bone(i)
			var name := skin.get_bind_name(i)
			if not name.is_empty():
				var named_bone := rig.find_bone(name)
				if named_bone >= 0:
					bone = named_bone
			bones.append(bone)
			binds.append(skin.get_bind_pose(i))
		var weighted := {}
		for i in bones.size():
			if anatomy.has(bones[i]):
				weighted[i] = true
		for surface in mesh.mesh.get_surface_count():
			_index_surface(mesh.mesh.surface_get_arrays(surface), weighted, region_only)
		var selected := {}
		for group in groups:
			for index in group.palette:
				selected[index] = true
		for index: int in selected:
			palette.append(index)
		_by_key.clear()
		rows.resize(bones.size())
		bounds.resize(groups.size())

	func _index_surface(arrays: Array, anatomy: Dictionary, region_only: bool) -> void:
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
			return
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if vertices.is_empty():
			return
		@warning_ignore("integer_division")
		var width := ids.size() / vertices.size()
		for i in vertices.size():
			var offset := i * width
			var body_weight := 0.0
			var dominant := -1
			var strongest := 0.0
			for j in range(offset, offset + width):
				if weights[j] > strongest:
					strongest = weights[j]
					dominant = ids[j]
				if weights[j] > 0.0 and anatomy.has(ids[j]):
					body_weight += weights[j]
			if body_weight < 0.5 or dominant < 0 or (region_only and not anatomy.has(dominant)):
				continue
			var cell := Vector3i((vertices[i] * 12.0).floor())
			var key := Vector4i(cell.x, cell.y, cell.z, dominant * 16 + width)
			if not _by_key.has(key):
				var group := BodyGroup.new()
				_by_key[key] = group
				groups.append(group)
			_by_key[key].add_vertex(vertices[i], ids, weights, offset, width)

	func lowest_along(axis: Vector3) -> float:
		if groups.is_empty():
			return INF
		var world := mesh.global_transform
		var projection := world.basis.transposed() * axis
		for index in palette:
			var bone := bones[index]
			var pose := Transform3D.IDENTITY
			if bone >= 0 and bone < skeleton.get_bone_count():
				pose = skeleton.get_bone_global_pose(bone) * binds[index]
			var direction := pose.basis.transposed() * projection
			rows[index] = Vector4(direction.x, direction.y, direction.z, projection.dot(pose.origin))
		var first := 0
		var estimate := INF
		for i in groups.size():
			bounds[i] = groups[i].lower_bound(rows)
			if bounds[i] < estimate:
				first = i
				estimate = bounds[i]
		var low := groups[first].lowest_vertex(rows, INF)
		for i in groups.size():
			if i != first and bounds[i] < low:
				low = groups[i].lowest_vertex(rows, low)
		return low + axis.dot(world.origin)


var _avatar: MOTION
var _skin: Array[BodySkin] = []
var _bones := PackedInt32Array()


func _init(avatar: MOTION, region := PackedStringArray()) -> void:
	_avatar = avatar
	var anatomy := {}
	for role: String in avatar.semantic_bones:
		if role in ["Root", "BodyRoot"] or (not region.is_empty() and not region.has(role)):
			continue
		var bone := int(avatar.semantic_bones[role])
		if not anatomy.has(bone):
			anatomy[bone] = true
			_bones.append(bone)
	for mesh: MeshInstance3D in avatar.character.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh != null and mesh.skin != null:
			_skin.append(BodySkin.new(mesh, avatar.skeleton, anatomy, not region.is_empty()))


func lowest_bone_y() -> float:
	var low := INF
	for bone in _bones:
		low = minf(low, _avatar.skeleton.to_global(_avatar.skeleton.get_bone_global_pose(bone).origin).y)
	return low


func lowest_y() -> float:
	return lowest_along(Vector3.UP)


func lowest_along(axis: Vector3) -> float:
	var low := INF
	for skin in _skin:
		low = minf(low, skin.lowest_along(axis))
	if not is_finite(low):
		for bone in _bones:
			var point := _avatar.skeleton.to_global(_avatar.skeleton.get_bone_global_pose(bone).origin)
			low = minf(low, axis.dot(point))
	return low
