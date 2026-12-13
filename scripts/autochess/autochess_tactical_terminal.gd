extends CanvasLayer

signal open_changed(open: bool)

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const SYNERGY_TEXT := preload("res://scripts/autochess/autochess_synergy_text.gd")
const LINEUP_ADVISOR := preload("res://scripts/autochess/autochess_lineup_advisor.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const NO_CELL := Vector2i(-1, -1)
const GLASS := preload("res://scripts/ui/sea_glass_theme.gd")
const HUD := preload("res://scripts/ui/sea_glass_hud.gd")
const STYLE := preload("res://scripts/ui/sea_glass_tactics.gd")
const SYNERGY_ACTIVE := Color("#6c4c06")
const SYNERGY_REACHED := STYLE.TEAL
const SYNERGY_LOCKED := STYLE.SUB
var entry: Button
var _shell: Control
var _status: Control
var _hint: Label
var _bench_hint: Label
var _bench_title: Label
var _sale_info: Label
var _coin: Control
var _pending_sale: Array = []

var _shop: SHOP
var _view: BOARD_VIEW
var _player: PLAYER
var _day_phase: DAY_PHASE
var _residents: RESIDENTS
var _selected_id := 0
var _screen: ColorRect
var _stats: Label
var _enemy_traits: Label
var _notice: Label
var _buy_exp: Button
var _sell: Button
var _sell_recommended: Button
var _recommended_sell_id := 0
var _sale_by_id: Dictionary = {}
var _tooltip: PanelContainer
var _tooltip_anchor: Control
var _tooltip_title: Label
var _tooltip_body: Label
var _hover_cell := NO_CELL
var _hover_bench := -1
var _hover_pinned := false
var _board_buttons: Dictionary = {}
var _bench_buttons: Array[Button] = []
var _synergy_list: HBoxContainer
var _synergy_rows: Dictionary = {}
var _synergies: Dictionary = {}
var _hover_synergy := ""
var _synergy_tooltip: PanelContainer
var _synergy_tooltip_title: Label
var _synergy_tooltip_status: Label
var _synergy_tooltip_tiers: Array[Dictionary] = []
var _lineup_advisor := LINEUP_ADVISOR.new()
var _lineup_roster: Array = []
var _lineup_scroll: ScrollContainer
var _lineup_cards: VBoxContainer
var _lineup_status: Label
var _styles: Dictionary = {}


func bind(shop: SHOP, view: BOARD_VIEW, player: PLAYER, day_phase: DAY_PHASE = null, residents: RESIDENTS = null) -> void:
	_shop = shop
	_view = view
	_player = player
	_day_phase = day_phase
	_residents = residents
	if _residents == null:
		_residents = get_node_or_null("../AutochessHomeResidents") as RESIDENTS
	layer = 10
	_build_ui()
	_shop.state_changed.connect(_render)
	if is_instance_valid(_residents):
		_residents.h_performance_borrow_changed.connect(_render)
	if _day_phase != null:
		_day_phase.phase_changed.connect(_on_phase_changed)
		_day_phase.advance_availability_changed.connect(_render)
		_view.projection_visibility_changed.connect(_render)


func is_open() -> bool:
	return _screen != null and _screen.visible


func set_open(open: bool) -> void:
	if _screen == null or _screen.visible == open:
		return
	_pending_sale.clear()
	if is_instance_valid(entry):
		entry.text = "　 收起 [Tab]" if open else "　 布阵 [Tab]"
	_screen.visible = open
	if is_instance_valid(_player):
		_player.set_tactical_input_locked(open)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if open:
		_notice.text = ""
		_render()
	else:
		_selected_id = 0
		_clear_hover()
		_leave_synergy(_hover_synergy)
		_view.set_inspection(NO_CELL, false)
	open_changed.emit(open)


func _exit_tree() -> void:
	if is_open() and is_instance_valid(_player):
		_player.set_tactical_input_locked(false)


func bind_entry(status: Control, toggle: Callable) -> void:
	_status = status
	var dock := Control.new()
	dock.name = "TacticsDock"
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.get_parent().add_child(dock)
	dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	entry = HUD.button(dock,"　 布阵 [Tab]",Rect2(0,0,184,50),toggle)
	entry.name = "FormationEntry"
	entry.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	STYLE.mark(entry,"board",17,13,24)
	status.resized.connect(_layout)
	status.visibility_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var extent := _screen.size
	var right := extent.x
	if is_instance_valid(_status):
		var card := _status.get_global_rect()
		entry.visible = _status.visible
		entry.position = Vector2(card.end.x-entry.size.x, card.end.y+12)
		right = card.position.x
	var ratio := minf(1.0,minf((right-56)/STYLE.DESIGN.x,(extent.y-48)/STYLE.DESIGN.y))
	if ratio > 0.0:
		_shell.scale = Vector2.ONE * ratio
		_shell.position = ((Vector2(right,extent.y) - STYLE.DESIGN*ratio)*0.5).round()
	_position_unit_tooltip()
	_position_synergy_tooltip()


func _build_ui() -> void:
	_screen = ColorRect.new()
	_screen.name = "FormationScreen"
	_screen.color = Color("#16335850")
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.hide()
	var theme := Theme.new()
	theme.default_font = GLASS.font()
	theme.default_font_size = 17
	theme.set_color("font_color","Label",HUD.INK)
	_screen.theme = theme
	_shell = Control.new()
	_shell.name = "FormationGlass"
	GLASS.place(_screen,_shell,Rect2(Vector2.ZERO,STYLE.DESIGN))
	var glass := GLASS.hud_surface(_shell,35)
	glass.set_shader_parameter("top_tint",Color("#ebfcffed"))
	glass.set_shader_parameter("low_tint",Color("#c3e9f2e9"))
	STYLE.mark(_shell,"board",36,27,34,STYLE.TEAL)
	STYLE.title(_shell,"战术布阵",85,9,188,68,35)
	STYLE.line(_shell,Rect2(235,30,1,28))
	_stats = STYLE.title(_shell,"",258,17,670,54,20,STYLE.SUB)
	_buy_exp = STYLE.button(_shell,"",Rect2(1124,20,158,47),_on_buy_exp)
	STYLE.button(_shell,"×  关闭",Rect2(1292,20,134,47),set_open.bind(false)).name = "CloseTactics"
	STYLE.line(_shell,Rect2(30,87,1396,1))
	STYLE.line(_shell,Rect2(976,110,1,831))
	STYLE.mark(_shell,"sword",30,108,23,STYLE.FOE)
	STYLE.title(_shell,"敌方侦察",62,101,112,38,22,STYLE.FOE)
	STYLE.title(_shell,"只读",177,103,62,36,17,STYLE.SUB)
	_enemy_traits = STYLE.title(_shell,"",234,101,714,38,17,STYLE.FOE,true)
	STYLE.mark(_shell,"shield",30,437,24)
	STYLE.title(_shell,"我方半场",64,429,150,38,22)
	_hint = STYLE.title(_shell,"",240,429,708,38,17,STYLE.SUB,true)
	STYLE.line(_shell,Rect2(30,760,918,1))
	STYLE.mark(_shell,"box",30,776,23)
	_bench_title = STYLE.title(_shell,"",64,768,268,40,22)
	_bench_hint = STYLE.title(_shell,"",334,768,614,40,17,STYLE.SUB,true)
	_notice = STYLE.title(_shell,"",32,903,916,49,18,STYLE.SUB)
	for item in [
		["enemy","#f5e9ef","#dcbbcd"], ["enemy_unit","#ffe5ec","#c97b90"],
		["available","#c6e6ef","#93c8d6"], ["occupied","#f9ffff","#65bbc9"],
		["range","#f7f2d9","#d7ad5e"], ["enemy_range","#ffede6","#dfb34d"],
		["selected","#ffedac","#d48a12"], ["hover","#b6f6fb","#20aabb"],
		["swap","#f6ffff","#1696b5"], ["recall","#d4f9f5","#23abac"],
		["empty","#cce6ef","#a4cdd7"], ["sale","#f2fbff","#85bfc6"], ["sale_full","#fff6da","#dca751"],
		["synergy_active","#ffedba","#d29f34"], ["synergy_reached","#aff0ed","#81cfd3"], ["synergy_locked","#eefbff","#f8feff"]
	]:
		var skin := _box(Color(item[1]), Color(item[2]),0,5)
		if item[0] in ["selected","swap","recall","hover","sale_full","enemy_range"]:
			skin.set_border_width_all(2)
		_styles[item[0]] = skin
	for y in SHOP.BOARD_SIZE:
		for x in SHOP.BOARD_SIZE:
			var cell := Vector2i(x,y)
			var enemy := y >= SHOP.DEPLOY_ROWS
			var top := (145 if enemy else 473) + (9-y if enemy else 4-y)*55
			var slot := STYLE.slot(_shell,Rect2(30+x*92.3,top,87.3,50),_on_cell_pressed.bind(cell))
			slot.disabled = enemy
			if enemy:
				slot.mouse_default_cursor_shape = Control.CURSOR_HELP
			slot.mouse_entered.connect(_hover_board_slot.bind(cell))
			slot.mouse_exited.connect(_leave_hover)
			_board_buttons[cell] = slot
	for i in _shop.get_bench_capacity():
		var slot := STYLE.slot(_shell,Rect2(30+i*115.75,814,107.75,84),_on_bench_pressed.bind(i),true)
		slot.mouse_entered.connect(_hover_bench_slot.bind(i))
		slot.mouse_exited.connect(_leave_hover)
		_bench_buttons.append(slot)
	var side := Control.new()
	GLASS.place(_shell,side,Rect2(1001,110,425,831))
	STYLE.mark(side,"diamond",0,2,26)
	STYLE.title(side,"上阵羁绊",36,-3,244,37,24)
	_synergy_list = HBoxContainer.new()
	GLASS.place(side,_synergy_list,Rect2(0,41,425,335))
	_synergy_list.add_theme_constant_override("separation",17)
	for column in 2:
		var group := VBoxContainer.new()
		group.custom_minimum_size.x = 154 if column == 0 else 254
		group.add_theme_constant_override("separation",5)
		_synergy_list.add_child(group)
		_caption(group,"职业" if column == 0 else "阵营").add_theme_color_override("font_color",STYLE.SUB)
		for id in (CATALOG.CLASS_IDS if column == 0 else CATALOG.FACTION_IDS):
			_build_synergy_row(group,id)
	STYLE.line(side,Rect2(0,386,425,1))
	STYLE.mark(side,"team",0,407,26)
	STYLE.title(side,"推荐阵容",36,401,225,38,24)
	_lineup_status = STYLE.title(side,"",274,401,151,38,16,STYLE.SUB,true)
	_lineup_scroll = ScrollContainer.new()
	GLASS.place(side,_lineup_scroll,Rect2(0,447,425,296))
	_lineup_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_lineup_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_lineup_cards = VBoxContainer.new()
	_lineup_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lineup_cards.add_theme_constant_override("separation",12)
	_lineup_scroll.add_child(_lineup_cards)
	STYLE.line(side,Rect2(0,767,425,1))
	_sale_info = STYLE.title(side,"",0,779,247,29,18)
	_sell_recommended = Button.new()
	GLASS.place(side,_sell_recommended,Rect2(0,805,256,28))
	_sell_recommended.mouse_filter = Control.MOUSE_FILTER_STOP
	_sell_recommended.focus_mode = Control.FOCUS_NONE
	_sell_recommended.flat = true
	_sell_recommended.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_sell_recommended.add_theme_font_size_override("font_size",15)
	for key in ["font_color","font_hover_color","font_pressed_color","font_disabled_color"]:
		_sell_recommended.add_theme_color_override(key,STYLE.SUB)
	for key in ["normal","hover","pressed","disabled"]:
		_sell_recommended.add_theme_stylebox_override(key,StyleBoxEmpty.new())
	_sell_recommended.pressed.connect(_on_sell_recommended)
	_sell = STYLE.button(side,"出售",Rect2(266,783,159,47),_on_sell,"sale")
	_coin = STYLE.mark(_sell,"coin",14,12,23,STYLE.FOE)
	_build_tooltip(side,theme)
	_build_synergy_tooltip(theme)
	_screen.resized.connect(_layout)
	_layout()


func _locked() -> bool:
	return _shop.battle_roster_locked or (_day_phase != null and _day_phase.get_phase() == DAY_PHASE.Phase.BATTLE)


func _busy(id: int) -> bool:
	return is_instance_valid(_residents) and (_residents.is_h_performance_borrowed(id) or _residents.is_spa_recovery_borrowed(id))


func _on_cell_pressed(cell: Vector2i) -> void:
	if _pending_sale:
		_select(0)
	if _locked() or cell.y >= SHOP.DEPLOY_ROWS:
		return
	var target := _shop.get_board_unit(cell.x,cell.y)
	var selected := _selection()
	if selected.is_empty() or target.get("instance_id") == _selected_id:
		_select(0 if selected or not target else int(target.instance_id))
		return
	var unit: Dictionary = selected.unit
	if selected.has("bench_index"):
		_apply(_shop.deploy_from_bench(selected.bench_index,cell.x,cell.y))
	else:
		_apply(_shop.move_board_unit(unit.x,unit.y,cell.x,cell.y))


func _on_bench_pressed(index: int) -> void:
	if _pending_sale:
		_select(0)
	if _locked() or index < 0 or index >= _shop.get_bench_capacity():
		return
	var chosen := _selection()
	if chosen and not chosen.has("bench_index"):
		if index == _shop.bench.size():
			_on_recall()
		elif index < _shop.bench.size():
			_apply(_shop.deploy_from_bench(index,chosen.unit.x,chosen.unit.y))
		return
	if index < _shop.bench.size():
		var id := int(_shop.bench[index].instance_id)
		_select(0 if _selected_id == id else id)


func _on_advance_phase() -> void:
	if not _day_phase or not _day_phase.can_advance_phase():
		return
	if _day_phase.get_phase() in [DAY_PHASE.Phase.BATTLE_PREP,DAY_PHASE.Phase.BATTLE]:
		set_open(false)
	_day_phase.advance_phase(_shop)


func _on_phase_changed(_old_phase: int, new_phase: int, _day_index: int) -> void:
	_pending_sale.clear()
	_lineup_roster = []
	if new_phase == DAY_PHASE.Phase.BATTLE:
		set_open(false)
	else:
		_render()


func _on_buy_exp() -> void:
	if not _locked():
		_apply(_shop.buy_exp())


func _on_recall() -> void:
	var selected := _selection()
	if _locked() or selected.is_empty() or selected.has("bench_index"):
		return
	var unit: Dictionary = selected.unit
	_apply(_shop.recall_to_bench(unit.x,unit.y))


func _sale_key(selected: Dictionary) -> Array:
	if not selected:
		return []
	return [_selected_id,selected.get("bench_index",-1),_shop.get_sell_refund(selected.unit),_shop.lineup_snapshot()]


func _on_sell() -> void:
	var selected := _selection()
	if not is_open() or not selected or _locked() or _busy(_selected_id):
		return
	var key := _sale_key(selected)
	if key != _pending_sale:
		_pending_sale = key
		_render()
		return
	var name_text: String = _shop.get_unit_config(selected.unit.char_id).display_name
	_pending_sale.clear()
	var result := _shop.sell_bench_unit(selected.bench_index) if selected.has("bench_index") else _shop.sell_board_unit(selected.unit.x,selected.unit.y)
	_apply(result)
	if result.ok:
		_notice.text = "已出售 %s · 返还 %dG" % [name_text,result.gold_refunded]


func _on_sell_recommended() -> void:
	if not is_open() or _sell_recommended.disabled or _locked():
		return
	var candidates := get_bench_sell_recommendations()
	if candidates and candidates[0].instance_id == _recommended_sell_id:
		_select(_recommended_sell_id)
	else:
		_render()


func _select(id: int) -> void:
	_pending_sale.clear()
	_selected_id = id
	_notice.text = ""
	_render()


func _selection() -> Dictionary:
	if _selected_id == 0:
		return {}
	for unit in _shop.board:
		if unit.instance_id == _selected_id:
			return {"unit": unit}
	for i in _shop.bench.size():
		if _shop.bench[i].instance_id == _selected_id:
			return {"unit": _shop.bench[i], "bench_index": i}
	return {}


func _apply(result: Dictionary) -> void:
	_notice.text = ""
	if result.ok:
		_select(0)
		return
	match result.reason:
		&"invalid_cell": _notice.text = "只能部署到我方半场"
		&"board_full": _notice.text = "上阵人数已达人口上限"
		&"battle_roster_locked": _notice.text = "战斗期间阵容已锁定"
		&"bench_full": _notice.text = "备战席已满，请先腾出一格"
		&"not_enough_gold": _notice.text = "金币不足"
		&"max_level": _notice.text = "人口已满级"
		_: _notice.text = "该棋子当前不可操作"


func _render() -> void:
	if not is_open():
		return
	var selected := _selection()
	if selected.is_empty():
		_selected_id = 0
	var chosen: Dictionary = selected.get("unit", {})
	_render_stats(chosen)
	_render_enemy_traits()
	_synergies = _shop.get_board_synergies()
	_render_sell_recommendations(_rank_bench_sales(_synergies))
	_render_bench()
	_render_synergies(CATALOG.CLASS_IDS, _synergies.class_counts, _synergies.classes)
	_render_synergies(CATALOG.FACTION_IDS, _synergies.faction_counts, _synergies.factions)
	_render_synergy_tooltip()
	_render_lineup_recommendations()
	_render_tooltip()

func _render_stats(chosen: Dictionary) -> void:
	var read_only := _locked()
	var on_field := chosen.has("x")
	var short_name := ""
	if chosen:
		short_name = "%s  %s" % [_shop.get_unit_config(chosen.char_id).display_name,_stars(chosen)]
	if _pending_sale and _pending_sale != _sale_key(_selection()):
		_pending_sale.clear()
	_stats.text = "上阵　%d / %d" % [_shop.board.size(),_shop.level] + ("　·　战斗中，只读" if read_only else "")
	_bench_title.text = "备战席　%d / %d" % [_shop.bench.size(),_shop.get_bench_capacity()]
	_buy_exp.text = "买经验　%dG" % _shop.get_exp_price() if _shop.get_exp_to_next() else "已满级"
	_buy_exp.disabled = read_only or not _shop.get_exp_to_next()
	_buy_exp.modulate.a = 0.55 if _buy_exp.disabled else 1.0
	_hint.text = "斜线为普攻范围" if on_field else "选择备战席棋子，再点我方格子上阵"
	_bench_hint.text = "点击棋子选中，再点一次取消"
	_notice.text = "满员时仍可互换棋子"
	if on_field:
		_bench_hint.text = "点击「下阵」回到备战席，点棋子互换" if _shop.bench.size() < _shop.get_bench_capacity() else "备战席已满，点棋子直接互换"
	if chosen:
		_notice.text = "◆  已选　%s　│　%s" % [short_name,"点我方棋格移动或换位，再点自己取消" if on_field else "点我方棋格上阵或互换"]
	if read_only:
		_hint.text = "悬停查看棋子详情"
		_bench_hint.text = "战斗期间阵容已锁定"
		_notice.text = "仅查看阵容 · 关闭面板后可操作战斗"
	_sale_info.text = short_name if chosen else "未选择棋子"
	_sell.disabled = read_only or not chosen or _busy(_selected_id)
	_sell.modulate.a = 0.52 if _sell.disabled else 1.0
	_sell.text = (("确认出售" if _pending_sale else "　  出售") + " +%dG" % _shop.get_sell_refund(chosen)) if chosen else "出售"
	_coin.visible = chosen.size() > 0 and not _pending_sale
	if _pending_sale:
		_notice.text = "确认出售 %s？选择其他棋子或点击空白棋格取消。" % short_name


func _render_enemy_traits() -> void:
	if _view.is_enemy_intel_hidden():
		_enemy_traits.show()
		_enemy_traits.text = "11:00 敌方降临后揭晓"
		return
	var wave := _view.get_enemy_wave()
	_enemy_traits.visible = not wave.is_empty()
	var synergy := _shop.compute_active_synergies(wave)
	var labels := PackedStringArray()
	for tiers: Dictionary in [synergy.classes, synergy.factions]:
		for id: String in tiers:
			var config := _shop.get_synergy_config(id)
			labels.append("%s ×%d" % [config.get("name", id), int(tiers[id].count)])
	_enemy_traits.text = "今日敌方羁绊  " + ("暂无激活" if labels.is_empty() else "  ·  ".join(labels))


func _scout_board_cell() -> Vector2i:
	if _hover_cell.y >= SHOP.DEPLOY_ROWS and not _view.get_enemy_unit(_hover_cell).is_empty():
		return _hover_cell
	var unit: Dictionary = _selection().get("unit", {})
	return Vector2i(unit.x, unit.y) if unit.has("x") else NO_CELL


func _update_inspection() -> void:
	var cell := _scout_board_cell()
	_view.set_inspection(cell, cell.y < SHOP.DEPLOY_ROWS)
	_render_grid(cell, _view.get_inspection_range(cell))


func _paint(slot: STYLE.Slot, style: String, unit: Dictionary, badge := "") -> void:
	slot.rarity = 0
	slot.caption = ""
	slot.role = ""
	slot.badge = badge
	slot.selected = style == "selected"
	slot.range_hint = style in ["range","enemy_range"]
	slot.tooltip_text = ""
	if unit:
		var data := _shop.get_unit_config(unit.char_id)
		slot.rarity = int(data.cost)
		slot.caption = data.display_name
		slot.role = _stars(unit) + "  " + (("%dG" % data.cost) if slot.bench else data.class_name)
		if not slot.bench:
			slot.tooltip_text = "只读侦察" if slot.disabled else _deployment_status(unit)
	for state in ["normal","disabled"]:
		slot.add_theme_stylebox_override(state,_styles[style])
	for state in ["pressed","hover","hover_pressed"]:
		slot.add_theme_stylebox_override(state,_styles[style] if slot.selected else _styles.hover)
	slot.queue_redraw()


func _render_grid(chosen: Vector2i, ranges: Array[Vector2i]) -> void:
	for cell: Vector2i in _board_buttons:
		var enemy := cell.y >= SHOP.DEPLOY_ROWS
		var unit := _view.get_enemy_unit(cell) if enemy else _shop.get_board_unit(cell.x,cell.y)
		var style := ("enemy" if enemy else "available") if not unit else ("enemy_unit" if enemy else "occupied")
		if cell == chosen:
			style = "selected"
		elif cell in ranges:
			style = "enemy_range" if unit else "range"
		_paint(_board_buttons[cell],style,unit)


func _deployment_status(unit: Dictionary) -> String:
	if _day_phase == null or _day_phase.is_plan_projection_phase():
		return "计划投影中"
	if _view.is_plan_visible_for(int(unit.instance_id)):
		return "棋子正在前往"
	return "棋子已就位"


func get_bench_sell_recommendations() -> Array[Dictionary]:
	if _shop == null or _shop.board.is_empty():
		return []
	return _rank_bench_sales(_shop.get_board_synergies())


func _rank_bench_sales(synergies: Dictionary) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	if _shop.board.is_empty() or _shop.bench.is_empty():
		return candidates
	var owned := {}
	for unit in _shop.board + _shop.bench:
		owned[unit.char_id] = int(owned.get(unit.char_id, 0)) + 1
	for index in _shop.bench.size():
		var unit := _shop.bench[index]
		var id := int(unit.instance_id)
		if int(unit.star) != 1 or int(owned[unit.char_id]) > 1:
			continue
		if is_instance_valid(_residents) and _residents.is_h_performance_borrowed(id):
			continue
		var data := _shop.get_unit_config(String(unit.char_id))
		var faction_count := int(synergies.faction_counts.get(data.faction_id, 0))
		var class_count := int(synergies.class_counts.get(data.class_id, 0))
		if _trait_can_progress(data.faction_id, faction_count) or _trait_can_progress(data.class_id, class_count):
			continue
		var unrelated := faction_count == 0 and class_count == 0
		candidates.append({
			"instance_id": id, "bench_index": index, "name": data.display_name, "cost": int(data.cost),
			"refund": _shop.get_sell_refund(unit), "priority": 0 if unrelated else 1,
			"reason": ("与场上羁绊无关" if unrelated else "关联羁绊已满档") + " · 1★ 原价返还",
		})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.priority != b.priority:
			return a.priority < b.priority
		if a.cost != b.cost:
			return a.cost < b.cost
		return a.bench_index < b.bench_index)
	return candidates


