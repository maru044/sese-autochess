class_name LumineCrystalStrapon
extends RefCounted
## Attaches Lumine's translucent crystal strap-on accessory to GeneralSkeleton:Hips.
## Enabled ONLY during H scenes; hidden / absent in normal free-roam, daily, and combat.
## Features gentle soft-aiming + vertex-curve bending toward partner's mouth/chest/pelvis/hands
## with strict cone clamping and spring damping so it looks natural and never twists awkwardly.

const MODEL_PATH := "res://assets/characters/accessories/lumine_crystal_strapon.glb"
const CRYSTAL_SHADER := preload("res://shaders/render/crystal_strapon.gdshader")
const MOUNT_NAME := "LumineCrystalStraponMount"
const LOCAL_OFFSET := Vector3(0.0, -0.088, 0.082)
const LOCAL_ROT_DEG := Vector3(-12.0, 0.0, 0.0)
const SHAFT_LENGTH := 0.185

# Soft-aim limits (natural cone only; never twists backward or through thighs)
const MAX_AIM_DIST := 0.50
const MIN_AIM_DIST := 0.035
const MIN_FORWARD_DOT := 0.35
const MAX_ROOT_YAW_RAD := 0.24    # ~14 deg subtle root swivel
const MAX_ROOT_PITCH_UP := 0.30   # ~17 deg up
const MAX_ROOT_PITCH_DOWN := 0.22 # ~12.5 deg down
const MAX_BEND_YAW_RAD := 0.44    # ~25 deg smooth shaft curve
const MAX_BEND_PITCH_UP := 0.48   # ~27.5 deg up curve
const MAX_BEND_PITCH_DOWN := 0.36 # ~20.5 deg down curve
const SPRING_STIFFNESS := 52.0
const SPRING_DAMPING := 11.5

static var _cached_scene: PackedScene = null
static var _mat_gold: StandardMaterial3D = null
static var _mat_star: StandardMaterial3D = null


static func is_lumine_profile(char_id: String, vrm_path := "") -> bool:
	return char_id.to_lower() == "lumine" or vrm_path.to_lower().contains("lumine")


static func attach(actor: Node3D, h_active := false) -> BoneAttachment3D:
	if actor == null or not is_instance_valid(actor):
		return null
	var skeleton: Skeleton3D = actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return null
	var existing := skeleton.get_node_or_null(MOUNT_NAME) as BoneAttachment3D
	if existing != null:
		existing.visible = h_active
		return existing
	var hips_idx := skeleton.find_bone("Hips")
	if hips_idx < 0:
		return null
	if _cached_scene == null:
		_cached_scene = load(MODEL_PATH) as PackedScene
	if _cached_scene == null:
		push_warning("LumineCrystalStrapon: missing model " + MODEL_PATH)
		return null
	var mount := BoneAttachment3D.new()
	mount.name = MOUNT_NAME
	mount.bone_name = skeleton.get_bone_name(hips_idx)
	skeleton.add_child(mount)

	var prop := _cached_scene.instantiate() as Node3D
	if prop == null:
		mount.queue_free()
		return null
	prop.name = "CrystalStraponMesh"
	prop.position = LOCAL_OFFSET
	prop.rotation_degrees = LOCAL_ROT_DEG
	var bend_mats := _apply_crystal_materials(prop)
	mount.add_child(prop)
	mount.set_meta("bend_materials", bend_mats)
	mount.set_meta("aim_state", {
		"root_xy": Vector2.ZERO,
		"root_vel": Vector2.ZERO,
		"bend_xy": Vector2.ZERO,
		"bend_vel": Vector2.ZERO,
		"length_scale": 1.0,
		"last_target_kind": "none",
	})
	mount.visible = h_active
	return mount


static func set_h_active(actor: Node3D, active: bool) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	var skeleton: Skeleton3D = actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return
	var mount := skeleton.get_node_or_null(MOUNT_NAME) as BoneAttachment3D
	if mount != null:
		mount.visible = active
	elif active:
		attach(actor, true)


static func is_visible_on(actor: Node3D) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	var skeleton: Skeleton3D = actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return false
	var mount := skeleton.get_node_or_null(MOUNT_NAME) as BoneAttachment3D
	return mount != null and mount.visible


static func get_aim_state(actor: Node3D) -> Dictionary:
	if actor == null or not is_instance_valid(actor):
		return {}
	var skeleton: Skeleton3D = actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return {}
	var mount := skeleton.get_node_or_null(MOUNT_NAME) as BoneAttachment3D
	if mount == null or not mount.has_meta("aim_state"):
		return {}
	return mount.get_meta("aim_state")


