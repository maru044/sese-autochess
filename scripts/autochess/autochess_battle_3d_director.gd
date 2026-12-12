class_name AutochessBattle3DDirector
extends Node3D

signal post_battle_roster_ready(roster: Dictionary)
signal tactile_pause_ended

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const BATTLE_VFX := preload("res://scripts/autochess/autochess_battle_vfx.gd")
const ROSTER_FX := preload("res://scripts/autochess/autochess_battle_vfx_plan.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const WEAPON := preload("res://scripts/autochess/autochess_weapon_attachment.gd")
const EXECUTION := preload("res://scripts/autochess/autochess_battle_execution.gd")
const EXECUTION_RETURN_TIME := 0.32
const STATS := preload("res://scripts/autochess/autochess_battle_stats.gd")
const STATS_PANEL := preload("res://scripts/autochess/autochess_battle_stats_panel.gd")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const WALK := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A05.tres")
const MELEE := preload("res://assets/animations/koikatsu_battle/kk_battle_dual_blades_1_00_attack_00.tres")
const BOW := preload("res://assets/animations/koikatsu_battle/kk_battle_bow_00_attack_00.tres")
const AURA := preload("res://assets/animations/koikatsu_battle/kk_battle_aura_00_attack_00.tres")
const DOWN := preload("res://assets/animations/koikatsu_battle/kk_battle_aura_05_down_00.tres")

const RUN := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A06.tres")

const WALK_SPEED := HOME.WALK_SPEED
const PHASE_STEP_SPEED := 2.70
const ACTION_BEAT := 6.5
const LAUNCH_TIME := 1.9
const IMPACT_TIME := 2.65
const POSE_INTERVAL := 1.0 / 30.0
const NEAR_ACTION_DISTANCE := 7.5
const ALLY := Color("#58dcff")
const ENEMY := Color("#ff6385")
const BG := Color("#142434")
const HEALTH := Color("#6fe3b3")
const SHIELD := Color("#74bfff")
const TEMPO := Color("#ffe391")
const DOT := Color("#f19be8")
const AOE := Color("#c697ff")

enum State { INACTIVE, LOADING, AWAITING_NEXT_TICK, MOVING, ACTING, EXECUTION_RESOLVE, REPORT }


const EXHIBIT := preload("res://scripts/autochess/autochess_actor_exhibit.gd")

class Fighter:
	var exhibit: EXHIBIT
	var id := 0
	var character: StringName
	var allied := true
	var anchor: Node3D
	var avatar: MOTION
	var weapon: WEAPON
	var status: Node3D
	var hp: MeshInstance3D
	var shield: MeshInstance3D
	var cd: Label3D
	var fall_elapsed := -1.0
	var fall_duration := 0.0
	var downed := false
	var floor_y := 0.0
	var board_contact: EXECUTION.CONTACT
	var settle_gap := 0.0
	var settle_elapsed := 0.0
	var action_duration := 0.0
	var status_height := 2.0
	var basic_index := 0
	var basic_clips: Array[Animation] = []
	var skill_clip: Animation
	var guard_clip: Animation
	var down_clip: Animation
	var projectile_style := "none"
	var vfx_tint := ALLY
	var guard_skill := false
	var skill_has_strike := true
	var idle_time := 0.0
	var pose_group := 0
	var pose_slot := -1
	var pose_was_visible := false
	var pending_pose := -1.0
	var pose_priority := false
	var force_pose := false


class MovePlayback:
	var fighter: Fighter
	var points := PackedVector3Array()
	var distances := PackedFloat64Array()
	var duration := 0.0
	var segment := 1
	var phase_step := false
	var arrived := false
	var speed := WALK_SPEED
	var last_trail: Vector3


var state := State.INACTIVE
var auto_play := false
var preview := false
var pose_scheduling_enabled := true
var post_battle_roster: Dictionary = {}
var _shop: SHOP
var _phase: DAY
var _home: HOME
var _board: BOARD
var _courtyard: COURTYARD
var _engine := ENGINE.new()
var _day_index := 0
var _execution := EXECUTION.new()
var _execution_jobs: Array[Dictionary] = []
var _execution_solos: Array[int] = []
var _execution_pair: Dictionary = {}
var _recovery_transport: Dictionary = {}
var _held_carry: Vector2i
var _execution_banner: PanelContainer
var _execution_text: Label
var _fighters: Dictionary = {}
var f_ui_blocked: Callable
var _initial: Array[Dictionary] = []
var _tick_script: Dictionary = {}
var showcase_enabled := not OS.get_cmdline_user_args().has("--battle-vfx-stock")
var roster_vfx_enabled := not OS.get_cmdline_user_args().has("--battle-vfx-samples-only")
var _showcase_queue: Array[Dictionary] = []
var _showcase_arrows: Array[Dictionary] = []
var _showcase_areas: Array[Dictionary] = []
var _roster_timeline: Array[Dictionary] = []
var _roster_results: Array[Dictionary] = []
var _roster_healed := {}
var _roster_ward_contacts := {}
var _age := 0.0
var _trail_time := 0.0
var _movements: Array[MovePlayback] = []
var _move_duration := 0.0
var _action_duration := ACTION_BEAT
var _launched := false
var _impacted := false
var _pose_clock := 0.0
var _pose_frame_group := 0
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _changed_mouse_mode := false
var _effects: BATTLE_VFX
var _motion_cache: Dictionary = {}
var _stats: STATS
var _stats_panel: STATS_PANEL
var _hud: PanelContainer
var _summary: Label
var _next: Button
var _auto: Button
var _pose_toggle: Button
var _report: PanelContainer
var _report_text: Label
var _bar_mesh := QuadMesh.new()
var _materials: Dictionary = {}


func bind(shop: SHOP, day_phase: DAY, home: HOME, board_view: BOARD, courtyard: COURTYARD) -> void:
	_shop = shop
	_phase = day_phase
	_home = home
	_board = board_view
	_courtyard = courtyard
	_build_hud()
	_phase.phase_changed.connect(_on_phase_changed)
	_shop.transaction_finished.connect(_on_run_transaction)
	_phase.battle_exit_guard = _can_exit_battle
	if _phase.get_phase() == DAY.Phase.BATTLE:
		_start_battle()


func set_top_right_hud(control: Control) -> void:
	if _stats_panel != null:
		_stats_panel.set_top_avoid_control(control)


func collect_tactile_targets(into: Dictionary) -> void:
	if state != State.AWAITING_NEXT_TICK:
		return
	for fighter: Fighter in _fighters.values():
		if is_instance_valid(fighter.avatar) and not fighter.avatar.get_meta("f_exhibit_active", false) and is_tactile_target(fighter.avatar, fighter.id):
			into[fighter.avatar] = [self, fighter.id]


func is_tactile_target(avatar: MOTION, id: int) -> bool:
	var fighter: Fighter = _fighters.get(id)
	return (state == State.AWAITING_NEXT_TICK and fighter != null and fighter.avatar == avatar
		and not fighter.downed and fighter.fall_elapsed < 0.0 and avatar.is_visible_in_tree())


func collect_f_interaction_units() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state != State.AWAITING_NEXT_TICK:
		return result
	for unit: Dictionary in _engine.get_units():
		var fighter: Fighter = _fighters.get(unit.id)
		if not unit.alive or fighter == null or not is_instance_valid(fighter.avatar) or not is_tactile_target(fighter.avatar, fighter.id):
			continue
		result.append({"instance_id": fighter.id, "char_id": fighter.character, "star": int(unit.star),
			"faction": "ally" if fighter.allied else "enemy", "position": fighter.anchor.global_position,
			"identity": fighter.avatar.get_instance_id(), "stats": unit})
	return result


func start_board_exhibit(id: int, duration: float) -> bool:
	var fighter: Fighter = _fighters.get(id)
	if fighter == null or not is_instance_valid(fighter.avatar) or not is_tactile_target(fighter.avatar, id):
		return false
	if fighter.exhibit == null:
		fighter.exhibit = EXHIBIT.new()
	fighter.pending_pose = -1.0
	return fighter.exhibit.start(fighter.avatar, duration)


func _end_board_exhibits() -> void:
	for fighter: Fighter in _fighters.values():
		if fighter.exhibit != null:
			fighter.exhibit.stop()
			fighter.exhibit = null


func next_tick() -> bool:
	if state != State.AWAITING_NEXT_TICK:
		return false
	tactile_pause_ended.emit()
	_end_board_exhibits()
	_tick_script = _engine.step_tick()
	if _reading_enabled():
		_effects.showcase.reading.sync(_fighters,_tick_script,true)
	_age = 0.0
	_trail_time = 0.0
	_launched = false
	_impacted = false
	_prepare_moves()
	if _movements.is_empty():
		_begin_actions()
	else:
		state = State.MOVING
	_update_hud()
	return true


func set_pose_scheduling(enabled: bool) -> void:
	if pose_scheduling_enabled == enabled:
		return
	if not enabled:
		_flush_poses()
	pose_scheduling_enabled = enabled
	for fighter: Fighter in _fighters.values():
		if fighter.avatar != null:
			fighter.idle_time = fighter.avatar.time
		fighter.pose_slot = -1
		fighter.pose_was_visible = false
		fighter.pending_pose = -1.0
		fighter.force_pose = false
	if _pose_toggle != null:
		_pose_toggle.text = _pose_toggle_text()


func _pose_toggle_text() -> String:
	return "姿态分帧 %s [F4]" % ("开" if pose_scheduling_enabled else "关")


func resolve_remaining() -> void:
	if state == State.INACTIVE or state == State.REPORT:
		return
	tactile_pause_ended.emit()
	_end_board_exhibits()
	_stats.ingest_tick(_tick_script)
	while not _engine.finished:
		_stats.ingest_tick(_engine.step_tick())
	_tick_script = _engine.get_battle_status()
	_clear_execution()
	_effects.clear()
	_apply_results(_tick_script, true)
	_show_report()


func enter_rest() -> void:
	if _phase.get_phase() != DAY.Phase.BATTLE:
		return
	resolve_remaining()
	if state != State.REPORT or not _settle().ok:
		return
	_phase.set_phase(DAY.Phase.POST_BATTLE_REST)


func is_capture_ready(shot: int) -> bool:
	if state in [State.INACTIVE, State.REPORT]:
		return true
	if preview and not _preview_has_skill():
		return false
	if _engine.tick > 0 and state == State.AWAITING_NEXT_TICK:
		return true
	var cue := LAUNCH_TIME + 0.25 if shot == 0 else IMPACT_TIME + 0.15
	return state == State.ACTING and _age >= cue


func _preview_has_skill() -> bool:
	return _engine.tick >= 3 or _tick_script.get("actions", []).any(func(action: Dictionary) -> bool: return action.kind == &"skill")


func _on_phase_changed(old: int, next: int, _day: int) -> void:
	if next == DAY.Phase.BATTLE:
		_start_battle()
	elif old == DAY.Phase.BATTLE:
		if state != State.INACTIVE and _shop.battle_roster_locked:
			resolve_remaining()
			_settle()
		if next == DAY.Phase.POST_BATTLE_REST and state == State.REPORT:
			_publish_recovery_roster()
		_cleanup()
	if next == DAY.Phase.MORNING_SHOP:
		post_battle_roster.clear()


func _on_run_transaction(operation: StringName, result: Dictionary) -> void:
	if result.ok and operation in [&"start_new_run", &"advance_to_next_day"]:
		post_battle_roster.clear()


func _can_exit_battle() -> bool:
	return state in [State.INACTIVE, State.REPORT]


func _start_battle() -> void:
	post_battle_roster.clear()
	_execution.reset()
	_recovery_transport.clear()
	_held_carry = Vector2i.ZERO
	_day_index = _shop.day
	var enemies := _board.get_enemy_wave()
	var ai := _board.get_ai_opponent()
	_engine.enemy_stat_multiplier = ai.get_stat_multiplier() if ai != null else 1.0
	var battle_seed := 140 if preview else -1
	if ai != null:
		battle_seed = hash([_shop._rng.seed, _day_index, &"autochess_pve_v1"])
	if enemies.is_empty() or not _engine.start_battle(_shop.board, enemies, battle_seed, _shop.gold):
		push_error("Could not start PVE battle: " + _engine.last_error)
		return
	_shop.battle_roster_locked = true
	if ai != null:
		ai.record_player_opening(_day_index, _shop.board)
	_home.complete_board_arrivals_immediately()
	_home.take_board_actors_for_battle(true)
	for unit in _shop.board:
		_board.set_unit_arrived_on_board(int(unit.instance_id), true)
	_initial = _engine.get_units()
	_stats.reset(_initial, _engine._catalog)
	_stats_panel.begin(_stats)
	_tick_script = _engine.get_battle_status()
	_effects = BATTLE_VFX.new()
	add_child(_effects)
	auto_play = false
	_pose_clock = 0.0
	_pose_frame_group = 0
	state = State.LOADING
	_phase.advance_availability_changed.emit()
	_hud.show()
	_update_hud()
	if DisplayServer.get_name() != "headless":
		_saved_mouse_mode = Input.mouse_mode
		_changed_mouse_mode = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	if state == State.INACTIVE:
		return
	WEAPON.update_pulse()
	if pose_scheduling_enabled:
		_pose_clock += delta
		_pose_frame_group = 1 - _pose_frame_group
	if state == State.LOADING:
		_prepare_roster()
	else:
		advance_playback(delta)
	_sample_idle(delta)
	if pose_scheduling_enabled:
		_flush_poses()
	_update_status_facing()


func advance_playback(delta: float) -> void:
	if not is_finite(delta) or delta < 0.0:
		return
	_update_falls(delta)
	if state == State.EXECUTION_RESOLVE:
		_step_execution(delta)
		return
	if state not in [State.MOVING, State.ACTING]:
		return
	var remaining := delta
	if state == State.MOVING:
		var move_time := minf(remaining, _move_duration - _age)
		_age += move_time
		_play_moves(_age, move_time)
		if _age < _move_duration:
			return
		remaining -= move_time
		_begin_actions()
	_age += remaining
	for action in _tick_script.actions:
		var fighter: Fighter = _fighters[action.unit_id]
		if fighter.avatar != null and fighter.avatar.motion_resource != IDLE.resource_path:
			var duration := fighter.action_duration
			var pose := minf(duration, _age * maxf(1.0, duration / ACTION_BEAT))
			_sample_pose(fighter, pose, true)
			if pose >= duration:
				_motion(fighter, IDLE)
	if not _showcase_queue.is_empty():
		_advance_showcase()
	if not _roster_timeline.is_empty():
		_advance_roster()
	if not _launched and _age >= LAUNCH_TIME:
		_launched = true
		_launch_effects()
	if not _impacted and _age >= IMPACT_TIME:
		_impacted = true
		_show_impact()
	if _age >= _action_duration:
		_finish_tick()


func _prepare_roster() -> void:
	for unit in _initial:
		if _fighters.has(unit.id):
			continue
		var resident_id := int(unit.id) if unit.side == &"player" else HOME.enemy_visitor_id(int(unit.id))
		var actor := _home.get_battle_actor(resident_id)
		if actor.is_empty() and not (_home.headless_logic_only or _home.has_battle_actor_failed(resident_id)):
			continue
		_add_fighter(unit, actor)
	if _fighters.size() != _initial.size():
		return
	if _engine.finished:
		_show_report()
	else:
		state = State.AWAITING_NEXT_TICK
		_update_hud()
		if preview or auto_play:
			next_tick()


func _add_fighter(unit: Dictionary, resident: Dictionary) -> void:
	var fighter := Fighter.new()
	fighter.id = int(unit.id)
	fighter.character = StringName(unit.char_id)
	fighter.allied = unit.side == &"player"
	var profile := _shop.get_unit_motion(unit.char_id)
	_load_fighter_motions(fighter, profile, _shop.get_unit_skill(unit.char_id))
	if resident.is_empty():
		fighter.anchor = Node3D.new()
		add_child(fighter.anchor)
	else:
		fighter.anchor = resident.anchor
		fighter.avatar = resident.avatar
	if fighter.avatar != null:
		fighter.weapon = resident.get("weapon")
		if fighter.weapon == null:
			fighter.weapon = WEAPON.new()
		var palette := WEAPON.ALLY_THEME if fighter.allied else WEAPON.ENEMY_THEME
		fighter.weapon.equip(fighter.avatar, StringName(profile.get("weapon_group", "")), palette, int(unit.star))
		fighter.status_height = clampf(fighter.avatar.target_height * 1.90 + 0.34, 1.8, 2.3)
		fighter.idle_time = fighter.avatar.time
	fighter.pose_group = _fighters.size() % 2
	_fighters[fighter.id] = fighter
	_position(fighter, _world(unit.cell))
	fighter.floor_y = fighter.anchor.global_position.y
	_face(fighter, _world(Vector2i(unit.cell.x, 9 if fighter.allied else 0)))
	_add_status(fighter)
	_set_bars(fighter, unit)
	if (_roster_owns_id(fighter.id) or (showcase_enabled and fighter.character == &"noelle")) and float(unit.shield) > 0.0 and _effects != null:
		var ward_kit := {} if fighter.character == &"noelle" else ROSTER_FX.role(fighter.character)
		_effects.showcase.give_ward(fighter.id, fighter.anchor, float(unit.shield)/(float(unit.max_hp)*ENGINE.SHIELD_CAP), false, ward_kit)


func _load_fighter_motions(fighter: Fighter, profile: Dictionary, skill: Dictionary) -> void:
	fighter.vfx_tint = ALLY if fighter.allied else ENEMY
	if profile.is_empty():
		return
	for path in profile.basic_clips:
		fighter.basic_clips.append(_load_clip(path))
	fighter.skill_clip = _load_clip(profile.skill_clip)
	fighter.guard_clip = _load_clip(profile.guard_clip)
	fighter.down_clip = _load_clip(profile.down_clip)
	fighter.projectile_style = profile.projectile_style
	fighter.vfx_tint = Color(profile.vfx_tint)
	var params: Dictionary = skill.get("parameters", {})
	fighter.skill_has_strike = float(params.get("hit", 0.0)) > 0.0 and not params.has("delay_ticks") and skill.get("archetype") != "summon_turret"
	var self_shield := params.has("self_shield") or (params.has("shield") and int(params.get("targets", 0)) == 1)
	fighter.guard_skill = self_shield and not fighter.skill_has_strike and not params.has("knockback")


func _load_clip(path: String) -> Animation:
	if not _motion_cache.has(path):
		var clip := load(path) as Animation
		if not CATALOG.is_valid_motion_clip(clip):
			push_error("Invalid battle motion " + path)
			return null
		_motion_cache[path] = clip
	return _motion_cache[path]


func _select_action_clip(fighter: Fighter, action: Dictionary) -> Animation:
	var clip: Animation
	if action.kind == &"basic":
		if not fighter.basic_clips.is_empty():
			clip = fighter.basic_clips[fighter.basic_index]
			fighter.basic_index = (fighter.basic_index + 1) % fighter.basic_clips.size()
	else:
		clip = fighter.guard_clip if fighter.guard_skill else fighter.skill_clip
	if clip != null:
		return clip
	match action.class_id:
		"sniper": return BOW
		"caster", "support": return AURA
	return MELEE


func _start_fall(fighter: Fighter, snap := false, pack := "death_yixuan_clean") -> void:
	fighter.status.hide()
	if snap or fighter.avatar == null:
		_start_breathing(fighter, false)
		return
	fighter.fall_elapsed = 0.0
	fighter.fall_duration = EXECUTION.duration(pack)
	_prepare_board_contact(fighter)
	_switch_presentation(fighter, EXECUTION.path(pack), false, false)
	fighter.avatar.apply_pose_blend(0.0)
	EXECUTION.fit_board_pose(fighter.floor_y, fighter.anchor, fighter.board_contact)


func _start_breathing(fighter: Fighter, preserve_position := true) -> void:
	fighter.fall_elapsed = 0.0
	fighter.fall_duration = 0.0
	fighter.downed = true
	fighter.status.hide()
	if fighter.avatar == null:
		return
	_prepare_board_contact(fighter)
	fighter.settle_elapsed = 0.0
	fighter.settle_gap = _current_board_gap(fighter) if preserve_position else 0.0
	var hips := fighter.avatar._daily_bone_world("Hips")
	_switch_presentation(fighter, EXECUTION.path(EXECUTION.BREATHING), false, false, 0.30)
	if preserve_position:
		_preserve_presentation_hips(fighter, hips)
	_fit_breathing(fighter, 0.0)


func _prepare_board_contact(fighter: Fighter) -> void:
	if fighter.avatar != null and fighter.board_contact == null:
		fighter.board_contact = EXECUTION.CONTACT.new(fighter.avatar)


func _current_board_gap(fighter: Fighter) -> float:
	if fighter.board_contact == null:
		return 0.0
	return maxf(0.0, fighter.board_contact.lowest_y() - fighter.floor_y - EXECUTION.BOARD_CLEARANCE)


func _fit_breathing(fighter: Fighter, delta: float) -> void:
	fighter.settle_elapsed += delta
	var gap := fighter.settle_gap * (1.0 - smoothstep(0.0, EXECUTION.ALIGN_TIME, fighter.settle_elapsed))
	EXECUTION.fit_board_pose(fighter.floor_y, fighter.anchor, fighter.board_contact, null, null, gap)


func _switch_presentation(fighter: Fighter, path: String, shared: bool, horizontal: bool, blend := 0.18) -> void:
	fighter.pending_pose = -1.0
	fighter.force_pose = false
	EXECUTION.switch_pose(fighter.avatar, path, shared, horizontal, blend)
	fighter.avatar.sample_time(0.0)


func _preserve_presentation_hips(fighter: Fighter, hips: Vector3) -> void:
	var correction := (hips - fighter.avatar._daily_bone_world("Hips")).slide(Vector3.UP)
	fighter.anchor.global_position += correction
	fighter.avatar.rebase_pose_blend(correction)
	fighter.avatar.apply_pose_blend(0.0)


func _sample_presentation(fighter: Fighter, time: float, delta: float) -> void:
	if fighter.avatar != null:
		fighter.avatar.sample_time(time)
		fighter.avatar.apply_pose_blend(delta)


func _prepare_moves() -> void:
	_movements.clear()
	_move_duration = 0.0
	for move in _tick_script.moves:
		var playback := MovePlayback.new()
		playback.fighter = _fighters[move.unit_id]
		playback.phase_step = move.phase_step
		playback.points.append(_world(move.from))
		playback.distances.append(0.0)
		var length := 0.0
		for cell in move.path:
			var point := _world(cell)
			var segment_length := playback.points[-1].distance_to(point)
			if segment_length > 0.0:
				length += segment_length
				playback.points.append(point)
				playback.distances.append(length)
		if length == 0.0:
			continue
		playback.speed = PHASE_STEP_SPEED if playback.phase_step else WALK_SPEED
		playback.duration = length / playback.speed
		playback.last_trail = playback.points[0]
		_move_duration = maxf(_move_duration, playback.duration)
		_movements.append(playback)
		_motion(playback.fighter, RUN if playback.phase_step else WALK)


func _play_moves(elapsed: float, delta: float) -> void:
	var trace := elapsed >= _trail_time
	if trace:
		_trail_time = elapsed + 0.10
	for playback in _movements:
		if playback.arrived:
			continue
		var fighter := playback.fighter
		var distance := elapsed * playback.speed
		while playback.segment < playback.points.size() - 1 and distance >= playback.distances[playback.segment]:
			playback.segment += 1
		var from := playback.points[playback.segment - 1]
		var to := playback.points[playback.segment]
		var segment_start := playback.distances[playback.segment - 1]
		var segment_length := playback.distances[playback.segment] - segment_start
		var target := from.lerp(to, clampf((distance - segment_start) / segment_length, 0.0, 1.0))
		var travel := target - fighter.anchor.global_position
		fighter.anchor.global_rotation.y = MOTION.travel_yaw(fighter.anchor.global_rotation.y, travel, delta, 9.0)
		_position(fighter, target)
		if elapsed >= playback.duration:
			playback.arrived = true
			if playback.phase_step:
				_effects.dash_ribbon(playback.last_trail, playback.points[-1], fighter.vfx_tint)
			_motion(fighter, IDLE)
			continue
		if fighter.avatar != null:
			_sample_pose(fighter, fmod(elapsed, fighter.avatar.duration))
		if playback.phase_step and trace:
			var point := fighter.anchor.global_position
			if _effects.dash_ribbon(playback.last_trail, point, fighter.vfx_tint) != null:
				playback.last_trail = point


func _begin_actions() -> void:
	state = State.ACTING
	_age = 0.0
	for event in _tick_script.get("buffs", []):
		if event.kind == &"blink":
			var fighter: Fighter = _fighters[event.source_id]
			if not _roster_owns_id(fighter.id):
				_effects.dash_ribbon(_world(event.from), _world(event.cell), fighter.vfx_tint)
			_position(fighter, _world(event.cell))
			if not _roster_owns_id(fighter.id):
				_effects.impact_ring(fighter.anchor.global_position, fighter.vfx_tint, 0.53)
	var longest := 0.0
	for action in _tick_script.actions:
		var source: Fighter = _fighters[action.unit_id]
		var target: Fighter = _fighters[action.target_id]
		_face(source, target.anchor.global_position)
		var clip := _select_action_clip(source, action)
		source.action_duration = clip.length
		_motion(source, clip)
		longest = maxf(longest, minf(clip.length, ACTION_BEAT))
	var has_cues := ["actions", "damages", "heals", "shields", "buffs", "summons"].any(func(key: String) -> bool:
		return not _tick_script.get(key, []).is_empty())
	_action_duration = maxf(IMPACT_TIME + 0.5, longest) if has_cues else 0.35
	_queue_showcase()
	_queue_roster()


func _launch_effects() -> void:
	for action in _tick_script.actions:
		var source: Fighter = _fighters[action.unit_id]
		var target: Fighter = _fighters[action.target_id]
		var start := source.anchor.global_position
		var finish := target.anchor.global_position
		var tint := source.vfx_tint
		if action.kind == &"skill":
			_float_text(start + Vector3.UP * (source.status_height + 0.20), action.skill_name, tint, 1.45)
			if not source.skill_has_strike:
				continue
			if action.get("skill_archetype") == "line_cleave" and not action.get("delayed", false) and not _roster_owns_id(source.id):
				_effects.cleave_beam(start, finish, tint)
		if _roster_owns_id(source.id) or (showcase_enabled and source.character == &"yoimiya" and action.kind == &"basic"):
			continue
		if source.projectile_style == "none":
			_effects.slash_arc(start, finish, tint)
		else:
			_effects.projectile(source.projectile_style, start, finish, tint)
	for event in _tick_script.get("summons", []):
		if event.kind == &"fire" and _fighters.has(event.target_id) and not _roster_owns_id(event.get("source_id",0)):
			var target: Fighter = _fighters[event.target_id]
			var marker := _effects.get_turret(event.id)
			var start: Vector3 = marker.global_position if marker != null else _world(event.cell)
			var tint := _fighter_tint(event.get("source_id", 0), ALLY if event.side == &"player" else ENEMY)
			_effects.projectile("orb", start, target.anchor.global_position, tint)


func _queue_showcase() -> void:
	_showcase_queue.clear()
	_showcase_arrows.clear()
	_showcase_areas.clear()
	if not showcase_enabled or _effects == null:
		return
	var damage: Array = _tick_script.get("damages", [])
	for action: Dictionary in _tick_script.get("actions", []):
		var source: Fighter = _fighters.get(action.unit_id)
		if source == null or source.character != &"yoimiya" or action.kind != &"basic":
			continue
		var target: Fighter = _fighters.get(action.target_id)
		if target == null:
			continue
		var index := 0
		for hit: Dictionary in damage:
			if hit.source_id != source.id or hit.target_id != target.id or hit.kind != &"basic":
				continue
			if hit.get("vfx_bypass", false) or hit.get("vfx_redirected", false):
				continue
			var cue := {"event": hit, "source": source, "target": target, "index": index, "point": Vector3.ZERO}
			_showcase_arrows.append(cue)
			var distance := source.anchor.global_position.distance_to(target.anchor.global_position)
			var duration := clampf(0.32 + distance * 0.045 - float(index) * 0.11, 0.29, 0.65)
			_showcase_queue.append({"kind": &"fire", "at": IMPACT_TIME-duration, "cue": cue})
			index += 1
	for event: Dictionary in _tick_script.get("buffs", []):
		if event.kind != &"aoe" or event.get("vfx_cells", []).is_empty():
			continue
		var caster: Fighter = _fighters.get(event.source_id)
		if caster == null or caster.character != &"nicole":
			continue
		var id := int(_tick_script.tick)*1000 + _showcase_areas.size()
		var area := {"id": id, "event": event, "enemy": not caster.allied}
		_showcase_areas.append(area)
		_showcase_queue.append({"kind": &"area", "at": IMPACT_TIME-0.56, "cue": area})
	var singers := {}
	for heal: Dictionary in _tick_script.get("heals", []):
		if heal.get("vfx_kind") != &"cast":
			continue
		var source: Fighter = _fighters.get(heal.source_id)
		var target: Fighter = _fighters.get(heal.target_id)
		if source == null or target == null or source.character != &"barbara":
			continue
		if not singers.has(source.id):
			singers[source.id] = {"source": source, "receivers": []}
		if float(heal.amount) > 0.0 and source.id != target.id:
			singers[source.id].receivers.append({"target": target, "amount": heal.amount})
	for cue: Dictionary in singers.values():
		cue.receivers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.amount) > float(b.amount))
		_showcase_queue.append({"kind": &"song", "at": IMPACT_TIME-0.57, "cue": cue})
	_showcase_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.at) < float(b.at))