func _trait_can_progress(trait_id: String, count: int) -> bool:
	return count > 0 and count < int(_shop.get_synergy_config(trait_id).tiers.back().count)


func _render_sell_recommendations(candidates: Array[Dictionary]) -> void:
	_sale_by_id.clear()
	for rank in candidates.size():
		var candidate := candidates[rank]
		candidate["rank"] = rank
		_sale_by_id[candidate.instance_id] = candidate
	_recommended_sell_id = 0
	_sell_recommended.disabled = true
	_sell_recommended.text = "选中我方棋子后可出售"
	if _selected_id:
		_sell_recommended.text = "再次点击确认" if _pending_sale else "点击后需确认"
		if _busy(_selected_id):
			_sell_recommended.text = "棋子正在参与活动"
	elif candidates and not _locked():
		var best := candidates[0]
		_recommended_sell_id = best.instance_id
		_sell_recommended.text = "可售推荐：%s +%dG" % [best.name,best.refund]
		_sell_recommended.disabled = false
	if _locked():
		_sell_recommended.text = "战斗中不可出售"


func _render_bench() -> void:
	var chosen := _selection()
	var target: bool = not chosen.is_empty() and not chosen.has("bench_index") and not _locked()
	for i in _bench_buttons.size():
		var slot := _bench_buttons[i]
		var live := i < _shop.bench.size()
		var recall: bool = target and i == _shop.bench.size()
		slot.disabled = not live and not recall
		if not live:
			_paint(slot,"recall" if recall else "empty",{},"下阵" if recall else "")
			continue
		var unit := _shop.bench[i]
		var sale: Dictionary = _sale_by_id.get(unit.instance_id,{})
		var marked := not sale.is_empty() and int(sale.rank) < 2
		var style := "occupied"
		var badge := ""
		if unit.instance_id == _selected_id:
			style = "selected"
		elif target:
			style = "swap"
			badge = "⇄ 互换"
		elif marked and not _locked():
			style = "sale_full" if _shop.bench.size() == _shop.get_bench_capacity() else "sale"
			badge = "可售"
		_paint(slot,style,unit,badge)


