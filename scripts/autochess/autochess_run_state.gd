class_name AutochessRunState
extends RefCounted
## A live read-only view of the shop's authoritative run and purchased instances.

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")

var shop: SHOP


func _init(run_shop: SHOP) -> void:
	shop = run_shop


func get_purchased_operators() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for units in [shop.board, shop.bench]:
		for unit: Dictionary in units:
			var char_id := String(unit.char_id)
			var config := shop.get_unit_config(char_id)
			result.append({
				"instance_id": int(unit.instance_id), "char_id": char_id, "star": int(unit.star),
				"display_name": String(config.get("display_name", char_id)),
				"vrm_path": String(config.get("vrm_path", "")), "deployed": unit.has("x"),
			})
	return result

