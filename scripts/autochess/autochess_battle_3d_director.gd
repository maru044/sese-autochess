class_name AutochessBattle3DDirector
extends Node3D

signal post_battle_roster_ready(roster: Dictionary)

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const BATTLE_VFX := preload("res://scripts/autochess/autochess_battle_vfx.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const WEAPON := preload("res://scripts/autochess/autochess_weapon_attachment.gd")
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

enum State { INACTIVE, LOADING, AWAITING_NEXT_TICK, MOVING, ACTING, REPORT }


class Fighter:
	var id := 0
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
var _fighters: Dictionary = {}
var _initial: Array[Dictionary] = []
var _tick_script: Dictionary = {}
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


func next_tick() -> bool:
	if state != State.AWAITING_NEXT_TICK:
		return false
	_tick_script = _engine.step_tick()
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
	_stats.ingest_tick(_tick_script)
	while not _engine.finished:
		_stats.ingest_tick(_engine.step_tick())
	_tick_script = _engine.get_battle_status()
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
	_day_index = _shop.day
	var enemies := _board.get_enemy_wave()
	if enemies.is_empty() or not _engine.start_battle(_shop.board, enemies, 140 if preview else -1, _shop.gold):
		push_error("Could not start PVE battle: " + _engine.last_error)
		return
	_shop.battle_roster_locked = true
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
	elif state == State.MOVING or state == State.ACTING:
		advance_playback(delta)
	_update_falls(delta)
	_sample_idle(delta)
	if pose_scheduling_enabled:
		_flush_poses()
	_update_status_facing()


func advance_playback(delta: float) -> void:
	if state not in [State.MOVING, State.ACTING] or not is_finite(delta) or delta < 0.0:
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
	_face(fighter, _world(Vector2i(unit.cell.x, 9 if fighter.allied else 0)))
	_add_status(fighter)
	_set_bars(fighter, unit)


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


func _start_fall(fighter: Fighter, snap := false) -> void:
	var clip := fighter.down_clip if fighter.down_clip != null else DOWN
	fighter.fall_duration = clip.length
	fighter.fall_elapsed = clip.length if snap else 0.0
	if fighter.status != null:
		fighter.status.hide()
	_motion(fighter, clip)
	if snap and fighter.avatar != null:
		_sample_pose(fighter, clip.length, true, true)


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
			_effects.dash_ribbon(_world(event.from), _world(event.cell), fighter.vfx_tint)
			_position(fighter, _world(event.cell))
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
			if action.get("skill_archetype") == "line_cleave" and not action.get("delayed", false):
				_effects.cleave_beam(start, finish, tint)
		if source.projectile_style == "none":
			_effects.slash_arc(start, finish, tint)
		else:
			_effects.projectile(source.projectile_style, start, finish, tint)
	for event in _tick_script.get("summons", []):
		if event.kind == &"fire" and _fighters.has(event.target_id):
			var target: Fighter = _fighters[event.target_id]
			var marker := _effects.get_turret(event.id)
			var start: Vector3 = marker.global_position if marker != null else _world(event.cell)
			var tint := _fighter_tint(event.get("source_id", 0), ALLY if event.side == &"player" else ENEMY)
			_effects.projectile("orb", start, target.anchor.global_position, tint)


func _fighter_tint(id: int, fallback: Color) -> Color:
	var fighter: Fighter = _fighters.get(id)
	return fighter.vfx_tint if fighter != null else fallback


func _show_impact() -> void:
	_apply_results(_tick_script, false)
	_render_skill_events(_tick_script)
	var damage_by_target := {}
	var impact_tints := {}
	for event in _tick_script.damages:
		var amount: Vector3 = damage_by_target.get(event.target_id, Vector3.ZERO)
		amount += Vector3(event.amount, event.absorbed, 1.0 if event.dodged else 0.0)
		damage_by_target[event.target_id] = amount
		if event.amount + event.absorbed > 0.0 and event.kind != &"hp_cost" and not impact_tints.has(event.target_id):
			impact_tints[event.target_id] = _fighter_tint(event.source_id, SHIELD)
	for id in damage_by_target:
		var fighter: Fighter = _fighters[id]
		var amount: Vector3 = damage_by_target[id]
		var origin := fighter.anchor.global_position
		if impact_tints.has(id):
			_effects.impact_ring(origin, impact_tints[id])
		var label := "闪避" if amount.x + amount.y == 0.0 and amount.z > 0.0 else "−%d" % roundi(amount.x + amount.y)
		var tint := Color("#fff2b5") if amount.x > 0.0 else SHIELD
		_float_text(origin + Vector3.UP * (fighter.status_height + 0.13), label, tint, 1.65)
	var healing_rings := {}
	for entry in _tick_script.heals:
		if entry.amount > 0.0:
			var fighter: Fighter = _fighters[entry.target_id]
			if not healing_rings.has(entry.target_id):
				healing_rings[entry.target_id] = true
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
		var fighter: Fighter = _fighters[id]
		_effects.shield_dome(fighter.anchor.global_position, SHIELD)
	_update_hud()


func _render_skill_events(script: Dictionary) -> void:
	for event in script.get("summons", []):
		match event.kind:
			&"spawn":
				var tint := _fighter_tint(event.get("source_id", 0), ALLY if event.side == &"player" else ENEMY)
				_effects.spawn_turret(event.id, _world(event.cell), tint)
			&"expire":
				_effects.expire_turret(event.id)
	var rings := {}
	for event in script.get("buffs", []):
		match event.kind:
			&"aoe":
				var cell_size := _world(Vector2i.ZERO).distance_to(_world(Vector2i.RIGHT))
				var tint := _fighter_tint(event.get("source_id", 0), AOE)
				_effects.aoe_ring(_world(event.cell), (float(event.radius) + 0.60) * cell_size, tint)
				continue
			&"charge":
				_effects.start_charge(event.zone_id, _world(event.cell), _fighter_tint(event.get("source_id", 0), AOE))
			&"charge_end":
				_effects.end_charge(event.zone_id)
				continue
		var fighter: Fighter = _fighters.get(event.get("target_id"))
		if fighter == null:
			continue
		var word := ""
		var color := TEMPO
		match event.kind:
			&"knockback": _position(fighter, _world(event.cell))
			&"tempo", &"shield_tempo": word = "强化"
			&"hot": word = "缓回"
			&"debuff", &"dot":
				word = "减益" if event.kind == &"debuff" else "异常"
				color = DOT
			&"cd", &"cd_reset": word = "减 CD"
			&"charge": word = "蓄力"
			&"cleanse": word = "净化"
		if word.is_empty():
			continue
		if event.kind in [&"tempo", &"shield_tempo", &"cd", &"cd_reset", &"debuff", &"dot", &"cleanse"] and not rings.has(fighter):
			rings[fighter] = true
			var tint := TEMPO.lerp(ALLY, 0.53) if color == TEMPO else color
			_effects.status_ring(fighter.anchor.global_position, tint)
		_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.68), word, color, 1.25)
	var dot_targets := {}
	for dot in script.get("dots", []):
		var summary: Vector2 = dot_targets.get(dot.target_id, Vector2.ZERO)
		summary.x += float(dot.get("amount", 0.0))
		summary.y = maxf(summary.y, float(dot.kind == &"detonate"))
		dot_targets[dot.target_id] = summary
	for id in dot_targets:
		var fighter: Fighter = _fighters.get(id)
		if fighter != null:
			var summary: Vector2 = dot_targets[id]
			var detonate := summary.y > 0.0
			var color := ENEMY.lerp(DOT, 0.45) if detonate else DOT
			var words := "引爆" if detonate else "持续伤害"
			if summary.x > 0.0:
				words += " −%d" % roundi(summary.x)
			_effects.status_ring(fighter.anchor.global_position, color, 0.79 if detonate else 0.53, 0.10)
			_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.44), words, color, 1.35)


