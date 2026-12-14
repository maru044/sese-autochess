extends RefCounted

const GLASS := preload("res://shaders/ui/sea_glass_blur.gdshader")
const INK := Color("#102f52")
const SECONDARY := Color("#3b607d")
const GOLD := Color("#db930a")
const CLEAR := "clear"
const PINK := "pink"
const SELECTED := "selected"
const DRAWER := "drawer"
const BANNER := "banner"
const FROST := "frost"
const COLORS := {
	CLEAR: ["#ffffffbc", "#dcf6fac0", "#ffffff", 0.0],
	FROST: ["#ebfaffce", "#c8eff9c1", "#ffffff", 0.0],
	PINK: ["#ffcfceeb", "#ffc3e9e8", "#fff8fa", 0.76],
	SELECTED: ["#fff4ce", "#ffebb3", "#ffe693", 1.0],
	DRAWER: ["#c5e6f3b8", "#bdf4fad9", "#ffffff", 0.45],
	BANNER: ["#eaf7f9e8", "#b0ddebdd", "#faffff", 0.22],
}
static var _font: Font
static var _photos := {}


static func font() -> Font:
	if not _font:
		var family := SystemFont.new()
		family.font_names = PackedStringArray(["Noto Serif SC", "STZhongsong", "SimSun", "Microsoft YaHei UI"])
		family.font_weight = 800
		_font = family
	return _font


static func place(parent: Node, item: Control, rect: Rect2) -> void:
	parent.add_child(item)
	item.position = rect.position
	item.size = rect.size
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE


static func label(parent: Node, caption: String, rect: Rect2, pixels: int, centered := true, color := INK) -> Label:
	var text := Label.new()
	text.text = caption
	text.add_theme_font_override("font", font())
	text.add_theme_font_size_override("font_size", pixels)
	text.add_theme_color_override("font_color", color)
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	text.clip_text = true
	place(parent, text, rect)
	return text


static func tint(mat: ShaderMaterial, kind: String) -> void:
	var palette: Array = COLORS[kind]
	mat.set_shader_parameter("top_tint", Color(palette[0]))
	mat.set_shader_parameter("low_tint", Color(palette[1]))
	mat.set_shader_parameter("edge_tint", Color(palette[2]))
	mat.set_shader_parameter("strength", palette[3])


static func sheet(parent: Node, rect: Rect2, kind := CLEAR, cut := 14.0, octagonal := true, image := "") -> ShaderMaterial:
	var surface: Control
	if image != "":
		var photo := TextureRect.new()
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		if not _photos.has(image):
			if ResourceLoader.exists(image):
				_photos[image] = load(image)
			else:
				_photos[image] = ImageTexture.create_from_image(Image.load_from_file(image))
		photo.texture = _photos[image]
		surface = photo
	else:
		surface = ColorRect.new()
	place(parent, surface, rect)
	var mat := ShaderMaterial.new()
	mat.shader = GLASS
	mat.set_shader_parameter("extent", rect.size)
	var other := cut if octagonal else 2.0
	mat.set_shader_parameter("cuts", Vector4(cut, other, cut, other))
	mat.set_shader_parameter("photo", image != "")
	mat.set_shader_parameter("card", rect.size.y > 110 and kind == CLEAR and image == "")
	mat.set_shader_parameter("banner", kind == BANNER)
	if kind in [DRAWER, BANNER, FROST, PINK]:
		mat.set_shader_parameter("frost", 4.2 if kind == DRAWER else 3.6)
	tint(mat, kind)
	surface.material = mat
	return mat


class GlassButton extends Button:
	var face: ShaderMaterial
	var caption: Label
	var slide := false
	var active := false
	var _motion: Tween
	var origin: Vector2

	func highlight(value: bool) -> void:
		active = value
		_refresh()

	func _refresh() -> void:
		var hot := not disabled and (active or is_hovered() or has_focus())
		if _motion:
			_motion.kill()
		_motion = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_motion.tween_property(face, "shader_parameter/focus", 1.0 if hot else 0.0, 0.14)
		if slide:
			_motion.tween_property(self, "position", origin + Vector2(6 if hot else 0, 0), 0.14)


