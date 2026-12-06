class_name AutochessHAnchorCatalog
extends RefCounted

const PROFILE_PATH := "res://data/autochess/h_animations_profile.json"
const ANCHOR_PATH := "res://data/autochess/h_interaction_anchors.json"
const PHASES := ["10:00", "11:00", "12:00", "13:00", "15:00+"]
const CONTACT_TYPES := [
	"floor_standing", "floor_kneeling", "floor_lying", "seat_low", "seat_high", "table_desk",
	"railing_fence", "wall_vertical", "pool_deep_edge", "pool_shallow_water", "bed_baked_elevated",
]
const ANCHOR_TYPES := [
	"floor_open", "bed_surface", "sofa_seat", "chair_seat", "stool_seat", "desk_surface",
	"table_surface", "railing_fence", "wall_vertical", "pool_deep_edge", "pool_shallow_water",
]
const FURNITURE_TYPES := ["bed_surface", "sofa_seat", "chair_seat", "stool_seat", "desk_surface", "table_surface"]
const MODE_ANCHOR_TYPES := {
	"floor_plane": ["floor_open", "pool_shallow_water"],
	"transferable_plane": ["floor_open", "bed_surface"],
	"fixed_height": FURNITURE_TYPES + ["railing_fence", "pool_deep_edge"],
	"vertical_plane": ["wall_vertical"],
}

var loaded := false
var last_error := ""

var _profiles: Dictionary = {}
var _anchors: Dictionary = {}
var _zones: Dictionary = {}
var _fits_by_anchor: Dictionary = {}
var _fits_by_animation: Dictionary = {}
var _load_attempted := false


func load_data() -> bool:
	if loaded:
		return true
	_load_attempted = true
	last_error = ""
	var profiles := _read(PROFILE_PATH)
	var anchors := _read(ANCHOR_PATH)
	if not last_error.is_empty():
		return false
	var profile_index := _index(profiles, "animations", _valid_profile)
	var anchor_index := _index(anchors, "anchors", _valid_anchor)
	if not last_error.is_empty():
		return false
	var animation_ids := profile_index.keys()
	for anchor: Dictionary in anchor_index.values():
		if anchor.has("excluded_animation_ids") and not _valid_choices(anchor.excluded_animation_ids, animation_ids):
			last_error = "Invalid furniture clearance exclusions: " + String(anchor.id)
			return false
	_profiles = profile_index
	_anchors = anchor_index
	_build_matches()
	loaded = true
	return true


func get_animation_profile(anim_id: String) -> Dictionary:
	return _profiles.get(anim_id, {}).duplicate(true) if _ensure_loaded() else {}


func get_anchor(anchor_id: String) -> Dictionary:
	return _anchors.get(anchor_id, {}).duplicate(true) if _ensure_loaded() else {}


func list_anchors() -> Array:
	return _anchors.values().duplicate(true) if _ensure_loaded() else []


func list_anchors_by_zone(zone_id: String, phase_id: String = "") -> Array:
	var result: Array = []
	if not _ensure_loaded():
		return result
	for anchor: Dictionary in _zones.get(zone_id, []):
		if _phase_matches(anchor, phase_id):
			result.append(anchor.duplicate(true))
	return result


func list_compatible_animations_for_anchor(anchor_id: String, max_actors: int = 3) -> Array:
	var result: Array = []
	if not _ensure_loaded():
		return result
	for fit: Dictionary in _fits_by_anchor.get(anchor_id, []):
		var profile: Dictionary = _profiles[fit.anim_id]
		if int(profile.actor_count) <= max_actors:
			var row := profile.duplicate(true)
			row.merge(fit, true)
			result.append(row)
	return result


func list_compatible_anchors_for_animation(anim_id: String, phase_id: String = "") -> Array:
	var result: Array = []
	if not _ensure_loaded():
		return result
	for fit: Dictionary in _fits_by_animation.get(anim_id, []):
		var anchor: Dictionary = _anchors[fit.anchor_id]
		if _phase_matches(anchor, phase_id):
			var row := anchor.duplicate(true)
			row.merge(fit, true)
			result.append(row)
	return result


