class_name VrmExpressionDriver
extends RefCounted

const MMD_EXPRESSIONS_PATH := "res://data/autochess/mmd_vmd_expressions.json"
const PRESET_CHANNELS := [
	"blink", "blinkLeft", "blinkRight",
	"aa", "ih", "ou", "ee", "oh",
	"happy", "relaxed", "angry", "sad", "surprised",
	"lookUp", "lookDown", "lookLeft", "lookRight",
]
const BLUSH_ALIASES := ["照れ", "頬染め", "赤面", "照れ2", "照れ２", "blush", "tere", "cheek"]
const MESH_FALLBACK_ALIASES := {
	"blink": ["まばたき", "まばたき２", "まばたき2", "blink", "eye_close"],
	"blinkLeft": ["ウィンク", "ウィンク２", "wink", "blinkleft"],
	"blinkRight": ["ウィンク右", "ｳｨﾝｸ２右", "ウィンク２右", "wink_r", "blinkright"],
	"aa": ["あ", "あ２", "aa"],
	"ih": ["い", "い１", "ih"],
	"ou": ["う", "ou"],
	"ee": ["え", "ee"],
	"oh": ["お", "oh"],
	"happy": ["笑い", "にこり", "喜び", "にやり", "happy", "smile"],
	"relaxed": ["なごみ", "じと目", "慈愛", "relaxed", "eye_tired"],
	"angry": ["怒り", "怒り眉", "真面目", "ｷﾘｯ", "angry"],
	"sad": ["困る", "悲しい", "sad"],
	"surprised": ["びっくり", "驚かす", "surprised"],
	"blush": BLUSH_ALIASES,
	"wince": ["はぅ", "恥ずかしい"],
}

static var _vmd_cache_loaded := false
static var _vmd_tracks: Dictionary = {}

# channel_name -> Array[{ "mesh": MeshInstance3D, "index": int, "weight": float }]
var _bindings: Dictionary = {}
# Unique controlled blendshape slots so we reset cleanly before each frame's accumulation
var _controlled_slots: Array[Dictionary] = []
var _last_applied: Dictionary = {}
var _bound := false
var _blink_clock := 0.0
var _prev_clip_time := -1.0


static func ensure_vmd_loaded() -> void:
	if _vmd_cache_loaded:
		return
	_vmd_cache_loaded = true
	if not FileAccess.file_exists(MMD_EXPRESSIONS_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MMD_EXPRESSIONS_PATH))
	if parsed is Dictionary and parsed.get("tracks") is Dictionary:
		_vmd_tracks = parsed.tracks


static func has_vmd_track(motion_basename: String) -> bool:
	ensure_vmd_loaded()
	return _vmd_tracks.has(motion_basename)


static func get_vmd_track_count() -> int:
	ensure_vmd_loaded()
	return _vmd_tracks.size()


