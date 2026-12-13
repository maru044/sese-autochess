extends CanvasLayer

signal panel_closed

const Client := preload("res://scripts/ai/game_llm_client.gd")
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const STYLE := preload("res://scripts/ui/sea_glass_tactics.gd")
const VIEW := preload("res://scripts/ui/sea_glass_dialogue.gd")
const SETUP_HINT := "请在标题界面的「API 设置」中配置自由对话。"
const REPLY_TAG_PREFIXES := [
	"[color=#", "[/color]", "[i]", "[/i]", "[wave]", "[/wave]", "[rainbow]", "[/rainbow]",
	"[shake]", "[shake rate=10 level=5]", "[/shake]",
]

static var _reply_tags := RegEx.create_from_string(
	r"(?i)\[(?:color=(#[0-9a-f]{6})|(shake) rate=10 level=5|(i|rainbow|wave|shake)|/(color|i|rainbow|wave|shake))\]"
)
static var _partial_color_tag := RegEx.create_from_string(r"^\[color=#[0-9a-f]{0,6}$")
static var _reply_italics: FontVariation

var client := Client.new()
var escape_managed := false
var _frame := Control.new()
var _close: UI.GlassButton
var _heading: Control
var _shortcut: Label
var _progress: Label
var _reading: Control
var _status_area: ScrollContainer

var _surface := Control.new()
var _title: Label
var _scroll := ScrollContainer.new()
var _messages := VIEW.column(38)
var _turn_views: Array[Dictionary] = []
var _empty: Label
var _draft := TextEdit.new()
var _status := Label.new()
var _status_row: HBoxContainer
var _actions: HBoxContainer
var _send: Button
var _retry: Button
var _continue: Button
var _undo: Button
var _previous: Button
var _next: Button
var _version: Label
var _confirm: Button
var _action_turn := -1
var _offer_check := 0.0
var _copy_diagnostic: Button
var _copy_diagnostic_details: Button
var _drafts := {}
var _draft_key := ""
var _expanded_reports := {}
var _follow_latest := true
var _follow_queued := false

func _ready() -> void:
	layer = 25
	hide()
	add_child(client)
	add_to_group("world_input_blockers")
	_build_ui()
	client.changed.connect(_refresh)

func open_panel(route: String, scope: String, context: Dictionary = {}) -> void:
	if visible:
		return
	_expanded_reports.clear()
	_reset_transcript()
	var speaker := str(context.get("npc_name", ""))
	_title.text = "游戏助手" if route == Client.ASSISTANT else ("自由对话" if speaker.is_empty() else speaker)
	_heading.visible = route == Client.DIALOGUE and not speaker.is_empty()
	_heading.position.x = minf(538,118+UI.font().get_string_size(_title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,36).x)
	_title.size.x = _heading.position.x - 107
	client.open(route, scope, context)
	_draft_key = client.draft_key()
	_draft.text = _drafts.get(_draft_key, "") if not _draft_key.is_empty() else ""
	_draft.clear_undo_history()
	if not client.configured():
		client.status = SETUP_HINT
		_refresh()
	show()
	_draft.grab_focus()

func close_panel() -> void:
	if not visible:
		return
	client.stop()
	if not _draft_key.is_empty():
		_drafts[_draft_key] = _draft.text
	get_viewport().gui_release_focus()
	hide()
	panel_closed.emit()

func restore_draft_focus() -> void:
	if visible:
		_draft.grab_focus()


func is_world_input_locked() -> bool:
	return visible

func save_snapshot() -> Dictionary:
	var drafts := _drafts.duplicate()
	if visible and not _draft_key.is_empty():
		drafts[_draft_key] = _draft.text if not _draft.text.is_empty() else client.pending_draft()
	return {"threads": client.save_threads(), "drafts": drafts}

func restore_snapshot(snapshot: Dictionary) -> void:
	client.restore_threads(snapshot.get("threads", {}))
	# A snapshot predating a speaker's first draft must not inherit their later text.
	for key: String in _drafts.keys():
		if key.begins_with(Client.DIALOGUE + "/"):
			_drafts.erase(key)
	var drafts: Variant = snapshot.get("drafts", {})
	if drafts is Dictionary:
		for id: Variant in drafts:
			if id is String and drafts[id] is String:
				_drafts[id] = drafts[id]