static func update_soft_aim(actor: Node3D, partners: Array, delta: float, h_category := "") -> void:
	if actor == null or not is_instance_valid(actor):
		return
	var skeleton: Skeleton3D = actor.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return
	var mount := skeleton.get_node_or_null(MOUNT_NAME) as BoneAttachment3D
	if mount == null or not mount.visible:
		return
	var prop := mount.get_node_or_null("CrystalStraponMesh") as Node3D
	if prop == null:
		return
	var state: Dictionary = mount.get_meta("aim_state", {})
	if state.is_empty():
		return

	# Base rest frame of the prop in world space (un-swiveled)
	var rest_basis := Basis.from_euler(Vector3(deg_to_rad(LOCAL_ROT_DEG.x), deg_to_rad(LOCAL_ROT_DEG.y), deg_to_rad(LOCAL_ROT_DEG.z)))
	var rest_world := mount.global_transform * Transform3D(rest_basis, LOCAL_OFFSET)
	var origin := rest_world.origin
	var fwd := rest_world.basis.z.normalized()

	var best := _find_best_target(actor, partners, origin, fwd, h_category)
	var desired_root := Vector2.ZERO
	var desired_bend := Vector2.ZERO
	var desired_scale := 1.0
	var target_kind := "none"

	if not best.is_empty():
		target_kind = str(best.kind)
		var local_dir: Vector3 = (rest_world.basis.inverse() * best.dir).normalized()
		var raw_yaw := atan2(local_dir.x, maxf(local_dir.z, 0.05))
		var raw_pitch := atan2(local_dir.y, maxf(local_dir.z, 0.05))
		var weight: float = best.weight

		# Split deflection: ~38% gentle root swivel + ~62% smooth shaft curve
		var root_yaw := clampf(raw_yaw * 0.38 * weight, -MAX_ROOT_YAW_RAD, MAX_ROOT_YAW_RAD)
		var root_pitch := clampf(raw_pitch * 0.38 * weight, -MAX_ROOT_PITCH_DOWN, MAX_ROOT_PITCH_UP)
		var bend_yaw := clampf(raw_yaw * 0.62 * weight, -MAX_BEND_YAW_RAD, MAX_BEND_YAW_RAD)
		var bend_pitch := clampf(raw_pitch * 0.62 * weight, -MAX_BEND_PITCH_DOWN, MAX_BEND_PITCH_UP)

		desired_root = Vector2(root_yaw, root_pitch)
		desired_bend = Vector2(bend_yaw, bend_pitch)
		var dist: float = best.dist
		var raw_scale := clampf(dist / SHAFT_LENGTH, 0.88, 1.06)
		desired_scale = lerpf(1.0, raw_scale, weight * 0.65)

	var dt := clampf(delta, 0.0, 0.05)
	var root_xy: Vector2 = state.root_xy
	var root_vel: Vector2 = state.root_vel
	var bend_xy: Vector2 = state.bend_xy
	var bend_vel: Vector2 = state.bend_vel
	var length_scale: float = state.length_scale

	if dt <= 0.0001:
		# Instant snap for scrubbed/seeked frames
		root_xy = desired_root
		root_vel = Vector2.ZERO
		bend_xy = desired_bend
		bend_vel = Vector2.ZERO
		length_scale = desired_scale
	else:
		# Second-order spring damping for organic elasticity
		var r_acc := (desired_root - root_xy) * SPRING_STIFFNESS - root_vel * SPRING_DAMPING
		root_vel += r_acc * dt
		root_xy += root_vel * dt

		var b_acc := (desired_bend - bend_xy) * (SPRING_STIFFNESS * 0.85) - bend_vel * (SPRING_DAMPING * 0.9)
		bend_vel += b_acc * dt
		bend_xy += bend_vel * dt

		length_scale = lerpf(length_scale, desired_scale, clampf(dt * 10.0, 0.0, 1.0))

	state.root_xy = root_xy
	state.root_vel = root_vel
	state.bend_xy = bend_xy
	state.bend_vel = bend_vel
	state.length_scale = length_scale
	state.last_target_kind = target_kind

	# Apply subtle root swivel (pitch upward = -X rotation around local X; yaw right = +Y rotation)
	var swivel_rot := Vector3(
		deg_to_rad(LOCAL_ROT_DEG.x) - root_xy.y,
		root_xy.x,
		0.0
	)
	prop.rotation = swivel_rot

	# Apply synchronized smooth bend to outer crystal shaft AND inner faceted core
	var bend_mats: Array = mount.get_meta("bend_materials", [])
	for mat in bend_mats:
		if mat is ShaderMaterial:
			mat.set_shader_parameter("bend_xy", bend_xy)
			mat.set_shader_parameter("length_scale", length_scale)


