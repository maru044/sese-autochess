extends Control

const FROST := preload("res://shaders/render/shop_inspection_frost.gdshader")
const REFERENCE := Vector2(2560, 1440)
const FRAME_SIZE := Vector2(620, 1038)
const WHITE := Color("#f2f8ff")
const MUTED := Color("#b5c8dc")
const CYAN := Color("#8fe9f1")
const GOLD := Color("#ffe2a3")
const DARK := Color("#192b3d")

class SynergyRow:
	var panel: Panel
	var style: StyleBoxFlat
	var name_label: Label
	var progress: Label
	var delta: Label
	var badge: Label
	var badge_panel: Panel
	var bonus: Label
	var chips: Array[Panel] = []

var _frame: Control
var _font := SystemFont.new()
var _bold := SystemFont.new()
var _accent := Gradient.new()
var _rarity_style: StyleBoxFlat
var _name_label: Label
var _rank: Label
var _rarity: Label
var _faction: Label
var _class_label: Label
var _ownership: Label
var _ownership_style: StyleBoxFlat
var _merge_marks: Array[Label] = []
var _stat_values: Array[Label] = []
var _stat_fills: Array[Panel] = []
var _detail_chips: Array[Label] = []
var _skill: Label
var _archetype: Label
var _summary: Label
var _rows: Array[SynergyRow] = []
var _purchase: Label
var _gold: Label
var _footer_style: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	_bold.font_names = _font.font_names
	_bold.font_weight = 700
	_frame = Control.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	_frame.size = FRAME_SIZE
	_build_frame()
	_build_unit_details()
	_build_synergies()
	_build_purchase()
	resized.connect(_fit_viewport)
	_fit_viewport()
	hide()


func _fit_viewport() -> void:
	if _frame == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var ratio := minf(size.x / REFERENCE.x, size.y / REFERENCE.y)
	_frame.position = Vector2(size.x * 0.0265625, size.y * 0.1201389)
	_frame.scale = Vector2.ONE * ratio


func _build_frame() -> void:
	# The screen-texture mip softens only the covered part of the scene.
	var frost := ColorRect.new()
	frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = FROST
	frost.material = material
	_place(frost, Rect2(Vector2.ZERO, FRAME_SIZE), _frame)
	var shell := _style(Color("#121e30de"), Color("#94dce7aa"), 25)
	shell.shadow_color = Color("#07111e55")
	shell.shadow_size = 15
	shell.shadow_offset = Vector2(0, 7)
	_panel(Rect2(Vector2.ZERO, FRAME_SIZE), shell)
	var texture := GradientTexture2D.new()
	texture.width = 256
	texture.height = 4
	texture.gradient = _accent
	var strip := TextureRect.new()
	strip.texture = texture
	strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_place(strip, Rect2(24, 1, 572, 4), _frame)


func _build_unit_details() -> void:
	_name_label = _label(Rect2(38, 35, 420, 88), 65, WHITE, true)
	_rank = _chip(Rect2(190, 59, 74, 38), 23, GOLD, Color("#2c3545"), Color("#6d625b"), true)
	_rarity_style = _style(Color("#1482ff"), Color("#63beff"), 13)
	var rarity_panel := _panel(Rect2(490, 47, 91, 57), _rarity_style)
	_rarity = _label(Rect2(0, 0, 91, 57), 30, WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, rarity_panel)

	_faction = _chip(Rect2(39, 129, 144, 39), 23, CYAN, Color("#1e3948"), Color("#3d6473"))
	_class_label = _chip(Rect2(194, 129, 85, 39), 23, Color("#cfdcff"), Color("#282c4c"), Color("#485578"))
	_ownership_style = _style(Color("#1a3049"), Color("#375a7d"), 11)
	_panel(Rect2(39, 184, 542, 49), _ownership_style)
	for i in 3:
		_merge_marks.append(_label(Rect2(51 + i * 18, 184, 16, 49), 14, CYAN, false, HORIZONTAL_ALIGNMENT_CENTER))
	_ownership = _label(Rect2(116, 184, 451, 49), 23, Color("#c5e4ff"), true)
	_rule(253)
	_stat("生命", "HP", 268, Color("#76e6ae"))
	_stat("攻击", "ATK", 322, Color("#ffd387"))
	_stat("法强", "AP", 376, Color("#9baaff"))
	_detail_chips.append(_chip(Rect2(39, 434, 163, 45), 23, WHITE, Color("#213247"), Color("#3b4f67")))
	_detail_chips.append(_chip(Rect2(214, 434, 151, 45), 23, WHITE, Color("#213247"), Color("#3b4f67")))
	_detail_chips.append(_chip(Rect2(377, 434, 204, 45), 23, WHITE, Color("#213247"), Color("#3b4f67")))

	_rule(501)
	_skill = _label(Rect2(39, 513, 390, 49), 33, WHITE, true)
	_archetype = _chip(Rect2(449, 519, 132, 36), 21, Color("#d8d5ff"), Color("#302f51"), Color("#5c5480"))
	_summary = _label(Rect2(39, 561, 542, 68), 24, MUTED)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.max_lines_visible = 2
	_rule(641)