## Transform of the authored shared stage. y_offset is relative to the anchor's floor Y.
## height_delta_m is the signed plane adjustment before adding the profile's root correction.
## Apply this transform once to the group root. The collision flag concerns the anchor furniture only.
func compute_group_transform(anchor_id: String, anim_id: String) -> Dictionary:
	if not _ensure_loaded() or not _anchors.has(anchor_id):
		return {}
	for fit: Dictionary in _fits_by_anchor[anchor_id]:
		if fit.anim_id == anim_id:
			var origin: Vector3 = fit.recommended_world_origin
			return {
				"origin": origin,
				"yaw_rad": fit.yaw_rad,
				"y_offset": fit.recommended_y_offset,
				"height_delta_m": fit.height_delta_m,
				"contact_local": fit.contact_local, "support_position": fit.support_position,
				"standing_normal": fit.standing_normal,
				"transform": Transform3D(Basis(Vector3.UP, fit.yaw_rad), origin),
				"disable_furniture_collision": fit.disable_furniture_collision,
			}
	return {}


func _ensure_loaded() -> bool:
	return loaded or (not _load_attempted and load_data())


func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_error = "Cannot open " + path
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK or not parser.data is Dictionary:
		last_error = "Invalid JSON object " + path
		return {}
	return parser.data


func _index(data: Dictionary, key: String, valid: Callable) -> Dictionary:
	var rows: Variant = data.get(key)
	if data.get("schema") != 1 or not rows is Array or rows.is_empty():
		last_error = "Invalid schema or empty " + key
		return {}
	var indexed := {}
	for row: Variant in rows:
		if not row is Dictionary or not valid.call(row):
			last_error = "Invalid %s row %s" % [key, row.get("id", "?") if row is Dictionary else "?"]
			return {}
		if indexed.has(row.id):
			last_error = "Duplicate %s id %s" % [key, row.id]
			return {}
		indexed[row.id] = row
	return indexed


func _valid_profile(row: Dictionary) -> bool:
	if not _has_text(row, ["id", "pack_id", "display_name", "category", "notes"]):
		return false
	var roles: Variant = row.get("roles")
	var mode: Variant = row.get("support_mode")
	return mode is String and MODE_ANCHOR_TYPES.has(mode) \
		and _valid_choices(row.get("allowed_anchor_types"), MODE_ANCHOR_TYPES[mode]) \
		and row.get("contact_type") in CONTACT_TYPES and row.get("actor_group_policy") == "rigid_group" \
		and _actor_count(row.get("actor_count")) and roles is Array and roles.size() == int(row.actor_count) \
		and _valid_choices(roles, ["A", "B", "C"]) and row.get("disable_furniture_collision") is bool \
		and _number(row.get("root_y_offset")) and absf(row.root_y_offset) <= 1.0 \
		and _number(row.get("reference_surface_y")) and absf(row.reference_surface_y) <= 2.5 \
		and _number(row.get("height_tolerance_m")) and row.height_tolerance_m > 0.0 and row.height_tolerance_m <= 0.30 \
		and _numbers(row.get("reference_contact_xz"), 2) and _unit_xz(row.get("reference_facing_xz")) \
		and _number(row.get("default_master_slot")) and row.default_master_slot == floorf(row.default_master_slot) \
		and row.default_master_slot >= -1 and row.default_master_slot < row.actor_count \
		and (row.actor_count > 1 or row.default_master_slot == -1) \
		and row.get("slot_role_label") is Array and row.slot_role_label.size() == int(row.actor_count) \
		and row.slot_role_label.all(func(label): return label is String and not label.is_empty())


func _valid_anchor(row: Dictionary) -> bool:
	if not _has_text(row, ["id", "name", "zone_id", "floor_id", "notes"]):
		return false
	if row.get("anchor_type") not in ANCHOR_TYPES or not _valid_choices(row.get("allowed_phases"), PHASES) \
		or not _actor_count(row.get("max_actors")) or not _unit_xz(row.get("facing_normal")) \
		or not _numbers(row.get("world_origin"), 3) or not _numbers(row.get("interact_pos"), 3) \
		or not _number(row.get("floor_world_y")) or not _number(row.get("surface_rel_y")) \
		or not _number(row.get("collision_rel_y")) or absf(row.floor_world_y - row.world_origin[1]) > 0.0001:
		return false
	if row.anchor_type != "wall_vertical":
		return not row.has("vertical_span_rel_y")
	var span: Variant = row.get("vertical_span_rel_y")
	return _numbers(span, 2) and span[0] < span[1] and row.surface_rel_y >= span[0] and row.surface_rel_y <= span[1]


func _has_text(row: Dictionary, keys: Array) -> bool:
	for key: String in keys:
		if not row.get(key) is String or row[key].strip_edges().is_empty():
			return false
	return true


func _valid_choices(values: Variant, choices: Array) -> bool:
	if not values is Array or values.is_empty():
		return false
	var seen := {}
	for value: Variant in values:
		if not value is String or value not in choices or seen.has(value):
			return false
		seen[value] = true
	return true


func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)


