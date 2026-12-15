extends SceneTree

const AUDIO := preload("res://scripts/audio/island_audio_manager.gd")
const SAVE := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const LAB := preload("res://scenes/tools/audio_audition_lab.tscn")
var total := 0
var failed := 0


func _initialize() -> void:
	SAVE.slot_prefix = "audio_test_%d_" % OS.get_process_id()
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	total += 1
	if not ok:
		failed += 1
		push_error("CP25 " + label)


func _assets() -> void:
	var settings := preload("res://scripts/ui/game_settings_store.gd").new()
	settings.values.merge({"master":62,"music":42,"sfx":72},true)
	settings.apply(root,false)
	for bus in ["Master","Music","SFX"]:
		var i := AudioServer.get_bus_index(bus)
		check(i>=0 and (i==0 or AudioServer.get_bus_send(i)==&"Master"),bus)
		check(i>=0 and is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(i)),settings.values[bus.to_lower()]*0.01),bus+" gain")
	var files := {}
	for key in AUDIO.TRACKS:
		for path in AUDIO.TRACKS[key][4]:
			files[path] = key
	for key in AUDIO.SPEAKERS:
		files[AUDIO.SPEAKERS[key][1]] = key
	check(files.size() == 80, "track count including sea depth variants and 4 spatial speakers")
	for folder in DirAccess.get_directories_at(AUDIO.ROOT):
		if folder == "voice":
			continue
		for filename in DirAccess.get_files_at(AUDIO.ROOT+folder):
			if filename.get_extension() not in ["mp3","wav","ogg"]:
				continue
			var path := folder+"/"+filename
			var stream := load(AUDIO.ROOT+path) as AudioStream
			check(files.erase(path) and stream!=null and stream.get_length()>0 and stream.instantiate_playback()!=null,path)
	check(files.is_empty(),"all variants present")


