extends SceneTree
## End-to-end: launch the shipped title, never open or overwrite the player's slots.
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const TERM := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const ADVISOR := preload("res://scripts/autochess/autochess_lineup_advisor.gd")
var completed := false
var failed := 0
var total := 0
var pictures := false
var prefix := "autochess_tab_%d_%d_" % [OS.get_process_id(),Time.get_ticks_usec()]


func _initialize() -> void:
	SAVE.slot_prefix = prefix
	_run.call_deferred()


func test(value: bool, note: String) -> void:
	total += 1
	if not value:
		failed += 1
		push_error("TAB: "+note)


func _move(pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	root.push_input(motion,true)


func _click(item: Control) -> void:
	var pos := item.get_global_rect().get_center()
	_move(pos)
	for pressed in [true,false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		root.push_input(e,true)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	root.push_input(e,true)
	e.pressed = false
	root.push_input(e,true)


func _frames(count := 4) -> void:
	for i in count:
		await process_frame


func _capture(label: String) -> void:
	if not pictures:
		return
	await _frames(6)
	await RenderingServer.frame_post_draw
	var snap := root.get_texture().get_image()
	test(snap.save_png("res://.godot/tab_%s.png" % label) == OK,"save "+label)
	print("Captured ",label," ",snap.get_size())


func _add(shop: SHOP, id: String) -> void:
	if not shop.offers[0].is_empty():
		shop.pool_counts[shop.offers[0].char_id] += 1
	shop.offers[0] = {"char_id": id,"cost":shop.get_unit_config(id).cost}
	shop.pool_counts[id] -= 1
	test(shop.buy_offer(0).ok,"fixture "+id)


func _both_full() -> void:
	var shop := SHOP.new()
	shop.start_new_run(4242)
	shop.gold = 100
	for id in ["ellen","ningguang","nicole"]:
		_add(shop,id)
		shop.deploy_from_bench(0,shop.board.size(),4)
	for id in ["qingque","nilou","yukong","noelle","rosaria","fischl","barbara","mona"]:
		_add(shop,id)
	var preview := ADVISOR.new().recommend(shop,shop.get_board_synergies())
	test(preview.size() > 0 and shop.bench.size()==8,"full bench with plan")
	if not preview:
		return
	var before := shop.lineup_snapshot()
	var plan: Dictionary = preview[0]
	shop.battle_roster_locked = true
	test(not shop.apply_lineup(plan).ok and before==shop.lineup_snapshot(),"battle lock")
	shop.battle_roster_locked = false
	var broken := plan.duplicate(true)
	broken.ids[0] = broken.ids[1]
	test(not shop.apply_lineup(broken).ok and shop.lineup_snapshot()==before,"duplicate ID")
	shop.move_board_unit(0,4,0,3)
	var moved := shop.lineup_snapshot()
	test(not shop.apply_lineup(plan).ok and shop.lineup_snapshot()==moved,"stale position")
	test(not shop.deploy_from_bench(0,8,2).ok,"full to empty field")
	var outgoing: int = shop.board[0].instance_id
	var incoming: int = shop.bench[0].instance_id
	test(shop.deploy_from_bench(0,0,3).ok and shop.bench[0].instance_id == outgoing and shop.board[0].instance_id == incoming,"both full swap")
	var fresh := ADVISOR.new().recommend(shop,shop.get_board_synergies())
	if fresh:
		test(shop.apply_lineup(fresh[0]).ok and shop.bench.size()==8 and shop.board.size()==3,"both full apply")


func _run() -> void:
	_both_full()
	pictures = "--tab-images" in OS.get_cmdline_user_args()
	if pictures or DisplayServer.get_name() == "headless":
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1920,1080)
	await _frames()
	test(change_scene_to_file("res://scenes/main_menu.tscn")==OK,"title")
	await scene_changed
	await _frames()
	_click(current_scene.navigation[1])
	await _frames()
	test(current_scene.active == 1,"new game drawer")
	current_scene._choose_level("standard")
	current_scene._launch("new_game")
	await scene_changed
	await _frames()
	await _exercise()
	test(completed,"reached end of interaction test")
	unload_current_scene()
	await _frames(12)
	for slot in SAVE.SLOTS:
		if SAVE.slot_prefix == prefix and FileAccess.file_exists(SAVE.slot_path(slot)):
			SAVE.delete_slot(slot)
	print("TAB ",total-failed,"/",total," orphans=",Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	quit(0 if failed==0 else 1)


func _exercise() -> void:
	var island := current_scene
	var term: TERM = island.get_node("AutochessTacticalTerminal")
	var shop := term._shop
	var phase := term._day_phase
	var sc := island.get_node("Landscape/Structures/SummoningShop/ShopController")
	test(term.entry.visible and not term.is_open() and term._board_buttons.size()==100 and term._bench_buttons.size()==8,"entry")
	test(term.find_child("OpponentDifficulty",true,false)==null,"no difficulty")
	var player: Node3D = island.player
	player.set_physics_process(false)
	var station: Vector3 = sc._terminal.global_position
	player.global_position = station+Vector3(-0.65,0,0)
	if pictures:
		island._h_preview_camera(Vector3(70.7,6.85,70.5),Vector3(77.2,4.65,67.6),55.0)
	for id in ["ellen","yukong","ningguang","nilou"]:
		_add(shop,id)
	await _frames(12)
	_click(term.entry)
	_move(Vector2(20,20))
	await _frames()
	test(term.is_open() and shop.gold == 5,"entry click opens")
	test(not term._shell.get_global_rect().intersects(sc.get_top_right_hud().get_global_rect()),"avoid status")
	test(term.entry.get_global_rect().position.y >= sc.get_top_right_hud().get_global_rect().end.y+10,"entry below HUD")
	test(term.find_child("ApplyLineup",true,false)==null,"empty recommendation")
	await _capture("shop")
	_click(term.find_child("CloseTactics",true,false))
	test(not term.is_open(),"close")
	_key(KEY_TAB)
	test(term.is_open(),"keyboard")
	_key(KEY_ESCAPE)
	test(not term.is_open(),"escape")
	for id in ["nicole","qingque"]:
		_add(shop,id)
	shop.level = 4
	shop.gold = 12
	shop.exp = 4
	shop.state_changed.emit()
	_click(term.entry)
	for pair in [["nilou",6,4],["ningguang",4,1],["nicole",6,2],["ellen",3,4]]:
		var index := shop.bench.find_custom(func(row):return row.char_id==pair[0])
		if index < 0:
			test(false,"missing fixture")
			return
		_click(term._bench_buttons[index])
		_click(term._board_buttons[Vector2i(pair[1],pair[2])])
	test(shop.board.size()==4 and shop.bench.size()==2,"mouse deployment")
	var home := term._residents
	var waiting := int(shop.bench[1].instance_id)
	home.set_h_performance_borrowed(waiting,true)
	await _frames()
	var available: Button = term.find_child("ApplyLineup",true,false)
	test(available != null and not available.disabled,"activity does not block one-click formation")
	_click(term._bench_buttons[1])
	_click(term._board_buttons[Vector2i(3,4)])
	test(shop.get_board_unit(3,4).instance_id == waiting,"borrowed resident can replace a field unit")
	_click(term._board_buttons[Vector2i(3,4)])
	_click(term._bench_buttons[1])
	test(shop.bench[1].instance_id == waiting and home.is_h_performance_borrowed(waiting),"reverse swap preserves ongoing morning activity")
	home.set_h_performance_borrowed(waiting,false)
	for i in 3:
		_key(KEY_T)
	test(phase.get_clock_text()=="13:00","T to prep")
	_key(KEY_TAB)
	player.global_position = Vector3(63.85,4.01,57.57)
	if pictures:
		island._h_preview_camera(Vector3(62.0,7.05,59.4),Vector3(65.23,4.57,57.86),56.0)
	_move(Vector2(20,20))
	await _frames(32)
	await _capture("entry")
	_click(term.entry)
	var cell: Button = term._board_buttons[Vector2i(3,4)]
	_click(cell)
	_move(Vector2(20,20))
	await _frames()
	test(not term._bench_buttons[2].disabled and term._bench_buttons[3].disabled,"only first empty slot")
	test(term._sell.text.contains("+1G"),"gold preview")
	await _capture("selected")
	for dims in [Vector2i(1920,1080),Vector2i(1366,768)]:
		if pictures:
			root.size = dims
		await _frames()
		var fixed := cell.get_global_rect()
		_move(fixed.position+Vector2(2,3))
		var stable := true
		for j in 120:
			await process_frame
			stable = stable and cell.get_global_rect()==fixed and term._tooltip.visible
		test(stable,"stable 120 frames "+str(dims))
		test(not term._shell.get_global_rect().intersects(term.entry.get_global_rect()),"HUD layout "+str(dims))
		if dims.x == 1366:
			await _capture("hover")
			_move(Vector2(15,16))
			await _capture("small")
	if pictures:
		root.size = Vector2i(1920,1080)
	await _frames()
	_click(term._sell)
	test(shop.gold == 12 and term._sell.text.contains("确认"),"sale confirm")
	_click(term._board_buttons[Vector2i(0,0)])
	test(shop.gold == 12 and not term._pending_sale,"cancel sale")
	_click(cell)
	_click(term._bench_buttons[2])
	test(shop.board.size()==3 and shop.bench.size()==3 and shop.bench[2].char_id=="ellen","direct recall")
	_click(term._bench_buttons[2])
	_click(cell)
	_click(cell)
	_click(term._bench_buttons[0])
	test(shop.get_board_unit(3,4).char_id=="yukong" and shop.bench[0].char_id=="ellen","reverse swap")
	_click(cell)
	_click(term._bench_buttons[0])
	await _frames()
	var btn := term.find_child("ApplyLineup",true,false)
	test(is_instance_valid(btn),"has recommendation")
	if not is_instance_valid(btn):
		return
	test(btn.get_global_rect().end.y<=term._lineup_scroll.get_global_rect().end.y,"one-change plan visible without scrolling")
	var before := [shop.gold,shop.exp,shop.pool_counts.duplicate(),shop.offers.duplicate(true)]
	var events := [0,0,0]
	shop.state_changed.connect(func():events[0]+=1)
	shop.board_changed.connect(func():events[1]+=1)
	shop.transaction_finished.connect(func(_op,_result):events[2]+=1)
	_click(btn)
	_move(Vector2(20,20))
	await _frames()
	test(events==[1,1,1],"exact one transaction "+str(events))
	test(before==[shop.gold,shop.exp,shop.pool_counts,shop.offers] and shop.board.size()==4 and shop.bench.size()==2,"no trades")
	test(shop.get_board_synergies().classes.has("caster") and shop.get_board_unit(6,4).char_id=="nilou" and shop.bench[1].char_id=="ellen","3 casters and incumbents")
	var saved := SAVE.read_slot("auto")
	test(saved.has("player") and saved.player.board==shop.board and saved.player.bench==shop.bench,"saved lineup")
	await _capture("applied")
	_key(KEY_T)
	await _frames(4)
	test(not term.is_open() and shop.battle_roster_locked,"battle lock and auto close")
	_click(term.entry)
	test(term.is_open() and term._buy_exp.disabled and term._sell.disabled,"read only")
	var prior := shop.lineup_snapshot()
	_click(term._bench_buttons[0])
	_click(cell)
	test(prior == shop.lineup_snapshot(),"locked roster")
	_key(KEY_TAB)
	_key(KEY_V)
	await _frames()
	var dock: Control = island._battle_director._stats_panel._dock
	test(dock.get_global_rect().position.y >= term.entry.get_global_rect().end.y+10,"V below entry")
	completed = true
