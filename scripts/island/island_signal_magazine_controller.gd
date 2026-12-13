class_name IslandSignalMagazineController
extends Node
## Middle-click Quick Signal Magazine:
## Click middle mouse button to open a 5-slot light service / exhibition / gather magazine,
## wave to summon the best-matching nearby resident(s), and execute standing/seated light service.

const LOGIC := preload("res://scripts/autochess/autochess_signal_magazine_logic.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const H_CTRL := preload("res://scripts/island/island_h_interaction_controller.gd")
const AUTONOMOUS := preload("res://scripts/island/island_autonomous_h_controller.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")

const FOLLOW := preload("res://scripts/island/island_f_interaction_controller.gd")
const SPEECH := preload("res://scripts/island/island_speech_bubble_controller.gd")
const SEA_GLASS := preload("res://scripts/ui/sea_glass_theme.gd")
const LEASE_SIGNAL := RESIDENTS.CONTROL_SIGNAL
const APPROACH_TIMEOUT_SEC := 12.0
const GATHER_HOLD_SEC := 12.0
const ARRIVAL_RADIUS := 0.23
const FLOOR_MASK := 1 | 8

signal open_changed(open: bool)

@export var headless_logic_only := false

var logic: LOGIC = LOGIC.new()
var _player: PLAYER
var _residents: RESIDENTS
var _h_interaction: H_CTRL
var _autonomous: AUTONOMOUS
var _phase: DAY_PHASE
var _daily: DAILY
var _f_interaction: FOLLOW
var _speech: SPEECH
var _external_blocked: Callable

var _layer: CanvasLayer
var _bar_panel: PanelContainer
var _shield: Control
var _button_row: Control
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_timer := 0.0
var _is_open := false
var _prior_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _active_task: Dictionary = {}
var _owned_master_target := Vector3.INF
var _committing := false


func _ready() -> void:
	_build_ui()


func bind(player: PLAYER, residents: RESIDENTS, h_interaction: H_CTRL, autonomous: AUTONOMOUS,
		phase: DAY_PHASE, daily: DAILY = null, f_interaction: FOLLOW = null,
		external_blocked := Callable(), speech: SPEECH = null) -> void:
	_player = player
	_residents = residents
	_h_interaction = h_interaction
	_autonomous = autonomous
	_phase = phase
	_daily = daily
	_f_interaction = f_interaction
	_external_blocked = external_blocked
	_speech = speech
	_phase.phase_changing.connect(_before_phase_change)
	_player.respawned.connect(cancel_all)
	_residents.autonomous_control_revoked.connect(_on_resident_revoked)


func is_open() -> bool:
	return _is_open


func has_active_task() -> bool:
	return not _active_task.is_empty()


func has_active_gather() -> bool:
	return has_active_task() and _active_task.stage == "gather_hold"


func handle_escape() -> bool:
	if _is_open:
		close_magazine()
		return true
	if has_active_task():
		cancel_all()
		return true
	return false


func cancel_all(preserve_lock := false, preserve_mouse := false) -> void:
	close_magazine(preserve_lock, preserve_mouse)
	_cancel_active_task()
	_clear_wave()


func _has_deployed_participant(ids: Array) -> bool:
	if is_instance_valid(_h_interaction):
		var cast_rows := {}
		for row: Dictionary in _h_interaction.get_cast_options(""):
			cast_rows[int(row.instance_id)] = row
		for id: int in ids:
			if not cast_rows.has(id) or bool(cast_rows[id].get("deployed", false)):
				return true
	if is_instance_valid(_residents):
		for id: int in ids:
			if _residents.get_resident_state(id) in [RESIDENTS.ResidentState.ON_BOARD_READY, RESIDENTS.ResidentState.MARCH_TO_BOARD]:
				return true
	return false


func _before_phase_change(next_phase: int) -> void:
	close_magazine()
	if not has_active_task():
		return
	var stage := str(_active_task.get("stage", ""))
	if next_phase == DAY_PHASE.Phase.BATTLE:
		if stage != "performance" or _has_deployed_participant(_active_task.ids):
			_cancel_active_task()
		return
	if next_phase == DAY_PHASE.Phase.MORNING_SHOP:
		for id: int in _active_task.ids:
			if id > RESIDENTS.ENEMY_VISITOR_BASE:
				_cancel_active_task()
				return
	if next_phase == DAY_PHASE.Phase.BATTLE_PREP:
		if _has_deployed_participant(_active_task.ids):
			_cancel_active_task()
			return
	var anchor := str(_active_task.get("anchor", ""))
	if not anchor.is_empty() and anchor != H_CTRL.SIGNAL_ANCHOR and is_instance_valid(_h_interaction):
		var row: Dictionary = _h_interaction._anchor_rows.get(anchor, {})
		var next_clock: String = DAY_PHASE.CLOCK_TEXT[next_phase] if next_phase >= 0 and next_phase < DAY_PHASE.CLOCK_TEXT.size() else ""
		if not row.is_empty() and not next_clock.is_empty() and next_clock not in row.get("allowed_phases", []):
			_cancel_active_task()


func _on_resident_revoked(id: int) -> void:
	if not _committing and has_active_task() and _active_task.stage == "approach" and id in _active_task.ids:
		_cancel_active_task(false)


func on_tactile_requested(id: int) -> void:
	if has_active_task() and id in _active_task.ids and _active_task.stage != "performance":
		_cancel_active_task(false)


func route_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE:
			if _is_open:
				close_magazine()
				return true
			return open_magazine()
		if _is_open and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			close_magazine()
			return true
	if _is_open and event is InputEventKey:
		var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if event.pressed and not event.echo and key >= KEY_1 and key <= KEY_5:
			var entries := logic.build_magazine_entries(_is_player_seated(), _can_dismiss())
			dispatch_signal(str(entries[key - KEY_1].id))
		return true
	return false


func _blocked() -> bool:
	return (not is_instance_valid(_player) or not is_instance_valid(_residents) or _phase == null
		or _phase.get_phase() == DAY_PHASE.Phase.BATTLE or _player.corpse_dragging or _player.has_board_ots_pose()
		or (_external_blocked.is_valid() and bool(_external_blocked.call()))
		or (_player.tactical_input_locked and not _is_open))


func _can_open_magazine() -> bool:
	if _blocked() or _player.is_h_performance_view_active() or _player.daily_walk_target.is_finite():
		return false
	if is_instance_valid(_h_interaction) and _h_interaction.master_service_committed():
		return false
	return not is_instance_valid(_daily) or not _daily.has_activity() or _is_player_seated()


func open_magazine() -> bool:
	if _is_open or not _can_open_magazine():
		return false
	_is_open = true
	_prior_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_player.set_tactical_input_locked(true)
	_refresh_buttons()
	_shield.show()
	_bar_panel.show()
	open_changed.emit(true)
	return true


func close_magazine(preserve_lock := false, preserve_mouse := false) -> void:
	if not _is_open:
		return
	_is_open = false
	if is_instance_valid(_bar_panel):
		_bar_panel.hide()
	if is_instance_valid(_shield):
		_shield.hide()
	if is_instance_valid(_player) and not preserve_lock:
		_player.set_tactical_input_locked(false)
	if not preserve_mouse:
		Input.mouse_mode = _prior_mouse_mode
	open_changed.emit(false)


func _seat() -> Dictionary:
	return _daily.occupied_signal_seat() if is_instance_valid(_daily) else {}


func _is_player_seated() -> bool:
	return not _seat().is_empty()


func _can_dismiss() -> bool:
	return has_active_task() or (is_instance_valid(_f_interaction) and _f_interaction.has_signal_followers())



func dispatch_signal(signal_id: String) -> Dictionary:
	var allowed := _can_open_magazine()
	close_magazine()
	if not allowed or signal_id not in [LOGIC.SIGNAL_ORAL, LOGIC.SIGNAL_DAILY_FONDLE, LOGIC.SIGNAL_FRONT_SOLO,
			LOGIC.SIGNAL_THREESOME, LOGIC.SIGNAL_GATHER_DISMISS]:
		return {"ok": false, "reason": "blocked"}
	if signal_id == LOGIC.SIGNAL_GATHER_DISMISS and _can_dismiss():
		_cancel_active_task(false)
		if is_instance_valid(_f_interaction):
			_f_interaction.release_all_followers()
		_signal_feedback("已解散随行与检阅。")
		return {"ok": true, "action": "dismiss"}

	_cancel_active_task()
	var seat := _seat()
	var origin: Vector3 = seat.get("position", _player.global_position)
	var forward := _player_forward()
	if not seat.is_empty():
		forward = Vector3(sin(float(seat.yaw)), 0.0, cos(float(seat.yaw)))
	var placement := _plan_placement(signal_id, seat, origin, forward)
	if placement.is_empty():
		return _fail("no_stage", "这里没有合适的位置，请换个地方试试。")
	var desired := 2 if signal_id in [LOGIC.SIGNAL_THREESOME, LOGIC.SIGNAL_GATHER_DISMISS] else 1
	var minimum := 1 if signal_id == LOGIC.SIGNAL_GATHER_DISMISS else desired
	var candidates := _collect_candidates(str(placement.anim), str(placement.anchor))
	var ranked := logic.select_best_candidates(candidates, origin, candidates.size())
	if ranked.size() < minimum:
		return _fail("no_candidates", "附近没有足够的空闲同伴。")

	var positions := _arrival_points(signal_id, placement.origin, placement.forward, mini(desired, ranked.size()))
	if positions.is_empty():
		return _fail("no_approach", "前方没有足够的站立空间。")
	var ids: Array[int] = []
	var former_followers: Array[int] = []
	var names: Array[String] = []
	for row: Dictionary in ranked:
		var id: int = row.instance_id
		var follower: bool = row.is_follower
		var acquired := _f_interaction.handoff_follower_to_signal(id) if follower else _residents.begin_autonomous_control(id, LEASE_SIGNAL)
		if not acquired:
			continue
		ids.append(id)
		names.append(str(row.display_name))
		if follower:
			former_followers.append(id)
		if ids.size() == desired:
			break
	if ids.size() < minimum:
		_release_cast(ids, former_followers)
		return _fail("lease_failed", "同伴正忙，暂时无法响应。")
	if ids.size() < positions.size():
		var centered := _arrival_points(signal_id, placement.origin, placement.forward, ids.size())
		if not centered.is_empty():
			positions = centered

	_active_task = {"signal_id": signal_id, "anim_id": placement.anim, "anchor": placement.anchor,
		"seat": seat, "ids": ids, "followers": former_followers, "positions": positions, "stage": "approach",
		"origin": placement.origin, "forward": placement.forward, "first_origin": origin,
		"master_goal": placement.get("master_goal", Vector3.INF), "master_route": PackedVector3Array(),
		"master_moving": false, "timer": 0.0}
	_set_destinations()
	_signal_feedback("已呼唤 %s：%s" % ["、".join(names), _signal_toast_label(signal_id, not seat.is_empty())])
	if is_instance_valid(_speech):
		for id: int in ids:
			_speech.request_interaction_line(id, "好，我这就来。")
	return {"ok": true, "signal_id": signal_id, "anim_id": placement.anim, "picked_ids": ids.duplicate()}


func _signal_feedback(line: String) -> void:
	_player.trigger_wave_signal()
	_spawn_signal_ripple(_seat().get("position", _player.global_position))
	_show_toast(line)


func _plan_placement(signal_id: String, seat: Dictionary, origin: Vector3, forward: Vector3) -> Dictionary:
	if signal_id in [LOGIC.SIGNAL_FRONT_SOLO, LOGIC.SIGNAL_GATHER_DISMISS]:
		return {"anim": "", "anchor": "", "origin": origin, "forward": forward}
	if not is_instance_valid(_h_interaction):
		return {}
	var animations := logic.get_animation_pool(signal_id, not seat.is_empty())
	animations.shuffle()
	for anim: String in animations:
		if not seat.is_empty() and signal_id != LOGIC.SIGNAL_THREESOME:
			if _h_interaction.can_reserve_signal_stage() and _h_interaction.signal_seat_fits(anim, seat):
				return {"anim": anim, "anchor": "", "origin": origin, "forward": forward}
			continue
		if seat.is_empty() and _h_interaction.can_reserve_signal_stage() and _floor_stage_clear(origin, forward, signal_id):
			return {"anim": anim, "anchor": "", "origin": origin, "forward": forward}
		var floor := _h_interaction.nearest_signal_floor(anim, origin, _floor_stage_clear.bind(signal_id))
		if not floor.is_empty():
			return {"anim": anim, "anchor": floor.id, "origin": floor.origin,
				"forward": floor.forward, "master_goal": floor.point}
	return {}


func _ground_point(position: Vector3) -> Vector3:
	var space := _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * 0.40,
		position - Vector3.UP * 0.46, FLOOR_MASK, [_player.get_rid()])
	var hit := space.intersect_ray(query)
	if hit.is_empty() or Vector3(hit.normal).y < 0.64:
		return Vector3.INF
	return hit.position