func format_unit_tooltip(unit_row: Dictionary) -> Dictionary:
	if _shop == null or unit_row.is_empty():
		return {}
	var id := str(unit_row.get("char_id", ""))
	var unit := _shop.get_unit_config(id)
	if unit.is_empty():
		return {}
	var star := int(unit_row.get("star", unit_row.get("stars", 1)))
	var instance_id := int(unit_row.get("instance_id", 0))
	var enemy := instance_id < 0
	var stats := _view.get_enemy_stats(instance_id) if enemy else ENGINE.scaled_stats(unit, star)
	if stats.is_empty():
		return {}
	var skill := _shop.get_unit_skill(id)
	var tooltip := {"name": unit.display_name, "stars": "★".repeat(star), "cost": int(unit.cost),
		"enemy": enemy,
		"synergies": "%s · %s" % [unit.faction_name, unit["class_name"]],
		"stats": stats, "skill_name": unit.skill_name, "description": skill.get("description", unit.skill_summary)}
	if not enemy:
		tooltip.refund = _shop.get_sell_refund({"char_id": id, "star": star})
	var sale: Dictionary = _sale_by_id.get(instance_id, {})
	if not sale.is_empty():
		tooltip["sell_recommendation"] = "推荐出售  %s · 返还 %dG" % [sale.reason, sale.refund]
	return tooltip