func _advance_showcase() -> void:
	while not _showcase_queue.is_empty() and float(_showcase_queue[0].at) <= _age:
		var sample: Dictionary = _showcase_queue.pop_front()
		var cue: Dictionary = sample.cue
		var late := maxf(0.0, _age-float(sample.at))
		match sample.kind:
			&"fire":
				var target: Fighter = cue.target
				var source: Fighter = cue.source
				var point := _showcase_bone(target, "UpperChest", 1.10)
				var fallback := source.anchor.global_position + Vector3.UP*1.10
				var aim := (point-fallback).normalized()
				var origin := _showcase_bone(source, "LeftHand", 1.11) + aim*0.09
				point = _showcase_arrow_point(cue, point, origin)
				cue.point = point
				_effects.showcase.fire_arrow(origin, point, IMPACT_TIME-float(sample.at), late, cue.index)
			&"area":
				_effects.showcase.area_preview(cue.id, cue.event.vfx_cells, _world, cue.enemy)
				if _reading_enabled():
					var caster: Fighter = _fighters.get(cue.event.source_id)
					if caster != null:
						_effects.showcase.reading.field(caster.character,cue.event,_showcase_bone(caster,"RightHand",1.04),
							_world,IMPACT_TIME-float(sample.at),late,_tick_script.tick)
			&"song":
				var source: Fighter = cue.source
				var origin := _showcase_bone(source, "RightHand", 1.16) + Vector3.UP*0.08
				if late < 0.26:
					_effects.showcase.heal_source(origin)
				for i in mini(cue.receivers.size(), 3):
					var target: Fighter = cue.receivers[i].target
					var end := _showcase_bone(target, "Chest", 1.02)
					_effects.showcase.heal_arc(origin, end, IMPACT_TIME-float(sample.at), late)


