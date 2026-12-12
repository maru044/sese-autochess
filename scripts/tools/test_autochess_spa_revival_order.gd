extends "res://scripts/tools/test_autochess_checkpoint8.gd"
## Regression: the immersion timer releases one visible survivor, not a queued record.
## Run: godot --headless --path . --script res://scripts/tools/test_autochess_spa_revival_order.gd
const START := Vector3(65.5, 3.455, 62.0)
var aid := 0
var char_id := ""
var probe_checks := 0

func _run() -> void:
	root.add_child(_fixture)
	if not _setup():
		quit(1)
		return
	await process_frame
	aid = int(_shop.bench[0].instance_id)
	char_id = String(_shop.bench[0].char_id)
	# Leave the casualties dry until explicitly delivered; the pickup route is separately
	# tested by checkpoint 08/13. Keep the shipped controller and furniture coordinator.
	for row: Dictionary in _shop.bench:
		if int(row.instance_id) != aid:
			_home.set_h_performance_borrowed(int(row.instance_id), true)
	_test_staggered()
	_test_no_seat()
	_test_cap()
	_test_drained_and_pending()
	_fixture.queue_free()
	await process_frame
	await process_frame
	print("SPA individual revival: %d checks, %d failures" % [probe_checks, _fail])
	quit(int(_fail > 0))

func _expect(ok: bool, msg: String) -> void:
	probe_checks += 1
	_check(ok, msg)

func _begin_case(ids: Array, ally: bool) -> void:
	var enemies: Array[Dictionary] = []
	for id: int in ids:
		enemies.append(_row(id, "noelle", START + Vector3(float(enemies.size()) * 0.4, 0, 1)))
	_recovery.set_roster({"fallen_allies": [_row(aid, char_id, START)] if ally else [],
		"fallen_enemies": enemies, "surviving_allies": [], "surviving_enemies": []})
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)

func _step(n: int) -> void:
	for i in n:
		_recovery.step_logic(STEP)

func _immerse(id: int) -> void:
	_recovery.bodies[id].model.move_hips_to(RECOVERY.POOL_RECOVERY)

func _mode_count(id: int) -> int:
	var n := int(_recovery.haulers.has(id))
	for guest: Dictionary in _home.get_enemy_visitors():
		n += int(int(guest.enemy_id) == id)
	return n

func _seat_claim(id: int) -> String:
	return _slots.claim_slot(RECOVERY.ENEMY_SLOT_OWNER_OFFSET + id)

func _active_anchor(id: int) -> Node3D:
	var h: RECOVERY.Hauler = _recovery.haulers.get(id)
	return h.anchor if h != null else null

func _finish_case(ids: Array) -> void:
	_phase.set_phase(PHASE.Phase.MORNING_SHOP)
	for id: int in ids:
		_expect(_mode_count(id) == 0 and _seat_claim(id).is_empty(), "dawn removes enemy and its claim: %d" % id)
	_expect(_recovery.bodies.is_empty() and not _home.is_spa_recovery_borrowed(aid), "dawn clears bodies and restores ally")

func _test_staggered() -> void:
	_begin_case([-11,-12,-13], true)
	_immerse(-11)
	_immerse(-12)
	_step(11)
	_expect(_recovery.bodies.has(-11) and _mode_count(-11)==0, "0.55s does not revive")
	_step(1)
	var anchor := _active_anchor(-11)
	var other := _active_anchor(-12)
	_expect(not _recovery.bodies.has(-11) and _mode_count(-11)==1 and anchor!=null and anchor.is_visible_in_tree(),
		"enemy is represented by a visible live actor at 0.60s, even with a dry ally")
	_expect(_seat_claim(-11).is_empty() and _seat_claim(-12).is_empty(), "revival does not steal allied seating priority")
	if anchor!=null and other!=null:
		var p:=anchor.global_position
		_expect(not _recovery._inside_water(p) and p.distance_to(RECOVERY.POOL_ENTRY)>0.65, "wait off the water entry")
		_expect(p.distance_to(other.global_position)>0.35, "simultaneous arrivals wait in separate positions")
	else:
		_expect(false,"both waiting actors exist")
	_step(8)
	_immerse(aid)
	_step(12)
	_expect(_home.get_daily_slot(aid).begins_with("spa_") and not _recovery.bodies.has(aid) and _recovery.bodies.has(-13),
		"ally recovers and gets its priority slot before the last enemy arrives")
	_step(2)
	var early_claims := int(not _seat_claim(-11).is_empty()) + int(not _seat_claim(-12).is_empty())
	_expect(early_claims==1, "first enemy starts toward a free seat immediately; the second does not crowd the entrance")
	_step(26) # Give the second guest time to start its staggered approach.
	_expect(_mode_count(-11)==1 and _mode_count(-12)==1, "seating or handoff never duplicates waiting actors")
	_expect(not _seat_claim(-11).is_empty() and not _seat_claim(-12).is_empty(), "available enemy seats are assigned after priority clears")
	_finish_case([-11,-12,-13])