func preview_hover_cell(cell: Vector2i) -> void:
	_hover_pinned = cell != NO_CELL
	_hover_cell = cell
	_hover_bench = -1
	_render_tooltip()


func _hover_board_slot(cell: Vector2i) -> void:
	if not _hover_pinned:
		_hover_cell = cell
		_hover_bench = -1
		_render_tooltip()


func _hover_bench_slot(index: int) -> void:
	if not _hover_pinned:
		_hover_cell = NO_CELL
		_hover_bench = index
		_render_tooltip()


func _leave_hover() -> void:
	if not _hover_pinned:
		_clear_hover()


func _clear_hover() -> void:
	_hover_pinned = false
	_hover_cell = NO_CELL
	_hover_bench = -1
	_tooltip.hide()
	if is_open():
		_update_inspection()


func _build_tooltip(side: Control, theme: Theme) -> void:
	# Keep inspection out of the centered layout: enter/exit must not move its trigger.
	_tooltip_anchor = side
	_tooltip = PanelContainer.new()
	_tooltip.theme = theme
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.add_theme_stylebox_override("panel", _box(Color("#edfbff"), Color("#62bfcf"), 11, 8))
	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.add_child(layout)
	_tooltip_title = _caption(layout, "")
	_tooltip_body = _caption(layout, "")
	for label in [_tooltip_title, _tooltip_body]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tooltip_title.add_theme_font_size_override("font_size", 19)
	_tooltip_body.add_theme_font_size_override("font_size", 15)
	_screen.add_child(_tooltip)
	_tooltip.hide()
	_tooltip.resized.connect(_position_unit_tooltip)
	_screen.resized.connect(_position_unit_tooltip.call_deferred)
	_tooltip_anchor.resized.connect(_position_unit_tooltip.call_deferred)


