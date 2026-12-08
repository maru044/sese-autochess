class_name CorpseRagdollController
extends Node3D

signal state_changed(new_state: int)
signal pose_applied(pose_name: String)
signal character_changed(character_id: String, character_label: String)

enum State {
	RAGDOLL,
	DRAGGING,
	POSED,
	POSED_DRAGGING
}

const POSES_DIR := "res://assets/characters/poses"
const HUMANOID_RIG := preload("res://scripts/characters/humanoid_rig.gd")
const EXPRESSIONS := preload("res://scripts/characters/vrm_expression_driver.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const GRABBABLE := {
	"LeftFoot": "左脚踝（倒提）", "RightFoot": "右脚踝（倒提）",
	"LeftLowerLeg": "左小腿", "RightLowerLeg": "右小腿",
	"LeftHand": "左手腕", "RightHand": "右手腕", "Hips": "腰臀（提拉）", "Head": "头部",
}
const LOGIC_OFFSETS := {
	"LeftFoot": Vector3(0.13, 0.0, -0.82), "RightFoot": Vector3(-0.13, 0.0, -0.82),
	"LeftLowerLeg": Vector3(0.13, 0.0, -0.5), "RightLowerLeg": Vector3(-0.13, 0.0, -0.5),
	"LeftHand": Vector3(0.35, 0.0, 0.17), "RightHand": Vector3(-0.35, 0.0, 0.17),
	"Hips": Vector3.ZERO, "Head": Vector3(0.0, 0.02, 0.65),
}

@export_file("*.vrm") var vrm_path := ""
@export var headless_logic_only := false
@export var auto_start_ragdoll := true
@export var drag_spring_strength := 26.0
@export var max_drag_velocity := 8.5

var current_state: State = State.RAGDOLL
var character_instance: Node3D = null
var skeleton: Skeleton3D = null
var expression_driver: EXPRESSIONS = null
var simulator: PhysicalBoneSimulator3D = null
var physical_bones: Dictionary = {} # bone_name: String -> PhysicalBone3D
var rig := HUMANOID_RIG.new()
var _pose_tween: Tween
var _pose_anchor := Transform3D.IDENTITY

var current_character_id := ""
var current_character_label := ""
var initial_battle_pose: Dictionary = {}
var _logic_hips := Vector3.ZERO
var _disposed := false

var dragged_bone: PhysicalBone3D = null
var dragged_bone_name := "LeftFoot"
var drag_anchor: Node3D = null
var current_pose_name := ""
var tween_active := false
var current_pose_data: Dictionary = {}

# Secondary sway accumulator for posed dragging
var posed_drag_sway := 0.0

func _ready() -> void:
	_logic_hips = global_position + Vector3.UP * 0.18
	if not vrm_path.is_empty():
		load_character(vrm_path, current_character_id, current_character_label)

func load_character(model_source: Variant, char_id := "", char_label := "") -> bool:
	if _disposed or not is_inside_tree():
		return false
	var packed: PackedScene
	if not headless_logic_only:
		packed = model_source if model_source is PackedScene else load(String(model_source)) as PackedScene
		if packed == null:
			return false
	_clear_character()
	current_character_id = char_id
	current_character_label = char_label if not char_label.is_empty() else char_id
	if not headless_logic_only:
		character_instance = packed.instantiate() as Node3D
		add_child(character_instance)
		character_instance.rotation.x = deg_to_rad(78.0)
		character_instance.position.y = 0.24
		skeleton = character_instance.find_child("GeneralSkeleton", true, false) as Skeleton3D
		if skeleton == null or not rig.setup(skeleton):
			_clear_character()
			return false
		for node in character_instance.find_children("*", "AnimationPlayer", true, false):
			(node as AnimationPlayer).stop()
		expression_driver = EXPRESSIONS.new()
		if expression_driver.bind(character_instance):
			expression_driver.apply_closed_eyes()
		for node in skeleton.find_children("*", "SkeletonModifier3D", false, false):
			(node as SkeletonModifier3D).active = false
		skeleton.reset_bone_poses()
		var starting_bones: Array = initial_battle_pose.get("bones", [])
		if starting_bones.size() == skeleton.get_bone_count():
			character_instance.transform = initial_battle_pose.model
			for index in starting_bones.size():
				skeleton.set_bone_pose(index, starting_bones[index])
		skeleton.force_update_all_bone_transforms()
		MTOON.apply(character_instance, char_id, true)
		for mesh: MeshInstance3D in character_instance.find_children("*", "MeshInstance3D", true, false):
			for layer in [16, 17, 18]:
				mesh.set_layer_mask_value(layer, true)
		_build_physical_bones()
		if physical_bones.size() != 16:
			_clear_character()
			return false
	initial_battle_pose = {}
	if auto_start_ragdoll:
		start_ragdoll()
	character_changed.emit(current_character_id, current_character_label)
	return true


