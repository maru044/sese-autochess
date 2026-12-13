extends "res://scripts/tools/test_autochess_tab.gd"
const F := preload("res://scripts/island/island_f_interaction_controller.gd")
const HERO := "甘雨"
const FIRST := "你刚才在窗边看什么？"
const REPLY := "有一只白鹭落在礁石上。我本来在数它能站多久，数到一百二十七，倒是我先打了个盹。"
const SECOND := "那我们出去走走？说不定它还在。"
const ANSWER := "好啊。走西侧花园那条小路吧，从树荫下面绕过去，就不会惊动它了。\n\n不过……要是我又睡着了，记得叫醒我。上次醒来，连潮水都退了。"

# Local-only transport. No sockets, profile writes, or provider traffic.
class Offline extends RefCounted:
	var failure_details := {}
	var count := 0
	func start(_url: String, _key: String, _body: Dictionary) -> String:
		count += 1
		return ""
	func cancel() -> void:
		pass


func _ctrl_enter() -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ENTER
		event.physical_keycode = KEY_ENTER
		event.ctrl_pressed = true
		event.pressed = down
		root.push_input(event,true)


func _layout(panel: F.LLM_PANEL) -> void:
	var bounds := panel._frame.get_global_rect()
	test(root.get_visible_rect().encloses(bounds) and bounds.end.x<=root.get_visible_rect().size.x*0.5,"left of HUD")
	test(not panel._scroll.get_h_scroll_bar().visible and panel._messages.size.x<=panel._scroll.size.x,"no horizontal overflow")
	test(not current_scene._escape_menu._terminal.entry.get_global_rect().intersects(bounds),"right HUD clear")
	for item in panel._frame.find_children("*","Button",true,false):
		test(item.text!="API 配置" and item.name!="API 配置","no API button")
		if item.is_visible_in_tree() and not panel._scroll.is_ancestor_of(item):
			test(bounds.grow(2).encloses(item.get_global_rect()),"button contained: "+item.name)
	test(not panel._draft.get_global_rect().intersects(panel._send.get_global_rect()),"separate input and send")
	print("dialogue ",root.size," ",bounds," history ",panel._scroll.get_global_rect()," input ",panel._draft.get_global_rect())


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
	_add(f._shop,"ganyu")
	await _frames(24)
	var id: int = f._shop.bench[0].instance_id
	var center := Vector3(65.6,4.01,58.2)
	var eye := Vector3(1.85,1.46,3.65)
	var aim := Vector3(-0.56,1.22,1.19)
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
	await _frames(4)
	test(f._menu_open and f._active_target.get("instance_id")==id,"F real target")
	if not f._menu_open:
		for candidate in f.collect_candidates():
			if candidate.instance_id==id:
				f.open_menu_for_target(candidate)
				break
		await _frames(6)
	var clicked := false
	for item in f._action_box.get_children():
		if item is Button and item.text.begins_with("自由对话"):
			_click(item)
			clicked = true
			break
	await _frames(32)
	_move(Vector2(20,20))
	var panel := f.llm_panel
	print("opened ",clicked," ",panel.visible," ",panel._title.text," world paused ",paused," lock ",p.tactical_input_locked," active layer ",panel.layer)
	test(clicked and panel.visible and panel._title.text.contains(HERO),"F action to panel")
	var client := panel.client
	test(not client.configured() and client.history.is_empty(),"no profile; fresh chat")
	test(panel._empty.visible and panel._draft.has_focus(),"empty ready")
	if not panel.visible or client.configured() or not client.history.is_empty():
		return
	_layout(panel)
	test(panel._status.text.contains("标题界面") and panel._status_area.visible,"unconfigured: open")
	_click(panel._send)
	test(panel._status.text.contains("API 设置") and not client.pending,"unconfigured: send")
	_move(Vector2(12,12))
	await _capture("dlg_actual_empty")
	panel._draft.grab_focus()
	_key(KEY_ENTER)
	test(panel._draft.get_line_count()==2 and not client.pending,"plain Enter is newline")
	panel._draft.text = "一会儿去花园吧。"
	_key(KEY_T)
	_key(KEY_TAB)
	test(f._phase.get_phase()==0 and not island._escape_menu._terminal.is_open(),"input lock")
	_key(KEY_ESCAPE)
	await _frames(4)
	test(not panel.visible and not p.tactical_input_locked,"Esc returns control")
	if not panel.visible:
		_key(KEY_F)
		await _frames(4)
		for item in f._action_box.get_children():
			if item is Button and item.text.begins_with("自由对话"):
				_click(item)
				break
		await _frames(6)
	test(panel.visible and not panel._draft.text.is_empty(),"draft preserved")
	var local := Offline.new()
	client._transport = local
	client.profiles.dialogue.url="offline"
	client.profiles.dialogue.model="fixture"
	panel._draft.text=FIRST
	_ctrl_enter()
	test(client.pending and local.count==1 and panel._draft.text.is_empty(),"offline Ctrl+Enter")
	if not client.pending:
		return
	client._receive_delta("<game>"+REPLY+"</game>")
	client._receive_result({},"")
	panel._draft.text=SECOND
	_click(panel._send)
	test(client.pending and local.count==2 and panel._draft.has_focus(),"mouse sends")
	client._receive_delta("<game>好啊，我们去看看吧。</game>")
	client._receive_result({},"")
	_click(panel._retry)
	test(client.pending and local.count==3,"regenerate")
	client._receive_delta("<game>"+ANSWER+"</game>")
	client._receive_result({},"")
	await _frames(8)
	test(panel._next.visible and panel._version.text=="2 / 2","2 versions")
	_click(panel._previous)
	test(client.history.back().active==0,"swipe")
	_click(panel._next)
	test(client.history.back().active==1,"swipe back")
	_move(Vector2(20,20))
	_layout(panel)
	await _capture("dlg_actual")
	_click(panel._undo)
	test(client.history.size()==1 and panel._draft.text==SECOND,"undo restores prompt")
	_ctrl_enter()
	test(panel._send.text=="停止" and panel._undo.disabled and panel._progress.visible,"pending")
	client._receive_delta("<game>好啊。走西侧花园那条小路吧，从树荫下面绕过去，")
	panel._draft.text="那我带上相机。"
	panel._draft.set_caret_column(7)
	_ctrl_enter()
	test(panel._turn_views.back().body.text.contains("花园") and local.count==4,"local delta, no second send")
	await _frames(5)
	_layout(panel)
	await _capture("dlg_actual_live")
	root.size=Vector2i(1366,768)
	await _frames(8)
	_layout(panel)
	await _capture("dlg_actual_small")
	_key(KEY_ESCAPE)
	await _frames(3)
	test(panel.visible and not client.pending and client.status=="已停止","Esc stops, does not close")
	test(panel._draft.text=="那我带上相机。","pending draft")
	_key(KEY_ESCAPE)
	test(not panel.visible and not island._escape_menu.is_open(),"Esc leaves dialogue")
	_key(KEY_F)
	await _frames(4)
	for item in f._action_box.get_children():
		if item is Button and item.text.begins_with("自由对话"):
			_click(item)
			break
	await _frames(12)
	test(panel.visible and client.history.size()==2,"same scope history")
	_click(panel._continue)
	test(client.pending and local.count==5,"continue")
	client._receive_delta("<game>[color=#ffeeaa]风很轻。[/color]</game><report_nya>本地示例。</report_nya>")
	client._receive_result({},"")
	await _frames(10)
	var view: Dictionary = panel._turn_views.back()
	test(view.report_button.visible and not view.report.visible and view.body.text.contains("风很轻"),"optional report")
	if view.report_button.visible:
		_click(view.report_button)
		test(view.report.visible,"expand report")
		_click(view.report_button)
		test(not view.report.visible,"hide report")
	for i in 8:
		panel._draft.text = "坐在这里，可以看到海面上的白帆。".repeat(6)
		_ctrl_enter()
		client._receive_delta("<game>"+ANSWER.repeat(3)+"</game>")
		client._receive_result({},"")
		await _frames(3)
	await _frames(8)
	var bar:=panel._scroll.get_v_scroll_bar()
	test(bar.visible and bar.max_value>bar.page*3,"long chat scroll")
	_layout(panel)
	panel._scroll.scroll_vertical=40
	await _frames(3)
	panel._draft.text=SECOND
	_ctrl_enter()
	client._receive_delta("<game>慢慢说。")
	await _frames(6)
	test(panel._scroll.scroll_vertical==40 and not panel._follow_latest,"manual hold")
	_click(panel._send)
	test(not client.pending and panel.visible,"mouse stop")
	panel._scroll.scroll_vertical=ceili(bar.max_value)
	await _frames(6)
	test(panel._follow_latest,"back to bottom")
	panel._draft.text=FIRST
	_ctrl_enter()
	client._receive_delta("<game>"+REPLY.repeat(10))
	await _frames(10)
	print("scroll ",bar.value,"/",bar.max_value-bar.page)
	test(bar.max_value-bar.page-bar.value<25,"stream follows bottom")
	_key(KEY_ESCAPE)
	client.status="本地示例：连接失败"
	client.diagnostic="offline"
	client.diagnostic_details="synthetic"
	client.omitted_turns=2
	client.incomplete_turns=1
	client.changed.emit()
	await _frames(10)
	_layout(panel)
	test(panel._copy_diagnostic.visible and panel._copy_diagnostic_details.visible and panel._status_area.visible,"diagnostics")
	test(panel._status_area.get_global_rect().end.y<panel._actions.get_global_rect().position.y,"status does not push toolbar")
	await _capture("dlg_actual_notice")
	_click(panel._close)
	test(not panel.visible and not p.tactical_input_locked,"close releases")
	completed=true
