class_name AutochessBattleStatsPanel
extends Control

const STATS := preload("res://scripts/autochess/autochess_battle_stats.gd")
const T := preload("res://scripts/ui/sea_glass_theme.gd")
const TAC := preload("res://scripts/ui/sea_glass_tactics.gd")
const INK := TAC.INK
const SOFT := TAC.SUB
const GLINT := Color("#14767a")
const GOLD := Color("#a96b0a")
const WIDTH := 343
const HUD_GAP := 12
const LABELS := ["输出", "承伤", "治疗护盾", "辅助"]
const LEGEND := [["普攻", "技能", "持续", "衍生"], ["扣血", "护盾吸收"], ["实际治疗", "施加护盾"]]
const COLORS := [[Color("#18b9bd"),Color("#9382e5"),Color("#e59053"),Color("#517ec6")],
	[Color("#dc7188"),Color("#5b99d8")],[Color("#19ad89"),Color("#5b99d8")]]
const HIGHLIGHTS := {
	&"burst":"爆发", &"execute":"斩杀", &"multi_kill":"击杀", &"cd_reset":"冷却重置指令",
	&"sustain":"治疗与施盾", &"damage_share":"分摊伤害", &"group_cd":"冷却调整指令",
	&"cleanse":"净化", &"knockback":"击退", &"turret":"炮台连发",
}

var collapsed := false
var _stats: STATS
var _side := &"player"
var _metric := 0
var _show_all := false
var _pinned := 0
var _hover := 0
var _away := 0.0
var _top_avoid_control: Control
var _dock := Control.new()
var _body := Control.new()
var _legend := Control.new()
var _collapse: Button
var _side_buttons: Array[Button] = []
var _metric_buttons: Array[Button] = []
var _underline: ColorRect
var _tick_badge: Label
var _footer: Label
var _row_scroll := ScrollContainer.new()
var _rows := VBoxContainer.new()
var _feed := Control.new()
var _highlights := VBoxContainer.new()
var _highlight_scroll := ScrollContainer.new()
var _highlight_toggle: Button
var _detail := ScrollContainer.new()
var _details := VBoxContainer.new()
var _cards := {}
var _events: Array[Dictionary] = []


func _ready() -> void:
	name = "BattleStatsPanel"
	set_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.place(self,_dock,Rect2(0,0,WIDTH,684))
	_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	var mat := T.hud_surface(_dock,24)
	mat.set_shader_parameter("top_tint",Color("#e0f8ffe7"))
	mat.set_shader_parameter("low_tint",Color("#c2eef5e3"))
	for i in 3:
		_line(_dock,21+7*i,36-6*i,4,8+6*i,GLINT)
	_text(_dock,"战斗统计",51,11,160,39,24)
	_collapse = TAC.button(_dock,"收起 [V]",Rect2(231,13,97,34),toggle_collapsed)
	_collapse.add_theme_font_size_override("font_size",17)
	T.place(_dock,_body,Rect2(0,0,WIDTH,684))
	_line(_body,16,58,310,1)
	for i in 2:
		var side := &"player" if i==0 else &"enemy"
		_side_buttons.append(TAC.button(_body,"我方" if i==0 else "敌方",Rect2(15+160*i,70,153,35),_select_side.bind(side)))
	for i in 4:
		var b := _button(_body,LABELS[i],Rect2([16,90,164,254][i],111,[72,72,88,72][i],40),_select_metric.bind(i))
		_metric_buttons.append(b)
	_underline = _line(_body,0,149,60,4,Color("#0d9da4"))
	_line(_body,16,153,310,1)
	T.place(_body,_legend,Rect2(0,0,WIDTH,233))
	_tick_badge = _text(_body,"",224,204,100,29,16,SOFT,2)
	_scroll(_body,_row_scroll,_rows,Rect2(15,240,323,276))
	T.place(_body,_feed,Rect2(0,520,WIDTH,150))
	_line(_feed,16,0,310,1)
	TAC.mark(_feed,"diamond",17,15,22,GLINT)
	_text(_feed,"技能高光",48,7,157,36,19)
	_highlight_toggle = _button(_feed,"全部 〉",Rect2(228,7,100,36),_toggle_highlights)
	_scroll(_feed,_highlight_scroll,_highlights,Rect2(15,50,323,97))
	_scroll(_body,_detail,_details,Rect2(15,405,323,260))
	_footer = _text(_body,"",15,667,313,71,14,SOFT)
	_footer.add_theme_constant_override("line_spacing",-4)
	resized.connect(_layout)
	clear()