func _showcase_arrow_point(cue: Dictionary, point: Vector3, origin: Vector3) -> Vector3:
	var incoming := (origin-point).normalized()
	if incoming.length_squared() < 0.01:
		incoming = Vector3.BACK
	var hit: Dictionary = cue.event
	if _reading_enabled() and hit.has("vfx_decoy_cell"):
		return _world(hit.vfx_decoy_cell)+Vector3.UP*0.50
	if bool(hit.dodged) or bool(hit.get("decoy", false)):
		return point + incoming.cross(Vector3.UP).normalized()*0.44 - incoming*0.43
	if float(hit.absorbed) > 0.0:
		return point + incoming*BATTLE_VFX.SHOWCASE.WARD_RADIUS
	return point + Vector3.UP*float(cue.index)*0.09


func _showcase_bone(fighter: Fighter, semantic: String, height: float) -> Vector3:
	var avatar := fighter.avatar
	if is_instance_valid(avatar) and is_instance_valid(avatar.skeleton):
		var index := int(avatar.semantic_bones.get(semantic, -1))
		if index < 0 and semantic == "UpperChest":
			index = int(avatar.semantic_bones.get("Chest", -1))
		if index >= 0:
			return avatar.skeleton.to_global(avatar.skeleton.get_bone_global_pose(index).origin)
	return fighter.anchor.global_position + Vector3.UP*height


func _showcase_tags() -> Dictionary:
	if not showcase_enabled:
		return {}
	var tagged := {}
	for cue: Dictionary in _showcase_arrows:
		var hit: Dictionary = cue.event
		var source: Fighter = cue.source
		var target: Fighter = cue.target
		var torso := _showcase_bone(target, "UpperChest", 1.10)
		var origin := source.anchor.global_position + Vector3.UP*1.1
		var incoming := (origin - torso).normalized()
		var point: Vector3 = cue.point if cue.point != Vector3.ZERO else _showcase_arrow_point(cue, torso, origin)
		var blocked := float(hit.absorbed) > 0.0
		var flesh := float(hit.amount) > 0.0
		if _reading_enabled() and hit.has("vfx_decoy_cell"):
			tagged[_packet_key(hit)] = true
			continue
		var evaded := bool(hit.dodged) or bool(hit.get("decoy", false))
		_effects.showcase.arrow_hit(point, incoming, blocked, flesh, evaded, 1.0 if int(cue.index)==0 else 0.71)
		if blocked and flesh:
			_effects.showcase.arrow_hit(torso, incoming, false, true, false, 0.54)
		tagged[_packet_key(hit)] = true
	for area: Dictionary in _showcase_areas:
		var targets: Array[Vector3] = []
		for target_id: int in area.event.vfx_target_ids:
			var target: Fighter = _fighters.get(target_id)
			if target != null:
				var chest := _showcase_bone(target,"Chest",0.98)
				if _reading_enabled():
					var hit := _roster_damage(area.event.source_id,target_id)
					if hit.is_empty() or hit.get("dodged",false) or hit.get("decoy",false) or hit.amount+hit.absorbed<=0.0:
						continue
					_effects.showcase.reading.contact(&"nicole",area.event.source_id,target_id,chest,hit)
				targets.append(chest)
		_effects.showcase.area_resolve(area.id, _world(area.event.cell), targets)
	return tagged