func _position_unit_tooltip() -> void:
	if not is_open() or not _tooltip.visible:
		return
	var anchor := _tooltip_anchor.get_global_rect()
	var available := _screen.size
	var local_anchor := anchor.position - _screen.global_position
	_tooltip.custom_minimum_size.x = minf(anchor.size.x, maxf(0.0, available.x - 20.0))
	var bounds := available - _tooltip.size - Vector2(10.0, 10.0)
	_tooltip.position = Vector2(
		clampf(local_anchor.x, 10.0, maxf(10.0, bounds.x)),
		clampf(local_anchor.y + anchor.size.y - _tooltip.size.y, 10.0, maxf(10.0, bounds.y))
	)


func _render_tooltip() -> void:
	if not is_open():
		_tooltip.hide()
		return
	_update_inspection()
	var row := _view.get_enemy_unit(_hover_cell) if _hover_cell.y >= SHOP.DEPLOY_ROWS else _shop.get_board_unit(_hover_cell.x, _hover_cell.y)
	if _hover_bench >= 0 and _hover_bench < _shop.bench.size():
		row = _shop.bench[_hover_bench]
	var data := format_unit_tooltip(row)
	if data.is_empty():
		_tooltip.hide()
		return
	var stats: Dictionary = data.stats
	_tooltip_title.text = "%s  %s" % [data.name, data.stars]
	_tooltip_title.add_theme_color_override("font_color", HUD.INK)
	var heading := "敌方 · 只读侦察" if data.enemy else "买入 %dG  |  出售 +%dG" % [data.cost, data.refund]
	_tooltip_body.text = heading + ("\n%s\nHP %.0f  ·  护盾 %.0f  ·  攻击 %.1f\n法强 %.0f%%  ·  射程 %d  ·  移速 %d\n闪避 %.0f%%  ·  减伤 %.0f%%\n首发 / 循环 CD %d / %d\n%s\n%s" % [
		data.synergies, stats.max_hp, stats.shield, stats.atk, stats.ap * 100.0,
		stats.range, stats.move, stats.dodge * 100.0, stats.reduction * 100.0,
		stats.cd, stats.loop_cd, data.skill_name, data.description,
	])
	if data.has("sell_recommendation"):
		_tooltip_body.text += "\n" + data.sell_recommendation
	_tooltip.show()
	_tooltip.reset_size()
	_position_unit_tooltip()


