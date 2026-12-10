extends SceneTree

const DIRECTOR := preload("res://scripts/autochess/autochess_bubble_director.gd")
const VILLA := preload("res://scripts/island/island_speech_bubble_controller.gd")
const HOME := VILLA.HOME
const SHOP := VILLA.SHOP
const PHASE := VILLA.PHASE
const H := VILLA.PERFORMANCES
const AUTO := VILLA.AUTONOMOUS
const TACTILE := VILLA.TACTILE
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const RUN := preload("res://scripts/autochess/autochess_run_state.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const FLOOR := "l1_lounge_floor"
const PAIR := "mmd_86e40adc8f14_all"

var _pass := 0
var _fail := 0
var _world: Node3D
var _home: HOME
var _phase := PHASE.new()
var _slots := SLOTS.new()
var _shop := SHOP.new()
var _auto: AUTO
var _h: H
var _tactile: TACTILE
var _speech: VILLA
var _recovery: VILLA.RECOVERY
var _camera: Camera3D
var _player: TACTILE.PLAYER
var _ui_open := false
var _ids: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_catalog()
	_test_cooldowns()
	_test_bystanders()
	_test_pairs()
	if await _make_villa():
		_test_projection_and_gates()
		await _test_live_stage()
		_test_autonomous_and_bystander()
		await _test_live_tactile()
		_test_seats()
	_world.queue_free()
	await process_frame
	await process_frame
	_check(_orphans() == 0, "villa stage, overlays and reactions leave zero orphan nodes")
	print("Autochess checkpoint 17A: %d/%d PASS" % [_pass, _pass + _fail])
	quit(int(_fail > 0))


func _test_catalog() -> void:
	var d := _director()
	var raw := FileAccess.get_file_as_string(DIRECTOR.DATA_PATH)
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/autochess/units_48.json"))
	var ids := []
	for unit: Dictionary in roster.units:
		ids.append(String(unit.char_id))
	_check(ids.size() == 48 and ids.all(func(id):
		return (d.data.personality_map.has(id) and d.data.character_overrides.has(id)
			and d.data.personalities.has(d.data.personality_map[id]))), "all 48 catalogue units have both persona and override rows")
	_check(not raw.contains(String.chr(46).repeat(3)) and not raw.contains(String.chr(0x2026)), "dialogue data has zero literal ellipses")
	var lines := "{sigh} {excuse} {pace} {reaction} {target} {partner} {master}"
	var example := ""
	for i in 30:
		example = d.expand_template(lines, {"zone_id": "l1_dining", "target": "刻晴", "partner": "甘雨"})
		if example.contains("餐厅"):
			break
	_check(example.contains("餐厅") and example.contains("主人") and example.contains("刻晴") and example.contains("甘雨")
		and not example.contains("{") and not example.contains("}"), "wildcards expand nested location and all named placeholders")
	var total := 6000
	var override := d.data.character_overrides.keqing.endure_pause as Array
	var hits := 0
	for i in total:
		var template := d.select_template("unseen", "keqing", "endure_pause")
		hits += int(template in override)
	_check(absf(float(hits) / total - 0.45) < 0.02, "fresh template draws follow 45 percent override weighting")
	var remembered := []
	var speaker := _person("history")
	for i in 5:
		d.step(25.0)
		var shown := _request(d, "endure_pause", speaker)
		if not shown.is_empty():
			remembered.append(shown.raw_text)
	var ring: Array = d.recent_templates.get("history", [])
	var avoid_repeat := remembered.size() == 5
	for i in range(1, remembered.size()):
		avoid_repeat = avoid_repeat and remembered[i] != remembered[i - 1]
	_check(avoid_repeat and ring.size() == 4 and ring == remembered.slice(-4), "last four shown raw templates are retained without immediate repeats")
	_check(not d.select_template("unknown", "absent", "daily_flavor").is_empty(), "an unmapped speaker uses composed dialogue")


func _test_cooldowns() -> void:
	var d := _director()
	var a := _person("a")
	var b := _person("b")
	var c := _person("c")
	var first := _request(d, "endure_pause", a)
	_check(not first.is_empty() and first.theme == "calm" and d.next_independent_at >= 3.5 and d.next_independent_at <= 5.0,
		"independent bubbles establish the exact global gap range")
	_check(d.actor_cooldowns.a >= 14.0 and d.actor_cooldowns.a <= 20.0 and _request(d, "daily_flavor", b).is_empty(),
		"global gap throttles another actor and the first gets the specified personal cooldown")
	var climax := _request(d, "tactile_climax", a)
	_check(not climax.is_empty() and d.active_bubbles.size() == 2 and _request(d, "tactile_climax", c).is_empty()
		and _request(d, "daily_flavor", c).is_empty() and d.pending_replies.is_empty(),
		"climax bypasses both cooldowns and the two-slot cap drops further work")
	d.step(5.1)
	_check(d.active_bubbles.is_empty() and _request(d, "endure_pause", a).is_empty()
		and not _request(d, "daily_flavor", b).is_empty(), "only a different actor can speak when the global gap has cleared")
	d.step(21.0)
	_check(not _request(d, "daily_flavor", a).is_empty(), "a personal cooldown expires in elapsed time")


func _test_bystanders() -> void:
	var d := _director()
	var watcher := _person("watcher")
	d.rng.seed = _seed_for(false, DIRECTOR.BYSTANDER_CHANCE)
	var rejected := d.request_bystander(watcher, "same", 92.0, {})
	var state := d.rng.state
	_check(rejected.is_empty() and d.seen_bystanders.same.has("watcher")
		and d.request_bystander(watcher, "same", 92.0, {}).is_empty() and d.rng.state == state,
		"a failed bystander roll is remembered without consuming another roll")
	for test in [[34.99, "bystander_low", "calm"], [35.0, "bystander_mid", "flirt"], [59.99, "bystander_mid", "flirt"], [60.0, "bystander_high", "flirt"]]:
		d.step(21.0)
		d.rng.seed = _seed_for(true, DIRECTOR.BYSTANDER_CHANCE)
		var result := d.request_bystander(watcher, "tier_%f" % float(test[0]), float(test[0]),
			{"target": "甘雨", "zone_id": "b1_spa"})
		_check(result.get("tier") == test[1] and result.get("theme") == test[2], "desire routes to %s at %.2f" % [test[1], test[0]])


func _test_pairs() -> void:
	var d := _director()
	var a := _person("a", "keqing", "ally", "刻晴")
	var b := _person("b", "ganyu", "enemy", "甘雨")
	d.actor_cooldowns.b = 100.0
	var opener := _cross_pair(d, "scene", a, b)
	if not _check(not opener.is_empty() and d.pending_replies.size() == 1 and d.active_bubbles.size() == 1
			and d.data.paired_cross_faction.any(func(row): return row.a == opener.raw_text), "cross-faction opener uses the dedicated dialogue pool"):
		return
	var reply := d.pending_replies[0]
	var delay := float(reply.delay)
	_check(delay >= 2.6 and delay <= 3.4 and reply.event_uid == "scene" and reply.actor_id == "b"
		and _request(d, "tactile_climax", _person("c")).is_empty(), "the active opener reserves the other slot for its bound reply")
	d.step(delay - 0.015)
	_check(d.active_bubbles.size() == 1 and d.pending_replies.size() == 1, "B cannot speak before the scheduled delay")
	d.step(0.016)
	_check(d.pending_replies.is_empty() and d.active_bubbles.size() == 2 and d.active_bubbles[1].actor_id == "b"
		and d.active_bubbles[1].raw_text == reply.raw_text, "B replies through both cooldowns within the strict two-slot cap")
	d = _director()
	_cross_pair(d, "cut", a, b)
	d.cancel_event("cut")
	d.step(3.45)
	_check(d.pending_replies.is_empty() and d.active_bubbles.size() == 1, "cancelling the event removes its pending reply")
	d = _director()
	_cross_pair(d, "hidden", a, b)
	d.step(3.45, func(_actor, _event): return false)
	_check(d.pending_replies.is_empty() and d.active_bubbles.size() == 1, "an offscreen reply is dropped without backlog")
	d = _director()
	var single := {}
	var visible_partner := b.duplicate()
	visible_partner.visible = false
	for seed in 80:
		d.rng.seed = seed
		single = d.request_pair("generic", a, visible_partner, "intimate_daily", "l1_dining")
		if not single.is_empty():
			break
	_check(single.get("raw_text", "") in d.data.paired_single.generic and d.pending_replies.is_empty(),
		"an unavailable reply and unmatched category use the generic single pool")


func _make_villa() -> bool:
	_world = Node3D.new()
	root.add_child(_world)
	_shop.start_new_run(148)
	_shop.gold = 100
	for char_id: String in ["keqing", "ganyu", "noelle"]:
		_shop.offers[0] = {"char_id": StringName(char_id), "cost": int(_shop.get_unit_config(char_id).cost)}
		var buy := _shop.buy_offer(0)
		if not buy.ok:
			return _check(false, "fixture acquires three test operators")
		_ids.append(int(buy.instance_id))
	var courtyard := COURT.instantiate() as Node3D
	courtyard.position = HOME.L1_ORIGIN
	_world.add_child(courtyard)
	var board := BOARD.new()
	board.headless_logic_only = true
	_world.add_child(board)
	board.bind(_shop, courtyard, _phase)
	_home = HOME.new()
	_world.add_child(_home)
	_slots.load_data()
	_home.bind(_shop, courtyard, board, _phase, _slots)
	_home.set_process(false)
	_player = PLAYER.instantiate()
	_world.add_child(_player)
	_player.set_physics_process(false)
	_camera = Camera3D.new()
	_world.add_child(_camera)
	_camera.make_current()
	_h = H.new()
	_world.add_child(_h)
	if not _h.bind(RUN.new(_shop), _phase, _home, _player):
		return _check(false, "fixture binds the live H stage")
	_h.daily_slots = _slots
	_h.set_process(false)
	_tactile = TACTILE.new()
	_world.add_child(_tactile)
	_tactile.bind(_player, _home, _phase, [_home, _h], Callable())
	_tactile.set_process(false)
	_tactile.set_physics_process(false)
	_auto = AUTO.new()
	_world.add_child(_auto)
	_auto.bind(_home, _h, _tactile, _phase, _shop, _player)
	_auto.set_process(false)
	_recovery = VILLA.RECOVERY.new()
	_world.add_child(_recovery)
	_recovery.bind(_shop, _phase, _home, _slots)
	_recovery.set_physics_process(false)
	_speech = VILLA.new()
	_world.add_child(_speech)
	_speech.set_process(false)
	if not _speech.bind(_home, _auto, _h, _tactile, _recovery, _player, _phase, _shop, func() -> bool: return _ui_open):
		return _check(false, "fixture binds the live speech layer")
	var deadline := Time.get_ticks_msec() + 12000
	while _home._active.size() < 3 and Time.get_ticks_msec() < deadline:
		_home._poll_actor_load()
		await process_frame
	return _check(_home._active.size() == 3 and _speech._layer.layer < 10, "real resident VRMs load for the layer below the Tab terminal")


func _test_projection_and_gates() -> void:
	_stage(_ids[0], Vector3(66.0, 4.0, 56.2))
	_stage(_ids[1], Vector3(66.04, 4.0, 56.2))
	_camera.global_position = Vector3(66.0, 5.6, 59.5)
	_camera.look_at(Vector3(66.0, 5.65, 56.2))
	_player.global_position = Vector3(66.0, 4.0, 59.5)
	var first := _home.speech_actor(_ids[0])
	var second := _home.speech_actor(_ids[1])
	_speech._attach(_request(_speech.director, "daily_flavor", first), first.avatar)
	_speech._attach(_request(_speech.director, "tactile_climax", second), second.avatar)
	_speech._process(0.2)
	if _check(_speech._views.size() == 2, "two visible speakers project above their live head bones"):
		var views := _speech._views.values()
		var a: VILLA.BubbleView = views[0]
		var b: VILLA.BubbleView = views[1]
		_check(b.position.y + b.panel.size.y * b.scale.y <= a.position.y - 7.0,
			"overlapping bubbles move the newer panel at least eight pixels clear")
	_camera.global_position = Vector3(66.0, 5.6, 68.0)
	_player.global_position = _camera.global_position
	_speech._process(0.01)
	_check(_speech._views.size() == 2 and _speech._views.values().all(func(view): return view.visible and view.scale.x < 0.98 and view.modulate.a < 0.8),
		"distance between nine and sixteen metres scales and fades both panels")
	_camera.global_position = Vector3(66.0, 5.6, 73.0)
	_player.global_position = _camera.global_position
	_speech._process(0.01)
	_check(_speech._views.values().all(func(view): return not view.visible) and _speech.director.active_bubbles.size() == 2,
		"speakers outside view distance hide their panels without killing the active bubble")
	_speech.clear_all()
	_camera.global_position = Vector3(66.0, 5.6, 59.5)
	_player.global_position = _camera.global_position
	_speech.director.next_independent_at = 0.0
	_speech.director.actor_cooldowns.clear()
	var cross := second.duplicate()
	cross.faction = "enemy"
	_speech._attach(_cross_pair(_speech.director, "modal-pair", first, cross), first.avatar)
	_check(_speech.director.pending_replies.size() == 1, "the modal fixture holds a real pending reply")
	_ui_open = true
	_speech._process(0.2)
	_check(_speech._views.is_empty() and _speech.director.active_bubbles.is_empty()
		and _speech.director.pending_replies.is_empty() and not _speech._layer.visible,
		"a modal hides and clears the layer immediately")
	_ui_open = false
	_speech.director.step(21.0)
	_speech._attach(_request(_speech.director, "daily_flavor", first), first.avatar)
	_speech._process(0.2)
	_camera.look_at(_camera.global_position + Vector3.BACK)
	_speech._process(0.2)
	_check(_speech._views.values().all(func(view): return not view.visible) and _speech.director.active_bubbles.size() == 1,
		"a speaker behind the camera hides the panel without discarding the bubble on brief pans")
	_phase.set_phase(PHASE.Phase.BATTLE)
	_speech._process(0.2)
	_check(not _speech._layer.visible and _speech.director.active_bubbles.is_empty(), "battle disables and clears the live speech layer")
	_phase.set_phase(PHASE.Phase.MORNING_SHOP)


func _test_live_stage() -> void:
	_speech.director.step(22.0)
	_camera.global_position = Vector3(66.0, 5.3, 58.2)
	_camera.look_at(Vector3(66.0, 5.0, 55.7))
	_player.global_position = Vector3(66.0, 4.0, 58.2)
	if not _check(_h.start_performance(FLOOR, PAIR, [_ids[0], _ids[1]]).ok, "starts an authored two-person H stage"):
		return
	for i in 12:
		await process_frame
		_h._step_performances(0.02)
		if not _speech._events.is_empty():
			break
	var uid: String = _h._speech_uid(_h.get_performance_root(FLOOR))
	if _check(_speech._events.has(uid), "the real H stage publishes its speaker avatars and unique event"):
		var event: VILLA.SpeechEvent = _speech._events[uid]
		var expected := _speech.director.clock + 4.0
		_check(is_equal_approx(event.next_sample, expected) and event.speakers.size() == 2, "paired sampling starts exactly four seconds after playback is ready")
		_speech._step_events(true)
		_check(event.next_sample == expected, "a pair cannot sample during warmup")
		_speech.director.step(4.0)
		_speech._step_events(true)
		var interval := event.next_sample - _speech.director.clock
		_check(interval >= 8.8 and interval <= 13.2, "later pair attempts use eleven seconds with twenty percent jitter")
		_speech.director.clear_all()
		_speech.director.next_independent_at = 0.0
		_speech.director.actor_cooldowns.clear()
		var a := event.speakers[0].duplicate()
		var b := event.speakers[1].duplicate()
		b.faction = "enemy"
		_cross_pair(_speech.director, uid, a, b)
		_h.stop_performance(FLOOR)
		_check(not _speech._events.has(uid) and _speech.director.pending_replies.is_empty(),
			"stopping the real stage cancels its delayed reply")
	else:
		_h.stop_performance(FLOOR)
	_speech.clear_all()


func _test_autonomous_and_bystander() -> void:
	_stage(_ids[0], Vector3(66.0, 4.0, 56.2))
	_stage(_ids[2], Vector3(66.9, 4.0, 56.2))
	_speech.director.step(22.0)
	_auto.step_logic(0.01)
	var donor: AUTO.DESIRE.ActorState = _auto.desire.actors[str(_ids[0])]
	donor.state = AUTO.DESIRE.State.SOLO_MASTURBATE
	donor.state_timer = 32.0
	_auto.step_logic(0.01)
	var watcher := _home.speech_actor(_ids[2])
	var event_uid := ""
	for uid: String in _speech._events:
		if _speech._events[uid].solo:
			event_uid = uid
			break
	if not _check(not event_uid.is_empty(), "the autonomous solo creates an observable live event"):
		return
	_speech.director.step(5.1)
	_speech.director.rng.seed = _seed_for(true, DIRECTOR.BYSTANDER_CHANCE)
	_speech._scan_bystanders([watcher])
	_speech._step_reactions(0.4)
	var weight := watcher.avatar.expression_driver.get_last_weights().get("surprised", 0.0) as float
	_check(_speech.director.seen_bystanders[event_uid].has(watcher.actor_id) and weight > 0.1,
		"a nearby nonparticipant sees the solo once and shows the low-desire surprise pulse")
	_speech._step_reactions(0.41)
	_check(_speech._reactions.is_empty() and watcher.avatar.expression_driver.get_last_weights().get("surprised", 0.0) < weight,
		"the 0.8 second expression pulse restores the resident's face")
	_auto.interrupt_actor(_ids[0])
	_check(not _speech._events.has(event_uid), "autonomous interruption retires its speech event")
	_speech.clear_all()


func _test_live_tactile() -> void:
	_stage(_ids[0], Vector3(66.0, 4.0, 56.2))
	_tactile._sync_targets()
	var avatar := _home.autonomous_avatar(_ids[0])
	var target: TACTILE.Target = _tactile._targets.get(avatar.get_instance_id())
	if not _check(target != null, "the live resident has tactile targets"):
		return
	var area: Area3D = target.component.targets[0]
	var forward := avatar.global_basis.z
	_player.global_position = avatar.global_position + forward
	await physics_frame
	await process_frame
	_camera.global_position = area.global_position + forward * 0.8
	_camera.look_at(area.global_position)
	await physics_frame
	await process_frame
	var cues := []
	var listener := func(kind, _avatar, _source, _id): cues.append(kind)
	_tactile.speech_contact_cue.connect(listener)
	if _check(_tactile._press_at(_camera.unproject_position(area.global_position), _camera), "real tactile input starts a speech-capable contact"):
		_tactile._process(0.9)
		_check(cues.is_empty(), "contact does not cue speech before 1.2 seconds")
		_tactile._process(0.31)
		_tactile._process(0.5)
		_check(cues == ["tactile_hold"], "the tactile hold cue fires just once per sticky contact")
		target.component.arousal = 0.995
		_tactile._process(0.03)
		_check(cues == ["tactile_hold", "tactile_climax"], "the real climax transition emits a distinct cue")
	_tactile.speech_contact_cue.disconnect(listener)
	_tactile.interrupt()
	_speech.clear_all()


func _test_seats() -> void:
	_phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
	var id := _ids[0]
	if _check(_home.assign_daily_slot(id, "dining_table_02", true), "stages a real lunch chair"):
		for i in 90:
			_home._step_resident(id, _home._residents[id], 0.1)
			if _home.get_resident_state(id) == HOME.ResidentState.DAILY_OCCUPY:
				break
		_home._update_actor_pose(id, _home._residents[id], 0.0)
		var row := _home.speech_actor(id)
		var head := _speech._head(row.avatar)
		_camera.global_position = head + Vector3.BACK * 2.0
		_camera.look_at(head)
		_speech._next_daily = _speech.director.clock
		_speech._scan_residents()
		var gap := _speech._next_daily - _speech.director.clock
		_check(row.dining and gap >= 14.4 and gap <= 17.6, "daily flavor samples an occupied noon chair every roughly 16 seconds")
	_phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	_home.release_daily_slot(id)
	_check(_home.seat_spa_recovery_resident(id, "spa_submerged_seat_01") and _home.speech_actor(id).spa_seated,
		"revived allied SPA seating reaches the daily flavor hook")
	var enemy_unit := _shop.get_unit_config("yae_miko")
	var hauler := _recovery._add_enemy({"enemy_id": -707, "char_id": "yae_miko", "vrm_path": enemy_unit.vrm_path},
		VILLA.RECOVERY.POOL_ENTRY)
	var seats: Array[Dictionary] = []
	var seated := _recovery._seat_enemy(hauler)
	_recovery.collect_speech_spa_seats(seats)
	_check(seated and seats.size() == 1 and seats[0].avatar == hauler.avatar and seats[0].faction == "enemy",
		"the temporary enemy recovery VRM reaches the same SPA dialogue pool")


func _stage(id: int, point: Vector3) -> void:
	_home.release_daily_slot(id)
	var resident: HOME.Resident = _home._residents[id]
	resident.position = point
	resident.state = HOME.ResidentState.HOME_IDLE
	resident.idle_remaining = 100.0
	resident.entry_points.clear()
	resident.route.clear()
	_home._update_actor_pose(id, resident, 0.0)


func _director() -> DIRECTOR:
	var d := DIRECTOR.new(177)
	_check(d.load_data(), "the authoritative speech library parses")
	return d


func _person(id: String, char_id := "keqing", faction := "ally", label := "刻晴") -> Dictionary:
	return {"actor_id": id, "char_id": char_id, "name": label, "faction": faction}


func _request(d: DIRECTOR, kind: String, speaker: Dictionary) -> Dictionary:
	for seed in 80:
		d.rng.seed = seed
		var result := d.request(kind, speaker)
		if not result.is_empty():
			return result
	return {}


func _cross_pair(d: DIRECTOR, event_uid: String, a: Dictionary, b: Dictionary) -> Dictionary:
	for seed in 300:
		var before := RandomNumberGenerator.new()
		before.seed = seed
		if before.randf() >= DIRECTOR.PAIR_CHANCE or before.randf() >= DIRECTOR.DIALOGUE_CHANCE or before.randf() >= DIRECTOR.CROSS_FACTION_CHANCE:
			continue
		d.rng.seed = seed
		return d.request_pair(event_uid, a, b, "yuri", "l1_lounge")
	return {}


func _seed_for(wants_pass: bool, chance: float) -> int:
	var rng := RandomNumberGenerator.new()
	for seed in 300:
		rng.seed = seed
		if (rng.randf() < chance) == wants_pass:
			return seed
	return 0


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, description: String) -> bool:
	if ok:
		_pass += 1
	else:
		_fail += 1
		push_error("FAIL: " + description)
	return ok