func _showcase_ward_impact() -> Dictionary:
	if not showcase_enabled:
		return {}
	var active := {}
	var max_health := {}
	for unit: Dictionary in _tick_script.get("units", []):
		max_health[unit.id] = maxf(1.0,float(unit.max_hp))
	for entry: Dictionary in _tick_script.get("shields", []):
		var source: Fighter = _fighters.get(entry.source_id)
		var target: Fighter = _fighters.get(entry.target_id)
		if source == null or target == null or (source.character != &"noelle" and not _roster_owns_id(source.id)) or float(entry.amount) <= 0.0:
			continue
		var ward_kit := {} if source.character == &"noelle" else ROSTER_FX.role(source.character)
		_effects.showcase.give_ward(target.id, target.anchor,
			clampf(float(entry.amount)/(ENGINE.SHIELD_CAP*float(max_health.get(target.id, 1.0))), 0.0, 1.0),true,ward_kit)
		active[target.id] = true
	for hit: Dictionary in _tick_script.get("damages", []):
		if float(hit.absorbed) <= 0.0 or not _effects.showcase.has_ward(hit.target_id):
			continue
		var target: Fighter = _fighters.get(hit.target_id)
		var source: Fighter = _fighters.get(hit.source_id)
		if target == null:
			continue
		var vector := Vector3.FORWARD if source == null else source.anchor.global_position-target.anchor.global_position
		var broke := float(hit.get("vfx_shield_before",0.0)) > 0.0 and float(hit.get("vfx_shield_after",1.0)) <= 0.0
		_effects.showcase.ward_hit(target.id, vector, broke)
		active[target.id] = true
	for unit: Dictionary in _tick_script.get("units", []):
		if not _effects.showcase.has_ward(unit.id):
			continue
		if not unit.alive or float(unit.shield) <= 0.0:
			_effects.showcase.drop_ward(unit.id, false)
		else:
			_effects.showcase.ward_value(unit.id, float(unit.shield)/(ENGINE.SHIELD_CAP*float(max_health.get(unit.id,1.0))))
	return active


static func _packet_key(hit: Dictionary) -> String:
	return "%d/%d/%s/%s" % [hit.source_id, hit.target_id, hit.kind, bool(hit.get("vfx_bypass", false))]


func _queue_roster() -> void:
	_roster_timeline.clear()
	_roster_results.clear()
	if not showcase_enabled or not roster_vfx_enabled or _effects == null:
		return
	_effects.showcase.set_roster_density(int(_tick_script.get("player_alive",0))+int(_tick_script.get("enemy_alive",0)))
	var batch := ROSTER_FX.compose(_tick_script)
	_roster_timeline.assign(batch.pre)
	_roster_results.assign(batch.impact)


func _advance_roster() -> void:
	while not _roster_timeline.is_empty() and float(_roster_timeline[0].at) <= _age:
		var cue: Dictionary = _roster_timeline.pop_front()
		_present_roster(cue, true)


func _roster_impact() -> Dictionary:
	var handled := {}
	var groups := {}
	var announce := {}
	var ordered: Array[Dictionary] = []
	# Spawn before expire for same-tick interception. Other summons keep their ordering.
	for packet: Dictionary in _tick_script.get("damages",[]):
		if packet.has("vfx_decoy_id") and _reading_enabled():
			var ally: Fighter = _fighters.get(packet.target_id)
			if ally!=null:
				_effects.showcase.reading.intercept(packet,_world(packet.vfx_decoy_cell),ally.anchor.global_position)
	for cue: Dictionary in _roster_results:
		var event: Dictionary = cue.event
		if cue.route==&"spawn" and event.get("vfx_decoy",false):
			_present_roster(cue,false)
			continue
		if cue.route in [&"strike",&"projectile"]:
			handled[_packet_key(event)] = true
			if event.has("vfx_decoy_id"):
				continue
			var key := "%s:%s:%s:%s:%s" % [cue.character,event.source_id,event.target_id,event.get("dodged",false) or event.get("decoy",false),float(event.absorbed)>0.0]
			if not groups.has(key):
				groups[key] = {"cue":cue.duplicate(false),"sum":event.duplicate(false),"count":1}
			else:
				var group: Dictionary = groups[key]
				group.count += 1
				group.sum.amount += event.amount
				group.sum.absorbed += event.absorbed
				group.sum.vfx_critical = group.sum.get("vfx_critical",false) or event.get("vfx_critical",false)
			continue
		if event.has("absorbed"):
			handled[_packet_key(event)] = true
		if cue.route==&"fire" and cue.character==&"yae_miko":
			handled["%d/%d/turret/false"%[event.source_id,event.target_id]] = true
		if cue.route == &"area":
			for target_id: int in event.get("vfx_target_ids", []):
				handled["%d/%d/skill/false" % [event.source_id,target_id]] = true
		if cue.route == &"cleave":
			for target_id: int in event.target_ids:
				handled["%d/%d/skill/false" % [event.source_id,target_id]] = true
		if cue.route in ROSTER_FX.INSTANTS:
			var announce_key := Vector2i(event.get("source_id",0), hash(cue.route))
			cue["lead"] = not announce.has(announce_key)
			announce[announce_key] = true
		ordered.append(cue)
	for data: Dictionary in groups.values():
		data.cue.event = data.sum
		data.cue.count = data.count
		ordered.append(data.cue)
	ordered.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return _roster_priority(a.route)<_roster_priority(b.route))
	for cue in ordered:
		_present_roster(cue,false)
	return handled


static func _roster_priority(route: StringName) -> int:
	match route:
		&"charge_end",&"expire": return 0
		&"charge",&"area",&"cleave",&"execute",&"spawn": return 1
		&"strike",&"projectile",&"heal",&"fire",&"retaliation",&"detonate",&"knockback": return 2
		_: return 3