func _build_synergy_row(parent: VBoxContainer, id: String) -> void:
	var config := _shop.get_synergy_config(id)
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 33
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_HELP
	row.mouse_entered.connect(_enter_synergy.bind(id))
	row.mouse_exited.connect(_leave_synergy.bind(id))
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)

	var title := _caption(row, config.name)
	title.add_theme_font_size_override("font_size", 15)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var chips: Array[Dictionary] = []
	for tier in config.tiers:
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.custom_minimum_size.x = 36
		row.add_child(chip)
		var count := _caption(chip, "")
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count.add_theme_font_size_override("font_size", 14)
		chips.append({"panel": chip, "label": count, "threshold": int(tier.count)})
	_synergy_rows[id] = {"row": row, "title": title, "chips": chips, "config": config}


func _render_synergies(ids: Array, counts: Dictionary, active: Dictionary) -> void:
	for id in ids:
		var row: Dictionary = _synergy_rows[id]
		var count := int(counts.get(id, 0))
		var active_tier: int = active.get(id, {}).get("count", 0)
		row.title.add_theme_color_override("font_color", HUD.INK if count > 0 else SYNERGY_LOCKED)
		for chip in row.chips:
			var threshold: int = chip.threshold
			var color := SYNERGY_LOCKED
			var style: StyleBoxFlat = _styles.synergy_locked
			if count > 0 and active_tier == 0 and chip == row.chips[0]:
				style = _styles.synergy_reached
				color = SYNERGY_REACHED
			elif threshold == active_tier:
				color = SYNERGY_ACTIVE
				style = _styles.synergy_active
			elif threshold < active_tier:
				color = SYNERGY_REACHED
				style = _styles.synergy_reached
			chip.label.text = "%d/%d" % [count, threshold]
			chip.label.add_theme_color_override("font_color", color)
			chip.panel.add_theme_stylebox_override("panel", style)


