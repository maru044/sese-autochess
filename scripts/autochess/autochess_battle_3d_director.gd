class_name AutochessBattle3DDirector
extends Node3D

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const WALK := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A05.tres")
const MELEE := preload("res://assets/animations/koikatsu_battle/kk_battle_dual_blades_1_00_attack_00.tres")
const BOW := preload("res://assets/animations/koikatsu_battle/kk_battle_bow_00_attack_00.tres")
const AURA := preload("res://assets/animations/koikatsu_battle/kk_battle_aura_00_attack_00.tres")
const DOWN := preload("res://assets/animations/koikatsu_battle/kk_battle_aura_05_down_00.tres")

const WALK_SPEED := HOME.WALK_SPEED
const ACTION_BEAT := 6.5
const LAUNCH_TIME := 1.9
const IMPACT_TIME := 2.65
const ALLY := Color("#58dcff")
const ENEMY := Color("#ff6385")
const BG := Color("#142434")
const HEALTH := Color("#6fe3b3")
const SHIELD := Color("#74bfff")

enum State { INACTIVE, LOADING, AWAITING_NEXT_TICK, MOVING, ACTING, REPORT }


class Fighter:
	var id := 0
	var allied := true
	var anchor: Node3D
	var avatar: MOTION
	var status: Node3D
	var hp: MeshInstance3D
	var shield: MeshInstance3D
	var cd: Label3D
	var fall_elapsed := -1.0
	var status_height := 2.0


class MovePlayback:
	var fighter: Fighter
	var points := PackedVector3Array()
	var distances := PackedFloat64Array()
	var duration := 0.0
	var segment := 1
	var phase_step := false
	var arrived := false


var state := State.INACTIVE
var auto_play := false
var preview := false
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
var _load_id := 0
var _load_day := 0
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _changed_mouse_mode := false
var _load_path := ""
var _effects: Node3D
var _hud: PanelContainer
var _summary: Label
var _next: Button
var _auto: Button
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
	if _phase.get_phase() == DAY.Phase.BATTLE:
		_start_battle()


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


func resolve_remaining() -> void:
	if state == State.INACTIVE or state == State.REPORT:
		return
	while not _engine.finished:
		_engine.step_tick()
	_tick_script = _engine.get_battle_status()
	_clear_effects()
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
	if state in [State.INACTIVE, State.REPORT] or (_engine.tick > 0 and state == State.AWAITING_NEXT_TICK):
		return true
	var cue := LAUNCH_TIME + 0.25 if shot == 0 else IMPACT_TIME + 0.15
	return state == State.ACTING and _age >= cue


func _on_phase_changed(old: int, next: int, _day: int) -> void:
	if next == DAY.Phase.BATTLE:
		_start_battle()
	elif old == DAY.Phase.BATTLE:
		if state != State.INACTIVE:
			resolve_remaining()
			_settle()
		_cleanup()


func _start_battle() -> void:
	_day_index = _shop.day
	var enemies := _engine.get_wave(_day_index)
	if enemies.is_empty() or not _engine.start_battle(_shop.board, enemies, 140 if preview else -1):
		push_error("Could not start PVE battle: " + _engine.last_error)
		return
	_shop.battle_roster_locked = true
	_home.complete_board_arrivals_immediately()
	_home.take_board_actors_for_battle(true)
	for unit in _shop.board:
		_board.set_unit_arrived_on_board(int(unit.instance_id), true)
	_initial = _engine.get_units()
	_tick_script = _engine.get_battle_status()
	_effects = Node3D.new()
	add_child(_effects)
	auto_play = false
	state = State.LOADING
	_hud.show()
	_update_hud()
	if DisplayServer.get_name() != "headless":
		_saved_mouse_mode = Input.mouse_mode
		_changed_mouse_mode = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	# Finish pending IO after leaving the phase before the director can start another load.
	if state != State.LOADING and not _load_path.is_empty():
		_drain_load()
	if state == State.INACTIVE:
		return
	if state == State.LOADING:
		_prepare_roster()
	elif state == State.MOVING or state == State.ACTING:
		advance_playback(delta)
	_update_falls(delta)
	_sample_idle(delta)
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
		if fighter.avatar != null:
			var duration := fighter.avatar.duration
			var pose := minf(duration, _age * maxf(1.0, duration / ACTION_BEAT))
			if pose >= duration and fighter.avatar.motion_resource != IDLE.resource_path:
				_motion(fighter, IDLE)
			elif pose > fighter.avatar.time:
				fighter.avatar.sample_time(pose)
	if not _launched and _age >= LAUNCH_TIME:
		_launched = true
		_launch_effects()
	if not _impacted and _age >= IMPACT_TIME:
		_impacted = true
		_show_impact()
	if _age >= _action_duration:
		_finish_tick()