func bind(character: Node3D) -> bool:
	_bindings.clear()
	_controlled_slots.clear()
	_last_applied.clear()
	_bound = false
	if character == null:
		return false
	ensure_vmd_loaded()
	var slot_seen := {}
	var anim_player: AnimationPlayer = character.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim_player != null:
		var root_node: Node = anim_player.get_node_or_null(anim_player.root_node)
		if root_node == null:
			root_node = anim_player.get_parent()
		for channel: String in PRESET_CHANNELS:
			if not anim_player.has_animation(channel):
				continue
			var anim := anim_player.get_animation(channel)
			if anim == null:
				continue
			var entries: Array[Dictionary] = []
			for ti in anim.get_track_count():
				if anim.track_get_type(ti) != Animation.TYPE_BLEND_SHAPE:
					continue
				var tpath := anim.track_get_path(ti)
				var mesh_node := root_node.get_node_or_null(NodePath(tpath.get_concatenated_names())) as MeshInstance3D
				if mesh_node == null or mesh_node.mesh == null:
					continue
				var bs_name := String(tpath.get_concatenated_subnames())
				var bs_idx := mesh_node.find_blend_shape_by_name(bs_name)
				if bs_idx < 0:
					continue
				var max_w := 1.0
				var key_count := anim.track_get_key_count(ti)
				if key_count > 0:
					var found := 0.0
					for ki in key_count:
						found = maxf(found, absf(float(anim.track_get_key_value(ti, ki))))
					if found > 0.001:
						max_w = found
				var entry := {"mesh": mesh_node, "index": bs_idx, "weight": max_w}
				entries.append(entry)
				var slot_key := "%d:%d" % [mesh_node.get_instance_id(), bs_idx]
				if not slot_seen.has(slot_key):
					slot_seen[slot_key] = true
					_controlled_slots.append({"mesh": mesh_node, "index": bs_idx})
			if not entries.is_empty():
				_bindings[channel] = entries

	# Fallback mesh blendshape scan for any empty VRM presets plus optional blush
	var meshes: Array[MeshInstance3D] = []
	for node in character.find_children("*", "MeshInstance3D", true, false):
		var mn := node as MeshInstance3D
		if mn != null and mn.mesh is ArrayMesh and (mn.mesh as ArrayMesh).get_blend_shape_count() > 0:
			meshes.append(mn)
	for channel: String in MESH_FALLBACK_ALIASES:
		if _bindings.has(channel):
			continue
		var aliases: Array = MESH_FALLBACK_ALIASES[channel]
		var found_entries: Array[Dictionary] = []
		for mesh_node in meshes:
			var am := mesh_node.mesh as ArrayMesh
			var count: int = am.get_blend_shape_count()
			var picked := -1
			for alias: String in aliases:
				for bi in count:
					var bname := String(am.get_blend_shape_name(bi))
					if bname == alias or bname.to_lower() == alias:
						picked = bi
						break
				if picked >= 0:
					break
			if picked < 0 and channel == "blush":
				for bi in count:
					var bname := String(am.get_blend_shape_name(bi))
					var lower := bname.to_lower()
					for alias: String in aliases:
						if lower.contains(alias):
							picked = bi
							break
					if picked >= 0:
						break
			if picked >= 0:
				found_entries.append({"mesh": mesh_node, "index": picked, "weight": 1.0})
				var slot_key := "%d:%d" % [mesh_node.get_instance_id(), picked]
				if not slot_seen.has(slot_key):
					slot_seen[slot_key] = true
					_controlled_slots.append({"mesh": mesh_node, "index": picked})
		if not found_entries.is_empty():
			_bindings[channel] = found_entries

	# Fallback >_< (wince) for the 15 VRMs without はぅ/恥ずかしい: combine ウィンク２ + ウィンク２右
	if not _bindings.has("wince"):
		var wince_pair: Array[Dictionary] = []
		for mesh_node in meshes:
			var am := mesh_node.mesh as ArrayMesh
			for bi in am.get_blend_shape_count():
				var bn := am.get_blend_shape_name(bi)
				if bn == "ウィンク２" or bn == "ウィンク２右" or bn == "ｳｨﾝｸ２右":
					wince_pair.append({"mesh": mesh_node, "index": bi, "weight": 1.0})
					var sk := "%d:%d" % [mesh_node.get_instance_id(), bi]
					if not slot_seen.has(sk):
						slot_seen[sk] = true
						_controlled_slots.append({"mesh": mesh_node, "index": bi})
		if not wince_pair.is_empty():
			_bindings["wince"] = wince_pair

	# If blink preset was still empty (e.g. Noelle VRM), synthesize blink from blinkLeft + blinkRight
	if not _bindings.has("blink") and (_bindings.has("blinkLeft") or _bindings.has("blinkRight")):
		var synth: Array[Dictionary] = []
		if _bindings.has("blinkLeft"):
			synth.append_array(_bindings["blinkLeft"])
		if _bindings.has("blinkRight"):
			synth.append_array(_bindings["blinkRight"])
		_bindings["blink"] = synth

	_bound = not _bindings.is_empty()
	return _bound


func is_bound() -> bool:
	return _bound


func has_channel(channel: String) -> bool:
	return _bindings.has(channel)


func get_last_weights() -> Dictionary:
	return _last_applied.duplicate()


func reset_neutral() -> void:
	apply_weights({})


func apply_closed_eyes() -> void:
	apply_weights({"blink": 1.0, "relaxed": 0.25})


