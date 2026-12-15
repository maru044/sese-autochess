class_name IslandAudioManager
extends Node

signal played(key: String, path: String, db: float)
const ROOT := "res://assets/audio/"
const SHOP := preload("res://scripts/island/hillside_token_shop.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const SPA := preload("res://scripts/b1_spa.gd")
# Family, caption, source gain, retrigger interval, variants.
const TRACKS := {
	"sea": ["ambient", "海浪", -9, 0.1, ["ambient/sea_waves.ogg"]],
	"wind": ["ambient", "风吹树叶", -14, 0.1, ["ambient/wind_leaves.ogg"]],
	"gull": ["ambient", "海鸥", -10, 0.1, ["ambient/gull_01.wav", "ambient/gull_02.wav", "ambient/gull_03.wav", "ambient/gull_04.wav"]],
	"bird": ["ambient", "林鸟", -10, 0.1, ["ambient/bird_01.wav", "ambient/bird_02.wav"]],
	"sand": ["step", "沙滩", -5, 0.1, ["footsteps/Footsteps_Sand_Walk_01.wav", "footsteps/Footsteps_Sand_Walk_02.wav", "footsteps/Footsteps_Sand_Walk_03.wav", "footsteps/Footsteps_Sand_Walk_04.wav"]],
	"grass": ["step", "草地", -5, 0.1, ["footsteps/Footsteps_Walk_Grass_Mono_01.wav", "footsteps/Footsteps_Walk_Grass_Mono_02.wav", "footsteps/Footsteps_Walk_Grass_Mono_03.wav", "footsteps/Footsteps_Walk_Grass_Mono_04.wav"]],
	"wood": ["step", "木地板", -6, 0.1, ["footsteps/Footsteps_Wood_Walk_01.wav", "footsteps/Footsteps_Wood_Walk_02.wav", "footsteps/Footsteps_Wood_Walk_03.wav", "footsteps/Footsteps_Wood_Walk_04.wav"]],
	"board_glass": ["step", "海玻璃棋盘", -7, 0.1, ["footsteps/Footsteps_Tile_Walk_01.wav", "footsteps/Footsteps_Tile_Walk_02.wav", "footsteps/Footsteps_Tile_Walk_03.wav", "footsteps/Footsteps_Tile_Walk_04.wav"]],
	"glass": ["step", "玻璃叠音", -16, 0.1, ["footsteps/impactGlass_light_000.ogg", "footsteps/impactGlass_light_001.ogg", "footsteps/impactGlass_light_002.ogg", "footsteps/impactGlass_light_003.ogg"]],
	"water": ["step", "涉水", -4, 0.1, ["footsteps/water_step_01.wav", "footsteps/water_step_02.wav", "footsteps/water_step_03.wav", "footsteps/water_step_04.wav", "footsteps/water_step_05.wav", "footsteps/water_step_06.wav"]],
	"sea_shallow": ["step", "海边薄水", -7, 0.0, ["footsteps/sea_shallow_01.wav", "footsteps/sea_shallow_02.wav", "footsteps/sea_shallow_03.wav", "footsteps/sea_shallow_04.wav"]],
	"sea_wade": ["step", "海边涉水", -6, 0.0, ["footsteps/sea_wade_01.wav", "footsteps/sea_wade_02.wav", "footsteps/sea_wade_03.wav", "footsteps/sea_wade_04.wav", "footsteps/sea_wade_05.wav", "footsteps/sea_wade_06.wav"]],
	"sea_deep": ["step", "深水推水", -6, 0.0, ["footsteps/sea_deep_01.wav", "footsteps/sea_deep_02.wav", "footsteps/sea_deep_03.wav", "footsteps/sea_deep_04.wav"]],
	"horse_walk": ["step", "马蹄慢步", -7, 0.1, ["footsteps/horse_walk_preview.ogg"]],
	"horse_gallop": ["step", "马蹄疾驰", -7, 0.1, ["footsteps/horse_gallop_preview.ogg"]],
	"ui_click": ["ui", "海玻璃点击", -7, 0.04, ["ui_shop/glass_002.ogg"]],
	"shop_refresh": ["ui", "刷新商店", -5, 0.075, ["ui_shop/cardFan1.ogg"]],
	"coin": ["ui", "招募与出售", -5, 0.075, ["ui_shop/handleCoins.ogg", "ui_shop/handleCoins2.ogg"]],
	"star_up": ["ui", "升星", -4, 0.075, ["ui_shop/Bell_Accent14-1(High).mp3"]],
	"exp_up": ["ui", "买经验", -5, 0.075, ["ui_shop/drop_001.ogg"]],
	"level_up": ["ui", "升级", -4, 0.075, ["ui_shop/confirmation_002.ogg"]],
	"token_award": ["ui", "胜利令牌", -4, 0.075, ["ui_shop/Bell_Accent16-2(Low).mp3"]],
	"token_buy": ["ui", "砂糖商店", -5, 0.075, ["ui_shop/metalClick.ogg", "ui_shop/cardOpenPackage1.ogg"]],
	"gift_give": ["ui", "赠送礼盒", -4, 0.075, ["ui_shop/Onoma-Sparkle12-3(Chime_Only).mp3"]],
	"melee_swing": ["battle", "近战挥击", -7, 0.1, ["battle/01_melee_swing.mp3"]],
	"melee_hit": ["battle", "近战命中", -6, 0.1, ["battle/02_melee_hit.mp3"]],
	"ranged_launch": ["battle", "远程发射", -7, 0.1, ["battle/03_ranged_launch.mp3"]],
	"ranged_hit": ["battle", "远程命中", -6, 0.1, ["battle/04_ranged_hit.mp3"]],
	"shield": ["battle", "护盾", -6, 0.16, ["battle/05_shield.mp3"]],
	"heal": ["battle", "治疗", -6, 0.16, ["battle/06_heal_preview.ogg"]],
	"ultimate": ["battle", "大招", -5, 0.16, ["battle/07_ultimate_preview.mp3"]],
	"fall": ["battle", "倒地", -6, 0.16, ["battle/08_fall_preview.mp3"]],
	"battle_win": ["battle", "胜利", -4, 0.16, ["battle/09_win_preview.mp3"]],
	"battle_loss": ["battle", "失败", -4, 0.16, ["battle/10_loss_preview.mp3"]],
	"soft": ["h", "轻喘", -3, 0.25, ["h_voice/hime0072.ogg", "h_voice/hime0779.ogg"]],
	"oral": ["h", "含吮", -3, 0.35, ["h_voice/hime2561.ogg"]],
	"intercourse": ["h", "律动", -3, 0.35, ["h_voice/hime0706.ogg", "h_voice/hime0482.ogg"]],
}

const LIMITS := {"ambient":2,"step":5,"battle":9,"ui":6,"h":3}
const AMBIENCE := {"outside": Vector2(-9,-14), "terrace":Vector2(-12,-16),
	"inside":Vector2(-20,-25), "basement":Vector2(-32,-38)}
const H_VOICE_MAX_DIST := 22.0
const H_VOICE_MAX_DIST_SQ := 484.0
const VOICE_ROOT := "res://assets/audio/voice/"
const VOICE_INDEX_PATH := "res://data/autochess/villa_bubble_tts.json"
const VOICE_GAIN_DB := 0.0
const VOICE_MAX_DIST := 18.0
const VOICE_MAX_DIST_SQ := 324.0
const VOICE_CONCURRENCY := 2
const VOICE_CACHE_LIMIT := 96
const SILENCE := -72.0
const SPEAKER_TARGET_LUFS := -22.0
const SPEAKER_PAUSE_MIN := 25.0
const SPEAKER_PAUSE_MAX := 50.0
# Key -> [caption, path, world_pos, radius, min_y, max_y, gain_db]
# Gains are EBU R128 loudness-matched to SPEAKER_TARGET_LUFS (-22.0 LUFS at source).
const SPEAKERS := {
	"l1_lounge": ["L1 休息客厅音响", "music/l1_lounge.mp3", Vector3(66.2, 5.1, 56.9), 8.5, 2.6, 6.6, -8.8],
	"l1_dining": ["L1 海景餐厅音响", "music/l1_dining.mp3", Vector3(67.5, 5.1, 77.5), 8.5, 2.6, 6.6, -9.3],
	"b1_spa": ["B1 复活温泉音响", "music/b1_spa.mp3", Vector3(73.4, 1.2, 76.0), 9.5, -4.0, 2.2, -11.0],
	"l2_bar": ["L2 临海酒吧音响", "music/l2_bar.mp3", Vector3(79.4, 9.4, 66.7), 7.5, 6.8, 12.0, -16.5],
}
var listener: Node3D
var residents: Node
var board: Node
var pool: MeshInstance3D
var courtyard_sand: Callable
var mount: Node
var environment := ""
var hoof := ""
var in_battle := false
var _rng := RandomNumberGenerator.new()
var _streams := {}
var _voices := {}
var _available := {}
var _active: Array[Dictionary] = []
var _loops := {}
var _speakers := {}
var _voice_index := {}
var _voice_cache := {}
var _voice_cache_order: Array[String] = []
var _bubble_voices: Array[Dictionary] = []
var _cooldowns := {}
var _variants := {}
var _clock := 0.0
var _zone_in := 0.0
var _bird_in := 8.0
var _level := 0
var _shop: DAY.SHOP
var _headless := DisplayServer.get_name() == "headless"


func _ready() -> void:
	# Keep UI clicks and fades responsive even while pause menus freeze the scene tree.
	process_mode = Node.PROCESS_MODE_ALWAYS


func bind_island(hero: Node3D, home: Node, tiles: Node, water: MeshInstance3D, horse: Node,
		shop: DAY.SHOP, day: DAY) -> void:
	listener = hero
	residents = home
	board = tiles
	pool = water
	mount = horse
	_shop = shop
	_level = shop.level
	shop.transaction_finished.connect(transaction)
	shop.token_store.token_awarded.connect(func(_day, _total): play_ui("token_award"))
	shop.token_store.item_bought.connect(func(_id): play_ui("token_buy"))
	shop.token_store.gift_given.connect(func(_id): play_ui("gift_give"))
	day.phase_changing.connect(set_phase)
	set_phase(day.get_phase())
	hero.stride.connect(_step)
	horse.hoof_changed.connect(set_hoof)
	horse.hoof_landed.connect(_hoof_landing)
	_init_speakers()
	set_environment(zone_at(hero.global_position))


func _init_speakers() -> void:
	for key in SPEAKERS:
		if _speakers.has(key):
			continue
		var spec: Array = SPEAKERS[key]
		var gain_db: float = float(spec[6])
		var player := AudioStreamPlayer3D.new()
		player.name = "Speaker_" + key
		player.bus = &"Music"
		player.position = spec[2]
		player.max_distance = float(spec[3])
		player.unit_size = 7.5
		player.max_db = gain_db + 2.0
		player.volume_db = SILENCE
		add_child(player)
		_speakers[key] = {
			"player": player,
			"path": spec[1],
			"pos": spec[2],
			"radius": float(spec[3]),
			"min_y": float(spec[4]),
			"max_y": float(spec[5]),
			"gain_db": gain_db,
			"playing": false,
			"remaining": 0.0,
			"cooldown": 1.2,
			"target": SILENCE,
		}


static func speaker_at(p: Vector3) -> String:
	for key in SPEAKERS:
		var spec: Array = SPEAKERS[key]
		var pos: Vector3 = spec[2]
		var radius: float = float(spec[3])
		if p.y < float(spec[4]) or p.y > float(spec[5]):
			continue
		if Vector2(p.x - pos.x, p.z - pos.z).length() <= radius:
			return key
	return ""


func _speaker_step(delta: float) -> void:
	if _speakers.is_empty():
		return
	var active_key := ""
	if not in_battle and is_instance_valid(listener):
		active_key = speaker_at(listener.global_position)
	for key: String in _speakers:
		var sp: Dictionary = _speakers[key]
		var player: AudioStreamPlayer3D = sp.player
		var in_zone: bool = (key == active_key)
		if bool(sp.playing):
			sp.remaining = float(sp.remaining) - delta
			var ended: bool = (_headless and float(sp.remaining) <= 0.0) or (not _headless and not player.playing)
			if ended:
				sp.playing = false
				sp.cooldown = _rng.randf_range(SPEAKER_PAUSE_MIN, SPEAKER_PAUSE_MAX)
				player.stop()
				player.volume_db = SILENCE
				sp.target = SILENCE
		else:
			if sp.cooldown > 0.0:
				sp.cooldown = maxf(0.0, sp.cooldown - delta)
			if in_zone and sp.cooldown <= 0.0:
				var stream := _stream(sp.path)
				if stream != null:
					var clip := stream.duplicate()
					if clip is AudioStreamMP3:
						clip.loop = false
					elif clip is AudioStreamOggVorbis:
						clip.loop = false
					player.stream = clip
					player.volume_db = SILENCE
					if not _headless:
						player.play()
					sp.playing = true
					sp.remaining = maxf(1.0, clip.get_length())
					played.emit("speaker:" + key, sp.path, float(sp.gain_db))
		sp.target = float(sp.gain_db) if (in_zone and bool(sp.playing)) else SILENCE
		player.volume_db = move_toward(player.volume_db, float(sp.target), 28.0 * delta)


func transaction(operation: StringName, result: Dictionary) -> void:
	if not result.get("ok",false):
		return
	match operation:
		&"refresh_shop": play_ui("shop_refresh")
		&"buy_offer":
			play_ui("coin")
			if result.stars > 1:
				play_ui("star_up")
		&"sell_bench_unit", &"sell_board_unit": play_ui("coin")
		&"buy_exp": play_ui("exp_up")
	if _shop != null:
		if _shop.level > _level and operation != &"start_new_run":
			play_ui("level_up")
		_level = _shop.level


func set_phase(next: int) -> void:
	in_battle = next == DAY.Phase.BATTLE
	if in_battle:
		_voices.clear()
		stop_bubble_voices(true)
		for slot in _active:
			if slot.family == "h":
				slot.fading = true


static func keys_for(family: String) -> PackedStringArray:
	var result := PackedStringArray()
	for key in TRACKS:
		if TRACKS[key][0] == family:
			result.append(key)
	return result


static func zone_at(p: Vector3, zone := "") -> String:
	var xz := Vector2(p.x,p.z)
	var uv := SHOP.shop_coords(xz)
	if absf(uv.x)<4.4 and uv.y>4.1 and uv.y<10 and absf(p.y-SHOP.SHOP_FLOOR)<0.6:
		return "inside"
	if zone in ["west_garden","rainforest","round_pool","seabar","spectator","northwest_walk"]:
		return "terrace"
	var radius := xz.distance_to(Vector2(66.2,66.2))
	if radius < 15.6 or not zone.is_empty():
		if p.y < 2.2:
			return "basement"
		if p.y > 6.5 and not zone.begins_with("l2_suite"):
			return "terrace"
		return "inside"
	return "outside"


static func surface_at(p: Vector3, zone := "", on_board := false, in_water := false) -> String:
	var xz := Vector2(p.x,p.z)
	if in_water or (p.y>=7.75 and p.y<=8.2 and xz.distance_to(Vector2(76.93,61.42))<1.32):
		return "water"
	if on_board:
		return "board_glass"
	if zone in ["west_garden","rainforest"]:
		return "grass"
	if zone_at(p,zone)!="outside":
		return "wood"
	return "sand" if p.y < 0.90 else "grass"


func _hoof_landing(point: Vector3) -> void:
	# Trim the walking recording to its first hoof strike.
	if _shot("horse_walk",point,3.0):
		_active.back().remaining = 0.28
		_active.back().trim = true


func _step(point: Vector3, running: bool, landing: bool) -> void:
	var room: String = residents.follower_location_zone_at(point)
	var surface := surface_at(point, room, board.world_to_cell(point) != board.NO_CELL,
		SPA.contains_water_point(pool, point))
	# Pools and board keep their existing sound. Only outdoor coast uses sea depth.
	if surface in ["sand", "grass"] and zone_at(point, room) == "outside" and is_instance_valid(listener) \
			and "water_surface" in listener and listener.water_surface is Callable and listener.water_surface.is_valid():
		var water_level := float(listener.water_surface.call(point))
		var depth := water_level - point.y
		if depth > 0.01:
			play_sea_footstep(depth, point, running, landing)
			return
	if surface=="wood" and absf(point.y-3.4)<=0.35 and courtyard_sand.is_valid() and courtyard_sand.call(Vector2(point.x,point.z)):
		surface = "sand"
	play_footstep(surface,point,running,landing)


func _stream(path: String) -> AudioStream:
	if not _streams.has(path):
		_streams[path] = load(ROOT+path)
	return _streams[path]


func _acquire(spatial: bool):
	var idle: Array = _available.get_or_add(spatial,[])
	if not idle.is_empty():
		return idle.pop_back()
	var player
	if spatial:
		player = AudioStreamPlayer3D.new()
		player.max_distance = 36
		player.unit_size = 8
		player.max_db = 3.0
	else:
		player = AudioStreamPlayer.new()
	player.bus = &"SFX"
	add_child(player)
	return player


func _release(slot: Dictionary) -> void:
	var player = slot.player
	player.stop()
	player.stream = null
	_available[slot.spatial].append(player)


func _shot(key: String, point := Vector3.INF, boost := 0.0, owner := "", audition := false) -> bool:
	if not TRACKS.has(key):
		return false
	var row: Array = TRACKS[key]
	var family: String = row[0]
	if not audition:
		if _cooldowns.get(key,0.0)>_clock:
			return false
		var busy := _active.filter(func(s): return s.family==family)
		if busy.size() >= LIMITS[family]:
			if key not in ["battle_win","battle_loss"]:
				return false
			_release(busy.front())
			_active.erase(busy.front())
		_cooldowns[key] = _clock + row[3]
	var paths: Array = row[4]
	var idx: int = _variants.get(key,0)
	_variants[key] = (idx+1)%paths.size()
	var path: String = paths[idx]
	var stream := _stream(path)
	if not stream:
		return false
	var spatial := point.is_finite() and not audition
	var player = _acquire(spatial)
	player.stream = stream
	player.pitch_scale = 1.0 if audition else _rng.randf_range(0.94,1.06)
	player.volume_db = row[2]+boost
	if spatial:
		player.global_position = point
		player.max_distance = H_VOICE_MAX_DIST if family=="h" else 36
		player.unit_size = 8.0 if family=="h" else 9.0
	if not _headless:
		player.play()
	_active.append({"player":player,"family":family,"owner":owner,"spatial":spatial,
		"remaining":stream.get_length()/player.pitch_scale,"fading":false})
	played.emit(key,path,player.volume_db)
	return true


func play_ui(key: String) -> bool:
	return TRACKS.has(key) and TRACKS[key][0]=="ui" and _shot(key)


func play_battle(key: String, world_pos := Vector3.INF) -> bool:
	if key == "battle_moan":
		if not world_pos.is_finite():
			return false
		var tag := "battle:%d_%d" % [roundi(world_pos.x * 10.0), roundi(world_pos.z * 10.0)]
		return play_h_voice("soft", world_pos, tag, true)
	return TRACKS.has(key) and TRACKS[key][0]=="battle" and _shot(key,world_pos)


static func sea_step_mix(depth: float) -> Vector4:
	# Four weights, with only adjacent sounds blended at each crossing.
	if depth < 0.065:
		var shallow := smoothstep(0.01, 0.055, depth)
		return Vector4(1.0 - shallow, shallow, 0.0, 0.0)
	if depth < 0.20:
		var wade := smoothstep(0.065, 0.15, depth)
		return Vector4(0.0, 1.0 - wade, wade, 0.0)
	var deep := smoothstep(0.20, 0.36, depth)
	return Vector4(0.0, 0.0, 1.0 - deep, deep)


func _begin_stride() -> bool:
	if _cooldowns.get("stride", 0.0) > _clock:
		return false
	_cooldowns.stride = _clock + 0.12
	return true


func play_sea_footstep(depth: float, world_pos: Vector3, running := false, landing := false) -> bool:
	if not _begin_stride():
		return false
	var boost := 3.0 if landing else (1.5 if running else 0.0)
	var weights := sea_step_mix(depth)
	var keys := ["sand", "sea_shallow", "sea_wade", "sea_deep"]
	var lead := 0
	for i in range(1, keys.size()):
		if weights[i] > weights[lead]:
			lead = i
	# Play the dominant layer first so it wins if the step voice budget is full.
	var ok := _shot(keys[lead], world_pos, boost + linear_to_db(sqrt(weights[lead])))
	if not ok:
		return false
	for i in range(keys.size()):
		if i != lead and weights[i] > 0.008 and _active.filter(func(slot): return slot.family == "step").size() < LIMITS.step - 1:
			_shot(keys[i], world_pos, boost + linear_to_db(sqrt(weights[i])))
	return true


func play_footstep(surface: String, world_pos: Vector3, running := false, landing := false) -> bool:
	# Ordinary wood footsteps are intentionally silent; keep the source for audition.
	if surface not in ["sand", "grass", "board_glass", "water"] or not _begin_stride():
		return false
	var ok := _shot(surface, world_pos, 3.0 if landing else (1.5 if running else 0.0))
	if ok and surface=="board_glass":
		_shot("glass",world_pos)
	return ok


static func voice_kind(category: String) -> String:
	match category:
		"soft","solo","foreplay","intimate_daily","yuri": return "soft"
		"oral": return "oral"
		"intercourse": return "intercourse"
	return ""


func play_h_voice(kind: String, world_pos: Vector3, actor_key := "", allow_in_battle := false) -> bool:
	if (in_battle and not allow_in_battle) or kind not in ["soft","oral","intercourse"] or not world_pos.is_finite():
		return false
	if is_instance_valid(listener) and listener.global_position.distance_squared_to(world_pos)>=H_VOICE_MAX_DIST_SQ:
		return false
	var tag := "voice:"+actor_key
	if _cooldowns.get(tag,0.0)>_clock:
		return false
	if not _shot(kind,world_pos,0.0,actor_key):
		return false
	_cooldowns[tag] = _clock + _active.back().remaining + _rng.randf_range(1.6,3.2)
	return true


func start_tactile_voice(avatar: Node3D, actor_key: String) -> void:
	if not is_instance_valid(avatar):
		return
	var p := avatar.global_position
	var tag := "tactile:" + actor_key
	if _cooldowns.get(tag, 0.0) <= _clock:
		if _shot("soft", p, 1.0, actor_key):
			_cooldowns[tag] = _clock + 1.4
	_voices["touch"] = {"node":avatar,"kind":"soft","actor":actor_key,"next":_clock + 3.2,"allow_in_battle":true}


func stop_tactile_voice() -> void:
	# Stop further touch loops, but let the current short sigh finish naturally.
	_voices.erase("touch")


func start_voice(uid: String, category: String, avatar: Node3D, actor_key: String) -> void:
	var kind := voice_kind(category)
	if in_battle or kind.is_empty() or not is_instance_valid(avatar):
		return
	_voices[uid] = {"node":avatar,"kind":kind,"actor":actor_key,"next":_clock,"allow_in_battle":false}


func stop_voice(uid: String) -> void:
	if not _voices.has(uid):
		return
	var actor: String = _voices[uid].actor
	_voices.erase(uid)
	for slot in _active:
		if slot.family=="h" and slot.owner==actor:
			slot.fading = true


func on_group(uid: String, speakers: Array[Dictionary], category: String, _zone: String) -> void:
	for row in speakers:
		if row.name != "主人":
			start_voice(uid, category, row.avatar, row.actor_id)
			return


func on_solo(kind: String, id: int, uid: String) -> void:
	if kind in ["solo_masturbate","remote_pulse"]:
		start_voice(uid,"soft",residents.autonomous_avatar(id),str(id))


func _voice_step() -> void:
	for uid in _voices.keys():
		var event: Dictionary = _voices[uid]
		if not is_instance_valid(event.node) or not event.node.is_inside_tree():
			stop_voice(uid)
			continue
		var p: Vector3 = event.node.global_position
		for slot in _active:
			if slot.family=="h" and slot.owner==event.actor and slot.spatial:
				slot.player.global_position = p
				if is_instance_valid(listener) and p.distance_squared_to(listener.global_position)>H_VOICE_MAX_DIST_SQ:
					slot.fading = true
		if _clock>=event.next:
			var ok_voice := play_h_voice(event.kind,p,event.actor,bool(event.get("allow_in_battle",false)))
			event.next = _clock + (1.0 if not ok_voice else 4.5)


func _loop(key: String, target: float) -> void:
	if not _loops.has(key):
		if target<=SILENCE:
			return
		var player = _acquire(false)
		var path: String = TRACKS[key][4][0]
		var stream := _stream(path).duplicate() as AudioStreamOggVorbis
		stream.loop = true
		player.stream = stream
		player.pitch_scale = 1
		player.volume_db = SILENCE
		if not _headless:
			player.play()
		_loops[key] = {"player":player,"spatial":false}
		played.emit(key,path,target)
	_loops[key].target = target


func set_environment(zone: String) -> void:
	if not AMBIENCE.has(zone):
		return
	environment = zone
	var gains: Vector2 = AMBIENCE[zone]
	_loop("sea",gains.x)
	_loop("wind",gains.y)


func set_hoof(mode: String) -> void:
	hoof = mode
	for key in ["horse_walk","horse_gallop"]:
		_loop(key,TRACKS[key][2] if key==mode else SILENCE)


func _world_step(delta: float) -> void:
	_bird_in -= delta
	_zone_in -= delta
	if _zone_in>0:
		return
	_zone_in = 0.15
	var p := listener.global_position
	var room: String = residents.follower_location_zone_at(p)
	var zone := zone_at(p,room)
	if zone!=environment:
		set_environment(zone)
	if _bird_in<=0:
		_bird_in = _rng.randf_range(12,28)
		var offset := Vector3(_rng.randf_range(-6,6),5,_rng.randf_range(-6,6))
		if room in ["west_garden","rainforest"]:
			_shot("bird",p+offset)
		elif zone in ["outside","terrace"]:
			_shot("gull",p+offset)


func _process(delta: float) -> void:
	_clock += delta
	if is_instance_valid(listener) and is_instance_valid(residents):
		_world_step(delta)
	_speaker_step(delta)
	_bubble_voice_step(delta)
	_voice_step()
	for key in _cooldowns.keys():
		if _clock>=_cooldowns[key]:
			_cooldowns.erase(key)
	for key in _loops.keys():
		var loop: Dictionary = _loops[key]
		var rate := 285.0 if key.begins_with("horse") else 38.0
		loop.player.volume_db = move_toward(loop.player.volume_db,loop.target,rate*delta)
		if loop.player.volume_db<=SILENCE and loop.target<=SILENCE:
			_release(loop)
			_loops.erase(key)
	for i in range(_active.size()-1,-1,-1):
		var slot := _active[i]
		slot.remaining -= delta
		if slot.fading or (slot.get("trim",false) and slot.remaining<=0.08):
			slot.player.volume_db -= delta*560
		if slot.player.volume_db<=SILENCE or (_headless and slot.remaining<=0) or (not _headless and not slot.player.playing):
			_release(slot)
			_active.remove_at(i)


func stop_all() -> void:
	for slot in _active:
		_release(slot)
	for loop in _loops.values():
		_release(loop)
	stop_bubble_voices(false)
	for sp in _speakers.values():
		sp.player.stop()
		sp.player.volume_db = SILENCE
		sp.playing = false
		sp.remaining = 0.0
		sp.cooldown = 1.2
		sp.target = SILENCE
	_active.clear()
	_loops.clear()
	_voices.clear()
	_cooldowns.clear()
	hoof = ""
	environment = ""


func replay(key: String) -> void:
	if TRACKS.has(key):
		for layer in (["board_glass","glass"] if key=="board_glass" else [key]):
			var count: int = TRACKS[layer][4].size()
			_variants[layer] = posmod(_variants.get(layer,0)-1,count)
	stop_all()
	preview(key)


func preview(key: String) -> bool:
	if AMBIENCE.has(key):
		if environment.is_empty():
			stop_all()
		set_environment(key)
		return true
	if key not in ["horse_walk","horse_gallop"] or hoof.is_empty() or hoof==key:
		stop_all()
	return audition(key)


func audition(key: String) -> bool:
	if not TRACKS.has(key):
		return false
	if key in ["horse_walk","horse_gallop"]:
		set_hoof(key)
		return true
	set_hoof("")
	if key == "board_glass":
		_shot("glass",Vector3.INF,0.0,"",true)
	return _shot(key,Vector3.INF,0.0,"",true)


func _ensure_voice_index() -> void:
	if not _voice_index.is_empty():
		return
	if not FileAccess.file_exists(VOICE_INDEX_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(VOICE_INDEX_PATH))
	if not parsed is Dictionary:
		return
	var sections: Dictionary = parsed.get("sections", {})
	for arr in sections.values():
		if not arr is Array:
			continue
		for item in arr:
			if item is Dictionary and item.has("bubble") and item.has("id"):
				_voice_index[String(item.bubble)] = String(item.id)


func _load_voice_stream(path: String) -> AudioStream:
	if _voice_cache.has(path):
		_voice_cache_order.erase(path)
		_voice_cache_order.append(path)
		return _voice_cache[path]
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream == null:
		return null
	if stream is AudioStreamOggVorbis:
		stream.loop = false
	_voice_cache[path] = stream
	_voice_cache_order.append(path)
	while _voice_cache_order.size() > VOICE_CACHE_LIMIT:
		var oldest: String = _voice_cache_order.pop_front()
		_voice_cache.erase(oldest)
	return stream


func play_bubble_voice(char_id: String, actor_id: String, raw_text: String, avatar: Node3D = null) -> bool:
	if in_battle or char_id.is_empty() or raw_text.is_empty():
		return false
	_ensure_voice_index()
	var line_id: String = _voice_index.get(raw_text, "")
	if line_id.is_empty():
		if ResourceLoader.exists(VOICE_ROOT + char_id + "/" + raw_text + ".ogg"):
			line_id = raw_text
		else:
			return false
	var spatial := is_instance_valid(avatar)
	if spatial and is_instance_valid(listener):
		if avatar.global_position.distance_squared_to(listener.global_position) > VOICE_MAX_DIST_SQ:
			return false
	var path := VOICE_ROOT + char_id + "/" + line_id + ".ogg"
	var stream := _load_voice_stream(path)
	if stream == null:
		return false
	for i in range(_bubble_voices.size() - 1, -1, -1):
		if String(_bubble_voices[i].actor_id) == actor_id and not actor_id.is_empty():
			var old_slot: Dictionary = _bubble_voices[i]
			if is_instance_valid(old_slot.player):
				old_slot.player.stop()
				old_slot.player.queue_free()
			_bubble_voices.remove_at(i)
	if _bubble_voices.size() >= VOICE_CONCURRENCY:
		return false
	var player: Node
	if spatial:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = &"Voice"
		p3.max_distance = VOICE_MAX_DIST
		p3.unit_size = 6.5
		p3.max_db = VOICE_GAIN_DB + 3.0
		p3.volume_db = VOICE_GAIN_DB
		p3.position = avatar.global_position + Vector3(0.0, 1.45, 0.0)
		p3.stream = stream
		add_child(p3)
		if not _headless:
			p3.play()
		player = p3
	else:
		var p2 := AudioStreamPlayer.new()
		p2.bus = &"Voice"
		p2.volume_db = VOICE_GAIN_DB
		p2.stream = stream
		add_child(p2)
		if not _headless:
			p2.play()
		player = p2
	_bubble_voices.append({
		"player": player,
		"avatar": avatar,
		"actor_id": actor_id,
		"char_id": char_id,
		"line_id": line_id,
		"remaining": maxf(0.2, stream.get_length()),
		"fading": false,
	})
	played.emit("voice:" + char_id + ":" + line_id, path, VOICE_GAIN_DB)
	return true


func stop_bubble_voices(fade := true) -> void:
	for i in range(_bubble_voices.size() - 1, -1, -1):
		var slot: Dictionary = _bubble_voices[i]
		if fade and not _headless:
			slot.fading = true
		else:
			if is_instance_valid(slot.player):
				slot.player.stop()
				slot.player.queue_free()
			_bubble_voices.remove_at(i)


func _bubble_voice_step(delta: float) -> void:
	for i in range(_bubble_voices.size() - 1, -1, -1):
		var slot: Dictionary = _bubble_voices[i]
		var player: Node = slot.player
		if not is_instance_valid(player):
			_bubble_voices.remove_at(i)
			continue
		slot.remaining = float(slot.remaining) - delta
		if player is AudioStreamPlayer3D and is_instance_valid(slot.avatar):
			player.position = slot.avatar.global_position + Vector3(0.0, 1.45, 0.0)
		if bool(slot.fading) or in_battle:
			player.volume_db = float(player.volume_db) - delta * 240.0
		var done: bool = float(player.volume_db) <= SILENCE \
			or (_headless and float(slot.remaining) <= 0.0) \
			or (not _headless and not player.playing)
		if done:
			player.stop()
			player.queue_free()
			_bubble_voices.remove_at(i)


func preview_voice(char_id: String, line_id := "") -> String:
	var target_id := line_id
	if target_id.is_empty():
		var dir_path := VOICE_ROOT + char_id
		if not DirAccess.dir_exists_absolute(dir_path):
			return ""
		var files := DirAccess.get_files_at(dir_path)
		var oggs: Array[String] = []
		for f in files:
			if f.ends_with(".ogg"):
				oggs.append(f.get_basename())
		if oggs.is_empty():
			return ""
		target_id = oggs[_rng.randi_range(0, oggs.size() - 1)]
	stop_bubble_voices(false)
	return target_id if play_bubble_voice(char_id, "preview:" + char_id, target_id, null) else ""
