extends RefCounted
## Dense, non-blurred interior controls for the CP22 glass surface.
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const HUD := preload("res://scripts/ui/sea_glass_hud.gd")
const COLORS := preload("res://scripts/autochess/autochess_catalog.gd").RARITY_COLORS
const INK := HUD.INK
const SUB := UI.SECONDARY
const FOE := Color("#91455a")
const TEAL := Color("#12616b")
const GOLD := Color("#946514")
const DESIGN := Vector2(1456,970)


static func title(parent: Control, caption: String, x: float, y: float, w: float, h: float, size := 20, ink := INK, right := false) -> Label:
	var label := UI.label(parent, caption, Rect2(x,y,w,h), size, false, ink)
	if right:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


static func line(parent: Control, rect: Rect2) -> void:
	var rule := ColorRect.new()
	UI.place(parent,rule,rect)
	rule.color = Color("#76aec17d")


static func button(parent: Control, caption: String, rect: Rect2, action: Callable, kind := "soft") -> Button:
	var b := HUD.button(parent,caption,rect,action)
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 21 if kind == "apply" else 19)
	b.add_theme_color_override("font_disabled_color",Color("#637b91"))
	var mat: ShaderMaterial = b.get_child(0).material
	mat.set_shader_parameter("frost",0.0)
	mat.set_shader_parameter("cuts",Vector4(14,7,14,7))
	var palette := ["#ffffffdb","#dff5f9ef","#ffffff"]
	match kind:
		"apply": palette = ["#a6eee9","#8de0ef","#48bdc5"]
		"sale":
			palette = ["#fff7f8","#ffe8ea","#c27888"]
			for key in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color"]:
				b.add_theme_color_override(key,FOE)
	mat.set_shader_parameter("top_tint", Color(palette[0]))
	mat.set_shader_parameter("low_tint", Color(palette[1]))
	mat.set_shader_parameter("edge_tint", Color(palette[2]))
	return b


class Mark extends Control:
	var symbol := ""
	var ink := INK

	func _draw() -> void:
		var paths := []
		match symbol:
			"board": paths = [[8,3,28,3,28,24,23,29,3,29,3,8,8,3],[4,12,27,12],[4,20,27,20],[12,4,12,28],[20,4,20,28]]
			"sword": paths = [[4,4,11,5,27,27,24,29,5,10,4,4],[28,4,21,5,4,26,7,28,27,10,28,4],[4,20,13,28],[28,20,19,28]]
			"shield": paths = [[16,3,28,7,27,18,23,24,16,29,9,24,5,18,4,7,16,3],[16,8,16,23],[10,14,22,14]]
			"box": paths = [[3,12,7,6,25,6,29,12,29,26,3,26,3,12,29,12],[12,17,20,17]]
			"team": paths = [[6,27,8,22,12,19,20,19,24,22,26,27],[3,19,5,15,8,14],[29,19,27,15,24,14]]
			"wand": paths = [[18,10,22,14,8,28,4,24,18,10],[10,3,10,10],[6,6,14,6],[25,2,25,9],[22,5,29,5],[25,19,25,27],[21,23,29,23]]
			"coin": paths = [[16,10,21,16,16,22,11,16,16,10]]
			"diamond": paths = [[16,2,28,16,16,30,4,16,16,2],[16,9,21,16,16,23,11,16,16,9]]
		draw_set_transform(Vector2.ZERO,0,size / 32.0)
		for points: Array in paths:
			var pts := PackedVector2Array()
			for i in range(0,points.size(),2):
				pts.append(Vector2(points[i],points[i+1]))
			draw_polyline(pts,ink,2.2,true)
		if symbol == "board":
			draw_rect(Rect2(12,12,8,8),ink)
			draw_rect(Rect2(20,4,7,8),ink)
			draw_rect(Rect2(4,20,8,8),ink)
		if symbol == "team":
			draw_circle(Vector2(16,10),5,ink,false,2.2,true)
		if symbol == "coin":
			draw_circle(Vector2(16,16),12,ink,false,2.2,true)


static func mark(parent: Control, symbol: String, x: float, y: float, extent: float, ink := INK) -> Mark:
	var node := Mark.new()
	node.symbol = symbol
	node.ink = ink
	UI.place(parent,node,Rect2(x,y,extent,extent))
	return node


class Slot extends Button:
	var bench := false
	var role := ""
	var caption := ""
	var badge := ""
	var rarity := 0
	var range_hint := false
	var selected := false

	func _get_tooltip(_at_position: Vector2) -> String:
		return ""

	func _caption(value: String, top: float, h: float, pixels: int, color: Color) -> void:
		var font := UI.font()
		while pixels > 12 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x > size.x-7:
			pixels -= 1
		var baseline := top + (h - font.get_height(pixels))*0.5 + font.get_ascent(pixels)
		if value.begins_with("★"):
			var left := (size.x-font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x)*0.5
			var stars := "★".repeat(value.count("★"))
			draw_string(font,Vector2(left,baseline),stars,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,GOLD)
			left += font.get_string_size(stars,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
			draw_string(font,Vector2(left,baseline),value.substr(stars.length()),HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,color)
		else:
			draw_string(font,Vector2(0,baseline),value,HORIZONTAL_ALIGNMENT_CENTER,size.x,pixels,color)

	func _draw() -> void:
		if range_hint:
			for i in range(7,int(size.x+size.y)-6,9):
				var a := Vector2(maxf(3,i-size.y+3),minf(size.y-3,i-3))
				var b := Vector2(minf(size.x-3,i-3),maxf(3,i-size.x+3))
				draw_line(a,b,Color("#c48a2748"),1.2,true)
		if selected:
			var v := Vector2(size.x-8,8)
			draw_colored_polygon(PackedVector2Array([v+Vector2(0,-4),v+Vector2(4,0),v+Vector2(0,4),v+Vector2(-4,0)]),GOLD)
		if rarity > 0:
			draw_rect(Rect2(4,6,4,16 if bench else 10),COLORS[rarity-1])
			draw_rect(Rect2(4,6,4,16 if bench else 10),Color("#5092a37d"),false,0.8)
		if bench:
			if caption == "":
				if badge == "":
					_caption("空位",24,36,18,SUB)
				else:
					_caption("↓",8,30,23,TEAL)
					_caption(badge,39,32,18,TEAL)
			else:
				var top := 4 if badge else 13
				_caption(caption,top,28,20,INK)
				_caption(role,top+29,22,16,SUB)
				if badge:
					_caption(badge,54,23,15,TEAL)
		elif caption != "":
			_caption(caption,3,23,18,FOE if disabled else INK)
			_caption(role,26,21,14,SUB)


static func slot(parent: Control, rect: Rect2, action: Callable, bench := false) -> Slot:
	var b := Slot.new()
	UI.place(parent,b,rect)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.bench = bench
	b.pressed.connect(action)
	return b
