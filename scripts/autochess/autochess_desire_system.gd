class_name AutochessDesireSystem
extends RefCounted
## Simulation and reservations. The villa supplies presence, proximity and arrival events.

signal endurance_passed(actor_id: String)
signal pair_walk_timed_out(actor_id: String, partner_id: String)

var aroma_active := false:
	set(enabled):
		if enabled != aroma_active:
			for actor: ActorState in actors.values():
				actor.check_cooldown *= 0.6 if enabled else 1.0 / 0.6
		aroma_active = enabled

enum State { IDLE, ENDURE_PAUSE, APPROACH_PLAYER, SOLO_MASTURBATE, PAIR_WALK_TO_ANCHOR, PAIRED_H, SAGE }

const AURA_RADIUS := 6.0
const PAIR_RADIUS := 8.0
const INVITE_RADIUS := 4.5
const INVITE_PATIENCE := 10.0
const WALK_PATIENCE := 25.0
const ENDURE_TIME := 1.8
const CHECK_THRESHOLD := 60.0
const ATTRACTION_THRESHOLD := 52.0


class ActorState:
	var actor_id := ""
	var faction := ""
	var desire := 0.0:
		set(value): desire = clampf(value, 0.0, 100.0)
	var base_rate := 0.0
	var state := State.IDLE
	var state_timer := 0.0
	var check_cooldown := 0.0
	var sage_timer := 0.0
	var partner_id := ""
	var anchor_id := ""
	var pending_attracted_by := ""
	var invitation_reached := false
	var remote_reaction := false


var actors: Dictionary[String, ActorState] = {}
var reservations: Dictionary[String, String] = {}
var rng := RandomNumberGenerator.new()
var _attraction_time := 0.0
var _rotation := 0


func _init(seed := -1) -> void:
	if seed < 0:
		rng.randomize()
	else:
		rng.seed = seed


func register_actor(actor_id: String, faction: String) -> ActorState:
	if not actors.has(actor_id):
		var actor := ActorState.new()
		actor.actor_id = actor_id
		actor.faction = faction
		actor.base_rate = rng.randf_range(0.42, 0.62)
		actor.check_cooldown = _check_delay()
		actors[actor_id] = actor
	return actors[actor_id]


func remove_actor(actor_id: String) -> void:
	interrupt(actor_id)
	actors.erase(actor_id)


func apply_tactile_boost(actor_id: String, delta: float, rate: float = 6.0) -> void:
	var actor: ActorState = actors.get(actor_id)
	if actor != null and actor.state != State.SAGE and is_finite(delta) and is_finite(rate):
		actor.desire += maxf(0.0, delta) * maxf(0.0, rate)


static func group_cap(eligible_count: int) -> int:
	if eligible_count <= 8:
		return 2
	return 3 if eligible_count <= 14 else 4


static func crowd_scale(eligible_count: int, active_groups: int) -> float:
	var cap := group_cap(eligible_count)
	if active_groups >= cap:
		return 0.0
	return 0.65 if cap >= 3 and active_groups == cap - 1 else 1.0


static func failure_probability(desire: float, scale := 1.0) -> float:
	return scale / (1.0 + exp(-(desire - 81.0) / 10.5))


func group_count(manual_groups := 0) -> int:
	var count := manual_groups
	for actor: ActorState in actors.values():
		if actor.state == State.SOLO_MASTURBATE:
			count += 1
		elif actor.state in [State.PAIR_WALK_TO_ANCHOR, State.PAIRED_H] and is_pair_leader(actor):
			count += 1
	return count


static func is_pair_leader(actor: ActorState) -> bool:
	return not actor.partner_id.is_empty() and actor.actor_id < actor.partner_id