func _clear_segment(from: Vector3, to: Vector3) -> bool:
	if absf(to.y - from.y) > 0.30:
		return false
	var space := _player.get_world_3d().direct_space_state
	var right := (to - from).slide(Vector3.UP).normalized().cross(Vector3.UP) * 0.20
	for offset: Vector3 in [-right, Vector3.ZERO, right]:
		var start := from + Vector3.UP * 0.53 + offset
		var end := to + Vector3.UP * 0.53 + offset
		if start.distance_squared_to(end) < 0.0001:
			continue
		var query := PhysicsRayQueryParameters3D.create(start, end, FLOOR_MASK, [_player.get_rid()])
		if not space.intersect_ray(query).is_empty():
			return false
	var count := maxi(1, ceili(from.distance_to(to) / 0.62))
	for index in range(count + 1):
		if not _ground_point(from.lerp(to, float(index) / count)).is_finite():
			return false
	return true


func _floor_stage_clear(origin: Vector3, forward: Vector3, signal_id: String) -> bool:
	var floor := _ground_point(origin)
	if not floor.is_finite():
		return false
	var right := forward.cross(Vector3.UP)
	var width := 0.68 if signal_id == LOGIC.SIGNAL_THREESOME else 0.37
	for lateral: float in [-width, 0.0, width]:
		if not _clear_segment(floor, floor + forward * 0.78 + right * lateral):
			return false
	return true


