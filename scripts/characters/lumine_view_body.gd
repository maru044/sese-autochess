extends RefCounted
## One local view of the staged Lumine only. No mutation of the imported VRM,
## its materials, the player avatar, or other participants' render layers.
const MODEL := "res://assets/characters/roster/lumine/lumine.vrm"
const SURFACES := ["颜","颜2","白目","眉","二重","睫","口","齿","星目","髪","目","头饰","花蕊",
	"衣","飘带","裙","南瓜裤","肌","元素+","髪+"]
const BODY := [13,14,15,16,17,18]

var source: MeshInstance3D
var proxy: MeshInstance3D
var _original_shadow: GeometryInstance3D.ShadowCastingSetting
var _showing := false


func prepare(character: Node3D, skeleton: Skeleton3D, head: int) -> bool:
	if not is_instance_valid(character) or character.scene_file_path != MODEL:
		return false
	for node: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		if node.mesh is ArrayMesh and node.mesh.get_surface_count() == SURFACES.size():
			source = node
			break
	if source == null or source.skin == null or source.get_node_or_null(source.skeleton) != skeleton:
		return false
	var original := source.mesh as ArrayMesh
	for i in SURFACES.size():
		if original.surface_get_name(i) != SURFACES[i]:
			return false
	# Head-attached geometry also occurs on the otherwise indispensable 衣 and 肌.
	var head_joints := {}
	for j in source.skin.get_bind_count():
		var bone := source.skin.get_bind_bone(j)
		if bone < 0:
			bone = skeleton.find_bone(source.skin.get_bind_name(j))
		while bone >= 0:
			if bone == head:
				head_joints[j] = true
				break
			bone = skeleton.get_bone_parent(bone)
	if head_joints.is_empty():
		return false
	var result := ArrayMesh.new()
	for i: int in BODY:
		var data := original.surface_get_arrays(i)
		if i in [13,17] and not _trim(data, head_joints):
			return false
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		result.surface_set_material(result.get_surface_count()-1, source.get_active_material(i))
	proxy = MeshInstance3D.new()
	proxy.name = "FirstPersonBody"
	proxy.hide()
	proxy.mesh = result
	proxy.transform = source.transform
	proxy.layers = source.layers
	proxy.skeleton = source.skeleton
	proxy.skin = source.skin
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	source.get_parent().add_child(proxy)
	return true


static func _trim(data: Array, head_joints: Dictionary) -> bool:
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	if vertices.is_empty() or bones.is_empty() or bones.size() != weights.size() or indices.is_empty():
		return false
	var stride := bones.size() / vertices.size()
	var hidden := PackedByteArray()
	for k in vertices.size():
		var weight := 0.0
		for q in stride:
			var j := k*stride + q
			if head_joints.has(bones[j]):
				weight += weights[j]
		hidden.append(1 if weight >= 0.999 else 0)
	var kept := PackedInt32Array()
	for j in range(0, indices.size(), 3):
		if hidden[indices[j]] and hidden[indices[j+1]] and hidden[indices[j+2]]:
			continue
		for q in 3:
			kept.append(indices[j+q])
	if kept.is_empty() or kept.size() == indices.size():
		return false
	data[Mesh.ARRAY_INDEX] = kept
	return true


func set_first_person(active: bool) -> void:
	if active == _showing:
		return
	if active:
		_original_shadow = source.cast_shadow
		source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		sync()
		proxy.show()
	else:
		if is_instance_valid(source):
			source.cast_shadow = _original_shadow
		if is_instance_valid(proxy):
			proxy.hide()
	_showing = active


func sync() -> void:
	# The 1F lounge light rig can relink the original mesh after loading.
	if proxy.layers != source.layers:
		proxy.layers = source.layers


func dispose() -> void:
	set_first_person(false)
	if is_instance_valid(proxy):
		proxy.queue_free()
	proxy = null
	source = null
