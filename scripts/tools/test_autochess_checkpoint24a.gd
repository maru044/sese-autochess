extends SceneTree

const F := preload("res://scripts/island/island_f_interaction_controller.gd")
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const ESC := preload("res://scripts/island/island_escape_menu.gd")
const STORE := ESC.KEEPER.STORE
const PHASE := F.DAY_PHASE.Phase
const D := F.DESIRE
var total := 0
var passed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	total += 1
	if ok:
		passed += 1
	else:
		push_error("24A " + label)
	return ok


func _inventory() -> void:
	var shop := F.SHOP.new()
	shop.start_new_run(140)
	var phase := F.DAY_PHASE.new()
	var ai := SAVE.AI.new()
	ai.start_new_run(140)
	var store := shop.token_store
	var blank := store.capture_snapshot()
	var old_prefix := SAVE.slot_prefix
	SAVE.slot_prefix = "autochess_cp24a_%d_" % Time.get_ticks_usec()
	check(SAVE.save_slot("slot_1", shop, phase, ai), "save empty")
	check(not store.consume_gift("ganyu", 1), "empty inventory")
	store.set_aroma_enabled(true)
	check(not store.aroma_enabled and not store.buy("gift_box") and store.tokens == 0, "no credit")
	check(store.award_battle_victory(1) and not store.award_battle_victory(1) and store.tokens == 1, "once per day")
	check(not store.buy("bitch_duty_collar") and store.tokens == 1, "insufficient balance unchanged")
	for day in range(2, 19):
		store.award_battle_victory(day)
	check(store.can_buy("centaur_amber") and not store.buy("unknown") and store.tokens == 18, "mount available and unknown rejected")
	for item in ["bitch_duty_collar","remote_egg","aphrodisiac_aroma"]:
		var price: int = STORE.ITEMS[item][1]
		var before := store.tokens
		check(store.buy(item) and not store.buy(item) and store.tokens == before - price, "unique " + item)
	store.set_aroma_enabled(true)
	for i in 5:
		check(store.buy("gift_box") and store.consume_gift("ganyu",1) and store.get_honban_bonus("ganyu") == mini(60,15*(i+1)), "affinity")
	store.buy("gift_box")
	var snapshot := store.capture_snapshot()
	check(store.tokens == 4 and store.gift_count == 1 and store.aroma_enabled, "inventory")
	check(SAVE.save_slot("slot_2",shop,phase,ai), "save full")
	shop.start_new_run(141)
	check(store.capture_snapshot() == blank, "new run")
	var full := SAVE.read_slot("slot_2")
	check(SAVE.restore_startup(full,shop,phase) != null and store.capture_snapshot() == snapshot, "round trip")
	check(not store.award_battle_victory(1), "reloaded day")
	store.consume_gift("ganyu",1)
	check(full.token_store.gift_count == 1, "detached snapshot")
	check(SAVE.restore_startup(SAVE.read_slot("slot_1"),shop,phase) != null and store.capture_snapshot() == blank, "independent saves")
	store.restore_snapshot(snapshot)
	full.erase("token_store")
	check(SAVE.restore_startup(full,shop,phase) != null and store.capture_snapshot() == blank, "legacy save")
	for slot in ["slot_1","slot_2"]:
		SAVE.delete_slot(slot)
	SAVE.slot_prefix = old_prefix


func _growth() -> void:
	var normal := D.new(91)
	var scented := D.new(91)
	var a := normal.register_actor("1","enemy")
	var b := scented.register_actor("1","enemy")
	scented.aroma_active = true
	check(is_equal_approx(b.check_cooldown,a.check_cooldown * 0.6), "accelerate current timer")
	for sim in [normal,scented]:
		sim.step(1.0,{"1":Vector3.ZERO},{},{})
	check(a.desire > 0 and is_equal_approx(b.desire,a.desire * 1.8), "natural growth")
	check(is_equal_approx(scented._check_delay(),normal._check_delay()*0.6), "future checks")
	b.desire = 99.0
	check(scented.remote_pulse("1") and b.desire == 100 and b.state == D.State.ENDURE_PAUSE,"combined clamp")
	for state in [D.State.SAGE,D.State.PAIRED_H,D.State.SOLO_MASTURBATE,D.State.PAIR_WALK_TO_ANCHOR]:
		b.state = state
		check(not scented.remote_pulse("1") and b.state == state, "immune state")


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event,true)
	event.pressed = false
	root.push_input(event,true)