func _arrival_points(signal_id: String, origin: Vector3, forward: Vector3, count: int) -> PackedVector3Array:
	var distance := 1.50 if signal_id == LOGIC.SIGNAL_FRONT_SOLO else (1.80 if signal_id == LOGIC.SIGNAL_GATHER_DISMISS else 1.30)
	var right := forward.cross(Vector3.UP)
	var points := PackedVector3Array()
	for i in count:
		var lateral := 0.0 if count == 1 else (-0.55 if i == 0 else 0.55)
		var point := _ground_point(origin + forward * distance + right * lateral)
		if not point.is_finite():
			return PackedVector3Array()
		points.append(point)
	return points


func _set_destinations() -> void:
	var ids: Array = _active_task.ids
	for index in ids.size():
		var id: int = ids[index]
		var target: Vector3 = _active_task.positions[index]
		var from := _residents.get_resident_position(id)
		var direct := from.is_finite() and from.distance_to(target) <= 5.0 and _clear_segment(from, target)
		_residents.set_autonomous_destination(id, target, PackedVector3Array(), LEASE_SIGNAL, direct)



func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0 and is_instance_valid(_toast_panel):
			_toast_panel.hide()


func _physics_process(delta: float) -> void:
	step_task(delta)


func step_task(delta: float) -> void:
	if not has_active_task() or delta <= 0.0:
		return
	var stage: String = _active_task.stage
	if stage == "performance":
		if not is_instance_valid(_h_interaction) or not _h_interaction.is_signal_performance(_active_task.anchor):
			_active_task.clear()
		elif not _active_task.seat.is_empty() and _seat().get("token", 0) != _active_task.seat.token:
			_cancel_active_task()
		return
	if _blocked():
		_cancel_active_task()
		return
	if stage == "solo":
		if not is_instance_valid(_autonomous) or _autonomous.desire.get_actor_snapshot(str(_active_task.ids[0])).state != AUTONOMOUS.DESIRE.State.SOLO_MASTURBATE:
			_active_task.clear()
		return
	for id: int in _active_task.ids:
		if (not _residents.owns_resident_control(id, LEASE_SIGNAL) or _residents.tactile_resident_id == id
				or not is_instance_valid(_residents.autonomous_avatar(id))):
			_cancel_active_task(false)
			return
	_active_task.timer += delta
	if stage == "gather_hold":
		if int(_seat().get("token", 0)) != int(_active_task.seat.get("token", 0)):
			_cancel_active_task()
			return
		for id: int in _active_task.ids:
			_residents.face_autonomous_target(id, _looking_at_master(), delta, LEASE_SIGNAL)
		if _active_task.timer >= GATHER_HOLD_SEC or _player.global_position.distance_to(_active_task.first_origin) > 4.0:
			_cancel_active_task()
		return
	if _active_task.timer >= APPROACH_TIMEOUT_SEC:
		_fail("timeout", "同伴未能及时就位，已取消。")
		_cancel_active_task()
		return
	var master_status := _step_master_approach()
	if master_status < 0:
		_cancel_active_task()
		return
	var arrived := master_status > 0
	var positions: PackedVector3Array = _active_task.positions
	for index in _active_task.ids.size():
		var id: int = _active_task.ids[index]
		var reached := _residents.step_autonomous_walk(id, delta, LEASE_SIGNAL)
		var position := _residents.get_resident_position(id)
		if not reached or position.distance_to(positions[index]) > ARRIVAL_RADIUS:
			arrived = false
			continue
		var look := _looking_at_master()
		_residents.face_autonomous_target(id, look, delta, LEASE_SIGNAL)
		if not _residents.is_facing_resident_target(id, look):
			arrived = false
	if arrived:
		_execute_arrived_task()


