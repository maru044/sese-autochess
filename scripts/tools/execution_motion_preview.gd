extends "res://scripts/tools/character_mmd_vrm_validation.gd"
## Dedicated preview scene for curated execution, death/struggle, and corpse-carry motions.

func _get_catalog_path() -> String:
	return "res://assets/animations/execution_preview/catalog.json"

func _is_h_preview() -> bool:
	return false
