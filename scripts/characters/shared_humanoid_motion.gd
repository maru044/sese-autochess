extends Node3D
const HUMANOID_RIG := preload("res://scripts/characters/humanoid_rig.gd")
## Immutable shared clip; per-instance rest calibration and physics state only.
signal initialized
@export_file("*.vrm") var model_resource := ""
@export_file("*.tres", "*.res") var motion_resource := ""
@export_file("*.json") var profile_resource := ""
@export var auto_play := false
@export_enum("height_scaled", "shared_world") var translation_policy := "height_scaled"
@export var horizontal_motion_enabled := true
@export_flags_3d_physics var environment_mask: int = 1
@export var environment_collision_enabled: bool = true:
	set(val):
		environment_collision_enabled = val
		_update_spring_environment_collision()
var character: Node3D
var skeleton: Skeleton3D
var player: AnimationPlayer
var motion: Animation
var duration := 0.0
var time := 0.0
var ready_for_review := false
var is_active_playback: bool = true
var simulation: SkeletonModifier3D
var controller: Node
var all_springs: Array = []
var collider_groups: Array = []
var physical_indices: Array[int] = []
var simulation_steps := 0
var simulation_reset_count := 0
var last_physics_globals := {}
var last_physics_rotations := {}
var semantic_bones := {}
var rotation_tracks := {}
var _ordered_semantics: Array[String] = []
var _current_transforms: Array[Transform3D] = []
var _current_rotations: Array[Quaternion] = []
var translation_track := -1
var rest_local: Array[Transform3D] = []
var rest_world: Array[Transform3D] = []
var parents: Array[int] = []
var bone_order: Array[int] = []
var target_height := 1.0
var translation_scale := 1.0
var pelvis := -1
var body_root := -1
var root_displacement := Vector3.ZERO
var _model_origin := Vector3.ZERO
var _skeleton_in_actor := Transform3D.IDENTITY
var preview_model: PackedScene
var preview_pose_only := false
var forearm_contact_lift_m := 0.0
var seated_foot_offset := Vector3.ZERO
var seated_skirt_bone_prefix := ""
var seated_skirt_half_extents := Vector2.ZERO
var seated_skirt_bone_clearance := 0.056
var seated_skirt_support_transform := Transform3D.IDENTITY
var _seated_skirt_bones: Array[int] = []

func _is_spring_radius_valid(spring: Resource) -> bool:
	if not ("hit_radius_scale" in spring and "hit_radius" in spring):
		return false
	if spring.hit_radius_scale <= 0.0001:
		return false
	if spring.hit_radius.is_empty():
		return false
	for r in spring.hit_radius:
		if r <= 0.0001:
			return false
	return true

func _update_spring_environment_collision() -> void:
	for spring in all_springs:
		var has_valid_radius := _is_spring_radius_valid(spring)
		spring.enable_environment_collision = environment_collision_enabled and (environment_mask != 0) and has_valid_radius
		spring.environment_collision_mask = environment_mask
	if simulation and ready_for_review:
		var has_any_env := false
		if environment_collision_enabled and environment_mask != 0:
			for spring in _active_springs:
				if spring.enable_environment_collision:
					has_any_env = true
					break
		simulation.set_environment_collision_enabled(has_any_env)
		simulation.set_environment_collision_mask(environment_mask)

