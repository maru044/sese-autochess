extends SceneTree

const STEER := preload("res://scripts/island/centaur_steering.gd")
var passed := 0
var failed := 0


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error(what)


func _arc(hz: int, top: float, degrees: float) -> Vector4:
	var pilot := STEER.new()
	var dt := 1.0 / hz
	var state := Vector2(0.0, top)
	var goal := deg_to_rad(degrees)
	var input := Vector3(sin(goal), 0.0, cos(goal))
	var pos := Vector3.ZERO
	var slowest := top
	var duration := 0.0
	var first := 0.0
	var peak := 0.0
	var reached := false
	var stable := true
	for tick in 2 * hz:
		var old := state
		state = pilot.step(dt, state.x, state.y, input, top)
		var turn := angle_difference(old.x, state.x)
		if tick == 0:
			first = state.y
		stable = stable and turn * signf(degrees) >= -0.0001 and absf(turn) <= dt * STEER.PIVOT_RATE + 0.0001
		peak = maxf(peak, absf(pilot.bank))
		slowest = minf(slowest, state.y)
		if not reached:
			pos += Vector3(sin(state.x), 0.0, cos(state.x)) * state.y * dt
			duration += dt
			reached = absf(angle_difference(state.x, goal)) < 0.001
	_check(reached and stable and peak <= STEER.BANK_LIMIT and state.y > top - 0.01, "reach and recover " + str(degrees))
	if degrees == 180.0:
		_check(first < top and first > top - 0.69 and slowest > 0.0 and slowest < 1.1, "smooth reverse braking")
	print("STEER ", hz, "Hz ", top, "m/s turn ", degrees, "deg: seconds=", snappedf(duration, 0.001), " center displacement=", pos, " min_speed=",snappedf(slowest,0.001)," peak_bank_deg=",snappedf(rad_to_deg(peak),0.001))
	return Vector4(duration, pos.x, pos.z, slowest)


func _reverse(hz: int) -> void:
	var p := STEER.new()
	var dt := 1.0 / hz
	var v := Vector2(.37, 6.5)
	var saw_stop := false
	var saw_back := false
	var monotone := true
	var length := 0.0
	for i in hz:
		var prior := v
		v = p.step(dt, v.x, v.y, Vector3.BACK, 6.5, false, true)
		monotone = monotone and v.y <= prior.y + .0001
		if i == 0:
			_check(v.y > 6.5 - .7 and v.y < 6.5, "reverse starts with a smooth brake")
		if v.y < 0.0:
			saw_back = true
			monotone = monotone and saw_stop
			length -= dt * v.y
		elif v.y == 0.0:
			saw_stop = true
	_check(saw_back and saw_stop and monotone and absf(v.y + STEER.BACK_SPEED) < .001, "reverse crosses zero, settles at capped pace")
	_check(absf(angle_difference(v.x, .37)) < .001 and length > .4 and length < .7, "S backs off without turning")
	var a := p.step(dt, v.x, v.y, Vector3.ZERO, 2.35, false, true, -1.0)
	p.reset()
	var b := p.step(dt, v.x, v.y, Vector3.ZERO, 2.35, false, true, 1.0)
	var inc := angle_difference(v.x, b.x)
	_check(inc > 0.0 and inc <= 1.1 * dt and absf(angle_difference(v.x, a.x) + inc) < .0001, "S+A/D mirror, steer tail gently")
	var airborne := p.step(dt, v.x, 6.5, Vector3.BACK, 6.5, true, true, -1.0)
	_check(absf(angle_difference(airborne.x, v.x)) < .001 and airborne.y == 6.5, "S cannot reverse hop")
	var stopped := false
	var crossed := false
	for i in hz:
		v = p.step(dt, v.x, v.y, Vector3(sin(v.x), 0.0, cos(v.x)), 2.35)
		if v.y == 0.0:
			stopped = true
		if v.y > 0.0:
			crossed = stopped
	_check(stopped and crossed and v.y > 2.3, "forward explicitly brakes through zero first")
	var release := p.step(dt, .37, -STEER.BACK_SPEED, Vector3.ZERO, 6.5)
	_check(release.y > -STEER.BACK_SPEED and release.y <= 0.0 and absf(angle_difference(release.x,.37)) < .0001, "releasing reverse brakes and holds yaw")
	print("REVERSE ", hz, "Hz: straight backward travel in first second from sprint=", snappedf(length,.001), " m")


func _initialize() -> void:
	var ref := Vector4.ZERO
	for hz in [60, 30, 120]:
		_reverse(hz)
		var walking := _arc(hz, 2.35, 90.0)
		var running := _arc(hz, 6.5, 90.0)
		var left := _arc(hz, 6.5, -90.0)
		var reverse := _arc(hz, 6.5, 180.0)
		_check(absf(left.y + running.y) < 0.0005 and absf(left.z - running.z) < 0.0005, "symmetric steering")
		_check(walking.x < running.x and walking.z < running.z and running.z < 3.2, "wider turn at speed")
		_check(reverse.x < 1.1 and reverse.z < 2.0, "tight reverse")
		if hz == 60:
			ref = running
		else:
			_check(absf(ref.x - running.x) < 0.05 and absf(ref.z - running.z) < 0.16, "physics frequency response")
	var pilot := STEER.new()
	var state := Vector2(0.0, 6.5)
	for i in 60:
		state = pilot.step(1.0/60.0, state.x, state.y, Vector3.ZERO, 6.5)
	_check(state == Vector2.ZERO, "no yaw on coast")
	state = pilot.step(1.0/60.0, 0.0, 6.5, Vector3.RIGHT, 6.5, true)
	_check(state.y == 6.5 and absf(state.x) < 0.021 and pilot.bank == 0.0, "airborne turn limited, speed conserved")
	pilot.reset()
	state = Vector2.ZERO
	var continuous := true
	for i in 30:
		var before := state.x
		var aim := Vector3(0.005 if i%2==0 else -0.005,0,-1)
		state = pilot.step(1.0/60.0,state.x,state.y,aim,2.35)
		continuous = continuous and angle_difference(before, state.x) > -0.0001
	_check(continuous and state.x > 2.0, "no U-turn direction oscillation")
	print("STEERING ",passed,"/",passed+failed)
	quit(1 if failed else 0)