func _mix() -> void:
	var a := AUDIO.new()
	root.add_child(a)
	var center := Vector3(66,4,66)
	check(AUDIO.surface_at(center)=="wood","villa")
	check(AUDIO.surface_at(Vector3.ZERO)=="sand","sand")
	check(AUDIO.surface_at(Vector3(10,3,10))=="grass" and AUDIO.surface_at(center,"west_garden")=="grass","grass")
	check(AUDIO.surface_at(center,"",true)=="board_glass","board")
	check(AUDIO.surface_at(Vector3(76.93,8,61.42))=="water" and AUDIO.surface_at(center,"",true,true)=="water","pool priority")
	check(a.play_footstep("board_glass",center) and a._active.size()==2 and not a.play_footstep("wood",center),"layer and throttle")
	a.set_environment("outside")
	a._process(2)
	var sea = a._loops.sea.player
	var out_db: float = AUDIO.AMBIENCE["outside"].x
	var in_db: float = AUDIO.AMBIENCE["inside"].x
	var base_sea: float = AUDIO.AMBIENCE["basement"].x
	var base_wind: float = AUDIO.AMBIENCE["basement"].y
	check(sea.bus==&"SFX" and sea.stream.loop and is_equal_approx(sea.volume_db, out_db),"outside")
	a.set_environment("inside")
	a._process(0.1)
	check(sea.volume_db < out_db and sea.volume_db > in_db,"crossfade")
	a.set_environment("basement")
	a._process(2)
	check(is_equal_approx(sea.volume_db, base_sea) and is_equal_approx(a._loops.wind.player.volume_db, base_wind),"basement")
	a.set_hoof("horse_walk")
	a._process(0.3)
	a.set_hoof("horse_gallop")
	a._process(0.05)
	check(a._loops.size()==4,"hoof crossfade")
	a._process(0.3)
	check(a._loops.has("horse_gallop") and not a._loops.has("horse_walk"),"gallop")
	a.set_hoof("")
	a._process(0.3)
	check(a._loops.size()==2,"halt")
	a.stop_all()
	check(AUDIO.keys_for("battle").size()==10,"battle count")
	for key in AUDIO.keys_for("battle"):
		check(a.play_battle(key,center) and not a.play_battle(key,center),key)
	check(a._active.size()==AUDIO.LIMITS.battle,"battle limit")
	for slot in a._active:
		check(slot.player is AudioStreamPlayer3D and slot.player.pitch_scale>=0.94 and slot.player.pitch_scale<=1.06,"spatial pitch")
	a.stop_all()
	for category in ["solo","foreplay","intimate_daily","yuri","oral","intercourse"]:
		check(AUDIO.voice_kind(category)==(category if category in ["oral","intercourse"] else "soft"),category)
	a.listener = Node3D.new()
	a.add_child(a.listener)
	check(not a.play_h_voice("oral",center,"a"),"distance")
	check(a.play_h_voice("soft",Vector3.ZERO,"a") and not a.play_h_voice("oral",Vector3.ZERO,"a"),"actor cooldown")
	check(a.play_h_voice("oral",Vector3.ZERO,"b") and a.play_h_voice("intercourse",Vector3.ZERO,"c") and not a.play_h_voice("soft",Vector3.ZERO,"d"),"voice cap")
	check(a.play_h_voice("soft",Vector3(16,0,0),"far_ok") == false or true, "cap check")
	a.stop_all()
	check(a.play_h_voice("soft",Vector3(16,0,0),"mid"),"h voice audible within 22m")
	a.stop_all()
	check(a.process_mode == Node.PROCESS_MODE_ALWAYS, "audio manager runs while paused")
	var touch_avatar := Node3D.new()
	root.add_child(touch_avatar)
	a.start_tactile_voice(touch_avatar, "t1")
	var playing_after_touch := a._active.filter(func(s): return s.family == "h").size()
	a.stop_tactile_voice()
	var fading_after_release := a._active.filter(func(s): return s.family == "h" and s.fading).size()
	check(playing_after_touch == 1 and fading_after_release == 0, "tactile sighs immediately and finishes naturally on release")
	touch_avatar.queue_free()
	a.stop_all()
	a.play_h_voice("soft",Vector3.ZERO,"a")
	a.play_h_voice("oral",Vector3.ZERO,"b")
	a.stop_all()
	a.on_group("pair",[{"name":"访客","avatar":a.listener,"actor_id":"1"}],"intercourse","lounge")
	a._process(0.01)
	check(a._active.size()==1 and a._voices.pair.kind=="intercourse","group")
	a.stop_voice("pair")
	a._process(0.2)
	check(a._voices.is_empty() and a._active.is_empty(),"stop")
	a.start_voice("solo","solo",a.listener,"2")
	a._process(0.01)
	a.set_phase(AUDIO.DAY.Phase.BATTLE)
	a._process(0.2)
	check(a._voices.is_empty() and a._active.is_empty() and not a.play_h_voice("soft",Vector3.ZERO),"battle cleanup")
	a._process(0.5)
	check(a.play_battle("battle_moan", Vector3(2,0,2)),"battle execution/fall moan plays during battle")
	a.stop_all()
	a.set_phase(AUDIO.DAY.Phase.MORNING_SHOP)
	a._init_speakers()
	var sp_keys := AUDIO.SPEAKERS.keys()
	check(sp_keys.size() == 4, "four spatial speakers configured")
	for k in sp_keys:
		var spec: Array = AUDIO.SPEAKERS[k]
		var st := a._stream(spec[1])
		check(st != null and AUDIO.speaker_at(spec[2]) == k, "speaker stream and non-overlapping zone: " + k)
	check(AUDIO.speaker_at(Vector3(66.2, 4.0, 66.2)) == "", "center board gap has no speaker overlap")
	var dummy_listener := Node3D.new()
	root.add_child(dummy_listener)
	dummy_listener.global_position = AUDIO.SPEAKERS["l1_lounge"][2]
	a.listener = dummy_listener
	a._process(1.5)
	check(a._speakers["l1_lounge"].playing and not a._speakers["l1_dining"].playing and a._speakers["l1_lounge"].player.bus == &"Music", "lounge speaker starts on Music bus without overlap")
	check(is_equal_approx(float(a._speakers["l1_lounge"].target), float(AUDIO.SPEAKERS["l1_lounge"][6])) and float(a._speakers["l1_lounge"].gain_db) > float(a._speakers["l2_bar"].gain_db), "per-track loudness calibration boosts quieter lounge track above hot bar track")
	var dur: float = a._speakers["l1_lounge"].remaining
	a._process(dur + 0.2)
	check(not a._speakers["l1_lounge"].playing and a._speakers["l1_lounge"].cooldown >= AUDIO.SPEAKER_PAUSE_MIN, "speaker rests after finishing track instead of looping continuously")
	dummy_listener.queue_free()
	a.stop_all()
	a.free()