func step(delta: float, positions: Dictionary, eligible: Dictionary, anchors: Dictionary,
		master: Dictionary = {}, manual_groups := 0, battle_active := false) -> void:
	if battle_active or positions.is_empty() or delta <= 0.0 or not is_finite(delta):
		return
	var attraction_tick := _attraction_time <= delta
	_attraction_time = fposmod(_attraction_time - delta, 2.0) if attraction_tick else _attraction_time - delta
	if is_zero_approx(_attraction_time):
		_attraction_time = 2.0
	var nearby_solos := {}
	for id: String in positions:
		if actors.has(id) and actors[id].state == State.SOLO_MASTURBATE:
			nearby_solos[id] = positions[id]
	var ids := positions.keys()
	var before := {}
	for id: String in ids:
		if actors.has(id):
			before[id] = actors[id].state
	for id: String in ids:
		var actor: ActorState = actors.get(id)
		if actor != null and actor.state == before[id]:
			_advance_clock(actor, delta, _nearest_solo(id, positions[id], nearby_solos))
	# Rotate the first decision so crowded checks do not always favor the same resident.
	_rotation = (_rotation + 1) % ids.size()
	for i in ids.size():
		var id: String = ids[(_rotation + i) % ids.size()]
		var actor: ActorState = actors.get(id)
		if actor == null or not eligible.has(id):
			continue
		if actor.state == State.APPROACH_PLAYER:
			var player_point: Vector3 = master.get("position", Vector3.INF)
			if actor.state_timer <= 0.0 or player_point.distance_squared_to(positions[id]) > AURA_RADIUS * AURA_RADIUS:
				_start_without_player(actor, positions, eligible, anchors, manual_groups)
		elif actor.state == State.IDLE:
			var solo_id := actor.pending_attracted_by
			if attraction_tick and actor.desire >= ATTRACTION_THRESHOLD and not solo_id.is_empty() and eligible.has(solo_id):
				var solo: ActorState = actors.get(solo_id)
				if solo != null and solo.state == State.SOLO_MASTURBATE and _try_pair(actor, solo, positions, anchors):
					continue
			if actor.desire >= CHECK_THRESHOLD and actor.check_cooldown <= 0.0:
				_endurance_check(actor, positions, eligible, anchors, master, manual_groups)


func _advance_clock(actor: ActorState, delta: float, solo_id: String) -> void:
	match actor.state:
		State.IDLE, State.ENDURE_PAUSE:
			var speed := 1.8 if aroma_active else 1.0
			actor.desire += speed * (actor.base_rate + (0.55 if not solo_id.is_empty() else 0.0)) * delta
			if rng.randf() < 1.0 - pow(0.90, delta):
				actor.desire += speed * rng.randf_range(1.5, 4.5)
			actor.pending_attracted_by = solo_id if actor.state == State.IDLE else ""
			if actor.state == State.IDLE:
				actor.check_cooldown = maxf(0.0, actor.check_cooldown - delta)
			else:
				actor.state_timer -= delta
				if actor.state_timer <= 0.0:
					_idle(actor)
		State.SAGE:
			actor.desire = minf(30.0, actor.desire + 0.20 * actor.base_rate * delta)
			actor.sage_timer = maxf(0.0, actor.sage_timer - delta)
			if actor.sage_timer <= 0.0:
				_idle(actor)
		State.SOLO_MASTURBATE:
			actor.state_timer -= delta
			if actor.state_timer <= 0.0:
				_sage(actor)
		State.PAIR_WALK_TO_ANCHOR, State.PAIRED_H:
			if is_pair_leader(actor):
				actor.state_timer -= delta
				var partner: ActorState = actors.get(actor.partner_id)
				if partner != null:
					partner.state_timer = actor.state_timer
				if actor.state_timer <= 0.0:
					if actor.state == State.PAIRED_H:
						_finish_pair(actor)
					else:
						var timed_partner := actor.partner_id
						interrupt(actor.actor_id)
						pair_walk_timed_out.emit(actor.actor_id, timed_partner)
		State.APPROACH_PLAYER:
			actor.state_timer -= delta