func _build_ui() -> void:
	add_child(_surface)
	_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	UI.place(_surface, _frame, Rect2(50, 76, 880, 928))
	_frame.anchor_top = 0.5
	_frame.anchor_bottom = 0.5
	_frame.offset_top = -464
	_frame.offset_bottom = 464
	var glass := UI.hud_surface(_frame,34)
	glass.set_shader_parameter("top_tint",Color("#e3f9ffea"))
	glass.set_shader_parameter("low_tint",Color("#c6eef6e2"))
	UI.place(_frame, VIEW.ChatMark.new(), Rect2(36,30,40,40))
	_title = STYLE.title(_frame, "", 93,15,455,68,36)
	_heading = Control.new()
	UI.place(_frame,_heading,Rect2(190,34,155,32))
	STYLE.line(_heading,Rect2(0,0,1,32))
	STYLE.title(_heading,"自由对话",21,-17,132,66,25,UI.SECONDARY)
	_close = UI.button(_frame, "关闭 [Esc]", Rect2(696,24,157,51), close_panel, 22)

	_reading = Control.new()
	UI.place(_frame,_reading,Rect2(25,96,830,598))
	VIEW.paper(_reading,Rect2(0,0,830,598),"#fcfefffa","#f7fcfafd","#ffffff",20)
	_scroll.name = "ChatHistory"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_reading.add_child(_scroll)
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.offset_left = 27
	_scroll.offset_top = 23
	_scroll.offset_bottom = -22
	_scroll.offset_right = -12
	var scrollbar := _scroll.get_v_scroll_bar()
	for state in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color({"scroll":"#cce5eb77","grabber":"#8fc6d4","grabber_highlight":"#54a9ba","grabber_pressed":"#36879b"}[state])
		style.set_corner_radius_all(4)
		style.set_content_margin_all(4)
		scrollbar.add_theme_stylebox_override(state,style)
	scrollbar.value_changed.connect(_on_scroll_moved)
	scrollbar.changed.connect(_queue_follow_latest)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 15)
	_scroll.add_child(margin)
	margin.add_child(_messages)
	_empty = UI.label(_messages,"输入消息开始对话",Rect2(0,0,710,70),23,true,UI.SECONDARY)
	_empty.custom_minimum_size.y = 70

	_status_area = ScrollContainer.new()
	UI.place(_frame,_status_area,Rect2(25,646,830,48))
	_status_area.mouse_filter = Control.MOUSE_FILTER_STOP
	_status_area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_status_row = VIEW.row(10)
	_status_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_area.add_child(_status_row)
	_status.add_theme_color_override("font_color", STYLE.TEAL)
	_status.add_theme_font_override("font", UI.font())
	_status.add_theme_font_size_override("font_size", 19)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_row.add_child(_status)
	_copy_diagnostic = VIEW.button(_status_row,"复制诊断",func(): DisplayServer.clipboard_set(client.diagnostic),118)
	_copy_diagnostic_details = VIEW.button(_status_row,"复制详细诊断",func(): DisplayServer.clipboard_set(client.diagnostic + "\n" + client.diagnostic_details),164)
	_copy_diagnostic_details.tooltip_text = "可能包含本轮输入与口上槽位"
	_status_row.resized.connect(_fit_status)
	_status_area.hide()

	_actions = VIEW.row(8)
	UI.place(_frame,_actions,Rect2(25,716,830,48))
	_undo = VIEW.button(_actions,"倒回",_undo_turn,97)
	_retry = VIEW.button(_actions,"重新生成",client.retry,144)
	_continue = VIEW.button(_actions,"续写",client.continue_reply,98)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions.add_child(spacer)
	_progress = UI.label(_actions,"",Rect2(),22,true,STYLE.TEAL)
	_progress.custom_minimum_size.x = 144
	_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_previous = VIEW.button(_actions,"上一版",func():client.swipe(-1),106)
	_version = UI.label(_actions,"",Rect2(),22)
	_version.custom_minimum_size.x = 75
	_next = VIEW.button(_actions,"下一版",func():client.swipe(1),106)
	_confirm = VIEW.button(_actions,"确认",client.confirm_action)
	_confirm.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_confirm.hide()

	var input_frame := Control.new()
	UI.place(_frame,input_frame,Rect2(25,785,651,115))
	VIEW.paper(input_frame,Rect2(0,0,651,115),"#fffffffa","#fcfefffa","#76b8c9",17)
	UI.place(input_frame,_draft,Rect2(20,18,614,82))
	_draft.mouse_filter = Control.MOUSE_FILTER_STOP
	_draft.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_draft.add_theme_font_override("font", VIEW.reading())
	_draft.add_theme_font_size_override("font_size", 24)
	_draft.add_theme_color_override("font_color", VIEW.INK)
	_draft.add_theme_color_override("font_placeholder_color", UI.SECONDARY)
	_draft.add_theme_color_override("caret_color", UI.INK)
	_draft.add_theme_color_override("selection_color", Color("#ace6ec"))
	for key in ["focus","normal"]:
		_draft.add_theme_stylebox_override(key,StyleBoxEmpty.new())
	_send = STYLE.button(_frame,"发送",Rect2(692,785,163,115),_send_or_stop)
	_send.add_theme_font_size_override("font_size",29)
	for state in ["normal","hover","pressed","disabled","hover_pressed"]:
		var pad := StyleBoxEmpty.new()
		pad.content_margin_bottom = 28
		_send.add_theme_stylebox_override(state,pad)
	var send_mat: ShaderMaterial = _send.get_child(0).material
	UI.tint(send_mat,UI.PINK)
	send_mat.set_shader_parameter("cuts",Vector4(17,2,17,2))
	_shortcut = UI.label(_send,"Ctrl + Enter",Rect2(4,67,155,35),18,true,UI.SECONDARY)


