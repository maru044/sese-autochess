class_name LumineTactilePoser
extends Node
## Pose-first natural groping controller for Lumine (chest fondle & forward-palm crotch fondle).
## Prioritizes anatomically clean, self-collision-free poses in Lumine's own body frame,
## with gentle clamped height/mouse steering instead of forcing hard IK across her torso.

var lumine_actor: Node3D = null
var _bones: Dictionary
var _contact: Dictionary = {"active": false, "kind": "none", "point": Vector3.ZERO, "normal": Vector3.BACK}
var _reach_weight := 0.0
var _crotch_weight := 0.0
var _active_kind := "none"
var _rub_phase := 0.0
var _height_nudge := 0.0
var _lateral_nudge := 0.0


func _init() -> void:
	process_priority = 10


func attach_to(p_lumine_actor: Node3D, bones: Dictionary = {}) -> void:
	lumine_actor = p_lumine_actor
	_bones = bones
	_reach_weight = 0.0
	_crotch_weight = 0.0
	_active_kind = "none"
	_rub_phase = 0.0
	_height_nudge = 0.0
	_lateral_nudge = 0.0
	if lumine_actor != null and is_instance_valid(lumine_actor) and get_parent() != lumine_actor:
		if get_parent() != null:
			get_parent().remove_child(self)
		lumine_actor.add_child(self)


func set_contact(contact: Dictionary) -> void:
	_contact = contact


func _process(delta: float) -> void:
	if lumine_actor == null or not is_instance_valid(lumine_actor) or not lumine_actor.is_visible_in_tree():
		return
	if not ("skeleton" in lumine_actor) or lumine_actor.skeleton == null:
		return
	var skel: Skeleton3D = lumine_actor.skeleton
	var bones: Dictionary = lumine_actor.semantic_bones if _bones.is_empty() else _bones

	var is_active: bool = bool(_contact.get("active", false))
	var kind: String = str(_contact.get("kind", "none"))
	if is_active:
		_active_kind = kind
		_rub_phase += delta * 5.2

	var goal_reach := 1.0 if is_active else 0.0
	var goal_crotch := 1.0 if (is_active and kind == "crotch") else 0.0
	_reach_weight = lerpf(_reach_weight, goal_reach, clampf(delta * 9.0, 0.0, 1.0))
	_crotch_weight = lerpf(_crotch_weight, goal_crotch, clampf(delta * 9.0, 0.0, 1.0))

	if _reach_weight < 0.005:
		return

	# Gentle clamped steering toward target height & lateral offset (never drags arm across torso)
	var shoulder_idx: int = bones.get("RightUpperArm", -1)
	var shoulder_y := lumine_actor.global_position.y + 1.21
	if shoulder_idx >= 0:
		shoulder_y = (skel.global_transform * skel.get_bone_global_pose(shoulder_idx)).origin.y
	if is_active:
		var pt: Vector3 = _contact.point
		var ref_y := (shoulder_y - 0.38) if kind == "crotch" else (shoulder_y - 0.12)
		var goal_h := clampf((pt.y - ref_y) * 0.9, -0.22, 0.24)
		var local_pt := lumine_actor.to_local(pt)
		var goal_lat := clampf(local_pt.x * 0.45, -0.14, 0.14)
		_height_nudge = lerpf(_height_nudge, goal_h, clampf(delta * 10.0, 0.0, 1.0))
		_lateral_nudge = lerpf(_lateral_nudge, goal_lat, clampf(delta * 10.0, 0.0, 1.0))

	# 1. Gentle natural forward lean (chest ~7 deg, crotch ~10 deg)
	var lean_rad := lerpf(deg_to_rad(7.0), deg_to_rad(10.0), _crotch_weight) * _reach_weight
	_add_local_rot(skel, bones.get("Spine", -1), Quaternion(Vector3.RIGHT, lean_rad * 0.55))
	_add_local_rot(skel, bones.get("Chest", -1), Quaternion(Vector3.RIGHT, lean_rad * 0.45))
	skel.force_update_all_bone_transforms()

	# 2. Build clean anatomical arm directions in Lumine's own body frame (+Z forward, +Y up, +X left)
	var side := "Left" if _active_kind == "chest_r" else "Right"
	var out_x := 1.0 if side == "Left" else -1.0 # outward away from Lumine's own ribcage
	var rub_x := sin(_rub_phase) * 0.055 * _reach_weight
	var rub_y := cos(_rub_phase * 1.15) * 0.045 * _reach_weight

	var upper_local: Vector3
	var lower_local: Vector3
	var palm_local: Vector3
	var finger_local: Vector3

	if _active_kind == "crotch":
		# Subtle standing crotch fondle: arm hangs naturally down with slight forward reach, palm facing forward
		upper_local = Vector3(out_x * 0.14, -0.95, 0.24).normalized()
		lower_local = Vector3(-out_x * 0.08 + _lateral_nudge * 0.5 + rub_x * 0.6, -0.78 + _height_nudge * 0.35 + rub_y * 0.5, 0.58).normalized()
		palm_local = Vector3(0.0, 0.05, 0.99).normalized()
		finger_local = Vector3(-out_x * 0.06, -0.82, 0.57).normalized()
	else:
		# Natural chest-fondling reach: elbow stays outside ribcage, forearm reaches cleanly forward
		upper_local = Vector3(out_x * 0.30, -0.58 + _height_nudge * 0.40, 0.72).normalized()
		lower_local = Vector3(-out_x * 0.20 + _lateral_nudge + rub_x, 0.26 + _height_nudge * 0.65 + rub_y, 0.90).normalized()
		palm_local = Vector3(-out_x * 0.10, -0.08, 0.99).normalized()
		finger_local = Vector3(-out_x * 0.22, 0.86, 0.45).normalized()

	var body_basis := lumine_actor.global_basis
	var upper_world := (body_basis * upper_local).normalized()
	var lower_world := (body_basis * lower_local).normalized()
	var palm_world := (body_basis * palm_local).normalized()
	var finger_world := (body_basis * finger_local).normalized()

	# 3. Aim UpperArm and LowerArm cleanly along their anatomical directions (zero self-clipping!)
	_aim_bone_direction(skel, bones.get(side + "UpperArm", -1), bones.get(side + "LowerArm", -1), upper_world, _reach_weight)
	skel.force_update_all_bone_transforms()
	_aim_bone_direction(skel, bones.get(side + "LowerArm", -1), bones.get(side + "Hand", -1), lower_world, _reach_weight)
	skel.force_update_all_bone_transforms()

	# 4. Orient Hand palm & fingers cleanly using Lumine's actual VRM hand basis:
	# RightHand rest: +Y = fingers (-X world), +Z = palm-down (-Y world)
	# LeftHand  rest: +Y = fingers (+X world), +Z = palm-down (-Y world)
	var hand_idx: int = bones.get(side + "Hand", -1)
	if hand_idx >= 0:
		var parent_idx := skel.get_bone_parent(hand_idx)
		var parent_world := skel.global_transform * (skel.get_bone_global_pose(parent_idx) if parent_idx >= 0 else Transform3D.IDENTITY)
		var y_ax := finger_world
		var z_ax := palm_world
		var x_ax := y_ax.cross(z_ax).normalized()
		if x_ax.length_squared() > 0.001:
			z_ax = x_ax.cross(y_ax).normalized()
			var goal_world_basis := Basis(x_ax, y_ax, z_ax).orthonormalized()
			var goal_local_q := (parent_world.basis.inverse() * goal_world_basis).get_rotation_quaternion()
			var cur_q := skel.get_bone_pose_rotation(hand_idx)
			skel.set_bone_pose_rotation(hand_idx, cur_q.slerp(goal_local_q, _reach_weight))

	# 5. Soft natural finger curl
	var curl_deg := 14.0 if _active_kind == "crotch" else 26.0
	var curl_rad := deg_to_rad(curl_deg) * _reach_weight
	var curl_axis := Vector3.BACK if side == "Right" else Vector3.FORWARD
	for finger in ["Index", "Middle", "Ring", "Little"]:
		for seg in ["Proximal", "Intermediate"]:
			var fi: int = bones.get(side + finger + seg, -1)
			if fi >= 0:
				_add_local_rot(skel, fi, Quaternion(curl_axis, curl_rad * (0.85 if seg == "Proximal" else 0.65)))
	skel.force_update_all_bone_transforms()


