extends SceneTree

const AUDIO := preload("res://scripts/audio/island_audio_manager.gd")
const SETTINGS := preload("res://scripts/ui/game_settings_store.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_bubble_director.gd")

var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("CP26 " + label)


func _test_bus_and_settings() -> void:
	var idx := AudioServer.get_bus_index("Voice")
	check(idx >= 0 and AudioServer.get_bus_send(idx) == &"Master", "Voice bus exists and sends to Master")
	var store := SETTINGS.new()
	check(int(store.DEFAULTS.get("voice", -1)) == 90, "default voice volume is 90")
	store.values.voice = 45
	store.apply(root, false)
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(idx)), 0.45), "Voice bus gain follows settings")
	store.values.voice = 0
	store.apply(root, false)
	check(AudioServer.is_bus_mute(idx), "Voice bus mutes at 0")
	store.reset()
	store.apply(root, false)


func _test_assets_and_index() -> void:
	var a := AUDIO.new()
	root.add_child(a)
	a._ensure_voice_index()
	check(a._voice_index.size() == 396, "voice index has all 396 bubble entries")
	var dirs := DirAccess.get_directories_at(AUDIO.VOICE_ROOT)
	check(dirs.size() == 48, "all 48 character voice directories present")
	var total_ogg := 0
	for d in dirs:
		for f in DirAccess.get_files_at(AUDIO.VOICE_ROOT + d):
			if f.ends_with(".ogg"):
				total_ogg += 1
	check(total_ogg == 7062, "all 7062 character voice OGG files present")
	# Spot check load across v4, v2ProPlus, v2
	for sample in [
		"res://assets/audio/voice/keqing/co_keqing_01.ogg",
		"res://assets/audio/voice/tingyun/co_tingyun_01.ogg",
		"res://assets/audio/voice/hutao/co_hutao_01.ogg",
		"res://assets/audio/voice/firefly/co_firefly_01.ogg",
		"res://assets/audio/voice/huahuo/co_huahuo_01.ogg",
		"res://assets/audio/voice/ellen/co_ellen_01.ogg",
	]:
		var st := a._load_voice_stream(sample)
		check(st != null and st.get_length() > 0.3, "spot load stream: " + sample.get_file())
	a.free()


func _test_playback_rules() -> void:
	var a := AUDIO.new()
	root.add_child(a)
	var listener := Node3D.new()
	var av1 := Node3D.new()
	var av2 := Node3D.new()
	var av3 := Node3D.new()
	var av_far := Node3D.new()
	root.add_child(listener)
	root.add_child(av1)
	root.add_child(av2)
	root.add_child(av3)
	root.add_child(av_far)
	listener.global_position = Vector3(66, 4, 66)
	av1.global_position = Vector3(68, 4, 66)
	av2.global_position = Vector3(70, 4, 66)
	av3.global_position = Vector3(72, 4, 66)
	av_far.global_position = Vector3(100, 4, 66)
	a.listener = listener

	var raw_k1 := "讲究效率也得先稳住呼吸，嗯~"
	var raw_k2 := "哼，又趁我不注意伸手，真是拿你没办法♡"
	var raw_g1 := "呼~ 差点忘记还在休假时间了~"
	var raw_h1 := "当当当！空闲的{master}被胡桃捕获啦~"

	# 1. Normal 3D voice play
	check(a.play_bubble_voice("keqing", "actor_1", raw_k1, av1), "keqing 3D voice plays")
	check(a._bubble_voices.size() == 1 and a._bubble_voices[0].player.bus == &"Voice", "voice routes to Voice bus")
	check(a._bubble_voices[0].player is AudioStreamPlayer3D, "spatial avatar uses AudioStreamPlayer3D")

	# 2. Same actor replaces previous line (no self-overlap)
	check(a.play_bubble_voice("keqing", "actor_1", raw_k2, av1), "same actor new line replaces old")
	check(a._bubble_voices.size() == 1 and a._bubble_voices[0].line_id == "co_keqing_02", "no self overlap")

	# 3. Distance culling (> 18m)
	check(not a.play_bubble_voice("ganyu", "actor_far", raw_g1, av_far), "distant speaker (>18m) skipped")

	# 4. Concurrency cap = 2
	check(a.play_bubble_voice("ganyu", "actor_2", raw_g1, av2), "second concurrent speaker allowed")
	check(a._bubble_voices.size() == 2, "two speakers active")
	check(not a.play_bubble_voice("hutao", "actor_3", raw_h1, av3), "third concurrent speaker blocked by cap")

	# 5. Unmapped hardcoded line degrades silently
	check(not a.play_bubble_voice("keqing", "actor_1", "这是一句未录制的测试台词", av1), "unmapped text returns false silently")

	# 6. Head tracking updates 3D position
	av1.global_position = Vector3(69, 4, 67)
	a._process(0.05)
	check(a._bubble_voices[0].player.position.is_equal_approx(Vector3(69, 5.45, 67)), "3D voice tracks avatar head")

	# 7. Battle phase clears bubble voices
	a.set_phase(AUDIO.DAY.Phase.BATTLE)
	a._process(0.5)
	check(a._bubble_voices.is_empty() and not a.play_bubble_voice("keqing", "actor_1", raw_k1, av1), "battle blocks and clears bubble voices")

	# 8. Preview voice for F8 debug console
	a.set_phase(AUDIO.DAY.Phase.MORNING_SHOP)
	var picked := a.preview_voice("keqing")
	check(not picked.is_empty() and a._bubble_voices.size() == 1, "debug preview_voice plays random keqing line")

	a.stop_all()
	check(a._bubble_voices.is_empty(), "stop_all clears bubble voices")
	for n in [listener, av1, av2, av3, av_far]:
		n.free()
	a.free()


func _test_director_char_id() -> void:
	var dir := DIRECTOR.new(42)
	check(dir.load_data(), "bubble director loads data")
	var sp := {"actor_id": "1", "char_id": "keqing", "name": "刻晴", "zone_id": "l1_hall", "faction": "ally"}
	var b := dir._show(sp, "ev1", "讲究效率也得先稳住呼吸，嗯~", "calm", {}, true)
	check(b.get("char_id") == "keqing" and b.get("raw_text") == "讲究效率也得先稳住呼吸，嗯~", "bubble carries char_id and raw_text")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_bus_and_settings()
	_test_assets_and_index()
	_test_playback_rules()
	_test_director_char_id()
	await process_frame
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	print("Checkpoint 26: %d/%d failed=%d orphans=%d" % [passed, passed + failed, failed, orphans])
	quit(0 if failed == 0 and orphans == 0 else 1)