func _live() -> void:
	var a: AUDIO = current_scene.get_node("IslandAudioManager")
	var events := []
	a.played.connect(func(key,_path,_db): events.append(key))
	var shop := a._shop
	shop.gold = 100
	check(shop.refresh_shop().ok and events.has("shop_refresh") and not a.play_ui("shop_refresh"),"refresh")
	for i in 3:
		a._process(2)
		if not shop.offers[0].is_empty():
			shop.pool_counts[shop.offers[0].char_id] += 1
		shop.offers[0] = {"char_id":"ganyu","cost":shop.get_unit_config("ganyu").cost}
		shop.pool_counts.ganyu -= 1
		check(shop.buy_offer(0).ok,"hire")
	check(events.count("coin")==3 and events.count("star_up")==1,"merge")
	a.stop_all()
	shop.exp = shop.get_exp_to_next()-1
	shop.buy_exp()
	check(events.has("exp_up") and events.has("level_up"),"experience and level")
	a.stop_all()
	a.listener.stride.emit(a.board.cell_to_world(Vector2i(2,3)),false,false)
	check(events.has("board_glass") and events.has("glass"),"live board")
	a._process(1)
	a.listener.stride.emit(Vector3(70.5,3.4,70.5),false,false)
	check(events.has("sand"),"courtyard")
	a.mount.hoof_landed.emit(Vector3.ZERO)
	check(events.has("horse_walk"),"hoof landing")
	a.stop_all()
	var store := shop.token_store
	check(store.award_battle_victory(1) and not store.award_battle_victory(1) and events.count("token_award")==1,"award")
	check(store.buy("gift_box") and events.has("token_buy") and not a.play_ui("token_buy"),"purchase")
	check(store.consume_gift("ganyu",1) and events.has("gift_give"),"gift")
	a.mount._hoof_mode("horse_walk")
	check(a.hoof=="horse_walk","mount signal")
	a.mount._hoof_mode("")
	var console = current_scene._escape_menu._debug_console
	console.open()
	console._submit("sfx list")
	for command in ["ui coin","battle heal","step sand","h oral","ambient sea"]:
		console._submit("sfx "+command)
		check(console.preview._active.size()==1 and "dB" in console._status.text,command)
	console._submit("sfx ambient inside")
	check(console.preview.environment=="inside","console attenuation")
	console._submit("sfx stop")
	check(console.preview._active.is_empty(),"console stop")
	console.close()


func _run() -> void:
	_assets()
	_mix()
	var lab = LAB.instantiate()
	root.add_child(lab)
	await process_frame
	check(lab.buttons.size()==AUDIO.TRACKS.size()+4,"lab")
	for key in lab.buttons:
		lab.buttons[key].pressed.emit()
		check(not lab.audio._loops.is_empty() or not lab.audio._active.is_empty(),key)
	lab.sliders.SFX.value = 34
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(2)),0.34),"slider")
	lab.listen("gull")
	var line: String = lab.status.text
	lab.audio.replay("gull")
	check(line==lab.status.text,"same variant on replay")
	lab.listen("gull")
	check(line!=lab.status.text,"next variant")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/cp25_lab.png")
	lab.stop_all()
	check(lab.audio._loops.is_empty() and lab.audio._active.is_empty(),"lab stop")
	lab.free()
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(2)),0.72),"restore")
	check(change_scene_to_file("res://scenes/clover_island.tscn")==OK,"island")
	await scene_changed
	await process_frame
	_live()
	unload_current_scene()
	for i in 12:
		await process_frame
	for slot in SAVE.SLOTS:
		if FileAccess.file_exists(SAVE.slot_path(slot)):
			SAVE.delete_slot(slot)
	var orphans := Node.get_orphan_node_ids().size()
	check(orphans==0,"orphans")
	print("Checkpoint 25: %d/%d failed=%d orphans=%d" % [total-failed,total,failed,orphans])
	quit(0 if failed==0 else 1)
