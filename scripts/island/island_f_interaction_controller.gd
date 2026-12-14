class_name IslandFInteractionController
extends Node

const HUD := preload("res://scripts/ui/sea_glass_hud.gd")
## F-key character interaction menu, max-2 follower controller, split Light/Honban H with COC D100 check,
## Replace-Top ("换我上"), props, matchmaking Yuri, context-adaptive menus, and LLM dialogue integration.

const LOGIC := preload("res://scripts/autochess/autochess_f_interaction_logic.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const H_CTRL := preload("res://scripts/island/island_h_interaction_controller.gd")
const AUTONOMOUS := preload("res://scripts/island/island_autonomous_h_controller.gd")
const DESIRE := preload("res://scripts/autochess/autochess_desire_system.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const LLM_PANEL := preload("res://scripts/ai/llm_panel.gd")
const LLM_CLIENT := preload("res://scripts/ai/game_llm_client.gd")
const API_SETTINGS := preload("res://scripts/ui/title_api_settings.gd")
const SHOP_VIEW := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const BATTLE := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const TACTILE := preload("res://scripts/island/island_tactile_interaction_controller.gd")
const SPEECH := preload("res://scripts/island/island_speech_bubble_controller.gd")
const EXHIBIT_SECONDS := 28.0
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")

signal menu_open_changed(open: bool)
signal world_modal_opening

var logic: LOGIC = LOGIC.new()
var llm_panel: LLM_PANEL
var assistant_tools: Node
var api_settings: API_SETTINGS

var _player: PLAYER
var _residents: RESIDENTS
var _h_interaction: H_CTRL
var _autonomous: AUTONOMOUS
var _phase: DAY_PHASE
var _shop: SHOP
var _shop_controller: SHOP_VIEW
var _spa_recovery: RECOVERY
var _tactile: TACTILE
var _speech: SPEECH
var _battle: BATTLE
var _external_blocked: Callable = Callable()

var _layer: CanvasLayer
var _prompt_panel: HUD.Strip
var _menu_panel: PanelContainer
var _menu_scroll: ScrollContainer
var _modal_surface: Control
var _card_title: Label
var _card_sub: Label
var _desire_bar: ProgressBar
var _desire_label: Label
var _feedback_label: Label
var _action_box: VBoxContainer
var _items_box: VBoxContainer
var _items_expanded := false

var _hover_target: Dictionary = {}
var _active_target: Dictionary = {}
var _menu_open := false
var _held_resident_id := 0
var _follower_states: Dictionary = {}
var _clock := 0.0
var _prior_tactile_id := 0
var _prior_tactile_climax := false
var _api_layer: CanvasLayer
var _modal_locked := false
var _prior_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _honban_button: Button
var _chat_target: Dictionary = {}
var _pending_speech: Dictionary = {}


func _ready() -> void:
	_build_ui()


func bind(player: PLAYER, residents: RESIDENTS, h_interaction: H_CTRL, autonomous: AUTONOMOUS,
		phase: DAY_PHASE, shop: SHOP, shop_controller: SHOP_VIEW = null, spa_recovery: RECOVERY = null,
		tactile: TACTILE = null, speech: SPEECH = null, external_blocked: Callable = Callable(), battle: BATTLE = null) -> void:
	_player = player
	_residents = residents
	_h_interaction = h_interaction
	_autonomous = autonomous
	_phase = phase
	_shop = shop
	if shop != null:
		logic.token_store = shop.token_store
	_shop_controller = shop_controller
	_spa_recovery = spa_recovery
	_tactile = tactile
	_speech = speech
	_battle = battle
	_external_blocked = external_blocked
	if is_instance_valid(_battle):
		_battle.tactile_pause_ended.connect(_on_battle_resumed)
	if _shop != null:
		_shop.transaction_finished.connect(_on_transaction)
	if _phase != null and not _phase.phase_changed.is_connected(_on_phase_changed):
		_phase.phase_changed.connect(_on_phase_changed)


func is_menu_open() -> bool:
	return _menu_open


func is_ui_open() -> bool:
	var llm_vis := is_instance_valid(llm_panel) and llm_panel.visible
	var api_vis := is_instance_valid(api_settings) and api_settings.visible
	return _menu_open or llm_vis or api_vis


func open_assistant() -> void:
	if is_ui_open() or not is_instance_valid(llm_panel) or not is_instance_valid(assistant_tools):
		return
	if (_external_blocked.is_valid() and _external_blocked.call()) or _h_interaction.assignment_active:
		return
	if is_instance_valid(_spa_recovery) and _spa_recovery.master_body != 0:
		return
	_chat_target = {}
	llm_panel.open_panel(LLM_CLIENT.ASSISTANT, "island_assistant", {"npc_name": "游戏助手"})
	_sync_player_lock()


func open_api_settings() -> void:
	if not is_instance_valid(api_settings):
		return
	api_settings.open()
	if is_instance_valid(llm_panel):
		llm_panel.set_process_input(false)
	close_menu()
	_sync_player_lock()


func handle_escape() -> bool:
	if is_instance_valid(api_settings) and api_settings.handle_escape():
		return true
	if is_instance_valid(llm_panel) and llm_panel.handle_escape():
		return true
	if _menu_open:
		close_menu()
		return true
	return false


func close_interaction_ui() -> void:
	_pending_speech.clear()
	close_menu()
	if is_instance_valid(llm_panel) and llm_panel.visible:
		llm_panel.close_panel()
	if is_instance_valid(api_settings) and api_settings.visible:
		api_settings.close_panel()
	_sync_player_lock()


func _on_phase_changed(_old_phase: int, new_phase: int, _day_index: int) -> void:
	close_interaction_ui()
	if is_instance_valid(_autonomous):
		for id: int in logic.remote_eggs:
			var actor: DESIRE.ActorState = _autonomous.desire.actors.get(str(id))
			if actor != null and actor.remote_reaction:
				_autonomous.interrupt_actor(id)
	logic.clear_bitch_duty()
	if new_phase in [DAY_PHASE.Phase.BATTLE_PREP, DAY_PHASE.Phase.BATTLE, DAY_PHASE.Phase.MORNING_SHOP]:
		release_all_followers()


func _on_transaction(operation: StringName, result: Dictionary) -> void:
	if operation == &"start_new_run" and result.get("ok", false):
		close_interaction_ui()
		release_all_followers()
		logic.reset_run()
		_prior_tactile_id = 0
		_prior_tactile_climax = false


func _on_battle_resumed() -> void:
	if _active_target.get("battle", false) or _chat_target.get("battle", false):
		close_interaction_ui()


func is_signal_follower(id: int) -> bool:
	return logic.is_follower(id) and is_instance_valid(_residents) and _residents.owns_resident_control(id, RESIDENTS.CONTROL_FOLLOWER)


func has_signal_followers() -> bool:
	return logic.followers.any(is_signal_follower)


func signal_duty_active(id: int) -> bool:
	return logic.is_bitch_duty(id)


func handoff_follower_to_signal(id: int) -> bool:
	if not is_signal_follower(id) or not _residents.take_follower_signal_lease(id):
		return false
	logic.remove_follower(id)
	_follower_states.erase(id)
	return true


func restore_follower_after_signal(id: int) -> void:
	if logic.followers.size() >= LOGIC.MAX_FOLLOWERS or not is_instance_valid(_residents):
		return
	if _residents.begin_autonomous_control(id, RESIDENTS.CONTROL_FOLLOWER):
		logic.add_follower(id)


func release_all_followers() -> void:
	for fid: int in logic.followers:
		if is_instance_valid(_residents):
			_residents.end_autonomous_control(fid, RESIDENTS.CONTROL_FOLLOWER)
	logic.clear_followers()
	_follower_states.clear()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if is_ui_open():
		if _menu_open and key == KEY_F and event.pressed and not event.echo:
			close_menu()
		get_viewport().set_input_as_handled()
		return
	if key != KEY_F or not event.pressed or event.echo or _is_externally_blocked():
		return
	if not _hover_target.is_empty():
		open_menu_for_target(_hover_target)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_clock += delta
	_poll_tactile_memory()
	_step_bitch_duty_desire(delta)
	_step_remote_eggs(delta)
	_prune_followers()

	if _menu_open or (is_instance_valid(llm_panel) and llm_panel.visible):
		if not _menu_open and llm_panel.client.route == LLM_CLIENT.ASSISTANT:
			_prompt_panel.hide()
			return
		var focused := _active_target if _menu_open else _chat_target
		var live := _resolve_live_target(focused)
		if live.is_empty():
			close_interaction_ui()
			return
		if _menu_open:
			_active_target = live
			_refresh_menu_ui(false)
		_step_held_resident_facing(delta)
		if is_instance_valid(_prompt_panel):
			_prompt_panel.visible = false
		return

	if is_ui_open() or _is_externally_blocked() or _player == null:
		_hover_target.clear()
		if is_instance_valid(_prompt_panel):
			_prompt_panel.visible = false
		return

	_flush_speech()
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var forward := -cam.global_basis.z if cam != null else Vector3.FORWARD
	var candidates := collect_candidates()
	if cam != null:
		candidates = candidates.filter(func(row: Dictionary) -> bool:
			return cam.is_position_in_frustum(row.position + Vector3.UP * 0.65))
	candidates = candidates.filter(func(row: Dictionary) -> bool:
		return not logic.select_target([row], _player.global_position,forward).is_empty() and _f_target_visible(row))
	_hover_target = logic.select_target(candidates, _player.global_position, forward)
	if is_instance_valid(_prompt_panel):
		if _hover_target.is_empty():
			_prompt_panel.visible = false
		else:
			_prompt_panel.text = "[F] 与 %s 互动" % str(_hover_target.get("display_name", "角色"))
			_prompt_panel.visible = true


func _is_externally_blocked() -> bool:
	if is_instance_valid(_player) and _player.is_riding_amber:
		return true
	if is_instance_valid(_shop_controller) and _shop_controller.has_refresh_focus():
		return true
	if _external_blocked.is_valid() and bool(_external_blocked.call()):
		return true
	if is_instance_valid(_h_interaction) and (_h_interaction.assignment_active or not _h_interaction.get_master_anchor().is_empty()):
		return true
	return is_instance_valid(_player) and (_player.corpse_dragging or _player.daily_walk_target.is_finite())


func _poll_tactile_memory() -> void:
	if _tactile == null or not is_instance_valid(_tactile):
		return
	var contact := _tactile.get_resident_contact_progress()
	if contact.is_empty():
		_prior_tactile_id = 0
		_prior_tactile_climax = false
		return
	var owner_id: int = contact.id
	var arousal: float = contact.arousal
	var is_climax: bool = contact.climax
	if is_climax and (owner_id != _prior_tactile_id or not _prior_tactile_climax):
		logic.record_tactile(owner_id, true, _clock)
		_prior_tactile_id = owner_id
		_prior_tactile_climax = true
	elif arousal >= 0.35 and owner_id != _prior_tactile_id:
		logic.record_tactile(owner_id, false, _clock)
		_prior_tactile_id = owner_id
	_prior_tactile_climax = is_climax


func _step_remote_eggs(delta: float) -> void:
	if logic.remote_eggs.is_empty() or not is_instance_valid(_autonomous):
		return
	if _phase.get_phase() == DAY_PHASE.Phase.BATTLE:
		logic.remote_eggs.clear()
		return
	var roster := {}
	for id: int in logic.remote_eggs.keys():
		var egg: Dictionary = logic.remote_eggs[id]
		egg.remaining -= delta
		if egg.remaining > 0:
			continue
		egg.remaining = logic.rng.randf_range(8.0, 12.0)
		if roster.is_empty():
			roster = _residents.autonomous_roster()
		var row: Dictionary = roster.get(id, {})
		if row.is_empty() or row.char_id != egg.char_id:
			logic.remote_eggs.erase(id)
			continue
		if not row.present or not row.eligible or row.control_owner != &"" or not _h_interaction.find_actor_group(id).is_empty():
			continue
		if _autonomous.desire.remote_pulse(str(id)) and is_instance_valid(_speech):
			_speech.request_interaction_line(id, "唔，等我缓一缓。", false, true)


func _step_bitch_duty_desire(delta: float) -> void:
	if _autonomous == null or _autonomous.desire == null:
		return
	for id: int in logic.bitch_duty:
		if logic.is_bitch_duty(id):
			_autonomous.desire.apply_tactile_boost(str(id), delta, 1.2)


const FOLLOW_WALK_SPEED := 2.45
const FOLLOW_RUN_SPEED := 5.15
const FOLLOW_COLLISION_MASK := 1 | 8
const FOLLOW_REPATH_DISTANCE := 1.2
var _follow_clearance_capsule := CapsuleShape3D.new()


func _physics_process(delta: float) -> void:
	if not is_ui_open() and not _is_externally_blocked():
		_step_followers(delta)


func _prune_followers() -> void:
	if not is_instance_valid(_residents):
		return
	for id: int in logic.followers.duplicate():
		if not _residents.owns_resident_control(id, RESIDENTS.CONTROL_FOLLOWER):
			logic.remove_follower(id)
			_follower_states.erase(id)


func _step_followers(delta: float) -> void:
	if logic.followers.is_empty() or not is_instance_valid(_player) or not is_instance_valid(_residents):
		return
	if _phase != null and _phase.get_phase() in [DAY_PHASE.Phase.BATTLE_PREP, DAY_PHASE.Phase.BATTLE]:
		return
	var space := _player.get_world_3d().direct_space_state
	for i in logic.followers.size():
		var id: int = logic.followers[i]
		if _residents.owns_resident_control(id, RESIDENTS.CONTROL_FOLLOWER):
			_step_single_follower(id, i, _player.global_position, space, delta)


func _follow_destination(player_pos: Vector3, slot_index: int) -> Vector3:
	var forward := _player.visual.global_basis.z.slide(Vector3.UP).normalized()
	var lateral := 0.0 if logic.followers.size() < 2 else (-0.72 if slot_index == 0 else 0.72)
	return player_pos - forward * 1.95 + Vector3.UP.cross(forward) * lateral


func _step_single_follower(fid: int, slot_index: int, player_pos: Vector3,
		space: PhysicsDirectSpaceState3D, delta: float) -> void:
	var current := _residents.get_resident_position(fid)
	if not current.is_finite() or delta <= 0.0:
		return
	var desired := _follow_destination(player_pos, slot_index)
	var goal := _follow_ground_point(desired, space, 0.68)
	if not goal.is_finite() or not _has_follow_los(player_pos, goal, space) or (space != null and not _can_catch_up(goal, space)):
		goal = player_pos
	var state: Dictionary = _follower_states.get(fid, {})
	if state.is_empty():
		state = {"route": PackedVector3Array(), "goal": Vector3.INF, "stalled": 0.0,
			"previous_player": player_pos, "lead_velocity": Vector3.ZERO, "speed": 0.0,
			"score": INF, "progress_target": Vector3.INF, "next_plan": 0.0,
			"on_graph": false, "route_plans": 0}
		_follower_states[fid] = state
	# Sample the actual leader displacement; ignore jumps/warps, do not teleport the follower.
	var leader_delta := (player_pos - Vector3(state.previous_player)).slide(Vector3.UP)
	state.previous_player = player_pos
	var measured := leader_delta / delta if leader_delta.length() < maxf(0.5, 8.0 * delta) else Vector3.ZERO
	var leader_braked := measured.length() < .12 and float(state.get("last_lead_speed",0.0)) >= .12
	state.last_lead_speed = measured.length()
	if measured.length() > .20:
		state.coast = false
		state.parked = false
	state.lead_velocity = Vector3(state.lead_velocity).lerp(measured, 1.0 - exp(-12.0 * delta))
	state.next_plan = maxf(0.0, float(state.next_plan) - delta)
	var route: PackedVector3Array = state.route
	var fallback := goal.is_equal_approx(player_pos)
	var cross_floor := absf(current.y - goal.y) > 0.75
	var needs_route := cross_floor or not _has_follow_los(current, goal, space)
	# Commit to the stair circuit until the player is reachable at the same elevation.
	# Re-planning on each tread used to send the actor back toward its nearest node.
	if not route.is_empty() and not cross_floor and not needs_route and (Vector3(state.goal).distance_to(goal) > 1.2 or current.distance_to(goal)<2.5):
		route.clear()
	if route.is_empty() and (needs_route or state.stalled > 0.7) and state.next_plan <= 0.0:
		route = _residents.spa_route(current, goal)
		state.goal = goal
		state.on_graph = _residents.follower_at_route_node(current)
		state.next_plan = 0.4
		state.stalled = 0.0
		state.progress_target = Vector3.INF
		state.route_plans += 1
	while not route.is_empty() and current.distance_to(route[0]) < (0.10 if route.size()>1 else 0.16):
		state.on_graph = _residents.follower_at_route_node(route[0])
		route.remove_at(0)
	if not route.is_empty() and route.size() == 1 and Vector3(state.goal).distance_to(goal)>FOLLOW_REPATH_DISTANCE:
		route.clear()
	state.route = route
	var target := goal if route.is_empty() else route[0]
	# Respect the existing surveyed daily graph: authored stair centres already
	# encode tread heights. Ground rays on these edges can hit the riser above.
	var authored_edge := not route.is_empty() and bool(state.on_graph) and _residents.follower_at_route_node(target)
	var offset := target-current
	var remaining := offset.length() if authored_edge else offset.slide(Vector3.UP).length()
	var final_leg := route.is_empty() or (route.size()==1 and target.distance_to(goal)<.2)
	var clearance := 1.85 if final_leg and fallback else .06
	var error := maxf(0.0,remaining-clearance)
	var steer := offset.normalized() if authored_edge else _follow_steer_direction(current,target,space)
	# A stationary leader makes its virtual slot stop instantly. Let the
	# follower finish a short braking stride instead of snapping to zero at it.
	if leader_braked and final_leg and not fallback and error < .7 and float(state.speed) > .30:
		state.coast = true
	if bool(state.get("coast",false)):
		var brake_speed := move_toward(float(state.speed),0.,24.0*delta)
		var coast_dir:Vector3 = state.get("travel_dir",steer)
		var coast_next := _follow_apply_environment(current,target,coast_dir*brake_speed*delta,space,delta)
		var coast_gap := coast_next.distance_to(player_pos)
		if coast_gap < 1.58 or not final_leg:
			coast_next = current
			brake_speed = 0.0
		state.speed = brake_speed
		if brake_speed <= .04:
			state.coast = false
			state.parked = coast_next.distance_to(goal)<.40
		_residents.step_follower_motion(fid,coast_next,player_pos,coast_next.distance_squared_to(current)>.000001,delta)
		return
	if bool(state.get("parked",false)) and final_leg and current.distance_to(goal)<.40:
		_residents.step_follower_motion(fid,current,player_pos,false,delta)
		return
	if steer.length_squared()>.0001:
		state.travel_dir=steer.slide(Vector3.UP).normalized()
	var feed := Vector3(state.lead_velocity).dot(steer) if final_leg else 0.0
	var wanted := clampf(feed + 2.5 * error, 0.0, FOLLOW_RUN_SPEED)
	if not final_leg:
		wanted = clampf(current.distance_to(goal)*1.2,FOLLOW_WALK_SPEED,FOLLOW_RUN_SPEED)
	elif error < .025 and feed < .12:
		wanted = 0.0
	state.speed = move_toward(float(state.speed), wanted, (6.5 if wanted>float(state.speed) else 7.5)*delta)
	var distance_step := minf(float(state.speed)*delta,error if final_leg else remaining)
	var next := current + steer * distance_step if authored_edge else _follow_apply_environment(current,target,steer*distance_step,space,delta)
	var progress := next.distance_to(target)
	if not Vector3(state.progress_target).is_equal_approx(target):
		state.progress_target = target
		state.score = progress
		state.stalled = 0.0
	elif distance_step > .0015:
		if progress < float(state.score) - .055:
			state.score = progress
			state.stalled = 0.0
		else:
			state.stalled += delta
			if state.stalled > 1.0:
				state.route = PackedVector3Array()
				state.next_plan = 0.0
	else:
		state.stalled = 0.0
	_residents.step_follower_motion(fid,next,player_pos,next.distance_squared_to(current)>.000001,delta)


func _has_follow_los(from_pos: Vector3, to_pos: Vector3, space: PhysicsDirectSpaceState3D) -> bool:
	if space == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(
		from_pos + Vector3.UP * 0.85,
		to_pos + Vector3.UP * 0.85,
		FOLLOW_COLLISION_MASK
	)
	if _player != null:
		q.exclude = [_player.get_rid()]
	return space.intersect_ray(q).is_empty()


func _follow_steer_direction(cur_pos: Vector3, target_pos: Vector3, space: PhysicsDirectSpaceState3D) -> Vector3:
	var desired := Vector3(target_pos.x - cur_pos.x, 0.0, target_pos.z - cur_pos.z)
	if desired.length_squared() < 0.0004:
		return Vector3.ZERO
	var desired_dir := desired.normalized()
	if space == null:
		return desired_dir
	var origin := cur_pos + Vector3.UP * 0.55
	var exclude: Array[RID] = []
	if _player != null:
		exclude.append(_player.get_rid())
	var avoidance := Vector3.ZERO
	for ang: float in [30.0, -30.0, 60.0, -60.0]:
		var ray_dir := desired_dir.rotated(Vector3.UP, deg_to_rad(ang))
		var ray_len := 0.62 if absf(ang) < 40.0 else 0.46
		var q := PhysicsRayQueryParameters3D.create(origin, origin + ray_dir * ray_len, FOLLOW_COLLISION_MASK)
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var norm := Vector3(hit.normal.x, 0.0, hit.normal.z)
			if norm.length_squared() > 0.001:
				var hit_pos: Vector3 = hit.position
				var w: float = 1.0 - (hit_pos.distance_to(origin) / ray_len)
				avoidance += norm.normalized() * w
			else:
				var side := -1.0 if ang > 0.0 else 1.0
				avoidance += desired_dir.rotated(Vector3.UP, side * deg_to_rad(90.0)) * 0.5
	var final_dir := desired_dir + avoidance * 0.85
	final_dir.y = 0.0
	return final_dir.normalized() if final_dir.length_squared() > 0.001 else desired_dir


func _follow_apply_environment(cur_pos: Vector3, target_dest: Vector3, step_vec: Vector3,
		space: PhysicsDirectSpaceState3D, delta: float) -> Vector3:
	var effective := step_vec
	if space != null and effective.length_squared() > 0.00001:
		var origin := cur_pos + Vector3.UP * 0.55
		var exclude: Array[RID] = []
		if _player != null:
			exclude.append(_player.get_rid())
		var q := PhysicsRayQueryParameters3D.create(origin, origin + effective.normalized() * 0.45, FOLLOW_COLLISION_MASK)
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var wnorm := Vector3(hit.normal.x, 0.0, hit.normal.z)
			if wnorm.length_squared() > 0.001:
				var slide := effective.slide(wnorm.normalized())
				slide.y = 0.0
				if slide.length_squared() > 0.0001:
					var sq := PhysicsRayQueryParameters3D.create(origin, origin + slide.normalized() * 0.4, FOLLOW_COLLISION_MASK)
					sq.exclude = exclude
					if space.intersect_ray(sq).is_empty():
						effective = slide.normalized() * effective.length()
					else:
						effective = Vector3.ZERO
				else:
					effective = Vector3.ZERO
			else:
				effective = Vector3.ZERO

	var next_pos := cur_pos + effective
	# Snap Y to actual floor/stair tread below next_pos; fallback smoothly toward target_dest.y
	if space != null:
		var gq := PhysicsRayQueryParameters3D.create(next_pos + Vector3.UP * 1.05, next_pos - Vector3.UP * 1.45, FOLLOW_COLLISION_MASK)
		if _player != null:
			gq.exclude = [_player.get_rid()]
		var ghit := space.intersect_ray(gq)
		if not ghit.is_empty():
			next_pos.y = move_toward(cur_pos.y, float(ghit.position.y), 6.0 * delta)
		else:
			return cur_pos
	else:
		next_pos.y = move_toward(cur_pos.y, target_dest.y, 4.0 * delta)
	return next_pos


func _follow_ground_point(point: Vector3, space: PhysicsDirectSpaceState3D, tolerance: float) -> Vector3:
	if space == null:
		return point
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * tolerance,
		point - Vector3.UP * tolerance, FOLLOW_COLLISION_MASK, [_player.get_rid()])
	var hit := space.intersect_ray(query)
	return Vector3(hit.position) if not hit.is_empty() and Vector3(hit.normal).y > 0.5 else Vector3.INF


func _can_catch_up(point: Vector3, space: PhysicsDirectSpaceState3D) -> bool:
	var capsule := _follow_clearance_capsule
	if not is_equal_approx(capsule.radius,.29):
		capsule.radius = .29
		capsule.height = 1.42
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform.origin = point + Vector3.UP * 0.76
	query.collision_mask = FOLLOW_COLLISION_MASK
	query.exclude = [_player.get_rid()]
	return space.intersect_shape(query, 1).is_empty()


func _step_held_resident_facing(delta: float) -> void:
	if _held_resident_id == 0 or _residents == null or _player == null:
		return
	if _residents.autonomous_is_occupying_furniture(_held_resident_id):
		return
	var cur_pos := _residents.get_resident_position(_held_resident_id)
	if cur_pos.is_finite():
		_residents.step_follower_motion(_held_resident_id, cur_pos, _player.global_position, false, delta, RESIDENTS.CONTROL_F_MENU)


func _release_held_resident() -> void:
	if _held_resident_id != 0 and is_instance_valid(_residents):
		_residents.end_autonomous_control(_held_resident_id, RESIDENTS.CONTROL_F_MENU)
	_held_resident_id = 0


func collect_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var phase_val := int(_phase.get_phase()) if _phase != null else DAY_PHASE.Phase.MORNING_SHOP
	if phase_val == DAY_PHASE.Phase.BATTLE:
		if is_instance_valid(_battle):
			for row: Dictionary in _battle.collect_f_interaction_units():
				var id: int = row.instance_id
				var target := _enrich_resident_candidate(id, row, row.position, phase_val)
				target.merge({"mode": "board_unit", "activity_label": "棋盘战斗停顿中",
					"battle": true, "identity": row.identity, "stats": row.stats}, true)
				out.append(target)
		return out
	if is_instance_valid(_residents):
		var roster := _residents.autonomous_roster()
		for id: int in roster:
			var row: Dictionary = roster[id]
			var stage := _h_interaction.find_actor_group(id) if is_instance_valid(_h_interaction) else {}
			if not stage.is_empty():
				if stage.ready and not stage.includes_master:
					var target := _enrich_resident_candidate(id, row, stage.position, phase_val)
					target.identity = stage.stage_id
					target.can_replace_top = stage.can_replace_top
					out.append(target)
				continue
			var avatar := _residents.autonomous_avatar(id)
			if not row.present or row.control_owner == RESIDENTS.CONTROL_F_STAGE or not is_instance_valid(avatar) or not avatar.is_visible_in_tree() or avatar.is_queued_for_deletion():
				continue
			if row.deployed and _residents.get_resident_state(id) != RESIDENTS.ResidentState.ON_BOARD_READY:
				continue
			var target := _enrich_resident_candidate(id, row, row.position, phase_val)
			target.identity = avatar.get_instance_id()
			out.append(target)

	if is_instance_valid(_shop_controller) and phase_val == DAY_PHASE.Phase.MORNING_SHOP:
		for index in _shop.offers.size():
			var pos := _shop_controller.get_pedestal_world_position(index)
			if not pos.is_finite():
				continue
			var offer := _shop_controller.get_slot_offer(index)
			var char_id := str(offer.character_id)
			var target := _enrich_resident_candidate(-(1000 + index), offer.merged({"char_id": char_id}), pos, phase_val)
			target.merge({"mode": "shop_pedestal", "cost": offer.cost, "slot_index": index,
				"offer_identity": offer.offer_identity, "side_label": "商店候补", "activity_label": "商店站台展示中"}, true)
			out.append(target)

	if is_instance_valid(_spa_recovery) and phase_val == DAY_PHASE.Phase.POST_BATTLE_REST:
		for id: int in _spa_recovery.bodies:
			if not _spa_recovery.can_begin_master_carry(id):
				continue
			var body: RECOVERY.Body = _spa_recovery.bodies[id]
			var pos := body.model.get_hips_world_position()
			out.append({
				"mode": "corpse_down", "instance_id": id, "identity": body.model.get_instance_id(),
				"char_id": str(body.model.current_character_id), "display_name": body.name, "star": body.star,
				"side_label": "战败躯壳", "activity_label": "等待送往 B1 SPA 池", "position": pos,
			})
	return out


func _f_target_visible(row: Dictionary) -> bool:
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		return false
	var eye := _player.global_position + Vector3.UP * 1.18
	var feet: Vector3 = row.position
	if eye.slide(Vector3.UP).distance_squared_to(feet.slide(Vector3.UP)) < .04:
		return true
	var space := _player.get_world_3d().direct_space_state
	var torso := .63 if row.get("mode","") == "corpse_down" else .85
	# Sample chest and shoulder. A dining tabletop or a narrow horizontal rail
	# should not make a visible person disappear; a solid wardrobe blocks both.
	for h: float in [torso,torso+.30]:
		var end := feet + Vector3.UP*h
		end = end.move_toward(eye,minf(.22,eye.distance_to(end)*.12))
		var ray := PhysicsRayQueryParameters3D.create(eye,end,FOLLOW_COLLISION_MASK,[_player.get_rid()])
		if space.intersect_ray(ray).is_empty():
			return true
	return false


func _resolve_live_target(old: Dictionary, require_sight := false) -> Dictionary:
	if old.is_empty() or not is_instance_valid(_player):
		return {}
	for row: Dictionary in collect_candidates():
		if row.instance_id != old.instance_id or row.mode != old.mode or row.char_id != old.char_id:
			continue
		if row.mode == "shop_pedestal":
			if not is_same(row.offer_identity, old.get("offer_identity")):
				continue
		elif row.get("identity", 0) != old.get("identity", 0):
			continue
		if not logic.select_target([row], _player.global_position, Vector3.FORWARD).is_empty() and (not require_sight or _f_target_visible(row)):
			return row
	return {}


func _enrich_resident_candidate(id: int, row: Dictionary, pos: Vector3, phase_val: int) -> Dictionary:
	var char_id := str(row.get("char_id", ""))
	var unit_row := _lookup_unit_catalog(char_id)
	var display_name := str(row.get("display_name", unit_row.get("display_name", char_id)))
	var is_enemy := bool(row.get("is_enemy", false)) or str(row.get("faction", "")) == "enemy"
	var star := int(row.get("star", 1))

	var desire_snap := {
		"desire": 0.0,
		"state": DESIRE.State.IDLE,
		"is_sage": false,
		"sage_timer": 0.0,
		"partner_id": "",
		"anchor_id": "",
	}
	if _autonomous != null and _autonomous.desire != null:
		desire_snap = _autonomous.desire.get_actor_snapshot(str(id))

	var h_group := _h_interaction.find_actor_group(id) if _h_interaction != null else {}
	var mode := "villa_resident"
	var activity_label := "别墅自由漫步"
	if not h_group.is_empty():
		if not bool(h_group.get("includes_master", false)):
			mode = "paired_h_npc"
			activity_label = "正在双人 H 中"
		else:
			activity_label = "正在与 Master 互动中"
	elif phase_val in [DAY_PHASE.Phase.BATTLE_PREP, DAY_PHASE.Phase.BATTLE] and bool(row.get("deployed", false)):
		mode = "board_unit"
		activity_label = "棋盘备战中" if phase_val == DAY_PHASE.Phase.BATTLE_PREP else "棋盘战斗停顿中"
	elif logic.is_follower(id):
		activity_label = "跟随 Master 中"
	elif int(desire_snap.state) == DESIRE.State.SOLO_MASTURBATE:
		activity_label = "原地自慰展示中"
	elif int(desire_snap.state) == DESIRE.State.ENDURE_PAUSE:
		activity_label = "性欲高涨忍耐中"
	elif bool(desire_snap.is_sage):
		activity_label = "贤者时间余韵中"
	elif is_instance_valid(_residents) and _residents.autonomous_is_occupying_furniture(id):
		var seat := _residents.get_daily_slot(id)
		activity_label = "在 SPA 泡池中" if seat.begins_with("spa_") else "落座休息中"

	return {
		"mode": mode,
		"instance_id": id,
		"char_id": char_id,
		"display_name": display_name,
		"star": star,
		"faction_name": str(unit_row.get("faction_name", "")),
		"class_name": str(unit_row.get("class_name", "")),
		"skill_name": str(unit_row.get("skill_name", "")),
		"skill_summary": str(unit_row.get("skill_summary", "")),
		"side_label": "今日对手" if is_enemy else "己方棋子",
		"activity_label": activity_label,
		"position": pos,
		"desire": float(desire_snap.desire),
		"is_sage": bool(desire_snap.is_sage),
		"sage_timer": float(desire_snap.sage_timer),
		"h_group": h_group,
		"revived_today": bool(row.get("revived_today", false)),
		"location_zone": _residents.follower_location_zone(id) if is_instance_valid(_residents) else "",
	}


func _lookup_unit_catalog(char_id: String) -> Dictionary:
	return _shop.get_unit_config(char_id) if _shop != null else {}


func open_menu_for_target(target: Dictionary) -> void:
	if is_instance_valid(_player) and _player.is_riding_amber:
		return
	if _external_blocked.is_valid() and _external_blocked.call():
		return
	var live := _resolve_live_target(target,true)
	if live.is_empty():
		_hover_target = {}
		return
	if is_instance_valid(_tactile):
		_tactile.interrupt()
	_release_held_resident()
	_active_target = live
	_menu_open = true
	_items_expanded = false
	var id: int = live.instance_id
	if live.mode == "villa_resident" and id > 0 and not logic.is_follower(id):
		var state: int = _autonomous.desire.get_actor_snapshot(str(id)).state if is_instance_valid(_autonomous) else DESIRE.State.IDLE
		if state not in [DESIRE.State.PAIRED_H, DESIRE.State.SOLO_MASTURBATE]:
			if is_instance_valid(_autonomous):
				_autonomous.interrupt_actor(id)
			if _residents.begin_autonomous_control(id, RESIDENTS.CONTROL_F_MENU):
				_held_resident_id = id
	_show_feedback("")
	_refresh_menu_ui()
	_menu_scroll.scroll_vertical = 0
	_menu_panel.show()
	_sync_player_lock()
	menu_open_changed.emit(true)


func close_menu(keep_hold := false) -> void:
	if not _menu_open:
		return
	_menu_open = false
	_items_expanded = false
	if not keep_hold:
		_release_held_resident()
	_active_target = {}
	if is_instance_valid(_menu_panel):
		_menu_panel.hide()
	_sync_player_lock()
	menu_open_changed.emit(false)


func _on_llm_panel_closed() -> void:
	_chat_target = {}
	_release_held_resident()
	_sync_player_lock()


func _on_api_panel_closed() -> void:
	if is_instance_valid(llm_panel):
		llm_panel.set_process_input(true)
		llm_panel.restore_draft_focus()
	_sync_player_lock()


func _sync_player_lock() -> void:
	var locked := is_ui_open()
	if locked == _modal_locked:
		return
	if locked:
		world_modal_opening.emit()
	_modal_locked = locked
	if is_instance_valid(_modal_surface):
		_modal_surface.visible = locked
	if is_instance_valid(_player):
		_player.set_tactical_input_locked(locked or (_external_blocked.is_valid() and bool(_external_blocked.call())))
	if locked:
		_prior_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if is_instance_valid(_tactile):
			_tactile.interrupt()
		if is_instance_valid(_speech):
			_speech.clear_all()
	else:
		Input.mouse_mode = _prior_mouse_mode


func _exit_tree() -> void:
	_release_held_resident()
	release_all_followers()
	if _modal_locked:
		Input.mouse_mode = _prior_mouse_mode
		if is_instance_valid(_player):
			_player.set_tactical_input_locked(false)


func _refresh_menu_ui(rebuild := true) -> void:
	if _active_target.is_empty() or not is_instance_valid(_menu_panel):
		return
	var id := int(_active_target.get("instance_id", 0))
	# Re-pull live desire state for resident targets
	if str(_active_target.get("mode", "")) in ["villa_resident", "paired_h_npc", "board_unit"] and _autonomous != null and _autonomous.desire != null:
		var snap := _autonomous.desire.get_actor_snapshot(str(id))
		_active_target["desire"] = float(snap.desire)
		_active_target["is_sage"] = bool(snap.is_sage)
		_active_target["sage_timer"] = float(snap.sage_timer)

	var name_str := str(_active_target.get("display_name", "角色"))
	var faction := str(_active_target.get("faction_name", ""))
	var cls := str(_active_target.get("class_name", ""))
	var star := int(_active_target.get("star", 1))
	var side := str(_active_target.get("side_label", ""))
	var duty_tag := " · [母狗当番]" if logic.is_bitch_duty(id) else ""
	_card_title.text = "%s  %s%s" % [name_str, "★".repeat(maxi(1, star)), duty_tag]
	var parts: Array[String] = []
	if not side.is_empty():
		parts.append(side)
	if not faction.is_empty():
		parts.append(faction)
	if not cls.is_empty():
		parts.append(cls)
	parts.append(str(_active_target.get("activity_label", "")))
	_card_sub.text = " · ".join(parts)

	var desire := float(_active_target.get("desire", 0.0))
	var is_sage := bool(_active_target.get("is_sage", false))
	_desire_bar.value = desire
	if is_sage:
		_desire_label.text = "贤者时间剩余 %ds" % int(ceil(float(_active_target.get("sage_timer", 0.0))))
	elif desire >= 70.0:
		_desire_label.text = "性欲 %d%% · 性欲高涨" % int(round(desire))
	elif desire >= 45.0:
		_desire_label.text = "性欲 %d%% · 微微动情" % int(round(desire))
	else:
		_desire_label.text = "性欲 %d%% · 平静" % int(round(desire))

	var day_index: int = _phase._day_index if _phase != null else 1
	if not rebuild:
		if is_instance_valid(_honban_button):
			var will := logic.compute_honban_wil(_active_target, day_index, _clock)
			_honban_button.text = "要求本番（已合意 · 直接同意）" if will.has_consent else ("要求本番（COC 检定 · %d%%）" % int(will.target_wil))
		return
	_honban_button = null
	for c in _action_box.get_children():
		_action_box.remove_child(c)
		c.queue_free()
	var other_fid := _nearest_match_partner(id)
	var oldest_fid := logic.followers[0] if not logic.followers.is_empty() else 0
	var ctx := {
		"day_index": day_index,
		"now_sec": _clock,
		"other_follower_name": _display_name_for_id(other_fid),
		"match_partner_id": other_fid,
		"oldest_follower_name": _display_name_for_id(oldest_fid),
		"matchmaking_available": _follower_nearby(other_fid),
	}
	var actions := logic.build_menu_actions(_active_target, ctx)
	for act: Dictionary in actions:
		var btn := _make_menu_button(str(act.label), _on_action_pressed.bind(act))
		_action_box.add_child(btn)
		if act.id == "honban_h":
			_honban_button = btn

	if _can_give_gift(_active_target):
		_action_box.add_child(_make_menu_button("赠送精致礼盒（余 %d）" % logic.token_store.gift_count, _use_item.bind("gift_box", id)))
	_rebuild_items_drawer(id)


func _can_give_gift(target: Dictionary) -> bool:
	return logic.token_store.gift_count > 0 and target.get("mode") in ["villa_resident", "board_unit"] and _phase.get_phase() != DAY_PHASE.Phase.BATTLE and int(target.instance_id) > 0


func _rebuild_items_drawer(id: int) -> void:
	for c in _items_box.get_children():
		_items_box.remove_child(c)
		c.queue_free()
	_items_box.visible = _items_expanded
	if not _items_expanded:
		return
	_items_box.add_child(_make_menu_button("🍰 催情小甜点（性欲 +45）", _use_item.bind("dessert", id)))
	_items_box.add_child(_make_menu_button("🧊 冰镇薄荷水（清除贤者时间）", _use_item.bind("mint_water", id)))
	if logic.token_store.is_unlocked("remote_egg"):
		var caption := "关闭跳蛋" if logic.remote_eggs.has(id) else "开启跳蛋"
		_items_box.add_child(_make_menu_button(caption, _use_item.bind("remote_egg", id)))
	if not logic.token_store.is_unlocked("bitch_duty_collar"):
		return
	var collar_lbl := "🎀 摘下当番项圈（结束母狗当番）" if logic.is_bitch_duty(id) else "🎀 佩戴当番项圈（母狗当番 · 本番 +50）"
	_items_box.add_child(_make_menu_button(collar_lbl, _use_item.bind("collar", id)))


func _on_action_pressed(act: Dictionary) -> void:
	var live := _resolve_live_target(_active_target,true)
	if live.is_empty():
		close_menu()
		return
	_active_target = live
	var action_id := str(act.get("id", ""))
	var target_id := int(_active_target.get("instance_id", 0))
	var pos: Vector3 = _active_target.get("position", _player.global_position if _player != null else Vector3.ZERO)

	match action_id:
		"chat":
			_open_llm_chat(_active_target)
		"solo_exhibit":
			_trigger_solo_exhibit(target_id)
		"light_h":
			_trigger_light_h(target_id, pos)
		"honban_h":
			_trigger_honban_h()
		"replace_top":
			_trigger_replace_top()
		"stop_h":
			var h_group: Dictionary = _active_target.get("h_group", {})
			if _h_interaction != null and not h_group.is_empty():
				_h_interaction.stop_performance(str(h_group.anchor_id))
			close_menu()
		"follow_toggle":
			_toggle_follower(target_id)
		"matchmake_yuri":
			_trigger_matchmake_yuri(int(act.get("partner_id", 0)), target_id, pos)
		"give_items":
			_items_expanded = not _items_expanded
			_rebuild_items_drawer(target_id)
		"shop_buy":
			var slot: int = _active_target.get("slot_index", -1)
			if is_instance_valid(_shop_controller) and _shop_controller.purchase_slot(slot, _active_target.offer_identity):
				close_menu()
			else:
				_show_feedback("购买失败，请确认金币和备战席。")
		"inspect_stats":
			_show_feedback(_board_stats_text(_active_target))
		"carry_princess", "carry_ots":
			var body := _active_target
			close_menu()
			var carry_mode := &"princess" if action_id == "carry_princess" else &"ots"
			if is_instance_valid(_spa_recovery) and not _spa_recovery.start_master_carry(target_id, carry_mode):
				open_menu_for_target(body)
				_show_feedback("现在抱不起来，请靠近一些再试。")


func _board_stats_text(target: Dictionary) -> String:
	var stats: Dictionary = target.get("stats", {})
	if stats.is_empty():
		stats = ENGINE.scaled_stats(_lookup_unit_catalog(target.char_id), int(target.star))
	if stats.is_empty():
		return "暂时没有可查看的棋子资料。"
	var max_hp := int(round(float(stats.max_hp)))
	var hp := int(round(float(stats.get("hp", max_hp))))
	return "生命 %d / %d · 攻击 %d · 护盾 %d · 射程 %d 格\n%s：%s" % [
		hp, max_hp, roundi(float(stats.atk)), roundi(float(stats.shield)), int(stats.range),
		target.skill_name, target.skill_summary]


func _trigger_solo_exhibit(target_id: int) -> void:
	var started := false
	match str(_active_target.get("mode", "")):
		"shop_pedestal":
			started = is_instance_valid(_shop_controller) and _shop_controller.start_pedestal_exhibit(_active_target.slot_index, EXHIBIT_SECONDS)
		"board_unit":
			if _active_target.get("battle", false):
				started = is_instance_valid(_battle) and _battle.start_board_exhibit(target_id, EXHIBIT_SECONDS)
			else:
				started = _residents.start_board_exhibit(target_id, EXHIBIT_SECONDS)
		"villa_resident":
			if is_instance_valid(_autonomous) and _autonomous.desire.actors.has(str(target_id)):
				_release_held_resident()
				_end_follower(target_id)
				started = _autonomous.desire.force_solo_masturbate(str(target_id), EXHIBIT_SECONDS)
	if started:
		close_menu()
	else:
		_show_feedback("她现在不方便展示，请稍后再试。")


func _trigger_light_h(target_id: int, pos: Vector3) -> void:
	if not is_instance_valid(_h_interaction) or target_id <= 0:
		return
	var result := _h_interaction.start_master_f_h(target_id, LOGIC.LIGHT_H_CATEGORIES, pos)
	if result.ok:
		_end_follower(target_id)
		close_menu()
	else:
		_show_feedback("附近暂时没有合适的轻度侍奉点位，可以去客厅或套房再试。")


func _trigger_honban_h(forced_roll := -1) -> Dictionary:
	if not is_instance_valid(_h_interaction) or _active_target.is_empty():
		return {}
	var day_index: int = _phase._day_index if _phase != null else 1
	var check := logic.roll_honban_check(_active_target, day_index, _clock, forced_roll)
	var target_id := int(_active_target.get("instance_id", 0))
	if check.passed:
		var result := _h_interaction.start_master_f_h(target_id, LOGIC.HONBAN_CATEGORIES, _active_target.position)
		if result.ok:
			_end_follower(target_id)
			close_menu()
		else:
			var outcome := "已合意" if check.has_consent else ("%d / %d · %s" % [
				check.roll, check.target_wil, "大成功" if check.critical == "critical_pass" else "通过"])
			_show_feedback("🎲 %s。附近暂时没有合适的本番点位，可以去套房再试。" % outcome)
	else:
		var partner_id := _nearest_match_partner(target_id)
		var yuri_tip := "\n也可以请 %s 来帮忙打个圆场。" % _display_name_for_id(partner_id) if _follower_nearby(partner_id) else ""
		var verdict := "大失败" if check.critical == "critical_fail" else "婉拒"
		_show_feedback("🎲 本番检定：%d / %d（%s）\n她想先从轻度侍奉开始。%s" % [check.roll, check.target_wil, verdict, yuri_tip])
		_queue_speech(target_id, "今天先轻一点，好吗？")
	_refresh_menu_ui(false)
	return check


func _trigger_replace_top() -> void:
	var group: Dictionary = _active_target.get("h_group", {})
	if not is_instance_valid(_h_interaction) or group.is_empty():
		return
	var result := _h_interaction.replace_top_with_master(str(group.anchor_id), int(group.stage_id))
	if result.ok:
		close_menu()
	else:
		_show_feedback("当前动作无法换位，原演出会继续。")


func _end_follower(id: int) -> void:
	if logic.remove_follower(id):
		_residents.end_autonomous_control(id, RESIDENTS.CONTROL_FOLLOWER)
		_follower_states.erase(id)


func _nearest_match_partner(target_id:int) -> int:
	var best:=0
	var best_d:=INF
	for fid:int in logic.followers:
		if fid == target_id or not _follower_nearby(fid) or not _residents.owns_resident_control(fid,RESIDENTS.CONTROL_FOLLOWER):
			continue
		var d:=_residents.get_resident_position(fid).distance_squared_to(_player.global_position)
		if d < best_d:
			best=fid
			best_d=d
	return best


func _follower_nearby(id: int) -> bool:
	if id == 0 or not is_instance_valid(_player) or not is_instance_valid(_residents) or not logic.is_follower(id):
		return false
	return _residents.get_resident_position(id).distance_to(_player.global_position) <= LOGIC.INTERACT_RADIUS + 0.6


func _toggle_follower(target_id: int) -> void:
	if target_id <= 0 or not is_instance_valid(_residents):
		return
	if logic.is_follower(target_id):
		_end_follower(target_id)
		_show_feedback("已取消跟随。")
	else:
		_release_held_resident()
		if not _residents.begin_autonomous_control(target_id, RESIDENTS.CONTROL_FOLLOWER):
			_show_feedback("她现在走不开，请稍后再试。")
			return
		var result := logic.add_follower(target_id, true)
		var replaced := int(result.get("replaced_id", 0))
		if replaced != 0:
			_residents.end_autonomous_control(replaced, RESIDENTS.CONTROL_FOLLOWER)
			_follower_states.erase(replaced)
		_show_feedback("已加入随行（%d/%d）。" % [logic.followers.size(), LOGIC.MAX_FOLLOWERS])
	_refresh_menu_ui()


func _trigger_matchmake_yuri(partner_id: int, target_id: int, pos: Vector3) -> void:
	if not is_instance_valid(_h_interaction) or partner_id == target_id or not _follower_nearby(partner_id) or not _residents.owns_resident_control(partner_id,RESIDENTS.CONTROL_FOLLOWER):
		_show_feedback("原来的随行同伴已不在身边，请重新选择。")
		_refresh_menu_ui()
		return
	var result := _h_interaction.start_yuri_pair_h(partner_id, target_id, pos)
	if result.ok:
		_end_follower(partner_id)
		_end_follower(target_id)
		close_menu()
	else:
		_show_feedback("附近暂时没有适合两人的点位，可以换个房间再试。")


func _use_item(item_id: String, target_id: int) -> void:
	var live := _resolve_live_target(_active_target,true)
	if live.is_empty() or target_id <= 0 or live.instance_id != target_id or _phase.get_phase() == DAY_PHASE.Phase.BATTLE:
		close_menu()
		return
	if item_id == "gift_box":
		if _can_give_gift(live) and logic.token_store.consume_gift(live.char_id, _shop.day):
			_queue_speech(target_id, "好漂亮的礼盒，谢谢主人！", true)
			_show_feedback("%s收下了礼盒，本番配合度加成已达 +%d。" % [live.display_name, logic.token_store.get_honban_bonus(live.char_id)])
			_refresh_menu_ui()
		return
	if live.mode != "villa_resident":
		close_menu()
		return
	_active_target = live
	match item_id:
		"dessert":
			if _autonomous != null and _autonomous.desire != null:
				var next_d := _autonomous.desire.add_desire(str(target_id), 45.0, 95.0)
				get_tree().call_group(&"sea_glass_audio", &"play_ui", "gift_give")
				_queue_speech(target_id, "谢谢，甜点很好吃。")
				_show_feedback("🍰 已喂食催情小甜点，当前性欲升至 %d%%！" % int(round(next_d)))
		"mint_water":
			if _autonomous != null and _autonomous.desire != null:
				var cleared := _autonomous.desire.clear_sage(str(target_id))
				get_tree().call_group(&"sea_glass_audio", &"play_ui", "gift_give")
				if cleared:
					_queue_speech(target_id, "好清爽，谢谢。")
				_show_feedback("🧊 已喝下冰镇薄荷水，贤者时间已清除！" if cleared else "🧊 她喝了口冰镇薄荷水，现在本来就精力充沛哦~")
		"remote_egg":
			if not logic.token_store.is_unlocked(item_id):
				return
			get_tree().call_group(&"sea_glass_audio", &"play_ui", "token_buy")
			if logic.remote_eggs.has(target_id):
				logic.remote_eggs.erase(target_id)
			else:
				logic.remote_eggs[target_id] = {"char_id":live.char_id, "remaining":logic.rng.randf_range(8.0,12.0)}
		"collar":
			if not logic.token_store.is_unlocked("bitch_duty_collar"):
				return
			get_tree().call_group(&"sea_glass_audio", &"play_ui", "token_buy")
			var next_duty := not logic.is_bitch_duty(target_id)
			logic.set_bitch_duty(target_id, next_duty)
			_queue_speech(target_id, "我知道了。" if next_duty else "嗯，收好了。")
			_show_feedback("🎀 已佩戴当番项圈，进入【母狗当番】（本番意愿 +50）！" if next_duty else "🎀 已摘下当番项圈，恢复平常状态~")
	_refresh_menu_ui()


func _queue_speech(id: int, line: String, happy := false) -> void:
	if is_instance_valid(_speech) and (happy or not _pending_speech.get("happy", false)):
		_pending_speech = {"id": id, "line": line, "happy":happy, "expires": _clock + 7.0}


func _flush_speech() -> void:
	if _pending_speech.is_empty():
		return
	if (_pending_speech.happy or _clock < float(_pending_speech.expires)) and is_instance_valid(_speech):
		_speech.request_interaction_line(int(_pending_speech.id), str(_pending_speech.line), _pending_speech.happy)
	_pending_speech.clear()


static func dialogue_action_name(profile: Dictionary) -> String:
	return H_CTRL.clean_action_name(profile)


func build_llm_context(target: Dictionary) -> Dictionary:
	var id := int(target.get("instance_id", 0))
	var day_text := "Day %d · %s" % [_phase._day_index, _phase.get_clock_text()] if _phase != null else "Day 1 · 10:00"
	var pos: Vector3 = target.get("position", Vector3.ZERO)
	var loc := _infer_villa_location(pos,target)
	var desire := float(target.get("desire", 0.0))
	var is_sage := bool(target.get("is_sage", false))
	var desire_desc := "贤者时间余韵中" if is_sage else ("性欲高涨（%d%%）" % int(round(desire)) if desire >= 70.0 else ("微微动情（%d%%）" % int(round(desire)) if desire >= 45.0 else "平静（%d%%）" % int(round(desire))))
	var h_desc := ""
	var h_group: Dictionary = target.get("h_group", {})
	if not h_group.is_empty():
		var partners: Array[String] = []
		for sid: Variant in h_group.get("slots", []):
			var s_int := int(sid)
			if s_int != id:
				partners.append("Master" if s_int == H_CTRL.MASTER_ID else _display_name_for_id(s_int))
		var anchor_id := str(h_group.get("anchor_id", ""))
		var anim_id := str(h_group.get("animation", ""))
		var action := _h_interaction.catalog.get_animation_profile(anim_id) if is_instance_valid(_h_interaction) else {}
		var anchor := _h_interaction.catalog.get_anchor(anchor_id) if is_instance_valid(_h_interaction) else {}
		var with_whom := "" if partners.is_empty() else "与" + "、".join(partners)
		h_desc = "正在%s%s进行亲密互动（动作：%s）" % [
			anchor.get("name", "现场"), with_whom, dialogue_action_name(action)]
	var tac := logic.get_tactile_memory_tag(id, _clock)
	var tac_desc := "刚才被 Master 摸到轻颤高潮，余韵未消" if tac == "climax" else ("刚才被 Master 揉胸/揉胯下挑逗过，脸颊微红" if tac == "aroused" else "")
	var battle_mem := "今天 14:00 战败后刚被送进 B1 SPA 池无损复苏" if bool(target.get("revived_today", false)) else ""
	var faction := str(target.get("faction_name", ""))
	var cls := str(target.get("class_name", ""))
	var star := int(target.get("star", 1))
	var fc_str := "%s · %s · %d★" % [faction, cls, star] if not faction.is_empty() else "%d★" % star
	var sname := str(target.get("skill_name", ""))
	var sdesc := str(target.get("skill_summary", ""))
	var extra := {"nearby_characters": "", "follower_state": "", "run_and_battle_summary": "", "context_role_note": ""}
	if is_instance_valid(assistant_tools):
		extra.merge(assistant_tools.dialogue_context(target), true)
	return extra.merged({
		"character_id": str(target.get("char_id", "")),
		"npc_name": str(target.get("display_name", "角色")),
		"faction_and_class": fc_str,
		"unit_side": str(target.get("side_label", "")),
		"skill_info": ("%s（%s）" % [sname, sdesc]) if not sname.is_empty() else "",
		"current_day_phase": day_text,
		"dialogue_location": loc,
		"current_activity": str(target.get("activity_label", "")),
		"desire_state": desire_desc,
		"gift_memory": "今天刚收到主人送的精致礼盒，对主人的亲密提议格外配合。" if _shop != null and logic.token_store.recent_gift_chars.get(target.get("char_id", ""), 0) == _shop.day and _shop.day > 0 else "",
		"bitch_duty_state": "当前佩戴当番项圈，处于【母狗当番】发情配合状态" if logic.is_bitch_duty(id) else "",
		"h_partner_and_action": h_desc,
		"recent_tactile_memory": tac_desc,
		"today_battle_memory": battle_mem,
	})


const DIALOGUE_SHARED_SCOPE := "villa_story"


func _open_llm_chat(target: Dictionary) -> void:
	if not is_instance_valid(llm_panel):
		_show_feedback("LLM 对话面板尚未初始化。")
		return
	var ctx := build_llm_context(target)
	_chat_target = target
	llm_panel.open_panel(LLM_CLIENT.DIALOGUE, DIALOGUE_SHARED_SCOPE, ctx)
	close_menu(true)
	_sync_player_lock()


const F_ZONE_NAMES := {
	"lounge":"L1 开放休息客厅", "connector":"L1 东侧连廊", "west_garden":"L1 西侧花园与正门入口",
	"dining":"L1 全海景餐厅", "spectator":"L2 东侧观战看台", "round_pool":"L2 露天圆池",
	"seabar":"L2 海景酒吧", "rainforest":"L2 南向雨林花园", "northwest_walk":"L2 西北观景廊",
	"spa":"B1 复活 SPA 温泉池", "l2_suite_01":"L2 一号客房", "l2_suite_02":"L2 二号客房",
	"l2_suite_03":"L2 三号客房", "l2_suite_04":"L2 四号客房",
}

func _infer_villa_location(pos: Vector3, target: Dictionary = {}) -> String:
	var mode := str(target.get("mode",""))
	if mode == "shop_pedestal":
		return "L1 五格召唤商店"
	if mode == "board_unit" or mode == "corpse_down":
		return "L1 中央 10×10 磨砂海玻璃棋盘"
	var seated_zone := str(target.get("location_zone",""))
	if F_ZONE_NAMES.has(seated_zone):
		return F_ZONE_NAMES[seated_zone]
	# Attribute unseated actors by floor and the bounds of the actual authored
	# room's activity/approach points, not the first matching east/west quadrant.
	if is_instance_valid(_residents):
		var zone := _residents.follower_location_zone_at(pos)
		if F_ZONE_NAMES.has(zone):
			return F_ZONE_NAMES[zone]
	if pos.y < 2.2:
		return "B1 淋浴区木步道" if pos.z < 75.2 else "B1 复活 SPA 温泉池"
	if pos.y >= 6.5:
		if pos.x >= 72.0:
			return "L2 东侧观战露台与露天圆池"
		if pos.z >= 71.0:
			return "L2 南向雨林花园"
		return "L2 共享双人套房区"
	if pos.x >= 60.0 and pos.x <= 72.0 and pos.z >= 58.0 and pos.z <= 70.0:
		return "L1 中央 10×10 磨砂海玻璃棋盘"
	if pos.x < 59.5:
		return "L1 西侧花园与正门入口"
	if pos.z < 57.5:
		return "L1 五格召唤商店"
	if pos.x > 72.0:
		return "L1 全海景餐厅与观海窗廊"
	return "L1 休息大厅"


func _display_name_for_id(id: int) -> String:
	if id == 0 or _residents == null:
		return ""
	var roster := _residents.autonomous_roster()
	if roster.has(id):
		var row: Dictionary = roster[id]
		var char_id := str(row.get("char_id", ""))
		var unit_row := _lookup_unit_catalog(char_id)
		return str(row.get("display_name", unit_row.get("display_name", char_id)))
	return str(id)


func _show_feedback(msg: String) -> void:
	if not is_instance_valid(_feedback_label):
		return
	_feedback_label.text = msg
	_feedback_label.visible = not msg.is_empty()


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "FInteractionUI"
	_layer.layer = 22
	add_child(_layer)

	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 16

	# 1. Bottom-center proximity prompt
	_prompt_panel = HUD.strip(_layer, HUD.Lane.INTERACTION)

	_modal_surface = Control.new()
	_modal_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(_modal_surface)
	_modal_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_surface.hide()

	# 2. Compact right-side Sea-Glass F interaction menu
	_menu_panel = PanelContainer.new()
	_menu_panel.theme = theme
	_menu_panel.visible = false
	_menu_panel.anchor_left = 1.0
	_menu_panel.anchor_right = 1.0
	_menu_panel.anchor_top = 0.5
	_menu_panel.anchor_bottom = 0.5
	_menu_panel.offset_left = -364.0
	_menu_panel.offset_right = -20.0
	_menu_panel.offset_top = -220.0
	_menu_panel.offset_bottom = -220.0
	# The glass is also a child of the panel. Inset only the content branch.
	_menu_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_menu_panel.minimum_size_changed.connect(func(): _menu_panel.size.y = _menu_panel.get_combined_minimum_size().y)
	_layer.add_child(_menu_panel)
	var menu_glass := HUD.GLASS.hud_surface(_menu_panel, 24)
	menu_glass.set_shader_parameter("top_tint", Color("#e6f9ffea"))
	menu_glass.set_shader_parameter("low_tint", Color("#c8eff7e2"))

	var content := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		content.add_theme_constant_override("margin_" + edge, 20 if edge in ["left","right"] else 18)
	_menu_panel.add_child(content)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 7)
	content.add_child(stack)
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	stack.add_child(hdr)
	_card_title = Label.new()
	_card_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_title.add_theme_font_override("font", HUD.GLASS.font())
	_card_title.add_theme_font_size_override("font_size", 22)
	_card_title.add_theme_color_override("font_color", HUD.INK)
	hdr.add_child(_card_title)
	var close_btn := _make_menu_button("✕", close_menu)
	close_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close_btn.custom_minimum_size = Vector2(36, 34)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for state in ["normal", "hover"]:
		var box := close_btn.get_theme_stylebox(state)
		box.content_margin_left = 4
		box.content_margin_right = 4
	hdr.add_child(close_btn)

	# Keep the header accessible when a long list or feedback expands.
	_menu_scroll = ScrollContainer.new()
	_menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(_menu_scroll)
	var bar := _menu_scroll.get_v_scroll_bar()
	for state in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#c0e5ed" if state == "scroll" else "#65aec0")
		style.set_content_margin_all(3)
		style.set_corner_radius_all(3)
		bar.add_theme_stylebox_override(state, style)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 7)
	_menu_scroll.add_child(vbox)
	vbox.minimum_size_changed.connect(func():
		_menu_scroll.custom_minimum_size.y = minf(510.0, vbox.get_combined_minimum_size().y))

	_card_sub = Label.new()
	_card_sub.add_theme_font_override("font", HUD.GLASS.font())
	_card_sub.add_theme_font_size_override("font_size", 14)
	_card_sub.add_theme_color_override("font_color", HUD.GLASS.SECONDARY)
	_card_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_card_sub)

	_desire_label = Label.new()
	_desire_label.add_theme_font_override("font", HUD.GLASS.font())
	_desire_label.add_theme_font_size_override("font_size", 14)
	_desire_label.add_theme_color_override("font_color", Color("#b2497a"))
	vbox.add_child(_desire_label)

	_desire_bar = ProgressBar.new()
	_desire_bar.max_value = 100.0
	_desire_bar.show_percentage = false
	_desire_bar.custom_minimum_size.y = 9
	var track := HUD.GLASS.box(Color("#c6dce6aa"), Color.WHITE, 5)
	track.set_border_width_all(1)
	var fill := HUD.GLASS.box(Color("#f08ab8"), Color.WHITE, 5)
	fill.set_border_width_all(1)
	_desire_bar.add_theme_stylebox_override("background", track)
	_desire_bar.add_theme_stylebox_override("fill", fill)
	vbox.add_child(_desire_bar)

	_feedback_label = Label.new()
	_feedback_label.visible = false
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.add_theme_font_override("font", HUD.GLASS.font())
	_feedback_label.add_theme_font_size_override("font_size", 14)
	_feedback_label.add_theme_color_override("font_color", Color("#1d6b82"))
	vbox.add_child(_feedback_label)

	_action_box = VBoxContainer.new()
	_action_box.add_theme_constant_override("separation", 7)
	vbox.add_child(_action_box)

	_items_box = VBoxContainer.new()
	_items_box.add_theme_constant_override("separation", 5)
	_items_box.visible = false
	vbox.add_child(_items_box)

	# 3. Embedded LLM Dialogue Panel & API Settings Overlay
	llm_panel = LLM_PANEL.new()
	llm_panel.name = "VillaLlmPanel"
	llm_panel.escape_managed = true
	add_child(llm_panel)
	llm_panel.panel_closed.connect(_on_llm_panel_closed)

	_api_layer = CanvasLayer.new()
	_api_layer.name = "VillaApiSettingsLayer"
	_api_layer.layer = 32
	add_child(_api_layer)
	api_settings = API_SETTINGS.new()
	api_settings.name = "VillaApiSettings"
	api_settings.escape_managed = true
	api_settings.hide()
	_api_layer.add_child(api_settings)
	api_settings.closed.connect(_on_api_panel_closed)
	api_settings.profiles_saved.connect(llm_panel.client.reload_profiles)


func _make_menu_button(caption: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size.y = 37.0
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", HUD.GLASS.font())
	btn.add_theme_font_size_override("font_size", 16)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(key, HUD.INK)
	var is_primary := caption.begins_with("自由对话") or caption.begins_with("换我上")
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#ffe0eae8" if is_primary else "#f4fcffe0")
	normal.border_color = Color("#f5b6cfdd" if is_primary else "#ffffffdd")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(9)
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5
	normal.content_margin_left = 12.0
	normal.content_margin_right = 12.0
	var hover := normal.duplicate()
	hover.bg_color = Color("#ffd1e1f6" if is_primary else "#daf5fcf5")
	hover.border_color = Color("#ec92b8ff" if is_primary else "#6acae0ff")
	hover.set_border_width_all(2)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.pressed.connect(callback)
	HUD.GLASS.connect_click(btn)
	return btn
