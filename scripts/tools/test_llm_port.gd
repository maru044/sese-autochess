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

	# 3. Ensure NPC personas and offline local_airp are not ported and dialogue prompts still parse cleanly
	_check(not DirAccess.dir_exists_absolute("res://assets/ai/personas"),
		"assets/ai/personas should not be ported")
	_check(not DirAccess.dir_exists_absolute("res://assets/ai/local_airp")
		and not DirAccess.dir_exists_absolute("res://scripts/ai/local_airp"),
		"local_airp should not be ported")
	client.context = {"character_id": "keqing", "npc_name": "刻晴"}
	var p_kq := client._parsed_dialogue_prompts()
	_check(not str(p_kq.get("head", "")).is_empty() and p_kq.get("mid", []).size() > 0,
		"worldbook prompts parse cleanly without NPC persona files")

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