func _counter(f: F, menu: ESC) -> void:
	var keeper := menu.token_shop_keeper
	var player := f._player
	var pos := player.global_position
	var cam := Camera3D.new()
	current_scene.add_child(cam)
	cam.make_current()
	player.global_position = ESC.KEEPER.SHOP.world_point(0.7,7.0)
	cam.global_position = player.global_position + Vector3.UP * 1.5
	cam.look_at(keeper.global_position + Vector3.UP * 1.4)
	var mode := Input.mouse_mode
	_key(KEY_E)
	if check(keeper.is_open() and keeper._buttons.size()==5 and player.tactical_input_locked, "counter open"):
		for key in [KEY_F,KEY_H,KEY_TAB,KEY_M,KEY_T,KEY_Q]:
			_key(key)
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_MIDDLE
		mouse.pressed = true
		root.push_input(mouse,true)
		mouse.pressed = false
		root.push_input(mouse,true)
		f.open_assistant()
		check(keeper.is_open() and not f.is_ui_open() and not menu._terminal.is_open() and not menu.signal_magazine.is_open() and not f._h_interaction.assignment_active and f._phase.get_phase()==PHASE.MORNING_SHOP, "exclusive input")
		var store := keeper.store
		store.tokens = 15
		store.changed.emit()
		check(not keeper._buttons.centaur_amber.disabled and keeper._buttons.centaur_amber.text == "购买", "mount on sale")
		keeper._buttons.aphrodisiac_aroma.pressed.emit()
		check(store.tokens==12 and not store.aroma_enabled, "unlock aroma")
		for enabled in [true,false,true]:
			keeper._buttons.aphrodisiac_aroma.pressed.emit()
			check(store.tokens==12 and f._autonomous.desire.aroma_active==enabled, "switch aroma")
		_key(KEY_ESCAPE)
		check(not menu.is_open() and not keeper.is_open() and not player.tactical_input_locked and Input.mouse_mode==mode, "escape releases")
		_key(KEY_ESCAPE)
		check(menu.is_open() and menu._aroma.visible,"aroma shortcut")
		menu._aroma.pressed.emit()
		check(not store.aroma_enabled and not f._autonomous.desire.aroma_active, "pause switch off")
		menu._aroma.pressed.emit()
		check(store.aroma_enabled and f._autonomous.desire.aroma_active, "pause switch on")
		_key(KEY_ESCAPE)
		_key(KEY_E)
		check(keeper.is_open(),"reopen")
		player.global_position = pos
		keeper._process(0.01)
		check(not keeper.is_open() and not player.tactical_input_locked,"walk away")
	player.global_position = pos
	cam.free()
	player.camera.make_current()


func _target(f: F, id: int) -> Dictionary:
	var deadline := Time.get_ticks_msec()+15000
	while Time.get_ticks_msec()<deadline:
		for row in f.collect_candidates():
			if row.instance_id==id:
				f._player.global_position = row.position + Vector3(0,0,0.65)
				f.open_menu_for_target(row)
				if f.is_menu_open():
					return row
		await process_frame
	return {}


func _items(f: F, id: int, guest: bool) -> void:
	var row := await _target(f,id)
	if not check(not row.is_empty(), "open resident " + str(id)):
		return
	var store := f.logic.token_store
	var key: String = row.char_id
	if not guest:
		f._items_expanded = true
		f._rebuild_items_drawer(id)
		check(f._items_box.get_child_count()==2, "locked drawer")
		f._use_item("collar",id)
		check(not f.logic.is_bitch_duty(id), "locked direct call")
		var args := {"actor":str(id),"enabled":true}
		var error: Dictionary = f.assistant_tools._duty(args,{})
		check(error.get("error")=="尚未在令牌商店解锁当番项圈", "assistant locked")
		for item in ["bitch_duty_collar","remote_egg"]:
			check(store.buy(item), "unlock " + item)
		f._rebuild_items_drawer(id)
		check(f._items_box.get_child_count()==4, "expanded drawer")
		f._use_item("collar",id)
		check(f.logic.is_bitch_duty(id), "duty active")
		f._use_item("collar",id)
		f._use_item("remote_egg",id)
		check(f.logic.remote_eggs.has(id),"enable remote")
		f._use_item("remote_egg",id)
		check(f.logic.remote_eggs.is_empty(),"disable remote")
		f._use_item("remote_egg",id)
	var before: int = f.logic.compute_honban_wil(row,1,0).target_wil
	var bonus := store.get_honban_bonus(key)
	f._use_item("gift_box",id)
	check(store.get_honban_bonus(key)==bonus,"empty gift")
	check(store.buy("gift_box"), "buy gift")
	f._use_item("gift_box",id)
	check(store.gift_count==0 and store.get_honban_bonus(key)==bonus+15 and store.recent_gift_chars[key]==1, "gift by character")
	check(f.logic.compute_honban_wil(row,1,0).target_wil==mini(95,before+15),"honban")
	check(not f.build_llm_context(row).gift_memory.is_empty() and f._pending_speech.happy, "memory and joy")
	f.close_menu()
	var view := Camera3D.new()
	current_scene.add_child(view)
	view.make_current()
	view.global_position = row.position + Vector3(0,1.5,2.6)
	view.look_at(row.position + Vector3.UP * 1.4)
	f._flush_speech()
	check(f._speech._reactions.has(str(id)) and f._speech._reactions[str(id)].channel=="happy", "smile")
	check(f._speech.director.active_bubbles.any(func(b): return b.text.contains("谢谢主人")), "thanks")
	view.free()
	f._player.camera.make_current()
	if guest:
		return
	var sim := f._autonomous.desire
	var actor := sim.register_actor(str(id),"ally")
	actor.desire = 0
	var delay: float = f.logic.remote_eggs[id].remaining
	check(delay>=8 and delay<=12, "interval")
	f._step_remote_eggs(delay-0.1)
	check(actor.desire==0, "wait")
	f._step_remote_eggs(0.11)
	check(actor.desire>=6 and actor.desire<=10 and actor.state==D.State.ENDURE_PAUSE,"pulse")
	f._autonomous.step_logic(0.1)
	check(f._residents.owns_resident_control(id,F.RESIDENTS.CONTROL_AUTONOMOUS) and actor.remote_reaction, "live hold")
	f._autonomous.interrupt_actor(id)
	check(not actor.remote_reaction and f._residents.resident_control_owner(id)==&"", "release")
	actor.desire = 0
	f._residents.set_h_performance_borrowed(id,true)
	f._step_remote_eggs(13)
	check(actor.desire==0 and f._residents.is_h_performance_borrowed(id),"no performance interruption")
	f._residents.set_h_performance_borrowed(id,false)
	f._residents.set_spa_recovery_borrowed(id,true)
	f._step_remote_eggs(13)
	check(actor.desire==0 and f._residents.is_spa_recovery_borrowed(id),"no carry interruption")
	f._residents.set_spa_recovery_borrowed(id,false)


