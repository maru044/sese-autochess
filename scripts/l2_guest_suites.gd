extends Node3D
## Use the pavilion's existing surfaces for warm ceiling bounce, with a local light mask.

const FURNISHING := preload("res://shaders/render/lounge_furnishing.gdshader")
const ROOM_LIGHT_LAYER := 11

@export var pavilion: Node3D

func _ready() -> void:
	var finishes: Dictionary[String, ShaderMaterial] = {}
	for surface_mesh: MeshInstance3D in $Furnishings.find_children("*", "MeshInstance3D", true, false):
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
