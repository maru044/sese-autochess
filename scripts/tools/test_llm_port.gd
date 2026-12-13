extends SceneTree

const Client := preload("res://scripts/ai/game_llm_client.gd")
const Transport := preload("res://scripts/ai/chat_transport.gd")
const AssistantPrompts := preload("res://scripts/ai/assistant_prompts.gd")
const LlmPanel := preload("res://scripts/ai/llm_panel.gd")
const ApiSettings := preload("res://scripts/ui/title_api_settings.gd")

var _passed := 0
var _failed := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + msg)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	# 1. Worldbook prompt loading (8 entries including new autochess 游戏规则介绍.md)
	_check(FileAccess.file_exists("res://assets/ai/worldbook/游戏规则介绍.md"),
		"autochess 游戏规则介绍.md must exist")
	var client := Client.new()
	root.add_child(client)
	await process_frame
	var wb_err := client._load_dialogue_markdown()
	_check(wb_err.is_empty(), "worldbook loads without error: " + wb_err)
	_check(client._dialogue_entries.size() == 8,
		"worldbook has 8 entries, got %d" % client._dialogue_entries.size())

	# 2. Assistant prompts loading
	var ap := AssistantPrompts.new()
	var ap_err := ap.load_directory(AssistantPrompts.DIRECTORY)
	_check(ap_err.is_empty(), "assistant prompts load without error: " + ap_err)

	# 3. Ensure offline local_airp is not ported, and both dedicated and fallback personas load cleanly
	_check(not DirAccess.dir_exists_absolute("res://assets/ai/local_airp")
		and not DirAccess.dir_exists_absolute("res://scripts/ai/local_airp"),
		"local_airp should not be ported")
	client.context = {"character_id": "keqing", "npc_name": "刻晴"}
	var p_kq := client._parsed_dialogue_prompts()
	var kq_dedicated: bool = p_kq.get("mid", []).any(func(row):
		return str(row.get("name", "")) == "角色设定 · 刻晴" and str(row.get("content", "")).contains("菱形乳窗"))
	_check(not str(p_kq.get("head", "")).is_empty() and kq_dedicated,
		"dedicated autochess persona content loads cleanly for keqing")
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string(Client.UNITS_ROSTER_PATH))
	var covered := 0
	for u: Dictionary in roster.units:
		client.context = {"character_id": str(u.char_id), "npc_name": str(u.display_name)}
		var parsed := client._parsed_dialogue_prompts()
		var expected_name := "角色设定 · " + str(u.display_name)
		if parsed.get("mid", []).any(func(row):
			return str(row.get("name", "")) == expected_name and str(row.get("content", "")).contains("## 5. 乞命行为的特征")):
			covered += 1
	_check(covered == 48, "all 48 roster units including huahuo load dedicated personas, got %d" % covered)

	# 3b. Shared timeline speaker attribution, switch timing, retry/continue guards, and checkpoint quota
	var Checkpoint := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
	client.open(Client.DIALOGUE, "villa_story", {"character_id": "keqing", "npc_name": "刻晴"})
	var kq_turn := {
		"user": "你好刻晴",
		"speaker_id": "keqing",
		"speaker_name": "刻晴",
		"source": Client.SOURCE_CLOUD_API,
		"replies": [{"text": "<game>刻晴点了点头。</game>", "note": ""}],
		"active": 0,
		"action_committed": false,
		"result": {"status": "", "notice": "", "incomplete": false},
	}
	client.history.append(kq_turn)
	client.open(Client.DIALOGUE, "villa_story", {"character_id": "furina", "npc_name": "芙宁娜"})
	# Opening Furina without sending must NOT trigger retry/continue of Keqing or forge a Furina->Ganyu switch
	_check(not client.can_retry() and not client.can_continue_reply(),
		"cannot retry or continue another character's turn")
	client.open(Client.DIALOGUE, "villa_story", {"character_id": "ganyu", "npc_name": "甘雨"})
	var prev_spk := client._last_effective_dialogue_speaker()
	_check(str(prev_spk.get("name", "")) == "刻晴",
		"unspoken Furina open does not overwrite last effective speaker")
	var gy_turn_1 := {
		"user": "甘雨来坐下",
		"speaker_id": "ganyu",
		"speaker_name": "甘雨",
		"switched_from": "刻晴",
		"source": Client.SOURCE_CLOUD_API,
		"replies": [{"text": "<game>甘雨轻轻坐下。</game>", "note": ""}],
		"active": 0,
		"action_committed": false,
		"result": {"status": "", "notice": "", "incomplete": false},
	}
	var req_hist_1 := client._build_request_history("send", gy_turn_1, 100000)
	_check(req_hist_1.size() == 3 and str(req_hist_1[0].content).contains("[当前对话对象：刻晴]")
		and not str(req_hist_1[0].content).contains("场景切换")
		and str(req_hist_1[2].content).contains("[场景切换：当前对话对象已从 刻晴 切换为 甘雨]"),
		"switch notice binds strictly to new speaker first message after prior turns")
	client.history.append(gy_turn_1)
	var gy_prev := client._last_effective_dialogue_speaker()
	_check(str(gy_prev.get("id", "")) == "ganyu",
		"second consecutive message to Ganyu sees Ganyu as previous speaker and will not re-emit switch")
	var saved_threads := client.save_threads()
	var client2 := Client.new()
	root.add_child(client2)
	await process_frame
	client2.restore_threads(saved_threads)
	client2.open(Client.DIALOGUE, "villa_story", {"character_id": "keqing", "npc_name": "刻晴"})
	_check(str(client2._last_effective_dialogue_speaker().get("name", "")) == "甘雨",
		"restored shared thread preserves speaker metadata for first switch after load")
	client2.queue_free()

	# 3c. Checkpoint fair quota and oversized single turn preservation
	var huge_text := "测".repeat(700000)
	var oversized_d := [{"user": "u", "replies": [{"text": huge_text, "note": ""}], "active": 0, "action_committed": false, "result": {"status": "", "notice": "", "incomplete": false}}]
	var small_a := [{"user": "q", "replies": [{"text": "助手回答", "note": ""}], "active": 0, "action_committed": false, "result": {"status": "", "notice": "", "incomplete": false}}]
	var test_path := "user://autochess_cp23_quota_test.save"
	var ok_write := Checkpoint.write_checkpoint({"schema": Checkpoint.SCHEMA, "dialogue_history": oversized_d, "assistant_history": small_a}, test_path)
	var loaded_cp := Checkpoint.read_checkpoint(test_path)
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	_check(ok_write and loaded_cp.get("assistant_history", []).size() == 1 and loaded_cp.get("dialogue_history", []).size() == 1,
		"checkpoint preserves assistant history and trims oversized dialogue turn instead of wiping it")

	# 4. Transport endpoint validation
	var ep_https := Transport.endpoint("https://api.example.com/v1")
	_check(ep_https.get("host") == "api.example.com" and ep_https.get("path") == "/v1/chat/completions",
		"HTTPS OpenAI endpoint parses cleanly")
	var ep_local := Transport.endpoint("http://127.0.0.1:8080/v1")
	_check(ep_local.get("host") == "127.0.0.1" and ep_local.get("port") == 8080,
		"Local HTTP endpoint parses cleanly")

	# 5. UI panel and API settings instantiation
	var panel := LlmPanel.new()
	root.add_child(panel)
	var settings := ApiSettings.new()
	root.add_child(settings)
	await process_frame
	_check(is_instance_valid(panel) and panel.client != null, "LlmPanel instantiates cleanly")
	_check(is_instance_valid(settings), "ApiSettings instantiates cleanly")

	panel.queue_free()
	settings.queue_free()
	client.queue_free()
	await process_frame

	print("LLM port verification: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)
