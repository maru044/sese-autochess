class_name AutochessBattleStatsPanel
extends Control

const STATS := preload("res://scripts/autochess/autochess_battle_stats.gd")
const WIDTH := 340
const MARGIN := 24
const HUD_GAP := 12
const METRICS := [&"damage", &"taken", &"sustain", &"utility"]
const METRIC_LABELS := ["输出", "承伤", "续航", "辅助"]
const LEGENDS := [
	["普攻", "技能", "持续/引爆", "衍生"],
	["扣血", "护盾吸收", "减免", "规避"],
	["有效治疗", "有效护盾"],
	["冷却", "保护", "控制", "增减益", "炮台"],
]
const PALETTES := [
	[Color("#43b8ee"), Color("#9b8aff"), Color("#f18e66"), Color("#ffe194")],
	[Color("#fb798f"), Color("#7cb7f9"), Color("#69d8c6"), Color("#caaafa")],
	[Color("#69dcb3"), Color("#7cb7f9")],
	[Color("#87d4ff"), Color("#8fe4ca"), Color("#fab29e"), Color("#c7a7fb"), Color("#ffe194")],
]
const HIGHLIGHT_NAMES := {
	&"burst": "爆发", &"execute": "斩杀", &"multi_kill": "多杀", &"cd_reset": "冷却重置",
	&"sustain": "关键治护", &"damage_share": "伤害分摊", &"group_cd": "群体冷却",
	&"cleanse": "净化", &"knockback": "击退", &"turret": "炮台连发",
}
const TEXT := Color("#dbeef7")
const DIM := Color("#92b4c5")
const AQUA := Color("#8ceaf0")
const ROSE := Color("#ffa1b4")
const EMPTY_BAR := Color("#1c3a4c")

class SegmentBar extends Control:
	var values: Array[float] = []
	var colors: Array = []
	var scale_max := 1.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), EMPTY_BAR)
		var x := 0.0
		for index in values.size():
			var width := size.x * values[index] / scale_max
			if width > 0.0:
				draw_rect(Rect2(x, 0.0, width, size.y), colors[index])
				x += width


var collapsed := false
var _stats: STATS
var _side := &"player"
var _metric := 0
var _show_all := false
var _dock: PanelContainer
var _body: VBoxContainer
var _tick_badge: Label
var _collapse: Button
var _side_buttons: Array[Button] = []
var _metric_buttons: Array[Button] = []
var _legend: HBoxContainer
var _rows: VBoxContainer
var _highlights: VBoxContainer
var _highlight_scroll: ScrollContainer
var _highlight_toggle: Button
var _footer: Label
var _detail: PanelContainer
var _detail_title: Label
var _detail_text: Label
var _hover_row: Control
var _hover_elapsed := 0.0
var _top_avoid_control: Control


func _ready() -> void:
	name = "BattleStatsPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	var typography := Theme.new()
	typography.default_font = font
	typography.default_font_size = 13
	theme = typography
	_dock = _card(self)
	_dock.anchor_left = 1.0
	_dock.anchor_right = 1.0
	_dock.offset_left = -WIDTH - MARGIN
	_dock.offset_right = -MARGIN
	var column := _column(_dock, 9)
	var heading := _line(column)
	_label(heading, "战斗战术统计", 17, AQUA).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tick_badge = _label(heading, "Tick 0", 12, TEXT)
	_collapse = _button(heading, "收起 [V]", toggle_collapsed)
	_body = _column(column, 8)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sides := _line(_body)
	for side in [&"player", &"enemy"]:
		var name_text := "我方" if side == &"player" else "敌方"
		_side_buttons.append(_tab(sides, name_text, _select_side.bind(side)))
	var metrics := _line(_body)
	for i in METRICS.size():
		_metric_buttons.append(_tab(metrics, METRIC_LABELS[i], _select_metric.bind(i)))
	_legend = _line(_body)
	var row_scroll := _scroll(_body, 52)
	row_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows = _column(row_scroll, 5)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var feed_header := _line(_body)
	_label(feed_header, "技能高光", 15, AQUA).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_highlight_toggle = _button(feed_header, "展开全部", _toggle_highlights)
	_highlight_scroll = _scroll(_body, 106)
	_highlights = _column(_highlight_scroll, 5)
	_highlights.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer = _label(_body, "", 13, TEXT)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer.hide()
	_build_detail()
	_layout()
	clear()


