extends SceneTree

const F := preload("res://scripts/island/island_f_interaction_controller.gd")
const CLIENT := F.LLM_CLIENT
const TRANSPORT := CLIENT.Transport
const REGISTRY := CLIENT.ToolRegistry
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const SOFA := "l1_lounge_sofa"
const PAIR := "mmd_beee0d2eb57b_all"
var total := 0
var passed := 0
var received: Array = []
var visible_text := ""


class LocalStream extends TRANSPORT:
	var requests := []
	func start(_url: String, _key: String, body: Dictionary, allow_tools := false) -> String:
		cancel()
		_allow_tools = allow_tools
		_stream = true
		requests.append(body.duplicate(true))
		return ""


func _initialize() -> void:
	_run.call_deferred()


func check(valid: bool, title: String) -> bool:
	total += 1
	if valid:
		passed += 1
	else:
		push_error("CP23 " + title)
	return valid


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event,true)
	event.pressed = false
	root.push_input(event,true)


func _frame(delta: Dictionary, end := "") -> String:
	return "data: " + JSON.stringify({"choices":[{"index":0,"delta":delta,"finish_reason":end}]}) + "\r\n\r\n"


func _part(i: int, tag: String, method: String, args: String) -> Dictionary:
	return {"index":i, "type":"function", "id":tag, "function":{"name":method, "arguments":args}}


func _wire(method: String, args: Dictionary) -> String:
	return _frame({"tool_calls":[_part(0,"call_1",method,JSON.stringify(args))]}, "tool_calls") + "data: [DONE]\n\n"


func _streams() -> void:
	var stream := LocalStream.new()
	root.add_child(stream)
	stream.finished.connect(func(msg, err): received.append([msg,err]))
	stream.delta_received.connect(func(text): visible_text += text)
	var first := _frame({"reasoning_content":"内部", "content":"您好", "tool_calls":[
		{"index":1,"id":"call_","type":"func","function":{"name":"set_","arguments":"{"}},
		_part(0,"call_a","get_","{")]})
	var last := _frame({"reasoning_content":"分析","tool_calls":[
		{"index":0,"function":{"name":"island_status","arguments":"}"}},
		{"index":1,"id":"b","type":"tion","function":{"name":"bitch_duty","arguments":'"actor":"甘雨","enabled":true}'}}]}, "tool_calls")
	stream.start("","",{},true)
	var bytes := (first+last+"data: [DONE]\n\n").to_utf8_buffer()
	for i in bytes.size():
		stream._read_stream(bytes.slice(i,i+1))
	if check(received.size()==1 and received[0][1]=="", "byte-split stream"):
		var msg: Dictionary = received[0][0]
		check(msg.finish_reason=="tool_calls" and msg.tool_calls[0].function.name=="get_island_status" and msg.tool_calls[1].id=="call_b","ordered split calls")
		check(msg.reasoning_content=="内部分析" and visible_text=="您好" and msg.content==visible_text, "private reasoning")
		check(JSON.parse_string(msg.tool_calls[1].function.arguments).actor=="甘雨","split UTF-8")
	var a := _part(0,"x","get_island_status","{}")
	for bad in [first+last, first+"data: [DONE]\n\n", _frame({"refusal":"拒绝"},"stop"),
			_frame({"tool_calls":[a]})+_frame({"tool_calls":[{"index":0,"id":"other"}]},"tool_calls"),
			_frame({"tool_calls":[a]},"length"), _frame({"tool_calls":[a]},"stop"),
			_frame({"tool_calls":[a,_part(1,"x","get_island_status","{}")]},"tool_calls"),
			_frame({"tool_calls":[a,_part(1,"y","get_island_status","{")]},"tool_calls"),
			_frame({"tool_calls":[_part(0,"x","get_island_status"," ".repeat(32769))]},"tool_calls"),
			_frame({"tool_calls":[_part(1,"z","get_island_status","{}")]},"tool_calls")]:
		received.clear()
		stream.start("","",{},true)
		var payload: String = bad if bad == first+last else bad+"data: [DONE]\n\n"
		stream._read_stream(payload.to_utf8_buffer())
		if received.is_empty():
			stream._finish_stream()
		check(received.size()==1 and received[0][0].is_empty() and received[0][1]!="","reject malformed stream")
	received.clear()
	stream.start("","",{})
	stream._read_stream(_wire("get_island_status",{}).to_utf8_buffer())
	check(received.size()==1 and received[0][1].contains("自由对话"),"dialogue rejects tools")
	stream.free()