func _looking_at_master() -> Vector3:
	if not _active_task.anchor.is_empty():
		return _active_task.origin
	var seat := _seat()
	return seat.get("position", _player.global_position)


func _step_master_approach() -> int:
	var seat: Dictionary = _active_task.seat
	var goal: Vector3 = _active_task.master_goal
	if goal.is_finite():
		if not _active_task.master_moving:
			if is_instance_valid(_daily) and _daily.has_activity():
				if _daily.state == DAILY.State.OCCUPY:
					if _seat().get("token", 0) != seat.get("token", -1):
						return -1
					_daily.try_exit()
				return 0
			_active_task.master_moving = true
			_active_task.master_route = _residents.spa_route(_player.global_position, goal)
			if _player.global_position.distance_to(goal) <= 4.0 and _clear_segment(_player.global_position, goal):
				_active_task.master_route = PackedVector3Array([goal])
		var route: PackedVector3Array = _active_task.master_route
		while not route.is_empty() and _player.global_position.distance_to(route[0]) < 0.30:
			route.remove_at(0)
		_active_task.master_route = route
		_owned_master_target = route[0] if not route.is_empty() else Vector3.INF
		_player.daily_walk_target = _owned_master_target
		if not route.is_empty():
			return 0
		return 1 if _player.global_position.distance_to(goal) < 0.42 else -1
	if not seat.is_empty():
		return 1 if _seat().get("token", 0) == seat.token else -1
	var origin := _player.global_position
	if (is_instance_valid(_daily) and _daily.has_activity()) or origin.distance_to(_active_task.first_origin) > 3.0:
		return -1
	var forward := _player_forward()
	var old_forward: Vector3 = _active_task.forward
	if origin.distance_to(_active_task.origin) > 0.42 or forward.dot(old_forward) < 0.90:
		var signal_id: String = _active_task.signal_id
		var points := _arrival_points(signal_id, origin, forward, _active_task.ids.size())
		if points.is_empty() or (not _active_task.anim_id.is_empty() and not _floor_stage_clear(origin, forward, signal_id)):
			return -1
		_active_task.origin = origin
		_active_task.forward = forward
		_active_task.positions = points
		_set_destinations()
	return 1


