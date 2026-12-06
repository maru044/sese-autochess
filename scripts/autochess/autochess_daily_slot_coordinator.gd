class_name AutochessDailySlotCoordinator
extends RefCounted

signal vacate_requested(owner_id: int, token: int)

const SLOT_PATH := "res://data/autochess/daily_furniture_slots.json"
const MOTION_PATH := "res://data/autochess/daily_motions.json"
const PLAYER_ID := -1
const PLAYER_LUNCH_SEAT := "dining_table_01"

enum Status { FREE, RESERVED, OCCUPIED, EXITING }

var slots: Dictionary = {}
var routing: Dictionary = {}
var motions: Dictionary = {}
var phase := "10:00"
var phase_elapsed := 0.0
var _claims: Dictionary = {}
var _owners: Dictionary = {}
var _active_h: Dictionary = {}
var _next_token := 1


func load_data() -> bool:
	if not slots.is_empty():
		return true
	var source: Variant = JSON.parse_string(FileAccess.get_file_as_string(SLOT_PATH))
	var motion_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MOTION_PATH))
	if not source is Dictionary or not source.get("slots") is Array or not motion_data is Dictionary:
		return false
	routing = source.get("routing_07b", {})
	for row: Dictionary in source.slots:
		var id := String(row.slot_id)
		if slots.has(id):
			slots.clear()
			return false
		for key in ["seat_pos", "approach_pos", "exit_pos", "sight_pos"]:
			if not row.has(key):
				continue
			var xyz: Array = row[key]
			row[key] = Vector3(xyz[0], xyz[1], xyz[2])
		var steps := PackedVector3Array([row.approach_pos])
		for xyz: Array in row.get("entry_points", []):
			steps.append(Vector3(xyz[0], xyz[1], xyz[2]))
		if steps.size() > 1:
			steps.append(Vector3(row.seat_pos.x, row.support_floor_y, row.seat_pos.z))
			var distances := PackedFloat32Array([0.0])
			for step in range(1, steps.size()):
				distances.append(distances[-1] + steps[step - 1].distance_to(steps[step]))
			row.pose_steps = steps
			row.pose_distances = distances
		slots[id] = row
	motions = motion_data
	return not slots.is_empty()


func set_phase(clock: String) -> void:
	phase = clock
	phase_elapsed = 0.0


func step(delta: float) -> void:
	phase_elapsed += delta
	for id: String in _claims.keys():
		var claim: Dictionary = _claims[id]
		if claim.status == Status.RESERVED:
			claim.ttl -= delta
			if claim.ttl <= 0.0:
				_evict(id)


func available(id: String, owner: int) -> bool:
	var row: Dictionary = slots.get(id, {})
	if row.is_empty() or phase not in row.allowed_phases or _claims.has(id):
		return false
	if owner != PLAYER_ID and id == PLAYER_LUNCH_SEAT and phase == "12:00" and phase_elapsed < 8.0:
		return false
	for anchor: String in row.mutex_h_anchor_ids:
		if _active_h.has(anchor):
			return false
	return true


func reserve(id: String, owner: int, ttl := 40.0) -> int:
	if owner == 0 or _owners.has(owner) or ttl <= 0.0 or not available(id, owner):
		return 0
	var token := _next_token
	_next_token += 1
	_claims[id] = {"owner": owner, "token": token, "status": Status.RESERVED, "ttl": ttl}
	_owners[owner] = id
	return token


func claim_slot(owner: int) -> String:
	return _owners.get(owner, "")


func get_status(id: String) -> int:
	return _claims.get(id, {}).get("status", Status.FREE)


func has_claim(owner: int, token: int) -> bool:
	return token > 0 and int(_claims.get(claim_slot(owner), {}).get("token", 0)) == token


func occupy(owner: int, token: int) -> bool:
	if not has_claim(owner, token) or get_status(claim_slot(owner)) != Status.RESERVED:
		return false
	_claims[claim_slot(owner)].status = Status.OCCUPIED
	return true


func begin_exit(owner: int, token: int) -> bool:
	if not has_claim(owner, token):
		return false
	_claims[claim_slot(owner)].status = Status.EXITING
	return true


func release(owner: int, token: int) -> bool:
	if not has_claim(owner, token):
		return false
	_claims.erase(claim_slot(owner))
	_owners.erase(owner)
	return true


func begin_h(anchor_id: String) -> void:
	_active_h[anchor_id] = true
	for id: String in _claims.keys():
		if anchor_id in slots[id].mutex_h_anchor_ids:
			_evict(id)


func end_h(anchor_id: String) -> void:
	_active_h.erase(anchor_id)


func vacate_owner(owner: int) -> void:
	_evict(claim_slot(owner))


func clear_claims() -> void:
	for id: String in _claims.keys():
		_evict(id)


func _evict(id: String) -> void:
	var claim: Dictionary = _claims.get(id, {})
	if claim.is_empty():
		return
	release(claim.owner, claim.token)
	vacate_requested.emit(claim.owner, claim.token)


func motion_for(id: String) -> String:
	return motions.clips[id].path


static func access_route(row: Dictionary, from: Vector3) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if from.y < row.approach_pos.y - 0.16:
		var nearest := INF
		for route: Array in row.get("access_routes", []):
			var first := Vector3(route[0][0], route[0][1], route[0][2])
			var distance := first.distance_squared_to(from)
			if distance < nearest:
				nearest = distance
				result.clear()
				for xyz: Array in route:
					result.append(Vector3(xyz[0], xyz[1], xyz[2]))
	result.append(row.approach_pos)
	return result


static func pose_position(row: Dictionary, dry_point: Vector3, amount: float) -> Vector3:
	var end := Vector3(row.seat_pos.x, row.get("support_floor_y", row.approach_pos.y), row.seat_pos.z)
	if row.activity_type == "lie":
		end.y = row.seat_pos.y
	if not row.has("pose_steps"):
		return dry_point.lerp(end, amount)
	var distances: PackedFloat32Array = row.pose_distances
	var steps: PackedVector3Array = row.pose_steps
	var travelled := distances[-1] * amount
	for i in range(1, distances.size()):
		if distances[i] >= travelled:
			var fraction := inverse_lerp(distances[i - 1], distances[i], travelled)
			return steps[i - 1].lerp(steps[i], fraction)
	return end


static func pose_duration(row: Dictionary, default_seconds: float) -> float:
	if row.has("pose_distances"):
		return row.pose_distances[-1] / 1.65 + 0.62
	return default_seconds


static func pose_amount(row: Dictionary, elapsed: float, seconds: float) -> float:
	if row.has("pose_steps"):
		return clampf(elapsed / seconds, 0.0, 1.0)
	return smoothstep(0.0, seconds, elapsed)
