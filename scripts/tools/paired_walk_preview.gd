extends RefCounted
## Review-only lower-body layer for Loop 33, not a gameplay controller.
const WALK := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A05.tres")
const BONES := [
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
	"RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes",
]
const PERIOD := 10.0
const START := 1.0
const STOP := 9.0
const RAMP := 0.6
const RADIUS := 0.84
const WALK_CYCLE_DISTANCE := 0.92

var tracks := {}
var heading := 0.0


func configure(actor: Node3D) -> bool:
	tracks.clear()
	if not is_instance_valid(actor) or actor.skeleton == null:
		return false
	for i in WALK.get_track_count():
		if WALK.track_get_type(i) != Animation.TYPE_ROTATION_3D:
			continue
		var role := String(WALK.track_get_path(i).get_subname(0))
		if role in BONES and actor.semantic_bones.has(role):
			tracks[role] = i
	if not tracks.has_all(["LeftUpperLeg", "RightUpperLeg", "LeftFoot", "RightFoot", "LeftToes", "RightToes"]):
		return false
	var direction := Vector3.ZERO
	for side in ["Left", "Right"]:
		var foot: int = actor.semantic_bones[side + "Foot"]
		var toe: int = actor.semantic_bones[side + "Toes"]
		direction += (actor.skeleton.get_bone_global_pose(toe).origin - actor.skeleton.get_bone_global_pose(foot).origin).slide(Vector3.UP)
	if direction.length_squared() < 0.001:
		return false
	heading = atan2(direction.x, direction.z)
	return true


func sample(value: float, actor: Node3D, group: Node3D) -> void:
	var seconds := fposmod(value, PERIOD)
	var elapsed := clampf(seconds - START, 0.0, STOP - START)
	var weight := smoothstep(0.0, RAMP, elapsed) * smoothstep(0.0, RAMP, STOP - START - elapsed)
	var travelled := (TAU * RADIUS) * _distance_fraction(elapsed)
	var angle := travelled / RADIUS
	var floor_before := _lowest_foot(actor)
	# Match the walk's +Z to B's authored forward; don't touch either role's root tracks.
	var facing := Quaternion(Vector3.UP, heading)
	var clip_time := fposmod(travelled / WALK_CYCLE_DISTANCE, 1.0) * WALK.length
	if weight > 0.0:
		for role: String in BONES:
			if not tracks.has(role):
				continue
			var index: int = actor.semantic_bones[role]
			var parent: int = actor.parents[index]
			var base: Quaternion = actor.rest_world[index].basis.get_rotation_quaternion()
			var walking := (facing * WALK.rotation_track_interpolate(tracks[role], clip_time) * base).normalized()
			var parent_rotation: Quaternion = actor.skeleton.get_bone_global_pose(parent).basis.get_rotation_quaternion()
			var target := (parent_rotation.inverse() * walking).normalized()
			var prior: Quaternion = actor.skeleton.get_bone_pose_rotation(index)
			actor.skeleton.set_bone_pose_rotation(index, prior.slerp(target, weight))
		actor.skeleton.force_update_all_bone_transforms()
	var lift := clampf(floor_before - _lowest_foot(actor), -0.10, 0.10) * weight
	group.position = Basis(Vector3.UP, heading) * Vector3(RADIUS * (cos(angle) - 1.0), 0.0, RADIUS * sin(angle))
	group.position.y = lift
	group.rotation.y = -angle


func _distance_fraction(seconds: float) -> float:
	var travel := STOP - START
	var distance_time := travel - RAMP
	if seconds < RAMP:
		return seconds * seconds / (2.0 * RAMP * distance_time)
	if seconds > travel - RAMP:
		var rest := travel - seconds
		return 1.0 - rest * rest / (2.0 * RAMP * distance_time)
	return (seconds - 0.5 * RAMP) / distance_time


func _lowest_foot(actor: Node3D) -> float:
	var lowest := INF
	for role in ["LeftFoot", "RightFoot", "LeftToes", "RightToes"]:
		var index: int = actor.semantic_bones[role]
		var foot: Vector3 = actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(index).origin)
		lowest = minf(lowest, foot.y)
	return lowest