func _present_roster(cue: Dictionary, windup: bool) -> void:
	var row: Dictionary = cue.event
	var style := ROSTER_FX.role(cue.character)
	var source: Fighter = _fighters.get(row.get("source_id",row.get("unit_id",row.get("vfx_source_id",0))))
	var target: Fighter = _fighters.get(row.get("target_id",0))
	var from := source.anchor.global_position if source != null else Vector3.ZERO
	var to := target.anchor.global_position if target != null else from
	var fired_at := float(cue.get("at",IMPACT_TIME))
	var duration := maxf(0.04,IMPACT_TIME-fired_at)
	var late := maxf(0.0,_age-fired_at)
	var at_chest := _showcase_bone(target,"UpperChest",1.08) if target != null else to + Vector3.UP*1.08
	match cue.route:
		&"wing":
			if windup and source!=null and target!=null:
				_effects.showcase.reading.wings(row,_showcase_bone(source,"LeftHand",1.11),at_chest,duration,late)
		&"fanfare":
			if windup and source!=null:
				_effects.showcase.reading.fanfare(row,from,duration,late)
		&"grant_wave":
			if windup and source!=null:
				_effects.showcase.reading.grant_wave(cue.character,source.id,from,duration,late)
		&"cleanse":
			if target!=null and not windup:
				_effects.showcase.reading.shatter(row,at_chest)
		&"heal_ready",&"heal_ready_used":
			if target!=null and not windup:
				_effects.showcase.reading.rose_charge(row,at_chest)
		&"relay":
			if source!=null and target!=null:
				_effects.showcase.reading.relay(cue.character,row,_showcase_bone(source,"RightHand",1.05),at_chest,duration,late)
		&"note":
			if target!=null:
				_effects.showcase.reading.note(target.id,to,row.get("vfx_kind",&"cast")==&"hot")
		&"infuse":
			_effects.showcase.reading.infuse(row.source_id,from,duration,late)
		&"forced_target":
			if source!=null and target!=null:
				_effects.showcase.reading.focus(row,to,from,duration,late)
		&"detonate":
			if cue.character in [&"kafka",&"yanagi"] and not row.get("vfx_redirected",false):
				_effects.showcase.reading.resonate(cue.character,row,from,at_chest,duration,late,windup)
			elif not windup and target!=null:
				_effects.showcase.roster_contact(at_chest,from-to,style,row,cue.route,1)
		&"quills":
			if source!=null:
				_effects.showcase.reading.release_seal(source.id,from,30,duration,late)
		&"plum_wave":
			if source!=null:
				_effects.showcase.reading.plum_wave(source.id,from,duration,late)
		&"cast":
			if windup and source!=null and cue.character==&"feixiao":
				_effects.showcase.reading.release_seal(source.id,from,29,duration,late)
				return
			if windup and source != null and cue.character==&"kokomi":
				_effects.showcase.reading.tide(source.id,from,duration,late)
			if windup and source != null and late<0.40:
				_effects.showcase.roster_cast(_showcase_bone(source,"RightHand",1.03),style)
		&"blink":
			_effects.showcase.roster_blink(_world(row.from),_world(row.cell),style)
		&"projectile",&"strike":
			if source == null or target == null:
				return
			var aim := (to-from).normalized()
			if windup:
				if cue.route == &"projectile":
					var hand := "LeftHand" if style.basic in ["arrow","orb","sigil","gem"] else "RightHand"
					var start := _showcase_bone(source,hand,1.04) + aim*0.095
					var stop := at_chest + Vector3.UP*(0.058*float(cue.step))
					if float(row.absorbed)>0.0:
						stop -= aim*BATTLE_VFX.SHOWCASE.WARD_RADIUS
					if row.has("vfx_decoy_cell"):
						stop = _world(row.vfx_decoy_cell)+Vector3.UP*0.50
					elif row.get("dodged",false) or row.get("decoy",false):
						stop += aim.cross(Vector3.UP)*0.54 + aim*0.21
					if cue.character==&"kafka" and cue.active:
						_effects.showcase.reading.seed("thread:%d"%source.id,13,start,stop,duration,late)
					else:
						_effects.showcase.roster_bolt(start,stop,duration,late,style,cue.active,cue.step)
				elif cue.character==&"keqing" and cue.active:
					_effects.showcase.reading.seed("flash:%d"%source.id,38,_showcase_bone(source,"RightHand",1.05),at_chest,duration,late)
				elif late<0.29:
					var destination := _world(row.vfx_decoy_cell) if row.has("vfx_decoy_cell") else to
					_effects.showcase.roster_strike(from,destination,style,cue.active,cue.step)
					if cue.character==&"silver_wolf" and cue.active:
						_effects.showcase.reading.hack(source.id,target.id,from,at_chest,duration,late)
			else:
				if cue.get("active",false) and cue.character in [&"feixiao",&"keqing"]:
					var blows := _roster_damage(source.id,target.id)
					_effects.showcase.reading.contact(cue.character,source.id,target.id,at_chest,blows)
					return
				if cue.get("active",false) and cue.character in [&"furina",&"yukong",&"noelle",&"bronya",&"seele",&"layla",&"shenhe",&"firefly",&"fu_xuan",&"silver_wolf",&"ningguang",&"caesar",&"kafka",&"yanagi",&"stelle",&"eula",&"barbara",&"ruan_mei",&"tingyun",&"huahuo"]:
					_effects.showcase.reading.contact(cue.character,source.id,target.id,at_chest,row)
				_effects.showcase.roster_contact(at_chest,-aim,style,row.merged({"roster_ward":_effects.showcase.has_ward(target.id) or _roster_ward_contacts.has(target.id)},true),cue.route,cue.count)
		&"area",&"cleave":
			if cue.character==&"ningguang":
				# A selection window, not splash damage. Each actual gem owns its impact.
				if windup and source!=null:
					_effects.showcase.reading.volley(row,_world,_fighters,duration,late)
				return
			var center := _world(row.cell)
			var footprint: Array = row.get("vfx_cells",row.get("cells",[]))
			var shape := StringName(row.get("shape","square"))
			var zone_id := int(row.get("vfx_zone",0))
			var origin := _world(row.get("origin",row.cell))
			if cue.character==&"acheron":
				# Global cast: no fake aim at the primary tile or hundred-cell fill.
				if windup and source!=null:
					_effects.showcase.reading.release_seal(source.id,from,28,duration,late)
				elif not windup:
					for id: int in row.target_ids:
						var victim: Fighter = _fighters.get(id)
						var direct := _roster_damage(row.source_id,id)
						if victim!=null and not direct.is_empty():
							_effects.showcase.reading.contact(&"acheron",row.source_id,id,_showcase_bone(victim,"Chest",1.04),direct)
				return
			if windup:
				if zone_id>0:
					_effects.showcase._release_area(_roster_charge_field(zone_id))
				_effects.showcase.roster_field(cue.id,footprint,_world,source != null and not source.allied,center,style,shape,IMPACT_TIME-_age)
				if source!=null and cue.character==&"faruzan":
					_effects.showcase.reading.wind_window(row,_showcase_bone(source,"LeftHand",1.11),_world,duration,late)
				if source!=null and cue.character==&"herta":
					_effects.showcase.reading.hammer(row,_world,duration,late)
				if source!=null and cue.character==&"rosaria":
					_effects.showcase.reading.frost_lance(row,_world,duration,late)
				if source!=null and cue.character in [&"ayaka",&"raiden_shogun",&"jingliu"]:
					_effects.showcase.reading.slash(cue.character,row,_world,duration,late)
				if source != null and cue.character in [&"ganyu",&"mona",&"miyabi",&"himeko",&"black_swan",&"eula"]:
					var hand := "LeftHand" if cue.character == &"ganyu" else "RightHand"
					_effects.showcase.reading.field(cue.character,row,_showcase_bone(source,hand,1.04),_world,duration,late,_tick_script.tick)
			else:
				var has_damage: bool = row.get("vfx_damage",true)
				_effects.showcase.roster_resolve_field(cue.id,center,style,shape,has_damage,row.get("vfx_critical",false))
				if cue.route == &"cleave" and cue.character not in [&"ayaka",&"raiden_shogun",&"jingliu"]:
					_effects.showcase.roster_long_cut(origin,center,shape,style)
				if zone_id>0:
					if int(row.get("vfx_zone_end",0)) > int(_tick_script.tick):
						_effects.showcase.roster_zone(zone_id,center,style,false)
					else:
						_effects.showcase.roster_zone_end(zone_id)
				if cue.character == &"ganyu" and zone_id>0:
					_effects.showcase.reading.resolve_zone(row,_world,_tick_script.tick)
				if has_damage:
					for id: int in row.get("vfx_target_ids",row.get("target_ids",[])):
						var recipient: Fighter = _fighters.get(id)
						var actual := _roster_damage(row.source_id,id)
						if recipient != null and not actual.is_empty():
							var p := _showcase_bone(recipient,"Chest",1.04)
							_effects.showcase.reading.contact(cue.character,row.source_id,id,p,actual)
							_effects.showcase.roster_contact(p,from-recipient.anchor.global_position,style,
								actual.merged({"roster_ward":_effects.showcase.has_ward(id) or _roster_ward_contacts.has(id)},true),&"strike",int(actual.vfx_packets))
		&"charge":
			var point := _world(row.cell)
			if windup:
				if source!=null and cue.character==&"eula":
					_effects.showcase.reading.seed("plant:%d"%row.zone_id,16,_showcase_bone(source,"RightHand",1.03),point+Vector3.UP*0.60,duration,late)
				return
			_effects.showcase.roster_zone(row.zone_id,point,style,true)
			_effects.showcase.roster_field(_roster_charge_field(row.zone_id),row.vfx_cells,_world,source != null and not source.allied,point,style,&"square")
		&"charge_end":
			_effects.showcase._release_area(_roster_charge_field(row.zone_id))
			_effects.showcase.roster_zone_end(row.zone_id)
		&"spawn":
			if windup and cue.character==&"yae_miko" and source!=null:
				_effects.showcase.reading.seed("plant:%d"%row.id,17,_showcase_bone(source,"LeftHand",1.03),_world(row.cell)+Vector3.UP*0.51,duration,late)
			elif windup:
				_effects.showcase.reading.box(row.id,_world(row.cell),duration,late)
			else:
				_effects.showcase.roster_summon(row.id,_world(row.cell),style)
		&"expire":
			_effects.showcase.roster_expire(row.id,row.get("vfx_reason") == &"consumed")
		&"fire":
			if target == null:
				return
			var start := _effects.showcase.roster_totem_origin(row.id,_world(row.cell)+Vector3.UP*0.46)
			if cue.character==&"yae_miko":
				if windup:
					_effects.showcase.reading.sakura(row,start,at_chest,duration,late)
				else:
					for hit: Dictionary in _tick_script.damages:
						if hit.get("vfx_summon",0)==row.id and hit.target_id==row.target_id and hit.amount+hit.absorbed>0.0:
							_effects.showcase.reading.blossom(hit,at_chest,start)
							break
				return
			if windup:
				var flight := style.merged({"basic":"arrow" if cue.character == &"fischl" else "sigil"},true)
				_effects.showcase.roster_bolt(start,at_chest,duration,late,flight,true,0)
			else:
				var turret_hit := _roster_damage(row.source_id,target.id,&"turret")
				if not turret_hit.is_empty():
					_effects.showcase.roster_contact(at_chest,start-to,style,turret_hit,&"projectile",1)
		&"heal":
			if target == null:
				return
			if windup and source != null:
				_effects.showcase.roster_heal_arc(_showcase_bone(source,"RightHand",1.02),at_chest, style,duration,late)
			elif not windup:
				if cue.character==&"firefly" and row.has("vfx_drain") and row.amount>0.0:
					var drained: Fighter = _fighters.get(row.vfx_drain)
					if drained!=null:
						_effects.showcase.reading.drain(row,drained.anchor.global_position+Vector3.UP*0.83,to+Vector3.UP*0.77)
				if cue.character in [&"xianyun",&"noelle",&"furina"]:
					_effects.showcase.reading.recovery_mark(row,at_chest,37 if cue.character==&"noelle" else 40)
				if cue.character==&"kokomi" and float(row.amount)>0.0:
					_effects.showcase.reading.recover(target.id,to,row.get("vfx_kind",&"cast")==&"hot")
				if not _roster_healed.has(target.id):
					_roster_healed[target.id] = true
					_effects.showcase.roster_heal_avail(to,style,row.get("vfx_kind",&"other"))
		&"ward":
			# The ordered grant/absorb/break state is authored as a single pass by _showcase_ward_impact.
			pass
		&"retaliation":
			if cue.character==&"layla":
				if not windup and source!=null and target!=null and not row.get("vfx_redirected",false) and row.amount+row.absorbed>0.0:
					_effects.showcase.reading.reprisal(row,_showcase_bone(source,"Chest",1.0),at_chest)
				return
			if source != null and target != null:
				if windup:
					_effects.showcase.roster_bolt(_showcase_bone(source,"Chest",1.0),at_chest,duration,late,style.merged({"basic":"arrow"},true),true,0)
				else:
					_effects.showcase.roster_contact(at_chest,from-to,style,row,&"projectile",1)
		_:
			if row.has("absorbed") and target != null:
				var connected: bool = not row.get("vfx_redirected",false) and row.amount+row.absorbed>0.0
				if cue.character==&"seele" and cue.route==&"follow_up":
					if connected and source!=null:
						_effects.showcase.reading.reappear(row,from+Vector3.UP*1.15,at_chest,duration,late,windup)
					return
				if cue.character==&"acheron" and cue.route==&"execute":
					if connected:
						_effects.showcase.reading.execution(row,at_chest)
					return
				if cue.character==&"firefly" and cue.route==&"splash":
					var primary: Fighter = _fighters.get(cue.get("primary",0))
					if connected and primary!=null:
						_effects.showcase.reading.spread(row,primary.id,primary.anchor.global_position+Vector3.UP*0.99,at_chest)
					return
				if row.kind==&"enchanted_hit" and row.get("vfx_redirected",false):
					return # The diviner's transfer is already rendered separately.
				if (row.has("vfx_plum") or cue.has("providers")) and source!=null:
					if row.amount+row.absorbed>0.0:
						var ice := false
						var thunder := false
						for provider in cue.get("providers",[]):
							var donor: Fighter = _fighters.get(provider)
							ice = ice or (donor!=null and donor.character==&"shenhe")
							thunder = thunder or (donor!=null and donor.character==&"tingyun")
						_effects.showcase.reading.echo(row,from,at_chest,cue.get("providers",[]),ice,thunder)
					return
				if cue.route==&"dot" and row.has("vfx_effect"):
					if row.amount+row.absorbed>0.0:
						_effects.showcase.reading.periodic(target.id,at_chest,row.vfx_effect)
					return
				if cue.route==&"hp_cost" and cue.character==&"jingliu":
					if windup and connected and source!=null:
						_effects.showcase.reading.sacrifice(row,at_chest,_showcase_bone(source,"Chest",1.02),late)
					return
				if cue.route == &"hp_cost" and source != null and source.id != target.id:
					_effects.showcase.roster_lifeforce(at_chest,_showcase_bone(source,"Chest",1.02),style)
				_effects.showcase.roster_contact(at_chest,from-to,style,row,cue.route,1)
			elif not style.is_empty() and (target != null or source != null):
				var finish := _world(row.cell) if cue.route == &"knockback" else to
				var start := _world(row.from) if cue.route == &"knockback" else from
				if cue.route==&"cd_reset" and cue.character in [&"seele",&"acheron"]:
					return
				if (cue.route==&"debuff" and cue.character==&"faruzan") or (cue.route==&"activity" and cue.character==&"furina"):
					return
				if cue.route==&"tempo" and cue.character in [&"faruzan",&"furina",&"yukong",&"yoimiya",&"rosaria",&"xianyun",&"bronya",&"shenhe",&"firefly",&"yanagi",&"huahuo",&"tingyun",&"ruan_mei"]:
					return
				if (cue.route==&"next_hit" and cue.character in [&"tingyun",&"shenhe"]) or (cue.route==&"cd" and cue.character in [&"raiden_shogun",&"huahuo",&"tingyun"]):
					return
				if cue.route==&"dot" and row.has("vfx_effect"):
					if row.vfx_effect==&"shock" and not row.get("vfx_originator",[]).is_empty():
						_effects.showcase.reading.borrowed(row,from,to)
					# Start of a queued layer, not another hit. Its own badge has the right glyph.
					return
				if cue.route==&"damage_share" and cue.character==&"fu_xuan" and source!=null and target!=null and row.get("amount",0.0)>0.0:
					_effects.showcase.reading.crossing(source.id,target.id,start+Vector3.UP*1.03,finish+Vector3.UP*1.09)
				elif cue.character==&"miyabi" and cue.route==&"debuff" and "frozen" in row.get("vfx_tags",[]):
					# The hit is real now, but the control is queued until the next tick.
					return
				else:
					_effects.showcase.roster_status(finish,start,style,cue.route,row,cue.get("lead",true))


func _roster_damage(source: int, target: int, kind: StringName = &"skill") -> Dictionary:
	var result := {}
	for hit: Dictionary in _tick_script.get("damages",[]):
		if hit.source_id != source or hit.target_id != target or hit.kind != kind or hit.get("vfx_bypass",false) or hit.get("vfx_redirected",false):
			continue
		if result.is_empty():
			result = hit.duplicate(false)
			result["vfx_packets"] = 1
		else:
			result.amount += hit.amount
			result.absorbed += hit.absorbed
			result.vfx_packets += 1
			result.vfx_critical = result.get("vfx_critical",false) or hit.get("vfx_critical",false)
	return result


