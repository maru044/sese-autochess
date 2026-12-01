extends SkeletonModifier3D
## Lower the supported shoes after animation evaluation while preserving leg length.

const MAX_DROP := 0.075
const MAX_CENTER_DROP := 0.035
const SOLE_CLEARANCE := 0.002

var body: CharacterBody3D
var support_weights: Callable
var _center := -1
var _upper := PackedInt32Array()
var _lower := PackedInt32Array()
var _feet := PackedInt32Array()
var _toes := PackedInt32Array()
var _heel_probes := PackedVector3Array()
var _toe_probes := PackedVector3Array()
var _prints: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO] # World XZ and nominal depth for each shoe.


func setup(rig: RefCounted, controller: CharacterBody3D, weights: Callable) -> void:
	body = controller
	support_weights = weights
	_center = rig.center
	for side in ["Left", "Right"]:
		var upper: int = rig.semantic_bones[side + "UpperLeg"]
		var lower: int = rig.semantic_bones[side + "LowerLeg"]
		var foot: int = rig.semantic_bones[side + "Foot"]
		var toe: int = rig.semantic_bones[side + "Toes"]
		_upper.append(upper)
		_lower.append(lower)
		_feet.append(foot)
		_toes.append(toe)
		# Heel and forefoot locations measured in Lumine's bind-pose shoe mesh.
		var side_sign := 1.0 if side == "Left" else -1.0
		_heel_probes.append(rig.rest_world[foot].affine_inverse() * Vector3(0.063 * side_sign, 0.006, -0.022))
		_toe_probes.append(rig.rest_world[toe].affine_inverse() * Vector3(0.070 * side_sign, 0.012, 0.112))


func mark_footprint(side: int, point: Vector2, depth: float) -> void:
	_prints[side] = Vector3(point.x, point.y, depth)


func clear_footprints() -> void:
	_prints.fill(Vector3.ZERO)


func _process_modification() -> void:
	if body == null or not body.is_on_floor():
		return
	var weights: Vector2 = support_weights.call()
	if weights == Vector2.ZERO:
		return
	var skeleton := get_skeleton()
	var up := (skeleton.global_basis.inverse() * Vector3.UP).normalized()
	var ankles: Array[Transform3D] = [skeleton.get_bone_global_pose(_feet[0]), skeleton.get_bone_global_pose(_feet[1])]
	var drops := Vector2.ZERO
	var center_drop := 0.0
	for side in 2:
		if weights[side] <= 0.0:
			continue
		var ankle := ankles[side]
		var toe := skeleton.get_bone_global_pose(_toes[side])
		var heel_probe := skeleton.to_global(ankle * _heel_probes[side])
		var toe_probe := skeleton.to_global(toe * _toe_probes[side])
		var heel_gap := _floor_gap(heel_probe)
		var toe_gap := _floor_gap(toe_probe)
		var center := skeleton.to_global(ankle.origin.lerp(toe.origin, 0.4))
		var print_data: Vector3 = _prints[side]
		var distance := Vector2(center.x - print_data.x, center.z - print_data.y).length()
		# Follow the loaded part of a fresh impression while the sole is over it.
		var sink := print_data.z * 0.65 * (1.0 - smoothstep(0.045, 0.135, distance))
		var gap := minf(heel_gap, toe_gap)
		drops[side] = clampf(gap + sink - SOLE_CLEARANCE, 0.0, MAX_DROP) * weights[side]
		center_drop = maxf(center_drop, drops[side] - _ankle_downward_room(skeleton, side, ankle.origin, up))

	# A straight support leg may need the center to settle. Keep both ankle
	# targets in their original world positions except for the requested drop.
	if center_drop > 0.0005:
		var parent := skeleton.get_bone_parent(_center)
		var center_drop_axis := skeleton.get_bone_global_pose(parent).basis.inverse() * up if parent >= 0 else up
		var rest_position := skeleton.get_bone_pose_position(_center)
		skeleton.set_bone_pose_position(_center, rest_position - center_drop_axis * minf(center_drop, MAX_CENTER_DROP))
	for side in 2:
		if drops[side] > 0.0005 or center_drop > 0.0005:
			var target := ankles[side].origin - up * drops[side]
			_place_ankle(skeleton, side, ankles[side], target, up)


func _floor_gap(probe: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 0.075,
		probe - Vector3.UP * 0.12, body.collision_mask, [body.get_rid()])
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y < cos(body.floor_max_angle):
		return -INF
	return probe.y - hit.position.y


func _ankle_downward_room(skeleton: Skeleton3D, side: int, ankle: Vector3, up: Vector3) -> float:
	var hip := skeleton.get_bone_global_pose(_upper[side]).origin
	var knee := skeleton.get_bone_global_pose(_lower[side]).origin
	var reach := hip.distance_to(knee) + knee.distance_to(ankle) - 0.0001
	var offset := ankle - hip
	return maxf(sqrt(maxf(0.0, reach * reach - offset.slide(up).length_squared())) + offset.dot(up), 0.0)


func _place_ankle(skeleton: Skeleton3D, side: int, ankle: Transform3D, target: Vector3, up: Vector3) -> void:
	var thigh := _upper[side]
	var shin := _lower[side]
	var hip := skeleton.get_bone_global_pose(thigh).origin
	var knee := skeleton.get_bone_global_pose(shin).origin
	var current_ankle := skeleton.get_bone_global_pose(_feet[side]).origin
	var upper_length := hip.distance_to(knee)
	var lower_length := knee.distance_to(current_ankle)
	var reach := upper_length + lower_length - 0.0001
	var offset := target - hip
	var vertical_reach := sqrt(maxf(0.0, reach * reach - offset.slide(up).length_squared()))
	target += up * maxf(-vertical_reach - offset.dot(up), 0.0)
	if target.distance_squared_to(current_ankle) < 0.00000025:
		return
	var axis := (target - hip).normalized()
	var bend := (knee - hip).slide(axis)
	if bend.length_squared() < 0.000001:
		return
	var length_to_target := hip.distance_to(target)
	var along := (upper_length * upper_length - lower_length * lower_length + length_to_target * length_to_target) / (2.0 * length_to_target)
	var knee_target := hip + axis * along + bend.normalized() * sqrt(maxf(0.0, upper_length * upper_length - along * along))
	_aim_bone(skeleton, thigh, knee, knee_target)
	_aim_bone(skeleton, shin, skeleton.get_bone_global_pose(_feet[side]).origin, target)
	_set_global_rotation(skeleton, _feet[side], ankle.basis.get_rotation_quaternion())


func _aim_bone(skeleton: Skeleton3D, bone: int, end: Vector3, target: Vector3) -> void:
	var pose := skeleton.get_bone_global_pose(bone)
	var turn := Quaternion((end - pose.origin).normalized(), (target - pose.origin).normalized())
	_set_global_rotation(skeleton, bone, turn * pose.basis.get_rotation_quaternion())


func _set_global_rotation(skeleton: Skeleton3D, bone: int, rotation: Quaternion) -> void:
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone))
	skeleton.set_bone_pose_rotation(bone, (parent.basis.get_rotation_quaternion().inverse() * rotation).normalized())
