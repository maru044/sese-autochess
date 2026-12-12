extends RefCounted
## Temporary in-place presentation for actors owned by the shop or the board.

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const CLIP := "res://assets/animations/paired_motion_review/motions/kk_tachi_onani_a.tres"

var _avatar: MOTION
var _previous_path := ""
var _previous_time := 0.0
var _remaining := 0.0


func start(avatar: MOTION, duration: float) -> bool:
	if not is_instance_valid(avatar) or avatar.get_meta("tactile_active", false) or duration <= 0.0:
		return false
	stop()
	_previous_path = avatar.motion_resource
	_previous_time = avatar.time
	avatar.begin_pose_blend()
	if not avatar.set_motion(CLIP, false, false):
		return false
	_avatar = avatar
	_avatar.set_meta("f_exhibit_active", true)
	_remaining = duration
	avatar.sample_time(0.0)
	avatar.apply_pose_blend(0.0)
	return true


func step(delta: float) -> bool:
	if not is_instance_valid(_avatar):
		return false
	_remaining -= delta
	if _remaining <= 0.0 or _avatar.motion_resource != CLIP:
		stop()
		return false
	if not _avatar.get_meta("tactile_active", false):
		_avatar.sample_time(fposmod(_avatar.time + delta, _avatar.duration))
		_avatar.apply_pose_blend(delta)
	return true


func stop() -> void:
	if is_instance_valid(_avatar) and _avatar.motion_resource == CLIP and not _avatar.get_meta("tactile_active", false):
		_avatar.begin_pose_blend()
		_avatar.set_motion(_previous_path, false, false)
		_avatar.sample_time(_previous_time)
		_avatar.apply_pose_blend(0.0)
	if is_instance_valid(_avatar):
		_avatar.remove_meta("f_exhibit_active")
	_avatar = null
	_remaining = 0.0
