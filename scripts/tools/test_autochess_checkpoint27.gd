extends SceneTree

const TIPS := preload("res://scripts/island/island_tutorial_tips_controller.gd")
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const PHASE := TIPS.DAY.Phase
var total := 0
var failed := 0


func _initialize() -> void:
	SAVE.slot_prefix = "autochess_tutorial_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	total += 1
	if not ok:
		failed += 1
		push_error("CP27 " + label)


func _persistence() -> void:
	var shop := SAVE.SHOP.new()
	var ai := SAVE.AI.new()
	var phase := SAVE.DAY.new()
	shop.start_new_run(94)
	ai.start_new_run(94)
	check(shop.mark_tutorial_seen("welcome_roam") and not shop.mark_tutorial_seen("welcome_roam"), "once")
	check(not shop.mark_tutorial_seen(" "), "empty key")
	var saved := SAVE.capture(shop, phase, ai)
	check(SAVE.save_slot("slot_1",shop,phase,ai), "save")
	shop.start_new_run(95)
	check(shop.tutorial_flags.is_empty() and saved.tutorial_flags.welcome_roam, "fresh run and independent snapshot")
	shop.mark_tutorial_seen("signal_magazine")
	check(SAVE.save_slot("slot_2",shop,phase,ai), "second slot")
	for id in ["slot_1","slot_2"]:
		check(SAVE.restore_startup(SAVE.read_slot(id),shop,phase)!=null, "restore "+id)
		check(shop.has_tutorial_seen("welcome_roam")==(id=="slot_1") and shop.has_tutorial_seen("signal_magazine")==(id=="slot_2"),"independent "+id)
	saved.tutorial_flags = {"good":true,"other":false,"wrong":1,42:true,"":true}
	check(SAVE.restore_startup(saved,shop,phase)!=null and shop.tutorial_flags=={"good":true,"other":false},"sanitize")
	saved.tutorial_flags = "bad"
	check(SAVE.restore_startup(saved,shop,phase)!=null and shop.tutorial_flags.is_empty(),"bad field")
	shop.mark_tutorial_seen("board_deploy")
	saved.erase("tutorial_flags")
	check(SAVE.restore_startup(saved,shop,phase)!=null and shop.tutorial_flags.is_empty(),"legacy")