static func _aim_bone_direction(skel: Skeleton3D, bone_idx: int, child_idx: int, target_world_dir: Vector3, weight: float) -> void:
	if bone_idx < 0 or child_idx < 0:
		return
	var b_pose := skel.global_transform * skel.get_bone_global_pose(bone_idx)
	var c_pose := skel.global_transform * skel.get_bone_global_pose(child_idx)
	var cur_dir := (c_pose.origin - b_pose.origin).normalized()
	if cur_dir.length_squared() < 0.0001 or target_world_dir.length_squared() < 0.0001:
		return
	var swing := Quaternion(cur_dir, target_world_dir.normalized())
	var parent_idx := skel.get_bone_parent(bone_idx)
	var parent_world := skel.global_transform * (skel.get_bone_global_pose(parent_idx) if parent_idx >= 0 else Transform3D.IDENTITY)
	var goal_world_q := swing * b_pose.basis.get_rotation_quaternion()
	var goal_local_q := parent_world.basis.get_rotation_quaternion().inverse() * goal_world_q
	var cur_local_q := skel.get_bone_pose_rotation(bone_idx)
	skel.set_bone_pose_rotation(bone_idx, cur_local_q.slerp(goal_local_q, weight))


static func _add_local_rot(skel: Skeleton3D, idx: int, delta_q: Quaternion) -> void:
	if idx < 0:
		return
	skel.set_bone_pose_rotation(idx, skel.get_bone_pose_rotation(idx) * delta_q)