func _clear_character() -> void:
	stop_drag()
	_cancel_pose_tween()
	stop_ragdoll()
	if is_instance_valid(character_instance):
		character_instance.hide()
		for mesh: MeshInstance3D in character_instance.find_children("*", "MeshInstance3D", true, false):
			mesh.mesh = null
		character_instance.queue_free()
	character_instance = null
	skeleton = null
	expression_driver = null
	simulator = null
	physical_bones.clear()


func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	set_physics_process(false)
	_clear_character()
	queue_free()


func get_hips_world_position() -> Vector3:
	if headless_logic_only:
		return _logic_hips
	if simulator != null and simulator.is_simulating_physics() and physical_bones.has("Hips"):
		return physical_bones.Hips.global_position
	return get_pelvis_world_position()


func bone_world_position(bone_name: String) -> Vector3:
	if headless_logic_only:
		return _logic_hips + global_basis * Vector3(LOGIC_OFFSETS.get(bone_name, Vector3.ZERO))
	if physical_bones.has(bone_name) and simulator.is_simulating_physics():
		return physical_bones[bone_name].global_position
	var index: int = rig.semantic_bones.get(bone_name, -1)
	if skeleton != null and index >= 0:
		return skeleton.global_transform * skeleton.get_bone_global_pose(index).origin
	return get_hips_world_position()


func teleport_to_ground(ground: Vector3) -> void:
	if not headless_logic_only and not get_hips_world_position().is_finite() and skeleton != null:
		stop_ragdoll()
		skeleton.reset_bone_poses()
		character_instance.global_position = ground + Vector3.UP * 0.24
		skeleton.force_update_all_bone_transforms()
		start_ragdoll()
	else:
		move_hips_to(ground + Vector3.UP * 0.18)


func move_hips_to(target: Vector3) -> void:
	if headless_logic_only:
		_logic_hips = target
		return
	var displacement := target - get_hips_world_position()
	if simulator != null and simulator.is_simulating_physics():
		for bone: PhysicalBone3D in physical_bones.values():
			var placement := bone.global_transform
			placement.origin += displacement
			bone.global_transform = placement
			PhysicsServer3D.body_set_state(bone.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, placement)
			bone.linear_velocity = Vector3.ZERO
			bone.angular_velocity = Vector3.ZERO
	elif is_instance_valid(character_instance):
		character_instance.global_position += displacement