func _nearest_solo(id: String, point: Vector3, solos: Dictionary) -> String:
	var nearest := ""
	var best := AURA_RADIUS * AURA_RADIUS
	for other: String in solos:
		if other == id:
			continue
		var distance := point.distance_squared_to(solos[other])
		if distance <= best:
			best = distance
			nearest = other
	return nearest


func _endurance_check(actor: ActorState, positions: Dictionary, eligible: Dictionary,
		anchors: Dictionary, master: Dictionary, manual_groups: int) -> void:
	var fail := failure_probability(actor.desire, crowd_scale(eligible.size(), group_count(manual_groups)))
	if rng.randf() >= fail:
		_enter(actor, State.ENDURE_PAUSE, ENDURE_TIME)
		endurance_passed.emit(actor.actor_id)
		return
	var player_point: Vector3 = master.get("position", Vector3.INF)
	if master.get("available", false) and player_point.distance_squared_to(positions[actor.actor_id]) <= INVITE_RADIUS * INVITE_RADIUS and rng.randf() < 0.25:
		_enter(actor, State.APPROACH_PLAYER, INVITE_PATIENCE)
		return
	_start_without_player(actor, positions, eligible, anchors, manual_groups)


func _start_without_player(actor: ActorState, positions: Dictionary, eligible: Dictionary, anchors: Dictionary, manual_groups: int) -> void:
	var point: Vector3 = positions[actor.actor_id]
	if group_count(manual_groups) >= group_cap(eligible.size()):
		_idle(actor)
		return
	var nearest: ActorState
	var best := PAIR_RADIUS * PAIR_RADIUS
	for id: String in eligible:
		var candidate: ActorState = actors.get(id)
		if candidate == null or candidate == actor or candidate.state != State.IDLE or candidate.desire < ATTRACTION_THRESHOLD:
			continue
		var distance := point.distance_squared_to(positions[id])
		if distance <= best:
			best = distance
			nearest = candidate
	if nearest != null and _try_pair(actor, nearest, positions, anchors):
		return
	_enter(actor, State.SOLO_MASTURBATE, rng.randf_range(28.0, 42.0))


func _try_pair(actor: ActorState, partner: ActorState, positions: Dictionary, anchors: Dictionary) -> bool:
	var first: Vector3 = positions[actor.actor_id]
	var second: Vector3 = positions[partner.actor_id]
	var chosen := ""
	var best := INF
	for id: String in anchors:
		if reservations.has(id):
			continue
		var point: Vector3 = anchors[id]
		var distance := first.distance_to(point) + second.distance_to(point)
		if absf(first.y - point.y) > 1.8:
			distance += 18.0
		if absf(second.y - point.y) > 1.8:
			distance += 18.0
		if distance < best:
			best = distance
			chosen = id
	if chosen.is_empty():
		return false
	reservations[chosen] = actor.actor_id
	_enter(actor, State.PAIR_WALK_TO_ANCHOR, WALK_PATIENCE)
	_enter(partner, State.PAIR_WALK_TO_ANCHOR, WALK_PATIENCE)
	actor.anchor_id = chosen
	partner.anchor_id = chosen
	actor.partner_id = partner.actor_id
	partner.partner_id = actor.actor_id
	return true


func mark_player_reached(actor_id: String) -> void:
	var actor: ActorState = actors.get(actor_id)
	if actor != null and actor.state == State.APPROACH_PLAYER and not actor.invitation_reached:
		actor.invitation_reached = true
		actor.state_timer = INVITE_PATIENCE


func start_paired(actor_id: String) -> bool:
	var actor: ActorState = actors.get(actor_id)
	if actor == null or actor.state != State.PAIR_WALK_TO_ANCHOR:
		return false
	var partner: ActorState = actors.get(actor.partner_id)
	if partner == null or partner.partner_id != actor_id or partner.state != State.PAIR_WALK_TO_ANCHOR:
		return false
	var duration := rng.randf_range(48.0, 68.0)
	_enter(actor, State.PAIRED_H, duration)
	_enter(partner, State.PAIRED_H, duration)
	return true


