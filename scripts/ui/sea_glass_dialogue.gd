extends RefCounted
## Presentation shared by the free-dialogue transcript and its controls.
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const STYLE := preload("res://scripts/ui/sea_glass_tactics.gd")
const INK := Color("#123654")
const PAPER := Color("#f7fcfa")
static var _reading: SystemFont


static func reading() -> SystemFont:
	if not _reading:
		_reading = SystemFont.new()
		_reading.font_names = PackedStringArray(["Noto Serif SC", "Source Han Serif SC", "STZhongsong", "SimSun", "Microsoft YaHei UI"])
		_reading.font_weight = 500
	return _reading


class ChatMark extends Control:
	func _draw() -> void:
		var ink := Color("#216477")
		var shape := PackedVector2Array([Vector2(3,9), Vector2(10,2), Vector2(38,2), Vector2(38,24),
			Vector2(32,30), Vector2(18,30), Vector2(8,38), Vector2(8,30), Vector2(3,30), Vector2(3,9)])
		draw_polyline(shape, ink, 2.6, true)
		for i in 3:
			draw_circle(Vector2(12+8*i,16), 2.0, ink, true, -1, true)


# Never insert the generation indicator into selectable or archived text.
class LiveTail extends Control:
	func _draw() -> void:
		var text := get_parent() as RichTextLabel
		var last := text.get_line_count()-1
		if last < 0 or text.text.is_empty():
			return
		var x := text.get_line_width(last) + 8.0
		if x + 32 > text.size.x:
			return
		var y := text.get_line_offset(last) + text.get_line_height(last)*0.55
		for i in 3:
			var p := Vector2(x+12*i, y)
			draw_colored_polygon(PackedVector2Array([p+Vector2.UP*4,p+Vector2.RIGHT*4,p+Vector2.DOWN*4,p+Vector2.LEFT*4]),
				Color("#178899",1.0-0.24*i))


static func paper(parent: Control, rect: Rect2, upper: String, lower: String, edge: String, cut:=14.0) -> ShaderMaterial:
	var mat := UI.sheet(parent, rect, UI.CLEAR, cut)
	mat.set_shader_parameter("quiet", true)
	mat.set_shader_parameter("top_tint", Color(upper))
	mat.set_shader_parameter("low_tint", Color(lower))
	mat.set_shader_parameter("edge_tint", Color(edge))
	mat.set_shader_parameter("border", 1.6)
	mat.set_shader_parameter("cuts", Vector4(cut,5,cut,5))
	var surface := parent.get_child(-1) as Control
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.resized.connect(func(): mat.set_shader_parameter("extent", surface.size))
	return mat


static func row(gap: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return box


static func column(gap: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return box


static func button(parent: Container, caption: String, action: Callable, width:=100) -> Button:
	var button := STYLE.button(parent, caption, Rect2(0,0,width,48), action)
	button.custom_minimum_size = Vector2(width,48)
	button.add_theme_font_size_override("font_size", 21)
	button.add_theme_color_override("font_disabled_color", UI.INK)
	var mat: ShaderMaterial = button.get_child(0).material
	UI.tint(mat,UI.CLEAR)
	mat.set_shader_parameter("cuts",Vector4(12,12,12,12))
	mat.set_shader_parameter("quiet",false)
	button.mouse_entered.connect(func():
		if not button.disabled: mat.set_shader_parameter("focus",0.55))
	button.mouse_exited.connect(func(): mat.set_shader_parameter("focus",0.0))
	button.pressed.connect(mat.set_shader_parameter.bind("focus",0.0))
	return button


static func question(row_box: VBoxContainer, text: RichTextLabel) -> void:
	var line := row(0)
	row_box.add_child(line)
	line.alignment = BoxContainer.ALIGNMENT_END
	var width := 0.0
	for part in text.text.split("\n"):
		width = maxf(width, reading().get_string_size(part,HORIZONTAL_ALIGNMENT_LEFT,-1,24).x)
	text.custom_minimum_size.x = clampf(ceilf(width)+2, 26, 596)
	var bubble := MarginContainer.new()
	for side in ["left","top","right","bottom"]:
		bubble.add_theme_constant_override("margin_"+side, {"left":21,"top":10,"right":88,"bottom":10}[side])
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	panel.custom_minimum_size.y = 62
	line.add_child(panel)
	var ribbon := Control.new()
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(ribbon)
	panel.add_child(bubble)
	bubble.add_child(text)
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	paper(ribbon,Rect2(0,0,160,62),"#dceff5","#d6eff2","#d4edf1",16)
	STYLE.line(ribbon,Rect2(0,0,1,28))
	var divider := ribbon.get_child(-1) as Control
	var who := UI.label(ribbon, "你", Rect2(0,0,60,62), 21, true, STYLE.TEAL)
	ribbon.resized.connect(func():
		divider.position = Vector2(ribbon.size.x-67, (ribbon.size.y-28)*0.5)
		who.position = Vector2(ribbon.size.x-64, (ribbon.size.y-62)*0.5))


static func speaker(row_box: VBoxContainer, caption: String) -> VBoxContainer:
	var box := column(9)
	row_box.add_child(box)
	var header := Control.new()
	header.custom_minimum_size.y = 34
	box.add_child(header)
	STYLE.mark(header, "diamond", 0, 7, 21, Color("#178899"))
	STYLE.title(header,caption,29,0,700,34,23,STYLE.TEAL)
	return box