func _ready() -> void:
	motion = load(motion_resource) as Animation
	assert(motion != null and motion.get_meta("shared_humanoid_schema", 0) == 1)
	duration = motion.length
	var packed := preview_model if preview_model != null else load(model_resource) as PackedScene
	character = packed.instantiate()
	if preview_pose_only:
		character.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(character)
	skeleton = character.find_child("GeneralSkeleton", true, false)
	assert(skeleton != null)
	var original: AnimationPlayer = character.find_child("AnimationPlayer", true, false)
	if original: original.stop()
	skeleton.motion_scale = 1.0 # This sampler applies explicit translation policy once.
	skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE
	for i in skeleton.get_bone_count():
		parents.append(skeleton.get_bone_parent(i))
		rest_local.append(skeleton.get_bone_rest(i))
		rest_world.append(skeleton.get_bone_global_rest(i))
	for i in skeleton.get_parentless_bones(): _append_order(i)
	if not seated_skirt_bone_prefix.is_empty():
		for index in bone_order:
			if str(skeleton.get_bone_name(index)).begins_with(seated_skirt_bone_prefix):
				_seated_skirt_bones.append(index)
	var rig := HUMANOID_RIG.new()
	if not rig.setup(skeleton):
		push_error("Invalid humanoid rig")
		return
	semantic_bones = rig.semantic_bones.duplicate()
	for name in ["Hips", "Spine", "Head", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand", "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot"]:
		assert(semantic_bones.has(name), "Missing required humanoid bone: " + name)
	pelvis = rig.pelvis
	body_root = rig.body_root
	assert(pelvis >= 0 and body_root >= 0)
	semantic_bones.Hips = pelvis
	semantic_bones.BodyRoot = body_root
	target_height = absf(rest_world[pelvis].origin.y)
	assert(target_height > .1)
	translation_scale = target_height / float(motion.get_meta("reference_height")) if translation_policy == "height_scaled" else 1.0
	for track in motion.get_track_count():
		var semantic := String(motion.track_get_path(track).get_subname(0))
		if motion.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			rotation_tracks[semantic] = track
		elif motion.track_get_type(track) == Animation.TYPE_POSITION_3D:
			assert(semantic == "Hips" and translation_track == -1)
			translation_track = track
	assert(translation_track >= 0)
	_rebuild_ordered_semantics()
	_current_transforms.resize(rest_local.size())
	_current_rotations.resize(rest_local.size())
	_model_origin = character.position
	_skeleton_in_actor = global_transform.affine_inverse() * skeleton.global_transform
	if preview_pose_only:
		for child in skeleton.get_children():
			if child is SkeletonModifier3D:
				child.active = false
		sample_time(0.0)
		ready_for_review = true
		set_process(false)
		initialized.emit()
		return
	controller = character.find_child("VRMSpringBoneController", true, false)
	if controller:
		controller.process_mode = Node.PROCESS_MODE_DISABLED
		collider_groups = controller.collider_groups
		for spring in controller.spring_bones:
			var copy: Resource = spring.duplicate(false)
			var has_valid_radius := _is_spring_radius_valid(copy)
			copy.enable_environment_collision = environment_collision_enabled and (environment_mask != 0) and has_valid_radius
			copy.environment_collision_mask = environment_mask
			all_springs.append(copy)
			for bone_name in copy.joint_nodes:
				var index := skeleton.find_bone(bone_name)
				if index >= 0 and not physical_indices.has(index): physical_indices.append(index)
	sample_time(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	simulation = skeleton.get_node_or_null("VRMSpringBoneSimulation")
	for child in skeleton.get_children():
		if child is SkeletonModifier3D and child != simulation: child.active = false
	if simulation: simulation.modification_processed.connect(_capture_physics_pose)
	ready_for_review = true
	set_physics_enabled(true, true)
	if not is_active_playback:
		set_process(false)
		if simulation:
			simulation.active = false
	initialized.emit()

func _append_order(index: int) -> void:
	bone_order.append(index)
	for child in skeleton.get_bone_children(index): _append_order(child)

func _rebuild_ordered_semantics() -> void:
	_ordered_semantics.clear()
	if semantic_bones.has("BodyRoot") and rotation_tracks.has("BodyRoot"):
		_ordered_semantics.append("BodyRoot")
	for semantic in rotation_tracks.keys():
		if semantic != "BodyRoot" and semantic != "Hips" and semantic_bones.has(semantic):
			_ordered_semantics.append(String(semantic))
	if semantic_bones.has("Hips") and rotation_tracks.has("Hips"):
		_ordered_semantics.append("Hips")

func sample_time(value: float) -> void:
	time = clampf(value, 0.0, duration)
	skeleton.reset_bone_poses()
	var desired := {}
	# BodyRoot may coincide with the pelvis on conventional humanoid rigs.
	for semantic in _ordered_semantics:
		var index: int = semantic_bones[semantic]
		var delta := motion.rotation_track_interpolate(rotation_tracks[semantic], time)
		desired[index] = (delta * rest_world[index].basis.get_rotation_quaternion()).normalized()
	for index in bone_order:
		var parent := Transform3D.IDENTITY if parents[index] < 0 else _current_transforms[parents[index]]
		var parent_rotation := Quaternion.IDENTITY if parents[index] < 0 else _current_rotations[parents[index]]
		var local := rest_local[index]
		var local_rotation := rest_local[index].basis.get_rotation_quaternion()
		if desired.has(index):
			var rotation: Quaternion = (parent_rotation.inverse() * desired[index]).normalized()
			local.basis = Basis(rotation).scaled(rest_local[index].basis.get_scale())
			skeleton.set_bone_pose_rotation(index, rotation)
			local_rotation = rotation
		_current_transforms[index] = parent * local
		_current_rotations[index] = (parent_rotation * local_rotation).normalized()
	var displacement := motion.position_track_interpolate(translation_track, time) * translation_scale
	if not horizontal_motion_enabled:
		displacement = Vector3(0.0, displacement.y, 0.0)
	var desired_pelvis := rest_world[pelvis].origin + displacement
	root_displacement = desired_pelvis - _current_transforms[pelvis].origin
	character.position = _model_origin + _skeleton_in_actor.basis * root_displacement
	if forearm_contact_lift_m > 0.0:
		_lift_wrists(forearm_contact_lift_m)
	if seated_foot_offset != Vector3.ZERO:
		_place_seated_feet()
	if not _seated_skirt_bones.is_empty():
		_support_seated_skirt()
	skeleton.force_update_all_bone_transforms()

func _support_seated_skirt() -> void:
	var to_seat := seated_skirt_support_transform.affine_inverse() * skeleton.global_transform
	var to_skeleton := to_seat.affine_inverse()
	var targets: Array[Vector3] = []
	for index in _seated_skirt_bones:
		var p := to_seat * skeleton.get_bone_global_pose(index).origin
		var edge := maxf(absf(p.x) - seated_skirt_half_extents.x, absf(p.z) - seated_skirt_half_extents.y)
		# Support the fabric over the top, and let it drape beyond the seat edge.
		var weight := 1.0 - smoothstep(0.075, 0.18, edge)
		p.y += maxf(seated_skirt_bone_clearance - p.y, 0.0) * weight
		targets.append(to_skeleton * p)
	for i in _seated_skirt_bones.size():
		var index := _seated_skirt_bones[i]
		var parent := skeleton.get_bone_global_pose(parents[index])
		skeleton.set_bone_pose_position(index, parent.affine_inverse() * targets[i])

func _place_seated_feet() -> void:
	var actor_to_skeleton := skeleton.global_basis.inverse() * global_basis
	var offset := actor_to_skeleton * seated_foot_offset
	var down := (actor_to_skeleton * Vector3.DOWN).normalized()
	for side in ["Left", "Right"]:
		var thigh: int = semantic_bones[side + "UpperLeg"]
		var shin: int = semantic_bones[side + "LowerLeg"]
		var foot: int = semantic_bones[side + "Foot"]
		var hip := skeleton.get_bone_global_pose(thigh).origin
		var knee := skeleton.get_bone_global_pose(shin).origin
		var ankle_pose := skeleton.get_bone_global_pose(foot)
		var upper_length := hip.distance_to(knee)
		var lower_length := knee.distance_to(ankle_pose.origin)
		var reach := upper_length + lower_length - 0.001
		if minf(upper_length, lower_length) <= 0.001:
			continue
		var delta := ankle_pose.origin + offset - hip
		# Bring the foot in slightly rather than forcing a straight leg or raising
		# the foot off the floor when the authored point is out of reach.
		var vertical := clampf(delta.dot(down), -reach, reach)
		var horizontal := delta.slide(down).limit_length(sqrt(maxf(0.0, reach * reach - vertical * vertical)))
		delta = horizontal + down * vertical
		var distance := delta.length()
		if distance <= absf(upper_length - lower_length) + 0.001:
			continue
		var axis := delta / distance
		var bend := (knee - hip).slide(axis)
		if bend.length_squared() <= 0.000001:
			continue
		var along := (upper_length * upper_length - lower_length * lower_length + distance * distance) / (2.0 * distance)
		var knee_target := hip + axis * along + bend.normalized() * sqrt(maxf(0.0, upper_length * upper_length - along * along))
		_aim_bone_at(thigh, knee, knee_target)
		_aim_bone_at(shin, skeleton.get_bone_global_pose(foot).origin, hip + delta)
		_set_skeleton_rotation(foot, ankle_pose.basis.get_rotation_quaternion())

func _aim_bone_at(index: int, current_end: Vector3, target_end: Vector3) -> void:
	var pose := skeleton.get_bone_global_pose(index)
	var turn := Quaternion((current_end - pose.origin).normalized(), (target_end - pose.origin).normalized())
	_set_skeleton_rotation(index, turn * pose.basis.get_rotation_quaternion())

func _set_skeleton_rotation(index: int, turn: Quaternion) -> void:
	var parent := skeleton.get_bone_global_pose(parents[index])
	skeleton.set_bone_pose_rotation(index, (parent.basis.get_rotation_quaternion().inverse() * turn).normalized())

func _lift_wrists(distance_m: float) -> void:
	# A furniture clip can lift its wrist contact without sliding the feet or stretching the arm.
	var lift := skeleton.global_basis.inverse() * (Vector3.UP * distance_m)
	var up := lift.normalized()
	for side in ["Left", "Right"]:
		var forearm: int = semantic_bones[side + "LowerArm"]
		var hand: int = semantic_bones[side + "Hand"]
		var arm_pose := skeleton.get_bone_global_pose(forearm)
		var hand_pose := skeleton.get_bone_global_pose(hand)
		var segment := hand_pose.origin - arm_pose.origin
		var length_sq := segment.length_squared()
		var horizontal := segment.slide(up)
		if length_sq < 0.000001 or horizontal.length_squared() < 0.000001:
			continue
		var height := minf(segment.dot(up) + lift.length(), sqrt(length_sq) * 0.999)
		var target := horizontal.normalized() * sqrt(length_sq - height * height) + up * height
		var turn := Quaternion(segment.normalized(), target.normalized())
		var parent_pose := skeleton.get_bone_global_pose(parents[forearm])
		skeleton.set_bone_pose_rotation(forearm, parent_pose.basis.get_rotation_quaternion().inverse()
			* turn * arm_pose.basis.get_rotation_quaternion())
		# The hand keeps its authored orientation when the forearm turns.
		var hand_parent_pose := skeleton.get_bone_global_pose(parents[hand])
		skeleton.set_bone_pose_rotation(hand, hand_parent_pose.basis.get_rotation_quaternion().inverse()
			* hand_pose.basis.get_rotation_quaternion())

func seek(value: float) -> void:
	sample_time(value)
	if simulation:
		simulation_reset_count += 1
		simulation.setup(_active_springs, collider_groups)
		simulation.set_enable_body_collisions(true)
		var has_any_env := false
		if environment_collision_enabled and environment_mask != 0:
			for spring in _active_springs:
				if spring.enable_environment_collision:
					has_any_env = true
					break
		simulation.set_environment_collision_enabled(has_any_env)
		simulation.set_environment_collision_mask(environment_mask)
		simulation.active = not _active_springs.is_empty()

var _active_springs: Array = []
func set_physics_enabled(hair: bool, clothes: bool) -> void:
	_active_springs.clear()
	for spring in all_springs:
		if not _seated_skirt_bones.is_empty() and not spring.joint_nodes.is_empty() \
				and str(spring.joint_nodes[0]).begins_with(seated_skirt_bone_prefix):
			continue
		var is_hair: bool = spring.group.to_lower().contains("hair") or spring.comment.begins_with("Hair") or spring.comment.begins_with("SideHair")
		if (is_hair and hair) or (not is_hair and clothes): _active_springs.append(spring)
	if ready_for_review: seek(time)

func _capture_physics_pose() -> void:
	simulation_steps += 1
	for index in physical_indices:
		last_physics_globals[index] = skeleton.get_bone_global_pose(index)
		last_physics_rotations[index] = skeleton.get_bone_pose_rotation(index)

func set_playback_active(active: bool) -> void:
	is_active_playback = active
	set_process(active)
	if simulation:
		simulation.active = active and not _active_springs.is_empty()
	if not active and skeleton:
		skeleton.reset_bone_poses()

func _process(delta: float) -> void:
	if not is_active_playback:
		return
	if ready_for_review and auto_play:
		sample_time(fmod(time + delta, duration) if duration > 0.0 else 0.0)

func set_motion(res_path: String, reset_physics := true) -> bool:
	var new_motion := load(res_path) as Animation
	if new_motion == null or new_motion.get_meta("shared_humanoid_schema", 0) != 1:
		push_warning("Failed to load valid shared humanoid motion: " + res_path)
		return false
	motion_resource = res_path
	motion = new_motion
	duration = motion.length
	time = 0.0
	translation_scale = target_height / float(motion.get_meta("reference_height")) if translation_policy == "height_scaled" else 1.0
	rotation_tracks.clear()
	translation_track = -1
	for track in motion.get_track_count():
		var semantic := String(motion.track_get_path(track).get_subname(0))
		if motion.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			rotation_tracks[semantic] = track
		elif motion.track_get_type(track) == Animation.TYPE_POSITION_3D:
			if semantic == "Hips" and translation_track == -1:
				translation_track = track
	_rebuild_ordered_semantics()
	if ready_for_review:
		if reset_physics:
			seek(0.0)
		else:
			sample_time(0.0)
	return true
