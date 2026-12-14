extends RefCounted

const GLASS := preload("res://scripts/ui/sea_glass_theme.gd")
const INK := Color("#12304a")
const STRIPS := &"island_hud_strips"
enum Lane { BATTLE, SHOP, BOARD, INTERACTION, RECOVERY, EXECUTION }


static func button(parent: Control, text: String, rect: Rect2, action: Callable, pink := false) -> Button:
	var item := Button.new()
	GLASS.place(parent, item, rect)
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	item.focus_mode = Control.FOCUS_NONE
	item.text = text
	item.add_theme_font_override("font", GLASS.font())
	item.add_theme_font_size_override("font_size", 22)
	for state in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		item.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		item.add_theme_color_override(key, INK)
	var mat := GLASS.hud_surface(item, 16, pink)
	item.mouse_entered.connect(mat.set_shader_parameter.bind("border", 3.0))
	item.mouse_exited.connect(mat.set_shader_parameter.bind("border", 1.6))
	GLASS.connect_click(item)
	item.pressed.connect(action)
	return item


class Strip extends Control:
	var lane: Lane
	var text := "":
		set(value):
			if text == value:
				return
			text = value
			_layout_text()

	func _layout_text() -> void:
		var parts := text.split(" | ", false)
		var x := 0.0
		for i in parts.size():
			var caption := parts[i]
			var width := ceilf(GLASS.font().get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x) + 60
			var chip: Label
			if i == get_child_count():
				chip = GLASS.label(self, caption, Rect2(x, 0, width, 50), 22, true, INK)
				GLASS.hud_surface(chip, 16)
			else:
				chip = get_child(i)
				chip.text = caption
				chip.position.x = x
				chip.size.x = width
				chip.show()
			x += width + 14
		for i in range(parts.size(), get_child_count()):
			get_child(i).hide()
		size.x = maxf(0, x-14)
		offset_left = -size.x * 0.5
		offset_right = -offset_left

	func reposition() -> void:
		if not is_inside_tree() or not is_visible_in_tree():
			return
		var bottom := 44.0
		var occupied := 0.0
		for strip in get_tree().get_nodes_in_group(STRIPS):
			if not strip.is_visible_in_tree() or strip.get_viewport() != get_viewport():
				continue
			if strip.lane == Lane.BATTLE:
				bottom = 34.0
			if strip.lane < lane:
				occupied += strip.size.y + 10
		position.y = get_viewport_rect().size.y - bottom - occupied - size.y

	func _refresh_stack() -> void:
		if is_inside_tree():
			get_tree().call_group(STRIPS, "reposition")


static func strip(parent: Node, lane: Lane, width := 0.0) -> Strip:
	var row := Strip.new()
	row.hide()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.lane = lane
	parent.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	row.size = Vector2(width, 50)
	row.offset_left = -width * 0.5
	row.offset_right = width * 0.5
	row.add_to_group(STRIPS)
	row.visibility_changed.connect(row._refresh_stack)
	row.tree_exited.connect(parent.get_tree().call_group.bind(STRIPS, "reposition"))
	return row