func _execute_arrived_task() -> void:
	var task := _active_task
	var signal_id: String = task.signal_id
	if signal_id == LOGIC.SIGNAL_GATHER_DISMISS:
		task.stage = "gather_hold"
		task.timer = 0.0
		_show_toast("她们已到面前，可以按 F 互动。")
	elif signal_id == LOGIC.SIGNAL_FRONT_SOLO:
		_release_cast(task.ids, [])
		if is_instance_valid(_autonomous) and _autonomous.desire.force_solo_masturbate(str(task.ids[0]), 28.0):
			task.stage = "solo"
			_show_toast("她已就位，开始展示。")
		else:
			_cancel_active_task()
	else:
		var forward: Vector3 = task.forward
		var seat: Dictionary = task.seat if task.anchor.is_empty() else {}
		if not is_instance_valid(_h_interaction):
			_cancel_active_task()
			return
		_committing = true
		var result := _h_interaction.start_adhoc_master_service(task.anim_id, task.ids, task.origin,
			atan2(forward.x, forward.z), seat, task.anchor)
		_committing = false
		if result.ok:
			task.stage = "performance"
			task.anchor = result.anchor_id
			task.seat = seat
		else:
			_fail("stage_failed", "演出位置或同伴已有变动，请重新招呼。")
			_cancel_active_task()


