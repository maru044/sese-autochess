extends RefCounted
## Fit the carried VRM against the animated support points of the carrier.

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const SKIN := preload("res://scripts/autochess/autochess_battle_ground_contact.gd")
const FOREARM_FRACTION := 0.87
const CHEST_CLEARANCE := 0.008
const TORSO := ["Hips", "Spine", "Chest", "UpperChest"]

var carrier: MOTION
var victim: MOTION
var _carrier_torso: SKIN
var _torso: SKIN
var _thighs: SKIN
var _pelvis: SKIN


func _init(carrier_actor: MOTION, victim_actor: MOTION, princess: bool) -> void:
	carrier = carrier_actor
	victim = victim_actor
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
	var point := carrier._daily_bone_world("RightUpperArm")
	var upper_length := point.distance_to(carrier._daily_bone_world("RightLowerArm"))
	return point + Vector3.UP * upper_length * 0.18


func torso_surface() -> Vector3:
	var chest := victim._daily_bone_world("Chest") if victim.semantic_bones.has("Chest") else victim._daily_bone_world("Spine")
	var point := chest.lerp(victim._daily_bone_world("Spine"), 0.45)
	point.y = _torso.lowest_y()
	return point


func thigh_surface() -> Vector3:
	var point := (victim._daily_bone_world("LeftUpperLeg") + victim._daily_bone_world("RightUpperLeg")) * 0.5
	var knees := (victim._daily_bone_world("LeftLowerLeg") + victim._daily_bone_world("RightLowerLeg")) * 0.5
	point = point.lerp(knees, 0.25)
	point.y = _thighs.lowest_y()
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
	var upper_arm := carrier._daily_bone_world("RightUpperArm")
	var arms := (_arm_contact("Right") + _arm_contact("Left")) * 0.5
	var shift := Vector3.UP * (arms.y - (torso.y + thigh.y) * 0.5)
	shift += right * (upper_arm - torso).dot(right)
	shift += forward * (CHEST_CLEARANCE - chest_clearance(forward))
	return hips + shift


func fit_arms(forward: Vector3, weight: float) -> void:
	if _pelvis != null:
		var waist := pelvis_surface()
		carrier.fit_forearm_support("Right", waist + forward * 0.09 - Vector3.UP * 0.05, FOREARM_FRACTION, weight)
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