func _build_synergies() -> void:
	var heading := _label(Rect2(39, 650, 542, 41), 27, WHITE, true)
	heading.text = "与当前等待区 / 队伍羁绊联动"
	for i in 2:
		var row := SynergyRow.new()
		row.style = _style(DARK, Color("#344f67"), 13)
		row.panel = _panel(Rect2(39, 702 + i * 96, 542, 86), row.style)
		row.name_label = _label(Rect2(16, 7, 268, 38), 25, WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, row.panel)
		row.progress = _label(Rect2(284, 7, 172, 38), 25, CYAN, true, HORIZONTAL_ALIGNMENT_RIGHT, row.panel)
		row.delta = _chip(Rect2(472, 12, 54, 29), 20, CYAN, Color("#214759"), Color("#3d7584"), true, row.panel)
		row.badge_panel = _panel(Rect2(15, 45, 255, 33), _style(Color("#284a48"), Color("#62ab9f"), 8), row.panel)
		row.badge = _label(Rect2(0, 0, 255, 33), 20, GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, row.badge_panel)
		row.bonus = _label(Rect2(279, 45, 247, 33), 22, Color("#b2f1e3"), true, HORIZONTAL_ALIGNMENT_RIGHT, row.panel)
		for j in 4:
			var chip := _panel(Rect2(16 + j * 111, 48, 101, 26), _style(Color("#233d51"), Color("#3a576f"), 6), row.panel)
			var label := _label(Rect2(0, 0, 101, 26), 18, MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, chip)
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_CHAR
			row.chips.append(chip)
		_rows.append(row)


func _build_purchase() -> void:
	_footer_style = _style(Color("#1d4162"), Color("#4f87af"), 13)
	_panel(Rect2(39, 939, 542, 64), _footer_style)
	var key := _chip(Rect2(52, 950, 44, 42), 26, WHITE, Color("#2869a4"), Color("#86d2ff"), true)
	key.text = "E"
	_purchase = _label(Rect2(111, 942, 288, 58), 28, WHITE, true)
	_gold = _label(Rect2(390, 945, 172, 53), 21, Color("#bad6ee"), false, HORIZONTAL_ALIGNMENT_RIGHT)