func interrupt(actor_id: String) -> void:
	var actor: ActorState = actors.get(actor_id)
	if actor == null or actor.state in [State.IDLE, State.SAGE]:
		return
	var partner := _release_pair(actor)
	_idle(actor)
	if partner != null:
		_idle(partner)


func _finish_pair(actor: ActorState) -> void:
	var partner := _release_pair(actor)
	_sage(actor)
	if partner != null:
		_sage(partner)


func _release_pair(actor: ActorState) -> ActorState:
	var partner: ActorState = actors.get(actor.partner_id)
	reservations.erase(actor.anchor_id)
	actor.anchor_id = ""
	actor.partner_id = ""
	if partner != null:
		partner.anchor_id = ""
		partner.partner_id = ""
	return partner


func remote_pulse(id: String) -> bool:
	var actor: ActorState = actors.get(id)
	if actor == null or actor.state != State.IDLE:
		return false
	actor.desire = minf(100.0, actor.desire + rng.randf_range(6.0, 10.0))
	_enter(actor, State.ENDURE_PAUSE, ENDURE_TIME)
	actor.remote_reaction = true
	endurance_passed.emit(id)
	return true


func _check_delay() -> float:
	return (7.2 if aroma_active else 12.0) * rng.randf_range(0.85, 1.15)


func _idle(actor: ActorState) -> void:
	_enter(actor, State.IDLE, 0.0)
	actor.check_cooldown = _check_delay()


func _sage(actor: ActorState) -> void:
	_enter(actor, State.SAGE, 0.0)
	actor.desire = 0.0
	actor.sage_timer = rng.randf_range(70.0, 110.0)


func _enter(actor: ActorState, state: State, seconds: float) -> void:
	actor.state = state
	actor.remote_reaction = false
	actor.state_timer = seconds
	actor.pending_attracted_by = ""
	actor.invitation_reached = false


func get_actor_snapshot(actor_id: String) -> Dictionary:
	var actor: ActorState = actors.get(actor_id)
	if actor == null:
		return {
			"desire": 0.0,
			"state": State.IDLE,
			"is_sage": false,
			"sage_timer": 0.0,
			"partner_id": "",
			"anchor_id": "",
		}
	return {
		"desire": actor.desire,
		"state": actor.state,
		"is_sage": actor.state == State.SAGE,
		"sage_timer": actor.sage_timer,
		"partner_id": actor.partner_id,
		"anchor_id": actor.anchor_id,
	}


func add_desire(actor_id: String, delta_amount: float, cap := 96.0) -> float:
	var actor: ActorState = actors.get(actor_id)
	if actor == null:
		return 0.0
	if actor.state == State.SAGE:
		actor.sage_timer = 0.0
		_idle(actor)
	var upper := maxf(actor.desire, cap) if delta_amount > 0.0 else 96.0
	actor.desire = clampf(actor.desire + delta_amount, 0.0, upper)
	return actor.desire


func clear_sage(actor_id: String) -> bool:
	var actor: ActorState = actors.get(actor_id)
	if actor == null or actor.state != State.SAGE:
		return false
	actor.sage_timer = 0.0
	_idle(actor)
	return true


func force_solo_masturbate(actor_id: String, duration := 26.0) -> bool:
	var actor: ActorState = actors.get(actor_id)
	if actor == null:
		return false
	if actor.state in [State.PAIR_WALK_TO_ANCHOR, State.PAIRED_H]:
		interrupt(actor_id)
	if actor.state == State.SAGE:
		actor.sage_timer = 0.0
	actor.desire = maxf(actor.desire, 72.0)
	_enter(actor, State.SOLO_MASTURBATE, duration)
	return true
