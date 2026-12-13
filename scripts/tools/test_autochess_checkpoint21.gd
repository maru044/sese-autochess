extends SceneTree

const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const STORE := preload("res://scripts/ui/game_settings_store.gd")
const MENU := "res://scenes/main_menu.tscn"
const ISLAND := "res://scenes/clover_island.tscn"
const PREVIEW := "res://.godot/cp21_preview_%s.png"

var passed := 0
var failed := 0
var _prefix := "autochess_cp21_%d_" % OS.get_process_id()


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("CP21 " + message)


func _fixture(id: String, day: int, stage: int, difficulty: String) -> Dictionary:
	var shop := SAVE.SHOP.new()
	shop.start_new_run(825)
	var ai := SAVE.AI.new()
	ai.start_new_run(825, difficulty, "flex")
	var phase := SAVE.DAY.new()
	shop.buy_offer(0)
	if not shop.bench.is_empty():
		shop.deploy_from_bench(0, 4, 2)
	for d in range(1, day+1):
		if d > 1:
			shop.advance_to_next_day()
		if d < day or stage > 0:
			ai.decide_day(d)
	phase.reset_to_morning(day)
	phase.set_phase(stage)
	if stage == SAVE.DAY.Phase.POST_BATTLE_REST:
		shop._battle_outcomes[day] = {"win": true}
	check(SAVE.save_slot(id, shop, phase, ai), "write " + id)
	return SAVE.capture(shop,phase,ai)


func _slots() -> void:
	var phases := [0, 1, 2, 5]
	var difficulties := ["casual", "standard", "hard", "nightmare"]
	var expected := {}
	for i in 4:
		expected[SAVE.SLOTS[i]] = _fixture(SAVE.SLOTS[i], i+1, phases[i], difficulties[i])
	var rows := SAVE.list_slots()
	check(rows.size() == 4 and SAVE.latest_slot() == "slot_3", "latest valid slot")
	for id in SAVE.SLOTS:
		var payload := SAVE.read_slot(id)
		var original: Dictionary = expected[id]
		check(payload.has("meta") and rows.has(id) and rows[id].slot_id == id and rows[id].saved_at.length() == 16, "header " + id)
		check(payload.meta.day == original.player.day and payload.meta.difficulty_id == original.opponent.difficulty_id and payload.meta.clock_text == SAVE.DAY.CLOCK_TEXT[original.phase], "day and difficulty")
		var probe := SAVE.SHOP.new()
		probe.start_new_run(5)
		var clock := SAVE.DAY.new()
		var ai := SAVE.restore_startup(payload, probe, clock)
		check(ai != null and ai.archetype_id == "flex" and ai.difficulty_id == payload.meta.difficulty_id, "restore strategy")
		check(probe.day == original.player.day and probe.gold == original.player.gold and probe.board == original.player.board and not probe.board.is_empty(), "restore player")
		check(clock.get_phase() == original.phase and SAVE.capture(probe, clock, ai) == original, "round trip " + id)
	check(SAVE.thumbnail(0) == SAVE.thumbnail(1) and SAVE.thumbnail(2) == SAVE.thumbnail(4) and SAVE.thumbnail(5) != SAVE.thumbnail(4), "thumbnail phases")
	var file := FileAccess.open(SAVE.slot_path("slot_3"), FileAccess.WRITE)
	file.store_string("corrupt save")
	file.close()
	check(not SAVE.list_slots().has("slot_3") and SAVE.latest_slot() == "slot_2", "ignore corrupt data")
	check(not SAVE.delete_slot("other"), "reject unknown slot")
	for id in SAVE.SLOTS:
		check(SAVE.delete_slot(id), "delete " + id)


