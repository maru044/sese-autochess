extends GPUParticles3D

const GRAIN_COLORS := [Color("b78349"), Color("d09b58"), Color("e7bc81")]
const EMIT_FLAGS := (EMIT_FLAG_POSITION | EMIT_FLAG_ROTATION_SCALE | EMIT_FLAG_VELOCITY
	| EMIT_FLAG_COLOR | EMIT_FLAG_CUSTOM)


func kick(point: Vector3, direction: Vector2, strength: float, count: int) -> void:
	var angle := direction.angle()
	var spread := PI if direction.is_zero_approx() else 1.12
	for _index in count:
		var launch := Vector2.from_angle(angle + randf_range(-spread, spread))
		var offset := launch * randf_range(0.028, lerpf(0.08, 0.15, strength))
		var origin := point + Vector3(offset.x, 0.018, offset.y)
		var horizontal_speed := randf_range(0.28, 1.0) * lerpf(0.52, 1.05, strength)
		var lift := randf_range(0.72, 1.0) * lerpf(0.90, 1.39, strength)
		var launch_velocity := Vector3(launch.x * horizontal_speed, lift, launch.y * horizontal_speed)
		var flight_time := (lift + sqrt(lift * lift + 2.0 * 9.8 * 0.018)) / 9.8
		var size := randf_range(0.009, 0.021)
		var grain := Color(0.0, minf(flight_time, randf_range(0.19, 0.29)), size, 0.0)
		var tint: Color = GRAIN_COLORS[randi_range(0, GRAIN_COLORS.size() - 1)]
		emit_particle(Transform3D(Basis.from_scale(Vector3.ONE * size), origin), launch_velocity, tint, grain, EMIT_FLAGS)
