extends Node3D
## Applies the furnishing finishes and links the window fill to the room geometry.

const FURNISHING := preload("res://shaders/render/lounge_furnishing.gdshader")
const PAVILION_RECEIVERS := [^"01_WhiteShell", ^"02_TeakDeck", ^"08_Courtyard", ^"11_Partitions"]
const FINISH_TYPES := {
	&"Lounge_IvoryLinen": 0,
	&"Lounge_OatLinen": 0,
	&"Lounge_SageLinen": 0,
	&"Lounge_SageDark": 0,
	&"Dining_Marine_Blue_Weave": 0,
	&"Lounge_HoneyTeak": 1,
	&"Lounge_PaleTeak": 1,
	&"Lounge_TeakShade": 1,
	&"Lounge_Limestone": 2,
	&"Lounge_IvoryStone": 2,
}

@export var pavilion: Node3D
@export_range(1, 20) var daylight_receiver_layer := 18


func _ready() -> void:
	var daylight_mask := 1 << (daylight_receiver_layer - 1)
	for light: AreaLight3D in $Daylight.get_children():
		light.light_cull_mask = daylight_mask
	if pavilion != null:
		for path in PAVILION_RECEIVERS:
			var receiver := pavilion.get_node_or_null(path) as MeshInstance3D
			if receiver != null:
				receiver.set_layer_mask_value(daylight_receiver_layer, true)

	var shared_finishes: Dictionary[StringName, ShaderMaterial] = {}
	for instance: MeshInstance3D in $Joinery.find_children("*", "MeshInstance3D", true, false):
		instance.set_layer_mask_value(daylight_receiver_layer, true)
		for index in instance.mesh.get_surface_count():
			var source := instance.mesh.surface_get_material(index) as StandardMaterial3D
			if source == null or not FINISH_TYPES.has(source.resource_name):
				continue
			var name_key := StringName(source.resource_name)
			if not shared_finishes.has(name_key):
				var finish := ShaderMaterial.new()
				finish.shader = FURNISHING
				finish.set_shader_parameter("base_color", source.albedo_color)
				finish.set_shader_parameter("surface_roughness", source.roughness)
				finish.set_shader_parameter("finish_type", FINISH_TYPES[name_key])
				shared_finishes[name_key] = finish
			instance.set_surface_override_material(index, shared_finishes[name_key])
