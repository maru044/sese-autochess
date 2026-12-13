extends "res://scripts/tools/test_autochess_tab.gd"
const F := preload("res://scripts/island/island_f_interaction_controller.gd")
func _both_full() -> void:
	pass

func _run() -> void:
	if not OS.get_user_data_dir().replace("\\","/").begins_with(ProjectSettings.globalize_path("res://.godot/glass_dialogue_lab_")):
		quit(2)
		return
	await super._run()

func _exercise() -> void:
	var island := current_scene
	var f: F = island.get_node("IslandFInteraction")
	var p := f._player
	var home := f._residents
	p.set_physics_process(false)
	f._shop.gold=10
	_add(f._shop,"lynette")
	await _frames(24)
	var id: int = f._shop.bench[0].instance_id
	var center := Vector3(65.6,4.01,58.2)
	var eye := Vector3(1.85,1.46,3.65)
	var aim := Vector3(0.06,1.18,0.71)
	p.global_position = center + Vector3.BACK*1.38
	p.visual.rotation.y = PI
	island._h_preview_camera(center+eye,center+aim,28.0)
	home.release_daily_slot(id)
	var actor: F.RESIDENTS.Resident = home._residents[id]
	actor.position = center
	actor.state = F.RESIDENTS.ResidentState.HOME_IDLE
	actor.route.clear()
	actor.entry_points.clear()
	home._update_actor_pose(id,actor,0.0)
	await _frames(3)
	print("hover=", f._hover_target.get("mode","none"), " ", f._hover_target.get("display_name","none"))
	_key(KEY_F)
	await _frames(25)
	test(f._menu_open and f._active_target.get("instance_id")==id,"F real target")
	_check_frame(f)
	await _header(f,"normal")
	var close := f._card_title.get_parent().get_child(-1) as Button
	var more: Button
	for b in f._action_box.get_children():
		if b.text.begins_with("给予"):
			more=b
	test(more!=null,"drawer entry")
	if more:
		_click(more)
		await _frames(8)
		test(f._items_box.visible and f._items_box.get_child_count()>0,"existing submenu expands")
		_check_frame(f)
		var bottom := f._items_box.get_child(-1) as Button
		test(f._menu_scroll.get_global_rect().encloses(bottom.get_global_rect()),"ordinary submenu fits")
		_click(more)
		await _frames(8)
		test(not f._items_box.visible,"closes submenu")
	_click(close)
	await _frames(6)
	test(not f.is_ui_open() and not p.tactical_input_locked,"close hit and unlock")
	_key(KEY_F)
	await _frames(8)
	test(f._menu_open,"F reopens")
	root.size=Vector2i(1366,768)
	await _frames(10)
	_check_frame(f)
	await _header(f,"small")
	# Presentation fixtures: don't change inventory or game data.
	f.set_process(false)
	f._card_title.text="珊瑚宫心海  ★★★"
	await _frames(7)
	_check_frame(f)
	test(f._card_title.get_line_count()==1,"five characters and three stars")
	await _header(f,"long")
	f._card_title.text="超长名字排版测试角色名称  ★★★"
	f._show_feedback("测试换行与滚动。".repeat(5))
	for i in 8:
		f._action_box.add_child(f._make_menu_button("测试 %d"%i,func():pass))
	await _frames(10)
	_check_frame(f)
	var bar:=f._menu_scroll.get_v_scroll_bar()
	test(bar.visible and bar.max_value>bar.page,"overflow scroll")
	test(f._card_title.get_line_count()>=2 and f._card_title.size.y>=f._card_title.get_line_height()*2,"long header wraps")
	var fixed:=close.get_global_rect()
	f._menu_scroll.scroll_vertical=ceili(bar.max_value)
	await _frames(8)
	test(f._menu_scroll.get_global_rect().grow(1).encloses(f._action_box.get_child(-1).get_global_rect()),"last row accessible")
	test(close.get_global_rect()==fixed,"fixed close")
	_click(close)
	test(not f.is_ui_open(),"close after scrolling")
	completed=true


func _check_frame(f: F) -> void:
	var panel:=f._menu_panel.get_global_rect()
	var glass: Rect2=f._menu_panel.get_child(0).get_global_rect()
	var name:=f._card_title.get_global_rect()
	var close: Rect2=f._card_title.get_parent().get_child(-1).get_global_rect()
	var entry:=current_scene._escape_menu._terminal.entry.get_global_rect() as Rect2
	print("F menu ",root.size," ",panel," scroll ",f._menu_scroll.get_global_rect()," entry ",entry)
	test(root.get_visible_rect().encloses(panel) and glass==panel,"frame fit")
	test(panel.position.y>=entry.end.y+12 and panel.end.x==entry.end.x,"HUD clearance and alignment")
	test(close.position.y-glass.position.y==18 and name.position.x-glass.position.x==20 and name.position.y-glass.position.y>=18 and name.position.y-glass.position.y<=20,"name inset")
	test(name.end.x+9<=close.position.x and close.size.x>=34 and close.size.y>=32,"dedicated close")
	test(glass.end.x-close.end.x>=19,"close inset")
	test(f._card_sub.get_global_rect().position.x==name.position.x and f._desire_bar.get_global_rect().position.x==name.position.x,"rows aligned")
	test(f._menu_scroll.get_global_rect().end.y<=panel.end.y-17 and not f._menu_scroll.get_h_scroll_bar().visible,"bottom and horizontal")
	for button in f._action_box.get_children():
		test(button.get_global_rect().end.x<=panel.end.x-19,"button contained")

func _header(f: F, tag: String) -> void:
	_move(Vector2(1,1))
	await _frames(6)
	await RenderingServer.frame_post_draw
	var panel := f._menu_panel.get_global_rect()
	var glass := (f._menu_panel.get_child(0) as Control).get_global_rect()
	var label := f._card_title.get_global_rect()
	var info := f._card_sub.get_global_rect()
	var close := f._card_title.get_parent().get_child(-1).get_global_rect() as Rect2
	print(tag," panel=",panel," backing=",glass," title=",label," close=",close," subtitle=",info)
	if not pictures: return
	var shot := root.get_texture().get_image()
	var factor := shot.get_width()/root.get_visible_rect().size.x
	var region := Rect2i(roundi(1340*factor),roundi(240*factor),shot.get_width()-roundi(1340*factor),floori((info.end.y+3)*factor)-roundi(240*factor))
	test(shot.get_region(region).save_png("res://.godot/f_frame_"+tag+".png")==OK,"header capture")
