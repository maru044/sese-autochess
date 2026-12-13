extends "res://scripts/tools/test_autochess_tab.gd"
## Isolated title-to-island route. -- --tab-images also captures the real picker.
const CARRY := preload("res://scripts/island/island_board_carry_controller.gd")
const HUD := preload("res://scripts/ui/sea_glass_hud.gd")


func _inspect(ctrl: CARRY, count: int, locked: bool) -> void:
	var rect := ctrl._picker.get_global_rect()
	print("Quick picker ",count," ",locked," ",root.size," ",rect)
	test(ctrl.is_picker_open() and ctrl._picker.visible and not ctrl._prompt.visible,"single prompt")
	test(root.get_visible_rect().encloses(rect) and rect.end.y<=root.get_visible_rect().end.y-43,"safe area")
	test(ctrl._picker_title.text.contains("第 7 列 / 第 2 排") and ctrl._cards.get_child_count()==count,"coordinates and slots")
	test(rect.encloses(ctrl._close.get_global_rect()) and not ctrl._close.get_global_rect().intersects(ctrl._picker_notice.get_global_rect()),"close button")
	for item in get_nodes_in_group(HUD.STRIPS):
		if item != ctrl._picker and item.is_visible_in_tree():
			test(not item.get_global_rect().intersects(rect),"other prompts clear of picker")
	for i in count:
		var card: Button = ctrl._cards.get_child(i)
		test(rect.encloses(card.get_global_rect()) and card.disabled==locked and card.text=="[%d]"%(i+1),"key, target and availability")
		for part in card.get_children():
			if part is Label:
				test(card.get_global_rect().grow(1).encloses(part.get_global_rect()),"card text in bounds")


func _exercise() -> void:
	var island := current_scene
	var ctrl: CARRY = island.get_node("IslandBoardCarry")
	var shop := ctrl._shop
	var player := ctrl._player
	player.set_physics_process(false)
	var cell := Vector2i(6,1)
	var origin := ctrl._board.cell_to_world(cell)
	var right := (ctrl._board.cell_to_world(cell+Vector2i.RIGHT)-origin).normalized()
	var forward := (ctrl._board.cell_to_world(cell+Vector2i.DOWN)-origin).normalized()
	player.global_position = origin + Vector3.UP*0.02
	if pictures:
		root.size = Vector2i(2048,1152)
		var look := (forward*4.4-right*3.65).normalized()
		player.visual.rotation.y = atan2(look.x, look.z)
		island._h_preview_camera(origin-look*4.9+Vector3.UP*3.25,origin+look*0.92+Vector3.UP*0.62,57)
	await _frames()
	test(ctrl._prompt.visible and ctrl._prompt.text.contains("上阵"),"Q prompt")
	var simultaneous := HUD.strip(ctrl._prompt.get_parent(),HUD.Lane.INTERACTION)
	simultaneous.text = "[F] 测试提示"
	simultaneous.show()
	_key(KEY_Q)
	await _frames()
	_inspect(ctrl,0,true)
	test(simultaneous.get_global_rect().end.y<ctrl._picker.get_global_rect().position.y,"second prompt stacks above picker")
	simultaneous.free()
	test(ctrl._picker_notice.text.contains("暂无"),"empty")
	_key(KEY_Q)
	await _frames()
	test(not ctrl.is_picker_open() and ctrl._prompt.visible and not player.tactical_input_locked,"Q returns")
	shop.level=4
	shop.gold=99
	shop.exp=2
	var roster := {"fu_xuan":[4,3],"jingliu":[6,3],"tingyun":[7,2],"ganyu":[4,4]}
	for id: String in roster:
		_add(shop,id)
		test(shop.deploy_from_bench(0,roster[id][0],roster[id][1]).ok,"place "+id)
	for id in ["barbara","nicole","ningguang"]:
		_add(shop,id)
	shop.gold=2
	shop.state_changed.emit()
	await _frames(45)
	_key(KEY_Q)
	_move(Vector2(20,20))
	await _frames()
	_inspect(ctrl,3,true)
	test(ctrl._picker_notice.text.contains("人口已满") and ctrl._picker_notice.text.contains("4/4"),"full notice")
	await _capture("quick_full")
	var before := shop.lineup_snapshot()
	_click(ctrl._cards.get_child(0))
	_key(KEY_2)
	test(ctrl.is_picker_open() and shop.lineup_snapshot()==before,"full mouse and keyboard blocked")
	_click(ctrl._close)
	await _frames()
	test(not ctrl.is_picker_open() and not player.tactical_input_locked,"click close")
	var a: int = shop.get_board_unit(4,3).instance_id
	var b: int = shop.get_board_unit(6,3).instance_id
	player.global_position=ctrl._board.cell_to_world(Vector2i(4,3))
	await _frames()
	_key(KEY_Q)
	test(ctrl.is_carrying() and not ctrl._picker.visible,"occupied Q still lifts")
	player.global_position=ctrl._board.cell_to_world(Vector2i(6,3))
	_key(KEY_Q)
	test(not ctrl.is_busy() and shop.get_board_unit(4,3).instance_id==b and shop.get_board_unit(6,3).instance_id==a,"full swaps")
	player.global_position=origin+Vector3.UP*0.02
	test(shop.recall_to_bench(4,4).ok,"free a slot")
	await _frames()
	_key(KEY_Q)
	await _frames()
	_inspect(ctrl,4,false)
	test(ctrl._picker_notice.text.contains("还可上阵 1 人"),"unambiguous remaining population")
	_move(ctrl._cards.get_child(1).get_global_rect().get_center())
	await _capture("quick_ready")
	var chosen:int=shop.bench[1].instance_id
	_click(ctrl._cards.get_child(1))
	test(not ctrl.is_busy() and shop.get_board_unit(6,1).instance_id==chosen,"mouse deploy")
	test(shop.recall_to_bench(6,1).ok,"recall")
	shop.gold=70
	for id in ["kokomi","ayaka","rosaria","raiden_shogun"]:
		_add(shop,id)
	shop.gold=2
	shop.state_changed.emit()
	if pictures: root.size=Vector2i(1366,768)
	await _frames()
	_key(KEY_Q)
	_move(Vector2(20,20))
	await _frames()
	_inspect(ctrl,8,false)
	await _capture("quick_eight")
	chosen=shop.bench[7].instance_id
	_key(KEY_8)
	test(not ctrl.is_busy() and shop.get_board_unit(6,1).instance_id==chosen,"eighth slot via key")
	test(shop.recall_to_bench(6,1).ok,"free again")
	await _frames()
	_key(KEY_Q)
	_key(KEY_ESCAPE)
	test(not ctrl.is_busy() and not player.tactical_input_locked and not ctrl._picker.visible,"Escape")
	completed=true
