extends SceneTree
## Godot --headless --path . --script res://scripts/tools/test_autochess_dialogue_save_budget.gd
## Uses a unique slot prefix; no real conversations or remote requests.

const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const CLIENT := preload("res://scripts/ai/game_llm_client.gd")
const D := "dialogue/villa_story/cloud_api"
const A := "assistant/island_assistant"
const KQ := {"character_id": "keqing", "npc_name": "刻晴"}
var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("Dialogue checkpoint: " + label)


func _turn(text: String) -> Dictionary:
	return {
		"user": "你好", "source": "cloud_api", "speaker_name": "刻晴", "speaker_id": "keqing",
		"active": 0, "action_committed": false, "replies": [{"text": text, "note": ""}],
		"result": {"incomplete": false, "notice": "", "status": ""},
	}


func _roundtrip(d: Array, a: Array, expect_trim: bool) -> Dictionary:
	var payload := {"schema": SAVE.SCHEMA, "dialogue_history": d, "assistant_history": a}
	var report := {}
	var path := SAVE.slot_path("slot_3")
	_check(SAVE.write_checkpoint(payload, path, report), "write slot")
	_check(report.get("trimmed") == expect_trim, "accurate save outcome")
	var loaded := SAVE.read_slot("slot_3")
	_check(loaded.get("history_trimmed", false) == expect_trim, "trim flag available on load")
	_check(var_to_bytes(loaded).size() + 4 <= SAVE.MAX_BYTES, "encoded size includes header")
	if not expect_trim:
		_check(loaded == payload, "all bytes fit; no changes")
	return loaded


func _bytes_and_context() -> void:
	_roundtrip([_turn("A"), _turn("B")], [_turn("x".repeat(800000))], false)
	var exact := {"schema": SAVE.SCHEMA, "dialogue_history": [_turn("")], "assistant_history": []}
	var space := SAVE.MAX_BYTES - 4 - var_to_bytes(exact).size()
	_roundtrip([_turn("x".repeat(space))], [], false)
	_check(FileAccess.get_file_as_bytes(SAVE.slot_path("slot_3")).size() == SAVE.MAX_BYTES, "exact boundary")
	var pair := _roundtrip([_turn("d".repeat(900000)), _turn("D".repeat(1200000))],
			[_turn("A".repeat(800000))], true)
	_check(pair.dialogue_history.size() == 1 and pair.dialogue_history.back() == _turn("D".repeat(1200000))
			and pair.assistant_history == [_turn("A".repeat(800000))], "prefer both intact latest turns")
	var huge := _turn("原文".repeat(380000))
	var other := _turn("助手".repeat(380000))
	var both := _roundtrip([_turn("前文"), huge], [other], true)
	_check(both.dialogue_history.size() == 2 and both.assistant_history.size() == 1, "both recent + previous")
	_check(both.assistant_history.back().result.save_truncated and both.dialogue_history.back().result.save_truncated,
			"both oversized histories marked")
	var continuation := _turn("完整开头")
	continuation.replies[0].continuations = [{"text": "续".repeat(710000), "note": ""}]
	var client := CLIENT.new()
	root.add_child(client)
	for turn: Dictionary in [huge, continuation]:
		var source := turn.duplicate(true)
		var loaded := _roundtrip([_turn("前文"), turn], [_turn("助手")], true)
		_check(turn == source and loaded.assistant_history == [_turn("助手")], "no mutation / no starvation")
		client.restore_threads({D: loaded.dialogue_history})
		client.open("dialogue", "villa_story", KQ)
		var last: Dictionary = client.history.back()
		_check(last.result.incomplete and last.result.notice.contains("片段") and not last.replies[0].note.is_empty(),
				"partial text or continuation marked visibly after normalization")
		var rows := client._build_request_history("send", {"user": "下一句"}, 1000000)
		_check(rows.size() == 3 and rows[1].content == "前文" and client.incomplete_turns == 1,
				"skip partial turn but keep earlier complete context")
		_check(not client.can_continue_reply() and not client.can_retry(), "no replay of cropped content")
		_check(client.save_threads()[D].back().result.save_truncated, "flag survives resave")
	client.restore_threads({A: both.assistant_history})
	client.open("assistant", "island_assistant", {})
	_check(client._build_request_history("send", {"user": "下一句"}, 1000000).size() == 1,
			"assistant preview excluded from context")
	client.free()


