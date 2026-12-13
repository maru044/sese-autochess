extends "res://scripts/tools/test_autochess_tab.gd"
## Windows: set the test process APPDATA to <project>/.godot/escape_menu_lab_*.
## Never exercise the settings commit path under a normal player profile.
const CARRY := preload("res://scripts/island/island_board_carry_controller.gd")
const ESC := preload("res://scripts/island/island_escape_menu.gd")
const STORE := preload("res://scripts/ui/game_settings_store.gd")


func _run() -> void:
	var safe := ProjectSettings.globalize_path("res://.godot/escape_menu_lab_")
	if not OS.get_user_data_dir().replace("\\","/").begins_with(safe):
		push_error("Requires an isolated escape_menu_lab_ profile.")
		quit(1)
		return
	var existed := FileAccess.file_exists(STORE.PATH)
	var previous := FileAccess.get_file_as_bytes(STORE.PATH) if existed else PackedByteArray()
	var startup := root.get_node("DisplayStartup")
	startup.settings.reset()
	startup.settings.values.mode = 0
	startup.settings.values.resolution = 1
	print("ESC isolated, buses=",AudioServer.bus_count)
	await super._run()
	if existed:
		var file := FileAccess.open(STORE.PATH,FileAccess.WRITE)
		file.store_buffer(previous)
		file.close()
	elif FileAccess.file_exists(STORE.PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(STORE.PATH))
	print("ESC restored test profile=", FileAccess.file_exists(STORE.PATH)==existed)


func _layout(menu: ESC, page: int) -> void:
	var bounds := menu._panel.get_global_rect()
	test(paused and menu.is_open() and menu._index==page,"active page %d"%page)
	test(root.get_visible_rect().encloses(bounds) and bounds.size==ESC.SIZE, "stable panel")
	for i in menu._pages.size():
		test(menu._pages[i].is_visible_in_tree()==(i==page),"only active content")
	for item in menu._panel.find_children("*","Control",true,false):
		if item.is_visible_in_tree() and (item is Button or item is HSlider):
			test(bounds.grow(1).encloses(item.get_global_rect()),"control inside frame "+item.name)