func _release_cast(ids: Array, followers: Array) -> void:
	if not is_instance_valid(_residents):
		return
	for id: int in ids:
		_residents.end_autonomous_control(id, LEASE_SIGNAL)
	if is_instance_valid(_f_interaction):
		for id: int in followers:
			_f_interaction.restore_follower_after_signal(id)


func _cancel_active_task(restore_followers := true) -> void:
	if not has_active_task():
		return
	var task := _active_task
	_active_task = {}
	if is_instance_valid(_player) and _owned_master_target.is_finite() and _player.daily_walk_target == _owned_master_target:
		_player.daily_walk_target = Vector3.INF
	_owned_master_target = Vector3.INF
	if task.stage == "performance" and is_instance_valid(_h_interaction) and _h_interaction.is_signal_performance(task.anchor):
		_h_interaction.stop_performance(task.anchor)
	if task.stage == "solo" and is_instance_valid(_autonomous):
		_autonomous.interrupt_actor(int(task.ids[0]))
	_release_cast(task.ids, task.followers if restore_followers and task.stage == "approach" else [])
	_clear_wave()


func _clear_wave() -> void:
	if is_instance_valid(_player):
		_player.clear_wave_signal()
	if is_instance_valid(_daily):
		_daily.clear_signal_wave()


func _collect_candidates(anim_id: String, anchor: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var roster := _residents.autonomous_roster()
	for id: int in roster:
		var row: Dictionary = roster[id]
		var follower := is_instance_valid(_f_interaction) and _f_interaction.is_signal_follower(id)
		if not row.present or not row.eligible or not is_instance_valid(_residents.autonomous_avatar(id)):
			continue
		if not row.control_owner.is_empty() and not follower:
			continue
		if not anim_id.is_empty() and not _h_interaction.signal_cast_available(anim_id, id, anchor if not anchor.is_empty() else H_CTRL.SIGNAL_ANCHOR):
			continue
		var snapshot := _autonomous.desire.get_actor_snapshot(str(id)) if is_instance_valid(_autonomous) else {}
		result.append({"instance_id": id, "display_name": row.display_name, "position": row.position,
			"desire": float(snapshot.get("desire", 0.0)), "is_sage": bool(snapshot.get("is_sage", false)),
			"is_follower": follower, "is_bitch_duty": is_instance_valid(_f_interaction) and _f_interaction.signal_duty_active(id)})
	return result


func _player_forward() -> Vector3:
	var forward := _player.visual.global_basis.z.slide(Vector3.UP).normalized()
	return forward if not forward.is_zero_approx() else Vector3.BACK


func _fail(reason: String, message: String) -> Dictionary:
	_show_toast(message)
	return {"ok": false, "reason": reason}



func _signal_toast_label(signal_id: String, seated: bool) -> String:
	match signal_id:
		LOGIC.SIGNAL_ORAL:
			return "坐姿口交侍奉" if seated else "站姿口交侍奉"
		LOGIC.SIGNAL_DAILY_FONDLE:
			return "坐姿膝上怀抱把玩" if seated else "对面站姿素股侍奉"
		LOGIC.SIGNAL_FRONT_SOLO:
			return "走到面前自慰展示"
		LOGIC.SIGNAL_THREESOME:
			return "双人 3P 轻度协同侍奉"
		LOGIC.SIGNAL_GATHER_DISMISS:
			return "前来面前集合检阅"
	return "快捷信号"


func _show_toast(msg: String) -> void:
	if not is_instance_valid(_toast_panel) or not is_instance_valid(_toast_label):
		return
	_toast_label.text = msg
	_toast_panel.show()
	_toast_timer = 3.2


func _spawn_signal_ripple(origin: Vector3) -> void:
	if headless_logic_only or not is_inside_tree():
		return
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.35
	torus.outer_radius = 0.44
	ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#ff9ed6cc")
	ring.material_override = mat
	add_child(ring)
	ring.global_position = origin + Vector3.UP * 0.06
	ring.scale = Vector3(0.4, 0.4, 0.4)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(2.8, 0.4, 2.8), 0.55)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.55)
	tw.chain().tween_callback(_release_ripple.bind(ring))