static func hud_surface(host: Control, cut: float, pink := false) -> ShaderMaterial:
	var material := sheet(host, Rect2(Vector2.ZERO, host.size), FROST, cut)
	var pane := host.get_child(-1) as Control
	pane.show_behind_parent = true
	pane.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.resized.connect(func(): material.set_shader_parameter("extent", host.size))
	material.set_shader_parameter("quiet", true)
	material.set_shader_parameter("border", 1.6)
	material.set_shader_parameter("cuts", Vector4(cut, 10, cut, 10))
	material.set_shader_parameter("top_tint", Color("#ffdae0ed" if pink else "#e0f8ffdb"))
	material.set_shader_parameter("low_tint", Color("#fac7e4e8" if pink else "#c2eef5db"))
	return material


static func connect_click(item: BaseButton) -> void:
	item.pressed.connect(func():
		if item.is_inside_tree():
			item.get_tree().call_group(&"sea_glass_audio", &"play_ui", "ui_click"))


static func button(parent: Node, caption: String, rect: Rect2, action: Callable, pixels := 28,
		kind := CLEAR, navigation := false, cut := 14.0) -> GlassButton:
	var item := GlassButton.new()
	item.name = caption.validate_node_name() if not caption.is_empty() else "Card"
	item.tooltip_text = ""
	item.flat = true
	item.slide = navigation
	item.origin = rect.position
	for state in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		item.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	place(parent, item, rect)
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	item.focus_mode = Control.FOCUS_CLICK
	item.face = sheet(item, Rect2(Vector2.ZERO, rect.size), kind, cut, not navigation and kind != PINK)
	item.face.set_shader_parameter("focus", 0.0)
	if navigation:
		item.face.set_shader_parameter("border", 2.5)
		item.face.set_shader_parameter("cuts", Vector4(25 if rect.size.y > 70 else 20, 2, 30, 2))
	var inset := 44 if navigation else 0
	item.caption = label(item, caption, Rect2(inset,-2,rect.size.x-inset,rect.size.y), pixels, not navigation)
	connect_click(item)
	item.pressed.connect(item.release_focus)
	if action.is_valid():
		item.pressed.connect(action)
	item.mouse_entered.connect(item._refresh)
	item.mouse_exited.connect(item._refresh)
	return item


static func box(color: Color, border := Color.WHITE, radius := 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	return style


static func field(parent: Control, edit: LineEdit, rect: Rect2, hint := "") -> void:
	var mat := sheet(parent, rect, CLEAR, 12)
	place(parent, edit, rect.grow_individual(-12, 0, -12, 0))
	edit.mouse_filter = Control.MOUSE_FILTER_STOP
	edit.placeholder_text = hint
	edit.add_theme_font_size_override("font_size", 23)
	edit.add_theme_font_override("font", font())
	for key in ["font_color", "font_selected_color", "caret_color"]:
		edit.add_theme_color_override(key, INK)
	edit.add_theme_color_override("font_placeholder_color", SECONDARY)
	edit.add_theme_color_override("selection_color", Color("#80efff"))
	for state in ["normal", "focus"]:
		edit.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	edit.focus_entered.connect(mat.set_shader_parameter.bind("focus", 0.34))
	edit.focus_exited.connect(mat.set_shader_parameter.bind("focus", 0.0))


static func popup(menu: PopupMenu) -> void:
	menu.add_theme_stylebox_override("panel", box(Color("#e4f9fd")))
	menu.add_theme_stylebox_override("hover", box(Color("#83f7ff")))
	menu.add_theme_color_override("font_color", INK)
	menu.add_theme_color_override("font_hover_color", INK)
	menu.add_theme_font_size_override("font_size", 21)
	menu.add_theme_font_override("font", font())
	menu.add_theme_constant_override("v_separation", 12)


static func show_popup(menu: PopupMenu, target: Control) -> void:
	var transform := target.get_global_transform_with_canvas() if menu.is_embedded() else target.get_screen_transform()
	var pos := transform * Vector2(0, target.size.y)
	menu.popup(Rect2i(Vector2i(pos), Vector2i(int(transform.x.length() * target.size.x), 0)))
