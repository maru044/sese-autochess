class_name AutochessWeaponAttachment
extends RefCounted

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const ARSENAL_PATH := "res://data/autochess/weapon_arsenal.json"
const ALLY_THEME := &"abyss_violet"
const ENEMY_THEME := &"frost_blue"
const MATERIAL_SLOTS := [&"Mat_Silicone", &"Mat_RoseGold", &"Mat_AccentCore", &"Mat_Ribbon"]
const ACTOR_LAYERS := 1 | (1 << 15) | (1 << 16) | (1 << 17)
const REFERENCE_PALM_LENGTH := 0.069

static var _arsenal: Dictionary = {}
static var _config_loaded := false
static var _scenes: Dictionary[String, PackedScene] = {}
static var _materials: Dictionary[String, Dictionary] = {}
static var _pulse_entries: Array[Dictionary] = []
static var _last_pulse_frame := -1

var theme: StringName
var star := 0
var _group: StringName
var _skeleton: Skeleton3D
var _attachments: Array[BoneAttachment3D] = []
var _surfaces: Array[Dictionary] = []
var _visible := false


static func _config() -> Dictionary:
	if not _config_loaded:
		_config_loaded = true
		var source: Variant = JSON.parse_string(FileAccess.get_file_as_string(ARSENAL_PATH))
		if source is Dictionary and source.get("schema") == 1:
			_arsenal = source
		else:
			push_error("Could not load the weapon arsenal config")
	return _arsenal


static func entries_for(group: StringName) -> Array:
	return _config().get("weapon_groups", {}).get(String(group), []).duplicate(true)


static func material_slot(material: Material) -> StringName:
	if material != null:
		for slot: StringName in MATERIAL_SLOTS:
			if material.resource_name.begins_with(slot):
				return slot
	return &""


func equip(avatar: MOTION, group: StringName, palette: StringName, rank: int) -> bool:
	if not is_instance_valid(avatar) or not is_instance_valid(avatar.skeleton):
		return false
	rank = clampi(rank, 1, 3)
	if _skeleton != avatar.skeleton or _group != group:
		dispose()
		var entries := entries_for(group)
		if entries.is_empty():
			return false
		_skeleton = avatar.skeleton
		_group = group
		for entry: Dictionary in entries:
			if not _attach(avatar, entry):
				dispose()
				return false
	if theme != palette or star != rank:
		var materials := _theme_materials(palette, rank)
		if materials.is_empty():
			dispose()
			return false
		for surface in _surfaces:
			surface.mesh.set_surface_override_material(surface.index, materials[surface.slot])
		theme = palette
		star = rank
	set_weapon_visible(true)
	return true


func set_weapon_visible(visible: bool) -> void:
	if visible == _visible:
		return
	_visible = visible
	for attachment in _attachments:
		if is_instance_valid(attachment):
			attachment.visible = visible


func dispose() -> void:
	_surfaces.clear()
	for attachment in _attachments:
		if is_instance_valid(attachment):
			attachment.free()
	_attachments.clear()
	_visible = false
	_skeleton = null
	_group = &""
	theme = &""
	star = 0


func _attach(avatar: MOTION, entry: Dictionary) -> bool:
	var bone := int(avatar.semantic_bones.get(entry.bone, -1))
	if bone < 0:
		return false
	var path: String = entry.model
	if not _scenes.has(path):
		var packed := load(path) as PackedScene
		if packed == null:
			return false
		_scenes[path] = packed
	var attachment := BoneAttachment3D.new()
	attachment.name = "Arsenal" + String(entry.bone)
	attachment.visible = false
	_skeleton.add_child(attachment)
	attachment.bone_name = _skeleton.get_bone_name(bone)
	attachment.transform = _skeleton.get_bone_global_pose(bone)
	_attachments.append(attachment)

	var model := _scenes[path].instantiate() as Node3D
	if model == null:
		return false
	var grip := Node3D.new()
	grip.name = "Grip"
	attachment.add_child(grip)
	# Hand-local +Y runs toward the knuckles. Scale wrist offsets to the actual palm.
	var middle_bone := String(entry.bone).trim_suffix("Hand") + "MiddleProximal"
	var middle := int(avatar.semantic_bones.get(middle_bone, -1))
	var palm_ratio := 1.0
	if middle >= 0:
		var hand_rest := avatar.rest_world[bone]
		var knuckle := hand_rest.affine_inverse() * avatar.rest_world[middle].origin
		palm_ratio = knuckle.length() / REFERENCE_PALM_LENGTH
	grip.position = _vector(entry.position) * palm_ratio
	grip.rotation_degrees = _vector(entry.rotation_deg)
	grip.scale = Vector3.ONE * float(entry.scale)
	grip.add_child(model)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for mesh: MeshInstance3D in meshes:
		mesh.layers = ACTOR_LAYERS
		for surface in mesh.mesh.get_surface_count():
			var slot := material_slot(mesh.mesh.surface_get_material(surface))
			if not slot.is_empty():
				_surfaces.append({"mesh": mesh, "index": surface, "slot": slot})
	return true


static func _theme_materials(palette: StringName, rank: int) -> Dictionary:
	var key := "%s:%d" % [palette, rank]
	if _materials.has(key):
		return _materials[key]
	var colors: Dictionary = _config().get("themes", {}).get(String(palette), {})
	if colors.is_empty():
		return {}
	var tier: Dictionary = _config().star_tiers[str(rank)]
	var overrides := {}
	for slot: StringName in MATERIAL_SLOTS:
		var values: Dictionary = colors[String(slot)]
		var material := StandardMaterial3D.new()
		material.resource_name = "%s_%s_%d" % [slot, palette, rank]
		material.albedo_color = Color(values.color)
		material.metallic = float(values.get("metallic", 0.0))
		material.roughness = float(values.roughness)
		if slot == &"Mat_RoseGold":
			material.roughness *= float(tier.metal_roughness_multiplier)
		if values.has("clearcoat"):
			material.clearcoat_enabled = true
			material.clearcoat = float(values.clearcoat)
			material.clearcoat_roughness = float(values.get("clearcoat_roughness", 0.25))
		if values.has("emission_energy"):
			var energy := float(values.emission_energy) * float(tier.emission_multiplier)
			material.emission_enabled = true
			material.emission = material.albedo_color
			material.emission_energy_multiplier = energy
			if float(tier.pulse) > 0.0:
				_pulse_entries.append({"material": material, "energy": energy, "amplitude": float(tier.pulse)})
		overrides[slot] = material
	_materials[key] = overrides
	return overrides


static func update_pulse() -> void:
	var frame := Engine.get_process_frames()
	if frame == _last_pulse_frame:
		return
	_last_pulse_frame = frame
	_apply_pulse(float(Time.get_ticks_msec()) / 1000.0)


static func _apply_pulse(seconds: float) -> void:
	var wave := sin(seconds * 3.0)
	for entry in _pulse_entries:
		entry.material.emission_energy_multiplier = entry.energy * (1.0 + entry.amplitude * wave)


static func _vector(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))