func _finish_tick() -> void:
	for unit in _tick_script.units:
		var fighter: Fighter = _fighters[unit.id]
		if unit.alive:
			_motion(fighter, IDLE)
		elif fighter.fall_elapsed < 0.0:
			_start_fall(fighter)
	if _tick_script.finished:
		_show_report()
	else:
		state = State.AWAITING_NEXT_TICK
		_update_hud()
		if auto_play or (preview and not _preview_has_skill()):
			next_tick()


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
			_motion(fighter, IDLE)
		else:
			_start_fall(fighter, true)


func _update_falls(delta: float) -> void:
	for fighter: Fighter in _fighters.values():
		if fighter.fall_elapsed < 0.0 or fighter.fall_elapsed >= fighter.fall_duration:
			continue
		fighter.fall_elapsed = minf(fighter.fall_duration, fighter.fall_elapsed + delta)
		if fighter.avatar != null:
			_sample_pose(fighter, fighter.fall_elapsed, true, fighter.fall_elapsed >= fighter.fall_duration)


func _sample_idle(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	for fighter: Fighter in _fighters.values():
		if fighter.avatar == null or fighter.avatar.motion_resource != IDLE.resource_path:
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
	return _shop.record_battle_outcome(_day_index, result.won, result.enemies_defeated, result.bounty_gold, result.faction_rewards)


func _show_report() -> void:
	post_battle_roster = _engine.get_post_battle_roster()
	for group in ["fallen_allies", "fallen_enemies", "surviving_enemies"]:
		for row: Dictionary in post_battle_roster[group]:
			var allied: bool = row.has("instance_id")
			var fighter: Fighter = _fighters.get(row.get("instance_id", row.get("enemy_id")))
			row.position = _world(row.cell)
			var opposing_edge: Vector3 = _world(Vector2i(row.cell.x, 9 if allied else 0)) - row.position
			row.yaw = atan2(opposing_edge.x, opposing_edge.z) if fighter == null else fighter.anchor.global_rotation.y
	post_battle_roster_ready.emit(post_battle_roster.duplicate(true))
	_effects.clear_markers()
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


func _unhandled_input(event: InputEvent) -> void:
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