func _prepare_roster() -> void:
	if not _load_path.is_empty():
		var status := ResourceLoader.load_threaded_get_status(_load_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var model := _drain_load()
		if _load_day == _day_index:
			var unit := _initial_unit(_load_id)
			if model == null:
				push_error("Could not prepare battle VRM: " + str(unit.char_id))
			_add_fighter(unit, {}, model)
		return
	for unit in _initial:
		if _fighters.has(unit.id):
			continue
		if unit.side == &"player":
			var actor := _home.get_battle_actor(unit.id)
			if actor.is_empty() and not _home.has_battle_actor_failed(unit.id):
				continue
			_add_fighter(unit, actor)
			continue
		var path: String = _shop.get_unit_config(unit.char_id).vrm_path
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			push_error("Could not load battle VRM: " + path)
			_add_fighter(unit, {})
		else:
			_load_id = int(unit.id)
			_load_day = _day_index
			_load_path = path
		return
	if _fighters.size() != _initial.size():
		return
	if _engine.finished:
		_show_report()
	else:
		state = State.AWAITING_NEXT_TICK
		_update_hud()
		if preview or auto_play:
			next_tick()


func _drain_load() -> PackedScene:
	var status := ResourceLoader.load_threaded_get_status(_load_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return null
	var model: PackedScene
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		model = ResourceLoader.load_threaded_get(_load_path) as PackedScene
	_load_path = ""
	return model


func _initial_unit(id: int) -> Dictionary:
	for unit in _initial:
		if unit.id == id:
			return unit
	return {}


func _add_fighter(unit: Dictionary, resident: Dictionary, model: PackedScene = null) -> void:
	var fighter := Fighter.new()
	fighter.id = int(unit.id)
	fighter.allied = unit.side == &"player"
	if not resident.is_empty():
		fighter.anchor = resident.anchor
		fighter.avatar = resident.avatar
	else:
		fighter.anchor = Node3D.new()
		add_child(fighter.anchor)
		if model != null:
			var actor := MOTION.new()
			actor.preview_model = model
			actor.motion_resource = IDLE.resource_path
			actor.preview_pose_only = true
			actor.horizontal_motion_enabled = false
			fighter.anchor.add_child(actor)
			if actor.ready_for_review:
				actor.position.y = float(_shop.get_unit_config(unit.char_id).sole_offset)
				MTOON.apply(actor.character, unit.char_id, true)
				fighter.avatar = actor
			else:
				actor.queue_free()
	if fighter.avatar != null:
		fighter.status_height = clampf(fighter.avatar.target_height * 1.90 + 0.34, 1.8, 2.3)
	_fighters[fighter.id] = fighter
	_position(fighter, _world(unit.cell))
	_face(fighter, _world(Vector2i(unit.cell.x, 9 if fighter.allied else 0)))
	_add_status(fighter)
	_set_bars(fighter, unit)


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
		playback.duration = length / WALK_SPEED
		_move_duration = maxf(_move_duration, playback.duration)
		_movements.append(playback)
		_motion(playback.fighter, WALK)


func _play_moves(elapsed: float, delta: float) -> void:
	var trace := elapsed >= _trail_time
	if trace:
		_trail_time = elapsed + 0.10
	for playback in _movements:
		if playback.arrived:
			continue
		var fighter := playback.fighter
		var distance := elapsed * WALK_SPEED
		while playback.segment < playback.points.size() - 1 and distance >= playback.distances[playback.segment]:
			playback.segment += 1
		var from := playback.points[playback.segment - 1]
		var to := playback.points[playback.segment]
		var direction := to - from
		var yaw := atan2(direction.x, direction.z)
		var travel_delta := minf(delta, maxf(0.0, playback.duration - elapsed + delta))
		fighter.anchor.global_rotation.y = lerp_angle(fighter.anchor.global_rotation.y, yaw, 1.0 - exp(-9.0 * travel_delta))
		if elapsed >= playback.duration:
			playback.arrived = true
			_position(fighter, playback.points[-1])
			_motion(fighter, IDLE)
			continue
		var segment_start := playback.distances[playback.segment - 1]
		var segment_length := playback.distances[playback.segment] - segment_start
		_position(fighter, from.lerp(to, (distance - segment_start) / segment_length))
		if fighter.avatar != null:
			fighter.avatar.sample_time(fmod(elapsed, fighter.avatar.duration))
		if playback.phase_step and trace:
			_flash(fighter.anchor.global_position + Vector3.UP * 0.48, Color(0.31, 0.82, 1.0, 0.32), 0.12, 0.38)


func _begin_actions() -> void:
	state = State.ACTING
	_age = 0.0
	var longest := 0.0
	for action in _tick_script.actions:
		var source: Fighter = _fighters[action.unit_id]
		var target: Fighter = _fighters[action.target_id]
		_face(source, target.anchor.global_position)
		var clip: Animation = MELEE
		match action.class_id:
			"sniper": clip = BOW
			"caster", "support": clip = AURA
		_motion(source, clip)
		longest = maxf(longest, minf(clip.length, ACTION_BEAT))
	_action_duration = maxf(IMPACT_TIME + 0.5, longest) if not _tick_script.actions.is_empty() else 0.35


func _launch_effects() -> void:
	for action in _tick_script.actions:
		var source: Fighter = _fighters[action.unit_id]
		var target: Fighter = _fighters[action.target_id]
		var color := ALLY if source.allied else ENEMY
		if action.kind == &"skill":
			_float_text(source.anchor.global_position + Vector3.UP * (source.status_height + 0.20), action.skill_name, color, 1.45)
		if action.class_id in ENGINE.BACKLINE or source.anchor.global_position.distance_to(target.anchor.global_position) > 1.7:
			_projectile(source.anchor.global_position, target.anchor.global_position, color)


func _show_impact() -> void:
	_apply_results(_tick_script, false)
	var damage_by_target := {}
	for event in _tick_script.damages:
		var amount: Vector3 = damage_by_target.get(event.target_id, Vector3.ZERO)
		amount += Vector3(event.amount, event.absorbed, 1.0 if event.dodged else 0.0)
		damage_by_target[event.target_id] = amount
	for id in damage_by_target:
		var fighter: Fighter = _fighters[id]
		var amount: Vector3 = damage_by_target[id]
		var origin := fighter.anchor.global_position
		if amount.x + amount.y > 0.0:
			_flash(origin + Vector3.UP * 0.92, Color("#fff0a4"), 0.20, 0.44)
		var label := "闪避" if amount.x + amount.y == 0.0 and amount.z > 0.0 else "−%d" % roundi(amount.x + amount.y)
		var tint := Color("#fff2b5") if amount.x > 0.0 else SHIELD
		_float_text(origin + Vector3.UP * (fighter.status_height + 0.13), label, tint, 1.65)
	for entry in _tick_script.heals:
		if entry.amount > 0.0:
			var fighter: Fighter = _fighters[entry.target_id]
			_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.43), "+%d" % roundi(entry.amount), HEALTH, 1.65)
	for entry in _tick_script.shields:
		if entry.amount > 0.0:
			var fighter: Fighter = _fighters[entry.target_id]
			_float_text(fighter.anchor.global_position + Vector3.UP * (fighter.status_height + 0.58), "护盾 +%d" % roundi(entry.amount), SHIELD, 1.65)
	_update_hud()


