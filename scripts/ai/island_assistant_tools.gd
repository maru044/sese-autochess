extends Node

const F := preload("res://scripts/island/island_f_interaction_controller.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const ADVISOR := preload("res://scripts/autochess/autochess_lineup_advisor.gd")
const PHASE := F.DAY_PHASE.Phase
const MASTER := F.H_CTRL.MASTER_ID
const STRING := {"type": "string"}
var _f: F
var _board: BOARD
var _shop: F.SHOP
var _stage: F.H_CTRL
var _epoch := 0
var _report := {}
var _sequence := 0


func bind(controller: F, board: BOARD) -> void:
	_f = controller
	_f.assistant_tools = self
	_board = board
	_shop = _f._shop
	_stage = _f._h_interaction
	_shop.transaction_finished.connect(_transaction)
	_f._battle.post_battle_roster_ready.connect(_remember_report)
	var client := _f.llm_panel.client
	client.assistant_state = state_key
	_register("get_island_status", "查询当前局势、在场角色与进行中的演出", {}, [], _status)
	_register("get_tactical_advice", "分析阵容、商店升星机会和公开对位", {}, [], _advice)
	_register("arrange_h_performance", "查询可用家具动作，或提交一项待确认的演出安排", {
		"actors": {"type": "array", "items": STRING}, "anchor_id": STRING, "zone": STRING,
		"category": STRING, "action": STRING, "list_only": {"type": "boolean"}}, [], _arrange)
	_register("stop_h_performance", "按角色或家具提议停止演出", {"actor": STRING, "anchor_id": STRING}, [], _stop)
	_register("set_bitch_duty", "提议更改当番状态", {"actor": STRING, "enabled": {"type":"boolean"}}, ["actor","enabled"], _duty)


func _register(tool: String, description: String, properties: Dictionary, required: Array, handler: Callable) -> void:
	var error := _f.llm_panel.client.register_tool(tool, description,
		{"type": "object", "properties": properties, "required": required}, handler)
	if error != OK:
		push_error("助手工具注册失败 " + tool)


func _transaction(operation: StringName, result: Dictionary) -> void:
	if result.ok:
		_epoch += 1
		if operation in [&"start_new_run", &"advance_to_next_day"]:
			_report.clear()
		if operation == &"start_new_run":
			_f.llm_panel.client.clear_assistant_thread("island_assistant")


func state_key() -> String:
	return "%d/%d/%d/%d" % [get_instance_id(), _epoch, _shop.day, _f._phase.get_phase()]


func _remember_report(_roster: Dictionary) -> void:
	for unit in _f._battle._engine.get_units():
		_report[unit.id] = _f._battle._stats.get_unit_summary(unit.id)


func _traits(units: Array) -> Array:
	var active := _shop.compute_active_synergies(units)
	var names := []
	for group in [active.classes, active.factions]:
		for key in group:
			names.append("%s×%d" % [_shop.get_synergy_config(key).name, group[key].unit_count])
	return names


func _pieces(units: Array) -> Array:
	var rows := []
	for piece in units:
		var config := _shop.get_unit_config(piece.char_id)
		var row := {"id": str(piece.instance_id), "name": config.display_name, "char_id": piece.char_id,
			"star": piece.star, "role": config["class_name"], "range": config.range}
		if piece.has("x") and piece.x >= 0:
			row.merge({"x":piece.x, "y":piece.y})
		rows.append(row)
	return rows


func _wave() -> Array:
	return [] if _f._phase.get_phase() == PHASE.MORNING_SHOP else _board.get_enemy_wave()


func _people() -> Dictionary:
	var people := {}
	var roster := _f._residents.autonomous_roster()
	var phase := _f._phase.get_phase()
	var live := {}
	if phase == PHASE.BATTLE:
		for unit in _f._battle._engine.get_units():
			var key := int(unit.id) if unit.side == &"player" else F.RESIDENTS.enemy_visitor_id(unit.id)
			live[key] = unit
	for id: int in roster:
		var row: Dictionary = roster[id]
		if phase == PHASE.MORNING_SHOP and row.faction == "enemy":
			continue
		var group := _stage.find_actor_group(id)
		if not row.present and group.is_empty():
			continue
		var pos: Vector3 = group.get("position", row.position)
		var detail := _f._enrich_resident_candidate(id, row, pos, phase)
		if live.has(id):
			detail.activity_label = "棋盘战斗中" if live[id].alive else "已退场"
		elif not group.is_empty():
			detail.activity_label = F.dialogue_action_name(_stage.catalog.get_animation_profile(group.animation))
		people[id] = {"id":str(id), "name":row.display_name, "char_id":row.char_id, "side":row.faction,
			"position":pos, "area":_f._infer_villa_location(pos, detail), "star":row.star,
			"activity":detail.activity_label, "desire":roundi(detail.desire), "in_h":not group.is_empty(),
			"anchor_id":group.get("anchor_id",""), "duty":_f.logic.is_bitch_duty(id), "following":_f.logic.is_follower(id)}
	return people


func _status(_args: Dictionary, _turn: Dictionary) -> Dictionary:
	var wave := _wave()
	var people := _people()
	for person in people.values():
		var pos: Vector3 = person.position
		person.position = [pos.x, pos.y, pos.z]
	var area := _f._infer_villa_location(_f._player.global_position)
	if _f._shop_controller.has_world_interact_target():
		area = "L1 五格召唤商店"
	return {"day":_shop.day, "clock":_f._phase.get_clock_text(), "phase":_f._phase.get_phase_label(),
		"master_area":area, "gold":_shop.gold, "level":_shop.level,
		"exp":_shop.exp, "next_exp":_shop.get_exp_to_next(), "free_refreshes":_shop.free_refreshes,
		"synergies":_traits(_shop.board), "board":_pieces(_shop.board), "bench":_pieces(_shop.bench),
		"enemy_public":_f._phase.get_phase() != PHASE.MORNING_SHOP, "enemies":_pieces(wave),
		"enemy_synergies":_traits(wave), "residents":people.values()}


func _matchups(own: Array, opposing: Array) -> Array:
	var rows := []
	for unit in own:
		var nearest := {}
		var distance := 100
		for rival in opposing:
			var steps := maxi(absi(unit.x - rival.x), absi(unit.y - rival.y))
			if steps < distance:
				distance = steps
				nearest = rival
		if not nearest.is_empty():
			var tip := "开局可直接攻击" if distance <= int(unit.range) else "需要接近对手"
			if unit.range > 1 and distance <= 2:
				tip = "建议后撤一排，让前排保护"
			rows.append({"id": unit.id, "unit":unit.name, "opponent":nearest.name, "distance":distance, "advice":tip})
	return rows


func _advice(_args: Dictionary, _turn: Dictionary) -> Dictionary:
	var wave := _wave()
	var market := []
	var copies := {}
	var upgrades := []
	for i in _shop.offers.size():
		var offer: Dictionary = _shop.offers[i]
		if offer.is_empty():
			market.append({"slot": i+1, "empty":true})
			continue
		var config := _shop.get_unit_config(offer.char_id)
		var count := int(copies.get(offer.char_id, 0)) + 1
		copies[offer.char_id] = count
		var merge := _shop.preview_purchase_merge(offer.char_id)
		market.append({"slot":i+1, "name":config.display_name, "cost":config.cost,
			"owned_copies":merge.owned_copies,"buy_one_star_result":merge.result_star})
		if count == merge.remaining_to_two:
			var per_star := int(merge.copies_per_star)
			var next_star := 3 if (merge.owned_copies + count) % (per_star * per_star) == 0 else 2
			upgrades.append({"name":config.display_name,"copies_to_buy":count,"cost":count * config.cost,
				"star":next_star, "affordable":count * config.cost <= _shop.gold})
	var suggestions := ADVISOR.new().recommend(_shop, _shop.get_board_synergies())
	for plan in suggestions:
		plan.erase("snapshot")
	return {"lineups":suggestions, "shop":market, "upgrades":upgrades, "gold":_shop.gold,
		"enemy_synergies":_traits(wave), "matchups":_matchups(_pieces(_shop.board), _pieces(wave))}


func dialogue_context(target: Dictionary) -> Dictionary:
	var people := _people()
	var id := int(target.get("instance_id",0))
	var pos: Vector3 = target.get("position",Vector3.ZERO)
	var nearby := []
	for other in people:
		var row: Dictionary = people[other]
		if other != id and pos.distance_to(row.position) <= 6.0:
			nearby.append("%s（%s）" % [row.name,row.activity])
	var following := ""
	if people.has(id) and _f.logic.is_follower(id):
		following = "正在跟随主人"
		var partner := _f.logic.other_follower_for(id)
		if people.has(partner):
			following += "，与%s同行" % people[partner].name
	var traits := _traits(_shop.board)
	var summary := "主人等级%d，金币%d，羁绊%s" % [_shop.level, _shop.gold, "、".join(traits) if not traits.is_empty() else "尚未激活"]
	var outcome := _shop.get_battle_outcome(_shop.day)
	if outcome.is_empty():
		outcome = _shop.get_battle_outcome(_shop.day - 1)
	if not outcome.is_empty():
		summary += "，上一场" + ("胜利" if outcome.won else "战败")
	var combat_id := id
	for guest in _f._residents.get_enemy_visitors():
		if guest.instance_id == id:
			combat_id = guest.enemy_id
	var stats: Dictionary = _report.get(combat_id, {})
	if _f._phase.get_phase() == PHASE.BATTLE:
		stats = _f._battle._stats.get_unit_summary(combat_id)
	if not stats.is_empty():
		summary += "，今日造成%d伤害，击倒%d人" % [roundi(stats.damage_total),stats.kills]
	var note := ""
	match target.get("mode",""):
		"shop_pedestal":
			note = "当前为待售商品，售价 %d G" % target.get("cost",0)
		"board_unit":
			var sides := [_pieces(_shop.board), _pieces(_wave())]
			if _f._phase.get_phase() == PHASE.BATTLE:
				sides = [[], []]
				for fighter in _f._battle._engine.get_units():
					if fighter.alive:
						var side := 0 if fighter.side == &"player" else 1
						sides[side].append({"id":str(fighter.id), "x":fighter.cell.x, "y":fighter.cell.y,
							"name":_shop.get_unit_config(fighter.char_id).display_name, "range":fighter.get("range",1)})
			for side in 2:
				for unit in sides[side]:
					if unit.id == str(combat_id):
						note = "站在第%d列第%d排" % [unit.x+1,unit.y+1]
						var rivals := _matchups([unit],sides[1-side])
						if not rivals.is_empty():
							note += "，对位" + rivals[0].opponent
	return {"nearby_characters":"、".join(nearby), "follower_state":following, "run_and_battle_summary":summary, "context_role_note":note}

func _resolve(value: String, people: Dictionary) -> int:
	if value in ["主人","Master"]:
		return MASTER
	var found := 0
	for id in people:
		var row: Dictionary = people[id]
		if value == row.id:
			return id
		if value in [row.name,row.char_id]:
			if found != 0:
				return 0
			found = id
	return found


func _offer(turn: Dictionary, label: String, detail: String, command: Dictionary) -> Dictionary:
	if turn.has("offer"):
		return {"error":"每次回复只能确认一项操作"}
	_sequence += 1
	command.state = state_key()
	turn.offer = {"id":str(_sequence), "label":label, "detail":detail,
		"validate":_valid.bind(command), "confirm":_commit.bind(command)}
	return {"pending":true, "button":label, "detail":detail}


func _duty(args: Dictionary, turn: Dictionary) -> Dictionary:
	if not _f.logic.token_store.is_unlocked("bitch_duty_collar"):
		return {"error":"尚未在令牌商店解锁当番项圈"}
	var people := _people()
	var id := _resolve(args.actor, people)
	if not people.has(id) or _f._phase.get_phase() == PHASE.BATTLE:
		return {"error":"请指定在场且不在战斗中的唯一干员"}
	if people[id].duty == args.enabled:
		return {"error":"当番状态已经符合要求"}
	return _offer(turn, "确认设置", people[id].name + ("佩戴当番项圈" if args.enabled else "摘下当番项圈"),
		{"op":"duty","actor":id,"character":people[id].char_id,"enabled":args.enabled})


func _stop(args: Dictionary, turn: Dictionary) -> Dictionary:
	var anchor := str(args.get("anchor_id",""))
	if args.has("actor"):
		var id := _resolve(args.actor, _people())
		var group := _stage.find_actor_group(id)
		if id == 0 or group.is_empty() or (anchor != "" and group.anchor_id != anchor):
			return {"error":"角色与演出不匹配"}
		anchor = group.anchor_id
	var root := _stage.get_performance_root(anchor)
	if not is_instance_valid(root):
		return {"error":"未找到正在进行的演出"}
	var title: String = _stage.catalog.get_anchor(anchor).get("name","现场")
	return _offer(turn,"确认停止","停止%s的演出" % title,
		{"op":"stop", "anchor":anchor,"stage":root.get_instance_id()})


func _options(args: Dictionary, ids: Array) -> Array:
	var choices := []
	if not _stage.can_assign() or _stage.get_active_group_count() >= _stage.MAX_ACTIVE_GROUPS:
		return choices
	for anchor in _stage.catalog.list_anchors():
		var key: String = anchor.id
		if not _stage._anchor_available(key) or _stage._groups.has(key) or _stage._f_walks.has(key) or _stage._autonomous_reservations.has(key):
			continue
		if args.has("anchor_id") and args.anchor_id != key:
			continue
		if args.has("zone") and args.zone not in [anchor.zone_id, anchor.floor_id] and not anchor.name.contains(args.zone):
			continue
		var options := {}
		for row in _stage.get_cast_options(key):
			if row.available and row.busy_at.is_empty():
				options[row.instance_id] = row
		for profile in _stage.catalog.list_compatible_animations_for_anchor(key):
			if not ids.is_empty() and ids.size() != int(profile.actor_count):
				continue
			if args.has("category") and profile.category != args.category:
				continue
			var action := F.dialogue_action_name(profile)
			if args.has("action") and args.action != action:
				continue
			var valid := true
			for index in ids.size():
				var id: int = ids[index]
				if id == MASTER:
					valid = _stage._can_use_master(profile) and _stage.get_master_anchor().is_empty() and int(profile.default_master_slot) == index
				else:
					valid = options.has(id) and _stage._fits_cast_role(options[id], profile, index)
				if not valid:
					break
			if valid:
				choices.append({"anchor_id":key, "place":anchor.name, "zone":anchor.zone_id, "category":profile.category,
					"action":action,"count":profile.actor_count,"animation":profile.anim_id})
	return choices


func _arrange(args: Dictionary, turn: Dictionary) -> Dictionary:
	var people := _people()
	var ids := []
	var names := []
	var characters := []
	for actor: String in args.get("actors", []):
		var id := _resolve(actor,people)
		if id == 0 or id in ids:
			return {"error":"角色不存在、重名或重复，请核对实例编号"}
		ids.append(id)
		names.append("主人" if id == MASTER else people[id].name)
		characters.append("主人" if id == MASTER else people[id].char_id)
	var options := _options(args,ids)
	if options.is_empty() or args.get("list_only",false) or ids.is_empty() or not (args.has("action") or args.has("category")):
		var places := {}
		for item in options if not options.is_empty() else _options({},ids):
			var place: Dictionary = places.get_or_add(item.anchor_id, {"place":item.place, "zone":item.zone, "actions":[]})
			place.actions.append({"name":item.action, "category":item.category,"count":item.count})
		return {"available":places, "pending":false}
	var selected: Dictionary = options.front()
	return _offer(turn,"确认安排","%s · %s · %s" % ["、".join(names),selected.place,selected.action],
		{"op":"start","ids":ids,"characters":characters,"pick":selected})


func _valid(command: Dictionary) -> bool:
	if not is_instance_valid(_f) or not is_instance_valid(_stage) or command.state != state_key():
		return false
	match command.op:
		"stop":
			var root := _stage.get_performance_root(command.anchor)
			return is_instance_valid(root) and root.get_instance_id() == command.stage
		"duty":
			var person: Dictionary = _people().get(command.actor,{})
			return _f.logic.token_store.is_unlocked("bitch_duty_collar") and not person.is_empty() and person.char_id == command.character and person.duty != command.enabled
		"start":
			var people := _people()
			for i in command.ids.size():
				var id: int = command.ids[i]
				if id != MASTER and people.get(id,{}).get("char_id","") != command.characters[i]:
					return false
			return command.pick in _options(command.pick,command.ids)
	return false


func _commit(command: Dictionary) -> Dictionary:
	if not _valid(command):
		return {"ok":false, "message":"现场已变化，请重新安排。"}
	var ok := false
	var done_text := "已完成安排。"
	match command.op:
		"stop":
			ok = _stage.stop_performance(command.anchor)
			done_text = "已停止演出。"
		"duty":
			_f.logic.set_bitch_duty(command.actor,command.enabled)
			ok = true
			done_text = "已更新当番状态。"
		"start":
			ok = _stage.start_performance(command.pick.anchor_id, command.pick.animation, command.ids).ok
			done_text = "已开始演出。"
	return {"ok":ok,"message":done_text if ok else "无法执行，请重新核对现场。"}
