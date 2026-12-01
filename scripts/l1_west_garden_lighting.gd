extends "res://scripts/l1_public_lounge.gd"
## The recessed uplights illuminate foliage without spilling onto the player or the deck.

const PLANT_ACCENT_LAYER := 14


func _ready() -> void:
	super._ready()
	for plant: MeshInstance3D in $Joinery/GardenPlanting.find_children("*", "MeshInstance3D", true, false):
		plant.set_layer_mask_value(PLANT_ACCENT_LAYER, true)
