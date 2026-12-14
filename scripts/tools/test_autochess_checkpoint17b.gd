extends SceneTree

const LOGIC := preload("res://scripts/autochess/autochess_f_interaction_logic.gd")
const F_CTRL := preload("res://scripts/island/island_f_interaction_controller.gd")
const DESIRE := preload("res://scripts/autochess/autochess_desire_system.gd")
const H_CTRL := preload("res://scripts/island/island_h_interaction_controller.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const RUN_STATE := preload("res://scripts/autochess/autochess_run_state.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const LLM_CLIENT := preload("res://scripts/ai/game_llm_client.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const ESCAPE := preload("res://scripts/island/island_escape_menu.gd")
const SHOP_SCENE := preload("res://scenes/island/l1_summoning_shop.tscn")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const PLAYER_SCENE := preload("res://scenes/characters/world_lumine.tscn")
const FLOOR_ANCHOR := "l1_lounge_floor"
const PAIR_CLIP := "mmd_86e40adc8f14_all"

var _passed := 0
var _failed := 0


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + msg)
	return cond


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_target_selection()
	_test_coc_d100_checks()
	_test_follower_queue()
	_test_context_menus()
	await _test_controller_and_llm_context()
	await _test_live_villa()
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == 0, "live F interaction and chat teardown leave zero orphan nodes")
	print("Autochess checkpoint 17B: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_target_selection() -> void:
	var logic := LOGIC.new(42)
	var candidates: Array[Dictionary] = [
		{"instance_id": 1, "display_name": "背后近", "position": Vector3(0.0, 0.0, 1.2)},
		{"instance_id": 2, "display_name": "正前方", "position": Vector3(0.0, 0.0, -1.6)},
		{"instance_id": 3, "display_name": "太远", "position": Vector3(0.0, 0.0, -4.5)},
		{"instance_id": 4, "display_name": "不同楼层", "position": Vector3(0.0, 3.6, -1.0)},
	]
	var pick := logic.select_target(candidates, Vector3.ZERO, Vector3(0.0, 0.0, -1.0))
	_check(int(pick.get("instance_id", 0)) == 2, "prefers front-of-camera target within radius")
	var far_pick := logic.select_target([candidates[2], candidates[3]], Vector3.ZERO, Vector3(0.0, 0.0, -1.0))
	_check(far_pick.is_empty(), "ignores out-of-range and cross-floor targets")


func _test_coc_d100_checks() -> void:
	var logic := LOGIC.new(7)
	var kq := {"instance_id": 101, "char_id": "keqing", "desire": 20.0, "is_sage": false}
	var base := logic.compute_honban_wil(kq, 1, 10.0)
	_check(int(base.target_wil) == 15 and not bool(base.has_consent), "default normal base WIL is 15")

	var hh := {"instance_id": 102, "char_id": "huahuo", "desire": 20.0, "is_sage": false}
	var flirty := logic.compute_honban_wil(hh, 1, 10.0)
	_check(int(flirty.target_wil) == 25, "flirty base WIL is 25")

	# Stack desire + bitch duty + climax tactile + follower + revived
	logic.token_store.tokens = 2
	logic.token_store.buy("bitch_duty_collar")
	logic.set_bitch_duty(101, true)
	logic.record_tactile(101, true, 10.0)
	logic.add_follower(101)
	var stacked := logic.compute_honban_wil({
		"instance_id": 101,
		"char_id": "keqing",
		"desire": 80.0,
		"is_sage": false,
		"revived_today": true,
	}, 1, 15.0)
	# 15 + 25 + 50 + 30 + 10 + 10 = 140 -> clamped to 95
	_check(int(stacked.target_wil) == 95, "modifiers stack and clamp cleanly at 95")

	# Sage penalty
	logic.set_bitch_duty(101, false)
	logic.remove_follower(101)
	var sage := logic.compute_honban_wil({
		"instance_id": 101,
		"char_id": "keqing",
		"desire": 0.0,
		"is_sage": true,
	}, 1, 200.0) # tactile expired
	_check(int(sage.target_wil) == 5, "sage penalty clamps cleanly at floor 5")

	# Roll fail then pass then consent auto-pass
	var fail_r := logic.roll_honban_check(kq, 2, 10.0, 90)
	_check(not bool(fail_r.passed) and not logic.has_daily_consent(101, 2), "roll above target fails without granting consent")
	var pass_r := logic.roll_honban_check(kq, 2, 10.0, 8)
	_check(bool(pass_r.passed) and str(pass_r.critical) == "critical_pass" and logic.has_daily_consent(101, 2),
		"low roll passes as critical_pass and grants daily consent")
	var seed_before := logic.rng.state
	var consent_r := logic.roll_honban_check(kq, 2, 10.0)
	_check(bool(consent_r.passed) and bool(consent_r.has_consent) and consent_r.roll == 0
		and logic.rng.state == seed_before, "same-day consent auto-passes without consuming a roll")


func _test_follower_queue() -> void:
	var logic := LOGIC.new(9)
	_check(bool(logic.add_follower(11).ok), "adds first follower")
	_check(bool(logic.add_follower(22).ok), "adds second follower")
	var full := logic.add_follower(33, false)
	_check(not bool(full.ok) and str(full.reason) == "full" and int(full.oldest_id) == 11,
		"enforces MAX_FOLLOWERS = 2 when replace_oldest is false")
	var repl := logic.add_follower(33, true)
	_check(bool(repl.ok) and int(repl.replaced_id) == 11 and logic.followers == [22, 33],
		"replaces oldest follower cleanly when requested")
	_check(logic.other_follower_for(22) == 33, "finds other follower for matchmaking")


func _test_context_menus() -> void:
	var logic := LOGIC.new(11)
	logic.add_follower(201)
	var ctx := {"day_index": 1, "now_sec": 0.0, "other_follower_name": "刻晴", "oldest_follower_name": "刻晴"}

	var shop_ids := _ids(logic.build_menu_actions({"mode": "shop_pedestal", "cost": 3}, ctx))
	_check(shop_ids == ["chat", "solo_exhibit", "shop_buy"], "shop pedestal menu actions match")

	var corpse_ids := _ids(logic.build_menu_actions({"mode": "corpse_down"}, ctx))
	_check(corpse_ids == ["carry_princess", "carry_ots", "chat"], "corpse menu actions match")

	var pair_ids := _ids(logic.build_menu_actions({"mode": "paired_h_npc"}, ctx))
	_check(pair_ids == ["replace_top", "chat", "stop_h"], "paired H NPC menu offers replace_top")

	var board_ids := _ids(logic.build_menu_actions({"mode": "board_unit"}, ctx))
	_check(board_ids == ["chat", "inspect_stats", "solo_exhibit"], "board unit menu actions match")

	var villa_ids := _ids(logic.build_menu_actions({"mode": "villa_resident", "instance_id": 202, "char_id": "ganyu", "desire": 50.0}, ctx))
	_check("light_h" in villa_ids and "honban_h" in villa_ids and "matchmake_yuri" in villa_ids and "give_items" in villa_ids,
		"villa resident menu splits light_h / honban_h and exposes matchmake_yuri + give_items")


func _ids(actions: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for a: Dictionary in actions:
		out.append(str(a.get("id", "")))
	return out


func _test_controller_and_llm_context() -> void:
	var desire := DESIRE.new(5)
	desire.register_actor("301", "ally")
	desire.register_actor("302", "ally")
	var boosted := desire.add_desire("301", 45.0)
	_check(boosted >= 44.9, "dessert add_desire boosts desire")
	_check(desire.force_solo_masturbate("301", 25.0) and desire.actors["301"].state == DESIRE.State.SOLO_MASTURBATE,
		"solo exhibition forces SOLO_MASTURBATE state")
	desire.actors["302"].state = DESIRE.State.SAGE
	desire.actors["302"].sage_timer = 80.0
	_check(desire.clear_sage("302") and desire.actors["302"].state == DESIRE.State.IDLE,
		"mint water clears sage state")

	var ctrl := F_CTRL.new()
	root.add_child(ctrl)
	await process_frame
	var shop := SHOP.new()
	shop.start_new_run(42)
	ctrl._shop = shop
	var kq_unit := ctrl._lookup_unit_catalog("keqing")
	_check(str(kq_unit.get("display_name", "")) == "刻晴",
		"the public shop catalog returns unit data cleanly")
	_check(is_instance_valid(ctrl.llm_panel) and is_instance_valid(ctrl.api_settings),
		"F controller builds UI, LlmPanel, and ApiSettings cleanly")

	# Verify dynamic worldbook context injection with 角色与场景.md
	ctrl.logic.token_store.tokens = 2
	ctrl.logic.token_store.buy("bitch_duty_collar")
	ctrl.logic.set_bitch_duty(301, true)
	ctrl.logic.record_tactile(301, true, 0.0)
	var llm_ctx := ctrl.build_llm_context({
		"instance_id": 301,
		"char_id": "keqing",
		"display_name": "刻晴",
		"faction_name": "璃月",
		"class_name": "近卫",
		"star": 2,
		"side_label": "己方棋子",
		"skill_name": "天街巡游",
		"skill_summary": "快速多段雷斩",
		"activity_label": "跟随 Master 中",
		"position": Vector3(65.8, 0.5, 74.55),
		"desire": 78.0,
		"is_sage": false,
		"revived_today": true,
	})
	_check(llm_ctx.dialogue_location == "B1 淋浴区木步道", "infers exact B1 shower walkway location")
	_check(str(llm_ctx.bitch_duty_state).contains("母狗当番"), "injects bitch duty state into LLM context")
	_check(str(llm_ctx.recent_tactile_memory).contains("高潮"), "injects tactile climax memory into LLM context")

	var client := LLM_CLIENT.new()
	root.add_child(client)
	await process_frame
	var err := client._load_dialogue_markdown()
	_check(err.is_empty(), "worldbook with updated 角色与场景.md loads without error")
	client.context = llm_ctx
	var parsed := client._parsed_dialogue_prompts()
	var found_scene := false
	for entry: Dictionary in parsed.mid:
		if str(entry.get("name", "")) == "角色与场景":
			found_scene = true
			var txt := str(entry.get("content", ""))
			_check(txt.contains("刻晴") and txt.contains("B1 淋浴区木步道") and not txt.contains("{{"),
				"角色与场景.md resolves all autochess placeholders cleanly")
			break
	_check(found_scene, "角色与场景.md present in parsed dialogue prompts")

	client.queue_free()
	ctrl.queue_free()
	await process_frame


func _test_live_villa() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var stand := SHOP_SCENE.instantiate() as Node3D
	stand.position = RESIDENTS.L1_ORIGIN
	world.add_child(stand)
	var shop_view: F_CTRL.SHOP_VIEW = stand.get_node("ShopController")
	shop_view.set_process(false)
	shop_view._preview = true
	var shop := shop_view.shop_system
	shop.start_new_run(148)
	shop.gold = 500
	var ids: Array[int] = []
	for character: String in ["keqing", "ganyu"]:
		shop.offers[0] = _offer(shop, character)
		ids.append(int(shop.buy_offer(0).get("instance_id", 0)))
	shop.offers[0] = _offer(shop, "noelle")
	var phase := DAY_PHASE.new()
	var courtyard := COURT.instantiate() as Node3D
	courtyard.position = RESIDENTS.L1_ORIGIN
	world.add_child(courtyard)
	var board := BOARD.new()
	board.headless_logic_only = true
	world.add_child(board)
	board.bind(shop, courtyard, phase)
	var slots := SLOTS.new()
	slots.load_data()
	var home := RESIDENTS.new()
	world.add_child(home)
	home.bind(shop, courtyard, board, phase, slots)
	home.set_process(false)
	var player: F_CTRL.PLAYER = PLAYER_SCENE.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	player.camera.make_current()
	shop_view.bind_day_phase(phase)
	shop_view.bind_home_residents(home)
	shop_view.bind_player(player)
	var stage := H_CTRL.new()
	world.add_child(stage)
	stage.bind(RUN_STATE.new(shop), phase, home, player)
	stage.daily_slots = slots
	stage.set_process(false)
	var tactile := F_CTRL.TACTILE.new()
	world.add_child(tactile)
	var ctrl := F_CTRL.new()
	world.add_child(ctrl)
	var auto := F_CTRL.AUTONOMOUS.new()
	world.add_child(auto)
	auto.bind(home, stage, tactile, phase, shop, player)
	auto.set_process(false)
	var spa := F_CTRL.RECOVERY.new()
	world.add_child(spa)
	spa.bind(shop, phase, home, slots, player)
	spa.set_physics_process(false)
	var battle := F_CTRL.BATTLE.new()
	world.add_child(battle)
	battle.bind(shop, phase, home, board, courtyard)
	battle.set_process(false)
	ctrl.bind(player, home, stage, auto, phase, shop, shop_view, spa, tactile, null, Callable(), battle)
	ctrl.set_process(false)
	ctrl.set_physics_process(false)
	tactile.bind(player, home, phase, [home, stage, shop_view, battle], ctrl.is_ui_open)
	shop_view.f_ui_blocked = ctrl.is_ui_open
	var escape := ESCAPE.new()
	world.add_child(escape)
	escape.bind(player, null, stage)
	escape.spa_recovery = spa
	escape.f_interaction = ctrl
	shop_view.sync_initial_offers()
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		home._poll_actor_load()
		shop_view._process(0.05)
		if shop_view.is_ready_to_refresh() and ids.all(func(id: int) -> bool: return home._active.has(id)):
			break
		await process_frame
	if shop_view.is_ready_to_refresh() and ids.all(func(id: int) -> bool: return home._active.has(id)):
		await _test_live_shop(ctrl, shop_view, home, player)
		await _test_live_leases(ctrl, home, auto, player, world, ids)
		await _test_live_stage(ctrl, stage, home, player, ids)
		await _test_live_walk_requests(ctrl, stage, home, player, phase, shop, ids)
		await _test_live_board(ctrl, battle, home, shop, phase, player)
		await _test_live_carry(ctrl, spa, phase, shop, player)
		ctrl.logic.grant_daily_consent(ids[0], 1)
		ctrl.logic.record_tactile(ids[0], true, 0.0)
		ctrl.logic.token_store.tokens = 2
		ctrl.logic.token_store.buy("bitch_duty_collar")
		ctrl.logic.set_bitch_duty(ids[0], true)
		shop.start_new_run(202)
		_check(ctrl.logic.daily_consent.is_empty() and ctrl.logic.tactile_memory.is_empty()
			and ctrl.logic.bitch_duty.is_empty(), "a new run clears all F interaction memory before IDs can be reused")
	else:
		_check(false, "fixture loads the real resident and shop VRMs")
	world.queue_free()
	await process_frame
	await process_frame


func _offer(shop: SHOP, character: String) -> Dictionary:
	return {"char_id": StringName(character), "cost": int(shop.get_unit_config(character).cost)}


func _candidate(ctrl: F_CTRL, mode: String, id: int) -> Dictionary:
	for row: Dictionary in ctrl.collect_candidates():
		if row.mode == mode and row.instance_id == id:
			return row
	return {}


func _set_resident(home: RESIDENTS, id: int, position: Vector3) -> void:
	home.release_daily_slot(id)
	var resident: RESIDENTS.Resident = home._residents[id]
	resident.position = position
	resident.state = RESIDENTS.ResidentState.HOME_IDLE
	resident.route.clear()
	resident.entry_points.clear()
	home._update_actor_pose(id, resident, 0.0)


func _test_live_shop(ctrl: F_CTRL, shop_view: F_CTRL.SHOP_VIEW, home: RESIDENTS, player: F_CTRL.PLAYER) -> void:
	var slot: F_CTRL.SHOP_VIEW.Slot = shop_view._slots[0]
	var point := shop_view.get_pedestal_world_position(0)
	var target := _candidate(ctrl, "shop_pedestal", -1000)
	_check(point.is_finite() and not target.is_empty() and target.position == point, "F sees the real pedestal position and live offer identity")
	if target.is_empty() or slot.actor == null:
		_check(false, "pedestal has a live actor to exhibit and adopt")
		return
	var avatar := slot.actor.node
	player.global_position = point + Vector3.BACK * 1.4
	ctrl.open_menu_for_target(target)
	ctrl._on_action_pressed({"id": "solo_exhibit"})
	_check(avatar.motion_resource == F_CTRL.SHOP_VIEW.EXHIBIT.CLIP and not ctrl.is_ui_open(), "F triggers in-place playback on the live shop actor")
	shop_view._update_idle(slot, 29.0)
	_check(avatar.motion_resource == F_CTRL.SHOP_VIEW.IDLE.resource_path, "timed shop exhibit restores its idle motion")
	ctrl.open_menu_for_target(target)
	shop_view.shop_system.offers[0] = shop_view.shop_system.offers[0].duplicate()
	ctrl._on_action_pressed({"id": "shop_buy"})
	_check(not ctrl.is_ui_open() and slot.actor.node == avatar, "stale slot identity cannot purchase a replacement offer with the same character")
	ctrl.open_menu_for_target(_candidate(ctrl, "shop_pedestal", -1000))
	ctrl._on_action_pressed({"id": "shop_buy"})
	var id := int(shop_view.shop_system.bench[-1].instance_id)
	_check(home.autonomous_avatar(id) == avatar and slot.actor == null and not home._residents[id].route.is_empty(),
		"F purchase transfers the same VRM and starts the authored pedestal walkoff")
	await process_frame


func _test_live_leases(ctrl: F_CTRL, home: RESIDENTS, auto: F_CTRL.AUTONOMOUS, player: F_CTRL.PLAYER,
		world: Node3D, ids: Array[int]) -> void:
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(16, 0.2, 16)
	shape.shape = box
	floor.add_child(shape)
	world.add_child(floor)
	floor.position = Vector3(67.0, 3.9, 55.0)
	player.global_position = Vector3(67, 4, 55)
	player.visual.rotation.y = 0.0
	var id := ids[0]
	_set_resident(home, id, Vector3(67, 4, 52.4))
	var target := _candidate(ctrl, "villa_resident", id)
	var original_mouse := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var supported_mouse := Input.mouse_mode
	ctrl.open_menu_for_target(target)
	_check(ctrl.is_ui_open() and player.tactical_input_locked and home.owns_resident_control(id, RESIDENTS.CONTROL_F_MENU),
		"F acquires its own lease and locks the real player")
	_check(ctrl._tactile._blocked(), "F modal blocks new tactile input")
	_check(not home.begin_autonomous_control(id) and not home.begin_autonomous_control(id, RESIDENTS.CONTROL_FOLLOWER),
		"autonomous and follower leases cannot steal the F hold")
	home.end_autonomous_control(id)
	_check(home.owns_resident_control(id, RESIDENTS.CONTROL_F_MENU), "wrong lease owner cannot release the hold")
	var phase_before := ctrl._phase.get_phase()
	_send_key(KEY_T)
	_send_key(KEY_E)
	await process_frame
	_check(ctrl._phase.get_phase() == phase_before and ctrl.is_ui_open() and not ctrl._shop_controller.request_next_phase(),
		"gameplay hotkeys and the shop phase action leave the modal and phase intact")
	ctrl._on_action_pressed({"id": "chat"})
	_check(ctrl.llm_panel.visible and home.owns_resident_control(id, RESIDENTS.CONTROL_F_MENU), "chat inherits the F lease")
	var config_path := "res://.godot/17b-live-client-%d.cfg" % OS.get_process_id()
	ctrl.api_settings._client.settings_path = config_path
	ctrl.llm_panel.client.settings_path = config_path
	ctrl.open_api_settings()
	ctrl.api_settings._url.text = "https://api.example.com/v1"
	ctrl.api_settings._model.text = "villa-fixture"
	ctrl.api_settings._key.text = "fixture-key"
	ctrl.api_settings._save()
	_check(ctrl.llm_panel.client.profiles.dialogue.model == "villa-fixture"
		and ctrl.llm_panel.client.profiles.dialogue.url == "https://api.example.com/v1", "settings save refreshes the already-open chat client")
	if FileAccess.file_exists(config_path):
		DirAccess.remove_absolute(config_path)
	ctrl.api_settings.close_panel()
	_send_key(KEY_ESCAPE)
	await process_frame
	_check(not ctrl.is_ui_open() and not player.tactical_input_locked and home.resident_control_owner(id).is_empty(),
		"Escape closes chat and releases the F movement lease")
	_check(ctrl._prior_mouse_mode == supported_mouse and Input.mouse_mode == supported_mouse,
		"the nested modal chain preserves and restores the backend mouse mode")
	Input.mouse_mode = original_mouse
	ctrl.open_menu_for_target(_candidate(ctrl, "villa_resident", id))
	ctrl._on_action_pressed({"id": "follow_toggle"})
	ctrl.close_menu()
	_check(ctrl.logic.is_follower(id) and home.owns_resident_control(id, RESIDENTS.CONTROL_FOLLOWER)
		and not home.begin_autonomous_control(id), "follower lease excludes autonomous recruitment")
	auto.desire.actors[str(id)].desire = 96.0
	auto.desire.actors[str(id)].check_cooldown = 0.0
	auto.step_logic(0.05)
	_check(auto.desire.actors[str(id)].state == DESIRE.State.IDLE, "desire checks cannot recruit a follower")
	var before := home.get_resident_position(id)
	player.global_position += Vector3.BACK * 1.8
	await physics_frame
	await physics_frame
	for i in 25:
		ctrl._step_followers(0.04)
	var after := home.get_resident_position(id)
	_check(after.distance_to(before) > 0.3 and after.distance_to(player.global_position) < before.distance_to(player.global_position),
		"follower walks toward the behind-player target on physics ground")
	_check((ctrl._follow_destination(player.global_position, 0) - player.global_position).dot(player.visual.global_basis.z) < -1.8,
		"the trailing target is behind the true player forward axis")
	ctrl.open_menu_for_target(_candidate(ctrl, "villa_resident", id))
	ctrl._physics_process(0.2)
	_check(ctrl.is_ui_open() and home.get_resident_position(id).is_equal_approx(after), "followers hold position during F")
	ctrl.close_menu()
	var second := ids[1]
	_set_resident(home, second, after + Vector3.RIGHT)
	home.begin_autonomous_control(second, RESIDENTS.CONTROL_FOLLOWER)
	ctrl.logic.add_follower(second)
	var left := ctrl._follow_destination(player.global_position, 0)
	var right := ctrl._follow_destination(player.global_position, 1)
	_check(absf(left.x - right.x) > 1.3, "two followers target separate lateral slots")
	_set_resident(home, id, Vector3(67.0, 4.0, 55.0))
	player.global_position = Vector3(69.5, 7.7, 68.5)
	ctrl._step_single_follower(id, 0, player.global_position, player.get_world_3d().direct_space_state, 0.05)
	var route: PackedVector3Array = ctrl._follower_states[id].route
	var reaches_upper_floor := false
	for point: Vector3 in route:
		reaches_upper_floor = reaches_upper_floor or point.y > 4.3
	_check(route.size() > 1 and reaches_upper_floor, "cross-floor pursuit follows the authored waypoints rather than a direct vertical line")
	ctrl.release_all_followers()
	ctrl._phase.set_phase(DAY_PHASE.Phase.NOON_ACTIVITY)
	if _check(home.assign_daily_slot(id, "dining_table_02", true), "live follower test claims an authored dining seat"):
		for i in 140:
			home._step_resident(id, home._residents[id], 0.1)
			if home.autonomous_is_occupying_furniture(id):
				break
		if _check(home.autonomous_is_occupying_furniture(id), "resident sits before taking a follower lease"):
			_check(home.begin_autonomous_control(id, RESIDENTS.CONTROL_FOLLOWER)
				and home.get_resident_state(id) == RESIDENTS.ResidentState.DAILY_EXIT,
				"a seated follower starts the normal furniture exit")
			for i in 80:
				var seat_pos := home.get_resident_position(id)
				home.step_follower_motion(id, seat_pos, player.global_position, false, 0.05)
				if home.get_daily_slot(id).is_empty():
					break
			_check(home.get_daily_slot(id).is_empty() and home._daily.claim_slot(id).is_empty(), "follower releases the dining claim after standing and walking out")
			home.end_autonomous_control(id, RESIDENTS.CONTROL_FOLLOWER)
	ctrl._phase.set_phase(DAY_PHASE.Phase.MORNING_SHOP)
	floor.queue_free()
	await process_frame


func _send_key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event)


func _test_live_stage(ctrl: F_CTRL, stage: H_CTRL, home: RESIDENTS, player: F_CTRL.PLAYER, ids: Array[int]) -> void:
	_set_resident(home, ids[0], Vector3(59.0, 4.0, 60.0))
	_set_resident(home, ids[1], Vector3(59.0, 4.0, 61.0))
	if not stage.start_performance(FLOOR_ANCHOR, PAIR_CLIP, ids).ok:
		_check(false, "authored pair stages for replacement test")
		return
	for i in 12:
		await process_frame
		stage._step_performances(0.02)
		if stage.find_actor_group(ids[0]).ready:
			break
	var info := stage.find_actor_group(ids[0])
	player.global_position = Vector3(info.position) + Vector3.BACK * 1.2
	var target := _candidate(ctrl, "paired_h_npc", ids[0])
	_check(not target.is_empty() and target.position.distance_to(home.get_resident_position(ids[0])) > 3.0,
		"F targets the real performing avatar instead of the hidden home actor")
	var active := stage.get_performance_root(FLOOR_ANCHOR)
	_check(not stage.replace_top_with_master(FLOOR_ANCHOR, int(info.stage_id) + 1).ok
		and stage.get_performance_root(FLOOR_ANCHOR) == active, "stale replacement request leaves the old pair running")
	stage._step_performances(1.45)
	var time: float = stage._groups[FLOOR_ANCHOR].elapsed
	ctrl.open_menu_for_target(target)
	ctrl._on_action_pressed({"id": "replace_top"})
	var report := stage.find_actor_group(ids[0])
	_check(report.get("includes_master", false) and not home.is_h_performance_borrowed(ids[1])
		and is_equal_approx(time, float(stage._groups[FLOOR_ANCHOR].elapsed)), "F swap keeps receiver, anchor and playback time and releases the old top")
	stage.stop_performance(FLOOR_ANCHOR)


func _test_live_walk_requests(ctrl: F_CTRL, stage: H_CTRL, home: RESIDENTS, player: F_CTRL.PLAYER,
		phase: DAY_PHASE, shop: SHOP, ids: Array[int]) -> void:
	var id := ids[0]
	var point := stage.autonomous_anchor_point(FLOOR_ANCHOR)
	_set_resident(home, id, point + Vector3.BACK)
	player.global_position = point + Vector3.BACK * 1.4
	home.begin_autonomous_control(id, RESIDENTS.CONTROL_FOLLOWER)
	ctrl.logic.add_follower(id)
	var impossible := stage.start_master_f_h(id, ["missing_category"], point)
	_check(not impossible.ok and home.owns_resident_control(id, RESIDENTS.CONTROL_FOLLOWER),
		"failed cast and anchor preflight leaves the existing follower lease intact")
	ctrl.open_menu_for_target(_candidate(ctrl, "villa_resident", id))
	ctrl._on_action_pressed({"id": "light_h"})
	if _check(stage._f_walks.size() == 1 and home.owns_resident_control(id, RESIDENTS.CONTROL_F_STAGE)
			and not ctrl.logic.is_follower(id) and player.daily_walk_target.is_finite(),
			"a successful F request reserves the stage and hands off both walking routes"):
		var anchor_id: String = stage._f_walks.keys()[0]
		for i in 170:
			if player.daily_walk_target.is_finite():
				player.global_position = player.daily_walk_target
			stage._step_f_stage_walks(0.12)
			if not stage.get_master_anchor().is_empty():
				break
		_check(stage.get_master_anchor() == anchor_id and home.is_h_performance_borrowed(id)
			and not player.daily_walk_target.is_finite(), "both participants arrive before the prepared scene borrows them")
		stage.stop_all_performances()
	ctrl.release_all_followers()

	phase.set_phase(DAY_PHASE.Phase.POST_BATTLE_REST)
	var guest_id := RESIDENTS.enemy_visitor_id(-99)
	var config := shop.get_unit_config("yae_miko")
	home.adopt_postbattle_enemy_visitor({"enemy_id": -99, "char_id": "yae_miko", "vrm_path": config.vrm_path,
		"star": 3, "revived_today": true}, point + Vector3.LEFT, 0.0)
	_set_resident(home, ids[1], point + Vector3.RIGHT)
	var options := stage.get_cast_options(FLOOR_ANCHOR)
	_check(options.any(func(row: Dictionary) -> bool: return row.instance_id == guest_id and row.available),
		"post-battle visitors are eligible in the real cast registry")
	var guest: Dictionary = home.autonomous_roster()[guest_id]
	_check(guest.star == 3 and guest.revived_today and guest.faction == "enemy", "revival context preserves the visitor star, faction and same-day marker")
	var yuri := stage.start_yuri_pair_h(guest_id, ids[1], point)
	if _check(yuri.ok and stage._f_walks.size() == 1, "enemy guest and allied resident receive the same Yuri route reservation"):
		var anchor_id: String = yuri.anchor_id
		phase.set_phase(DAY_PHASE.Phase.MORNING_SHOP)
		_check(stage._f_walks.is_empty() and not home._daily._active_h.has(anchor_id)
			and home.resident_control_owner(ids[1]).is_empty(), "phase change cancels the pending cast, reservation and route leases")
	else:
		phase.set_phase(DAY_PHASE.Phase.MORNING_SHOP)
	await process_frame


func _test_live_board(ctrl: F_CTRL, battle: F_CTRL.BATTLE, home: RESIDENTS, shop: SHOP, phase: DAY_PHASE, player: F_CTRL.PLAYER) -> void:
	var id := int(shop.bench[0].instance_id)
	if not shop.deploy_from_bench(0, 4, 3).ok:
		_check(false, "fixture deploys a unit for F board interaction")
		return
	phase.set_phase(DAY_PHASE.Phase.BATTLE_PREP)
	home.complete_board_arrivals_immediately()
	var target := _candidate(ctrl, "board_unit", id)
	_check(not target.is_empty() and ctrl._board_stats_text(target).contains("护盾"), "prep uses an actual deployed unit and scaled combat stats")
	if not target.is_empty():
		player.global_position = Vector3(target.position) + Vector3.BACK
		ctrl.open_menu_for_target(target)
		ctrl._on_action_pressed({"id": "solo_exhibit"})
		_check(home.autonomous_avatar(id).motion_resource == RESIDENTS.EXHIBIT.CLIP, "the prep owner samples the requested exhibit")
	phase.set_phase(DAY_PHASE.Phase.BATTLE)
	battle._toggle_auto()
	var deadline := Time.get_ticks_msec() + 12000
	while battle.state == F_CTRL.BATTLE.State.LOADING and Time.get_ticks_msec() < deadline:
		home._poll_actor_load()
		battle._prepare_roster()
		await process_frame
	if _check(battle.state == F_CTRL.BATTLE.State.AWAITING_NEXT_TICK, "real battle reaches the paused Tick"):
		target = _candidate(ctrl, "board_unit", id)
		if _check(not target.is_empty() and not target.stats.is_empty(), "battle pause exposes the living fighter and current combat stats"):
			player.global_position = Vector3(target.position) + Vector3.BACK
			ctrl.open_menu_for_target(target)
			ctrl._on_action_pressed({"id": "solo_exhibit"})
			var avatar := home.autonomous_avatar(id)
			var exhibited := avatar.motion_resource == F_CTRL.BATTLE.EXHIBIT.CLIP
			battle.next_tick()
			_check(exhibited and avatar.motion_resource != F_CTRL.BATTLE.EXHIBIT.CLIP and ctrl.collect_candidates().is_empty(),
				"advancing a real Tick restores the battle pose and hides F targets")
	battle._cleanup()


func _test_live_carry(ctrl: F_CTRL, spa: F_CTRL.RECOVERY, phase: DAY_PHASE, shop: SHOP, player: F_CTRL.PLAYER) -> void:
	var point := Vector3(67.0, 3.45, 62.0)
	var unit := shop.get_unit_config("ganyu")
	var id := -74
	spa.set_roster({"fallen_allies": [], "fallen_enemies": [{"enemy_id": id, "char_id": "ganyu", "vrm_path": unit.vrm_path,
		"position": point, "star": 2}], "surviving_allies": [], "surviving_enemies": []})
	phase.set_phase(DAY_PHASE.Phase.POST_BATTLE_REST)
	await physics_frame
	var body: F_CTRL.RECOVERY.Body = spa.bodies.get(id)
	if not _check(body != null, "the live SPA recovery fixture stages a corpse"):
		return
	player.global_position = point + Vector3.BACK * 1.1
	var master_point := player.global_position
	player.global_position += Vector3.BACK * 7.0
	_check(not spa.start_master_carry(id, &"princess"), "explicit pickup rejects out-of-range bodies")
	player.global_position = master_point
	var target := _candidate(ctrl, "corpse_down", id)
	if _check(not target.is_empty() and target.char_id == "ganyu" and target.star == 2, "F uses the corpse identity and actual star data"):
		ctrl.open_menu_for_target(target)
		_check(not spa.start_master_carry(id, &"princess"), "pickup cannot start before the F modal releases input")
		ctrl._on_action_pressed({"id": "carry_princess"})
		_check(spa.master_body == id and spa.master_carry_mode == &"princess" and body.carried and not ctrl.is_ui_open(),
			"F selects the requested body and starts a princess carry")
		_check(spa.release_master() and not player.corpse_dragging, "manual release resets ownership and player movement")
		_check(spa.start_master_carry(id, &"ots") and spa.master_carry_mode == &"ots", "explicit shoulder pickup selects the second carry pose")
		player.global_position = F_CTRL.RECOVERY.POOL_ENTRY + Vector3.UP * 0.8
		spa.step_logic(0.7)
		_check(spa.master_body == 0 and body.transfer_from.is_finite(), "bringing the carried body to the deck starts SPA transfer")
	spa.reset()
	await process_frame