func _launch(mode: String, slot := "auto") -> void:
	var startup := root.get_node("DisplayStartup")
	startup.pending_launch_mode = mode
	startup.pending_slot_id = slot
	change_scene_to_file("res://scenes/clover_island.tscn")
	await scene_changed
	for i in 3:
		await process_frame


func _scene_saves() -> void:
	await _launch("new_game")
	var panel = current_scene.get_node("IslandFInteraction").llm_panel
	var menu = current_scene._escape_menu
	panel.client.restore_threads({D: [_turn("首轮")], A: [_turn("助手")]})
	_check(current_scene._save_slot("slot_1"), "manual save")
	var manual := SAVE.read_slot("slot_1")
	var huge := _turn("文".repeat(710000))
	panel.client.restore_threads({D: [_turn("首轮"), huge], A: [_turn("助手")]})
	current_scene.get_node("IslandFInteraction").open_assistant()
	panel.close_panel()
	for i in 3:
		await process_frame
	_check(menu._save_toast.is_visible_in_tree() and menu._save_message.text.contains("裁剪"),
			"close triggers visible trim notification outside pause panel")
	_check(panel.client.save_threads()[D].back().replies[0].text.length() == 710000, "full in-memory history survives")
	menu._show_confirmation()
	menu._select(1)
	menu.save_requested.emit("slot_2")
	_check(menu._save_status.text.contains("裁剪"), "manual feedback")
	menu.dismiss()
	await _launch("load_slot", "slot_2")
	menu = current_scene._escape_menu
	panel = current_scene.get_node("IslandFInteraction").llm_panel
	_check(menu._save_toast.is_visible_in_tree() and menu._save_message.text.contains("未完整"), "load feedback")
	_check(panel.client.save_threads()[D].back().result.save_truncated, "scene load restores preview marker")
	var old_auto := SAVE.read_slot("auto")
	var trap := ProjectSettings.globalize_path(SAVE.slot_path("auto") + ".tmp")
	_check(DirAccess.make_dir_absolute(trap) == OK, "isolated write failure setup")
	panel.client.restore_threads({D: [_turn("仅内存")]})
	current_scene.get_node("IslandFInteraction").open_assistant()
	panel.close_panel()
	for i in 3:
		await process_frame
	_check(not menu.is_open() and menu._save_toast.is_visible_in_tree() and menu._save_message.text.contains("失败")
			and menu._save_toast.mouse_filter == Control.MOUSE_FILTER_IGNORE, "non-modal failure notification")
	_check(panel.client.save_threads()[D].back().replies[0].text == "仅内存" and SAVE.read_slot("auto") == old_auto,
			"failed write preserves in-memory turn and old disk slot")
	_check(DirAccess.remove_absolute(trap) == OK, "release isolated failure")
	_check(SAVE.read_slot("slot_1") == manual, "unrelated manual slot remains intact")
	panel.client.restore_threads({D: [huge]})
	menu._show_confirmation()
	menu.title_requested.emit()
	await scene_changed
	_check(current_scene._notice.text.contains("裁剪") and not root.get_node("DisplayStartup").has_meta(
			&"checkpoint_history_trimmed"), "return to title reports trim once")
	await _launch("new_game")
	_check(not SAVE.read_slot("auto").has("dialogue_history") and SAVE.read_slot("slot_1") == manual,
			"new run resets auto, not manual")
	unload_current_scene()
	for i in 6:
		await process_frame


func _run() -> void:
	var prefix := SAVE.slot_prefix
	SAVE.slot_prefix = "autochess_budget_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	_bytes_and_context()
	await _scene_saves()
	for id: String in SAVE.SLOTS:
		if FileAccess.file_exists(SAVE.slot_path(id)):
			SAVE.delete_slot(id)
	SAVE.slot_prefix = prefix
	print("Dialogue checkpoint: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