func _settings() -> void:
	var path := "user://" + _prefix + "settings.cfg"
	var config := STORE.new()
	config.values.merge({"resolution":2, "mode":0, "quality":2, "master":50, "music":0,
		"sfx":25, "vsync":false, "sensitivity":1.4, "invert_y":true, "smooth":false}, true)
	check(config.save(path), "persist settings")
	var other := STORE.new()
	check(other.read(path) and other.values == config.values, "read settings")
	other.apply(root, false)
	check(is_equal_approx(AudioServer.get_bus_volume_db(0), linear_to_db(0.5)), "apply master bus")
	other.reset()
	check(other.values == STORE.DEFAULTS, "reset defaults")
	root.get_node("DisplayStartup").settings.apply(root, false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _capture() -> void:
	_fixture("slot_2",1,5,"casual")
	_fixture("slot_1",2,0,"standard")
	_fixture("auto",3,3,"standard")
	change_scene_to_file(MENU)
	await scene_changed
	var menu := current_scene
	for i in 5:
		if i == 0:
			menu.navigation[1].highlight(true)
		else:
			menu.select(i)
		if i == 4:
			menu._api._url.text = "https://api.openai.com/v1"
			menu._api._model.text = "gpt-4o-mini"
			menu._api._key.text = "example-only"
			menu._api._stream_usage.button_pressed = true
		await create_timer(1.5 if i == 0 else 0.5).timeout
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var path := PREVIEW % ["title","new","load","system","api"][i]
		check(frame.get_size() == Vector2i(1664,936) and frame.save_png(path) == OK, "capture " + path)
		print("CP21 ", path, " ", frame.get_size())


func _navigation() -> void:
	check(change_scene_to_file(MENU) == OK, "title scene")
	await scene_changed
	var menu := current_scene
	check(menu.active == -1 and menu.navigation.size() == 6 and menu.navigation[0].disabled, "empty title")
	for i in range(1,5):
		_click(menu.navigation[i])
		check(menu.active == i and is_instance_valid(menu.drawer), "open drawer %d" % i)
		await create_timer(0.26).timeout
		if i == 1:
			_click(menu._difficulty_buttons.hard.item)
			check(menu.difficulty == "hard", "click hard")
		if i == 3:
			var settings: Node = menu.drawer.get_child(1)
			for tab in [1,2,0]:
				_click(settings._tabs[tab])
				check(settings._tab == tab, "settings tab")
		if i == 4:
			var api = menu._api
			var path := "user://" + _prefix + "llm.cfg"
			api._client.settings_path = path
			for channel in ["dialogue","assistant"]:
				_click(api._routes[channel])
				check(api._channel == channel, "switch channel")
				api._url.text = "https://example.org/v1"
				api._key.text = "fixture"
				api._model.text = "test-" + channel
				_click(api.find_child("保存配置", true, false))
				api._client.profiles[channel].model = ""
			check(api._client.reload_profiles(), "API config written")
			for channel in ["dialogue","assistant"]:
				api._load_route(channel)
				check(api.embedded and api._key.secret and api._model.text == "test-" + channel, "embedded " + channel)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		_click(menu.navigation[i])
		check(menu.active == -1 and menu.drawer == null, "close drawer")
	_fixture("slot_3", 1, 0, "standard")
	menu.select(2)
	menu._delete_slot()
	menu._delete_slot()
	check(menu.navigation[0].disabled and SAVE.read_slot("slot_3").is_empty(), "confirm last deletion")
	menu.select(-1)
	_fixture("slot_1",2,1,"hard")
	menu.select(2)
	check(not menu.navigation[0].disabled, "continue enabled")
	menu._delete_slot()
	check(menu._confirming and not SAVE.read_slot("slot_1").is_empty(), "delete requires confirmation")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	menu._input(escape)
	menu._input(escape)
	check(menu.active == -1, "escape closes drawer")
	menu.navigation[0].pressed.emit()
	await scene_changed
	var island := current_scene
	check(island.scene_file_path == ISLAND and island._checkpoint_shop.day == 2 and island._checkpoint_phase.get_phase() == 1, "continue enters island")
	check(island._checkpoint_board.get_ai_opponent().difficulty_id == "hard", "restored difficulty")
	island._checkpoint_phase.advance_phase(island._checkpoint_shop)
	await process_frame
	await process_frame
	check(SAVE.read_slot("auto").get("phase") == 2, "phase autosave")
	island._escape_menu._show_confirmation()
	island._escape_menu.find_child("Save2",true,false).pressed.emit()
	check(paused and SAVE.read_slot("slot_2").get("phase") == 2, "manual save")
	island._escape_menu.find_child("ReturnTitle",true,false).pressed.emit()
	await scene_changed
	check(not paused and current_scene.scene_file_path == MENU and not current_scene.navigation[0].disabled, "resume title")
	current_scene.select(1)
	current_scene._choose_level("casual")
	current_scene._launch("new_game")
	await scene_changed
	check(current_scene._checkpoint_shop.day == 1 and current_scene._checkpoint_board.get_ai_opponent().difficulty_id == "casual", "fresh run")
	current_scene._checkpoint_shop.buy_offer(0)
	await process_frame
	await process_frame
	check(SAVE.read_slot("auto").player.offers[0].is_empty(), "transaction autosave")
	current_scene._return_to_title()
	await scene_changed
	check(current_scene.scene_file_path == MENU and not paused, "second return")


func _click(button: Button) -> void:
	var position := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = position
	root.push_input(motion, true)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = position
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		root.push_input(click, true)


func _run() -> void:
	SAVE.slot_prefix = _prefix
	if "--render-menu" in OS.get_cmdline_user_args():
		await _capture()
	else:
		_slots()
		_settings()
		await _navigation()
	unload_current_scene()
	for id in SAVE.SLOTS:
		SAVE.delete_slot(id)
	for frame in 6:
		await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if orphans > 0:
		Node.print_orphan_nodes()
	check(orphans == 0, "orphan count %d" % orphans)
	print("Checkpoint 21: %d/%d PASS, orphans=%d" % [passed,passed+failed,orphans])
	quit(int(failed > 0))
