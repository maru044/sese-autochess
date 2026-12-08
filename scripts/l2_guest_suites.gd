extends Node3D
## Use the pavilion's existing surfaces for warm ceiling bounce, with a local light mask.

const FURNISHING := preload("res://shaders/render/lounge_furnishing.gdshader")
const ROOM_LIGHT_LAYER := 11

@export var pavilion: Node3D

func _ready() -> void:
	var finishes: Dictionary[String, ShaderMaterial] = {}
	for surface_mesh: MeshInstance3D in $Furnishings.find_children("*", "MeshInstance3D", true, false):
		_remove_decorative_bed_pillows(surface_mesh)
		surface_mesh.set_layer_mask_value(ROOM_LIGHT_LAYER, true)
		for surface in surface_mesh.mesh.get_surface_count():
			var source := surface_mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null:
				continue
			var finish_name := source.resource_name
			var finish_type := 0
			if finish_name.ends_with("_Teak"):
				finish_type = 1
			elif finish_name.ends_with("_Stone"):
				finish_type = 2
			elif not finish_name.ends_with("_Linen"):
				continue
			if not finishes.has(finish_name):
				var material := ShaderMaterial.new()
				material.shader = FURNISHING
				material.set_shader_parameter("base_color", source.albedo_color)
				material.set_shader_parameter("surface_roughness", source.roughness)
				material.set_shader_parameter("finish_type", finish_type)
				finishes[finish_name] = material
			surface_mesh.set_surface_override_material(surface, finishes[finish_name])

	for surface_path: NodePath in [^"01_WhiteShell", ^"11_Partitions", ^"02_TeakDeck"]:
		var architecture := pavilion.get_node(surface_path) as MeshInstance3D
		architecture.set_layer_mask_value(ROOM_LIGHT_LAYER, true)

static func _remove_decorative_bed_pillows(bed: MeshInstance3D) -> void:
	var bed_name := String(bed.name)
	if not bed_name.ends_with("_Duvet_and_Bolstered_Bed"):
		return
	var original := bed.mesh as ArrayMesh
	if original == null:
		return
	var pillow_material := bed_name.trim_suffix("_Duvet_and_Bolstered_Bed").trim_prefix("L2_") + "_Deep_Linen"
	var pillow_surface := -1
	var seam_surface := -1
	for surface in original.get_surface_count():
		var material := original.surface_get_material(surface)
		if material == null:
			continue
		if material.resource_name == pillow_material:
			pillow_surface = surface
		elif material.resource_name == "Guest_Thread_Linen":
			seam_surface = surface
	if pillow_surface < 0:
		return

	# The coloured cushions have a dedicated fabric surface, but their piping
	# shares a surface with the lower bed-frame seam. Remove the piping too.
	var cleared := original.duplicate() as ArrayMesh
	cleared.shadow_mesh = null # The imported shadow mesh still includes the pillows.
	var replaced_seam := false
	if seam_surface >= 0:
		var bounds := _pillow_bounds(original, pillow_surface)
		replaced_seam = _append_trimmed_piping(cleared, seam_surface, bounds)
	cleared.surface_remove(pillow_surface)
	if replaced_seam:
		cleared.surface_remove(seam_surface - int(seam_surface > pillow_surface))
	bed.mesh = cleared


static func _pillow_bounds(mesh: ArrayMesh, surface: int) -> AABB:
	var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var bounds := AABB(vertices[0], Vector3.ZERO)
	for vertex in vertices:
		bounds = bounds.expand(vertex)
	return bounds.grow(0.012) # Allow the narrow piping to protrude from the fabric.


static func _append_trimmed_piping(mesh: ArrayMesh, surface: int, pillow_bounds: AABB) -> bool:
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if pillow_bounds.has_point(vertices[a]) and pillow_bounds.has_point(vertices[b]) and pillow_bounds.has_point(vertices[c]):
			continue
		kept.append(a)
		kept.append(b)
		kept.append(c)
	if kept.is_empty() or kept.size() == indices.size():
		return false
	arrays[Mesh.ARRAY_INDEX] = kept
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var trimmed := mesh.get_surface_count() - 1
	mesh.surface_set_name(trimmed, mesh.surface_get_name(surface))
	mesh.surface_set_material(trimmed, mesh.surface_get_material(surface))
	return true