func _build_physical_bones() -> void:
	if not skeleton: return

	simulator = skeleton.get_node_or_null("PhysicalBoneSimulator3D") as PhysicalBoneSimulator3D
	if simulator == null:
		simulator = PhysicalBoneSimulator3D.new()
		simulator.name = "PhysicalBoneSimulator3D"
		skeleton.add_child(simulator)

	simulator.active = true
	for c in simulator.get_children():
		c.free() # Unbind old bone IDs before rebuilding in this same frame.
	physical_bones.clear()

	# Anatomical bone specifications for realistic humanoid ragdoll
	# In Godot 4, all PhysicalBone3D nodes MUST be direct children of PhysicalBoneSimulator3D
	# Skeleton3D hierarchy establishes joints automatically between physical bones
	# Mass rebalanced so adjacent bone ratio is <= 1:1.5 for optimal joint impulse propagation
	# Format: [name, radius, height, mass, joint_type, col_offset, joint_rot_deg, limit_lower, limit_upper, swing_span, twist_span]
	var bone_specs: Array = [
		["Hips", 0.09, 0.22, 6.0, PhysicalBone3D.JOINT_TYPE_NONE, Vector3(0, 0.08, 0), Vector3.ZERO, 0.0, 0.0, 0.0, 0.0],
		["Spine", 0.08, 0.18, 5.0, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.06, 0), Vector3.ZERO, 0.0, 0.0, 20.0, 15.0],
		["Chest", 0.085, 0.22, 5.0, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.11, 0), Vector3.ZERO, 0.0, 0.0, 20.0, 15.0],
		["Head", 0.09, 0.20, 3.4, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.10, 0), Vector3.ZERO, 0.0, 0.0, 25.0, 30.0],

		# Legs: Hinge joints with calibrated flexion limits (0° to 135°) to prevent hyperextension or backward folding
		["LeftUpperLeg", 0.065, 0.38, 4.0, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.20, 0), Vector3.ZERO, 0.0, 0.0, 45.0, 30.0],
		["LeftLowerLeg", 0.055, 0.38, 3.0, PhysicalBone3D.JOINT_TYPE_HINGE, Vector3(0, 0.20, 0), Vector3(0, 90.0, 0), 0.0, 135.0, 0.0, 0.0],
		["LeftFoot", 0.045, 0.14, 2.2, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.06, 0.02), Vector3.ZERO, 0.0, 0.0, 25.0, 25.0],

		["RightUpperLeg", 0.065, 0.38, 4.0, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.20, 0), Vector3.ZERO, 0.0, 0.0, 45.0, 30.0],
		["RightLowerLeg", 0.055, 0.38, 3.0, PhysicalBone3D.JOINT_TYPE_HINGE, Vector3(0, 0.20, 0), Vector3(0, 90.0, 0), 0.0, 135.0, 0.0, 0.0],
		["RightFoot", 0.045, 0.14, 2.2, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.06, 0.02), Vector3.ZERO, 0.0, 0.0, 25.0, 25.0],

		# Arms: Cone for shoulders, Hinge for elbows (0° to 135° forward flexion), Cone for wrists
		["LeftUpperArm", 0.045, 0.22, 3.4, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.10, 0), Vector3.ZERO, 0.0, 0.0, 50.0, 30.0],
		["LeftLowerArm", 0.040, 0.18, 2.3, PhysicalBone3D.JOINT_TYPE_HINGE, Vector3(0, 0.09, 0), Vector3(0, 90.0, 0), 0.0, 135.0, 0.0, 0.0],
		["LeftHand", 0.035, 0.10, 1.55, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.05, 0), Vector3.ZERO, 0.0, 0.0, 25.0, 25.0],

		["RightUpperArm", 0.045, 0.22, 3.4, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.10, 0), Vector3.ZERO, 0.0, 0.0, 50.0, 30.0],
		["RightLowerArm", 0.040, 0.18, 2.3, PhysicalBone3D.JOINT_TYPE_HINGE, Vector3(0, 0.09, 0), Vector3(0, -90.0, 0), 0.0, 135.0, 0.0, 0.0],
		["RightHand", 0.035, 0.10, 1.55, PhysicalBone3D.JOINT_TYPE_CONE, Vector3(0, 0.05, 0), Vector3.ZERO, 0.0, 0.0, 25.0, 25.0],
	]

	for spec in bone_specs:
		var bname: String = spec[0]
		var radius: float = spec[1]
		var height: float = spec[2]
		var mass: float = spec[3]
		var joint_t: int = spec[4]
		var col_offset: Vector3 = spec[5]
		var joint_rot_deg: Vector3 = spec[6]
		var limit_lower: float = spec[7]
		var limit_upper: float = spec[8]
		var swing_span: float = spec[9]
		var twist_span: float = spec[10]

		var b_idx: int = rig.physical_index(bname)
		if b_idx < 0:
			continue

		var b_gr: Transform3D = skeleton.get_bone_global_rest(b_idx)

		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + bname
		pb.bone_name = skeleton.get_bone_name(b_idx)
		pb.joint_type = joint_t
		pb.mass = mass
		pb.friction = 0.15 # Low friction allows smooth floor sliding without sticking
		pb.linear_damp = 0.12 # Low damping preserves momentum propagation
		pb.angular_damp = 0.30 # Minimal rotational damping prevents flailing
		pb.can_sleep = false # Keep active so it doesn't freeze asleep
		pb.collision_layer = 4 # Physical ragdoll corpse layer
		pb.collision_mask = 1 # Collides with Floor & Furniture (Layer 1)
		# Move the BODY center, retaining the bone and joint at their anatomical anchors.
		# MMD torso and lower-body branches share BodyRoot, not necessarily the pelvis.
		if bname == "Hips":
			col_offset = b_gr.affine_inverse() * rig.rest_world[rig.pelvis].origin
		pb.body_offset = Transform3D(Basis.IDENTITY, col_offset)
		pb.transform = skeleton.get_bone_global_pose(b_idx) * pb.body_offset
		pb.set_meta("corpse_bone_name", bname)

		if joint_t == PhysicalBone3D.JOINT_TYPE_HINGE:
			var rot_rad := Vector3(deg_to_rad(joint_rot_deg.x), deg_to_rad(joint_rot_deg.y), deg_to_rad(joint_rot_deg.z))
			pb.joint_rotation = rot_rad
			pb.joint_offset = Transform3D(Basis.from_euler(rot_rad), Vector3.ZERO)
			pb.set("joint_constraints/angular_limit_enabled", true)
			pb.set("joint_constraints/angular_limit_lower", limit_lower)
			pb.set("joint_constraints/angular_limit_upper", limit_upper)
		elif joint_t == PhysicalBone3D.JOINT_TYPE_CONE:
			pb.set("joint_constraints/swing_span", swing_span)
			pb.set("joint_constraints/twist_span", twist_span)

		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = radius
		cap.height = height
		col.shape = cap
		col.position = Vector3.ZERO # Body offset already places the shape center.
		pb.add_child(col)

		# All 16 PhysicalBone3D are direct children of PhysicalBoneSimulator3D
		simulator.add_child(pb)
		physical_bones[bname] = pb