func _release_ripple(ring: MeshInstance3D) -> void:
	if is_instance_valid(ring):
		ring.queue_free()


func _short_chamber_label(entry: Dictionary, seated: bool) -> String:
	var key := str(entry.hotkey)
	match str(entry.id):
		LOGIC.SIGNAL_ORAL:
			return "[%s]\n%s" % [key, "坐姿口交" if seated else "站姿口交"]
		LOGIC.SIGNAL_DAILY_FONDLE:
			return "[%s]\n%s" % [key, "坐姿把玩" if seated else "站姿素股"]
		LOGIC.SIGNAL_FRONT_SOLO:
			return "[%s]\n面前自慰" % key
		LOGIC.SIGNAL_THREESOME:
			return "[%s]\n双人3P" % key
		LOGIC.SIGNAL_GATHER_DISMISS:
			return "[%s]\n%s" % [key, "一键解散" if bool(entry.get("dismiss_mode", false)) else "招手集合"]
	return "[%s]\n%s" % [key, str(entry.label)]


func _refresh_buttons() -> void:
	if not is_instance_valid(_button_row):
		return
	for c in _button_row.get_children():
		_button_row.remove_child(c)
		c.queue_free()
	var seated := _is_player_seated()
	var entries := logic.build_magazine_entries(seated, _can_dismiss())
	var wheel_center := Vector2(210.0, 210.0)
	var orbit_radius := 138.0
	var chamber_size := Vector2(104.0, 104.0)
	var count := maxi(1, entries.size())
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var angle := -PI * 0.5 + TAU * (float(i) / float(count))
		var pos := wheel_center + Vector2(cos(angle), sin(angle)) * orbit_radius - chamber_size * 0.5
		var btn := Button.new()
		btn.text = _short_chamber_label(entry, seated)
		btn.tooltip_text = "[%s] %s" % [str(entry.hotkey), str(entry.label)]
		btn.position = pos
		btn.size = chamber_size
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_override("font", SEA_GLASS.font())
		btn.add_theme_font_size_override("font_size", 15)
		for key in ["font_color", "font_hover_color", "font_pressed_color"]:
			btn.add_theme_color_override(key, SEA_GLASS.INK)
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color("#f3fcffe6")
		normal.border_color = Color("#ffffffe6")
		normal.set_border_width_all(2)
		normal.set_corner_radius_all(52)
		var hover := normal.duplicate()
		hover.bg_color = Color("#d8f6fcf6")
		hover.border_color = Color("#6acae0ff")
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", hover)
		btn.pressed.connect(dispatch_signal.bind(str(entry.id)))
		_button_row.add_child(btn)


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "SignalMagazineUI"
	_layer.layer = 24
	add_child(_layer)

	var theme := Theme.new()
	theme.default_font = SEA_GLASS.font()
	theme.default_font_size = 15

	_shield = Control.new()
	_layer.add_child(_shield)
	_shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shield.mouse_filter = Control.MOUSE_FILTER_STOP
	_shield.hide()

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(center)

	_bar_panel = PanelContainer.new()
	_bar_panel.theme = theme
	_bar_panel.visible = false
	_bar_panel.custom_minimum_size = Vector2(420.0, 420.0)
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color("#d9f4fca6")
	bstyle.border_color = Color("#ffffffd9")
	bstyle.set_border_width_all(2)
	bstyle.set_corner_radius_all(210)
	_bar_panel.add_theme_stylebox_override("panel", bstyle)
	center.add_child(_bar_panel)

	var wheel_root := Control.new()
	wheel_root.custom_minimum_size = Vector2(420.0, 420.0)
	wheel_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_panel.add_child(wheel_root)

	# Translucent Sea-Glass central hub button (click to close)
	var hub := Button.new()
	hub.text = "信号弹匣\n1~5 / 点击\n中键关闭"
	hub.position = Vector2(210.0 - 60.0, 210.0 - 60.0)
	hub.size = Vector2(120.0, 120.0)
	hub.focus_mode = Control.FOCUS_NONE
	hub.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hub.add_theme_font_override("font", SEA_GLASS.font())
	hub.add_theme_font_size_override("font_size", 13)
	for key in ["font_color", "font_hover_color", "font_pressed_color"]:
		hub.add_theme_color_override(key, SEA_GLASS.INK)
	var hstyle := StyleBoxFlat.new()
	hstyle.bg_color = Color("#ffe2ece6")
	hstyle.border_color = Color("#ffffffeb")
	hstyle.set_border_width_all(2)
	hstyle.set_corner_radius_all(60)
	var hhover := hstyle.duplicate()
	hhover.bg_color = Color("#ffd3e3f5")
	hhover.border_color = Color("#f09fc2ff")
	hub.add_theme_stylebox_override("normal", hstyle)
	hub.add_theme_stylebox_override("hover", hhover)
	hub.add_theme_stylebox_override("pressed", hhover)
	hub.pressed.connect(close_magazine)
	wheel_root.add_child(hub)

	_button_row = Control.new()
	_button_row.custom_minimum_size = Vector2(420.0, 420.0)
	_button_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_button_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel_root.add_child(_button_row)

	# Subtle Sea-Glass toast banner above magazine
	var toast_center := CenterContainer.new()
	toast_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_center.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	toast_center.offset_top = -170.0
	toast_center.offset_bottom = -132.0
	_layer.add_child(toast_center)

	_toast_panel = PanelContainer.new()
	_toast_panel.theme = theme
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color("#ebf9fdeb")
	tstyle.border_color = Color("#ffffffe6")
	tstyle.set_border_width_all(2)
	tstyle.set_corner_radius_all(12)
	tstyle.content_margin_left = 16.0
	tstyle.content_margin_right = 16.0
	tstyle.content_margin_top = 6.0
	tstyle.content_margin_bottom = 6.0
	_toast_panel.add_theme_stylebox_override("panel", tstyle)
	_toast_label = Label.new()
	_toast_label.add_theme_font_override("font", SEA_GLASS.font())
	_toast_label.add_theme_color_override("font_color", SEA_GLASS.INK)
	_toast_panel.add_child(_toast_label)
	toast_center.add_child(_toast_panel)


func _exit_tree() -> void:
	cancel_all()