func present(data: Dictionary) -> void:
	var tint: Color = data.rarity
	_accent.set_color(0, tint)
	_accent.set_color(1, tint.lerp(CYAN, 0.72))
	_rarity_style.bg_color = tint
	_rarity_style.border_color = tint.lerp(WHITE, 0.45)
	_rarity.add_theme_color_override("font_color", Color("#121e30") if data.cost in [1, 5] else WHITE)
	_name_label.text = data.name
	var title_size := 65 if data.name.length() <= 4 else 52
	_name_label.add_theme_font_size_override("font_size", title_size)
	var title_width := _bold.get_string_size(data.name, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
	_rank.get_parent().position.x = minf(404, 38 + title_width + 24)
	_rank.text = "1★"
	_rarity.text = "%dG" % data.cost
	_faction.text = data.faction
	var faction_width := maxf(144, _font.get_string_size(data.faction, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x + 28)
	_faction.get_parent().size.x = faction_width
	_faction.size.x = faction_width
	_class_label.get_parent().position.x = 50 + faction_width
	_class_label.text = data.class_label
	_ownership.text = data.ownership
	_ownership_style.bg_color = Color("#23494a") if data.merge.result_star > 1 else Color("#1a3049")
	var marks := clampi(data.merge.copies_per_star - data.merge.remaining_to_two, 0, _merge_marks.size())
	for i in _merge_marks.size():
		_merge_marks[i].text = "◆" if i < marks else "◇"
		_merge_marks[i].add_theme_color_override("font_color", CYAN if i < marks else Color("#6894b8"))
	var stats: Dictionary = data.stats
	_stat_values[0].text = str(roundi(stats.max_hp))
	_stat_values[1].text = str(roundi(stats.atk))
	_stat_values[2].text = "%d%%" % roundi(stats.ap * 100.0)
	_stat_fills[0].size.x = 541.0 * clampf(stats.max_hp / 1000.0, 0.0, 1.0)
	_stat_fills[1].size.x = 541.0 * clampf(stats.atk / 200.0, 0.0, 1.0)
	_stat_fills[2].size.x = 541.0 * clampf(stats.ap / 1.5, 0.0, 1.0)
	_detail_chips[0].text = "射程 %d 格" % stats.range
	_detail_chips[1].text = "移速 %d" % stats.move
	_detail_chips[2].text = "CD %d / %d" % [stats.cd, stats.loop_cd]
	_skill.text = data.skill
	_archetype.text = data.archetype
	_summary.text = data.summary
	var summary_size := 24
	while summary_size > 18:
		_summary.add_theme_font_size_override("font_size", summary_size)
		if _summary.get_line_count() <= 2:
			break
		summary_size -= 1
	_summary.add_theme_font_size_override("font_size", summary_size)
	var faction_changed := _tier_changed(data.faction_preview)
	var class_changed := _tier_changed(data.class_preview)
	var compact := faction_changed and class_changed
	var extra := _present_synergy(_rows[0], data.faction_preview, 702, compact)
	_present_synergy(_rows[1], data.class_preview, 798 + extra, compact)
	_purchase.text = "立即购买 · %dG" % data.cost
	_gold.text = "当前金币 %dG" % data.gold
	_gold.add_theme_color_override("font_color", Color("#ffc987") if not data.affordable else Color("#bad6ee"))
	_purchase.add_theme_color_override("font_color", Color("#c3b29d") if not data.affordable else WHITE)
	_footer_style.bg_color = Color("#343040") if not data.affordable else Color("#1d4162")
	show()


func _tier_changed(data: Dictionary) -> bool:
	return data.activation > 0 or data.lost_tier > 0


func _present_synergy(row: SynergyRow, data: Dictionary, y: float, compact: bool) -> int:
	var changed := _tier_changed(data)
	var activated: bool = data.activation > 0
	var row_height := 86
	if changed:
		row_height = 106 if compact else 120
	row.panel.position.y = y
	row.panel.size.y = row_height
	row.style.bg_color = Color("#1b343e") if activated else DARK
	row.style.border_color = Color("#548e95") if activated else Color("#344f67")
	row.name_label.text = data.name
	row.progress.text = "%d → %d / %d" % [data.current, data.after, data.next_tier] if data.next_tier > 0 else "%d → %d · 满档" % [data.current, data.after]
	row.progress.add_theme_color_override("font_color", GOLD if activated else CYAN)
	row.progress.size.x = 242 if changed else 172
	row.delta.get_parent().visible = not changed
	row.delta.text = "%+d" % data.delta
	row.badge_panel.visible = changed
	row.badge_panel.position.y = 40 if compact else 45
	row.badge.text = "%+d · 激活 %d %s！" % [data.delta, data.activation, data.name] if activated else "%+d · 失去 %d 档" % [data.delta, data.lost_tier]
	var badge_size := 17 if data.name.length() > 6 else 20
	row.badge.add_theme_font_size_override("font_size", badge_size)
	var badge_width := clampf(_bold.get_string_size(row.badge.text, HORIZONTAL_ALIGNMENT_LEFT, -1, badge_size).x + 24.0, 222.0, 255.0)
	row.badge_panel.size.x = badge_width
	row.badge.size.x = badge_width
	row.bonus.text = data.bonus
	row.bonus.visible = activated
	row.bonus.position.y = row.badge_panel.position.y
	row.bonus.add_theme_font_size_override("font_size", 18 if data.bonus.length() > 11 else 22)
	var chip_x := 16.0
	for i in row.chips.size():
		var chip := row.chips[i]
		chip.visible = i < data.members.size()
		if chip.visible:
			var label := chip.get_child(0) as Label
			label.text = data.members[i]
			var chip_width := clampf(_font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 22.0, 66.0, 119.0)
			chip.position = Vector2(chip_x, row_height - (31 if compact else 36) if changed else 48)
			chip.size.x = chip_width
			label.size.x = chip_width
			chip_x += chip_width + 9.0
	return row_height - 86


func _stat(title: String, code: String, y: int, tint: Color) -> void:
	var name_label := _label(Rect2(39, y, 56, 32), 25, WHITE, true)
	name_label.text = title
	var code_label := _label(Rect2(102, y + 1, 100, 32), 20, Color("#9fb7d0"))
	code_label.text = code
	_stat_values.append(_label(Rect2(399, y - 3, 181, 39), 31, WHITE, true, HORIZONTAL_ALIGNMENT_RIGHT))
	_panel(Rect2(39, y + 39, 541, 6), _style(Color("#304257"), Color.TRANSPARENT, 3))
	_stat_fills.append(_panel(Rect2(39, y + 39, 541, 6), _style(tint, Color.TRANSPARENT, 3)))


func _rule(y: float) -> void:
	var line := ColorRect.new()
	line.color = Color("#33485d")
	_place(line, Rect2(39, y, 542, 1), _frame)


func _label(rect: Rect2, size_px: int, tint: Color, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT, parent: Control = null) -> Label:
	var node := Label.new()
	node.add_theme_font_override("font", _bold if bold else _font)
	node.add_theme_font_size_override("font_size", size_px)
	node.add_theme_color_override("font_color", tint)
	node.horizontal_alignment = align
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(node, rect, _frame if parent == null else parent)
	return node


func _chip(rect: Rect2, size_px: int, tint: Color, bg: Color, rim: Color, bold := false, parent: Control = null) -> Label:
	var node := _panel(rect, _style(bg, rim, 9), parent)
	return _label(Rect2(Vector2.ZERO, rect.size), size_px, tint, bold, HORIZONTAL_ALIGNMENT_CENTER, node)


func _panel(rect: Rect2, style: StyleBoxFlat, parent: Control = null) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", style)
	_place(panel, rect, _frame if parent == null else parent)
	return panel


func _place(node: Control, rect: Rect2, parent: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	node.position = rect.position
	node.size = rect.size


func _style(bg: Color, rim: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = rim
	style.set_border_width_all(int(rim.a > 0.0))
	style.set_corner_radius_all(radius)
	return style