func start_ragdoll() -> void:
	if not headless_logic_only and not simulator:
		return
	_cancel_pose_tween()
	dragged_bone = null
	drag_anchor = null
	tween_active = false
	current_state = State.RAGDOLL
	if simulator != null:
		simulator.physical_bones_start_simulation()
	state_changed.emit(current_state)

func stop_ragdoll() -> void:
	if not simulator: return
	simulator.physical_bones_stop_simulation()

func start_drag(bone_name: String, anchor: Node3D) -> bool:
	if _disposed or not is_instance_valid(anchor) or (not headless_logic_only and simulator == null):
		return false
	if headless_logic_only:
		drag_anchor = anchor
		dragged_bone_name = bone_name
		current_state = State.DRAGGING
		state_changed.emit(current_state)
		return true
	drag_anchor = anchor

	if current_state == State.POSED or current_state == State.POSED_DRAGGING:
		# Posed dragging: Drag the posed body smoothly along the floor/bed without breaking pose!
		dragged_bone_name = bone_name
		current_state = State.POSED_DRAGGING
		state_changed.emit(current_state)
		return true

	# Limp ragdoll dragging
	if not physical_bones.has(bone_name):
		if physical_bones.has("LeftFoot"): bone_name = "LeftFoot"
		elif physical_bones.has("Hips"): bone_name = "Hips"
		else: return false

	dragged_bone = physical_bones[bone_name]
	dragged_bone_name = bone_name
	current_state = State.DRAGGING

	if not simulator.is_simulating_physics():
		simulator.physical_bones_start_simulation()

	state_changed.emit(current_state)
	return true

func stop_drag() -> void:
	dragged_bone = null
	drag_anchor = null
	if current_state == State.DRAGGING:
		current_state = State.RAGDOLL
		state_changed.emit(current_state)
	elif current_state == State.POSED_DRAGGING:
		current_state = State.POSED
		state_changed.emit(current_state)