func _use_plan(plan: Dictionary) -> void:
	if not is_open() or _locked():
		return
	var result := _shop.apply_lineup(plan)
	_apply(result)
	if result.ok:
		_notice.text = "布阵完成　·　" + "、".join(plan.gained)
	elif result.reason == &"stale_lineup":
		_render()
		_notice.text = "阵容已变化，请重新选择"


func _render_lineup_recommendations() -> void:
	var key := _shop.lineup_snapshot()
	key.append(_locked())
	if key == _lineup_roster:
		return
	_lineup_roster = key
	for child in _lineup_cards.get_children():
		_lineup_cards.remove_child(child)
		child.queue_free()
	_lineup_scroll.scroll_vertical = 0
	var plans := _lineup_advisor.recommend(_shop,_synergies)
	_lineup_status.text = "%d 套方案" % plans.size() if plans else ""
	if not plans:
		var empty := Control.new()
		empty.custom_minimum_size.y = 145
		_lineup_cards.add_child(empty)
		GLASS.sheet(empty,Rect2(0,0,425,145),GLASS.CLEAR,16)
		GLASS.label(empty,"现有棋子暂时无法激活或提升羁绊。",Rect2(0,0,425,145),18,true,STYLE.SUB)
		return
	for plan in plans:
		var card := PanelContainer.new()
		var skin := _box(Color.TRANSPARENT,Color.TRANSPARENT,0,0)
		card.add_theme_stylebox_override("panel",skin)
		var paper := GLASS.hud_surface(card,18)
		paper.set_shader_parameter("frost",0.0)
		paper.set_shader_parameter("top_tint",Color("#f7ffff"))
		paper.set_shader_parameter("low_tint",Color("#e2f9faf0"))
		_lineup_cards.add_child(card)
		var inset := MarginContainer.new()
		for edge in ["left","right","top","bottom"]:
			inset.add_theme_constant_override("margin_"+edge,17)
		card.add_child(inset)
		var list := VBoxContainer.new()
		list.add_theme_constant_override("separation",15)
		inset.add_child(list)
		for change: Dictionary in plan.improvements:
			var heading := "%s　%d → %d" % [change.name,change.before,change.after]
			var effect := "%s %d 人档" % [change.action,change.tier.count]
			if heading.length() < 13:
				var bar := HBoxContainer.new()
				list.add_child(bar)
				_caption(bar,heading).add_theme_font_size_override("font_size",21)
				var gain := _caption(bar,effect)
				gain.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				gain.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				gain.add_theme_color_override("font_color",STYLE.TEAL)
				gain.add_theme_font_size_override("font_size",20)
			else:
				_lineup_line(list,heading+"　"+effect,STYLE.TEAL,19)
			var description := SYNERGY_TEXT.describe(change.tier)
			var effects: Dictionary = change.tier.get("combat",{})
			if effects.size() == 1 and effects.has("ap_add"):
				description = "全队法强 +%d%%" % roundi(float(effects.ap_add)*100.0)
			_lineup_line(list,description,STYLE.SUB,18)
		var moves := "上阵　"+"、".join(plan.incoming)
		if plan.outgoing:
			moves += "　⇄　下阵　"+"、".join(plan.outgoing)
		_lineup_line(list,moves,HUD.INK,18)

		if plan.lost:
			_lineup_line(list,"、".join(plan.lost),STYLE.FOE,17)
		var area := Control.new()
		area.custom_minimum_size.y = 52
		list.add_child(area)
		var apply := STYLE.button(area,"一键布阵",Rect2(0,0,370,51),_use_plan.bind(plan),"apply")
		apply.name = "ApplyLineup"
		apply.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		apply.disabled = _locked()
		if apply.disabled:
			apply.text = "战斗中只读"
			apply.modulate.a = 0.6
		else:
			STYLE.mark(apply,"wand",105,14,24,STYLE.TEAL)
	_lineup_line(_lineup_cards,"仅使用已有棋子，不购买、不出售",STYLE.SUB,16)


