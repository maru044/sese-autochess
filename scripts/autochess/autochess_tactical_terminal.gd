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
const SYNERGY_ACTIVE := Color("#ffd58d")
const SYNERGY_REACHED := Color("#a6c9cf")
const SYNERGY_LOCKED := Color("#96a4b4")

class BoardSlot extends Button:
	func _get_tooltip(_at_position: Vector2) -> String:
		return ""


var _shop: SHOP
var _view: BOARD_VIEW
var _player: PLAYER
var _day_phase: DAY_PHASE
var _residents: RESIDENTS
var _selected_id := 0
var _screen: ColorRect
var _stats: Label
var _enemy_traits: Label
var _difficulty_row: HBoxContainer
var _difficulty: OptionButton
var _difficulty_source: RefCounted
var _notice: Label
var _buy_exp: Button
var _recall: Button
var _sell: Button
var _sell_recommended: Button
var _recommended_sell_id := 0
var _sale_by_id: Dictionary = {}
var _phase_next: Button
var _tooltip: PanelContainer
var _tooltip_anchor: VBoxContainer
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


func _build_ui() -> void:
	_screen = ColorRect.new()
	_screen.color = Color("#0d14248c")
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color("#172335f5"), Color("#466079"), 16, 12))
	center.add_child(panel)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 18
	panel.theme = theme
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 9)
	panel.add_child(layout)
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 10)
	layout.add_child(toolbar)
	_stats = Label.new()
	_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(_stats)
	_buy_exp = _button(toolbar, "升本", Vector2(120, 38), _on_buy_exp)
	if _day_phase != null:
		_phase_next = _button(toolbar, "下一时段 →", Vector2(136, 38), _on_advance_phase)
	_button(toolbar, "关闭 Tab", Vector2(100, 38), set_open.bind(false))

	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 17)
	layout.add_child(content)
	var battlefield := VBoxContainer.new()
	battlefield.add_theme_constant_override("separation", 4)
	content.add_child(battlefield)
	_styles["enemy"] = _box(Color("#261c2b"), Color("#553848"))
	for i in CATALOG.RARITY_COLORS.size():
		var tint: Color = CATALOG.RARITY_COLORS[i]
		_styles["enemy_%d" % (i + 1)] = _box(Color("#613041"), tint)
		_styles["enemy_range_%d" % (i + 1)] = _box(Color("#7f4760"), tint)
		var scouted := _box(Color("#8b3d52"), tint)
		scouted.set_border_width_all(2)
		_styles["enemy_scout_%d" % (i + 1)] = scouted
	_styles["available"] = _box(Color("#233c4b"), Color("#406071"))
	_styles["occupied"] = _box(Color("#24566d"), Color("#588da2"))
	_styles["range"] = _box(Color("#653e57"), Color("#a56b85"))
	_styles["selected"] = _box(Color("#725228"), Color("#efbe6a"))
	_styles["hover"] = _box(Color("#39647b"), Color("#8eafc1"))
	_styles["sale"] = _box(Color("#2c3334"), Color("#b9975e"))
	_styles["sale_full"] = _box(Color("#4c3b26"), Color("#f5be69"))
	_styles.sale_full.set_border_width_all(2)
	_styles["synergy_active"] = _box(Color("#432f20"), Color("#a57945"), 4)
	_styles["synergy_reached"] = _box(Color("#20373d"), Color("#4d747c"), 4)
	_styles["synergy_locked"] = _box(Color("#1c2735"), Color("#3e4f61"), 4)
	_build_half(battlefield, "敌方侦察 · 悬停查看", SHOP.BOARD_SIZE - 1, SHOP.DEPLOY_ROWS, true)
	_build_half(battlefield, "我方半场", SHOP.DEPLOY_ROWS - 1, 0, false)

	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 420
	content.add_child(side)
	_difficulty_row = HBoxContainer.new()
	side.add_child(_difficulty_row)
	_caption(_difficulty_row, "对手难度")
	_difficulty = OptionButton.new()
	_difficulty.name = "OpponentDifficulty"
	_difficulty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_difficulty.tooltip_text = "四档使用相同的属性和经济规则。所选策略在下次 11:00 敌方决策时生效。"
	_difficulty_row.add_child(_difficulty)
	_difficulty.item_selected.connect(_on_difficulty_selected)
	_difficulty_row.hide()
	_enemy_traits = _caption(side, "")
	_enemy_traits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_enemy_traits.add_theme_font_size_override("font_size", 15)
	_enemy_traits.add_theme_color_override("font_color", Color("#ffafbd"))
	_synergy_list = HBoxContainer.new()
	_synergy_list.add_theme_constant_override("separation", 18)
	side.add_child(_synergy_list)
	var classes := VBoxContainer.new()
	classes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_synergy_list.add_child(classes)
	var factions := VBoxContainer.new()
	factions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_synergy_list.add_child(factions)
	_caption(classes, "职业羁绊")
	for id in CATALOG.CLASS_IDS:
		_build_synergy_row(classes, id)
	_caption(factions, "阵营羁绊")
	for id in CATALOG.FACTION_IDS:
		_build_synergy_row(factions, id)
	_build_lineup_recommendations(side)
	_build_tooltip(side, theme)
	_build_synergy_tooltip(theme)
	var bench_margin := MarginContainer.new()
	bench_margin.add_theme_constant_override("margin_top", 5)
	battlefield.add_child(bench_margin)
	var reserve := VBoxContainer.new()
	reserve.add_theme_constant_override("separation", 9)
	bench_margin.add_child(reserve)
	_caption(reserve, "备战席")
	var bench := HBoxContainer.new()
	reserve.add_child(bench)
	for i in _shop.get_bench_capacity():
		var button := _button(bench, "", Vector2(98, 45), _on_bench_pressed.bind(i))
		button.add_theme_font_size_override("font_size", 15)
		button.add_theme_stylebox_override("hover", _styles.hover)
		button.mouse_entered.connect(_hover_bench_slot.bind(i))
		button.mouse_exited.connect(_leave_hover)
		_bench_buttons.append(button)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	reserve.add_child(actions)
	_recall = _button(actions, "撤回备战席", Vector2(145, 36), _on_recall)
	_sell = _button(actions, "出售", Vector2(105, 36), _on_sell)
	_sell_recommended = _button(actions, "暂无可售推荐", Vector2(218, 36), _on_sell_recommended)
	_sell_recommended.add_theme_color_override("font_color", SYNERGY_ACTIVE)
	_notice = _caption(actions, "")
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_color_override("font_color", Color("#ffd998"))
	_screen.hide()