func begin(stats: STATS) -> void:
	_stats = stats
	_side = &"player"
	_metric = 0
	_show_all = false
	collapsed = false
	_footer.hide()
	_layout()
	refresh()
	show()


func clear() -> void:
	hide()
	_stats = null
	_dismiss_detail()
	for container in [_rows, _highlights, _legend]:
		_clear_items(container)
	_tick_badge.text = "Tick 0"
	_footer.text = ""
	_footer.hide()


func toggle_collapsed() -> void:
	collapsed = not collapsed
	_layout()
	_dismiss_detail()


func set_top_avoid_control(control: Control) -> void:
	if is_instance_valid(_top_avoid_control):
		if _top_avoid_control.resized.is_connected(_layout):
			_top_avoid_control.resized.disconnect(_layout)
		if _top_avoid_control.visibility_changed.is_connected(_layout):
			_top_avoid_control.visibility_changed.disconnect(_layout)
	_top_avoid_control = control
	if is_instance_valid(_top_avoid_control):
		_top_avoid_control.resized.connect(_layout)
		_top_avoid_control.visibility_changed.connect(_layout)
	if is_node_ready():
		_layout()


func _top_offset() -> int:
	if is_instance_valid(_top_avoid_control) and _top_avoid_control.is_visible_in_tree():
		var rect := _top_avoid_control.get_global_rect()
		var height := maxf(rect.size.y, _top_avoid_control.get_combined_minimum_size().y)
		return int(ceilf(rect.position.y + height)) + HUD_GAP
	return MARGIN


func _layout() -> void:
	var top_offset := _top_offset()
	_dock.anchor_top = 0.0
	_dock.anchor_bottom = 0.0 if collapsed else 1.0
	_dock.offset_top = top_offset
	_dock.offset_bottom = top_offset + 48 if collapsed else -82
	_body.visible = not collapsed
	_collapse.text = "展开 [V]" if collapsed else "收起 [V]"
	_highlight_toggle.text = "最近四条" if _show_all else "展开全部"
	_highlight_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL if _show_all else Control.SIZE_FILL
	if is_instance_valid(_detail):
		_size_detail()


func refresh() -> void:
	if _stats == null:
		return
	_tick_badge.text = "Tick %d" % _stats.latest_tick
	_redraw_rows()
	_redraw_highlights()


func show_report(result: Dictionary) -> void:
	if _stats == null:
		return
	var blue := _stats.get_side_totals(&"player")
	var red := _stats.get_side_totals(&"enemy")
	var ally_mvp := _stats.get_mvp(&"player")
	var enemy_mvp := _stats.get_mvp(&"enemy")
	_footer.text = "MVP   我方 %s  /  敌方 %s\n" % [ally_mvp.get("display_name", "无"), enemy_mvp.get("display_name", "无")]
	_footer.text += "我方 / 敌方   输出 %s / %s\n" % [_number(blue.damage_total), _number(red.damage_total)]
	_footer.text += "承伤 %s / %s   续航 %s / %s\n" % [
		_number(blue.taken_total), _number(red.taken_total), _number(blue.sustain_total), _number(red.sustain_total)]
	_footer.text += "赏金 +%dG   阵营 +%dG   免费刷新 +%d" % [
		result.get("bounty_gold", 0), result.get("faction_gold", 0), result.get("faction_free_refreshes", 0)]
	_footer.show()
	refresh()


func _select_side(side: StringName) -> void:
	_side = side
	_redraw_rows()


func _select_metric(index: int) -> void:
	_metric = index
	_redraw_rows()