func _lineup_line(parent: Container, text: String, color: Color, pixels: int) -> void:
	var label := _caption(parent,text)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color",color)
	label.add_theme_font_size_override("font_size",pixels)


func _build_synergy_tooltip(theme: Theme) -> void:
	_synergy_tooltip = PanelContainer.new()
	_synergy_tooltip.theme = theme
	_synergy_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_synergy_tooltip.add_theme_stylebox_override("panel", _box(Color("#edfbff"), Color("#62bfcf"), 11, 8))
	_screen.add_child(_synergy_tooltip)
	_synergy_tooltip.hide()
	_synergy_tooltip.resized.connect(_position_synergy_tooltip)
	_screen.resized.connect(_position_synergy_tooltip.call_deferred)

	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.custom_minimum_size.x = 360
	layout.add_theme_constant_override("separation", 6)
	_synergy_tooltip.add_child(layout)
	_synergy_tooltip_title = _caption(layout, "")
	_synergy_tooltip_title.add_theme_font_size_override("font_size", 19)
	_synergy_tooltip_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_synergy_tooltip_status = _caption(layout, "")
	_synergy_tooltip_status.add_theme_font_size_override("font_size", 14)
	_synergy_tooltip_status.add_theme_color_override("font_color", STYLE.SUB)
	_synergy_tooltip_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 2:
		var tier_panel := PanelContainer.new()
		tier_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(tier_panel)
		var tier_layout := VBoxContainer.new()
		tier_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tier_panel.add_child(tier_layout)
		var heading := _caption(tier_layout, "")
		var body := _caption(tier_layout, "")
		for label in [heading, body]:
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.add_theme_font_size_override("font_size", 15)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_synergy_tooltip_tiers.append({"panel": tier_panel, "heading": heading, "body": body})


func _enter_synergy(id: String) -> void:
	_hover_synergy = id
	_render_synergy_tooltip()


func _leave_synergy(id: String) -> void:
	if _hover_synergy == id:
		_hover_synergy = ""
		_synergy_tooltip.hide()


func _render_synergy_tooltip() -> void:
	if _hover_synergy.is_empty():
		return
	var config: Dictionary = _synergy_rows[_hover_synergy].config
	var is_class := _hover_synergy in CATALOG.CLASS_IDS
	var counts: Dictionary = _synergies.class_counts if is_class else _synergies.faction_counts
	var active: Dictionary = _synergies.classes if is_class else _synergies.factions
	var count := int(counts.get(_hover_synergy, 0))
	var active_tier: int = active.get(_hover_synergy, {}).get("count", 0)
	_synergy_tooltip_title.text = config.name
	var scope := "职业" if is_class else "阵营"
	_synergy_tooltip_status.text = "%s · 已上阵 %d 名 · 按最高达成档位生效" % [scope, count]
	for i in config.tiers.size():
		var tier: Dictionary = config.tiers[i]
		var threshold := int(tier.count)
		var display := _synergy_tooltip_tiers[i]
		var status := "还差 %d 名" % (threshold - count)
		var color := SYNERGY_LOCKED
		var style: StyleBoxFlat = _styles.synergy_locked
		if threshold == active_tier:
			status = "生效中"
			color = SYNERGY_ACTIVE
			style = _styles.synergy_active
		elif threshold < active_tier:
			status = "已达成 · 高档生效"
			color = SYNERGY_REACHED
			style = _styles.synergy_reached
		display.heading.text = "%d 名档  ·  %s" % [threshold, status]
		display.body.text = SYNERGY_TEXT.describe(tier)
		display.panel.add_theme_stylebox_override("panel", style)
		display.heading.add_theme_color_override("font_color", color)
		display.body.add_theme_color_override("font_color", color)
	_synergy_tooltip.reset_size()
	_synergy_tooltip.show()
	_position_synergy_tooltip()


func _position_synergy_tooltip() -> void:
	if _hover_synergy.is_empty() or not _synergy_tooltip.visible:
		return
	var row: Control = _synergy_rows[_hover_synergy].row
	var anchor := _synergy_list.get_global_rect()
	var bounds := _screen.size - _synergy_tooltip.size - Vector2(10, 10)
	var x := anchor.end.x - _screen.global_position.x + 10
	if x > bounds.x:
		x = anchor.position.x - _screen.global_position.x - _synergy_tooltip.size.x - 10
	var y := row.global_position.y - _screen.global_position.y
	_synergy_tooltip.position = Vector2(
		clampf(x, 10.0, maxf(10.0, bounds.x)),
		clampf(y, 10.0, maxf(10.0, bounds.y))
	)


func _stars(unit: Dictionary) -> String:
	return "★".repeat(int(unit.star))


func _box(background: Color, border: Color, padding := 3, radius := 5) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style




func _caption(parent: Container, text: String) -> Label:
	var label := Label.new()
	label.text = text
	parent.add_child(label)
	return label