func apply_weights(weights: Dictionary) -> void:
	if not _bound:
		return
	var accum := {}
	for slot: Dictionary in _controlled_slots:
		var mesh: MeshInstance3D = slot.mesh
		if not is_instance_valid(mesh) or mesh.mesh == null:
			continue
		var key := "%d:%d" % [mesh.get_instance_id(), int(slot.index)]
		accum[key] = [mesh, int(slot.index), 0.0]
	for channel: String in weights:
		var w := clampf(float(weights[channel]), 0.0, 1.0)
		if w <= 0.0001 or not _bindings.has(channel):
			continue
		for entry: Dictionary in _bindings[channel]:
			var mesh: MeshInstance3D = entry.mesh
			if not is_instance_valid(mesh) or mesh.mesh == null:
				continue
			var key := "%d:%d" % [mesh.get_instance_id(), int(entry.index)]
			var prev: float = accum[key][2]
			accum[key][2] = minf(1.0, maxf(prev, w * float(entry.weight)))
	for item in accum.values():
		var mesh: MeshInstance3D = item[0]
		if is_instance_valid(mesh) and mesh.mesh != null:
			mesh.set_blend_shape_value(int(item[1]), float(item[2]))
	_last_applied = weights.duplicate()


func sample_for_motion(motion_path: String, clip_time: float, phase_seed := 0.0) -> Dictionary:
	if not _bound:
		return {}
	if _prev_clip_time >= 0.0:
		var dt := clip_time - _prev_clip_time
		if dt < 0.0:
			dt = maxf(0.0, clip_time)
		_blink_clock += clampf(dt, 0.0, 0.25)
	_prev_clip_time = clip_time
	var basename := motion_path.get_file().get_basename()
	var weights := {}
	if _vmd_tracks.has(basename):
		var track_data: Dictionary = _vmd_tracks[basename]
		var channels: Dictionary = track_data.get("channels", {})
		for ch: String in channels:
			var val := _eval_keyframes(channels[ch], clip_time)
			if val > 0.005:
				weights[ch] = val
		if not channels.has("blink"):
			var b := _blink_wave(_blink_clock, phase_seed, 4.2)
			if b > 0.005:
				weights["blink"] = b
	elif basename == "daily_lie_sleep":
		weights["blink"] = 1.0
		weights["relaxed"] = 0.28
	elif basename == "daily_sit_dine":
		weights["blink"] = _blink_wave(_blink_clock, phase_seed, 4.0)
		weights["happy"] = 0.18
		var chew := maxf(0.0, sin(clip_time * 3.4 + phase_seed))
		weights["aa"] = 0.14 * chew
		weights["ou"] = 0.10 * (1.0 - chew)
	elif basename == "daily_sit_talk":
		weights["blink"] = _blink_wave(_blink_clock, phase_seed, 3.9)
		weights["happy"] = 0.24
		var talk := maxf(0.0, sin(clip_time * 4.2 + phase_seed) * sin(clip_time * 1.15 + phase_seed * 0.5))
		weights["aa"] = 0.20 * talk
		weights["oh"] = 0.12 * maxf(0.0, cos(clip_time * 2.9 + phase_seed))
	elif basename.contains("_down_"):
		weights["blink"] = 1.0
		weights["sad"] = 0.22
	elif motion_path.contains("koikatsu_battle") and (basename.contains("_attack_") or basename.contains("_defense_")):
		weights["blink"] = _blink_wave(_blink_clock, phase_seed, 4.8)
		weights["angry"] = 0.28
		var strike := maxf(0.0, sin(clip_time * 2.2 + phase_seed))
		weights["aa"] = 0.20 * (strike * strike)
	elif basename.begins_with("kk_aibu_"):
		var b := _blink_wave(_blink_clock, phase_seed, 3.6)
		var breath := 0.5 + 0.5 * sin(clip_time * 3.8 + phase_seed)
		if basename.contains("climax_start"):
			weights["happy"] = 0.72
			weights["sad"] = 0.36
			weights["blush"] = 0.85
			weights["oh"] = 0.28
		elif basename.contains("climax"):
			if b > 0.005:
				weights["blink"] = b
			weights["blush"] = 0.80
			weights["sad"] = 0.26
			weights["oh"] = 0.16 + 0.10 * breath
		elif basename.contains("touch"):
			if b > 0.005:
				weights["blink"] = b
			weights["surprised"] = 0.28
			weights["sad"] = 0.14
			weights["blush"] = 0.62
			weights["aa"] = 0.14
		elif basename.contains("yield"):
			if b > 0.005:
				weights["blink"] = b
			weights["sad"] = 0.24
			weights["blush"] = 0.78
			weights["oh"] = 0.20 + 0.10 * breath
		elif basename.contains("shy"):
			if b > 0.005:
				weights["blink"] = b
			weights["sad"] = 0.18
			weights["angry"] = 0.14
			weights["blush"] = 0.68
			weights["oh"] = 0.16 + 0.08 * breath
		else:
			if b > 0.005:
				weights["blink"] = b
			weights["blush"] = 0.45
			weights["sad"] = 0.10
	elif basename.begins_with("kk_") or basename.begins_with("mmd_"):
		var ref_key := _resolve_mmd_reference_track(basename)
		if _vmd_tracks.has(ref_key):
			var track_data: Dictionary = _vmd_tracks[ref_key]
			var track_dur := maxf(1.0, float(track_data.get("duration", 30.0)))
			var sample_t := fposmod(clip_time + phase_seed * 2.5, track_dur)
			var channels: Dictionary = track_data.get("channels", {})
			for ch: String in channels:
				var val := _eval_keyframes(channels[ch], sample_t)
				if val > 0.005:
					weights[ch] = val
			if not channels.has("blink"):
				var b := _blink_wave(_blink_clock, phase_seed, 4.2)
				if b > 0.005:
					weights["blink"] = b
	else:
		var blink := _blink_wave(_blink_clock, phase_seed, 3.8)
		if blink > 0.005:
			weights["blink"] = blink
		weights["relaxed"] = 0.12
	apply_weights(weights)
	return weights


