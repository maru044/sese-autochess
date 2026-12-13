extends SceneTree

const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const SHOP := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const HUD := preload("res://scripts/ui/sea_glass_hud.gd")
var checked := 0
var passed := 0
var render := false


func _initialize() -> void:
	_run.call_deferred()


func check(valid: bool, message: String) -> bool:
	checked += 1
	if valid:
		passed += 1
	else:
		push_error(message)
	return valid


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)


func _capture(view: String) -> void:
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	check(shot.get_size() == Vector2i(1664, 936), "native preview size")
	check(shot.save_png("res://.godot/cp22_preview_%s.png" % view) == OK, "save " + view)


func _run() -> void:
	render = "--hud-preview" in OS.get_cmdline_user_args()
	if render:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1664, 936)
	await process_frame
	await process_frame
	if check(change_scene_to_file("res://scenes/clover_island.tscn") == OK, "load island"):
		await scene_changed
		await _exercise(current_scene)
		unload_current_scene()
	for i in 10:
		await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	check(orphans == 0, "orphan count %d" % orphans)
	print("Checkpoint 22: %d/%d %s, orphans=%d" % [passed, checked, "PASS" if passed == checked else "FAIL", orphans])
	quit(0 if passed == checked else 1)


func _exercise(island: Node) -> void:
	var shop_ui: SHOP = island.get_node("Landscape/Structures/SummoningShop/ShopController")
	var shop := shop_ui.shop_system
	var phase := shop_ui._day_phase
	var battle: DIRECTOR = island._battle_director
	var monitor := island.get_node("PerformanceMonitor")
	check(not monitor._button.visible and not monitor._panel.visible, "performance display initially hidden")
	_press(KEY_F3)
	check(monitor._panel.visible and not monitor._button.visible, "F3 opens performance display")
	_press(KEY_F3)
	check(not monitor._panel.visible, "F3 closes performance display")
	check(Array(DAY.PHASE_LABELS) == ["商店", "热身", "午餐", "备战", "战斗", "休息"], "short phase labels")
	check(shop_ui._hud_stats.text == "第 1 天 · 10:00 商店", "morning HUD")
	check(shop_ui._hud_level.text.contains("EXP") and shop_ui._experience.max_value == shop.get_exp_to_next()
		and shop_ui._experience.value == shop.exp, "level and experience")
	check(shop_ui._hud_gold.text == "金币 %dG · 免费刷新 %d" % [shop.gold, shop.free_refreshes]
		and shop_ui._hud_gold.get_theme_color("font_color") == HUD.INK, "navy economy text")
	var labels := shop_ui.get_top_right_hud().find_children("*", "Label", true, false)
	check(labels.size() == 3 and labels.all(func(label): return not label.text.contains("备战席")), "no bench list")
	var player: Node3D = island.player
	player.set_physics_process(false)
	var terminal := shop_ui._terminal.global_position
	player.global_position = Vector3(terminal.x - 0.65, 4.01, terminal.z)
	if render:
		player.visual.rotation.y = PI * 0.5
		island._h_preview_camera(Vector3(70.7, 6.85, 70.5), Vector3(77.2, 4.65, 67.6), 55.0)
	var deadline := Time.get_ticks_msec() + 30000
	while not shop_ui.is_ready_to_refresh() and Time.get_ticks_msec() < deadline:
		await process_frame
	shop_ui._update_prompt()
	check(shop_ui._prompt.visible and shop_ui._prompt.text.begins_with("[E] 刷新 ")
		and shop_ui._prompt.text.contains("[F] 买经验") and not shop_ui._prompt.text.contains("金币"), "two short shop chips")
	var second := HUD.strip(shop_ui._prompt.get_parent(), HUD.Lane.BOARD)
	second.text = "[Q] 上阵"
	second.show()
	check(second.get_global_rect().end.y < shop_ui._prompt.get_global_rect().position.y, "concurrent prompts stack vertically")
	for chip in shop_ui._prompt.get_children():
		check(chip.get_child(0).material.get_shader_parameter("quiet"), "plain keys without a colored halo")
	second.free()
	if render:
		for i in 12:
			await process_frame
		await _capture("shop")
	var old_level := shop.level
	_press(KEY_F)
	check(shop.level > old_level or shop.exp > 0, "refresh station owns F")
	island._deploy_board_preview(shop, true)
	check(shop.board.size() == 4, "board prepared")
	shop.gold = 17
	shop.buy_exp()
	shop.buy_offer(4)
	phase.set_phase(DAY.Phase.ENEMY_ARRIVAL)
	phase.set_phase(DAY.Phase.NOON_ACTIVITY)
	phase.set_phase(DAY.Phase.BATTLE_PREP)
	check(shop_ui._hud_stats.text.ends_with("13:00 备战") and shop_ui._phase_button.visible, "prep phase button")
	check(shop_ui._experience.size.y <= 14 and shop_ui._experience.value == 4, "slim live experience bar")
	player.global_position = Vector3(63.85, 4.01, 57.57)
	if render:
		shop_ui._home.complete_board_arrivals_immediately()
		if not shop.bench.is_empty():
			var id := int(shop.bench[0].instance_id)
			shop_ui._home.release_daily_slot(id)
			shop_ui._home.assign_daily_slot(id, "lounge_sofa_02", true)
		island._daily_interaction.request_slot("lounge_sofa_01", true)
		island._h_preview_camera(Vector3(62.0, 7.05, 59.4), Vector3(65.23, 4.57, 57.86), 56.0)
		await create_timer(4.5).timeout
		await _capture("roam")
		island._daily_interaction.interrupt()
		var court: Node3D = island.central_courtyard
		var center: Vector3 = (court.grid_to_world(4, 4) + court.grid_to_world(5, 5)) * 0.5
		var forward: Vector3 = (court.grid_to_world(5, 9) - court.grid_to_world(5, 0)).normalized()
		var right: Vector3 = (court.grid_to_world(9, 5) - court.grid_to_world(0, 5)).normalized()
		player.global_position = center - forward * 3.0 - right * 6.3
		island._h_preview_camera(center - forward * 6.25 + Vector3.UP * 7.8, center - forward * 1.02, 66.0)
	phase.set_phase(DAY.Phase.BATTLE)
	check(battle.auto_play and not shop_ui._phase_button.visible and shop_ui._phase_button.disabled, "battle starts automatically, phase locked")
	deadline = Time.get_ticks_msec() + 30000
	while battle.state == DIRECTOR.State.LOADING and Time.get_ticks_msec() < deadline:
		await process_frame
	if not check(battle._engine.tick == 1 and battle.state in [DIRECTOR.State.MOVING, DIRECTOR.State.ACTING], "first automatic tick"):
		return
	if render:
		while battle.state != DIRECTOR.State.REPORT and Time.get_ticks_msec() < deadline:
			if battle.state == DIRECTOR.State.ACTING and battle._age >= DIRECTOR.LAUNCH_TIME + 0.46:
				break
			await process_frame
		await _capture("battle")
	battle.set_process(false)
	check(battle._summary.text.begins_with("自动战斗") and battle._auto.text == "暂停 [Space]", "automatic controls")
	check(battle._hud.find_children("*", "Button", true, false) == [battle._auto]
		and battle._execution_banner.find_children("*", "Button", true, false).is_empty(), "no developer controls or skip button")
	_press(KEY_K)
	check(battle.state != DIRECTOR.State.REPORT, "K cannot resolve the battle")
	_press(KEY_SPACE)
	check(not battle.auto_play and battle._auto.text == "继续 [Space]" and not player.jump_requested, "Space pauses without jumping")
	for i in 12:
		if battle.state == DIRECTOR.State.AWAITING_NEXT_TICK:
			break
		battle.advance_playback(20.0)
	battle.advance_playback(5.0)
	check(battle.state == DIRECTOR.State.AWAITING_NEXT_TICK and battle._engine.tick == 1
		and battle._summary.text.begins_with("已暂停"), "paused safely between ticks")
	_press(KEY_SPACE)
	check(battle.auto_play and battle._engine.tick == 2, "Space resumes")
	battle._auto.pressed.emit()
	check(not battle.auto_play, "pause button")
	battle._auto.pressed.emit()
	check(battle.auto_play, "resume button")
	for i in 12:
		if battle._engine.tick > 2:
			break
		battle.advance_playback(20.0)
	check(battle._engine.tick > 2, "continuous advancement")
	battle.resolve_remaining()
	check(battle._report.visible and not battle._hud.visible and battle._report_text.text.contains("战利品"), "reward report")
	battle.enter_rest()
	check(not battle._report.visible and shop_ui._hud_stats.text.ends_with("15:00 休息"), "return to rest")