func _reading_enabled() -> bool:
	return showcase_enabled and roster_vfx_enabled and _effects != null and is_instance_valid(_effects.showcase)


func _roster_owns_id(id: int) -> bool:
	var fighter: Fighter = _fighters.get(id)
	return showcase_enabled and roster_vfx_enabled and fighter != null and not ROSTER_FX.role(fighter.character).is_empty()


static func _roster_charge_field(id: int) -> int:
	return -1000-id


func _fighter_tint(id: int, fallback: Color) -> Color:
	var fighter: Fighter = _fighters.get(id)
	return fighter.vfx_tint if fighter != null else fallback


func _show_impact() -> void:
	var directional := _showcase_tags()
	var sample_directional := directional.duplicate(false)
	_roster_healed.clear()
	var wards := _showcase_ward_impact()
	_roster_ward_contacts = wards
	directional.merge(_roster_impact(),true)
	_apply_results(_tick_script, false)
	if _reading_enabled():
		_effects.showcase.reading.sync(_fighters,_tick_script,false)
	_render_skill_events(_tick_script)
	var damage_by_target := {}
	var intercepted := {}
	var impact_tints := {}
	var explicit_block := {}
	for event in _tick_script.damages:
		if _reading_enabled() and event.has("vfx_decoy_id"):
			intercepted[event.target_id] = true
		var amount: Vector3 = damage_by_target.get(event.target_id, Vector3.ZERO)
		amount += Vector3(event.amount, event.absorbed, 1.0 if event.dodged else 0.0)
		damage_by_target[event.target_id] = amount
		var bespoke: bool = directional.has(_packet_key(event)) or (wards.has(event.target_id) and event.absorbed > 0.0 and event.amount <= 0.0)
		var receiver: Fighter = _fighters.get(event.target_id)
		if event.absorbed > 0.0 and (sample_directional.has(_packet_key(event)) or (wards.has(event.target_id) and receiver != null and receiver.character == &"noelle")):
			explicit_block[event.target_id] = true
		if event.amount + event.absorbed > 0.0 and event.kind != &"hp_cost" and not impact_tints.has(event.target_id) and not bespoke:
			impact_tints[event.target_id] = _fighter_tint(event.source_id, SHIELD)
	for id in damage_by_target:
		var fighter: Fighter = _fighters[id]
		var amount: Vector3 = damage_by_target[id]
		var origin := fighter.anchor.global_position
		if impact_tints.has(id):
			_effects.impact_ring(origin, impact_tints[id])
		var label := "闪避" if amount.x + amount.y == 0.0 and amount.z > 0.0 else "−%d" % roundi(amount.x + amount.y)
		var tint := Color("#fff2b5") if amount.x > 0.0 else SHIELD
		if intercepted.has(id) and amount.x+amount.y==0.0:
			label = "猫盒代挡"
			tint = Color("#89f8df")
		if explicit_block.has(id):
			label = "−%d" % roundi(amount.x) if amount.x > 0.0 else "格挡 %d" % roundi(amount.y)
		_float_text(origin + Vector3.UP * (fighter.status_height + 0.13), label, tint, 1.65)
	var melodic := {}
	if showcase_enabled:
		for entry: Dictionary in _tick_script.heals:
			var singer: Fighter = _fighters.get(entry.source_id)
			if singer != null and singer.character == &"barbara" and float(entry.amount) > 0.0:
				melodic[entry.target_id] = bool(melodic.get(entry.target_id, true)) and entry.get("vfx_kind") == &"hot"
	var healing_rings := {}
	for entry in _tick_script.heals:
		if entry.amount > 0.0:
			var fighter: Fighter = _fighters[entry.target_id]
			if not healing_rings.has(entry.target_id):
				healing_rings[entry.target_id] = true
				if melodic.has(entry.target_id):
					_effects.showcase.heal_recover(fighter.anchor.global_position, melodic[entry.target_id])
				elif not _roster_healed.has(entry.target_id):
					_effects.heal_wave(fighter.anchor.global_position, HEALTH)
			_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.43), "+%d" % roundi(entry.amount), HEALTH, 1.65)
	var protected_units := {}
	for entry in _tick_script.get("buffs", []):
		if entry.kind == &"damage_share" and float(entry.get("amount", 0.0)) > 0.0:
			protected_units[entry.target_id] = true
	for entry in _tick_script.shields:
		if entry.amount > 0.0:
			var fighter: Fighter = _fighters[entry.target_id]
			protected_units[entry.target_id] = true
			_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.58), "护盾 +%d" % roundi(entry.amount), SHIELD, 1.65)
	for id in protected_units:
		if wards.has(id):
			continue
		var fighter: Fighter = _fighters[id]
		_effects.shield_dome(fighter.anchor.global_position, SHIELD)
	_update_hud()


func _render_skill_events(script: Dictionary) -> void:
	for event in script.get("summons", []):
		match event.kind:
			&"spawn":
				if _roster_owns_id(event.get("source_id",0)):
					continue
				var tint := _fighter_tint(event.get("source_id", 0), ALLY if event.side == &"player" else ENEMY)
				_effects.spawn_turret(event.id, _world(event.cell), tint)
			&"expire":
				_effects.expire_turret(event.id)
	var rings := {}
	for event in script.get("buffs", []):
		match event.kind:
			&"aoe":
				var caster: Fighter = _fighters.get(event.get("source_id", 0))
				if caster != null and showcase_enabled and (caster.character == &"nicole" or _roster_owns_id(caster.id)) and not event.get("vfx_cells", []).is_empty():
					continue
				var cell_size := _world(Vector2i.ZERO).distance_to(_world(Vector2i.RIGHT))
				var tint := _fighter_tint(event.get("source_id", 0), AOE)
				_effects.aoe_ring(_world(event.cell), (float(event.radius) + 0.60) * cell_size, tint)
				continue
			&"charge":
				if not _roster_owns_id(event.get("source_id",0)) or event.get("vfx_cells",[]).is_empty():
					_effects.start_charge(event.zone_id, _world(event.cell), _fighter_tint(event.get("source_id", 0), AOE))
			&"charge_end":
				_effects.end_charge(event.zone_id)
				continue
		var fighter: Fighter = _fighters.get(event.get("target_id"))
		if fighter == null:
			continue
		# Status glyphs replace redundant stacked labels for this pass only.
		if _reading_enabled():
			var author: Fighter = _fighters.get(event.get("source_id",0))
			if event.has("vfx_encore"):
				var cast: Dictionary=event.vfx_encore
				var bonus:=String.num(float(cast.bonus)*100.0,1).trim_suffix(".0")
				_float_text(fighter.anchor.global_position+Vector3.UP*(fighter.status_height+0.72),
					"%d层 +%s%%"%[cast.level,bonus],Color("#a1edff"),1.34)
				continue
			if event.has("vfx_effect") or (author!=null and (
				(author.character==&"faruzan" and event.kind==&"debuff")
				or (author.character in [&"faruzan",&"furina",&"yukong",&"yoimiya"] and event.kind==&"tempo")
				or (author.character in [&"kokomi",&"barbara"] and event.kind==&"hot")
				or (author.character in [&"rosaria",&"xianyun",&"bronya",&"yanagi",&"huahuo",&"tingyun",&"ruan_mei",&"shenhe",&"firefly"] and event.kind==&"tempo")
				or (author.character in [&"huahuo",&"tingyun",&"raiden_shogun"] and event.kind==&"cd")
				or (author.character==&"caesar" and event.kind==&"shield_tempo"))):
				continue
		var word := ""
		var color := TEMPO
		match event.kind:
			&"knockback": _position(fighter, _world(event.cell))
			&"tempo", &"shield_tempo": word = "强化"
			&"hot": word = "缓回"
			&"debuff", &"dot":
				word = "减益" if event.kind == &"debuff" else "异常"
				var caster: Fighter = _fighters.get(event.get("source_id",0))
				if event.kind==&"debuff" and caster!=null and _reading_enabled():
					match caster.character:
						&"mona": word = "易伤"
						&"nicole": word = "破防"
						&"miyabi": word = "待冻"
						&"silver_wolf": word = "减伤↓"
				color = DOT
			&"cd", &"cd_reset":
				var deferred: bool = event.kind==&"cd_reset" and fighter.character in [&"seele",&"acheron"] and _reading_enabled()
				word = "待刷新" if deferred else "减 CD"
			&"charge": word = "蓄力"
			&"cleanse": word = "净化"
		if word.is_empty():
			continue
		if event.kind in [&"tempo", &"shield_tempo", &"cd", &"cd_reset", &"debuff", &"dot", &"cleanse"] and not rings.has(fighter) and not _roster_owns_id(event.get("source_id",0)):
			rings[fighter] = true
			var tint := TEMPO.lerp(ALLY, 0.53) if color == TEMPO else color
			_effects.status_ring(fighter.anchor.global_position, tint)
		_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.68), word, color, 1.25)
	var dot_targets := _dot_summary(script.get("dots",[]))
	for id in dot_targets:
		var fighter: Fighter = _fighters.get(id)
		if fighter != null:
			var summary: Dictionary = dot_targets[id]
			var detonate: bool = summary.has(&"detonate")
			var color := ENEMY.lerp(DOT, 0.45) if detonate else DOT
			var parts := PackedStringArray()
			for kind: StringName in [&"dot",&"detonate"]:
				if not summary.has(kind):
					continue
				var label := "引爆" if kind==&"detonate" else ("跳伤" if detonate else "持续伤害")
				if summary[kind]>0.0:
					label += " −%d"%roundi(summary[kind])
				parts.append(label)
			var words := " · ".join(parts)
			if not _roster_owns_id(fighter.id):
				_effects.status_ring(fighter.anchor.global_position, color, 0.79 if detonate else 0.53, 0.10)
			_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.44), words, color, 1.35)


# Each DOT and its detonation are separate facts even when their layer ID
# matches. Preserve the one-line budget per unit without mislabelling totals.
static func _dot_summary(events: Array) -> Dictionary:
	var targets := {}
	for dot: Dictionary in events:
		if not targets.has(dot.target_id):
			targets[dot.target_id]={}
		var totals: Dictionary = targets[dot.target_id]
		totals[dot.kind] = float(totals.get(dot.kind,0.0))+float(dot.get("amount",0.0))
	return targets


func _finish_tick() -> void:
	for unit in _tick_script.units:
		if unit.alive:
			_motion(_fighters[unit.id], IDLE)
	if _tick_script.deaths.is_empty():
		_finish_settlement()
		return
	var facings := {}
	for id: int in _fighters:
		var fighter: Fighter = _fighters[id]
		facings[id] = {"point": fighter.anchor.global_position, "forward": fighter.anchor.global_basis.z.normalized()}
	var selection := _execution.plan(_tick_script, facings)
	_execution_jobs.assign(selection.pairs)
	for solo: Dictionary in selection.solo:
		_start_fall(_fighters[solo.victim], false, solo.pack)
		_execution_solos.append(solo.victim)
	for job in _execution_jobs:
		var victim: Fighter = _fighters[job.victim]
		victim.status.hide()
		victim.fall_elapsed = 0.0
		_set_arms_visible(victim, false)
	state = State.EXECUTION_RESOLVE
	_update_hud()
	_start_next_execution()


func _finish_settlement() -> void:
	if _tick_script.finished:
		_show_report()
	else:
		state = State.AWAITING_NEXT_TICK
		_update_hud()
		if auto_play or (preview and not _preview_has_skill()):
			next_tick()