func _text(parent: Control,s: String,x:float,y:float,w:float,h:float,sz:int,c:=INK,align:=0) -> Label:
	var item := T.label(parent,s,Rect2(x,y,w,h),sz,false,c)
	item.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT,HORIZONTAL_ALIGNMENT_CENTER,HORIZONTAL_ALIGNMENT_RIGHT][align]
	while sz > 13 and T.font().get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x > w:
		sz -= 1
		item.add_theme_font_size_override("font_size",sz)
	return item


func _line(parent: Control,x:float,y:float,w:float,h:float,col:=Color("#78adbe80")) -> ColorRect:
	var item := ColorRect.new()
	item.color = col
	T.place(parent,item,Rect2(x,y,w,h))
	return item


func _button(parent: Control,caption: String,rect: Rect2,action: Callable) -> Button:
	var b := Button.new()
	T.place(parent,b,rect)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_NONE
	b.text = caption
	b.add_theme_font_override("font",T.font())
	b.add_theme_font_size_override("font_size",17)
	for state in ["normal","hover","pressed","focus","disabled","hover_pressed"]:
		b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	b.add_theme_color_override("font_color",GLINT)
	b.add_theme_color_override("font_hover_color",INK)
	b.add_theme_color_override("font_pressed_color",GOLD)
	b.pressed.connect(action)
	return b


func _sheet(parent: Control,height: float,selected := false) -> ShaderMaterial:
	var mat := T.sheet(parent,Rect2(0,0,313,height),T.SELECTED if selected else T.CLEAR,11)
	mat.set_shader_parameter("cuts",Vector4(11,4,11,4))
	mat.set_shader_parameter("quiet",true)
	mat.set_shader_parameter("border",1.2)
	mat.set_shader_parameter("frost",0.0)
	return mat


func _scroll(parent: Control,scroll: ScrollContainer,column: VBoxContainer,rect: Rect2) -> void:
	T.place(parent,scroll,rect)
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var slider := scroll.get_v_scroll_bar()
	for state in ["scroll","grabber","grabber_highlight","grabber_pressed"]:
		var paint := StyleBoxFlat.new()
		paint.bg_color = Color("#78adbe40" if state=="scroll" else "#24878a91" if state=="grabber" else "#14767a")
		paint.content_margin_left = 3
		paint.content_margin_right = 3
		paint.set_corner_radius_all(3)
		slider.add_theme_stylebox_override(state,paint)
	column.add_theme_constant_override("separation",0)
	column.custom_minimum_size.x = 313
	scroll.add_child(column)