func _redraw_rows() -> void:
	_dismiss_detail()
	_clear_items(_rows)
	_clear_items(_legend)
	for i in _side_buttons.size():
		_side_buttons[i].set_pressed_no_signal((_side == &"player") == (i == 0))
	for i in _metric_buttons.size():
		_metric_buttons[i].set_pressed_no_signal(i == _metric)
	var palette: Array = PALETTES[_metric]
	for i in LEGENDS[_metric].size():
		_label(_legend, LEGENDS[_metric][i], 11, palette[i])
	var units := _stats.get_ranked(_side, METRICS[_metric])
	var top := 1.0 if units.is_empty() else maxf(1.0, STATS.metric_value(units[0], METRICS[_metric]))
	for unit in units:
		_add_unit_row(unit, top)
	if units.is_empty():
		_label(_rows, "本场无参战单位", 13, DIM)


func _add_unit_row(unit: Dictionary, top: float) -> void:
	var row := _card(_rows, Color("#15374b"), 6)
	var column := _column(row, 4)
	var title := _line(column)
	var caption := _label(title, "%s  %s" % [unit.display_name, "★".repeat(unit.star)], 14, AQUA if _side == &"player" else ROSE)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_CHAR
	_label(title, _number(STATS.metric_value(unit, METRICS[_metric])), 15, TEXT)
	var bar := SegmentBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size.y = 6
	bar.colors = PALETTES[_metric]
	bar.values = _metric_segments(unit)
	bar.scale_max = top
	column.add_child(bar)
	var badges := [
		"击杀 %d   技能 %d" % [unit.kills, unit.skill_casts],
		"实际承伤 %s   闪避 %d   替身 %d" % [_number(unit.taken_total), unit.dodge_count, unit.decoy_count],
		"溢出治疗 %s   溢出护盾 %s" % [_number(unit.overheal), _number(unit.overshield)],
		"减 CD %d   重置 %d   炮台 %d" % [unit.cd_reduced, unit.cd_resets, unit.turret_shots],
	]
	_label(column, badges[_metric], 11, DIM)
	row.mouse_entered.connect(_show_detail.bind(int(unit.id), row))


func _metric_segments(unit: Dictionary) -> Array[float]:
	match _metric:
		0: return [unit.damage_basic, unit.damage_skill, unit.damage_dot, unit.damage_extra]
		1: return [unit.taken_hp, unit.taken_shield, unit.mitigated, unit.avoided]
		2: return [unit.heal_effective, unit.shield_effective]
	return STATS.utility_breakdown(unit)


func _toggle_highlights() -> void:
	_show_all = not _show_all
	_layout()
	_redraw_highlights()


func _redraw_highlights() -> void:
	_clear_items(_highlights)
	_highlight_scroll.scroll_vertical = 0
	var events := _stats.get_highlights()
	_highlight_toggle.disabled = events.size() <= 4
	var count := events.size() if _show_all else mini(events.size(), 4)
	for i in count:
		var event := events[events.size() - 1 - i]
		var line := _label(_highlights, _highlight_line(event), 12, AQUA if event.side == &"player" else ROSE)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if events.is_empty():
		_label(_highlights, "本场暂无高光", 12, DIM)


func _build_detail() -> void:
	_detail = _card(self, Color("#112c40f8"))
	_detail.anchor_left = 1.0
	_detail.anchor_right = 1.0
	_detail.offset_left = -2 * WIDTH - MARGIN - 10
	_detail.offset_right = -WIDTH - MARGIN - 10
	_detail.offset_top = 64
	var column := _column(_detail, 9)
	_detail_title = _label(column, "", 16, AQUA)
	var scroll := _scroll(column, 50)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_text = _label(scroll, "", 13, TEXT)
	_detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resized.connect(_size_detail)
	_size_detail()


func _size_detail() -> void:
	var top_offset := _top_offset()
	_detail.offset_top = top_offset
	var available_bottom := maxf(float(top_offset + 180), size.y - 82.0)
	_detail.offset_bottom = minf(available_bottom, float(top_offset + 500))