func _build_half(parent: VBoxContainer, caption: String, first_row: int, last_row: int, enemy: bool) -> void:
	_caption(parent, caption)
	var grid := GridContainer.new()
	grid.columns = SHOP.BOARD_SIZE
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	parent.add_child(grid)
	for y in range(first_row, last_row - 1, -1):
		for x in SHOP.BOARD_SIZE:
			var cell := Vector2i(x, y)
			var button := _button(grid, "", Vector2(78, 46), _on_cell_pressed.bind(cell), BoardSlot.new())
			button.add_theme_font_size_override("font_size", 14)
			button.add_theme_stylebox_override("disabled", _styles.enemy)
			button.add_theme_stylebox_override("hover", _styles.hover)
			button.disabled = enemy
			button.mouse_entered.connect(_hover_board_slot.bind(cell))
			button.mouse_exited.connect(_leave_hover)
			_board_buttons[cell] = button


func _on_cell_pressed(cell: Vector2i) -> void:
	if cell.y >= SHOP.DEPLOY_ROWS:
		return
	var target := _shop.get_board_unit(cell.x, cell.y)
	var selected := _selection()
	if selected.is_empty():
		if not target.is_empty():
			_select(int(target.instance_id))
		return
	if target.get("instance_id") == _selected_id:
		_select(0)
		return
	var unit: Dictionary = selected.unit
	if selected.has("bench_index"):
		_apply(_shop.deploy_from_bench(selected.bench_index, cell.x, cell.y))
	else:
		_apply(_shop.move_board_unit(unit.x, unit.y, cell.x, cell.y))


func _on_bench_pressed(index: int) -> void:
	if index >= _shop.bench.size():
		return
	var id := int(_shop.bench[index].instance_id)
	_select(0 if _selected_id == id else id)


func _on_advance_phase() -> void:
	_notice.text = ""
	if not _day_phase.can_advance_phase():
		_notice.text = "请先完成当前战斗"
		return
	if _day_phase.get_phase() == DAY_PHASE.Phase.BATTLE_PREP or _day_phase.get_phase() == DAY_PHASE.Phase.BATTLE:
		set_open(false)
	_day_phase.advance_phase(_shop)