func _finish_tick() -> void:
	for unit in _tick_script.units:
		var fighter: Fighter = _fighters[unit.id]
		if unit.alive:
			_motion(fighter, IDLE)
		elif fighter.fall_elapsed < 0.0:
			fighter.fall_elapsed = 0.0
			_motion(fighter, DOWN)
			fighter.status.hide()
	if _tick_script.finished:
		_show_report()
	else:
		state = State.AWAITING_NEXT_TICK
		_update_hud()
		if auto_play:
			next_tick()


func _apply_results(result: Dictionary, snap: bool) -> void:
	for unit in result.units:
		var fighter: Fighter = _fighters.get(unit.id)
		if fighter == null:
			continue
		_set_bars(fighter, unit)
		if not snap:
			continue
		_position(fighter, _world(unit.cell))
		_motion(fighter, IDLE if unit.alive else DOWN)
		if not unit.alive:
			fighter.fall_elapsed = DOWN.length
			fighter.status.hide()
			if fighter.avatar != null:
				fighter.avatar.sample_time(fighter.avatar.duration)


func _update_falls(delta: float) -> void:
	for fighter: Fighter in _fighters.values():
		if fighter.fall_elapsed < 0.0 or fighter.fall_elapsed >= DOWN.length:
			continue
		fighter.fall_elapsed = minf(DOWN.length, fighter.fall_elapsed + delta)
		if fighter.avatar != null:
			fighter.avatar.sample_time(fighter.fall_elapsed)