func _start_next_execution() -> void:
	if _execution_jobs.is_empty():
		return
	var job: Dictionary = _execution_jobs.pop_front()
	var attacker: Fighter = _fighters[job.killer]
	var victim: Fighter = _fighters[job.victim]
	var from := attacker.anchor.global_position
	var target := victim.anchor.global_position
	var yaw := attacker.anchor.global_rotation.y
	var side := from - target
	if job.back and not job.behind:
		side = -victim.anchor.global_basis.z
	var stage := EXECUTION.stage_transform(job.pack, from.lerp(target, 0.5), side)
	_set_arms_visible(attacker, false)
	attacker.status.hide()
	job.elapsed = 0.0
	job.phase = &"align"
	job.home = from
	job.home_yaw = yaw
	job.stage = stage
	job.attacker_start = _start_role(attacker, job.pack, false, stage)
	job.victim_start = _start_role(victim, job.pack, true, stage)
	_fit_pair_to_board(attacker, victim)
	job.duration = EXECUTION.duration(job.pack, true)
	_execution_pair = job
	var names := {}
	for unit in _tick_script.units:
		if unit.id in [job.killer, job.victim]:
			names[unit.id] = _shop.get_unit_config(unit.char_id).get("display_name", unit.char_id)
	_execution_text.text = "处决演出中：%s → %s" % [names.get(job.killer, ""), names.get(job.victim, "")]
	_execution_banner.show()


func _start_role(fighter: Fighter, pack: String, victim: bool, stage: Transform3D) -> Vector3:
	if fighter.avatar == null:
		return fighter.anchor.global_position
	_prepare_board_contact(fighter)
	var hips := fighter.avatar._daily_bone_world("Hips")
	fighter.anchor.global_basis = stage.basis
	_switch_presentation(fighter, EXECUTION.path(pack, victim), true, true, EXECUTION.ALIGN_TIME)
	_preserve_presentation_hips(fighter, hips)
	return fighter.anchor.global_position


func _step_execution(delta: float) -> void:
	if _execution_pair.is_empty():
		if _execution_solos.all(func(id): return _fighters[id].downed):
			_execution_solos.clear()
			_finish_settlement()
		return
	var pair := _execution_pair
	var attacker: Fighter = _fighters[pair.killer]
	var victim: Fighter = _fighters[pair.victim]
	pair.elapsed += delta
	match pair.phase:
		&"align":
			var t := smoothstep(0.0, EXECUTION.ALIGN_TIME, pair.elapsed)
			var stage: Transform3D = pair.stage
			attacker.anchor.global_position = pair.attacker_start.lerp(stage.origin, t)
			victim.anchor.global_position = pair.victim_start.lerp(stage.origin, t)
			if pair.back and not pair.behind:
				attacker.anchor.global_position += stage.basis.x * (sin(PI * t) * 0.42)
			_sample_presentation(attacker, 0.0, delta)
			_sample_presentation(victim, 0.0, delta)
			_fit_pair_to_board(attacker, victim)
			if pair.elapsed >= EXECUTION.ALIGN_TIME:
				pair.elapsed = 0.0
				pair.phase = &"play"
		&"play":
			var time := minf(pair.elapsed, pair.duration)
			_sample_presentation(attacker, time, delta)
			_sample_presentation(victim, time, delta)
			_fit_pair_to_board(attacker, victim)
			if pair.elapsed >= pair.duration:
				_complete_pair()
		&"return":
			var t := smoothstep(0.0, EXECUTION_RETURN_TIME, pair.elapsed)
			attacker.anchor.global_position = pair.return_start.lerp(pair.home, t)
			attacker.anchor.global_rotation.y = lerp_angle(pair.return_yaw, pair.home_yaw, t)
			_sample_presentation(attacker, 0.0, delta)
			if pair.elapsed >= EXECUTION_RETURN_TIME:
				attacker.status.show()
				_set_arms_visible(attacker, true)
				_advance_execution_queue()
			else:
				EXECUTION.fit_board_pose(attacker.floor_y, attacker.anchor, attacker.board_contact,
					null, null, float(pair.return_gap) * (1.0 - t))


func _fit_pair_to_board(attacker: Fighter, victim: Fighter) -> void:
	EXECUTION.fit_board_pose(attacker.floor_y, attacker.anchor, attacker.board_contact, victim.anchor, victim.board_contact)


func skip_execution() -> bool:
	if _execution_pair.is_empty() or _execution_pair.phase == &"return":
		return false
	_complete_pair()
	return true


func _complete_pair() -> void:
	var pair := _execution_pair
	var attacker: Fighter = _fighters[pair.killer]
	var victim: Fighter = _fighters[pair.victim]
	var use_ots: bool = not pair.final and (pair.back or _execution._rng.randf() < 0.30)
	_recovery_transport[pair.victim] = EXECUTION.OTS if use_ots else EXECUTION.PRINCESS
	_execution_banner.hide()
	if pair.final:
		attacker.anchor.global_transform = pair.stage
		victim.anchor.global_transform = pair.stage
		_sample_presentation(attacker, pair.duration, EXECUTION.ALIGN_TIME)
		_sample_presentation(victim, pair.duration, EXECUTION.ALIGN_TIME)
		_fit_pair_to_board(attacker, victim)
		_held_carry = Vector2i(attacker.id, victim.id)
		_advance_execution_queue()
		return
	_start_breathing(victim)
	pair.return_gap = _current_board_gap(attacker)
	var hips := attacker.anchor.global_position
	if attacker.avatar != null:
		hips = attacker.avatar._daily_bone_world("Hips")
		_switch_presentation(attacker, IDLE.resource_path, false, false, EXECUTION_RETURN_TIME)
		_preserve_presentation_hips(attacker, hips)
	pair.return_start = attacker.anchor.global_position
	pair.return_yaw = attacker.anchor.global_rotation.y
	pair.phase = &"return"
	pair.elapsed = 0.0


func _advance_execution_queue() -> void:
	_execution_pair.clear()
	_start_next_execution()


func _clear_execution() -> void:
	_execution_jobs.clear()
	_execution_solos.clear()
	_execution_pair.clear()
	_execution_banner.hide()


func _set_arms_visible(fighter: Fighter, visible: bool) -> void:
	if fighter.weapon != null:
		fighter.weapon.set_weapon_visible(visible)


func _apply_results(result: Dictionary, snap: bool) -> void:
	if _stats.ingest_tick(result):
		_stats_panel.refresh()
	for unit in result.units:
		var fighter: Fighter = _fighters.get(unit.id)
		if fighter == null:
			continue
		_set_bars(fighter, unit)
		if not snap:
			continue
		_position(fighter, _world(unit.cell))
		if unit.alive:
			fighter.fall_elapsed = -1.0
			fighter.downed = false
			fighter.status.show()
			_set_arms_visible(fighter, true)
			if fighter.avatar != null:
				_switch_presentation(fighter, IDLE.resource_path, false, false)
		else:
			_start_fall(fighter, true)


func _update_falls(delta: float) -> void:
	for fighter: Fighter in _fighters.values():
		if fighter.downed and fighter.avatar != null:
			fighter.fall_elapsed = fposmod(fighter.fall_elapsed + delta, fighter.avatar.duration)
			_sample_presentation(fighter, fighter.fall_elapsed, delta)
			_fit_breathing(fighter, delta)
		elif fighter.fall_duration > 0.0:
			fighter.fall_elapsed = minf(fighter.fall_duration, fighter.fall_elapsed + delta)
			_sample_presentation(fighter, fighter.fall_elapsed, delta)
			EXECUTION.fit_board_pose(fighter.floor_y, fighter.anchor, fighter.board_contact)
			if fighter.fall_elapsed >= fighter.fall_duration:
				_start_breathing(fighter)