func _on_phase_changed(_old_phase: int, new_phase: int, _day_index: int) -> void:
	if new_phase == DAY_PHASE.Phase.BATTLE:
		set_open(false)
	else:
		_render()


func _on_buy_exp() -> void:
	_apply(_shop.buy_exp())


func _on_recall() -> void:
	var selected := _selection()
	if selected.is_empty() or selected.has("bench_index"):
		return
	var unit: Dictionary = selected.unit
	_apply(_shop.recall_to_bench(unit.x, unit.y))


func _on_sell() -> void:
	var selected := _selection()
	if selected.is_empty():
		return
	if selected.has("bench_index"):
		_apply(_shop.sell_bench_unit(selected.bench_index))
	else:
		var unit: Dictionary = selected.unit
		_apply(_shop.sell_board_unit(unit.x, unit.y))


func _on_sell_recommended() -> void:
	if not is_open() or _sell_recommended.disabled:
		return
	var candidates := get_bench_sell_recommendations()
	if candidates.is_empty() or candidates[0].instance_id != _recommended_sell_id:
		_render()
		_notice.text = "推荐已更新，请重新选择"
		return
	var candidate := candidates[0]
	var result := _shop.sell_bench_unit(candidate.bench_index)
	_apply(result)
	if result.ok:
		_notice.text = "已出售 %s · 返还 %dG" % [candidate.name, result.gold_refunded]


func _select(id: int) -> void:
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
	if _phase_next != null:
		_phase_next.disabled = not _day_phase.can_advance_phase()
	_synergies = _shop.get_board_synergies()
	_render_sell_recommendations(_rank_bench_sales(_synergies))
	_render_bench()
	_render_synergies(CATALOG.CLASS_IDS, _synergies.class_counts, _synergies.classes)
	_render_synergies(CATALOG.FACTION_IDS, _synergies.faction_counts, _synergies.factions)
	_render_synergy_tooltip()
	_render_lineup_recommendations()
	_render_tooltip()

func _render_stats(chosen: Dictionary) -> void:
	var next_exp := _shop.get_exp_to_next()
	var xp := "%d/%d EXP" % [_shop.exp, next_exp] if next_exp > 0 else "已满级"
	var day_text := "Day %d" % _shop.day
	if _day_phase != null:
		day_text += "  |  %s %s\n" % [_day_phase.get_clock_text(), _day_phase.get_phase_label()]
	else:
		day_text += "  |  "
	_stats.text = day_text + "Lv.%d (%s)  |  上阵 %d/%d  |  金币 %dG  |  免费刷新 %d" % [
		_shop.level, xp, _shop.board.size(), _shop.level, _shop.gold, _shop.free_refreshes,
	]
	_buy_exp.text = "升本 %dG" % _shop.get_exp_price()
	_buy_exp.disabled = next_exp == 0
	_recall.disabled = _shop.battle_roster_locked or not chosen.has("x")
	_sell.disabled = _shop.battle_roster_locked or chosen.is_empty()
	_sell.text = "出售 +%dG" % _shop.get_sell_refund(chosen) if not chosen.is_empty() else "出售"


func _on_difficulty_selected(index: int) -> void:
	if index < 0 or index >= _difficulty.item_count:
		return
	if _view.set_ai_difficulty(str(_difficulty.get_item_metadata(index))):
		_notice.text = "已更新敌方预览属性；阵容在下次 11:00 决策。"
		if _day_phase and _day_phase.get_phase() >= DAY_PHASE.Phase.BATTLE:
			_notice.text = "难度将在下一次决策和战斗生效。"
	_render()


func _render_difficulty() -> void:
	var ai = _view.get_ai_opponent()
	_difficulty_row.visible = ai != null
	if ai != _difficulty_source:
		_difficulty_source = ai
		_difficulty.clear()
		if ai:
			for entry: Dictionary in ai.list_difficulties():
				_difficulty.add_item(str(entry.get("name", entry.id)))
				var index := _difficulty.item_count - 1
				_difficulty.set_item_metadata(index, str(entry.id))
				_difficulty.get_popup().set_item_tooltip(index, str(entry.description))
	if ai:
		for index in _difficulty.item_count:
			if _difficulty.get_item_metadata(index) == ai.get_difficulty_id():
				_difficulty.select(index)
				break


