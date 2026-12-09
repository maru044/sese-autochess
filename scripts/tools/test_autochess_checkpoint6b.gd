extends SceneTree

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const RUN := preload("res://scripts/autochess/autochess_run_state.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")
const H := preload("res://scripts/island/island_h_interaction_controller.gd")
const ESCAPE_MENU := preload("res://scripts/island/island_escape_menu.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const CONTROLLER := preload("res://scripts/world_character_controller.gd")
const FENCE := "l1_seaview_railing"
const CONNECTOR_FENCE := "l1_open_connector_railing"
const FENCE_ACTION := "kk_fence_back_all"
const TABLE := "l1_dining_table"
const TABLE_ACTION := "kk_tsukue_back_all"

const SOFA := "l1_lounge_sofa"
const SOFA_PAIR := "mmd_beee0d2eb57b_all"
const OTHER_PAIR := "kk_isu_back_all"
const FLOOR := "l1_lounge_floor"
const FLOOR_PAIR := "mmd_86e40adc8f14_all"
const TERRACE := "l2_terrace_sofa"
const TERRACE_SOLO := "kk_isu_onani_all"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if "--verify-confirm-exit" in OS.get_cmdline_user_args():
		await _verify_confirm_exit()
		return
	_check_categories()
	await _check_lifecycle()
	await _check_real_actors()
	await _check_master()
	await _check_escape_priority()
	print("Autochess checkpoint 06B: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _check_categories() -> void:
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(H.REVIEW_PATH))
	var tabs := H.group_actions(catalog.entries)
	_check(tabs.all.size() == 60, "all 60 actions appear in the combined tab")
	_check(H.TAB_LABELS == {"all": "全部", "solo": "单人展示", "daily": "前戏 / 日常", "oral": "口交 / 乳交",
		"group": "百合 / 3P", "intercourse": "本番体位"}, "six approved Chinese tab labels")
	var expected := {"solo": 5, "daily": 10, "oral": 9, "group": 12, "intercourse": 24}
	var seen := {}
	for category: String in expected:
		_check(tabs[category].size() == expected[category], "category membership " + category)
		for row: Dictionary in tabs[category]:
			seen[row.id] = true
	_check(seen.size() == 60, "each animation belongs to exactly one category tab")


func _fixture(logic_only: bool, player: CONTROLLER = null) -> Dictionary:
	var host := Node3D.new()
	root.add_child(host)
	if player != null:
		host.add_child(player)
	var shop := SHOP.new()
	var phase := DAY.new()
	_check(shop.start_new_run(140).ok, "start the test run")
	for i in 4:
		_check(shop.buy_offer(i).ok, "buy through the shop " + str(i))
	var first: int = shop.bench[0].instance_id
	_check(shop.deploy_from_bench(0, 1, 0).ok, "one purchased operator is deployed")
	var courtyard := COURTYARD.instantiate()
	host.add_child(courtyard)
	courtyard.position = Vector3(51.2, 0.0, 51.2)
	var board := BOARD.new()
	board.headless_logic_only = true
	courtyard.add_child(board)
	board.bind(shop, courtyard, phase)
	var home := HOME.new()
	home.headless_logic_only = logic_only
	host.add_child(home)
	home.bind(shop, courtyard, board, phase)
	var terminal := TERMINAL.new()
	host.add_child(terminal)
	terminal.bind(shop, board, player, phase)
	var controller := H.new()
	controller.logic_only = logic_only
	controller.position = Vector3(1.0, 0.3, 0.5)
	host.add_child(controller)
	_check(controller.bind(RUN.new(shop), phase, home, player, terminal), "bind the real catalog and run state")
	var escape := ESCAPE_MENU.new()
	host.add_child(escape)
	escape.bind(player, terminal, controller)
	var ids: Array[int] = [first]
	for row: Dictionary in shop.bench:
		ids.append(row.instance_id)
	return {"host": host, "shop": shop, "phase": phase, "home": home,
		"controller": controller, "terminal": terminal, "escape": escape, "ids": ids}


func _check_lifecycle() -> void:
	var f := _fixture(true)
	var h: H = f.controller
	var home: HOME = f.home
	var phase: DAY = f.phase
	var shop: SHOP = f.shop
	var ids: Array[int] = f.ids
	var rows := h.get_cast_options(SOFA)
	_check(rows.size() == 4 and rows[0].deployed and not rows[1].deployed \
		and rows.all(func(row): return row.available), "owned roster includes deployed plus bench and excludes unsold offers")
	_check(h.set_assignment_mode(true) and h.open_selector(SOFA) and h.select_animation(SOFA_PAIR),
		"morning can enter assignment and choose an audited motion")
	_check(h.get_selected_slots().size() == 2 and not h.set_slot_operator(0, 999_999), "slot count and unowned selection rejection")
	_check(h.randomize_cast() and h.get_selected_slots()[0] != h.get_selected_slots()[1], "random fill chooses distinct purchased operators")
	_check(h.set_slot_operator(0, ids[0]) and h.set_slot_operator(1, ids[1]), "put selected operators in their slots")
	_check(h.swap_slots() and h.get_selected_slots() == [ids[1], ids[0]], "explicit two-slot swap")
	_check(h.set_slot_operator(0, ids[0]) and h.get_selected_slots() == [ids[0], ids[1]], "choosing an already assigned id swaps rather than duplicates")
	_check(not h.start_performance(SOFA, SOFA_PAIR, [ids[0]]).ok \
		and not h.start_performance(SOFA, SOFA_PAIR, [ids[0], ids[0]]).ok, "wrong-sized and duplicate casts are rejected")
	var initial := h.start_performance(SOFA, SOFA_PAIR, h.get_selected_slots())
	_check(initial.ok and not h.assignment_active and h.selected_anchor.is_empty(), "start returns to free roam")
	var group := h.get_performance_root(SOFA)
	var audited := h.catalog.compute_group_transform(SOFA, SOFA_PAIR)
	_check(group != null and group.global_transform.is_equal_approx(audited.transform), "catalog rigid group transform is applied in world coordinates")
	_check(home.is_h_performance_borrowed(ids[0]) and home.is_h_performance_borrowed(ids[1]), "both residents are borrowed")
	var position := home.get_resident_position(ids[0])
	home.step_logic(12.0)
	_check(home.get_resident_position(ids[0]).is_equal_approx(position), "borrowed home resident does not keep wandering")
	_check(not h.start_performance(FLOOR, FLOOR_PAIR, [ids[1], ids[2]]).ok, "busy operator cannot appear in another group")
	_check(h.start_performance(FLOOR, FLOOR_PAIR, [ids[2], ids[3]]).ok and h.get_active_group_count() == 2, "two disjoint groups can play simultaneously")
	_check(h.start_performance(TERRACE, TERRACE_SOLO, [ids[0]]).reason == "invalid_cast", "extra stage capacity cannot duplicate a busy operator")
	_check(h.set_assignment_mode(true) and h.open_selector(SOFA) and h.get_selected_slots() == [ids[0], ids[1]],
		"editing a live anchor preserves its cast")
	_check(not h.start_performance(SOFA, OTHER_PAIR, [ids[0], ids[2]]).ok \
		and h.get_performance_root(SOFA) == group, "failed replacement preserves the previous performance")
	_check(h.start_performance(SOFA, OTHER_PAIR, [ids[1], ids[0]]).ok \
		and h.get_active_group_count() == 2, "same-anchor replacement preserves the other group")
	await process_frame
	await process_frame
	_check(not is_instance_valid(group), "replaced playback node is freed")

	phase.set_phase(DAY.Phase.NOON_ACTIVITY)
	_check(h.can_assign() and h.get_active_group_count() == 2 and h.set_assignment_mode(true), "noon supports assignment and retains eligible performances")
	phase.set_phase(DAY.Phase.BATTLE_PREP)
	_check(h.can_assign() and h.get_active_group_count() == 1 and h.get_performance_root(FLOOR) != null \
		and h.get_performance_root(SOFA) == null and not home.is_h_performance_borrowed(ids[0]) \
		and not home.is_h_performance_borrowed(ids[1]) and home.is_h_performance_borrowed(ids[2]) \
		and home.is_h_performance_borrowed(ids[3]),
		"entering preparation returns deployed cast while preserving bench-only performance")
	_check(home.get_resident_state(ids[0]) == HOME.ResidentState.MARCH_TO_BOARD, "deployed unit resumes its preparation walk")
	_check(not h.start_performance(SOFA, SOFA_PAIR, [ids[0], ids[1]]).ok \
		and h.start_performance(TERRACE, TERRACE_SOLO, [ids[1]]).ok, "preparation borrows bench units only")
	_check(h.set_assignment_mode(true) and h.open_selector(TERRACE), "can manage bench performance during preparation")
	phase.set_phase(DAY.Phase.BATTLE)
	_check(not h.assignment_active and h.selected_anchor.is_empty() and not h.can_assign() \
		and not h.set_assignment_mode(true) and h.get_active_group_count() == 2 \
		and h.get_performance_root(FLOOR) != null and h.get_performance_root(TERRACE) != null,
		"battle closes the panel while keeping non-battle bench performances running")
	_check(not home.is_h_performance_borrowed(ids[0]) and home.is_h_performance_borrowed(ids[1]) \
		and home.is_h_performance_borrowed(ids[2]) and home.is_h_performance_borrowed(ids[3]),
		"battle receives deployed residents back without interrupting bench casts")
	phase.set_phase(DAY.Phase.POST_BATTLE_REST)
	_check(h.get_active_group_count() == 2, "bench performances continue seamlessly into post-battle rest")
	h.stop_all_performances()
	_check(h.set_assignment_mode(true) and h.start_performance(SOFA, SOFA_PAIR, [ids[0], ids[1]]).ok, "rest supports assignment and playback")
	phase.advance_phase(shop)
	_check(shop.day == 2 and h.get_active_group_count() == 0 \
		and not home.is_h_performance_borrowed(ids[0]), "dawn clears the previous day's performance")
	_check(h.start_performance(SOFA, SOFA_PAIR, [ids[0], ids[1]]).ok and shop.sell_bench_unit(0).ok, "sell a borrowed operator through the shop")
	_check(h.get_active_group_count() == 0 and not home.is_h_performance_borrowed(ids[0]), "sale of any cast member frees the group")
	await process_frame
	await process_frame
	var children := h.get_child_count()
	var orphans := Node.get_orphan_node_ids().size()
	for i in 8:
		_check(h.start_performance(FLOOR, FLOOR_PAIR, [ids[2], ids[3]]).ok, "start repeated playback " + str(i))
		_check(h.stop_performance(FLOOR) and not h.stop_performance(FLOOR), "stop is idempotent " + str(i))
		await process_frame
	await process_frame
	_check(h.get_child_count() == children and Node.get_orphan_node_ids().size() == orphans, "repeated start and stop retains no playback nodes or orphans")
	f.host.queue_free()
	await process_frame


func _check_real_actors() -> void:
	var f := _fixture(false)
	var h: H = f.controller
	var home: HOME = f.home
	var escape: ESCAPE_MENU = f.escape
	var ids: Array[int] = f.ids
	for i in 180:
		if not home.get_battle_actor(ids[0]).is_empty():
			break
		await process_frame
	var resident := home.get_battle_actor(ids[0])
	if not _check(not resident.is_empty() and resident.anchor.visible, "resident has a real visible VRM before lending"):
		f.host.queue_free()
		await process_frame
		return
	_tap_key(KEY_H)
	_check(h.assignment_active and h.get_marker_position(TERRACE).is_finite(), "H opens assignment and builds the physical markers")
	var anchors := h.catalog.list_anchors()
	_check(anchors.size() == 29 and anchors.all(func(anchor): return h.get_marker_position(anchor.id).is_finite()),
		"all 29 catalog anchors receive in-world markers without scene wiring")
	_check(h.open_selector(TERRACE), "selector opens with assignment active")
	var role_popup := h.get_selector_popups()[0]
	role_popup.popup(Rect2i(80, 80, 220, 130))
	_check(role_popup.visible, "the native role dropdown is open")
	_tap_key(KEY_ESCAPE)
	_check(h.assignment_active and h.selected_anchor.is_empty() and not role_popup.visible,
		"Escape in the native role dropdown closes the selector before leaving assignment")
	_tap_key(KEY_E)
	_check(h.assignment_active and h.selected_anchor.is_empty(), "E has no assignment action")
	_tap_key(KEY_ESCAPE)
	_check(not h.assignment_active, "second Escape returns to free roam")
	var child_count := h.get_child_count()
	var orphans := Node.get_orphan_node_ids().size()
	for cycle in 3:
		_check(h.start_performance(TERRACE, TERRACE_SOLO, [ids[0]]).ok, "start real VRM playback " + str(cycle))
		var stage := h.get_performance_root(TERRACE)
		var actor := stage.get_child(0) as MOTION
		_check(not resident.anchor.visible and resident.anchor.process_mode == Node.PROCESS_MODE_DISABLED \
			and home.get_battle_actor(ids[0]).is_empty(), "original actor is hidden and suspended")
		if cycle != 1:
			for i in 5:
				await process_frame
			_check(stage.visible and actor.ready_for_review and actor.translation_policy == "shared_world" \
				and actor.translation_scale == 1.0 and actor.time > 0.0 and actor.character != resident.avatar.character,
				"real avatar advances on the shared motion clock")
			h._step_performances(actor.duration + 0.1)
			_check(actor.time >= 0.0 and actor.time < actor.duration, "motion loops within the authored duration")
		_tap_key(KEY_ESCAPE)
		_check(h.get_active_group_count() == 0 and not escape.is_open() and resident.anchor.visible \
			and not home.is_h_performance_borrowed(ids[0]),
			"Escape stops solo playback and restores its real actor without opening the quit dialog")
		await process_frame
		await process_frame
		_check(not is_instance_valid(actor) and not is_instance_valid(stage), "motion actor and stage are released")
	_check(h.get_child_count() == child_count and Node.get_orphan_node_ids().size() == orphans,
		"real VRM cycles leave no scene nodes or orphans")
	f.host.queue_free()
	await process_frame


func _check_master() -> void:
	var player := PLAYER.instantiate() as CONTROLLER
	var f := _fixture(false, player)
	player.set_spawn(Vector3(66.20, 4.30, 58.15), 0.8)
	var camera := Camera3D.new()
	f.host.add_child(camera)
	camera.make_current()
	var h: H = f.controller
	while not f.shop.bench.is_empty():
		f.shop.sell_bench_unit(0)
	var only_id: int = f.shop.board[0].instance_id
	_check(h.catalog.get_animation_profile("kk_ekiben_all").default_master_slot == 0 \
		and h.catalog.get_animation_profile(FENCE_ACTION).default_master_slot == 1 \
		and h.catalog.get_animation_profile("mmd_7869c66910b9_all").default_master_slot == 2,
		"authored Master defaults include all three source slots")
	_check(h.catalog.get_animation_profile("kk_kijoui_kunni_all").default_master_slot == -1 \
		and h.catalog.get_animation_profile("kk_kijoui_kunni_all").source_master_slot == 1,
		"explicit flexible-cast override preserves source evidence")
	_check(h.set_assignment_mode(true) and h.open_selector("l2_suite_01_bed") \
		and h.select_animation("kk_guawase_all") and H.MASTER_ID not in h.get_selected_slots() \
		and h.set_slot_operator(1, H.MASTER_ID) and h.set_slot_operator(0, H.MASTER_ID),
		"flexible pair defaults to operators and allows Master in either slot")
	_check(h.open_selector(FLOOR) and h.select_animation("mmd_7869c66910b9_all") \
		and h.get_selected_slots() == [only_id, 0, H.MASTER_ID] and not h.randomize_cast(),
		"three-player action places Master at C and requires two purchased operators")
	_check(not h.start_performance(TERRACE, TERRACE_SOLO, [H.MASTER_ID]).ok,
		"solo display accepts only a purchased operator")
	_check(h.set_assignment_mode(true) and h.open_selector(FENCE)
		and h.select_animation(FENCE_ACTION) and h.get_selected_slots() == [only_id, H.MASTER_ID],
		"one purchased operator fills a two-player default cast")
	_check(h.randomize_cast() and h.get_selected_slots() == [only_id, H.MASTER_ID], "randomize retains the selected Master slot")
	var saved := player.global_transform
	var pivot := player.camera_pivot.transform
	var velocity := player.velocity
	if not _check(h.start_performance(FENCE, FENCE_ACTION, h.get_selected_slots()).ok, "start calibrated railing performance"):
		f.host.queue_free()
		await process_frame
		return
	var stage := h.get_performance_root(FENCE)
	var avatar := stage.get_child(1) as MOTION
	_check(avatar.preview_model.resource_path == player.get_h_performance_model_path() and not player.visual.visible \
		and not player.is_physics_processing() and root.get_camera_3d() == player.camera, "real Master VRM with frozen and hidden locomotion")
	var zoom := player.spring_arm.spring_length
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	root.push_input(wheel, true)
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	root.push_input(right, true)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(110, -16)
	root.push_input(motion, true)
	for i in 4:
		await process_frame
	_check(player.spring_arm.spring_length < zoom and absf(player.camera_pivot.rotation.y) > 0.001 \
		and player.global_transform.is_equal_approx(saved), "orbit and wheel work while the body stays at its original position")
	_check_railing_pose(h, FENCE)
	_check(h.start_performance(TABLE, TABLE_ACTION, [only_id, H.MASTER_ID]).ok \
		and h.get_active_group_count() == 1 and h.get_master_anchor() == TABLE, "Master can switch anchors atomically with the same partner")
	await process_frame
	_check(not is_instance_valid(stage) and not player.visual.visible, "old cast is freed and no second Master remains")
	_tap_key(KEY_ESCAPE)
	_check(h.get_active_group_count() == 0 and player.visual.visible and player.is_physics_processing() \
		and player.global_transform.is_equal_approx(saved) and player.camera_pivot.transform.is_equal_approx(pivot) \
		and player.velocity.is_equal_approx(velocity) and root.get_camera_3d() == camera, "Escape restores camera, position, movement and visibility")
	_check(h.start_performance(FENCE, FENCE_ACTION, [only_id, H.MASTER_ID]).ok, "restart Master scene with deployed partner")
	f.phase.set_phase(DAY.Phase.BATTLE)
	_check(h.get_active_group_count() == 0 and player.visual.visible and not player.is_h_performance_view_active(), "battle interruption restores the real player when partner is deployed")
	f.phase.set_phase(DAY.Phase.NOON_ACTIVITY)
	_check(f.shop.buy_offer(4).ok, "buy a bench-only partner for Master")
	var bench_id: int = f.shop.bench[0].instance_id
	_check(h.start_performance(FENCE, FENCE_ACTION, [bench_id, H.MASTER_ID]).ok, "start Master scene with bench partner")
	f.phase.set_phase(DAY.Phase.BATTLE_PREP)
	_check(h.get_active_group_count() == 1 and h.get_master_anchor() == FENCE and player.is_h_performance_view_active(),
		"bench partner with Master continues uninterrupted into 13:00 battle prep")
	f.phase.set_phase(DAY.Phase.BATTLE)
	_check(h.get_active_group_count() == 1 and h.get_master_anchor() == FENCE and player.is_h_performance_view_active(),
		"bench partner with Master continues uninterrupted into 14:00 battle")
	_tap_key(KEY_ESCAPE)
	_check(h.get_active_group_count() == 0 and player.visual.visible and not player.is_h_performance_view_active(),
		"Escape still cleanly ends Master bench performance during battle")
	f.phase.set_phase(DAY.Phase.POST_BATTLE_REST)
	if _check(h.set_assignment_mode(true) and h.open_selector(CONNECTOR_FENCE) and h.select_animation(FENCE_ACTION)
		and h.start_performance(CONNECTOR_FENCE, FENCE_ACTION, [bench_id, H.MASTER_ID]).ok,
		"start the open connector handrail from the normal assignment selector"):
		for frame in 4:
			await process_frame
		_check_railing_pose(h, CONNECTOR_FENCE)
		_tap_key(KEY_ESCAPE)
		_check(player.visual.visible and not f.home.is_h_performance_borrowed(bench_id),
			"stopping the open connector cast restores both actors")
	f.host.queue_free()
	await process_frame


func _check_railing_pose(h: H, anchor_id: String) -> void:
	var stage := h.get_performance_root(anchor_id)
	var normal: Vector3 = h.catalog.compute_group_transform(anchor_id, FENCE_ACTION).standing_normal
	var anchor := h.catalog.get_anchor(anchor_id)
	var origin := Vector3(anchor.world_origin[0], anchor.world_origin[1], anchor.world_origin[2])
	var inside := true
	for performer: MOTION in stage.get_children():
		for bone: String in ["Hips", "LeftFoot", "RightFoot", "LeftToes", "RightToes"]:
			var index: int = performer.semantic_bones.get(bone, -1)
			if index < 0:
				inside = false
				continue
			var point := performer.skeleton.to_global(performer.skeleton.get_bone_global_pose(index).origin)
			inside = inside and normal.dot(point - origin) > 0.13
	_check(inside, "live railing cast pelvis, feet and toes all stay on the deck side " + anchor_id)
	var brace := stage.get_child(0) as MOTION
	for side in ["Left", "Right"]:
		var wrist := brace.skeleton.get_bone_global_pose(int(brace.semantic_bones[side + "Hand"])).origin
		var finger := brace.skeleton.get_bone_global_pose(int(brace.semantic_bones[side + "MiddleProximal"])).origin
		var hand := brace.skeleton.to_global(wrist.lerp(finger, 0.63))
		_check(absf(hand.y - (origin.y + anchor.surface_rel_y + 0.024)) < 0.09
			and absf(normal.dot(hand - origin) - 0.047) < 0.11,
			"physical palm contact remains near the measured handrail " + anchor_id + " " + side)


func _check_escape_priority() -> void:
	var player := PLAYER.instantiate() as CONTROLLER
	var f := _fixture(true, player)
	var h: H = f.controller
	var terminal: TERMINAL = f.terminal
	var escape: ESCAPE_MENU = f.escape
	var home: HOME = f.home
	var ids: Array[int] = f.ids
	var original_mouse_mode := Input.mouse_mode
	var original_body := player.global_transform
	_check(h.start_performance(FENCE, FENCE_ACTION, [ids[1], H.MASTER_ID]).ok \
		and h.start_performance(TERRACE, TERRACE_SOLO, [ids[2]]).ok, "start both Master and solo groups")
	_tap_key(KEY_TAB)
	_check(terminal.is_open() and player.tactical_input_locked, "Tab opens and locks player controls")
	_tap_key(KEY_ESCAPE)
	_check(not terminal.is_open() and not player.tactical_input_locked and h.get_active_group_count() == 2 \
		and not escape.is_open(), "Escape closes only the tactical terminal while both groups keep playing")
	_tap_key(KEY_H)
	_check(h.assignment_active and h.open_selector(FENCE), "open an H selector over active performances")
	_tap_key(KEY_ESCAPE)
	_check(h.selected_anchor.is_empty() and h.assignment_active and h.get_active_group_count() == 2 \
		and not escape.is_open(), "Escape closes only the H selector")
	_tap_key(KEY_ESCAPE)
	_check(not h.assignment_active and h.get_master_anchor() == FENCE and h.get_active_group_count() == 2 \
		and not escape.is_open(), "Escape exits assignment without stopping a performance")
	_tap_key(KEY_ESCAPE)
	_check(h.get_master_anchor().is_empty() and h.get_performance_root(TERRACE) != null \
		and not home.is_h_performance_borrowed(ids[1]) and home.is_h_performance_borrowed(ids[2]) \
		and player.visual.visible and player.is_physics_processing() and not player.is_h_performance_view_active() \
		and player.global_transform.is_equal_approx(original_body) and not escape.is_open(),
		"first playback Escape stops Master only and restores roaming")
	_tap_key(KEY_ESCAPE)
	_check(h.get_active_group_count() == 0 and not home.is_h_performance_borrowed(ids[2]) \
		and not escape.is_open(), "second playback Escape stops the remaining solo without prompting to quit")
	player.dragging_camera = true
	var mouse_before_prompt := Input.mouse_mode
	_tap_key(KEY_ESCAPE)
	_check(escape.is_open() and paused and not player.can_process() and not player.dragging_camera \
		and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "third Escape opens the modal, releases the mouse and pauses roaming")
	_tap_key(KEY_ESCAPE, true)
	_tap_key(KEY_ESCAPE, false, false)
	_tap_key(KEY_ENTER)
	_tap_key(KEY_H)
	_tap_key(KEY_TAB)
	_check(escape.is_open() and not terminal.is_open() and not h.assignment_active and paused,
		"key repeat, release, Enter, H and Tab cannot leave or confirm the modal")
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_tap_key(KEY_ESCAPE)
	_check(not escape.is_open() and not paused and player.can_process() and Input.mouse_mode == mouse_before_prompt,
		"fourth Escape restores the saved cursor mode and resumes without quitting")
	_tap_key(KEY_ESCAPE)
	await process_frame
	var resume_button := escape.find_child("ContinueGame", true, false) as Button
	var exit_button := escape.find_child("ExitGame", true, false) as Button
	_check(resume_button != null and exit_button != null and exit_button.focus_mode == Control.FOCUS_NONE,
		"modal offers a mouse-only exit button and a continue button")
	if resume_button != null:
		_click_button(resume_button)
	_check(not escape.is_open() and not paused and Input.mouse_mode == mouse_before_prompt,
		"clicking Continue resumes without quitting")
	_check(h.start_performance(TERRACE, TERRACE_SOLO, [ids[2]]).ok \
		and h.start_performance(FLOOR, FLOOR_PAIR, [ids[1], ids[3]]).ok, "start two groups without Master")
	var near_group := h.get_performance_root(FLOOR)
	if near_group != null:
		player.global_position = near_group.global_position
	_tap_key(KEY_ESCAPE)
	_check(h.get_performance_root(FLOOR) == null and h.get_performance_root(TERRACE) != null \
		and not home.is_h_performance_borrowed(ids[1]) and not home.is_h_performance_borrowed(ids[3]) \
		and not escape.is_open(), "Escape stops the nearest non-Master group even when it was started last")
	_tap_key(KEY_ESCAPE)
	_check(h.get_active_group_count() == 0 and not escape.is_open(), "the final non-Master group consumes its own Escape")
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	root.push_input(cancel, true)
	_check(escape.is_open(), "a mapped ui_cancel event follows the same priority chain")
	root.push_input(cancel, true)
	_check(not escape.is_open() and not paused, "mapped ui_cancel dismisses the confirmation without quitting")
	Input.mouse_mode = original_mouse_mode
	f.host.queue_free()
	await process_frame


func _verify_confirm_exit() -> void:
	var escape := ESCAPE_MENU.new()
	root.add_child(escape)
	_tap_key(KEY_ESCAPE)
	await process_frame
	var button := escape.find_child("ExitGame", true, false) as Button
	if not escape.is_open() or button == null:
		push_error("FAIL: missing standalone quit confirmation")
		quit(1)
		return
	button.pressed.connect(func(): print("Confirmed quit button clicked"))
	_click_button(button)
	await process_frame
	push_error("FAIL: clicking the quit button did not exit")
	quit(1)


func _click_button(button: Button) -> void:
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = button.get_global_rect().get_center()
		click.pressed = pressed
		root.push_input(click, true)


func _tap_key(key: Key, echo := false, pressed := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	event.echo = echo
	root.push_input(event, true)


func _check(condition: bool, message: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + message)
	return condition