func _test_no_seat() -> void:
	_begin_case([-31], false)
	var occupied: Dictionary[int,int] = {}
	var owner := 10000
	for seat:String in _recovery._seat_ids:
		var token:=_slots.reserve(seat,owner)
		if token>0:
			_slots.occupy(owner,token)
			occupied[owner]=token
			owner+=1
	_expect(not occupied.is_empty() and _recovery._enemy_seat(-31).is_empty(), "all usable pool seats occupied by other owners")
	_immerse(-31)
	_step(12)
	_expect(not _recovery.bodies.has(-31) and _mode_count(-31)==1 and _seat_claim(-31).is_empty(), "no free seat never blocks becoming visibly alive")
	var continuous:=true
	var on_deck:=true
	for i in 300:
		_step(1)
		continuous=continuous and _mode_count(-31)==1 and _seat_claim(-31).is_empty()
		var live_anchor:=_active_anchor(-31)
		if live_anchor!=null:
			var here:=live_anchor.global_position
			on_deck=on_deck and absf(here.y-0.5)<0.15 and Rect2(59.0,73.25,8.0,5.0).has_point(Vector2(here.x,here.z))
	_expect(on_deck,"overflow takes the short B1 deck path, not an upstairs detour through the floor")
	_expect(continuous,"full pool does not absorb or duplicate revived guests during the overflow handoff")
	_expect(not _recovery.haulers.has(-31) and _home.get_resident_position(HOME.enemy_visitor_id(-31)).is_finite(),
		"overflow guest actually leaves the deck and hands off to the daily resident system")
	for k:int in occupied:
		_expect(_slots.has_claim(k,occupied[k]),"overflow did not displace owner %d"%k)
		_slots.release(k,occupied[k])
	_finish_case([-31])

func _test_cap() -> void:
	var ids := [-41,-42,-43,-44,-45,-46]
	_begin_case(ids,false)
	for id:int in ids:
		_immerse(id)
	_step(12)
	var peak := 0
	var continuous := true
	for i in 300:
		var n:=0
		for id:int in ids:
			continuous = continuous and _mode_count(id)==1 and not _recovery.bodies.has(id)
			n += int(not _seat_claim(id).is_empty())
		peak = maxi(peak,n)
		_step(1)
	_expect(continuous, "all six arrivals stay live without gaps or duplicates, including the two above the seating cap")
	_expect(peak == RECOVERY.ENEMY_SEAT_LIMIT, "at most four enemy seats; free seats were actually used")
	_finish_case(ids)

func _test_drained_and_pending() -> void:
	_begin_case([], true)
	var claims := {}
	for seat: String in _recovery._seat_ids:
		var owner := 11000 + claims.size()
		var token := _slots.reserve(seat, owner)
		if token > 0:
			_slots.occupy(owner, token)
			claims[owner] = token
	_immerse(aid)
	_step(12)
	_expect(_recovery.bodies.is_empty() and _recovery.haulers.is_empty()
		and aid in _recovery._pending_allies, "last body can be gone while an ally still needs a seat")
	var first: int = claims.keys()[0]
	_slots.release(first, claims[first]) # Ordinary release does not signal a vacancy.
	claims.erase(first)
	_step(1)
	var seat := _home.get_daily_slot(aid)
	_expect(not seat.is_empty() and _recovery._pending_allies.is_empty()
		and not _home.spa_recovery_has_priority, "an ordinary vacancy finishes the pending allied handoff")
	_recovery._pose_clock = 0.009
	_recovery._hover = {"id": aid}
	for i in 600:
		_recovery.step_logic(1.0 / 60.0)
	_expect(_recovery._pose_clock == 0.009 and _recovery._hover.is_empty()
		and _recovery._running and _recovery.is_physics_processing(), "600 drained ticks do no pose work or aim and keep scheduling")
	_expect(_home.get_daily_slot(aid) == seat and _slots.get_status(seat) == SLOTS.Status.OCCUPIED
		and aid in _recovery._resident_ids, "quiescence does not reset the allied bather or its phase ledger")
	for owner: int in claims:
		_slots.release(owner, claims[owner])
	var later := _row(-61, "noelle", START)
	_recovery._pending_enemies.append(later) # Same inbox used for a failed ragdoll setup.
	_step(1)
	_expect(_mode_count(-61) == 1 and _recovery._pending_enemies.is_empty(), "queued fallback wakes without rebuilding the coordinator")
	_step(2000)
	_expect(_mode_count(-61) == 1 and _recovery.haulers.is_empty()
		and _seat_claim(-61).is_empty(), "guest completes bath, vacates and hands off exactly once")
	_finish_case([-61])
