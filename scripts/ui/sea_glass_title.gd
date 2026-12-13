extends Control

const UI := preload("res://scripts/ui/sea_glass_theme.gd")


func _ready() -> void:
	var title := UI.label(self, "色色自走棋", Rect2(80, 73, 368, 110), 66)
	var face := FontVariation.new()
	face.base_font = UI.font()
	face.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.15, 1), Vector2.ZERO)
	face.variation_embolden = 0.32
	title.add_theme_font_override("font", face)
	title.add_theme_constant_override("outline_size", 4)
	title.add_theme_color_override("font_outline_color", Color("#ffffff90"))


func _draw() -> void:
	var gold := Color("#edc563")
	var origin := Vector2(86, 87)
	for i in 4:
		_leaf(origin + Vector2(10,-6), i * PI / 2.0 + 0.25, Color("#f6d889"))
	for i in 4:
		_leaf(origin, i * PI / 2.0 - 0.14, Color("#58c2c7"))
	var curve := PackedVector2Array()
	var colors := PackedColorArray()
	for i in 101:
		var t := i / 100.0
		var point := Vector2(75,185).bezier_interpolate(Vector2(130,220),Vector2(295,146),Vector2(361,163),t)
		curve.append(point)
		colors.append(Color("#fcdf95").lerp(gold,t))
	for i in range(100,-1,-1):
		var t := i / 100.0
		curve.append(curve[i] - Vector2(0, 7.0 * sin(PI * pow(t,0.55))))
		colors.append(gold)
	draw_polygon(curve,colors)
	draw_arc(Vector2(116,175),56,PI,PI*1.33,44,Color("#f7da94"),3,true)
	for item in [Vector3(62,170,10),Vector3(87,187,15),Vector3(75,187,6)]:
		var points := PackedVector2Array()
		for i in 8:
			points.append(Vector2(item.x,item.y) + Vector2.UP.rotated(PI*i/4) * item.z * (1.0 if i%2 == 0 else 0.31))
		draw_colored_polygon(points, gold)
		points.append(points[0])
		draw_polyline(points, Color("#fff9dc"), 1.4, true)


func _leaf(origin: Vector2, angle: float, color: Color) -> void:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for side in [-1,1]:
		for i in 25:
			var t := (i if side == -1 else 25-i)/25.0
			var p := Vector2(0,-2).bezier_interpolate(Vector2(side*36,-23),Vector2(side*14,-53),Vector2(0,-36),t)
			points.append(origin+p.rotated(angle))
			colors.append(Color("#fffff4").lerp(color, sin(t*1.7)))
	draw_polygon(points,colors)
	points.append(points[0])
	draw_polyline(points,Color("#fffefa"),3.6,true)