static func _find_best_target(actor: Node3D, partners: Array, origin: Vector3, fwd: Vector3, h_category: String) -> Dictionary:
	var best := {}
	var best_score := INF
	var pref := ""
	var cat := h_category.to_lower()
	if cat.contains("oral") or cat.contains("mouth") or cat.contains("bj"):
		pref = "mouth"
	elif cat.contains("intercourse") or cat.contains("sex") or cat.contains("cowgirl") or cat.contains("back"):
		pref = "pelvis"
	elif cat.contains("paizuri") or cat.contains("foreplay"):
		pref = "chest"

	for p in partners:
		if p == null or p == actor or not is_instance_valid(p) or not (p is Node3D):
			continue
		if not (p as Node3D).visible:
			continue
		var p_skel: Skeleton3D = (p as Node3D).find_child("GeneralSkeleton", true, false) as Skeleton3D
		if p_skel == null:
			continue
		var candidates := _partner_points(p_skel)
		for kind: String in candidates:
			var pt: Vector3 = candidates[kind]
			var to_pt := pt - origin
			var dist := to_pt.length()
			if dist < MIN_AIM_DIST or dist > MAX_AIM_DIST:
				continue
			var dir := to_pt / dist
			var dot_val := fwd.dot(dir)
			if dot_val < MIN_FORWARD_DOT:
				continue
			# Smooth fade near cone boundary and outer distance so transitions never pop
			var cone_w := smoothstep(MIN_FORWARD_DOT, 0.72, dot_val)
			var dist_w := 1.0 - smoothstep(0.28, MAX_AIM_DIST, dist)
			var weight := cone_w * dist_w
			if weight <= 0.01:
				continue
			var score := dist * (0.72 if kind == pref else 1.0)
			if score < best_score:
				best_score = score
				best = {"kind": kind, "point": pt, "dir": dir, "dist": dist, "weight": weight}
	return best


static func _partner_points(skel: Skeleton3D) -> Dictionary:
	var pts := {}
	var head_i := skel.find_bone("Head")
	if head_i >= 0:
		var hg := skel.global_transform * skel.get_bone_global_pose(head_i)
		pts["mouth"] = hg.origin + hg.basis.z * 0.085 - hg.basis.y * 0.048
	var chest_i := skel.find_bone("Chest")
	if chest_i < 0:
		chest_i = skel.find_bone("Spine")
	if chest_i >= 0:
		var cg := skel.global_transform * skel.get_bone_global_pose(chest_i)
		pts["chest"] = cg.origin + cg.basis.z * 0.090
	var hips_i := skel.find_bone("Hips")
	if hips_i >= 0:
		var pg := skel.global_transform * skel.get_bone_global_pose(hips_i)
		pts["pelvis"] = pg.origin + pg.basis.z * 0.065 - pg.basis.y * 0.085
	var lh := skel.find_bone("LeftHand")
	var rh := skel.find_bone("RightHand")
	if lh >= 0 and rh >= 0:
		var lg := (skel.global_transform * skel.get_bone_global_pose(lh)).origin
		var rg := (skel.global_transform * skel.get_bone_global_pose(rh)).origin
		if lg.distance_to(rg) < 0.24:
			pts["hands"] = (lg + rg) * 0.5
	return pts


static func _ensure_static_materials() -> void:
	if _mat_gold == null:
		_mat_gold = StandardMaterial3D.new()
		_mat_gold.albedo_color = Color(0.95, 0.84, 0.58, 1.0)
		_mat_gold.metallic = 0.92
		_mat_gold.roughness = 0.18
	if _mat_star == null:
		_mat_star = StandardMaterial3D.new()
		_mat_star.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_star.albedo_color = Color(1.0, 0.82, 0.92, 0.85)
		_mat_star.roughness = 0.10
		_mat_star.metallic = 0.08
		_mat_star.emission_enabled = true
		_mat_star.emission = Color(1.0, 0.80, 0.92)
		_mat_star.emission_energy_multiplier = 0.75


static func _apply_crystal_materials(root: Node) -> Array:
	_ensure_static_materials()
	var mat_shaft := ShaderMaterial.new()
	mat_shaft.shader = CRYSTAL_SHADER
	mat_shaft.set_shader_parameter("shaft_length", SHAFT_LENGTH)

	var mat_core := ShaderMaterial.new()
	mat_core.shader = CRYSTAL_SHADER
	mat_core.set_shader_parameter("tint_color", Color(1.0, 0.76, 0.89, 1.0))
	mat_core.set_shader_parameter("rim_color", Color(1.0, 0.90, 0.96, 1.0))
	mat_core.set_shader_parameter("center_alpha", 0.62)
	mat_core.set_shader_parameter("rim_alpha", 0.90)
	mat_core.set_shader_parameter("inner_glow", 0.55)
	mat_core.set_shader_parameter("roughness_val", 0.12)
	mat_core.set_shader_parameter("shaft_length", SHAFT_LENGTH)

	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var n := mi.name.to_lower()
		if n.contains("shaft"):
			mi.material_override = mat_shaft
		elif n.contains("core"):
			mi.material_override = mat_core
		elif n.contains("star"):
			mi.material_override = _mat_star
		elif n.contains("gold") or n.contains("collar"):
			mi.material_override = _mat_gold
	return [mat_shaft, mat_core]