func _exercise() -> void:
	var island := current_scene
	var menu: ESC = island._escape_menu
	var startup := root.get_node("DisplayStartup")
	var ctrl: CARRY = island.get_node("IslandBoardCarry")
	var shop := ctrl._shop
	var phase := menu._terminal._day_phase
	var player := ctrl._player
	player.set_physics_process(false)
	var cell := Vector2i(6,1)
	var origin := ctrl._board.cell_to_world(cell)
	var right := (ctrl._board.cell_to_world(cell+Vector2i.RIGHT)-origin).normalized()
	var forward := (ctrl._board.cell_to_world(cell+Vector2i.DOWN)-origin).normalized()
	player.global_position = origin + Vector3.UP*0.02
	if pictures:
		var look := (forward*4.4-right*3.65).normalized()
		player.visual.rotation.y = atan2(look.x, look.z)
		island._h_preview_camera(origin-look*4.9+Vector3.UP*3.25,origin+look*0.92+Vector3.UP*0.62,57)
	shop.level=4
	shop.gold=99
	var roster := {"fu_xuan":[4,3],"jingliu":[6,3],"tingyun":[7,2],"ganyu":[4,4]}
	for id: String in roster:
		_add(shop,id)
		test(shop.deploy_from_bench(0,roster[id][0],roster[id][1]).ok,"place "+id)
	shop.gold=6
	shop.state_changed.emit()
	await _frames(34)
	_key(KEY_TAB)
	_key(KEY_ESCAPE)
	test(not menu.is_open() and not menu._terminal.is_open(), "Esc closes tactics first")
	_key(KEY_ESCAPE)
	await _frames()
	_layout(menu,0)
	_move(Vector2(10,10))
	await _capture("esc_pause")
	_key(KEY_T)
	_key(KEY_Q)
	_key(KEY_V)
	test(phase.get_phase()==0 and not ctrl.is_picker_open(),"paused hotkeys")
	_click(menu._tabs[1])
	await _frames()
	_layout(menu,1)
	for i in 3:
		test(menu._slots[i].get_node("Empty").visible,"empty slot")
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	await _frames()
	test(not SAVE.read_slot("slot_1").is_empty() and menu._save_status.text.contains("槽位 1"),"keyboard save")
	test(menu.find_child("Save1",true,false).text=="覆盖保存","occupied label")
	_click(menu.find_child("Save1",true,false))
	test(menu._save_status.text.contains("槽位 1"),"original single click overwrite")
	_key(KEY_ESCAPE)
	test(not paused and not menu.is_open(),"Esc from saves")
	_key(KEY_T)
	await _frames(4)
	_key(KEY_T)
	await _frames(4)
	_key(KEY_ESCAPE)
	_key(KEY_TAB)
	await _frames(4)
	_click(menu.find_child("Save2",true,false))
	_move(Vector2(10,10))
	await _frames(12)
	_layout(menu,1)
	test(SAVE.read_slot("slot_2").get("phase")==2,"midday slot")
	await _capture("esc_save")
	_key(KEY_RIGHT)
	await _frames(12)
	_layout(menu,2)
	var settings := menu._settings
	test(settings._content.find_children("*","PopupMenu",true,false).size()==1,"resolution selector")
	await _capture("esc_settings")
	var popup: PopupMenu = settings._content.find_children("*","PopupMenu",true,false)[0]
	_click(settings._content.find_child("1920*",true,false))
	await _frames()
	test(popup.visible and paused, "resolution opens")
	if popup.visible:
		print("ESC popup ",popup.is_embedded()," ",popup.position," ",popup.size)
		if popup.is_embedded():
			var pos := Vector2(popup.position) + Vector2(popup.size.x/2.0, popup.size.y/6.0)
			_move(pos)
			await _frames(8)
			for down in [true,false]:
				var click := InputEventMouseButton.new()
				click.position = pos
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = down
				root.push_input(click,true)
			await _frames(6)
		if is_instance_valid(popup) and popup.visible:
			print("ESC popup fallback activate")
			popup.activate_item(0)
		await _frames(8)
		print("ESC draft ",settings.draft.values.resolution," ",root.size," ",paused)
	test(settings.draft.values.resolution==0 and root.size==Vector2i(1920,1080) and paused,"resolution draft only")
	_click(settings._content.find_child("中",true,false))
	await _frames()
	test(settings.draft.values.quality==0,"quality draft")
	_click(settings._tabs[1])
	await _frames()
	var slider: HSlider = settings._content.find_children("*","HSlider",true,false)[0]
	_click(slider)
	test(settings.draft.values.master!=85 and startup.settings.values.master==85,"unapplied volume")
	_click(settings._tabs[2])
	await _frames()
	var toggles:=settings._content.find_children("*","Button",true,false)
	_click(toggles[0])
	_click(toggles[1])
	_click(settings._content.find_children("*","HSlider",true,false)[0])
	test(settings.draft.values.invert_y and not settings.draft.values.smooth,"camera draft")
	_click(menu._tabs[1])
	_click(menu._tabs[2])
	test(settings.draft.values.invert_y and settings._tab==2,"draft retained across pages")
	_click(settings.find_child("保存设置",true,false))
	await _frames(6)
	var commit := STORE.new()
	test(commit.read() and commit.values==settings.draft.values and commit.values==startup.settings.values,"saved global values")
	test(is_equal_approx(player._sensitivity.y, -commit.values.sensitivity) and not player._smooth_camera,"applied mouse")
	test(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(0)),float(commit.values.master)/100.0),"master applied")
	test(paused and phase.get_phase()==2, "still paused")
	test(root.size==Vector2i(1600,900) and root.msaa_3d==Viewport.MSAA_DISABLED,"resolution and quality applied")
	_click(settings.find_child("恢复默认",true,false))
	test(not settings.draft.values.invert_y and startup.settings.values.invert_y,"restore default is draft only")
	_click(menu.find_child("CloseMenu",true,false))
	test(not paused, "mouse close")
	if pictures:
		root.size=Vector2i(1366,768)
	await _frames(8)
	_key(KEY_ESCAPE)
	_layout(menu,0)
	if pictures:
		root.size=Vector2i(1366,768)
		await _frames(8)
	_click(menu.find_child("HelpTab",true,false))
	await _frames()
	_layout(menu,3)
	var help := menu._help_scroll
	test(help.scroll_vertical==0 and help.get_v_scroll_bar().visible, "help starts at top and scrolls")
	var captions := []
	for item in menu._pages[3].find_children("*","Label",true,false):
		captions.append(item.text)
		var font: Font = item.get_theme_font("font")
		test(font.get_string_size(item.text, HORIZONTAL_ALIGNMENT_LEFT, -1, item.get_theme_font_size("font_size")).x <= item.size.x, "help fits: "+item.text)
	for caption in ["01  探索与镜头", "02  角色与场景互动", "03  商店、布阵与战斗", "04  菜单与显示", "F3"]:
		test(caption in captions,"help documents "+caption)
	await _capture("esc_help")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = help.get_global_rect().get_center()
	root.push_input(wheel,true)
	await _frames()
	test(help.scroll_vertical>0,"wheel scrolls help")
	var before := help.scroll_vertical
	_key(KEY_PAGEDOWN)
	_key(KEY_DOWN)
	await _frames()
	test(help.scroll_vertical>before and paused,"keys scroll without resuming")
	_key(KEY_T)
	test(phase.get_phase()==2,"help consumes gameplay key")
	_key(KEY_TAB)
	await _frames()
	_layout(menu,0)
	_key(KEY_LEFT)
	await _frames()
	_layout(menu,3)
	_key(KEY_ESCAPE)
	test(not paused and not menu.is_open(),"Esc from help only resumes")
	_key(KEY_ESCAPE)
	_key(KEY_LEFT)
	await _frames()
	_layout(menu,3)
	test(help.scroll_vertical==0,"reopen resets help scroll")
	_key(KEY_LEFT)
	await _frames()
	_layout(menu,2)
	test(settings.draft.values.invert_y,"draft discarded on close")
	_move(Vector2(10,10))
	await _capture("esc_small")
	_click(menu._tabs[0])
	_click(menu.find_child("ContinueGame",true,false))
	test(not paused,"continue")
	_key(KEY_T)
	await _frames(4)
	_key(KEY_T)
	await _frames(20)
	var battle = island._battle_director
	test(phase.get_phase()==4 and battle.auto_play,"live autoplay")
	_key(KEY_ESCAPE)
	await _frames()
	_key(KEY_T)
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	_key(KEY_V)
	var tick: int = battle._stats.latest_tick
	var state: int = battle.state
	var frozen := create_timer(0.1,false)
	await create_timer(0.7,true).timeout
	test(paused and is_equal_approx(frozen.time_left,0.1),"gameplay timer frozen")
	test(tick==battle._stats.latest_tick and state==battle.state and battle.auto_play and not battle._stats_panel.collapsed,"battle frozen")
	_click(menu._tabs[1])
	_click(menu.find_child("Save3",true,false))
	await _frames()
	_layout(menu,1)
	test(SAVE.read_slot("slot_3").get("phase")==3,"battle save restores to prep")
	for row in menu._slots:
		test(not row.get_node("Empty").visible,"all occupied")
	_click(menu._tabs[0])
	_click(menu.find_child("ReturnTitle",true,false))
	await scene_changed
	await _frames(5)
	test(not paused and current_scene.scene_file_path=="res://scenes/main_menu.tscn","return title")
	_click(current_scene.navigation[3])
	await _frames()
	var drawer = current_scene.drawer.get_child(1)
	test(drawer.draft.values==commit.values,"title settings match")
	_key(KEY_ESCAPE)
	test(current_scene.active==-1,"title ESC not swallowed")
	_click(current_scene.navigation[0])
	await scene_changed
	await _frames(5)
	test(current_scene._checkpoint_phase.get_phase()==3, "title auto save restores prep")
	test(current_scene.player._sensitivity.y<0 and not current_scene.player._smooth_camera,"new scene reads settings")
	completed = true