func _render_enemy_traits() -> void:
	_render_difficulty()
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


func _render_grid(chosen: Vector2i, ranges: Array[Vector2i]) -> void:
	for cell in _board_buttons:
		var button: Button = _board_buttons[cell]
		if cell.y >= SHOP.DEPLOY_ROWS:
			_render_enemy_cell(button, cell, cell == chosen, cell in ranges)
			continue
		var unit := _shop.get_board_unit(cell.x, cell.y)
		var style: StyleBoxFlat = _styles.available
		if not unit.is_empty():
			var data := _shop.get_unit_config(String(unit.char_id))
			button.text = "%s\n%s %s" % [data.display_name, _stars(unit), data["class_name"]]
			button.tooltip_text = _deployment_status(unit)
			_apply_rarity(button, int(data.cost))
			style = _styles.occupied
		else:
			button.text = ""
			button.tooltip_text = ""
			_apply_rarity(button, 0)
		if cell == chosen:
			style = _styles.selected
		elif cell in ranges:
			style = _styles.range
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("disabled", _styles.range if cell in ranges else _styles.enemy)


func _render_enemy_cell(button: Button, cell: Vector2i, selected: bool, in_range: bool) -> void:
	var enemy := _view.get_enemy_unit(cell)
	var style: StyleBoxFlat = _styles.range if in_range else _styles.enemy
	button.text = ""
	button.tooltip_text = ""
	if not enemy.is_empty():
		var data := _shop.get_unit_config(enemy.char_id)
		button.text = "%s\n%s" % [data.display_name, _stars(enemy)]
		button.tooltip_text = "只读侦察"
		button.add_theme_color_override("font_disabled_color", Color("#ffe6ed"))
		if selected:
			style = _styles["enemy_scout_%d" % int(data.cost)]
		else:
			var key := "enemy_range_%d" if in_range else "enemy_%d"
			style = _styles[key % int(data.cost)]
	button.add_theme_stylebox_override("disabled", style)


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
	_sell_recommended.disabled = candidates.is_empty() or _shop.battle_roster_locked
	_sell_recommended.text = "暂无可售推荐"
	_sell_recommended.remove_theme_stylebox_override("normal")
	_sell_recommended.remove_theme_stylebox_override("hover")
	if candidates.is_empty():
		return
	var best := candidates[0]
	_recommended_sell_id = best.instance_id
	_sell_recommended.text = "出售推荐: %s +%dG" % [best.name, best.refund]
	if not _sell_recommended.disabled and _shop.bench.size() == _shop.get_bench_capacity():
		_sell_recommended.add_theme_stylebox_override("normal", _styles.sale_full)
		_sell_recommended.add_theme_stylebox_override("hover", _styles.sale_full)


func _render_bench() -> void:
	var full := _shop.bench.size() == _shop.get_bench_capacity()
	var sale_style: StyleBoxFlat = _styles.sale_full if full else _styles.sale
	for i in _bench_buttons.size():
		var button := _bench_buttons[i]
		button.disabled = i >= _shop.bench.size()
		var style: StyleBoxFlat = _styles.available
		var hover: StyleBoxFlat = _styles.hover
		if button.disabled:
			button.text = "空位"
			_apply_rarity(button, 0)
		else:
			var unit := _shop.bench[i]
			var data := _shop.get_unit_config(String(unit.char_id))
			var sale: Dictionary = _sale_by_id.get(unit.instance_id, {})
			var marked := not sale.is_empty() and int(sale.rank) < 2
			button.text = "%s\n%s  %dG%s" % [data.display_name, _stars(unit), data.cost, " [可售]" if marked else ""]
			_apply_rarity(button, int(data.cost))
			style = sale_style if marked else _styles.occupied
			if marked:
				hover = sale_style
			if unit.instance_id == _selected_id:
				style = _styles.selected
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("hover", hover)


func _apply_rarity(button: Button, cost: int) -> void:
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		if cost == 0:
			button.remove_theme_color_override(state)
		else:
			button.add_theme_color_override(state, CATALOG.RARITY_COLORS[cost - 1])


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


