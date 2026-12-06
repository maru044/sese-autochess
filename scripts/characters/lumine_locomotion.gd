extends Node3D

signal foot_planted(point: Vector2, yaw: float, left: bool, running: bool)

const HUMANOID_RIG := preload("res://scripts/characters/humanoid_rig.gd")
const SAND_FOOT_CONTACT := preload("res://scripts/characters/sand_foot_contact.gd")
const MODEL := preload("res://assets/characters/roster/lumine/lumine.vrm")
const CLIPS := {
	&"idle": preload("res://assets/characters/motion_review/A01.tres"),
	&"walk": preload("res://assets/characters/motion_review/A05.tres"),
	&"run": preload("res://assets/characters/motion_review/A06.tres"),
	&"jump_start": preload("res://assets/characters/motion_review/A18.tres"),
	&"jump_air": preload("res://assets/characters/motion_review/A19.tres"),
	&"jump_land": preload("res://assets/characters/motion_review/A20.tres"),
	&"greet": preload("res://assets/characters/motion_review/A25.tres"),
}
const LEGACY_CENTER_REST := Vector3(0.0, 0.661507, 0.0)
# Measured heel-strike phases for the retargeted A05 and A06, left then right.
# Foot and toe positions are sampled from the live blended pose at those phases.
const WALK_CONTACTS := Vector2(0.55, 0.045)
const RUN_CONTACTS := Vector2(0.57, 0.083)

var character: Node3D
var skeleton: Skeleton3D
var animation_player: AnimationPlayer
var state: StringName
var _rig: HUMANOID_RIG
var sand_foot_contact: SAND_FOOT_CONTACT
var _feet := PackedInt32Array()
var _toes := PackedInt32Array()
var _previous_phase := 0.0


func _ready() -> void:
	character = MODEL.instantiate()
	add_child(character)
	skeleton = character.find_child("GeneralSkeleton", true, false) as Skeleton3D
	skeleton.motion_scale = 1.0
	var imported_player := character.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if imported_player != null:
		imported_player.stop()
	skeleton.reset_bone_poses()
	for side in ["Left", "Right"]:
		_feet.append(skeleton.find_bone(side + "Foot"))
		_toes.append(skeleton.find_bone(side + "Toes"))

	_rig = HUMANOID_RIG.new()
	if not _rig.setup(skeleton):
		push_error("Invalid Lumine locomotion rig")
		return
	var path := character.get_path_to(skeleton)
	var center_name := skeleton.get_bone_name(_rig.center)
	var rest_origin := skeleton.get_bone_rest(_rig.center).origin
	var library := AnimationLibrary.new()
	for clip_name: StringName in CLIPS:
		var clip := CLIPS[clip_name].duplicate(true) as Animation
		clip.loop_mode = Animation.LOOP_LINEAR if clip_name in [&"idle", &"walk", &"run", &"jump_air"] else Animation.LOOP_NONE
		_retarget_and_center_clip(clip, path, center_name, rest_origin)
		library.add_animation(clip_name, clip)

	animation_player = AnimationPlayer.new()
	animation_player.name = "WorldMotionPlayer"
	animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	character.add_child(animation_player)
	animation_player.add_animation_library("", library)
	set_state(&"idle")


func enable_sand_foot_contact(controller: CharacterBody3D) -> void:
	sand_foot_contact = SAND_FOOT_CONTACT.new()
	sand_foot_contact.name = "SandFootContact"
	sand_foot_contact.setup(_rig, controller, _foot_support_weights)
	skeleton.add_child(sand_foot_contact)


func _foot_support_weights() -> Vector2:
	# Daily poses can stop or replace locomotion playback without changing state.
	if animation_player == null or not animation_player.is_playing() or animation_player.current_animation != state:
		return Vector2.ZERO
	if state == &"idle" or state == &"greet" or state == &"jump_land":
		return Vector2.ONE
	if state != &"walk" and state != &"run":
		return Vector2.ZERO
	var length := animation_player.current_animation_length
	if length <= 0.0:
		return Vector2.ZERO
	var phase := animation_player.current_animation_position / length
	var running := state == &"run"
	var contacts := RUN_CONTACTS if running else WALK_CONTACTS
	var durations := Vector2(0.18, 0.15) if running else Vector2(0.50, 0.45)
	var blend := 0.036 if running else 0.065
	var weights := Vector2.ZERO
	for side in 2:
		var elapsed := fposmod(phase - contacts[side] + blend, 1.0)
		weights[side] = smoothstep(0.0, blend, elapsed) * (1.0 - smoothstep(durations[side], durations[side] + blend, elapsed))
	return weights


func set_state(next: StringName) -> void:
	if next == state:
		return
	state = next
	_previous_phase = 0.0
	animation_player.play(state, 0.14)


func check_foot_contacts() -> void:
	if (state != &"walk" and state != &"run") or animation_player.current_animation != state:
		return
	var phase := animation_player.current_animation_position / animation_player.current_animation_length
	var contacts := RUN_CONTACTS if state == &"run" else WALK_CONTACTS
	for side in 2:
		var contact := contacts[side]
		var crossed := _previous_phase < contact and contact <= phase
		if phase < _previous_phase:
			crossed = _previous_phase < contact or contact <= phase
		if crossed:
			_emit_foot_contact(side)
	_previous_phase = phase


func _emit_foot_contact(side: int) -> void:
	if sand_foot_contact != null:
		sand_foot_contact.mark_footprint(side, Vector2.ZERO, 0.0)
	var ankle := skeleton.to_global(skeleton.get_bone_global_pose(_feet[side]).origin)
	var toes := skeleton.to_global(skeleton.get_bone_global_pose(_toes[side]).origin)
	var sole := ankle.lerp(toes, 0.4)
	var heading := Vector2(global_basis.z.x, global_basis.z.z).normalized()
	var sole_direction := Vector2(toes.x - ankle.x, toes.z - ankle.z).normalized()
	if sole_direction.dot(heading) > 0.45:
		heading = sole_direction
	foot_planted.emit(Vector2(sole.x, sole.z), atan2(heading.x, heading.y), side == 0, state == &"run")


# Old Ganyu world clips label their center control as Hips. This remap applies
# only to that clip set. Shared humanoid clips use a different track schema.
func _retarget_and_center_clip(clip: Animation, path: NodePath, center_name: String, rest_origin: Vector3) -> void:
	for track in clip.get_track_count():
		var source := clip.track_get_path(track)
		if source.get_subname_count() == 0:
			continue
		var bone := String(source.get_subname(0))
		var is_center := bone == "Hips"
		clip.track_set_path(track, NodePath("%s:%s" % [path, center_name if is_center else bone]))
		if not is_center or clip.track_get_type(track) != Animation.TYPE_POSITION_3D:
			continue
		var count := clip.track_get_key_count(track)
		if count == 0:
			continue
		var average := Vector2.ZERO
		for key in count:
			var point: Vector3 = clip.track_get_key_value(track, key)
			average += Vector2(point.x, point.z) / float(count)
		for key in count:
			var point: Vector3 = clip.track_get_key_value(track, key)
			var offset := Vector3(point.x - average.x, point.y - LEGACY_CENTER_REST.y, point.z - average.y)
			clip.track_set_key_value(track, key, rest_origin + offset)