func _show_detail(id: int, row: Control) -> void:
	var unit := _stats.get_unit_summary(id)
	_hover_row = row
	_hover_elapsed = 0.0
	_detail_title.text = "%s   %s" % [unit.display_name, "★".repeat(unit.star)]
	var text := "输出 %s   击杀 %d   技能 %d\n" % [_number(unit.damage_total), unit.kills, unit.skill_casts]
	text += "普攻 %s   技能 %s   持续/引爆 %s\n衍生 %s   溢出伤害 %s\n\n" % [
		_number(unit.damage_basic), _number(unit.damage_skill), _number(unit.damage_dot),
		_number(unit.damage_extra), _number(unit.overkill)]
	text += "承伤 %s   扣血 %s   护盾吸收 %s\n减免 %s   规避 %s   闪避 %d   替身 %d\n\n" % [
		_number(unit.taken_total), _number(unit.taken_hp), _number(unit.taken_shield),
		_number(unit.mitigated), _number(unit.avoided), unit.dodge_count, unit.decoy_count]
	text += "续航 %s   治疗 %s   护盾 %s\n过量治疗 %s   截断护盾 %s\n\n" % [
		_number(unit.sustain_total), _number(unit.heal_effective), _number(unit.shield_effective),
		_number(unit.overheal), _number(unit.overshield)]
	text += "辅助 %s   减 CD %d   重置 %d\n分摊 %s   净化 %d   击退 %d\n增益 %d   减益 %d   炮台 %d 发 / %s\n\n技能高光" % [
		_number(unit.utility_score), unit.cd_reduced, unit.cd_resets, _number(unit.damage_shared),
		unit.cleanses, unit.knockbacks, unit.buffs_applied, unit.debuffs_applied, unit.turret_shots, _number(unit.turret_damage)]
	var events := _stats.get_highlights()
	var personal := PackedStringArray()
	for i in range(events.size() - 1, -1, -1):
		if events[i].source_id == id:
			personal.append(_highlight_line(events[i]))
	_detail_text.text = text + "\n" + ("暂无" if personal.is_empty() else "\n".join(personal))
	_detail.show()
	set_process(true)


func _process(delta: float) -> void:
	var cursor := get_viewport().get_mouse_position()
	if ((is_instance_valid(_hover_row) and _hover_row.get_global_rect().has_point(cursor))
			or _detail.get_global_rect().has_point(cursor)):
		_hover_elapsed = 0.0
	else:
		_hover_elapsed += delta
		if _hover_elapsed > 0.22:
			_dismiss_detail()


func _dismiss_detail() -> void:
	_detail.hide()
	_hover_row = null
	set_process(false)


func _highlight_line(event: Dictionary) -> String:
	var skill: String = event.skill_name
	var value := "%s · %s" % [HIGHLIGHT_NAMES[event.kind], _number(event.amount)]
	if event.targets > 0:
		value += " / %d%s" % [event.targets, " 发" if event.kind == &"turret" else " 目标"]
	return "T%d  %s%s  %s" % [event.tick, event.display_name, " · " + skill if not skill.is_empty() else "", value]


func _number(value: float) -> String:
	return str(roundi(value))


func _clear_items(container: Container) -> void:
	for child in container.get_children():
		child.free()


func _card(parent: Control, tint := Color("#102b3dec"), padding := 11) -> PanelContainer:
	var card := PanelContainer.new()
	var skin := StyleBoxFlat.new()
	skin.bg_color = tint
	skin.border_color = Color("#386579")
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(9)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		skin.set_content_margin(side, padding)
	card.add_theme_stylebox_override("panel", skin)
	parent.add_child(card)
	return card


func _column(parent: Control, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column


func _line(parent: Control) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 6)
	parent.add_child(line)
	return line


func _scroll(parent: Control, minimum: int) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minimum
	parent.add_child(scroll)
	return scroll


func _label(parent: Control, value: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _button(parent: Control, value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 26
	button.add_theme_color_override("font_pressed_color", AQUA)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _tab(parent: Control, value: String, action: Callable) -> Button:
	var button := _button(parent, value, action)
	button.toggle_mode = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button
