extends SceneTree

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const STATS := preload("res://scripts/autochess/autochess_battle_stats.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_engine()
	_test_stats()
	_test_support()
	await _test_director()
	print("Autochess checkpoint 10: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))


func _deployment(id: int, char_id: String, x: int, y: int) -> Dictionary:
	return {"instance_id": id, "char_id": char_id, "star": 1, "x": x, "y": y}


func _test_engine() -> void:
	var engine := ENGINE.new()
	if not _check(engine.start_battle([_deployment(1, "noelle", 0, 4)],
			[_deployment(-1, "barbara", 0, 5), _deployment(-2, "layla", 1, 5)], 140), "starts deterministic engine fixture"):
		return
	var units := {}
	for unit in engine.get_units():
		unit.bonuses = {}
		unit.skill = {}
		units[unit.id] = unit
	var source: Dictionary = units[1]
	var target: Dictionary = units[-1]
	target.merge({"hp": 35.0, "shield": 20.0, "reduction": 0.25}, true)
	var script := engine._new_script()
	var killers := {}
	engine._resolve_hit(_hit(source, target, 100.0, &"skill"), script, killers, [], [])
	var packet: Dictionary = script.damages[0]
	_check(packet.amount == 55.0 and packet.absorbed == 20.0 and packet.overkill == 20.0,
		"mitigation instrumentation preserves original damage and shield arithmetic")
	_check(packet.get("mitigated") == 25.0 and packet.get("avoided") == 0.0 and packet.get("decoy") == false,
		"ordinary packet has exact mitigation and explicit zero avoidance")
	engine._mark_deaths([target], script, killers)
	_check(script.deaths[0].get("killer_id") == 1 and script.deaths[0].unit_id == -1, "death reports the original lethal attacker")
	var foe: Dictionary = units[-2]
	foe.merge({"hp": 900.0, "shield": 10.0, "reduction": 0.25, "dodge": 0.55}, true)
	var random := RandomNumberGenerator.new()
	var dodge_seed := 1
	random.seed = dodge_seed
	while random.randf() >= ENGINE.DODGE_CAP:
		dodge_seed += 1
		random.seed = dodge_seed
	var after_dodge_roll := random.state
	engine._rng.seed = dodge_seed
	var basic := _hit(source, foe, 100.0, &"basic", {"shielded_bonus": 0.20})
	engine._resolve_hit(basic, script, killers, [], [])
	packet = script.damages[-1]
	_check(packet.dodged and packet.get("decoy") == false and is_equal_approx(packet.get("avoided", -1.0), 90.0)
		and foe.hp == 900.0 and foe.shield == 10.0 and engine._rng.state == after_dodge_roll,
		"dodge estimates the same scaled, mitigated hit without changing defenses or consuming another roll")
	foe.dodge = 0.0
	engine._skills.turrets[22] = {"id": 22, "decoy": true, "next": 0, "owner": foe, "cell": foe.cell, "range": 1}
	engine._resolve_hit(basic, script, killers, [], [])
	packet = script.damages[-1]
	_check(not packet.dodged and packet.get("decoy") == true and is_equal_approx(packet.get("avoided", -1.0), 90.0)
		and not engine._skills.turrets.has(22), "decoy consumes the existing summon and records the avoided packet separately")
	foe.reduction = -0.25
	engine._resolve_hit(_hit(source, foe, 100.0, &"skill"), script, killers, [], [])
	_check(script.damages[-1].get("mitigated") == 0.0 and script.damages[-1].amount + script.damages[-1].absorbed == 125.0,
		"negative reduction still amplifies damage without counting mitigation")
	foe.merge({"hp": 90.0, "max_hp": 100.0, "shield": 30.0}, true)
	source.bonuses.healing_and_shield_add = 0.2
	script.overdrive.sustain = 0.5
	var grant := {"source_id": 1, "source": source, "target": foe, "raw": 100.0}
	engine._resolve([foe], script, [], [grant], [grant])
	_check(is_equal_approx(script.heals[0].amount, 10.0) and is_equal_approx(script.heals[0].get("overheal", -1.0), 50.0),
		"healing and overhealing conserve effective raw grant")
	_check(is_equal_approx(script.shields[0].amount, 5.0) and is_equal_approx(script.shields[0].get("overshield", -1.0), 55.0),
		"shield and cap overflow conserve effective raw grant")
	foe.hp = 0.0
	engine._mark_deaths([foe], script, {})
	_check(script.deaths[-1].get("killer_id", -1) == 0, "unattributed death explicitly carries zero killer ID")


func _hit(source: Dictionary, target: Dictionary, raw: float, kind: StringName, options := {}) -> Dictionary:
	return {"source_id": source.id, "source": source, "target": target, "raw": raw,
		"skill": kind != &"basic", "kind": kind, "options": options}


func _packet(source: int, target: int, kind: StringName, hp: float, absorbed := 0.0, overkill := 0.0) -> Dictionary:
	return {"source_id": source, "target_id": target, "kind": kind, "amount": hp, "absorbed": absorbed, "overkill": overkill}


func _event(source: int, target: int, kind: StringName, amount := 0.0) -> Dictionary:
	return {"kind": kind, "source_id": source, "target_id": target, "amount": amount}


func _test_stats() -> void:
	var stats := STATS.new()
	var units: Array[Dictionary] = []
	for id in [1, 2, -1, -2, -3]:
		units.append({"id": id, "char_id": str(id), "side": &"player" if id > 0 else &"enemy", "max_hp": 1000.0, "star": 2})
	stats.reset(units)
	var dodged := _packet(-2, 1, &"basic", 0.0)
	dodged.merge({"dodged": true, "avoided": 75.0})
	var decoy := _packet(-3, 1, &"basic", 0.0)
	decoy.merge({"decoy": true, "avoided": 60.0})
	var blocked := _packet(-2, 1, &"skill", 70.0, 20.0, 15.0)
	blocked.mitigated = 20.0
	var script := {
		"tick": 1,
		"actions": [{"unit_id": 1, "kind": &"skill", "skill_name": "Test skill"}, {"unit_id": 2, "kind": &"basic"}],
		"damages": [
			_packet(1, -1, &"basic", 110.0, 20.0, 10.0), _packet(1, -1, &"skill", 150.0, 30.0),
			_packet(1, -2, &"skill", 100.0), _packet(1, -3, &"skill", 40.0),
			_packet(1, -1, &"dot", 30.0), _packet(1, -2, &"detonate", 45.0),
			_packet(1, -1, &"follow_up", 25.0), _packet(1, -2, &"execute", 40.0), _packet(1, -3, &"turret", 30.0),
			blocked, dodged, decoy, _packet(1, 2, &"hp_cost", 32.0),
		],
		"deaths": [{"unit_id": -1, "side": &"enemy", "killer_id": 1}, {"unit_id": -2, "side": &"enemy", "killer_id": 1}],
		"heals": [{"source_id": 1, "target_id": 2, "amount": 160.0, "overheal": 70.0}],
		"shields": [{"source_id": 1, "target_id": 2, "amount": 100.0, "overshield": 20.0}],
		"buffs": [
			_event(2, 1, &"damage_share", 240.0), _event(1, 1, &"cd"), _event(1, 2, &"cd"),
			_event(1, 1, &"cd_reset"), _event(1, 1, &"tempo"), _event(1, -1, &"dot"),
			_event(1, 2, &"cleanse"), _event(1, -3, &"knockback"),
		],
		"summons": [_event(1, -3, &"fire")],
	}
	_check(stats.ingest_tick(script) and not stats.ingest_tick(script), "tick ingestion is idempotent")
	var unit := stats.get_unit_summary(1)
	_check(unit.damage_basic == 120.0 and unit.damage_skill == 320.0 and unit.damage_dot == 75.0 and unit.damage_extra == 95.0,
		"all four damage buckets count effective HP and absorbed shield")
	_check(unit.damage_basic + unit.damage_skill + unit.damage_dot + unit.damage_extra == unit.damage_total
		and unit.damage_total == 610.0 and unit.overkill == 10.0, "damage is conserved exactly and overkill is separate")
	_check(unit.kills == 2 and unit.skill_casts == 1 and unit.turret_damage == 30.0, "kill, cast, and turret attribution are exact")
	_check(unit.taken_hp == 55.0 and unit.taken_shield == 20.0 and unit.taken_total == 75.0 and unit.mitigated == 20.0
		and unit.avoided == 135.0 and unit.dodge_count == 1 and unit.decoy_count == 1, "defense reconciles HP, shield, mitigation and avoidance")
	_check(unit.heal_effective == 160.0 and unit.overheal == 70.0 and unit.shield_effective == 100.0
		and unit.overshield == 20.0 and unit.sustain_total == 260.0, "sustain ranks only effective healing and shielding")
	_check(unit.damage_shared == 240.0 and unit.cd_reduced == 2 and unit.cd_resets == 1 and unit.cleanses == 1
		and unit.knockbacks == 1 and unit.buffs_applied == 1 and unit.debuffs_applied == 1 and unit.turret_shots == 1
		and unit.utility_score == 235.0, "each utility event is attributed and weighted")
	_check(stats.get_side_totals(&"player").damage_total == stats.get_side_totals(&"enemy").taken_total,
		"outgoing damage and opposing damage taken reconcile")
	for metric in [&"damage", &"taken", &"sustain", &"utility"]:
		_check(stats.get_ranked(&"player", metric)[0].id == 1, "ranking uses " + String(metric))
	_check(stats.get_mvp(&"player").id == 1 and stats.get_ranked(&"enemy", &"damage").size() == 3,
		"MVP and rankings are side-scoped")
	var kinds := stats.get_highlights().map(func(event: Dictionary) -> StringName: return event.kind)
	var expected_kinds := [&"burst", &"execute", &"multi_kill", &"cd_reset", &"sustain",
		&"damage_share", &"group_cd", &"cleanse", &"knockback"]
	_check(kinds.size() == expected_kinds.size() and expected_kinds.all(func(kind: StringName) -> bool: return kinds.has(kind)),
		"big burst, execute, multikill, reset, sustain, share, group CD, cleanse and push each highlight once")
	for tick in [2, 3]:
		stats.ingest_tick({"tick": tick, "summons": [_event(1, -3, &"fire")]})
	var highlights := stats.get_highlights()
	_check(highlights.size() == 10 and highlights[-1].kind == &"turret" and highlights[-1].tick == 3
		and highlights[-1].targets == 3, "turret fires accumulate across ticks and produce one streak highlight")
	_check(stats.get_unit_summary(1).turret_shots == 3 and not stats.ingest_tick(script), "later ticks do not reopen old ticks")
	unit.damage_total = 1.0
	highlights[-1].amount = -1.0
	_check(stats.get_unit_summary(1).damage_total == 610.0 and stats.get_highlights()[-1].amount == 30.0,
		"result copies cannot corrupt the accumulator")
	stats.reset([])
	_check(stats.get_highlights().is_empty() and stats.get_side_totals(&"player").damage_total == 0.0
		and stats.ingest_tick(script), "reset clears totals, highlights and deduplication")


func _test_support() -> void:
	var stats := STATS.new()
	var units := [
		{"id":1,"display_name":"芙宁娜","side":&"player"},
		{"id":2,"display_name":"镜流","side":&"player"},
		{"id":3,"display_name":"符玄","side":&"player"},
		{"id":4,"display_name":"停云","side":&"player"},
		{"id":5,"display_name":"芙宁娜","side":&"player"},
		{"id":-1,"display_name":"符玄","side":&"enemy"}]
	stats.reset(units)
	var first := {"tick":3,"buffs":[],"heals":[{"source_id":1,"target_id":3,"amount":249.027,"overheal":21.0}],
		"shields":[{"source_id":3,"target_id":2,"amount":462.3,"overshield":78.0}]}
	for id in range(1,6):
		first.buffs.append({"kind":&"tempo","source_id":1,"target_id":id,"start_tick":3,"end_tick":4,"vfx_tags":["damage_add"]})
	first.buffs[0]["vfx_encore"] = {"bonus":0.195}
	first.buffs.append({"source_id":4,"target_id":2,"kind":&"cd","reset":false})
	first.buffs.append({"source_id":3,"target_id":2,"kind":&"share","start_tick":3,"end_tick":5})
	var second := {"tick":4,"buffs":[{"source_id":2,"target_id":3,"kind":&"damage_share","amount":29.2744},
		{"source_id":2,"target_id":-1,"kind":&"next_hit","vfx_origin":4}],
		"damages":[_packet(-1,2,&"skill",0.0,83.0)]}
	_check(stats.ingest_tick(first) and not stats.ingest_tick(first),"shared tick dedup")
	_check(stats.support.cards(stats.get_ranked(&"player",&"damage")).size()==2,"cooldown request is not a confirmed reduction")
	stats.ingest_tick(second)
	var by_id := {}
	for card in stats.support.cards(stats.get_ranked(&"player",&"damage")):
		by_id[card.unit.id] = card
	_check(by_id.keys().size()==3 and not by_id.has(5) and not by_id.has(2)
		and stats.support.title(1)!=stats.support.title(5),"same-name copies and trigger owner")
	_check(by_id[1].number=="+19.5%" and by_id[1].value=="5 人" and by_id[1].period=="第 3–4 回合"
		and by_id[1].sub.contains("符玄") and by_id[1].sub_value=="249","locked buff and effective healing")
	_check(by_id[3].number=="29" and by_id[3].label.contains("镜流") and by_id[3].sub_value=="462"
		and stats.get_unit_summary(2).taken_shield==83.0,"redirect, shield grant and recipient absorption stay separate")
	_check(by_id[4].label=="强化攻击" and by_id[4].targets=="镜流" and by_id[4].number=="1 次","next-hit owner")
	_check(stats.get_unit_summary(1).utility_score==40.0 and stats.get_unit_summary(1).damage_total==0.0,"score and damage unchanged")
	stats.ingest_tick({"tick":5,"buffs":[_event(5,2,&"cleanse")],"vfx_cooldowns":[{"source_id":4,"target_id":2,"before":3,"after":1}]})
	for card in stats.support.cards(stats.get_ranked(&"player",&"damage")):
		if card.unit.id==4:
			_check(str(card.other).contains("缩短冷却 2 回合"),"measured cooldown only")
		if card.unit.id==5:
			_check(card.targets=="镜流" and card.label=="净化" and card.number=="1 次","cleanse outcome")
	stats.reset(units)
	_check(stats.support.cards(stats.get_ranked(&"player",&"damage")).is_empty(),"no support carries over")


func _test_director() -> void:
	var orphan_floor := _orphans()
	root.size = Vector2i(1920, 1080)
	var fixture := Node3D.new()
	root.add_child(fixture)
	var shop := SHOP.new()
	var phase := PHASE.new()
	if not _check(shop.start_new_run(140).ok, "starts director fixture run"):
		fixture.free()
		return
	shop.gold = 100
	for i in 3:
		_check(shop.buy_offer(i).ok and shop.deploy_from_bench(0, 3 + i, 4).ok, "deploys a director test unit")
	var court := COURT.instantiate()
	court.position = HOME.L1_ORIGIN
	fixture.add_child(court)
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	fixture.add_child(home)
	home.bind(shop, court, board, phase)
	var director := DIRECTOR.new()
	fixture.add_child(director)
	director.bind(shop, phase, home, board, court)
	director.set_process(false)
	await process_frame
	for day in 2:
		phase.set_phase(PHASE.Phase.BATTLE)
		director._toggle_auto()
		director._prepare_roster()
		var panel := director._stats_panel
		await process_frame
		var dock := panel._dock.get_global_rect()
		_check(absf(dock.size.x - 343.0) < 1.0 and dock.end.x <= root.get_visible_rect().end.x
			and dock.end.y < director._hud.get_global_rect().position.y, "right dock fits the viewport above the battle controls")
		_check(panel.visible and not panel.collapsed and panel._tick_badge.text == "等待交锋",
			"A fresh battle opens the damage tab automatically")
		var seed_value := 140 + day
		director._engine._rng.seed = seed_value
		var mirror := ENGINE.new()
		mirror.start_battle(shop.board, board.get_enemy_wave(), seed_value, shop.gold)
		var expected := STATS.new()
		expected.reset(mirror.get_units(), mirror._catalog)
		if _check(director.next_tick(), "manual step starts a prepared tick"):
			director.advance_playback(director._move_duration + DIRECTOR.IMPACT_TIME - 0.01)
			_check(director._stats.latest_tick == 0 and panel._tick_badge.text == "等待交锋", "stats do not reveal results before impact")
			director.advance_playback(0.02)
			expected.ingest_tick(mirror.step_tick())
			_check(director._stats.latest_tick == 1 and panel._tick_badge.text == "第 1 回合"
				and director._stats.get_side_totals(&"player") == expected.get_side_totals(&"player"),
				"impact commits exactly one tick to stats and the badge")
			director.advance_playback(20.0)
			if director.next_tick():
				_check(director._stats.latest_tick == 1, "next planned tick remains pending during playback")
		while not mirror.finished:
			expected.ingest_tick(mirror.step_tick())
		director.resolve_remaining()
		_check(director.state == DIRECTOR.State.REPORT and panel.visible and panel._footer.visible
			and panel._footer.text.contains("MVP") and panel._footer.text.contains("免费刷新"), "report keeps stats and the economy footer visible")
		_check(director._stats.latest_tick == expected.latest_tick and director._stats.get_highlights() == expected.get_highlights()
			and director._stats.get_side_totals(&"player") == expected.get_side_totals(&"player")
			and director._stats.get_side_totals(&"enemy") == expected.get_side_totals(&"enemy"),
			"resolve_remaining ingests every pending and future tick exactly once")
		var top_hud := PanelContainer.new()
		top_hud.position = Vector2(900, 24)
		top_hud.size = Vector2(340, 148)
		fixture.add_child(top_hud)
		director.set_top_right_hud(top_hud)
		await process_frame
		_check(panel._dock.offset_top >= 184 and panel._detail.get_global_rect().position.y >= panel._dock.offset_top,
			"stats panel and detail card sit cleanly below the top-right HUD")
		top_hud.size = Vector2(340, 212)
		await process_frame
		_check(panel._dock.offset_top >= 248,
			"stats panel shifts downward when the top-right HUD grows taller")
		director.set_top_right_hud(null)
		top_hud.queue_free()
		_key_v()
		_check(panel.collapsed and not panel._body.visible and panel.visible, "V collapses stats with the header visible")
		_key_v()
		_check(not panel.collapsed and panel._body.visible, "V expands stats")
		panel._side_buttons[1].pressed.emit()
		_check(panel._side == &"enemy" and panel._rows.get_child_count() == board.get_enemy_wave().size(),"enemy roster")
		if panel._events.size()>1:
			_check(panel._highlights.get_child_count()==1,"one featured highlight")
			panel._highlight_toggle.pressed.emit()
			_check(panel._highlights.get_child_count()==panel._events.size(),"all side highlights")
			panel._highlight_toggle.pressed.emit()
		var row := panel._rows.get_child(0) as Control
		row.mouse_entered.emit()
		_check(panel._detail.visible and panel._details.get_child(0).text.contains("过量治疗")
			and panel._details.get_child(0).text.contains("炮台"), "details stay inside dock")
		panel._metric_buttons[3].pressed.emit()
		_check(panel._metric==3 and panel._rows.get_child_count()==expected.support.cards(expected.get_ranked(&"enemy",&"damage")).size(),"only real support effects")
		director.enter_rest()
		await process_frame
		_check(phase.get_phase() == PHASE.Phase.POST_BATTLE_REST and director.state == DIRECTOR.State.INACTIVE
			and not panel.visible and not panel._detail.visible and panel._rows.get_child_count() == 0
			and director._stats.latest_tick == 0, "15:00 cleans up and hides the panel")
		_check(_orphans() == orphan_floor, "battle and stats UI leave no orphan nodes")
		phase.advance_phase(shop)
	fixture.queue_free()
	await process_frame
	_check(_orphans() == orphan_floor, "fixture teardown leaves no orphan nodes")


func _key_v() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_V
	event.pressed = true
	root.push_input(event, true)


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, detail: String) -> bool:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + detail)
	return ok