func _build_tooltip(side: VBoxContainer, theme: Theme) -> void:
	# Keep inspection out of the centered layout: enter/exit must not move its trigger.
	_tooltip_anchor = side
	_tooltip = PanelContainer.new()
	_tooltip.theme = theme
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.add_theme_stylebox_override("panel", _box(Color("#122030"), Color("#66879c"), 11, 8))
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
	_tooltip_title.add_theme_color_override("font_color", CATALOG.RARITY_COLORS[data.cost - 1])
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
		row.title.add_theme_color_override("font_color", SYNERGY_ACTIVE if active_tier > 0 else SYNERGY_LOCKED)
		for chip in row.chips:
			var threshold: int = chip.threshold
			var color := SYNERGY_LOCKED
			var style: StyleBoxFlat = _styles.synergy_locked
			if threshold == active_tier:
				color = SYNERGY_ACTIVE
				style = _styles.synergy_active
			elif threshold < active_tier:
				color = SYNERGY_REACHED
				style = _styles.synergy_reached
			chip.label.text = "%d/%d" % [count, threshold]
			chip.label.add_theme_color_override("font_color", color)
			chip.panel.add_theme_stylebox_override("panel", style)


func _build_lineup_recommendations(side: VBoxContainer) -> void:
	side.add_child(HSeparator.new())
	var header := HBoxContainer.new()
	side.add_child(header)
	var title := _caption(header, "推荐阵容")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lineup_status = _caption(header, "")
	_lineup_status.add_theme_font_size_override("font_size", 14)
	_lineup_status.add_theme_color_override("font_color", SYNERGY_LOCKED)

	_lineup_scroll = ScrollContainer.new()
	_lineup_scroll.custom_minimum_size.y = 76
	_lineup_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lineup_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(_lineup_scroll)
	_lineup_cards = VBoxContainer.new()
	_lineup_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lineup_cards.add_theme_constant_override("separation", 6)
	_lineup_scroll.add_child(_lineup_cards)
	_styles["lineup"] = _box(Color("#1e2b3d"), Color("#3e536a"), 8, 6)


func _render_lineup_recommendations() -> void:
	var roster := [_shop.level, _shop.board.size()]
	for unit in _shop.board + _shop.bench:
		roster.append([unit.instance_id, unit.char_id, unit.star])
	if roster == _lineup_roster:
		return
	_lineup_roster = roster
	for old_card in _lineup_cards.get_children():
		_lineup_cards.remove_child(old_card)
		old_card.queue_free()
	_lineup_scroll.scroll_vertical = 0
	var plans := _lineup_advisor.recommend(_shop, _synergies)
	_lineup_status.text = "%d 套方案" % plans.size() if not plans.is_empty() else ""
	if plans.is_empty():
		_lineup_line(_lineup_cards, "现有棋子暂无可激活或升档的羁绊。", SYNERGY_LOCKED)
		return
	for plan in plans:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _styles.lineup)
		_lineup_cards.add_child(card)
		var details := VBoxContainer.new()
		details.add_theme_constant_override("separation", 2)
		card.add_child(details)
		_lineup_line(details, "  ·  ".join(plan.gained), SYNERGY_ACTIVE)
		_lineup_line(details, "上阵  " + "、".join(plan.incoming), Color("#daf2f8"))
		if not plan.outgoing.is_empty():
			_lineup_line(details, "下阵  " + "、".join(plan.outgoing), Color("#c5d0df"))
		if not plan.lost.is_empty():
			_lineup_line(details, "  ·  ".join(plan.lost), Color("#e9ae9d"))


func _lineup_line(parent: Container, text: String, color: Color) -> void:
	var label := _caption(parent, text)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", color)


func _build_synergy_tooltip(theme: Theme) -> void:
	_synergy_tooltip = PanelContainer.new()
	_synergy_tooltip.theme = theme
	_synergy_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_synergy_tooltip.add_theme_stylebox_override("panel", _box(Color("#101b2b"), Color("#66879c"), 11, 8))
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
	_synergy_tooltip_status.add_theme_color_override("font_color", Color("#b2c3d6"))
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


func _button(parent: Container, text: String, minimum: Vector2, callback: Callable, button: Button = null) -> Button:
	if button == null:
		button = Button.new()
	button.text = text
	button.custom_minimum_size = minimum
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _caption(parent: Container, text: String) -> Label:
	var label := Label.new()
	label.text = text
	parent.add_child(label)
	return label
