extends "res://scripts/tools/test_autochess_tab.gd"
## Reuse the title → New Game test harness, isolated save prefix, real clicks and cleanup.
## -- --tab-images records native captures under .godot/tab_dock_*.png.
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
func _exercise() -> void:
	var island := current_scene
	var term: TERM = island.get_node("AutochessTacticalTerminal")
	var shop := term._shop
	var battle: DIRECTOR = island._battle_director
	var panel := battle._stats_panel
	var old_scale := Engine.time_scale
	var player: Node3D = island.player
	player.set_physics_process(false)
	var court: Node3D = island.central_courtyard
	var center: Vector3 = (court.grid_to_world(4, 4) + court.grid_to_world(5, 5)) * 0.5
	var forward: Vector3 = (court.grid_to_world(5, 9) - court.grid_to_world(5, 0)).normalized()
	var right: Vector3 = (court.grid_to_world(9, 5) - court.grid_to_world(0, 5)).normalized()
	player.global_position = center - forward * 3.0 - right * 6.3
	var off := right * 1.0
	if pictures:
		root.size = Vector2i(2048,1152)
	island._h_preview_camera(center + off - forward * 6.25 + Vector3.UP * 7.8, center + off - forward * 1.02, 66.0)
	shop.level = 5
	shop.gold = 99
	shop._rng.seed = 419
	var formation := {"fu_xuan":[4,4],"jingliu":[6,4],"tingyun":[2,2],"furina":[4,2],"ganyu":[7,2]}
	for id: String in formation:
		_add(shop,id)
		test(shop.deploy_from_bench(0,formation[id][0],formation[id][1]).ok,"deploy "+id)
	shop.gold = 12
	Engine.time_scale = 3.0
	await _frames()
	for step in 4:
		_key(KEY_T)
		await _frames(3)
		if step<3: test(not panel.visible, "no early battle panel")
	var deadline := Time.get_ticks_msec()+115000
	test(panel.visible and not panel.collapsed and panel._metric==0 and battle.auto_play,"default open at 14:00")
	if battle.state==DIRECTOR.State.INACTIVE:
		return
	var recent := 0
	var reviewed := false
	var paused := false
	while battle.state != DIRECTOR.State.REPORT and Time.get_ticks_msec() < deadline:
		await process_frame
		var tick := battle._stats.latest_tick
		if tick <= recent: continue
		recent = tick
		print("BATTLE ",tick," visible=",panel.visible," output=",battle._stats.get_side_totals(&"player").damage_total)
		if tick==1:
			test(panel._rows.get_child_count()==5 and panel._tick_badge.text.contains("1"),"live rows")
			_key(KEY_SPACE)
			while battle.state not in [DIRECTOR.State.AWAITING_NEXT_TICK,DIRECTOR.State.REPORT] and Time.get_ticks_msec()<deadline:
				await process_frame
			paused = battle.state==DIRECTOR.State.AWAITING_NEXT_TICK
			test(paused and not battle.auto_play and not panel.collapsed and panel.visible,"pause retains rows")
			_key(KEY_V)
			test(panel.collapsed and not panel._body.visible,"keyboard collapse")
			await _frames()
			_click(panel._collapse)
			test(not panel.collapsed and panel._body.visible,"click reopen")
			_click(panel._side_buttons[1])
			test(panel._side==&"enemy","enemy")
			_click(panel._side_buttons[0])
			_click(panel._metric_buttons[1])
			test(panel._side==&"player" and panel._metric==1,"taken")
			_click(panel._metric_buttons[2])
			test(panel._metric==2,"healing")
			_click(panel._metric_buttons[0])
			_move(Vector2(20,20))
			for dims in [Vector2i(1366,768),Vector2i(1920,1080),Vector2i(2048,1152)]:
				if pictures: root.size=dims
				await _frames(8)
				var bounds := panel._dock.get_global_rect()
				var gap := bounds.position.y-term.entry.get_global_rect().end.y
				print("BATTLE ",dims," gap=",gap," bounds=",bounds)
				test(absf(gap-12.0)<1.1 and root.get_visible_rect().encloses(bounds),"12px and safe rect")
				test(not bounds.intersects(battle._hud.get_global_rect()),"pause unobstructed")
				_key(KEY_TAB)
				await _frames()
				test(term.is_open() and not bounds.intersects(term._shell.get_global_rect()),"TAB and stats separated")
				_key(KEY_TAB)
				await _frames()
				if dims.x == 1366: await _capture("dock_small")
			_key(KEY_SPACE)
			test(battle.auto_play,"resume")
		if tick==3:
			Engine.time_scale=1.0
			await _capture("dock_output")
			_click(panel._metric_buttons[3])
			_move(Vector2(20,20))
			await _frames()
			test(panel._metric==3 and panel._cards.has(4),"Furina support")
			if panel._cards.has(4):
				var card: Dictionary=panel._cards[4]
				print("BATTLE ",card.period," ",card.number," ",card.targets," ",card.sub," ",card.sub_value)
				test(card.targets.contains("自己") and card.number.ends_with("%") and card.label=="伤害加成","observed buff")
				test(card.value=="5 人","all 5 recipients")
				for row in panel._rows.get_children():
					if row.get_meta("unit")==4: _click(row)
				_move(Vector2(20,20))
				await _frames()
				test(panel._pinned==4 and panel._detail.visible,"real click pins support details")
				reviewed=true
				await _capture("dock_support")
			Engine.time_scale=4.0
		if tick==4:
			test(panel._pinned==4 and panel._metric==3,"retain selection through tick")
			await _capture("dock_tick4")
			for row in panel._rows.get_children():
				if row.get_meta("unit")==1: _click(row)
			_move(Vector2(20,20))
			await _capture("dock_protection")
			_click(panel._collapse)
			test(panel.collapsed,"click collapse")
	test(reviewed and paused and recent>=4 and battle.state==DIRECTOR.State.REPORT,"natural report")
	test(panel.collapsed and panel.visible and panel._metric==3 and panel._footer.visible,"report keeps collapsed choice")
	_key(KEY_V)
	await _frames()
	test(not panel.collapsed and panel._metric==3 and panel._footer.text.contains("MVP"),"reopen report")
	test(not panel._dock.get_global_rect().intersects(battle._report.get_global_rect()),"safe report")
	test(panel._dock.get_global_rect().encloses(panel._footer.get_global_rect()),"footer bounds")
	await _capture("dock_report")
	_key(KEY_V)
	_key(KEY_ENTER)
	await _frames()
	test(battle.state==DIRECTOR.State.INACTIVE and not panel.visible and battle._stats.latest_tick==0,"rest clear")
	for i in 5:
		_key(KEY_T)
		await _frames(3)
	test(shop.day==2 and panel.visible and not panel.collapsed and panel._metric==0 and panel._side==&"player" and panel._pinned==0,"next battle fresh")
	Engine.time_scale=old_scale
	completed=true