func _live() -> void:
	var f: F = current_scene.get_node("IslandFInteraction")
	var menu: ESC = current_scene._escape_menu
	var shop := f._shop
	var store := shop.token_store
	var gold := shop.gold
	_counter(f,menu)
	check(shop.gold==gold and f.logic.token_store==store, "independent economy")
	check(shop.buy_offer(0).ok, "buy ally")
	var id: int = shop.bench[0].instance_id
	await _items(f,id,false)
	var prompt := "赠礼记忆：{{gift_memory}}"
	var client := f.llm_panel.client
	client.open(F.LLM_CLIENT.DIALOGUE, "ganyu", {"gift_memory":""})
	check(client._expand_dialogue_prompt(prompt).strip_edges().is_empty(), "omit blank gift")
	client.open(F.LLM_CLIENT.DIALOGUE, "ganyu", {"gift_memory":"今天收到了礼盒。"})
	check(client._expand_dialogue_prompt(prompt).contains("今天收到了礼盒。"), "expand gift")
	var sim := f._autonomous.desire
	check(sim.remote_pulse(str(id)), "active reaction before phase change")
	f._phase.set_phase(PHASE.ENEMY_ARRIVAL)
	check(not sim.actors[str(id)].remote_reaction, "phase releases active reaction")
	check(f.logic.remote_eggs.is_empty(),"phase clears remote")
	f._phase.set_phase(PHASE.NOON_ACTIVITY)
	var guest: Dictionary = f._residents.get_enemy_visitors()[0]
	await _items(f,guest.instance_id,true)
	f._phase.set_phase(PHASE.BATTLE_PREP)
	var keeper := menu.token_shop_keeper
	var cam := Camera3D.new()
	current_scene.add_child(cam)
	cam.make_current()
	f._player.global_position = ESC.KEEPER.SHOP.world_point(0.7,7.0)
	cam.global_position = f._player.global_position + Vector3.UP * 1.5
	cam.look_at(keeper.global_position + Vector3.UP * 1.4)
	check(keeper.press_interact(),"counter before battle")
	f.logic.remote_eggs[id] = {"char_id":"ganyu","remaining":1.0}
	store.buy("gift_box")
	var balance := store.tokens
	f._phase.set_phase(PHASE.BATTLE)
	check(not keeper.is_open() and not f._player.tactical_input_locked and f.logic.remote_eggs.is_empty(),"battle close")
	check(not f._can_give_gift({"mode":"villa_resident","instance_id":id}) and not keeper.press_interact(),"battle locked")
	var stock := store.gift_count
	f._use_item("gift_box",id)
	check(stock>0 and stock==store.gift_count, "direct gift blocked in battle")
	shop.record_battle_outcome(1,true,0,0)
	shop.record_battle_outcome(1,true,0,0)
	check(store.tokens==balance+1 and store.awarded_days==[1],"win once")
	f._phase.set_phase(PHASE.POST_BATTLE_REST)
	shop.start_new_run(144)
	check(store.capture_snapshot()==STORE.new().capture_snapshot() and not f._autonomous.desire.aroma_active,"live reset")
	f._phase.set_phase(PHASE.BATTLE)
	shop.record_battle_outcome(1,false,0,0)
	check(store.tokens==0 and store.awarded_days.is_empty(),"loss")


func _run() -> void:
	_inventory()
	_growth()
	change_scene_to_file("res://scenes/clover_island.tscn")
	await scene_changed
	await physics_frame
	await _live()
	unload_current_scene()
	for i in 12:
		await process_frame
	var count := Node.get_orphan_node_ids().size()
	check(count==0,"cleanup")
	print("Checkpoint 24A: %d/%d %s orphans=%d" % [passed,total,"PASS" if passed==total else "FAIL",count])
	quit(0 if passed==total else 1)