func _clear(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func begin(stats: STATS) -> void:
	_stats = stats
	_side = &"player"
	_metric = 0
	collapsed = false
	_footer.hide()
	_reset_focus()
	show()
	_layout()
	refresh()


func clear() -> void:
	hide()
	_stats = null
	_reset_focus()
	for container in [_rows,_details,_highlights,_legend]:
		_clear(container)
	_cards.clear()
	_events.clear()
	_detail.hide()
	_footer.hide()


func set_top_avoid_control(control: Control) -> void:
	if is_instance_valid(_top_avoid_control):
		_top_avoid_control.item_rect_changed.disconnect(_layout)
		_top_avoid_control.visibility_changed.disconnect(_layout)
	_top_avoid_control = control
	if is_instance_valid(control):
		# The formation entry moves without resizing when T disappears.
		control.item_rect_changed.connect(_layout)
		control.visibility_changed.connect(_layout)
	if is_node_ready():
		_layout()


func _layout() -> void:
	if not is_node_ready():
		return
	var top := 24.0
	var right := size.x-20.0
	if is_instance_valid(_top_avoid_control) and _top_avoid_control.is_visible_in_tree():
		var rect := _top_avoid_control.get_global_rect()
		top = ceilf(rect.end.y)+HUD_GAP
		if rect.end.x > size.x-100:
			right = rect.end.x
	var height := 60.0 if collapsed else (748.0 if _footer.visible else 684.0)
	_dock.size = Vector2(WIDTH,height)
	_dock.scale = Vector2.ONE * clampf((size.y-top-20.0)/height,0.35,1.0)
	_dock.position = Vector2(right-WIDTH*_dock.scale.x,top).round()
	_body.visible = not collapsed
	_collapse.text = "展开 [V]" if collapsed else "收起 [V]"


func toggle_collapsed() -> void:
	collapsed = not collapsed
	_layout()


func show_report(result: Dictionary) -> void:
	if _stats == null:
		return
	var blue := _stats.get_side_totals(&"player")
	var red := _stats.get_side_totals(&"enemy")
	var ally := _stats.get_mvp(&"player")
	var foe := _stats.get_mvp(&"enemy")
	_footer.text = "MVP　我方 %s / 敌方 %s\n输出 %s / %s　承伤 %s / %s\n赏金 +%dG　阵营 +%dG　免费刷新 +%d" % [
		ally.get("display_name","无"),foe.get("display_name","无"),_num(blue.damage_total),_num(red.damage_total),
		_num(blue.taken_total),_num(red.taken_total),result.get("bounty_gold",0),result.get("faction_gold",0),result.get("faction_free_refreshes",0)]
	_footer.show()
	_layout()
	refresh()


func _reset_focus() -> void:
	set_process(false)
	_away = 0.0
	_pinned = 0
	_hover = 0
	_show_all = false
	_row_scroll.scroll_vertical = 0
	_detail.scroll_vertical = 0
	_highlight_scroll.scroll_vertical = 0


func _select_side(side: StringName) -> void:
	_side = side
	_reset_focus()
	refresh()


func _select_metric(index: int) -> void:
	_metric = index
	_reset_focus()
	refresh()


func _num(value:float) -> String:
	var s := str(roundi(value))
	for i in range(s.length()-3,0,-3):
		s = s.insert(i,",")
	return s


func _segments(r: Dictionary) -> Array:
	match _metric:
		0: return [r.damage_basic,r.damage_skill,r.damage_dot,r.damage_extra]
		1: return [r.taken_hp,r.taken_shield]
	return [r.heal_effective,r.shield_effective]


func _total(r: Dictionary) -> float:
	return [r.damage_total,r.taken_total,r.sustain_total][_metric]


func refresh() -> void:
	if _stats == null:
		return
	for i in 2:
		var active := i == int(_side == &"enemy")
		var mat: ShaderMaterial = _side_buttons[i].get_child(0).material
		mat.set_shader_parameter("top_tint",Color("#b4f5ee" if active else "#ffffffdb"))
		mat.set_shader_parameter("low_tint",Color("#8ae5ee" if active else "#e3f7fbda"))
		mat.set_shader_parameter("edge_tint",Color("#45b8c5" if active else "#ffffff"))
	for i in 4:
		var b := _metric_buttons[i]
		b.add_theme_color_override("font_color",GLINT if i==_metric else SOFT)
		b.add_theme_font_size_override("font_size",20 if i==_metric else 18)
	_underline.position.x = _metric_buttons[_metric].position.x+7
	_underline.size.x = _metric_buttons[_metric].size.x-14
	_tick_badge.text = "第 %d 回合" % _stats.latest_tick if _stats.latest_tick > 0 else "等待交锋"
	_tick_badge.position.y = 164 if _metric==3 else 204
	_clear(_legend)
	_cards.clear()
	_events.clear()
	var units := _stats.get_ranked(_side,&"damage")
	var ids := []
	if _metric == 3:
		_text(_legend,"本场支援",18,163,174,34,18,SOFT)
		for card in _stats.support.cards(units):
			_cards[card.unit.id] = card
			ids.append(card.unit.id)
	else:
		var totals := _stats.get_side_totals(_side)
		if _metric == 2:
			_text(_legend,"治疗 %s" % _num(totals.heal_effective),18,162,154,38,20,GLINT)
			_text(_legend,"施盾 %s" % _num(totals.shield_effective),171,162,154,38,20,SOFT,2)
		else:
			_text(_legend,"全队"+LABELS[_metric],18,163,134,36,18,SOFT)
			_text(_legend,_num(_total(totals)),148,160,176,40,30,INK,2)
		var x := 18
		var values := _segments(totals)
		var dense := values.filter(func(value): return value>0).size()>2
		for i in values.size():
			if values[i] <= 0:
				continue
			var caption := String(LEGEND[_metric][i])
			_line(_legend,x,216,11 if dense else 17,8,COLORS[_metric][i])
			_text(_legend,caption,x+(15 if dense else 24),205,68,28,15 if dense else 16,SOFT)
			x += 20 + caption.length()*15 if dense else 48 + caption.length()*16
		units.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
			return a.id<b.id if _total(a)==_total(b) else _total(a)>_total(b))
		for unit in units:
			ids.append(unit.id)
		for event in _stats.get_highlights():
			if event.side == _side:
				_events.append(event)
	# Reuse input targets across ticks; a hover cannot move the list or open a left popover.
	if _hover != 0 and _pinned == 0 and _metric!=3:
		var order := []
		for row in _rows.get_children():
			var id := int(row.get_meta("unit",0))
			if id in ids:
				order.append(id)
		for id in ids:
			if id not in order:
				order.append(id)
		ids = order
	var top := 1.0 if units.is_empty() or _metric==3 else maxf(1.0,_total(units[0]))
	_row_scroll.position.y = 207 if _metric==3 else 240
	_row_scroll.size.y = 177 if _metric==3 else 276
	_row_scroll.visible = not _show_all
	for i in ids.size():
		var id: int = ids[i]
		var row: Button
		if i >= _rows.get_child_count():
			row = _button(_rows,"",Rect2(),_focus_row.bind(i,true))
			row.mouse_entered.connect(_focus_row.bind(i,false))
		else:
			row = _rows.get_child(i)
			_clear(row)
		row.set_meta("unit",id)
		row.custom_minimum_size = Vector2(313,55 if _metric==3 else 54)
		if _metric == 3:
			_support_row(row,_cards[id])
		else:
			_bar(row,_stats.get_unit_summary(id),top)
	while _rows.get_child_count()>ids.size():
		var last := _rows.get_child(-1)
		_rows.remove_child(last)
		last.queue_free()
	if ids.is_empty():
		_text(_legend,"本场还没有支援记录" if _metric==3 else "无参战棋子",18,244,308,46,18,SOFT,1)
	if _metric == 3 and not ids.is_empty() and not _cards.has(_hover):
		_hover = ids[0]
	_draw_focus()