func step_logic(delta: float) -> void:
	if headless_logic_only and current_state == State.DRAGGING and is_instance_valid(drag_anchor):
		var offset := bone_world_position(dragged_bone_name) - _logic_hips
		_logic_hips = _logic_hips.move_toward(drag_anchor.global_position - offset, max_drag_velocity * delta)


func _physics_process(delta: float) -> void:
	if headless_logic_only:
		return
	if current_state == State.DRAGGING and dragged_bone and drag_anchor:
		_process_ragdoll_drag(delta)
	elif current_state == State.POSED_DRAGGING and drag_anchor:
		_process_posed_drag(delta)

func _process_ragdoll_drag(delta: float) -> void:
	if not dragged_bone or not drag_anchor: return
	var target_pos := drag_anchor.global_position
	var current_pos := dragged_bone.global_position
	var to_target := target_pos - current_pos

	# High-responsiveness spring drive on grabbed bone
	var dist := to_target.length()
	var pull_dir := to_target.normalized()
	var pull_vel := pull_dir * (dist * drag_spring_strength)
	if pull_vel.length() > max_drag_velocity:
		pull_vel = pull_vel.normalized() * max_drag_velocity

	# Fast responsiveness ensures sufficient momentum transfers through the joint chain to pull the whole body
	dragged_bone.linear_velocity = dragged_bone.linear_velocity.lerp(pull_vel, clampf(delta * 26.0, 0.0, 1.0))

func _process_posed_drag(delta: float) -> void:
	if not character_instance or not drag_anchor: return

	# Smoothly slide the posed character along the floor/bed towards player's drag anchor
	var target_h_pos := Vector3(drag_anchor.global_position.x, character_instance.global_position.y, drag_anchor.global_position.z)
	var to_target := target_h_pos - character_instance.global_position
	var dist := to_target.length()

	if dist > 0.04:
		var move_speed := clampf(dist * 3.5, 0.0, 3.8)
		var move_dir := to_target.normalized()
		character_instance.global_position += move_dir * move_speed * delta

		# Gentle secondary sway to give organic liveliness
		posed_drag_sway += delta * 6.0
		var sway_offset := sin(posed_drag_sway) * 0.02
		character_instance.rotation.z = lerpf(character_instance.rotation.z, sway_offset, delta * 4.0)

func apply_pose_by_name(pose_name: String, duration: float = 0.35) -> bool:
	var path := POSES_DIR + "/" + pose_name + ".json"
	if not FileAccess.file_exists(path):
		path = POSES_DIR + "/" + pose_name
	if not FileAccess.file_exists(path):
		printerr("Pose file not found: ", path)
		return false
	return apply_pose_file(path, duration)

func apply_pose_file(path: String, duration: float = 0.35) -> bool:
	var raw := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(raw)
	if typeof(data) != TYPE_DICTIONARY:
		printerr("Invalid pose JSON: ", path)
		return false
	return apply_pose_data(data, duration)

func apply_pose_data(data: Dictionary, duration: float = 0.35) -> bool:
	if skeleton == null:
		return false
	var payload := HUMANOID_RIG.pose_payload(data)
	if payload.is_empty():
		push_warning("Pose needs humanoid_pose or its explicit source_model; re-save it in the MMD preview.")
		return false
	_cancel_pose_tween()
	stop_drag()

	# Synchronize world position with current corpse location on the supporting surface (floor/bed/desk)
	if simulator and simulator.is_simulating_physics() and physical_bones.has("Hips"):
		var hip_pos := get_pelvis_world_position()
		var ground_y := 0.0
		var space_state := get_world_3d().direct_space_state
		if space_state:
			var ray_from := hip_pos + Vector3(0, 0.5, 0)
			var ray_to := hip_pos - Vector3(0, 4.0, 0)
			var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1) # Layer 1: Floor & Furniture
			var hit := space_state.intersect_ray(query)
			if hit:
				ground_y = hit.position.y
		character_instance.global_position = Vector3(hip_pos.x, ground_y, hip_pos.z)

		# Align yaw with torso orientation
		if physical_bones.has("Chest"):
			var chest_pos: Vector3 = physical_bones["Chest"].global_position
			var fwd: Vector3 = (hip_pos - chest_pos)
			fwd.y = 0.0
			if fwd.length_squared() > 0.01:
				character_instance.look_at(character_instance.global_position + fwd.normalized(), Vector3.UP)
		_pose_anchor = character_instance.transform
	elif current_state not in [State.POSED, State.POSED_DRAGGING]:
		_pose_anchor = character_instance.transform
	else:
		# Preserve subsequent dragging of a posed actor, without accumulating the pose offset.
		var local_pelvis := to_local(get_pelvis_world_position())
		_pose_anchor.origin.x = local_pelvis.x
		_pose_anchor.origin.z = local_pelvis.z
	stop_ragdoll()
	current_state = State.POSED
	current_pose_name = data.get("name", "pose")
	current_pose_data = data
	state_changed.emit(current_state)

	_interpolate_to_pose(payload, duration)
	return true