func _fit_status() -> void:
	var height := clampf(_status_row.size.y,48,124) if _status_area.visible else 0.0
	_status_area.size.y = height
	_status_area.position.y = 694 - height
	_reading.size.y = 598 - (height+10 if height > 0 else 0.0)


func handle_escape() -> bool:
	if not visible:
		return false
	if client.pending:
		client.stop()
	else:
		close_panel()
	return true


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE and not escape_managed:
		get_viewport().set_input_as_handled()
		handle_escape()
	elif event.keycode == KEY_ENTER and event.ctrl_pressed:
		get_viewport().set_input_as_handled()
		if not client.pending:
			_send_or_stop()

func _send_or_stop() -> void:
	if client.pending:
		client.stop()
	elif not client.configured():
		client.status = SETUP_HINT
		_refresh()
	elif client.send(_draft.text):
		_draft.clear()
		_draft.grab_focus()

func _undo_turn() -> void:
	var text: Variant = client.undo()
	if text is String:
		for key: Vector2i in _expanded_reports.keys():
			if key.x >= client.history.size():
				_expanded_reports.erase(key)
		_draft.text = text
		_draft.set_caret_line(_draft.get_line_count() - 1)
		_draft.set_caret_column(_draft.get_line(_draft.get_caret_line()).length())
		_draft.grab_focus()

func _refresh() -> void:
	var last: Dictionary = client.history.back() if not client.history.is_empty() else {}
	_refresh_transcript()
	_status.text = client.status
	if client.omitted_turns > 0:
		_status.text += ("\n" if not _status.text.is_empty() else "") + "本次上下文省略了 %d 个较早回合。" % client.omitted_turns
	if client.incomplete_turns > 0:
		_status.text += ("\n" if not _status.text.is_empty() else "") + "%d 个未完成回合未纳入本次上下文。" % client.incomplete_turns
	_copy_diagnostic.visible = not client.diagnostic.is_empty()
	_copy_diagnostic_details.visible = not client.diagnostic_details.is_empty()
	_progress.visible = client.pending and _status.text in ["等待模型。","生成中"]
	_progress.text = "正在生成" if client.status == "生成中" else "等待回复"
	_status_area.visible = (not _status.text.is_empty() and not _progress.visible) or _copy_diagnostic.visible
	_fit_status()
	_send.text = "停止" if client.pending else "发送"
	_shortcut.text = "Esc" if client.pending else "Ctrl + Enter"
	_close.caption.text = "关闭" if client.pending else "关闭 [Esc]"
	_draft.placeholder_text = "生成中，可先输入下一条消息" if client.pending else "输入消息"
	var can_edit := client.can_edit_last_turn()
	_undo.disabled = not can_edit
	_retry.disabled = not client.can_retry()
	_continue.visible = client.route == Client.DIALOGUE
	_continue.disabled = not client.can_continue_reply()
	var has_versions: bool = last.get("replies", []).size() > 1
	_previous.visible = has_versions
	_next.visible = has_versions
	_version.visible = has_versions
	if has_versions:
		_version.text = "%d / %d" % [last.active + 1, last.replies.size()]
	_previous.disabled = not can_edit
	_next.disabled = not can_edit
	for button in [_undo,_retry,_continue,_previous,_next]:
		button.modulate.a = 0.46 if button.disabled else 1.0
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if button.disabled else Control.CURSOR_POINTING_HAND