func _key(tips: TIPS, code: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.physical_keycode = code
	tips._input(event)


func _live(t: TIPS) -> void:
	t.set_process(false)
	t.set_physics_process(false)
	var shop := t._shop
	var phase := t._phase
	var p := t._player
	p.set_physics_process(false)
	var home = t._residents
	home.headless_logic_only = true
	shop.start_new_run(112)
	check(t.layer==6 and not t.visible,"hidden at start")
	for item in t._card.get_children():
		check(item.mouse_filter==Control.MOUSE_FILTER_IGNORE,"mouse passthrough")
	t._count_motion(0.9)
	check(t._queue.is_empty(),"no early welcome")
	t._count_motion(0.11)
	t._process(0.3)
	check(t.visible and t._current_id=="welcome_roam","welcome")
	check(t._body.get_parsed_text()==TIPS.TIPS.welcome_roam[1],"highlighted keys preserve text")
	_key(t,KEY_ESCAPE)
	check(t._remaining<=0.35,"Esc")
	var anchor: Vector3 = t._interaction.autonomous_anchor_point("l1_lounge_sofa")
	check(anchor.is_finite(),"real anchor")
	p.global_position = anchor
	t._scan()
	check(not shop.has_tutorial_seen("h_spot_assign") and not shop.has_tutorial_seen("npc_interact_f"),"no recruit")
	shop.start_new_run(113)
	check(t._current_id.is_empty() and t._queue.is_empty() and shop.tutorial_flags.is_empty(),"reset panel")
	shop.gold = 99
	check(shop.buy_offer(0).ok and t._queue==["board_deploy"],"purchase")
	check(shop.deploy_from_bench(0,2,2).ok and t._queue==["board_deploy","day_phase_advance"],"day one")
	t._process(0.3)
	check(t._current_id=="board_deploy" and t.visible,"FIFO")
	var before := t._remaining
	paused = true
	t._process(4)
	check(not t.visible and t._remaining==before,"pause freezes tip")
	paused = false
	t._process(0.3)
	check(t.visible and t._remaining<before,"resume")
	_key(t,KEY_F)
	check(t._remaining>8,"unrelated key")
	_key(t,KEY_TAB)
	check(t._remaining<=0.35,"early Tab")
	var terminal = current_scene.get_node("AutochessTacticalTerminal")
	terminal.set_open(true)
	t._process(1)
	check(not t.visible and t._current_id=="board_deploy","Tab modal")
	terminal.set_open(false)
	t._process(0.4)
	t._process(0.1)
	check(t._current_id=="day_phase_advance","second tip")
	t._scan()
	check(shop.has_tutorial_seen("h_spot_assign"),"recruited at H spot")
	var id: int = shop.board[0].instance_id
	p.global_position = home.get_resident_position(id)
	t._scan()
	t._scan()
	check(t._queue.count("npc_interact_f")==1 and t._queue.count("h_spot_assign")==1,"near NPC once")
	p.global_position = t._keeper.global_position + Vector3.RIGHT * 4.5
	t._scan()
	check(shop.has_tutorial_seen("token_shop"),"keeper radius")
	phase.set_phase(PHASE.ENEMY_ARRIVAL)
	check(t._remaining<=0.35 and t._queue.count("signal_magazine")==1,"11:00 and phase dismissal")
	phase.set_phase(PHASE.NOON_ACTIVITY)
	phase.set_phase(PHASE.BATTLE_PREP)
	check(shop.has_tutorial_seen("assistant_m"),"13:00")
	phase.set_phase(PHASE.BATTLE)
	t._process(0.5)
	check(t.visible and t._current_id=="battle_controls","14:00 has priority")
	_key(t,KEY_SPACE)
	check(t._remaining<=0.35,"Space")
	t._process(1)
	t._process(1)
	check(not t.visible,"no roam cards in battle")
	phase.set_phase(PHASE.POST_BATTLE_REST)
	var spa = t._spa
	if spa==null:
		# Headless island startup omits the rendered B1 water mesh.
		spa = preload("res://scripts/island/island_postbattle_spa_recovery.gd").new()
		spa.headless_logic_only = true
		current_scene.add_child(spa)
		spa.bind(shop,phase,home,t._daily._slots,p)
		t._spa = spa
	spa.reset()
	spa.headless_logic_only = true
	var point := Vector3(66.2,3.455,61)
	spa._begin({"fallen_allies":[],"surviving_allies":[],"surviving_enemies":[],
		"fallen_enemies":[{"enemy_id":-1,"char_id":"noelle","position":point,"vrm_path":shop.get_unit_config("noelle").vrm_path}]})
	t._scan()
	check(not shop.has_tutorial_seen("post_battle_drag"),"distant body")
	p.global_position = point
	t._scan()
	check(shop.has_tutorial_seen("post_battle_drag"),"near body")
	shop.start_new_run(115)
	phase.reset_to_morning(1)
	shop.token_store.award_battle_victory(1)
	check(t._queue==["token_shop"],"victory")
	shop.record_battle_outcome(1,false,0,0)
	check(t._queue==["token_shop","assistant_m"],"loss fallback")
	t._process(0.1)
	t._process(9)
	check(t._current_id.is_empty() and not t.visible,"timeout")
	shop.start_new_run(116)
	var daily = t._daily
	var row: Dictionary = daily._slots.slots.lounge_sofa_01
	p.global_position = row.approach_pos
	var view := Camera3D.new()
	current_scene.add_child(view)
	view.global_position = p.global_position + Vector3.UP * 1.4
	view.look_at(row.seat_pos + Vector3.UP*0.24)
	view.make_current()
	t._scan()
	check(shop.has_tutorial_seen("daily_furniture_q"),"available sofa")
	t._process(0.2)
	daily.press_daily()
	t._process(0.01)
	check(daily.has_activity() and t._remaining<=0.35,"real Q action")
	daily.interrupt()
	view.free()
	shop.start_new_run(117)
	shop.buy_offer(0)
	shop.tutorial_flags.clear()
	t._queue.clear()
	p.global_position = t._board.cell_to_world(Vector2i(1,1))
	t._scan()
	check(shop.has_tutorial_seen("board_deploy"),"board fallback")
	t._process(0.3)
	_key(t,KEY_Q)
	check(t._remaining<=0.35,"board Q")
	shop.start_new_run(118)
	phase.set_phase(PHASE.ENEMY_ARRIVAL)
	t._process(0.3)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_MIDDLE
	mouse.pressed = true
	t._input(mouse)
	check(t._current_id=="signal_magazine" and t._remaining<=0.35,"middle click")
	for pair in [["npc_interact_f",KEY_F],["h_spot_assign",KEY_H],["assistant_m",KEY_M],["battle_controls",KEY_V],["day_phase_advance",KEY_T]]:
		t._process(0.4)
		t._enqueue(pair[0])
		t._process(0.25)
		_key(t,pair[1])
		check(t._current_id==pair[0] and t._remaining<=0.35,"early "+pair[0])
	shop.start_new_run(119)
	t._enqueue("npc_interact_f")
	t._process(0.2)
	current_scene.get_node("IslandTactileInteraction").sound_contact.emit(p,"1")
	check(t._remaining<=0.35,"contact")


func _run() -> void:
	_persistence()
	check(TIPS.TIPS.size()==11,"eleven tips")
	for id in TIPS.TIPS:
		var copy: String = TIPS.TIPS[id][1]
		check(not TIPS.TIPS[id][0].is_empty() and not copy.is_empty() and not ".".repeat(3) in copy and not String.chr(8230) in copy,id)
	var words: String = TIPS.TIPS.npc_interact_f[1]
	check("胸部" in words and "胯下" in words and "长按鼠标左键" in words,"wording")
	change_scene_to_file("res://scenes/clover_island.tscn")
	await scene_changed
	await physics_frame
	var t: TIPS = current_scene.get_node("IslandTutorialTips")
	_live(t)
	check(t._current_id=="npc_interact_f","reached last interaction")
	unload_current_scene()
	for i in 12:
		await process_frame
	for slot in SAVE.SLOTS:
		if FileAccess.file_exists(SAVE.slot_path(slot)):
			SAVE.delete_slot(slot)
	var orphans := Node.get_orphan_node_ids().size()
	check(orphans==0,"cleanup")
	print("Checkpoint 27: %d/%d failed=%d orphans=%d" % [total-failed,total,failed,orphans])
	quit(0 if failed==0 else 1)
