extends CanvasLayer

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const NO_CELL := Vector2i(-1, -1)

var _shop: SHOP
var _view: BOARD_VIEW
var _player: PLAYER
var _day_phase: DAY_PHASE
var _selected_id := 0
var _screen: ColorRect
var _stats: Label
var _notice: Label
var _buy_exp: Button
var _recall: Button
var _sell: Button
var _board_buttons: Dictionary = {}
var _bench_buttons: Array[Button] = []
var _synergy_labels: Dictionary = {}
var _styles: Dictionary = {}


func bind(shop: SHOP, view: BOARD_VIEW, player: PLAYER, day_phase: DAY_PHASE = null) -> void:
	_shop = shop
	_view = view
	_player = player
	_day_phase = day_phase
	layer = 10
	_build_ui()
	_shop.state_changed.connect(_render)
	if _day_phase != null:
		_day_phase.phase_changed.connect(_on_phase_changed)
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
		_view.set_inspection(NO_CELL, false)


func _input(event: InputEvent) -> void:
	if _screen == null or not event is InputEventKey:
		return
	if event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code == KEY_TAB or (is_open() and code == KEY_ESCAPE):
			set_open(not is_open())
			get_viewport().set_input_as_handled()
			return
	if is_open():
		get_viewport().set_input_as_handled()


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
		_button(toolbar, "下一时段 →", Vector2(136, 38), _on_advance_phase)
	_button(toolbar, "关闭 Tab", Vector2(100, 38), set_open.bind(false))

	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 17)
	layout.add_child(content)
	var battlefield := VBoxContainer.new()
	battlefield.add_theme_constant_override("separation", 4)
	content.add_child(battlefield)
	_styles["enemy"] = _box(Color("#172130"), Color("#354355"))
	_styles["available"] = _box(Color("#233c4b"), Color("#406071"))
	_styles["occupied"] = _box(Color("#24566d"), Color("#588da2"))
	_styles["range"] = _box(Color("#653e57"), Color("#a56b85"))
	_styles["selected"] = _box(Color("#725228"), Color("#efbe6a"))
	_styles["hover"] = _box(Color("#39647b"), Color("#8eafc1"))
	_build_half(battlefield, "敌方半场", SHOP.BOARD_SIZE - 1, SHOP.DEPLOY_ROWS, true)
	_build_half(battlefield, "我方半场", SHOP.DEPLOY_ROWS - 1, 0, false)

	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 246
	content.add_child(side)
	_caption(side, "职业羁绊")
	for id in CATALOG.CLASS_IDS:
		_synergy_labels[id] = _caption(side, "")
	_caption(side, "阵营羁绊")
	for id in CATALOG.FACTION_IDS:
		_synergy_labels[id] = _caption(side, "")
	_caption(layout, "备战席")
	var bench := HBoxContainer.new()
	layout.add_child(bench)
	for i in _shop.get_bench_capacity():
		var button := _button(bench, "", Vector2(98, 45), _on_bench_pressed.bind(i))
		button.add_theme_font_size_override("font_size", 15)
		button.add_theme_stylebox_override("hover", _styles.hover)
		_bench_buttons.append(button)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	layout.add_child(actions)
	_recall = _button(actions, "撤回备战席", Vector2(145, 36), _on_recall)
	_sell = _button(actions, "出售", Vector2(105, 36), _on_sell)
	_notice = _caption(actions, "")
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
			var button := _button(grid, "", Vector2(78, 46), _on_cell_pressed.bind(cell))
			button.add_theme_font_size_override("font_size", 14)
			button.add_theme_stylebox_override("disabled", _styles.enemy)
			button.add_theme_stylebox_override("hover", _styles.hover)
			button.disabled = enemy
			_board_buttons[cell] = button


func _on_cell_pressed(cell: Vector2i) -> void:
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
	if _day_phase.get_phase() == DAY_PHASE.Phase.BATTLE_PREP or _day_phase.get_phase() == DAY_PHASE.Phase.BATTLE:
		set_open(false)
	_day_phase.advance_phase(_shop)


func _on_phase_changed(_old_phase: int, _new_phase: int, _day_index: int) -> void:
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
	var chosen_cell := NO_CELL
	if chosen.has("x"):
		chosen_cell = Vector2i(chosen.x, chosen.y)
	var ranges := _shop.get_board_range_cells(chosen_cell.x, chosen_cell.y)
	_view.set_inspection(chosen_cell, true)
	_render_stats(chosen)
	_render_grid(chosen_cell, ranges)
	_render_bench()
	var synergies := _shop.get_board_synergies()
	_render_synergies(CATALOG.CLASS_IDS, synergies.class_counts, synergies.classes, 6)
	_render_synergies(CATALOG.FACTION_IDS, synergies.faction_counts, synergies.factions, 5)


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


func _render_grid(chosen: Vector2i, ranges: Array[Vector2i]) -> void:
	for cell in _board_buttons:
		var button: Button = _board_buttons[cell]
		var unit := _shop.get_board_unit(cell.x, cell.y)
		var style: StyleBoxFlat = _styles.available
		if not unit.is_empty():
			var data := _shop.get_unit_config(String(unit.char_id))
			button.text = "%s\n%s %s" % [data.display_name, _stars(unit), data["class_name"]]
			button.tooltip_text = _deployment_status(unit)
			style = _styles.occupied
		else:
			button.text = ""
			button.tooltip_text = ""
		if cell == chosen:
			style = _styles.selected
		elif cell in ranges:
			style = _styles.range
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("disabled", _styles.range if cell in ranges else _styles.enemy)


func _deployment_status(unit: Dictionary) -> String:
	if _day_phase == null or _day_phase.is_plan_projection_phase():
		return "计划投影中"
	if _view.is_plan_visible_for(int(unit.instance_id)):
		return "棋子正在前往"
	return "棋子已就位"


func _render_bench() -> void:
	for i in _bench_buttons.size():
		var button := _bench_buttons[i]
		button.disabled = i >= _shop.bench.size()
		button.text = "空位"
		button.add_theme_stylebox_override("normal", _styles.available)
		if button.disabled:
			continue
		var unit := _shop.bench[i]
		var data := _shop.get_unit_config(String(unit.char_id))
		button.text = "%s\n%s  %dG" % [data.display_name, _stars(unit), data.cost]
		button.add_theme_stylebox_override("normal", _styles.selected if unit.instance_id == _selected_id else _styles.occupied)


func _render_synergies(ids: Array, counts: Dictionary, active: Dictionary, high: int) -> void:
	for id in ids:
		var label: Label = _synergy_labels[id]
		var count := int(counts.get(id, 0))
		label.visible = count > 0
		if count == 0:
			continue
		var name_text := _synergy_name(id)
		label.text = "%s  %d/3 · %d/%d" % [name_text, count, count, high]
		var active_tier: Dictionary = active.get(id, {})
		if not active_tier.is_empty():
			label.text += "  ✓%d" % active_tier.count
		label.add_theme_color_override("font_color", Color("#ffd58d") if active.has(id) else Color("#c3d3e3"))


func _synergy_name(id: String) -> String:
	var units := _shop.board
	for unit in units:
		var config := _shop.get_unit_config(String(unit.char_id))
		if config.class_id == id:
			return config["class_name"]
		if config.faction_id == id:
			return config.faction_name
	return id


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


func _button(parent: Container, text: String, minimum: Vector2, callback: Callable) -> Button:
	var button := Button.new()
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
