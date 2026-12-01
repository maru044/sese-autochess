extends RefCounted
## Prism Route's character-sized grass push and fading movement history.

const MAX_SOURCES := 16
const RECOVERY_SECONDS := 1.6
const SAMPLE_SECONDS := 0.075
const SAMPLE_DISTANCE := 0.40
const TELEPORT_DISTANCE := 12.0
const RADIUS := 0.45
const STRENGTH := 0.50
const MARGIN := 0.35
const VERTICAL_RANGE := 1.15

var _actor: Node3D
var _history: Array[Vector4] = [] # World position in xyz, sample age in w.
var _starts := PackedVector4Array()
var _ends := PackedVector4Array()
var _sample_clock := 0.0
var _last_sample := Vector3.ZERO
var _previous_position := Vector3.ZERO
var _have_position := false


func _init() -> void:
	_starts.resize(MAX_SOURCES)
	_ends.resize(MAX_SOURCES)


func set_actor(actor: Node3D) -> void:
	if _actor == actor:
		return
	_actor = actor
	reset()


func reset() -> void:
	_history.clear()
	_sample_clock = 0.0
	_have_position = false


func update(delta: float, material: ShaderMaterial) -> void:
	if not is_instance_valid(_actor) or not _actor.is_visible_in_tree():
		reset()
		material.set_shader_parameter("use_grass_interaction", false)
		material.set_shader_parameter("grass_push_count", 0)
		return

	var position := _actor.global_position
	if _have_position and position.distance_to(_previous_position) > TELEPORT_DISTANCE:
		reset()
	_previous_position = position
	for i in _history.size():
		var sample := _history[i]
		sample.w += delta
		_history[i] = sample
	while not _history.is_empty() and _history.back().w >= RECOVERY_SECONDS:
		_history.pop_back()

	_sample_clock += delta
	var current := Vector4(position.x, position.y, position.z, 0.0)
	if not _have_position or (_sample_clock >= SAMPLE_SECONDS and position.distance_to(_last_sample) >= SAMPLE_DISTANCE):
		_history.push_front(current)
		if _history.size() >= MAX_SOURCES:
			_history.pop_back()
		_last_sample = position
		_sample_clock = 0.0
		_have_position = true

	var count := _history.size() + 1
	var bounds_min := position
	var bounds_max := position
	for i in count:
		var sample := current if i == 0 else _history[i - 1]
		var point := Vector3(sample.x, sample.y, sample.z)
		var strength := STRENGTH * (1.0 - smoothstep(0.0, RECOVERY_SECONDS, sample.w))
		# Coincident endpoints select Prism Route's radial character footprint.
		_starts[i] = Vector4(point.x, point.y, point.z, RADIUS)
		_ends[i] = Vector4(point.x, point.y, point.z, strength)
		bounds_min = bounds_min.min(point)
		bounds_max = bounds_max.max(point)

	var reach := RADIUS + MARGIN
	var padding := Vector3(reach, VERTICAL_RANGE, reach)
	material.set_shader_parameter("use_grass_interaction", true)
	material.set_shader_parameter("grass_push_count", count)
	material.set_shader_parameter("grass_push_starts", _starts)
	material.set_shader_parameter("grass_push_ends", _ends)
	material.set_shader_parameter("grass_push_bounds_min", bounds_min - padding)
	material.set_shader_parameter("grass_push_bounds_max", bounds_max + padding)
