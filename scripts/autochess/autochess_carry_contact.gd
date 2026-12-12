extends RefCounted
## Fit the carried VRM against the animated support points of the carrier.

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const SKIN := preload("res://scripts/autochess/autochess_battle_ground_contact.gd")
const FOREARM_FRACTION := 0.98
const CHEST_CLEARANCE := 0.008
const WAIST_CRADLE_RATIO := -0.45
const TORSO_MAX_RADIUS := 0.045
const THIGH_MAX_RADIUS := 0.045
const TORSO := ["Hips", "Spine", "Chest", "UpperChest"]

var carrier: MOTION
var victim: MOTION
var _player_rig: Skeleton3D
var _player_bones: Dictionary
var _carrier_torso: SKIN
var _torso: SKIN
var _thighs: SKIN
var _pelvis: SKIN


func _init(carrier_actor: MOTION, victim_actor: MOTION, princess: bool,
		player_rig: Skeleton3D = null, player_bones: Dictionary = {}) -> void:
	carrier = carrier_actor
	victim = victim_actor
	_player_rig = player_rig
	_player_bones = player_bones
	if princess:
		_carrier_torso = SKIN.new(carrier, PackedStringArray(TORSO))
		_torso = SKIN.new(victim, PackedStringArray(TORSO))
		_thighs = SKIN.new(victim, PackedStringArray(["LeftUpperLeg", "RightUpperLeg"]))
	else:
		_pelvis = SKIN.new(victim, PackedStringArray(["Hips"]))


func forearm(side: String) -> Vector3:
	return carrier._daily_bone_world(side + "LowerArm").lerp(carrier._daily_bone_world(side + "Hand"), FOREARM_FRACTION)


func _arm_padding(side: String) -> float:
	return carrier._daily_bone_world(side + "LowerArm").distance_to(carrier._daily_bone_world(side + "Hand")) * 0.13


func shoulder() -> Vector3:
	var point := _carrier_bone_world("RightUpperArm")
	var upper_length := point.distance_to(_carrier_bone_world("RightLowerArm"))
	return point + Vector3.UP * upper_length * 0.18


func _carrier_bone_world(key: String) -> Vector3:
	if is_instance_valid(_player_rig):
		var index: int = _player_bones[key]
		return _player_rig.to_global(_player_rig.get_bone_global_pose(index).origin)
	return carrier._daily_bone_world(key)


func torso_surface() -> Vector3:
	var chest := victim._daily_bone_world("Chest") if victim.semantic_bones.has("Chest") else victim._daily_bone_world("Spine")
	var point := chest.lerp(victim._daily_bone_world("Spine"), 0.45)
	point.y = maxf(_torso.lowest_y(), point.y - TORSO_MAX_RADIUS)
	return point


func thigh_surface() -> Vector3:
	var point := (victim._daily_bone_world("LeftUpperLeg") + victim._daily_bone_world("RightUpperLeg")) * 0.5
	var knees := (victim._daily_bone_world("LeftLowerLeg") + victim._daily_bone_world("RightLowerLeg")) * 0.5
	point = point.lerp(knees, 0.25)
	point.y = maxf(_thighs.lowest_y(), point.y - THIGH_MAX_RADIUS)
	return point


func pelvis_surface() -> Vector3:
	var point := victim._daily_bone_world("Hips")
	point.y = _pelvis.lowest_y()
	return point


func chest_clearance(forward: Vector3) -> float:
	return _torso.lowest_along(forward) + _carrier_torso.lowest_along(-forward)


func _arm_contact(side: String) -> Vector3:
	return forearm(side) + Vector3.UP * _arm_padding(side)


func target_hips(forward: Vector3) -> Vector3:
	var hips := victim._daily_bone_world("Hips")
	if _pelvis != null:
		return hips + shoulder() - pelvis_surface()
	var torso := torso_surface()
	var thigh := thigh_surface()
	var right := Vector3.UP.cross(forward)
	var mid_shoulder := (carrier._daily_bone_world("RightUpperArm") + carrier._daily_bone_world("LeftUpperArm")) * 0.5
	var carrier_hips_y := carrier._daily_bone_world("Hips").y
	var carrier_chest_y := carrier._daily_bone_world("Chest").y if carrier.semantic_bones.has("Chest") else carrier._daily_bone_world("Spine").y
	var horiz_shift := right * (mid_shoulder - (torso + thigh) * 0.5).dot(right) \
		+ forward * (CHEST_CLEARANCE - chest_clearance(forward))
	var cradle_y := lerpf(carrier_hips_y, carrier_chest_y, WAIST_CRADLE_RATIO)
	var min_y := maxf(
		_min_support_y("Right", torso + horiz_shift) + _arm_padding("Right") + ((torso.y + thigh.y) * 0.5 - torso.y),
		_min_support_y("Left", thigh + horiz_shift) + _arm_padding("Left") + ((torso.y + thigh.y) * 0.5 - thigh.y))
	cradle_y = maxf(cradle_y, min_y)
	var shift := horiz_shift + Vector3.UP * (cradle_y - (torso.y + thigh.y) * 0.5)
	return hips + shift


func _min_support_y(side: String, target: Vector3) -> float:
	var sh := carrier._daily_bone_world(side + "UpperArm")
	var el := carrier._daily_bone_world(side + "LowerArm")
	var ha := carrier._daily_bone_world(side + "Hand")
	var max_reach := sh.distance_to(el) + el.distance_to(ha) * FOREARM_FRACTION - 0.012
	var horiz := (target - sh).slide(Vector3.UP).length()
	var max_drop := sqrt(maxf(0.0, max_reach * max_reach - horiz * horiz))
	return sh.y - max_drop


func fit_arms(forward: Vector3, weight: float) -> void:
	if _pelvis != null:
		var support := pelvis_surface() + forward * 0.15 - Vector3.UP * 0.13
		if is_instance_valid(_player_rig):
			MOTION._fit_arm_segment(_player_rig, _player_bones.RightUpperArm, _player_bones.RightLowerArm,
				_player_bones.RightHand, _player_rig.to_local(support), FOREARM_FRACTION, weight)
		else:
			carrier.fit_forearm_support("Right", support, FOREARM_FRACTION, weight)
		return
	carrier.fit_forearm_support("Right", torso_surface() - Vector3.UP * _arm_padding("Right"), FOREARM_FRACTION, weight)
	carrier.fit_forearm_support("Left", thigh_surface() - Vector3.UP * _arm_padding("Left"), FOREARM_FRACTION, weight)


func gaps(forward: Vector3) -> PackedVector2Array:
	if _pelvis != null:
		return PackedVector2Array([_gap(pelvis_surface(), shoulder(), forward)])
	return PackedVector2Array([_gap(torso_surface(), _arm_contact("Right"), forward),
		_gap(thigh_surface(), _arm_contact("Left"), forward)])


static func _gap(surface: Vector3, support: Vector3, forward: Vector3) -> Vector2:
	var gap := surface - support
	return Vector2(gap.y, gap.dot(forward))
