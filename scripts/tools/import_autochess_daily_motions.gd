extends SceneTree

const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const RIG := preload("res://scripts/characters/humanoid_rig.gd")
const SOURCE := "D:/重要资产/02 动作/01 免费日常 CC0/Godot 日常动作"
const OUTPUT := "res://assets/animations/daily_life"
const CLIPS := [
	["daily_sit_enter", "A21", false], ["daily_sit_idle", "A22", true],
	["daily_sit_talk", "A23", true], ["daily_sit_exit", "A24", false],
	["daily_sit_dine", "A22", true], ["daily_lie_sleep", "A32", true],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var source_dir := SOURCE
	if not OS.get_cmdline_user_args().is_empty():
		source_dir = OS.get_cmdline_user_args()[0]
	var avatar := PLAYER.instantiate()
	root.add_child(avatar)
	avatar.set_physics_process(false)
	await process_frame
	await process_frame
	var actor = avatar.actor
	var skeleton: Skeleton3D = actor.skeleton
	var animator: AnimationPlayer = actor.animation_player
	animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var rig := RIG.new()
	if not rig.setup(skeleton) or DirAccess.make_dir_recursive_absolute(OUTPUT) != OK:
		quit(1)
		return
	var library := animator.get_animation_library(&"")
	for id in ["A21", "A22", "A23", "A24", "A28", "A32"]:
		var clip := load(source_dir.path_join(id + ".tres")) as Animation
		if clip == null:
			printerr("Missing daily source ", id)
			quit(1)
			return
		clip = clip.duplicate() as Animation
		actor._retarget_and_center_clip(clip, actor.character.get_path_to(skeleton), skeleton.get_bone_name(rig.center),
			skeleton.get_bone_rest(rig.center).origin)
		library.add_animation(id, clip)
	for row in CLIPS:
		var animation := _bake(row[0], row[1], row[2], animator, skeleton, rig)
		if ResourceSaver.save(animation, OUTPUT.path_join(String(row[0]) + ".tres")) != OK:
			quit(1)
			return
		print("Baked ", row[0], " ", animation.length, "s")
	avatar.queue_free()
	await process_frame
	quit(0)


func _bake(name: String, source: String, looping: bool, animator: AnimationPlayer, skeleton: Skeleton3D, rig: RIG) -> Animation:
	var dining := name == "daily_sit_dine"
	var clip := Animation.new()
	clip.resource_name = name
	clip.length = 2.4 if dining else animator.get_animation(source).length
	clip.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	clip.set_meta("shared_humanoid_schema", 1)
	clip.set_meta("reference_height", rig.rest_world[rig.pelvis].origin.y)
	clip.set_meta("source", "A22 + A28" if dining else source)
	clip.set_meta("rotation_space", "skeleton_world_rest_delta")
	clip.set_meta("translation_space", "physical_pelvis_rest_delta_metres")
	var tracks := {}
	for role: String in rig.semantic_bones:
		if role == "Root":
			continue
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, NodePath("GeneralSkeleton:" + role))
		tracks[role] = track
	var pelvis_track := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(pelvis_track, ^"GeneralSkeleton:Hips")
	var steps := ceili(clip.length * 30.0)
	for frame in range(steps + 1):
		var time := float(frame) / steps * clip.length
		var stamp := 0.0 if looping and frame == steps else time
		var posture := _pose(animator, skeleton, rig, source, stamp)
		if dining:
			var gesture := _pose(animator, skeleton, rig, "A28", clampf(stamp - 0.35, 0.0, animator.get_animation("A28").length))
			var weight := smoothstep(0.32, 0.52, stamp) * (1.0 - smoothstep(1.51, 1.89, stamp))
			for role: String in tracks:
				if role == "Head" or role == "Neck" or "Arm" in role or "Hand" in role or "Shoulder" in role \
						or ["Index", "Thumb", "Middle", "Ring", "Little"].any(func(finger): return finger in role):
					posture.rotations[role] = _quat(posture.rotations[role]).slerp(_quat(gesture.rotations[role]), weight)
		for role: String in tracks:
			var rotation: Variant = posture.rotations[role]
			clip.rotation_track_insert_key(tracks[role], time, rotation if rotation is Quaternion else _quat(rotation))
		var pelvis: Array = posture.pelvis_displacement
		clip.position_track_insert_key(pelvis_track, time, Vector3(pelvis[0], pelvis[1], pelvis[2]))
	return clip


func _pose(animator: AnimationPlayer, skeleton: Skeleton3D, rig: RIG, source: String, time: float) -> Dictionary:
	animator.play(source)
	animator.advance(0.0)
	animator.seek(time, true)
	skeleton.force_update_all_bone_transforms()
	return rig.capture_pose()


func _quat(row: Array) -> Quaternion:
	return Quaternion(row[0], row[1], row[2], row[3])