func _bar(row:Button,r:Dictionary,top:float) -> void:
	var display := _stats.support.title(r.id)
	var stars := "★".repeat(clampi(r.star,1,3))
	var wide := mini((103 if _metric==2 else 131)-15*stars.length(),display.length()*19)
	_text(row,display,4,0,wide,30,19)
	_text(row,stars,wide+8,0,48,28,15,GOLD)
	if _metric == 0:
		_text(row,"%d 击杀" % r.kills,142,1,58,28,15,SOFT,2)
	elif _metric == 2:
		_text(row,"治疗 "+_num(r.heal_effective),111,1,94,28,15,GLINT,2)
	var value := "施盾 "+_num(r.shield_effective) if _metric==2 else _num(_total(r))
	_text(row,value,205,0,104,30,18 if _metric==2 else 22,INK,2)
	_line(row,4,34,305,8,Color("#91bcca66"))
	var offset := 4.0
	var values := _segments(r)
	for i in values.size():
		var width := float(values[i])*305.0/top
		if width > 0.0:
			_line(row,offset,34,width,8,COLORS[_metric][i])
			offset += width


func _support_row(row: Button,card: Dictionary) -> void:
	_sheet(row,47)
	TAC.mark(row,card.icon,9,12,22,GLINT)
	_text(row,_stats.support.title(card.unit.id),37,1,69,44,18)
	_text(row,card.caption,106,1,140,44,16,SOFT)
	_text(row,card.value,244,1,56,44,18,GLINT,2)


func _focus_row(index: int,pin: bool) -> void:
	if index >= _rows.get_child_count() or not _stats:
		return
	var id := int(_rows.get_child(index).get_meta("unit",0))
	if pin:
		_pinned = 0 if _pinned == id else id
	_hover = id
	_away = 0.0
	set_process(_metric!=3 and _pinned==0)
	_detail.scroll_vertical = 0
	_draw_focus()


func _process(delta: float) -> void:
	var mouse := get_viewport().get_mouse_position()
	if _row_scroll.get_global_rect().has_point(mouse) or _detail.get_global_rect().has_point(mouse):
		_away = 0.0
		return
	_away += delta
	if _away > 0.22:
		set_process(false)
		_hover = 0
		_draw_focus()


func _draw_focus() -> void:
	var id := _pinned if _pinned!=0 else _hover
	_feed.visible = _metric != 3 and (id==0 or _show_all)
	_detail.visible = not _feed.visible and id!=0
	for row: Button in _rows.get_children():
		var selected: bool = row.get_meta("unit")==id
		if _metric==3:
			var mat: ShaderMaterial = row.get_child(0).material
			T.tint(mat,T.SELECTED if selected else T.CLEAR)
			var mark := row.get_child(1) as TAC.Mark
			mark.ink = GOLD if selected else GLINT
			mark.queue_redraw()
			row.get_child(4).add_theme_color_override("font_color",GOLD if selected else GLINT)
		else:
			row.modulate = Color("#fff1bf") if selected else Color.WHITE
	_clear(_details)
	_clear(_highlights)
	if _feed.visible:
		_draw_feed()
	elif _detail.visible and _metric==3 and _cards.has(id):
		_support_detail(_cards[id])
	elif _detail.visible and _metric!=3:
		_unit_detail(_stats.get_unit_summary(id))


