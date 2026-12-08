class_name AutochessDailyTransition
extends RefCounted
## Shared root motion and pose stages for the player and residents.

const WALK_SPEED := 1.65
const TURN_TIME := 0.20
const SIT_TIME := 0.66
const STAND_TIME := 0.48
const BED_TIME := 0.62
const BEDSIDE_INSET := 0.43
const SEAT_STEP := 0.14


class Segment:
	var target: Vector3
	var yaw: float
	var seconds: float
	var motion: StringName
	var fit_start := 0.0
	var fit_end := 0.0


var position: Vector3
var yaw: float
var walk_distance := 0.0
var elapsed := 0.0
var stage: Segment
var _segments: Array[Segment] = []
var _travelled := PackedVector3Array()
var _from: Vector3
var _from_yaw := 0.0


func _init(start: Vector3, heading: float) -> void:
	position = start
	yaw = heading
	_travelled.append(start)


static func enter(row: Dictionary, point: Vector3, heading: float) -> AutochessDailyTransition:
	var flow := new(point, heading)
	if row.has("pose_steps"):
		flow._walk_path(row.pose_steps)
	else:
		flow._walk_to(occupied_position(row))
	flow._turn_to(float(row.facing_yaw))
	if row.activity_type not in ["stand_bar", "stand_railing", "stand_view"]:
		flow._hold(&"sit_enter", SIT_TIME, 0.0, 1.0)
		if row.activity_type == "lie":
			flow._hold(&"lie_sleep", BED_TIME)
	flow._next()
	return flow


static func leave(row: Dictionary, point: Vector3, heading: float, entering: AutochessDailyTransition = null) -> AutochessDailyTransition:
	var flow := new(point, heading)
	var occupied := entering == null
	var motion: StringName = &"" if occupied or entering.stage == null else entering.stage.motion
	if row.activity_type == "lie" and (occupied or motion == &"lie_sleep"):
		flow._hold(&"sit_idle", BED_TIME, 1.0, 1.0)
	if row.activity_type not in ["stand_bar", "stand_railing", "stand_view"] and (occupied or motion in [&"sit_enter", &"lie_sleep"]):
		var amount: float = entering.fit_amount() if motion == &"sit_enter" else 1.0
		flow._hold(&"sit_exit", STAND_TIME, amount, 0.0)
	if entering != null:
		var path: PackedVector3Array = entering._travelled.duplicate()
		path.reverse()
		flow._walk_path(path)
	elif row.has("pose_steps"):
		var path: PackedVector3Array = row.pose_steps.duplicate()
		path.reverse()
		flow._walk_path(path)
	flow._walk_to(row.exit_pos)
	flow._hold(&"idle", 0.18)
	flow._next()
	return flow


static func occupied_position(row: Dictionary) -> Vector3:
	if row.has("pose_steps"):
		return row.pose_steps[-1]
	if row.activity_type == "lie":
		return row.approach_pos
	var destination := Vector3(row.seat_pos.x, row.approach_pos.y, row.seat_pos.z)
	if row.activity_type in ["stand_bar", "stand_railing", "stand_view"]:
		return destination
	return destination.move_toward(row.approach_pos, SEAT_STEP)


static func bed_edge(row: Dictionary) -> Vector3:
	var approach: Vector3 = row.approach_pos
	var mattress: Vector3 = row.seat_pos
	var edge := approach.lerp(mattress, BEDSIDE_INSET)
	edge.y = mattress.y
	return edge


func remaining_seconds() -> float:
	var seconds := 0.0 if stage == null else stage.seconds - elapsed
	for segment in _segments:
		seconds += segment.seconds
	return seconds


func fit_amount() -> float:
	if stage == null:
		return 1.0
	return lerpf(stage.fit_start, stage.fit_end, smoothstep(0.0, stage.seconds, elapsed))


func step(delta: float) -> float:
	var remaining := delta
	var start := position
	var previous_distance := walk_distance
	if stage != null and elapsed >= stage.seconds:
		_next()
	while stage != null and remaining > 0.000001:
		var spent := minf(stage.seconds - elapsed, remaining)
		elapsed += spent
		remaining -= spent
		if stage.motion == &"walk":
			var previous := position
			position = _from.lerp(stage.target, clampf(elapsed / stage.seconds, 0.0, 1.0))
			walk_distance += previous.slide(Vector3.UP).distance_to(position.slide(Vector3.UP))
			yaw = stage.yaw
		elif stage.motion == &"idle":
			yaw = lerp_angle(_from_yaw, stage.yaw, smoothstep(0.0, stage.seconds, elapsed))
		else:
			yaw = stage.yaw
		if elapsed >= stage.seconds:
			if stage.motion == &"walk":
				_travelled.append(stage.target)
				if _segments.is_empty() or _segments[0].motion != &"walk":
					break
			elif not _segments.is_empty():
				# Render the completed posture or turn before the next stage moves the root.
				break
			_next()
	if walk_distance > previous_distance and not position.is_equal_approx(start):
		var travel := position - start
		if Vector2(travel.x, travel.z).length_squared() > 0.00000001:
			yaw = atan2(travel.x, travel.z)
	return remaining


func _walk_path(points: PackedVector3Array) -> void:
	for point in points:
		_walk_to(point)


func _walk_to(target: Vector3) -> void:
	var origin := position if _segments.is_empty() else _segments[-1].target
	var direction := target - origin
	if direction.length_squared() < 0.00000001:
		return
	var heading := atan2(direction.x, direction.z)
	var prior := yaw if _segments.is_empty() else _segments[-1].yaw
	if absf(angle_difference(prior, heading)) > 0.50:
		_turn_to(heading)
	_append(target, heading, direction.length() / WALK_SPEED, &"walk")


func _turn_to(heading: float) -> void:
	var prior := yaw if _segments.is_empty() else _segments[-1].yaw
	if absf(angle_difference(prior, heading)) > 0.001:
		var origin := position if _segments.is_empty() else _segments[-1].target
		_append(origin, heading, TURN_TIME, &"idle")


func _hold(motion: StringName, seconds: float, from_fit := 0.0, to_fit := 0.0) -> void:
	var origin := position if _segments.is_empty() else _segments[-1].target
	var heading := yaw if _segments.is_empty() else _segments[-1].yaw
	_append(origin, heading, seconds, motion)
	_segments[-1].fit_start = from_fit
	_segments[-1].fit_end = to_fit


func _append(target: Vector3, heading: float, seconds: float, motion: StringName) -> void:
	var segment := Segment.new()
	segment.target = target
	segment.yaw = heading
	segment.seconds = seconds
	segment.motion = motion
	_segments.append(segment)


func _next() -> void:
	stage = null if _segments.is_empty() else _segments.pop_front()
	elapsed = 0.0
	_from = position
	_from_yaw = yaw