func _cancel_pose_tween() -> void:
	tween_active = false
	if _pose_tween != null and _pose_tween.is_valid(): _pose_tween.kill()
	_pose_tween = null

func get_pelvis_world_position() -> Vector3:
	if skeleton == null or rig.pelvis < 0: return global_position
	return skeleton.global_transform * skeleton.get_bone_global_pose(rig.pelvis).origin

func _interpolate_to_pose(payload: Dictionary, duration: float) -> void:
	if not skeleton: return
	var solution := rig.solve_pose(payload)
	var start_rotations: Dictionary = {}
	var start_positions: Dictionary = {}
	for idx in rig.order:
		start_rotations[idx] = skeleton.get_bone_pose_rotation(idx)
		start_positions[idx] = skeleton.get_bone_pose_position(idx)
	var skel_in_model := character_instance.global_transform.affine_inverse() * skeleton.global_transform
	var offset: Vector3 = skel_in_model.basis * solution.root_displacement
	var pelvis_in_model: Vector3 = skel_in_model * solution.pelvis_position
	var projected: Vector3 = _pose_anchor.basis * pelvis_in_model
	var end_position: Vector3 = _pose_anchor.origin + _pose_anchor.basis * offset - Vector3(projected.x, 0, projected.z)
	var start_position := character_instance.position
	var apply_frame := func(t: float):
		for idx in rig.order:
			skeleton.set_bone_pose_rotation(idx, start_rotations[idx].slerp(solution.rotations[idx], t))
			skeleton.set_bone_pose_position(idx, start_positions[idx].lerp(rig.rest_local[idx].origin, t))
			skeleton.set_bone_pose_scale(idx, rig.rest_local[idx].basis.get_scale())
		character_instance.position = start_position.lerp(end_position, t)
		skeleton.force_update_all_bone_transforms()
	if duration <= 0.0:
		apply_frame.call(1.0)
		pose_applied.emit(current_pose_name)
		return
	tween_active = true
	var tw := create_tween()
	_pose_tween = tw
	tw.set_ease(Tween.EASE_OUT)
	tw.set_trans(Tween.TRANS_CUBIC)

	tw.tween_method(apply_frame, 0.0, 1.0, duration)

	tw.finished.connect(func():
		tween_active = false
		pose_applied.emit(current_pose_name)
	)

func get_closest_bone_to_ray(ray_origin: Vector3, ray_dir: Vector3, max_dist := 3.2) -> Dictionary:
	var closest := {}
	var min_perp_dist := 0.42
	for bone_name: String in GRABBABLE:
		var point := bone_world_position(bone_name)
		var to_bone := point - ray_origin
		var depth := to_bone.dot(ray_dir)
		if depth < 0.0 or depth > max_dist:
			continue
		var distance := (to_bone - ray_dir * depth).length()
		if distance < min_perp_dist:
			min_perp_dist = distance
			closest = {"bone_name": bone_name, "physical_bone": physical_bones.get(bone_name),
				"distance": distance, "point": point, "depth": depth}
	return closest
