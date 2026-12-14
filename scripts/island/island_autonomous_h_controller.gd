extends Node3D

signal pulse_started(kind: String, resident_id: int, event_uid: String)
signal speech_activity_started(kind: String, resident_id: int, event_uid: String)
signal speech_activity_ended(event_uid: String)
signal speech_bug_cue(kind: String, id: int, target_name: String)
## Bridges the real-time simulation to resident locomotion and the existing H stage.

const DESIRE := preload("res://scripts/autochess/autochess_desire_system.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const H := preload("res://scripts/island/island_h_interaction_controller.gd")
const TACTILE := preload("res://scripts/island/island_tactile_interaction_controller.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const STANDING_SOLO := "res://assets/animations/paired_motion_review/motions/kk_tachi_onani_a.tres"
const SEATED_SOLO := "res://assets/animations/paired_motion_review/motions/kk_isu_onani_a.tres"
const INVITE_RETARGET_DISTANCE := 0.45
const APPROACH_SPACING := 0.26


class ActorPresentation:
	var state := DESIRE.State.IDLE
	var avatar: MOTION
	var original_policy := ""
	var original_horizontal := false
	var seat_hips := Vector3.INF
	var destination := Vector3.INF
	var speech_uid := ""


class Pair:
	var first := 0
	var second := 0
	var staged := false


var desire := DESIRE.new()
var _home: HOME
var _h: H
var _phase: PHASE
var _player: PLAYER
var _tactile: TACTILE
var _ui_blocked: Callable
var _identity: Dictionary[int, String] = {}
var _performances: Dictionary[int, ActorPresentation] = {}
var _pairs: Dictionary[String, Pair] = {}
var _speech_serial := 0


func bind(home: HOME, interactions: H, tactile: TACTILE, phase: PHASE, shop: SHOP,
		player: PLAYER, ui_blocked: Callable = Callable()) -> void:
	_home = home
	_h = interactions
	_tactile = tactile
	_phase = phase
	_player = player
	_ui_blocked = ui_blocked
	process_priority = 6
	_home.autonomous_control_revoked.connect(interrupt_actor)
	desire.pair_walk_timed_out.connect(_on_pair_walk_timed_out)
	_h.manual_performance_starting.connect(_on_manual_performance)
	_h.assignment_changed.connect(_on_assignment)
	_h.autonomous_group_stopped.connect(_on_stage_stopped)
	if _tactile != null:
		_tactile.resident_contact_requested.connect(interrupt_actor)
		_tactile.resident_contact_held.connect(_on_tactile_held)
	phase.phase_changed.connect(_on_phase_changed)
	shop.transaction_finished.connect(_on_transaction)
	_sync_roster(_home.autonomous_roster())


func _process(delta: float) -> void:
	step_logic(delta)


func step_logic(delta: float) -> void:
	if _home == null or _phase.get_phase() == PHASE.Phase.BATTLE or delta <= 0.0 or not is_finite(delta):
		return
	var roster := _home.autonomous_roster()
	_sync_roster(roster)
	var touched := _tactile.get_contact_resident_id() if _tactile != null else 0
	var positions := {}
	var eligible := {}
	for id: int in roster:
		var row: Dictionary = roster[id]
		if not row.present:
			interrupt_actor(id)
			continue
		var key := str(id)
		positions[key] = row.position
		if id != touched and (row.autonomous or (row.eligible and row.control_owner == &"")):
			eligible[key] = true
		elif _performances.has(id):
			interrupt_actor(id)
	var master := _master_context()
	desire.step(delta, positions, eligible, _h.get_autonomous_pair_anchors(), master, _h.get_manual_group_count())
	_reconcile_presentations(roster)
	for id: int in _performances.keys():
		if not _performances.has(id):
			continue
		var actor: DESIRE.ActorState = desire.actors.get(str(id))
		var performance := _performances[id]
		match actor.state:
			DESIRE.State.ENDURE_PAUSE: _sample_endure(actor, performance, delta)
			DESIRE.State.SOLO_MASTURBATE: _sample_solo(performance, delta)
			DESIRE.State.APPROACH_PLAYER: _step_approach(id, performance, master, delta)
	for anchor_id: String in _pairs.keys():
		if _pairs.has(anchor_id):
			_step_pair(anchor_id, _pairs[anchor_id], roster, delta)


func _sync_roster(roster: Dictionary) -> void:
	for id: int in _identity.keys():
		if roster.has(id) and _identity[id] == roster[id].char_id:
			continue
		interrupt_actor(id)
		# Guests can return with the same ID after battle and SPA recovery.
		var in_aftermath := _phase.get_phase() in [PHASE.Phase.BATTLE, PHASE.Phase.POST_BATTLE_REST]
		if id > HOME.ENEMY_VISITOR_BASE and not roster.has(id) and in_aftermath:
			continue
		desire.remove_actor(str(id))
		_identity.erase(id)
	for id: int in roster:
		_identity[id] = roster[id].char_id
		desire.register_actor(str(id), roster[id].faction)


func _master_context() -> Dictionary:
	if not is_instance_valid(_player):
		return {}
	var context := _player.autonomous_invitation_context()
	context.available = context.available and not _h.assignment_active and _h.get_master_anchor().is_empty() \
		and (_tactile == null or not _tactile.has_contact_session()) and not (_ui_blocked.is_valid() and _ui_blocked.call())
	return context


func _reconcile_presentations(roster: Dictionary) -> void:
	for anchor_id: String in _pairs.keys():
		if not desire.reservations.has(anchor_id):
			_end_pair(anchor_id)
	for id: int in _performances.keys():
		var actor: DESIRE.ActorState = desire.actors.get(str(id))
		if actor == null or actor.state in [DESIRE.State.IDLE, DESIRE.State.SAGE]:
			_end_performance(id)
	for id: int in roster:
		var actor: DESIRE.ActorState = desire.actors[str(id)]
		if actor.state in [DESIRE.State.IDLE, DESIRE.State.SAGE]:
			continue
		var current: ActorPresentation = _performances.get(id)
		if current == null:
			if not roster[id].present or not _home.begin_autonomous_control(id, HOME.CONTROL_AUTONOMOUS):
				interrupt_actor(id)
				continue
			current = ActorPresentation.new()
			current.avatar = _home.autonomous_avatar(id)
			_performances[id] = current
		if current.state != actor.state:
			_start_presentation(id, current, actor.state)
	for actor: DESIRE.ActorState in desire.actors.values():
		if actor.state == DESIRE.State.PAIR_WALK_TO_ANCHOR and DESIRE.is_pair_leader(actor) and not _pairs.has(actor.anchor_id):
			_start_pair(actor, roster)


func _start_presentation(id: int, performance: ActorPresentation, state: int) -> void:
	_end_speech_activity(performance)
	_restore_motion_policy(performance)
	performance.state = state
	performance.seat_hips = Vector3.INF
	performance.destination = Vector3.INF
	var avatar := performance.avatar
	if not is_instance_valid(avatar):
		return
	if state == DESIRE.State.ENDURE_PAUSE:
		play_endure_reaction(id)
		if desire.actors[str(id)].remote_reaction:
			_start_speech_activity("remote_pulse", id, performance)
		else:
			_start_speech_activity("endure_pause", id, performance)
	elif state == DESIRE.State.SOLO_MASTURBATE:
		var seated := _home.autonomous_is_seated(id)
		performance.seat_hips = avatar._daily_bone_world("Hips") if seated else Vector3.INF
		performance.original_policy = avatar.translation_policy
		performance.original_horizontal = avatar.horizontal_motion_enabled
		avatar.begin_pose_blend()
		avatar.translation_policy = "shared_world"
		avatar.horizontal_motion_enabled = false
		avatar.set_motion(SEATED_SOLO if seated else STANDING_SOLO, false, false)
		_start_speech_activity("solo_masturbate", id, performance)


func _start_speech_activity(kind: String, id: int, performance: ActorPresentation) -> void:
	_speech_serial += 1
	performance.speech_uid = "resident:%d:%d" % [id, _speech_serial]
	if kind == "remote_pulse":
		pulse_started.emit(kind,id,performance.speech_uid)
	else:
		speech_activity_started.emit(kind, id, performance.speech_uid)


func _end_speech_activity(performance: ActorPresentation) -> void:
	if not performance.speech_uid.is_empty():
		speech_activity_ended.emit(performance.speech_uid)
		performance.speech_uid = ""


func play_endure_reaction(resident: int) -> void:
	# The hold and facial pulse are also the entry point for a future dedicated endure clip.
	var performance := _performances[resident]
	var avatar := performance.avatar
	if _home.autonomous_is_occupying_furniture(resident):
		performance.seat_hips = avatar._daily_bone_world("Hips")
		return
	performance.seat_hips = Vector3.INF
	if avatar.motion_resource != HOME.IDLE.resource_path:
		avatar.begin_pose_blend()
		avatar.set_motion(HOME.IDLE.resource_path, false, false)


func _sample_endure(actor: DESIRE.ActorState, performance: ActorPresentation, delta: float) -> void:
	var avatar := performance.avatar
	if not is_instance_valid(avatar):
		return
	avatar.sample_time(avatar.time)
	if performance.seat_hips.is_finite():
		avatar.character.global_position += performance.seat_hips - avatar._daily_bone_world("Hips")
		avatar.skeleton.force_update_all_bone_transforms()
	avatar.apply_pose_blend(delta)
	var fraction := clampf(1.0 - actor.state_timer / DESIRE.ENDURE_TIME, 0.0, 1.0)
	var pulse := sin(PI * fraction)
	if actor.remote_reaction:
		# Nudge both knees inward on the sampled pose while keeping the ankles planted.
		var rig := avatar.skeleton
		var bones := avatar.semantic_bones
		var down := (rig.global_basis.inverse() * Vector3.DOWN).normalized()
		var center := rig.get_bone_global_pose(avatar.pelvis).origin
		for side in ["Left", "Right"]:
			var hip := rig.get_bone_global_pose(bones[side + "UpperLeg"]).origin
			var knee := rig.get_bone_global_pose(bones[side + "LowerLeg"]).origin
			var inward := (center - hip).slide(down).normalized()
			var amount := pulse * (0.04 + 0.005 * sin(9.0 * TAU * fraction))
			avatar._place_seated_foot(side, Vector3.ZERO, down, knee - hip + inward * amount)
	_overlay_face(avatar, 0.34 * pulse, 0.26 * pulse)


func _sample_solo(performance: ActorPresentation, delta: float) -> void:
	var avatar := performance.avatar
	if not is_instance_valid(avatar):
		return
	avatar.sample_time(fposmod(avatar.time + delta, avatar.duration))
	if performance.seat_hips.is_finite():
		avatar.character.global_position += performance.seat_hips - avatar._daily_bone_world("Hips")
	avatar.apply_pose_blend(delta)
	_overlay_face(avatar, 0.25, 0.0)


func _overlay_face(avatar: MOTION, blush: float, wince: float) -> void:
	if avatar.expression_driver == null:
		return
	var weights := avatar.expression_driver.get_last_weights()
	weights["blush"] = maxf(float(weights.get("blush", 0.0)), blush)
	weights["wince"] = maxf(float(weights.get("wince", 0.0)), wince)
	avatar.expression_driver.apply_weights(weights)


func _step_approach(id: int, performance: ActorPresentation, master: Dictionary, delta: float) -> void:
	var target: Vector3 = master.get("approach", Vector3.INF)
	if not target.is_finite():
		return
	if master.get("available", false) and (not performance.destination.is_finite() or performance.destination.distance_to(target) > INVITE_RETARGET_DISTANCE):
		performance.destination = target
		_home.set_autonomous_destination(id, target)
	if _home.step_autonomous_walk(id, delta):
		if not desire.actors[str(id)].invitation_reached:
			desire.mark_player_reached(str(id))
			_start_speech_activity("approach_player", id, performance)
		_home.face_autonomous_target(id, master.position, delta)


func _start_pair(actor: DESIRE.ActorState, roster: Dictionary) -> void:
	var first := int(actor.actor_id)
	var second := int(actor.partner_id)
	var anchor_id := actor.anchor_id
	if not _performances.has(first) or not _performances.has(second) or not _h.reserve_autonomous_anchor(anchor_id, [first, second]):
		if _performances.has(first):
			speech_bug_cue.emit("bug_interrupted", first, "")
		interrupt_actor(first)
		return
	var pair := Pair.new()
	pair.first = first
	pair.second = second
	_pairs[anchor_id] = pair
	var point := _h.autonomous_anchor_point(anchor_id)
	var approach := (point - (Vector3(roster[first].position) + Vector3(roster[second].position)) * 0.5).slide(Vector3.UP)
	var spacing := Vector3.UP.cross(approach.normalized()) * APPROACH_SPACING
	if spacing.is_zero_approx():
		spacing = Vector3.RIGHT * APPROACH_SPACING
	var access := _home.autonomous_water_access(_h.catalog.get_anchor(anchor_id))
	_home.set_autonomous_destination(first, point - spacing, access)
	_home.set_autonomous_destination(second, point + spacing, access)


func _step_pair(anchor_id: String, pair: Pair, roster: Dictionary, delta: float) -> void:
	var actor: DESIRE.ActorState = desire.actors.get(str(pair.first))
	if actor == null or not desire.reservations.has(anchor_id) or not roster.has(pair.first) or not roster.has(pair.second):
		if roster.has(pair.first) and not roster.has(pair.second):
			speech_bug_cue.emit("bug_target_lost", pair.first, "")
		elif roster.has(pair.second) and not roster.has(pair.first):
			speech_bug_cue.emit("bug_target_lost", pair.second, "")
		interrupt_actor(pair.first)
		return
	if pair.staged:
		if not _h.is_autonomous_group(anchor_id):
			interrupt_actor(pair.first)
		elif actor.state == DESIRE.State.PAIR_WALK_TO_ANCHOR and _h.is_autonomous_group_ready(anchor_id):
			desire.start_paired(actor.actor_id)
		return
	var first_arrived := _home.step_autonomous_walk(pair.first, delta)
	var second_arrived := _home.step_autonomous_walk(pair.second, delta)
	if first_arrived and second_arrived:
		pair.staged = _h.start_autonomous_paired_h(anchor_id, roster[pair.first], roster[pair.second])
		if not pair.staged:
			speech_bug_cue.emit("bug_interrupted", pair.first, "")
			interrupt_actor(pair.first)


func interrupt_actor(id: int) -> void:
	var actor: DESIRE.ActorState = desire.actors.get(str(id))
	if actor == null:
		return
	var anchor_id := actor.anchor_id
	var partner := int(actor.partner_id)
	desire.interrupt(actor.actor_id)
	if not anchor_id.is_empty():
		_end_pair(anchor_id)
	if partner != 0:
		_end_performance(partner)
	_end_performance(id)


func _end_pair(anchor_id: String) -> void:
	_pairs.erase(anchor_id)
	if is_instance_valid(_h):
		_h.stop_autonomous_group(anchor_id)


func _end_performance(id: int) -> void:
	var performance: ActorPresentation = _performances.get(id)
	if performance == null:
		return
	_performances.erase(id)
	_end_speech_activity(performance)
	_restore_motion_policy(performance)
	if is_instance_valid(_home):
		_home.end_autonomous_control(id, HOME.CONTROL_AUTONOMOUS)


func _restore_motion_policy(performance: ActorPresentation) -> void:
	if not performance.original_policy.is_empty() and is_instance_valid(performance.avatar):
		performance.avatar.translation_policy = performance.original_policy
		performance.avatar.horizontal_motion_enabled = performance.original_horizontal
	performance.original_policy = ""


func _interrupt_all() -> void:
	for id: String in desire.actors.keys():
		interrupt_actor(int(id))


func _on_tactile_held(id: int, delta: float) -> void:
	desire.apply_tactile_boost(str(id), delta)


func _on_assignment(active: bool) -> void:
	if active:
		_interrupt_all()


func _on_manual_performance(anchor_id: String, ids: Array) -> void:
	if _pairs.has(anchor_id):
		interrupt_actor(_pairs[anchor_id].first)
	for id: int in ids:
		interrupt_actor(id)


func _on_stage_stopped(anchor_id: String) -> void:
	if _pairs.has(anchor_id):
		interrupt_actor(_pairs[anchor_id].first)


func _on_phase_changed(_old_phase: int, next: int, _day: int) -> void:
	if next == PHASE.Phase.BATTLE:
		_interrupt_all()


func _on_transaction(operation: StringName, result: Dictionary) -> void:
	if not result.ok or operation not in [&"start_new_run", &"advance_to_next_day"]:
		return
	_interrupt_all()
	if operation == &"start_new_run":
		desire = DESIRE.new()
		desire.pair_walk_timed_out.connect(_on_pair_walk_timed_out)
		_identity.clear()


func _on_pair_walk_timed_out(actor_id: String, _partner_id: String) -> void:
	if actor_id.is_valid_int():
		speech_bug_cue.emit("bug_path_stuck", int(actor_id), "")


func _exit_tree() -> void:
	_interrupt_all()