func _buy(shop: F.SHOP, id: String) -> void:
	if not shop.offers[0].is_empty():
		shop.pool_counts[shop.offers[0].char_id] += 1
	shop.offers[0] = {"char_id":id, "cost":shop.get_unit_config(id).cost}
	shop.pool_counts[id] -= 1
	check(shop.buy_offer(0).ok,"purchase "+id)


func _proposal(client: CLIENT, stream: LocalStream, method: String, args: Dictionary, label: String) -> void:
	check(client.send("请核对这项操作"),"request")
	var n := stream.requests.size()
	stream._read_stream(_wire(method,args).to_utf8_buffer())
	check(stream.requests.size()==n+1 and client.pending and client.action_offer().is_empty(), "tool result before confirmation")
	stream._read_stream((_frame({"content":"请确认。"},"stop")+"data: [DONE]\n\n").to_utf8_buffer())
	check(client.action_offer().get("label","")==label and not client.pending, "confirmation "+label)


func _live() -> void:
	var f: F = current_scene.get_node("IslandFInteraction")
	var panel := f.llm_panel
	var client := panel.client
	var old: Node = client._transport
	var stream := LocalStream.new()
	client.add_child(stream)
	client._transport = stream
	old.free()
	client.profiles.assistant.url = "offline"
	client.profiles.assistant.model = "local"
	var shop := f._shop
	shop.gold = 60
	for name in ["ganyu","ningguang","keqing","raiden_shogun","yoimiya"]:
		_buy(shop,name)
	for i in 3:
		check(shop.deploy_from_bench(2,i,4).ok,"deploy")
	var deadline := Time.get_ticks_msec()+15000
	while f._residents._active.size()<5 and Time.get_ticks_msec()<deadline:
		await process_frame
	var a: int = shop.bench[0].instance_id
	var b: int = shop.bench[1].instance_id
	var registry := client._tool_registry.snapshot()
	check(registry.size()==5, "five registrations")
	var metadata := RegEx.create_from_string("【|】|\\(|\\)|KK|Koikatsu|MMD|Loop|By ")
	var translated := {}
	for anchor in f._h_interaction.catalog.list_anchors():
		for profile in f._h_interaction.catalog.list_compatible_animations_for_anchor(anchor.id):
			translated[profile.anim_id] = F.dialogue_action_name(profile)
	check(translated.size() >= 60 and translated.values().all(func(title): return title != "" and metadata.search(title)==null), "Chinese action whitelist")
	var state := REGISTRY.execute(registry,"get_island_status","{}",{})
	check(state.day==1 and state.clock=="10:00" and state.gold==shop.gold and state.enemies.is_empty() and state.board.size()==3 and state.bench.size()==2 and state.residents.size()==5, "live morning roster")
	var advice := REGISTRY.execute(registry,"get_tactical_advice","{}",{})
	check(advice.shop.size()==5 and advice.matchups.is_empty() and advice.lineups is Array, "morning advice")
	check(REGISTRY.execute(registry,"set_bitch_duty",'{"actor":"甘雨","enabled":1}',{}).has("error"), "strict boolean")
	var input := LineEdit.new()
	current_scene.add_child(input)
	input.grab_focus()
	_key(KEY_M)
	check(not panel.visible, "M respects input focus")
	input.free()
	_key(KEY_ESCAPE)
	var menu := current_scene.get_node("IslandEscapeMenu")
	if check(paused and menu.is_open(), "pause"):
		menu.find_child("OpenAssistant",true,false).pressed.emit()
		check(not paused and panel.visible,"pause menu entry")
		panel.close_panel()
	_key(KEY_M)
	await process_frame
	check(panel.visible and client.route==CLIENT.ASSISTANT and f._player.tactical_input_locked and client._thread_id=="assistant/island_assistant","M opens assistant")
	check(client.send("查询局势"),"assistant send")
	var stale := client._on_result
	var req: Dictionary = stream.requests.back()
	check(req.stream and req.tools.size()==5 and stream._allow_tools,"stream and tools")
	stream._read_stream(_frame({"content":"查询中","reasoning_content":"保密内容"}).to_utf8_buffer())
	check(client.partial=="查询中", "live text only")
	stream._read_stream(_wire("get_island_status",{}).to_utf8_buffer())
	var messages: Array = stream.requests.back().messages
	check(messages[-2].role=="assistant" and messages[-2].get("reasoning_content")=="保密内容" and messages[-1].role=="tool" and messages[-1].tool_call_id=="call_1", "assistant then tool")
	stream._read_stream((_frame({"content":"已查询"},"stop")+"data: [DONE]\n\n").to_utf8_buffer())
	check(not JSON.stringify(client.save_threads()).contains("保密内容") and client.active_reply().text=="已查询","no reasoning in history")
	client.send("多轮查询")
	for i in 3:
		stream._read_stream(_wire("get_island_status",{}).to_utf8_buffer())
		check(stream.requests.back().has("tools") == (i<2), "three tool round limit")
	stream._read_stream((_frame({"content":"完成"},"stop")+"data: [DONE]\n\n").to_utf8_buffer())
	client.send("再查")
	stale.call({"content":"过期"},"")
	check(client.pending and client.partial=="","late callback ignored")
	_key(KEY_ESCAPE)
	check(not client.pending and panel.visible,"Esc stops")
	var h := f._h_interaction
	var action := F.H_CTRL.clean_action_name(h.catalog.get_animation_profile(PAIR))
	var args := {"anchor_id":SOFA,"actors":[str(a),"凝光"],"action":action}
	var allowed := REGISTRY.execute(registry,"arrange_h_performance",JSON.stringify({"anchor_id":SOFA,"list_only":true}),{})
	check(allowed.available.has(SOFA) and not allowed.pending,"catalog whitelist")
	_proposal(client,stream,"arrange_h_performance",args,"确认安排")
	check(h.get_active_group_count()==0 and panel._confirm.visible,"no early performance")
	panel._confirm.pressed.emit()
	var stage := h.get_performance_root(SOFA)
	if not check(is_instance_valid(stage),"real stage starts"):
		return
	client.confirm_action()
	check(h.get_performance_root(SOFA)==stage,"no repeat")
	var target := {"instance_id":a,"char_id":"ganyu","mode":"villa_resident","position":stage.global_position,"h_group":h.find_actor_group(a)}
	var ctx := f.build_llm_context(target)
	check(ctx.h_partner_and_action.contains(action) and not ctx.h_partner_and_action.contains("Loop") and not ctx.h_partner_and_action.contains("MMD"),"clean action")
	check(ctx.nearby_characters.contains("凝光") and ctx.run_and_battle_summary.contains(str(shop.gold)),"nearby group and economy")
	_proposal(client,stream,"stop_h_performance",{"actor":"甘雨"},"确认停止")
	check(h.get_performance_root(SOFA)==stage,"stop waits")
	h.stop_performance(SOFA)
	check(h.start_performance(SOFA,PAIR,[a,b]).ok, "new performance at same location")
	client.confirm_action()
	check(h.get_active_group_count()==1 and client.action_offer().is_empty(), "old proposal cannot stop replacement")
	_proposal(client,stream,"stop_h_performance",{"anchor_id":SOFA},"确认停止")
	client.confirm_action()
	check(h.get_active_group_count()==0,"stop committed")
	shop.token_store.tokens = 2
	shop.token_store.buy("bitch_duty_collar")
	var duty := {"actor":"甘雨","enabled":true}
	_proposal(client,stream,"set_bitch_duty",duty,"确认设置")
	check(not f.logic.is_bitch_duty(a),"duty waits")
	client.confirm_action()
	check(f.logic.is_bitch_duty(a),"duty committed")
	duty.enabled=false
	_proposal(client,stream,"set_bitch_duty",duty,"确认设置")
	var previous_prefix := SAVE.slot_prefix
	SAVE.slot_prefix = "autochess_cp23_%d_" % OS.get_process_id()
	check(current_scene._save_slot("slot_1"),"save assistant history")
	var saved := SAVE.read_slot("slot_1")
	check(saved.get("assistant_history",[]).size()==client.history.size() and not JSON.stringify(saved.get("assistant_history",[])).contains("保密内容"),"checkpoint text only")
	SAVE.delete_slot("slot_1")
	SAVE.slot_prefix = previous_prefix
	panel.close_panel()
	client.confirm_action()
	check(f.logic.is_bitch_duty(a) and client.action_offer().is_empty(),"close revokes offer")
	f._shop_controller.assistant_button.pressed.emit()
	check(panel.visible, "HUD reopens")
	_proposal(client,stream,"set_bitch_duty",duty,"确认设置")
	client.retry()
	check(client.action_offer().is_empty(),"regeneration revokes")
	client.stop()
	_proposal(client,stream,"set_bitch_duty",duty,"确认设置")
	shop.buy_exp()
	client.confirm_action()
	check(f.logic.is_bitch_duty(a),"shop transaction invalidates proposal")
	_proposal(client,stream,"set_bitch_duty",duty,"确认设置")
	client.confirm_action()
	check(not f.logic.is_bitch_duty(a),"duty removed")
	_proposal(client,stream,"set_bitch_duty",{"actor":str(a),"enabled":true},"确认设置")
	f._phase.set_phase(F.DAY_PHASE.Phase.ENEMY_ARRIVAL)
	client.confirm_action()
	check(not panel.visible and not f.logic.is_bitch_duty(a),"phase revokes")
	state = REGISTRY.execute(registry,"get_island_status","{}",{})
	check(state.enemy_public and not state.enemies.is_empty(),"public opponents")
	advice = REGISTRY.execute(registry,"get_tactical_advice","{}",{})
	check(advice.matchups.size()==3 and advice.enemy_synergies==state.enemy_synergies,"real matchups")
	f.logic.add_follower(a)
	f.logic.add_follower(b)
	target.h_group={}
	ctx=f.build_llm_context(target)
	check(ctx.follower_state.contains("凝光"),"fellow follower")
	f.logic.clear_followers()
	var pedestal := f.build_llm_context({"mode":"shop_pedestal","cost":4})
	check(pedestal.context_role_note.contains("4 G"),"pedestal price")
	var piece := f.build_llm_context({"mode":"board_unit","instance_id":shop.board[0].instance_id})
	check(piece.context_role_note.contains("对位"),"board position")
	client.open(CLIENT.DIALOGUE,"ganyu",ctx)
	client.profiles.dialogue.url="offline"
	client.profiles.dialogue.model="local"
	check(client.history.is_empty() and client.send("你好") and not stream.requests.back().has("tools") and not stream._allow_tools and stream.requests.back().max_tokens==20000,"dialogue isolated")
	check(not client._expand_dialogue_prompt("场景身份：{{context_role_note}}\n").contains("场景身份"),"omit empty fields")
	client.stop()
	client.restore_threads({"assistant/island_assistant":saved.get("assistant_history",[])})
	client.open(CLIENT.ASSISTANT,"island_assistant",{})
	check(not client.history.is_empty() and client.action_offer().is_empty(),"restored history has no live offer")
	f._phase.set_phase(F.DAY_PHASE.Phase.NOON_ACTIVITY)
	deadline = Time.get_ticks_msec()+15000
	var guest: Dictionary = f._residents.get_enemy_visitors()[0]
	while not f._residents.autonomous_roster()[guest.instance_id].present and Time.get_ticks_msec()<deadline:
		await process_frame
	f.open_assistant()
	_proposal(client,stream,"set_bitch_duty",{"actor":str(guest.instance_id),"enabled":true},"确认设置")
	client.confirm_action()
	check(f.logic.is_bitch_duty(guest.instance_id),"visitor duty")
	f._phase.set_phase(F.DAY_PHASE.Phase.BATTLE_PREP)
	check(not f.logic.is_bitch_duty(guest.instance_id),"visitor duty expires")
	f._phase.set_phase(F.DAY_PHASE.Phase.BATTLE)
	deadline = Time.get_ticks_msec()+15000
	while f._battle.state == F.BATTLE.State.LOADING and Time.get_ticks_msec()<deadline:
		await process_frame
	state = REGISTRY.execute(registry,"get_island_status","{}",{})
	check(state.clock=="14:00" and state.enemies.size()>0,"battle status")
	piece = f.build_llm_context({"mode":"board_unit","instance_id":shop.board[0].instance_id})
	check(piece.context_role_note.contains("对位"),"live battle cells")
	f._battle.resolve_remaining()
	f._battle.enter_rest()
	var memory := f.build_llm_context({"instance_id":shop.board[0].instance_id})
	check(memory.run_and_battle_summary.contains("上一场") and memory.run_and_battle_summary.contains("伤害"),"remember battle after cleanup")


func _initialize_scene() -> void:
	change_scene_to_file("res://scenes/clover_island.tscn")
	await scene_changed


func _run() -> void:
	_streams()
	await _initialize_scene()
	await _live()
	unload_current_scene()
	for i in 12:
		await process_frame
	var count := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	check(count==0,"cleanup")
	print("Checkpoint 23: %d/%d %s orphans=%d" % [passed,total,"PASS" if passed==total else "FAIL",count])
	quit(0 if passed==total else 1)