func _refresh_transcript() -> void:
	var count := client.history.size()
	if _action_turn >= count:
		_detach_action()
	while _turn_views.size() > count:
		_remove_last_turn()
	while _turn_views.size() < count:
		var index := _turn_views.size()
		_add_turn(index)
		_update_reply(index)
	if count > 0:
		_update_reply(count - 1)
	_empty.visible = count == 0
	_refresh_action()
	_queue_follow_latest()

func _reset_transcript() -> void:
	_detach_action()
	while not _turn_views.is_empty():
		_remove_last_turn()
	_follow_latest = true
	_scroll.scroll_vertical = 0

func _remove_last_turn() -> void:
	var view: Dictionary = _turn_views.pop_back()
	var row: Control = view.root
	_messages.remove_child(row)
	row.queue_free()

func _add_turn(index: int) -> void:
	var turn: Dictionary = client.history[index]
	var row := VIEW.column(22)
	_messages.add_child(row)
	var question := _message_text(24, VIEW.INK)
	question.text = turn.user
	VIEW.question(row,question)
	var speaker := Client.dialogue_speaker_label(turn) if client.route == Client.DIALOGUE else "游戏助手"
	var reply_box := VIEW.speaker(row,speaker)
	var body := _message_text(25, VIEW.INK)
	body.bbcode_enabled = client.route == Client.DIALOGUE
	if body.bbcode_enabled:
		if _reply_italics == null:
			_reply_italics = FontVariation.new()
			_reply_italics.base_font = VIEW.reading()
			_reply_italics.variation_transform = Transform2D(Vector2.RIGHT, Vector2(.2, 1), Vector2.ZERO)
		body.add_theme_font_override("italics_font", _reply_italics)
		body.add_theme_font_size_override("italics_font_size", body.get_theme_font_size("normal_font_size"))
	reply_box.add_child(body)
	var tail := VIEW.LiveTail.new()
	UI.place(body,tail,Rect2())
	tail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var report_button := VIEW.button(reply_box, "▸ 查看报告", _toggle_report.bind(index),145)
	report_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var report := _message_text(19, UI.SECONDARY)
	reply_box.add_child(report)
	var notice := _message_text(19, UI.SECONDARY)
	reply_box.add_child(notice)
	_turn_views.append({
		"root": row, "reply_lane": reply_box, "reply_box": reply_box, "tail": tail,
		"body": body, "report_button": report_button, "report": report, "notice": notice, "reply_key": Vector2i(index, -1),
	})

func _message_text(point_size: int, color: Color) -> RichTextLabel:
	var text := RichTextLabel.new()
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.fit_content = true
	text.scroll_active = false
	text.mouse_force_pass_scroll_events = true
	text.selection_enabled = true
	text.context_menu_enabled = true
	text.add_theme_color_override("default_color", color)
	text.add_theme_font_override("normal_font", VIEW.reading())
	text.add_theme_font_size_override("normal_font_size", point_size)
	text.add_theme_constant_override("line_separation", 6)
	text.add_theme_color_override("selection_color",Color("#94dce7"))
	return text

func _update_reply(index: int) -> void:
	var view := _turn_views[index]
	var turn: Dictionary = client.history[index]
	var shown: Dictionary = turn.replies[turn.active] if turn.active >= 0 else {}
	var reply_index: int = turn.active
	var streaming := index == client.history.size() - 1 and client.pending and (client.is_continuing() or not client.partial.is_empty())
	if streaming and not client.is_continuing():
		shown = {}
		reply_index = turn.replies.size()
	var fragment := client.partial if streaming else ""
	var sections := Client.reply_sections(shown, fragment, streaming) if client.route == Client.DIALOGUE \
		else {"body": shown.get("text", "") + fragment, "report": ""}
	var body: String = sections.body
	var formatted: bool = view.body.bbcode_enabled
	if formatted:
		body = _render_reply_bbcode(body, streaming)
	var note: String = "" if streaming else shown.get("note", "")
	if not note.is_empty():
		if formatted:
			note = note.replace("[", "[lb]")
		body += ("\n" if not body.is_empty() else "") + "〔%s〕" % note
	var notice: String = turn.get("result", {}).get("notice", "")
	_set_message(view.body, body)
	view.tail.visible = streaming and not body.is_empty()
	if view.tail.visible:
		view.tail.queue_redraw()
	_set_message(view.notice, notice)
	view.reply_key = Vector2i(index, reply_index)
	var has_report: bool = not sections.report.is_empty()
	var expanded := has_report and _expanded_reports.has(view.reply_key)
	view.report_button.visible = has_report
	view.report_button.text = "▾ 收起报告" if expanded else "▸ 查看报告"
	_set_message(view.report, sections.report if expanded else "")
	view.reply_lane.visible = not body.is_empty() or not notice.is_empty() or has_report or _action_turn == index