func _sample_idle(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	for fighter: Fighter in _fighters.values():
		if fighter.avatar == null or fighter.avatar.motion_resource != IDLE.resource_path:
			continue
		if camera == null or camera.is_position_in_frustum(fighter.anchor.global_position + Vector3.UP):
			fighter.avatar.sample_time(fmod(fighter.avatar.time + delta, fighter.avatar.duration))


func _motion(fighter: Fighter, clip: Animation) -> void:
	if fighter.avatar != null:
		if fighter.avatar.motion_resource != clip.resource_path:
			fighter.avatar.set_motion(clip.resource_path, false)
		else:
			fighter.avatar.sample_time(0.0)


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


func _projectile(start: Vector3, finish: Vector3, color: Color) -> void:
	var orb := _orb(start + Vector3.UP * 0.95, color, 0.095)
	var tween := orb.create_tween()
	tween.tween_property(orb, "global_position", finish + Vector3.UP * 0.93, IMPACT_TIME - LAUNCH_TIME)
	tween.tween_callback(orb.queue_free)


func _flash(point: Vector3, color: Color, radius: float, lifetime: float) -> void:
	var orb := _orb(point, color, radius)
	var tween := orb.create_tween().set_parallel(true)
	tween.tween_property(orb, "scale", Vector3.ONE * 1.65, lifetime)
	tween.tween_property(orb, "transparency", 1.0, lifetime)
	tween.chain().tween_callback(orb.queue_free)


func _orb(point: Vector3, color: Color, radius: float) -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 12
	shape.rings = 6
	var orb := MeshInstance3D.new()
	orb.mesh = shape
	orb.material_override = _unshaded(color)
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_effects.add_child(orb)
	orb.global_position = point
	return orb


func _float_text(point: Vector3, words: String, color: Color, lifetime: float) -> void:
	var label := _label_3d(color, 45, 0.0045)
	label.text = words
	_effects.add_child(label)
	label.global_position = point
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "global_position", point + Vector3.UP * 0.47, lifetime)
	tween.tween_property(label, "modulate:a", 0.0, lifetime * 0.42).set_delay(lifetime * 0.58)
	tween.chain().tween_callback(label.queue_free)


func _clear_effects() -> void:
	if _effects != null:
		for child in _effects.get_children():
			child.queue_free()


func _settle() -> Dictionary:
	var result := _engine.get_battle_status()
	if result.is_empty() or not result.finished:
		return {"ok": false}
	return _shop.record_battle_outcome(_day_index, result.winner == &"player", result.enemies_defeated, result.bounty_gold)


func _show_report() -> void:
	state = State.REPORT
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
	_report.show()


func _cleanup() -> void:
	for fighter: Fighter in _fighters.values():
		fighter.status.hide()
		fighter.status.queue_free()
		if not fighter.allied or fighter.avatar == null:
			fighter.anchor.hide()
			_detach_visual_meshes(fighter.anchor)
			fighter.anchor.queue_free()
	_fighters.clear()
	_movements.clear()
	if _effects != null:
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
	for fighter: Fighter in _fighters.values():
		if not fighter.allied and is_instance_valid(fighter.anchor):
			_detach_visual_meshes(fighter.anchor)


func _detach_visual_meshes(anchor: Node3D) -> void:
	for mesh: MeshInstance3D in anchor.find_children("*", "MeshInstance3D", true, false):
		mesh.mesh = null


func _unhandled_input(event: InputEvent) -> void:
	if state == State.INACTIVE or not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	match key:
		KEY_N: next_tick()
		KEY_M: _toggle_auto()
		KEY_K: resolve_remaining()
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
	var count := _engine.get_battle_status()
	var show_new_counts := state in [State.LOADING, State.AWAITING_NEXT_TICK, State.REPORT] or _impacted
	if not show_new_counts:
		var previous := Vector2i.ZERO
		for fighter: Fighter in _fighters.values():
			if fighter.fall_elapsed < 0.0:
				if fighter.allied:
					previous.x += 1
				else:
					previous.y += 1
		count.player_alive = previous.x
		count.enemy_alive = previous.y
	_summary.text = "Day %d  ·  Tick %d/%d  ·  我方 %d / 敌方 %d%s" % [
		_day_index, _engine.tick, ENGINE.MAX_TICKS, count.player_alive, count.enemy_alive,
		"  ·  狂热加时" if count.overdrive.active else "",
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