func _support_detail(card: Dictionary) -> void:
	_detail.position.y = 405
	_detail.size.y = 262
	var pane := Control.new()
	pane.custom_minimum_size = Vector2(313,260)
	_details.add_child(pane)
	_sheet(pane,260)
	var title := _stats.support.title(card.unit.id)
	if not card.unit.skill_name.is_empty():
		title += " · "+card.unit.skill_name
	_text(pane,title,15,11,284,36,20)
	_text(pane,card.period,16,51,285,28,16,SOFT)
	_text(pane,card.label,15,84,172,42,20)
	_text(pane,card.number,187,78,110,50,29,GLINT,2)
	_text(pane,card.targets,15,130,284,31,17,SOFT)
	_line(pane,16,173,278,1)
	_text(pane,card.sub,15,185,192,33,18)
	_text(pane,card.sub_value,205,185,92,33,23,GLINT,2)
	_text(pane,card.hint,15,222,285,26,15,SOFT)
	var overflow := T.font().get_string_size(card.targets,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x > 284
	if not card.other.is_empty() or overflow:
		_paragraph(_details,(card.targets+"\n" if overflow else "")+"\n".join(card.other))


func _paragraph(parent: Control,s: String) -> Label:
	var label := T.label(parent,s,Rect2(),16,false,SOFT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 300
	label.clip_text = false
	return label


func _unit_detail(r: Dictionary) -> void:
	_detail.position.y = 523
	_detail.size.y = 143
	var lines := [
		"%s　击杀 %d　施放技能 %d 次" % [_stats.support.title(r.id),r.kills,r.skill_casts],
		"普攻 %s　技能 %s　持续/引爆 %s\n衍生 %s　溢出伤害 %s　炮台 %d 发 / %s" % [_num(r.damage_basic),_num(r.damage_skill),_num(r.damage_dot),_num(r.damage_extra),_num(r.overkill),r.turret_shots,_num(r.turret_damage)],
		"扣血 %s　护盾吸收 %s\n减免 %s　规避 %s　闪避 %d　替身 %d" % [_num(r.taken_hp),_num(r.taken_shield),_num(r.mitigated),_num(r.avoided),r.dodge_count,r.decoy_count],
		"实际治疗 %s　施加护盾 %s\n过量治疗 %s　截断护盾 %s" % [_num(r.heal_effective),_num(r.shield_effective),_num(r.overheal),_num(r.overshield)]]
	var first: String = lines.pop_at(_metric+1)
	lines.insert(1,first)
	for event in _events:
		if event.source_id == r.id:
			lines.append("第 %d 回合 · %s" % [event.tick,_summary(event)])
	_paragraph(_details,"\n".join(lines))


func _toggle_highlights() -> void:
	_show_all = not _show_all
	_highlight_scroll.scroll_vertical = 0
	_row_scroll.visible = not _show_all
	_draw_focus()


func _summary(event: Dictionary) -> String:
	if event.kind == &"burst":
		return "命中 %d 人，造成 %s 伤害" % [event.targets,_num(event.amount)]
	if event.kind == &"turret":
		return "炮台 %d 发，造成 %s 伤害" % [event.targets,_num(event.amount)]
	return "%s  %s" % [HIGHLIGHTS[event.kind],_num(event.amount)]


func _draw_feed() -> void:
	_feed.position.y = 235 if _show_all else 520
	_highlight_scroll.size.y = 380 if _show_all else 97
	_highlight_toggle.text = "返回 〉" if _show_all else "全部 〉"
	_highlight_toggle.visible = _events.size()>1
	if _events.is_empty():
		_paragraph(_highlights,"本场暂无高光")
		return
	var index := _events.size()-1
	if not _show_all:
		for i in _events.size():
			if _events[i].kind==&"burst" and (_events[index].kind!=&"burst" or _events[i].amount>_events[index].amount):
				index = i
	for i in range(index,-1,-1):
		var e := _events[i]
		var card := Control.new()
		card.custom_minimum_size = Vector2(313,97)
		_highlights.add_child(card)
		_sheet(card,95)
		var title := _stats.support.title(e.source_id)
		if not e.skill_name.is_empty():
			title += " · "+e.skill_name
		_text(card,title,14,6,183,31,19)
		_text(card,"第 %d 回合" % e.tick,191,7,106,28,15,SOFT,2)
		_text(card,_summary(e),14,39,291,42,18,GLINT)
		if not _show_all:
			break