func _numbers(value: Variant, count: int) -> bool:
	return value is Array and value.size() == count and value.all(_number)


func _actor_count(value: Variant) -> bool:
	return _number(value) and float(value) == floorf(value) and value >= 1 and value <= 3


func _unit_xz(value: Variant) -> bool:
	return _numbers(value, 2) and absf(_xz(value).length_squared() - 1.0) < 0.0001


func _phase_matches(anchor: Dictionary, phase_id: String) -> bool:
	return phase_id.is_empty() or phase_id in anchor.allowed_phases


func _xz(values: Array) -> Vector2:
	return Vector2(values[0], values[1])


func _build_matches() -> void:
	for anchor: Dictionary in _anchors.values():
		if not _zones.has(anchor.zone_id):
			_zones[anchor.zone_id] = []
		_zones[anchor.zone_id].append(anchor)
		var matches: Array = []
		for profile: Dictionary in _profiles.values():
			var fit := _match(anchor, profile)
			if fit.is_empty():
				continue
			matches.append(fit)
			if not _fits_by_animation.has(profile.id):
				_fits_by_animation[profile.id] = []
			_fits_by_animation[profile.id].append(fit)
		matches.sort_custom(func(a, b): return _fits_before(a, b, "anim_id"))
		_fits_by_anchor[anchor.id] = matches
	for matches: Array in _fits_by_animation.values():
		matches.sort_custom(func(a, b): return _fits_before(a, b, "anchor_id"))


func _fits_before(a: Dictionary, b: Dictionary, key: String) -> bool:
	var delta_a := absf(a.height_delta_m)
	var delta_b := absf(b.height_delta_m)
	return a[key] < b[key] if is_equal_approx(delta_a, delta_b) else delta_a < delta_b


func _match(anchor: Dictionary, profile: Dictionary) -> Dictionary:
	if anchor.anchor_type not in profile.allowed_anchor_types or int(profile.actor_count) > int(anchor.max_actors):
		return {}
	if profile.id in anchor.get("excluded_animation_ids", []):
		return {}
	var height_delta := 0.0
	match profile.support_mode:
		"transferable_plane":
			height_delta = anchor.surface_rel_y - profile.reference_surface_y
		"fixed_height":
			height_delta = anchor.surface_rel_y - profile.reference_surface_y
		"vertical_plane":
			var span: Array = anchor.vertical_span_rel_y
			height_delta = clampf(profile.reference_surface_y, span[0], span[1]) - profile.reference_surface_y
	if profile.support_mode in ["fixed_height", "vertical_plane"] and absf(height_delta) > float(profile.height_tolerance_m) + 0.00001:
		return {}
	var y_offset: float = profile.root_y_offset + (0.0 if profile.get("keep_ground_height", false) else height_delta)
	# Both directions point away from the furniture toward usable space.
	# Godot positive yaw rotates local +Z toward +X.
	var normal := _xz(anchor.facing_normal)
	var is_bed: bool = anchor.anchor_type == "bed_surface"
	var source_normal := _xz(profile.get("bed_facing_xz", profile.reference_facing_xz) if is_bed else profile.reference_facing_xz)
	var contact := _xz(profile.get("bed_contact_xz", profile.reference_contact_xz) if is_bed else profile.reference_contact_xz)
	var correction: Dictionary = profile.get("anchor_placement", {}).get(anchor.id, {})
	var yaw_bias := deg_to_rad(float(profile.get("yaw_offset_deg", 0.0)) + float(correction.get("yaw_offset_deg", 0.0)))
	var yaw := wrapf(atan2(normal.x, normal.y) - atan2(source_normal.x, source_normal.y) + yaw_bias, -PI, PI)
	var contact_local := Vector3(contact.x, 0.0, contact.y)
	var rotated_contact := Basis(Vector3.UP, yaw) * contact_local
	var inset: float = profile.get("anchor_inset_m", 0.0) + correction.get("anchor_inset_m", 0.0)
	var side := Vector3(normal.x, 0.0, normal.y)
	var support_position := Vector3(anchor.world_origin[0], anchor.floor_world_y + y_offset, anchor.world_origin[2]) \
		+ side * inset
	var origin := support_position - rotated_contact
	return {
		"anchor_id": anchor.id, "anim_id": profile.id, "yaw_rad": yaw,
		"recommended_world_origin": origin, "recommended_y_offset": y_offset, "height_delta_m": height_delta,
		"contact_local": contact_local, "support_position": support_position, "standing_normal": side,
		"disable_furniture_collision": profile.disable_furniture_collision and anchor.anchor_type in FURNITURE_TYPES,
	}

