class_name AutochessDailySlotCoordinator
extends RefCounted

signal vacate_requested(owner_id: int, token: int)

const TRANSITION := preload("res://scripts/autochess/autochess_daily_transition.gd")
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
			row.pose_steps = steps
		slots[id] = row
	motions = motion_data
	return not slots.is_empty()


func set_phase(clock: String) -> void:
	phase = clock
	phase_elapsed = 0.0


func step(delta: float, paused_owner := 0, paused_owners: Dictionary = {}) -> void:
	phase_elapsed += delta
	for id: String in _claims.keys():
		var claim: Dictionary = _claims[id]
		if claim.status == Status.RESERVED and int(claim.owner) != paused_owner and not paused_owners.has(claim.owner):
			claim.ttl -= delta
			if claim.ttl <= 0.0:
				_evict(id)


func available(id: String, owner: int) -> bool:
	var row: Dictionary = slots.get(id, {})
	if row.is_empty() or phase not in row.allowed_phases or _claims.has(id):
		return false
	if owner == PLAYER_ID and row.get("npc_only", false):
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


func transfer_claim(previous: int, owner: int, token: int) -> bool:
	if owner == 0 or _owners.has(owner) or not has_claim(previous, token):
		return false
	var id := claim_slot(previous)
	_claims[id].owner = owner
	_owners.erase(previous)
	_owners[owner] = id
	return true


func h_furniture_occupied(anchor_id: String) -> bool:
	for id: String in _claims:
		if anchor_id in slots[id].mutex_h_anchor_ids:
			return true
	return false


func signal_furniture_available(center: Vector3, mutexes: Array, seated_slot_id := "") -> bool:
	for anchor: String in mutexes:
		if _active_h.has(anchor):
			return false
	var min_sep := 0.50 if not seated_slot_id.is_empty() else 0.85
	for id: String in _claims:
		if int(_claims[id].owner) == PLAYER_ID:
			continue
		var seat: Vector3 = slots[id].seat_pos
		if absf(seat.y - center.y) < 0.85 and (seat - center).slide(Vector3.UP).length() < min_sep:
			return false
	return true


func begin_h(anchor_id: String, evict := true) -> void:
	_active_h[anchor_id] = true
	if not evict:
		return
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
