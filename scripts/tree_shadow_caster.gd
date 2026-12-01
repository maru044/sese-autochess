extends Node3D

const LAYER := 20


func _ready() -> void:
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		mesh.set_layer_mask_value(LAYER, true)