func _render_reply_bbcode(value: String, streaming: bool) -> String:
	var parts := PackedStringArray()
	var open_tags: Array[String] = []
	var cursor := 0
	for token in _reply_tags.search_all(value):
		parts.append(value.substr(cursor, token.get_start() - cursor).replace("[", "[lb]"))
		cursor = token.get_end()
		var closing := token.get_string(4).to_lower()
		if not closing.is_empty():
			if not open_tags.is_empty() and open_tags.back() == closing:
				open_tags.pop_back()
				parts.append("[/%s]" % closing)
			else:
				parts.append(token.get_string().replace("[", "[lb]"))
			continue
		var color := token.get_string(1)
		var tag := token.get_string(3).to_lower() if token.get_string(2).is_empty() else "shake"
		if not color.is_empty():
			tag = "color"
			parts.append("[color=#%s]" % _readable_reply_color(Color.html(color)).to_html(false))
		else:
			match tag:
				"wave": parts.append("[wave amp=3]")
				"rainbow": parts.append("[rainbow val=0.4]")
				"shake": parts.append("[shake rate=10 level=5]")
				_: parts.append("[%s]" % tag)
		open_tags.append(tag)
	var tail := value.substr(cursor)
	if streaming:
		var start := tail.rfind("[")
		if start >= 0:
			var suffix := tail.substr(start).to_lower()
			if _partial_color_tag.search(suffix) != null or REPLY_TAG_PREFIXES.any(func(tag: String) -> bool: return tag.begins_with(suffix)):
				tail = tail.left(start)
	parts.append(tail.replace("[", "[lb]"))
	for i in range(open_tags.size() - 1, -1, -1):
		parts.append("[/%s]" % open_tags[i])
	return "".join(parts)

func _readable_reply_color(color: Color) -> Color:
	var paper := VIEW.PAPER
	var background := paper.srgb_to_linear().get_luminance() + .05
	for step in range(8):
		var candidate := color.lerp(VIEW.INK, step / 8.0)
		var foreground := candidate.srgb_to_linear().get_luminance() + .05
		if maxf(background, foreground) >= 4.5 * minf(background, foreground):
			return candidate
	return VIEW.INK

func _set_message(label: RichTextLabel, value: String) -> void:
	if label.text != value:
		label.text = value
	label.visible = not value.is_empty()

func _toggle_report(index: int) -> void:
	var key: Vector2i = _turn_views[index].reply_key
	_follow_latest = false
	if _expanded_reports.has(key):
		_expanded_reports.erase(key)
	else:
		_expanded_reports[key] = true
	_update_reply(index)

func _detach_action() -> void:
	_confirm.hide()
	if _confirm.get_parent() != _actions:
		_confirm.reparent(_actions, false)
	_action_turn = -1

func _process(delta: float) -> void:
	if not visible or _action_turn < 0:
		return
	_offer_check -= delta
	if _offer_check > 0:
		return
	_offer_check = 0.25
	if client.action_offer().is_empty():
		client.status = "局势已变化，请重新安排。"
		_refresh()


func _refresh_action() -> void:
	var offer := client.action_offer()
	var index: int = offer.get("turn", -1)
	if index != _action_turn:
		var previous := _action_turn
		_detach_action()
		if previous >= 0 and previous < _turn_views.size():
			_update_reply(previous)
		if index >= 0 and index < _turn_views.size():
			_action_turn = index
			_confirm.reparent(_turn_views[index].reply_box, false)
			_turn_views[index].reply_lane.show()
			_confirm.show()
	if _action_turn >= 0:
		_confirm.text = offer.label
		_confirm.tooltip_text = offer.detail
		_confirm.custom_minimum_size.x = float(_confirm.text.length()) * 19 + 24
	_confirm.disabled = client.pending

func _on_scroll_moved(value: float) -> void:
	var bar := _scroll.get_v_scroll_bar()
	_follow_latest = value >= bar.max_value - bar.page - 24.0

func _queue_follow_latest() -> void:
	if _follow_latest and not _follow_queued:
		_follow_queued = true
		_scroll_to_latest.call_deferred()

func _scroll_to_latest() -> void:
	_follow_queued = false
	if _follow_latest:
		var bar := _scroll.get_v_scroll_bar()
		_scroll.scroll_vertical = ceili(bar.max_value - bar.page)
