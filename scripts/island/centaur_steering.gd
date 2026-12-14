extends RefCounted
## Camera-relative intent in world space. +Z is forward in the mounted rig.
## Integrate only turn rate and visual lean here. The caller owns collision and
## passes the actual speed/heading back each tick, including a blocked step.
const PIVOT_RATE := 5.65
const WALK_RATE := 4.2
const GALLOP_RATE := 2.26
const TURN_ACCEL := 41.0
const TURN_BRAKE := 52.0
const BACK_SPEED := 0.95
const BACK_TURN_RATE := 1.08
const BANK_LIMIT := 0.0698 # Four degrees, purely visual.

var bank := 0.0
var _yaw_rate := 0.0
var _turn_side := 1.0


func reset() -> void:
	bank = 0.0
	_yaw_rate = 0.0
	_turn_side = 1.0


## Returns (new yaw in radians, requested signed forward speed in metres per second).
func step(dt: float, yaw: float, speed: float, direction: Vector3, top_speed: float,
		airborne := false, reverse := false, reverse_turn := 0.0) -> Vector2:
	if dt <= 0.0:
		return Vector2(yaw, speed)
	if reverse or speed < 0.0:
		_yaw_rate = move_toward(_yaw_rate, 0.0, TURN_BRAKE * dt)
		bank = move_toward(bank, 0.0, 0.45 * dt)
		if airborne:
			return Vector2(yaw, speed)
		if not reverse or speed > 0.0:
			# Direction changes always brake through zero first.
			var brake := 18.5 if speed > 0.0 else 9.0
			return Vector2(yaw, move_toward(speed, 0.0, brake * dt))
		var backwards := move_toward(speed, -BACK_SPEED, 4.4 * dt)
		var rate := BACK_TURN_RATE * smoothstep(0.0, 0.63, -backwards)
		# In the +Z rig frame, positive yaw points the tail towards its right.
		var turn := clampf(reverse_turn, -1.0, 1.0) * rate * dt
		return Vector2(wrapf(yaw + turn, -PI, PI), backwards)

	var input := direction.slide(Vector3.UP)
	var strength := minf(input.length(), 1.0)
	if strength < 0.001:
		# Orbiting the camera with no stick intent must not steer the mount.
		_yaw_rate = 0.0
		bank = move_toward(bank, 0.0, 0.45 * dt)
		return Vector2(yaw, speed if airborne else move_toward(speed, 0.0, 15.0 * dt))

	var error := angle_difference(yaw, atan2(input.x, input.z))
	var angle := absf(error)
	# A few degrees of hysteresis keep a near-perfect U-turn from flipping
	# sides every time the camera moves across the opposite heading.
	if angle > PI - 0.055:
		error = _turn_side * angle
	elif angle > 0.001:
		_turn_side = signf(error)

	# Fast turns describe wider arcs. Braking ahead of a tight corner lets
	# yaw authority return progressively instead of stopping dead at 90°.
	var cap := lerpf(PIVOT_RATE, WALK_RATE, smoothstep(0.0, 2.35, speed))
	cap = lerpf(cap, GALLOP_RATE, smoothstep(2.35, 6.5, speed))
	var stride := top_speed * strength
	var turn_pace := lerpf(stride, minf(stride, 4.1), smoothstep(0.45, 1.62, angle))
	turn_pace = lerpf(turn_pace, minf(stride, 0.48), smoothstep(1.58, 2.30, angle))
	if airborne:
		cap = minf(cap, 1.16)
	else:
		var accel := 10.5 if speed < 2.35 else 8.0
		if turn_pace < speed:
			accel = lerpf(12.5, 19.0, smoothstep(1.62, 2.40, angle))
		speed = move_toward(speed, turn_pace, accel * dt)

	# Finite stopping distance for rotation. Slow the last steps on approach;
	# don't overshoot the requested heading, even at a 30 Hz physics rate.
	var target := signf(error) * minf(cap, sqrt(2.0 * TURN_BRAKE * angle))
	var torque := TURN_ACCEL if absf(target) > absf(_yaw_rate) and target * _yaw_rate >= 0.0 else TURN_BRAKE
	_yaw_rate = clampf(move_toward(_yaw_rate, target, torque * dt), -cap, cap)
	var delta := _yaw_rate * dt
	if delta * error >= 0.0 and absf(delta) >= angle:
		delta = error
		_yaw_rate = 0.0
	# Positive yaw steers toward +X, thus local +Y must roll toward +X (-Z).
	var lean := 0.0 if airborne else clampf(-speed * (delta / dt) * 0.0049, -BANK_LIMIT, BANK_LIMIT)
	bank = lerpf(bank, lean, 1.0 - exp(-11.0 * dt))
	return Vector2(wrapf(yaw + delta, -PI, PI), speed)