func _sample_idle(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	for fighter: Fighter in _fighters.values():
		if fighter.exhibit != null:
			if fighter.exhibit.step(delta):
				continue
			fighter.exhibit = null
		if (fighter.avatar == null or fighter.avatar.motion_resource != IDLE.resource_path
				or _execution_pair.get("killer") == fighter.id):
			continue
		if pose_scheduling_enabled:
			fighter.idle_time = fmod(fighter.idle_time + delta, fighter.avatar.duration)
			_sample_pose(fighter, fighter.idle_time)
		elif camera == null or camera.is_position_in_frustum(fighter.anchor.global_position + Vector3.UP):
			fighter.avatar.sample_time(fmod(fighter.avatar.time + delta, fighter.avatar.duration))


func _motion(fighter: Fighter, clip: Animation) -> void:
	if fighter.avatar == null:
		return
	var different_clip := fighter.avatar.motion_resource != clip.resource_path
	if pose_scheduling_enabled:
		if not different_clip and clip == IDLE:
			return
		if different_clip and not fighter.avatar.set_motion(clip.resource_path, false, false):
			return
		fighter.idle_time = 0.0
		_sample_pose(fighter, 0.0, false, true)
	elif different_clip:
		fighter.avatar.set_motion(clip.resource_path, false)
	else:
		fighter.avatar.sample_time(0.0)


func _sample_pose(fighter: Fighter, time: float, priority := false, force := false) -> void:
	if pose_scheduling_enabled:
		fighter.pending_pose = time
		fighter.pose_priority = priority
		fighter.force_pose = fighter.force_pose or force
	else:
		fighter.avatar.sample_time(time)


func _flush_poses() -> void:
	var camera := get_viewport().get_camera_3d()
	for fighter: Fighter in _fighters.values():
		if fighter.pending_pose < 0.0:
			continue
		var time := fighter.pending_pose
		fighter.pending_pose = -1.0
		var force := fighter.force_pose
		fighter.force_pose = false
		var position := fighter.anchor.global_position
		var visible := MOTION.pose_in_view(camera, position)
		var back_in_view := visible and not fighter.pose_was_visible
		fighter.pose_was_visible = visible
		var close_action := fighter.pose_priority and (
			camera == null or camera.global_position.distance_squared_to(position) <= NEAR_ACTION_DISTANCE * NEAR_ACTION_DISTANCE
		)
		var slot := floori(_pose_clock / POSE_INTERVAL + 0.5 * fighter.pose_group)
		# Limit a slow frame to one group even if both 30 Hz slots elapsed.
		var scheduled := fighter.pose_group == _pose_frame_group and slot != fighter.pose_slot
		if force or (visible and (close_action or back_in_view or scheduled)):
			fighter.pose_slot = slot
			if force or not is_equal_approx(time, fighter.avatar.time):
				fighter.avatar.sample_time(time)


func _world(cell: Vector2i) -> Vector3:
	return _courtyard.grid_to_world(cell.x, cell.y)


func _position(fighter: Fighter, point: Vector3) -> void:
	fighter.anchor.global_position = point
	if fighter.allied:
		_home.update_battle_position(fighter.id, point)


func _face(fighter: Fighter, point: Vector3) -> void:
	var forward := point - fighter.anchor.global_position
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		fighter.anchor.global_rotation.y = atan2(forward.x, forward.z)


func _add_status(fighter: Fighter) -> void:
	fighter.status = Node3D.new()
	add_child(fighter.status)
	var color := ALLY if fighter.allied else ENEMY
	var border := _quad(fighter.status, color, Vector2(0.75, 0.138), Vector3.ZERO)
	border.name = "TeamBorder"
	_quad(fighter.status, BG, Vector2(0.72, 0.111), Vector3(0.0, 0.0, 0.002))
	fighter.hp = _quad(fighter.status, HEALTH, Vector2(0.68, 0.050), Vector3(0.0, 0.021, 0.004))
	fighter.shield = _quad(fighter.status, SHIELD, Vector2(0.68, 0.024), Vector3(0.0, -0.028, 0.004))
	fighter.cd = _label_3d(color, 34, 0.004)
	fighter.cd.position = Vector3(0.0, 0.134, 0.0)
	fighter.status.add_child(fighter.cd)


func _set_bars(fighter: Fighter, unit: Dictionary) -> void:
	_set_fill(fighter.hp, float(unit.hp) / float(unit.max_hp))
	_set_fill(fighter.shield, float(unit.shield) / (float(unit.max_hp) * ENGINE.SHIELD_CAP))
	fighter.cd.text = "CD %d" % unit.cd


func _set_fill(bar: MeshInstance3D, ratio: float) -> void:
	var fraction := clampf(ratio, 0.0, 1.0)
	bar.visible = fraction > 0.0
	bar.scale.x = maxf(0.001, 0.68 * fraction)
	bar.position.x = 0.34 * (fraction - 1.0)


func _update_status_facing() -> void:
	var camera := get_viewport().get_camera_3d()
	for fighter: Fighter in _fighters.values():
		if fighter.status.visible:
			fighter.status.global_position = fighter.anchor.global_position + Vector3.UP * fighter.status_height
			if camera != null and not fighter.status.global_position.is_equal_approx(camera.global_position):
				fighter.status.look_at(camera.global_position, Vector3.UP, true)
	if _reading_enabled():
		_effects.showcase.reading.follow(_fighters)


func _quad(parent: Node3D, color: Color, size: Vector2, position: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _bar_mesh
	node.material_override = _unshaded(color)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.scale = Vector3(size.x, size.y, 1.0)
	node.position = position
	parent.add_child(node)
	return node


func _unshaded(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.albedo_color = color
		if color.a < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_materials[color] = material
	return _materials[color]


func _label_3d(color: Color, size: int, pixel_size: float) -> Label3D:
	var label := Label3D.new()
	label.font = _summary.get_theme_font("font")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = size
	label.outline_size = 9
	label.outline_modulate = BG
	label.modulate = color
	label.pixel_size = pixel_size
	return label


func _float_text(point: Vector3, words: String, color: Color, lifetime: float) -> void:
	_effects.floating_text(point, words, color, _summary.get_theme_font("font"), BG, lifetime)


func _settle() -> Dictionary:
	var result := _engine.get_battle_status()
	if result.is_empty() or not result.finished:
		return {"ok": false}
	var settled := _shop.record_battle_outcome(_day_index, result.won, result.enemies_defeated, result.bounty_gold, result.faction_rewards)
	var ai := _board.get_ai_opponent()
	if ai != null and settled.ok and settled.get("applied", false):
		ai.record_battle_result(_day_index, result.won, int(result.player_deaths))
	return settled


func _publish_recovery_roster() -> void:
	post_battle_roster = _engine.get_post_battle_roster()
	for group in ["fallen_allies", "fallen_enemies", "surviving_enemies"]:
		for row: Dictionary in post_battle_roster[group]:
			var allied: bool = row.has("instance_id")
			var fighter: Fighter = _fighters.get(row.get("instance_id", row.get("enemy_id")))
			row.position = _world(row.cell)
			var opposing_edge: Vector3 = _world(Vector2i(row.cell.x, 9 if allied else 0)) - row.position
			row.yaw = atan2(opposing_edge.x, opposing_edge.z) if fighter == null else fighter.anchor.global_rotation.y
			var id: int = row.get("instance_id", row.get("enemy_id"))
			if _recovery_transport.has(id):
				row.transport = _recovery_transport[id]
			if group != "surviving_enemies" and fighter != null and fighter.avatar != null:
				var hips := fighter.avatar._daily_bone_world("Hips")
				row.position = Vector3(hips.x, row.position.y, hips.z)
				var frame := Transform3D(Basis(Vector3.UP, row.yaw), row.position)
				row.battle_pose = EXECUTION.capture_battle_pose(fighter.avatar, frame)
	var carrier: Fighter = _fighters.get(_held_carry.x)
	var victim: Fighter = _fighters.get(_held_carry.y)
	if carrier != null and victim != null and carrier.avatar != null and victim.avatar != null:
		var avatar := carrier.avatar
		var hips := avatar._daily_bone_world("Hips")
		var shoulders := avatar._daily_bone_world("LeftUpperArm") - avatar._daily_bone_world("RightUpperArm")
		var forward := shoulders.cross(Vector3.UP)
		var yaw := atan2(forward.x, forward.z) if forward.length_squared() > 0.001 else carrier.anchor.global_rotation.y
		var frame := Transform3D(Basis(Vector3.UP, yaw), Vector3(hips.x, carrier.floor_y, hips.z))
		post_battle_roster.held_princess = {
			"carrier_id": carrier.id, "victim_id": victim.id, "frame": frame,
			"carrier_pose": EXECUTION.capture_battle_pose(avatar, frame),
			"victim_hips": victim.avatar._daily_bone_world("Hips"),
		}
	post_battle_roster_ready.emit(post_battle_roster.duplicate(true))


func _show_report() -> void:
	if _board != null and _board.get_ai_opponent() != null:
		# Commit both ledgers together once the real fight finishes.
		_settle()
	_publish_recovery_roster()
	_effects.clear_markers()
	_effects.showcase.clear()
	_showcase_queue.clear()
	_showcase_arrows.clear()
	_showcase_areas.clear()
	_roster_timeline.clear()
	_roster_results.clear()
	_roster_healed.clear()
	state = State.REPORT
	_phase.advance_availability_changed.emit()
	auto_play = false
	_update_hud()
	_hud.hide()
	var won: bool = _tick_script.winner == &"player"
	var prev := _shop.get_battle_outcome(_day_index - 1)
	var streak := 1
	if not prev.is_empty():
		streak += int(prev.win_streak if won else prev.loss_streak)
	var recorded := _shop.get_battle_outcome(_day_index)
	if not recorded.is_empty():
		streak = int(recorded.win_streak if won else recorded.loss_streak)
	_report_text.text = "%s  ·  Day %d\n击倒敌军 %d  |  战利品 +%dG  |  %s %d" % [
		"胜利" if won else "战败", _day_index, _tick_script.enemies_defeated,
		_tick_script.bounty_gold, "连胜" if won else "连败", streak,
	]
	_report_text.text += "\n阵营羁绊 +%dG  |  次日免费刷新 +%d" % [_tick_script.faction_gold, _tick_script.faction_free_refreshes]
	_report.show()
	_stats_panel.show_report(_tick_script)


func _cleanup() -> void:
	tactile_pause_ended.emit()
	_end_board_exhibits()
	_clear_execution()
	_recovery_transport.clear()
	for fighter: Fighter in _fighters.values():
		if fighter.weapon != null:
			fighter.weapon.dispose()
		fighter.status.hide()
		fighter.status.queue_free()
		if fighter.avatar == null:
			fighter.anchor.queue_free()
	_fighters.clear()
	_movements.clear()
	_initial.clear()
	_tick_script.clear()
	_showcase_queue.clear()
	_showcase_arrows.clear()
	_showcase_areas.clear()
	_roster_timeline.clear()
	_roster_results.clear()
	_roster_healed.clear()
	_motion_cache.clear()
	_stats.reset([])
	_stats_panel.clear()
	_engine.clear_battle()
	if _effects != null:
		_effects.clear()
		_effects.hide()
		_effects.queue_free()
		_effects = null
	_home.take_board_actors_for_battle(false)
	_shop.battle_roster_locked = false
	_hud.hide()
	_report.hide()
	if _changed_mouse_mode:
		_changed_mouse_mode = false
		Input.mouse_mode = _saved_mouse_mode
	state = State.INACTIVE


func _exit_tree() -> void:
	if _phase != null and _phase.battle_exit_guard == _can_exit_battle:
		_phase.battle_exit_guard = Callable()


func _input(event: InputEvent) -> void:
	if f_ui_blocked.is_valid() and f_ui_blocked.call():
		return
	if state != State.EXECUTION_RESOLVE or not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_SPACE and skip_execution():
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if f_ui_blocked.is_valid() and f_ui_blocked.call():
		return
	if state == State.INACTIVE or not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	match key:
		KEY_N: next_tick()
		KEY_M: _toggle_auto()
		KEY_K: resolve_remaining()
		KEY_V: _stats_panel.toggle_collapsed()
		KEY_F4: set_pose_scheduling(not pose_scheduling_enabled)
		KEY_ENTER, KEY_KP_ENTER:
			if state != State.REPORT:
				return
			enter_rest()
		_: return
	get_viewport().set_input_as_handled()


func _toggle_auto() -> void:
	if state == State.REPORT or state == State.INACTIVE:
		return
	auto_play = not auto_play
	_update_hud()
	if auto_play and state == State.AWAITING_NEXT_TICK:
		next_tick()


func _update_hud() -> void:
	var count := Vector2i(_tick_script.player_alive, _tick_script.enemy_alive)
	var show_new_counts := state in [State.LOADING, State.AWAITING_NEXT_TICK, State.REPORT] or _impacted
	if not show_new_counts:
		count = Vector2i.ZERO
		for fighter: Fighter in _fighters.values():
			if fighter.fall_elapsed < 0.0:
				if fighter.allied:
					count.x += 1
				else:
					count.y += 1
	_summary.text = "Day %d  ·  Tick %d/%d  ·  我方 %d / 敌方 %d%s" % [
		_day_index, _engine.tick, ENGINE.MAX_TICKS, count.x, count.y,
		"  ·  狂热加时" if _tick_script.overdrive.active else "",
	]
	_next.disabled = state != State.AWAITING_NEXT_TICK
	_auto.text = "自动连播 %s [M]" % ("开" if auto_play else "关")


func _build_hud() -> void:
	_bar_mesh.size = Vector2.ONE
	var ui := CanvasLayer.new()
	ui.layer = 6
	add_child(ui)
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bottom := CenterContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -66
	bottom.offset_bottom = -14
	_hud = _panel(bottom)
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 12)
	_hud.add_child(tools)
	_summary = Label.new()
	tools.add_child(_summary)
	_next = _button(tools, "下一 Tick [N]", next_tick)
	_auto = _button(tools, "自动连播 关 [M]", _toggle_auto)
	_button(tools, "直接结算 [K]", resolve_remaining)
	_pose_toggle = _button(tools, _pose_toggle_text(), func(): set_pose_scheduling(not pose_scheduling_enabled))
	_hud.hide()
	var execution_position := CenterContainer.new()
	execution_position.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(execution_position)
	execution_position.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	execution_position.offset_top = -122
	execution_position.offset_bottom = -72
	_execution_banner = _panel(execution_position)
	_execution_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var skip_row := HBoxContainer.new()
	skip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_execution_banner.add_child(skip_row)
	_execution_text = Label.new()
	skip_row.add_child(_execution_text)
	_button(skip_row, "跳过 [Space]", skip_execution)
	_execution_banner.hide()
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_report = _panel(center)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 11)
	_report.add_child(body)
	_report_text = Label.new()
	_report_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(_report_text)
	_button(body, "进入战后休息 15:00+ [Enter]", enter_rest)
	_report.hide()
	_stats = STATS.new()
	_stats_panel = STATS_PANEL.new()
	screen.add_child(_stats_panel)
	_stats_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _panel(parent: Control) -> PanelContainer:
	var card := PanelContainer.new()
	var skin := StyleBoxFlat.new()
	skin.bg_color = Color("#122033ee")
	skin.set_corner_radius_all(10)
	skin.content_margin_left = 15
	skin.content_margin_right = 15
	skin.content_margin_top = 7
	skin.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", skin)
	var typography := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	typography.default_font = font
	typography.default_font_size = 18
	card.theme = typography
	parent.add_child(card)
	return card


func _button(parent: Control, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 32
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