static func _resolve_mmd_reference_track(basename: String) -> String:
	# Match Koikatsu (and morphless MMD) H motions to authentic artist-authored MMD VMD facial tracks by category and role.
	if basename == "kk_ekiben_a":
		return "mmd_fca4bab1635f_b"
	if basename == "kk_ekiben_b":
		return "mmd_c63e75bc7057_a"
	var is_b := basename.ends_with("_b")
	var is_c := basename.ends_with("_c")
	var is_yuri := basename.contains("kunni") or basename.contains("ijiri") or basename.contains("guawase")
	if basename.contains("onani"):
		return "mmd_6e891982bb51_a"
	if basename.begins_with("kk_aibu_"):
		if basename.contains("chest"):
			return "mmd_0a3f6ba5f5de_a"
		if basename.contains("crotch"):
			return "mmd_6e891982bb51_a"
		if basename.contains("climax"):
			return "mmd_87e004f6db53_a"
		return "mmd_0a3f6ba5f5de_a"
	if is_yuri:
		return "mmd_86e40adc8f14_a" if is_b else ("mmd_7869c66910b9_a" if is_c else "mmd_0a3f6ba5f5de_a")
	if basename.contains("fera") or basename.contains("sakiname") or basename.contains("kuwae"):
		if is_b:
			return "mmd_781d8c87fd79_b"
		return "mmd_781d8c87fd79_a" if is_c else "mmd_16a2ecfb7781_a"
	if basename.contains("paizuri") or basename.contains("tekoki") or basename.contains("teman"):
		if is_b:
			return "mmd_0a3f6ba5f5de_b"
		return "mmd_86e40adc8f14_a" if is_c else "mmd_0a3f6ba5f5de_a"
	if basename.contains("back") or basename.contains("kouhai"):
		return "mmd_fca4bab1635f_b" if is_b else "mmd_fca4bab1635f_a"
	if basename.contains("seijoui") or basename.contains("press") or basename.contains("taimen"):
		return "mmd_1256ad646811_b" if is_b else "mmd_87e004f6db53_a"
	return "mmd_1256ad646811_b" if is_b else "mmd_1256ad646811_a"


static func _blink_wave(t: float, seed_phase: float, period: float) -> float:
	var cycle := fposmod(t + seed_phase, period)
	if cycle > 0.18:
		return 0.0
	return sin((cycle / 0.18) * PI)


static func _eval_keyframes(keys: Array, t: float) -> float:
	var count := keys.size()
	if count == 0:
		return 0.0
	if count == 1 or t <= float(keys[0][0]):
		return float(keys[0][1])
	if t >= float(keys[count - 1][0]):
		return float(keys[count - 1][1])
	var lo := 0
	var hi := count - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if float(keys[mid][0]) <= t:
			lo = mid
		else:
			hi = mid
	var t0 := float(keys[lo][0])
	var v0 := float(keys[lo][1])
	var t1 := float(keys[hi][0])
	var v1 := float(keys[hi][1])
	var dt := t1 - t0
	if dt <= 0.00001:
		return v1
	return lerpf(v0, v1, clampf((t - t0) / dt, 0.0, 1.0))
