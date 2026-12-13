extends SceneTree
## Exercise the real F panel and outgoing message builder with an in-memory transport.
const F := preload("res://scripts/island/island_f_interaction_controller.gd")
const THREAD := "dialogue/villa_story/cloud_api"
const A := {"instance_id": 1, "char_id": "keqing", "display_name": "刻晴"}
const B := {"instance_id": 2, "char_id": "ganyu", "display_name": "甘雨"}
const SWITCH := "[场景切换：当前对话对象已从 刻晴 切换为 甘雨]"

class Offline extends RefCounted:
	var failure_details := {}
	var count := 0
	var messages := ""
	func start(_url: String, _key: String, body: Dictionary) -> String:
		count += 1
		messages = JSON.stringify(body.messages)
		return ""
	func cancel() -> void:
		pass

var checked := 0
var failed := 0
var island := F.new()
var transport := Offline.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, description: String) -> void:
	checked += 1
	if not ok:
		failed += 1
		push_error(description)


func _answer(text: String) -> void:
	var client := island.llm_panel.client
	client._receive_delta("<game>" + text + "</game>")
	client._receive_result({}, "")


func _label_is(expected: String) -> bool:
	for label in island.llm_panel._turn_views[0].root.find_children("*", "Label", true, false):
		if label.text == expected:
			return true
	return false


func _read_only(reason: String) -> void:
	var panel := island.llm_panel
	var client := panel.client
	var before := client.history.duplicate(true)
	var draft := panel._draft.text
	var sent := transport.count
	_check(panel._retry.disabled and panel._continue.disabled and panel._undo.disabled
		and panel._previous.disabled and panel._next.disabled, reason + ": UI guards")
	client.retry()
	client.continue_reply()
	client.swipe(-1)
	panel._undo_turn()
	_check(not client.pending and sent == transport.count and before == client.history
		and draft == panel._draft.text, reason + ": client guards")


func _run() -> void:
	root.add_child(island)
	await process_frame
	var panel := island.llm_panel
	var client := panel.client
	client._transport = transport
	client.profiles.dialogue = {"url": "offline", "model": "fixture", "key": ""}
	island._open_llm_chat(A)
	_check(client.send("player_A"), "F dialogue sends")
	_answer("reply_A")
	client.retry()
	_answer("alternate_A")
	_check(client.history.back().active == 1 and client.can_continue_reply(), "owner retry and continue")
	panel._draft.text = "draft_A"
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(panel.save_snapshot()))
	panel.close_panel()
	island._open_llm_chat(B)
	_check(_label_is("刻晴") and panel._draft.text.is_empty() and not panel._draft.has_undo(), "speaker and draft isolation")
	panel._draft.text = "draft_B"
	_read_only("different speaker")
	panel.close_panel()
	island._open_llm_chat(A)
	_check(panel._draft.text == "draft_A", "return to A")
	client.swipe(-1)
	_check(client.history.back().active == 0, "owner version switch")
	panel.close_panel()
	island._open_llm_chat({"instance_id": 3, "char_id": "furina", "display_name": "芙宁娜"})
	panel.close_panel()
	island._open_llm_chat(B)
	_check(panel._draft.text == "draft_B", "return to B")
	panel._send_or_stop()
	var payload := transport.messages
	_check(payload.find("reply_A") >= 0 and payload.find("reply_A") < payload.find(SWITCH)
		and payload.find(SWITCH) < payload.find("draft_B"), "first actual switch after A")
	_answer("reply_B")
	client.send("again_B")
	_check(transport.messages.count(SWITCH) == 1 and not client.history.back().has("switched_from"), "one historical switch")
	_answer("second_B")
	panel._undo_turn()
	_check(panel._draft.text == "again_B" and client.history.size() == 2, "owner undo")
	panel.close_panel()
	island._open_llm_chat(A)
	_read_only("no rewriting earlier own turn")
	panel.close_panel()

	panel.restore_snapshot(snapshot)
	island._open_llm_chat(A)
	_check(panel._draft.text == "draft_A", "snapshot restores owner draft")
	panel.close_panel()
	island._open_llm_chat(B)
	_check(panel._draft.text.is_empty(), "earlier snapshot does not inherit later B draft")
	client.send("restored_B")
	_check(transport.messages.contains(SWITCH) and transport.messages.contains("alternate_A"), "switch survives JSON round trip")
	_answer("reply_B")
	panel.close_panel()
	var legacy := snapshot.duplicate(true)
	var turn: Dictionary = legacy.threads[THREAD][0]
	turn.erase("speaker_id")
	turn.erase("speaker_name")
	legacy.drafts = {THREAD: "unattributed draft"}
	panel.restore_snapshot(legacy)
	island._open_llm_chat(B)
	_check(_label_is("未知角色") and panel._turn_views[0].body.text.contains("alternate_A"), "legacy history stays readable")
	_check(panel._draft.text.is_empty(), "unattributed draft not adopted")
	_read_only("legacy unknown speaker")
	client.send("new_B")
	_check(transport.messages.contains("[当前对话对象：未知角色]") and not client.history.back().has("switched_from"), "no invented old speaker")
	_answer("new_reply_B")
	panel.close_panel()

	snapshot.threads[THREAD][0].result.save_truncated = true
	panel.restore_snapshot(snapshot)
	island._open_llm_chat(A)
	_read_only("truncated own turn")
	client.send("after_preview")
	_check(not transport.messages.contains("alternate_A"), "read-only preview excluded from prompt")
	_answer("normal")
	panel.close_panel()
	panel.open_panel("assistant", "island_assistant")
	client.history.append(turn)
	client.changed.emit()
	_check(client.can_retry() and not panel._undo.disabled and not panel._next.disabled, "assistant still editable")
	client.swipe(-1)
	_check(client.history.back().active == 0 and client.undo() == "player_A", "assistant swipe and undo")
	panel._draft.text = "assistant_draft"
	panel.close_panel()
	_check(panel.save_snapshot().drafts.get("assistant/island_assistant") == "assistant_draft", "assistant draft key unchanged")
	island.queue_free()
	await process_frame
	print("LLM speaker isolation: %d/%d PASS" % [checked - failed, checked])
	quit(0 if failed == 0 else 1)
