class_name AutochessBubbleDirector
extends RefCounted
## Dialogue selection and wall-clock scheduling. Speakers and visibility come from the villa.

const DATA_PATH := "res://data/autochess/villa_bubble_lines.json"
const MAX_ACTIVE_BUBBLES := 2
const RECENT_LIMIT := 4
const FADE_IN := 0.18
const FADE_OUT := 0.35
const PERSONA_EVENTS := {
	"endure_pause": 0.40, "solo_masturbate": 0.35, "tactile_hold": 0.35,
	"tactile_climax": 0.65, "approach_player": 0.60, "daily_flavor": 0.35,
}
const BYSTANDER_CHANCE := 0.38
const PAIR_CHANCE := 0.60
const DIALOGUE_CHANCE := 0.60
const CROSS_FACTION_CHANCE := 0.50
const OVERRIDE_CHANCE := 0.45
const BATTLE_PREP_CHANCE := 0.55
const BATTLE_PREP_BANTER_CHANCE := 0.28
const CORPSE_CARRY_CHANCE := 0.65
const LIVELY_CONTRAST_CHANCE := 0.40
const CARRY_CROSS_FACTION_CHANCE := 0.25
const BUG_REACTION_CHANCE := 0.65


var data: Dictionary = {}
var active_bubbles: Array[Dictionary] = []
var pending_replies: Array[Dictionary] = []
var actor_cooldowns: Dictionary[String, float] = {}
var recent_templates: Dictionary[String, Array] = {}
var seen_bystanders: Dictionary[String, Dictionary] = {}
var rng := RandomNumberGenerator.new()
var clock := 0.0
var next_independent_at := 0.0
var _next_id := 1


func _init(seed := -1) -> void:
	if seed >= 0:
		rng.seed = seed
	else:
		rng.randomize()


func load_data() -> bool:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(DATA_PATH)) != OK or not json.data is Dictionary:
		return false
	var library: Dictionary = json.data
	if int(library.get("schema", 0)) != 1:
		return false
	for key in ["wildcards", "zone_names", "personality_map", "personalities", "paired_single", "character_overrides"]:
		if not library.get(key) is Dictionary or library[key].is_empty():
			return false
	for key in ["paired_dialogues", "paired_cross_faction"]:
		if not library.get(key) is Array or library[key].is_empty():
			return false
	data = library
	return true


func can_request(actor_id: String, bypass := false) -> bool:
	return (not data.is_empty() and not actor_id.is_empty()
		and active_bubbles.size() + pending_replies.size() < MAX_ACTIVE_BUBBLES
		and (bypass or (clock >= next_independent_at and clock >= actor_cooldowns.get(actor_id, 0.0))))


func request(event_key: String, speaker: Dictionary, event_uid := "", context: Dictionary = {}, ongoing := false) -> Dictionary:
	var actor_id: String = speaker.get("actor_id", "")
	var bypass := event_key == "tactile_climax"
	if not can_request(actor_id, bypass) or not PERSONA_EVENTS.has(event_key):
		return {}
	var chance := 0.25 if ongoing and event_key == "solo_masturbate" else float(PERSONA_EVENTS[event_key])
	if rng.randf() >= chance:
		return {}
	var raw := select_template(actor_id, speaker.char_id, event_key)
	return _show(speaker, event_uid, raw, _theme(event_key), context, true)


static func bystander_tier(desire: float) -> String:
	if desire < 35.0:
		return "bystander_low"
	return "bystander_mid" if desire < 60.0 else "bystander_high"


func request_bystander(speaker: Dictionary, event_uid: String, desire: float, context: Dictionary) -> Dictionary:
	var actor_id: String = speaker.get("actor_id", "")
	if actor_id.is_empty() or event_uid.is_empty() or data.is_empty():
		return {}
	var seen: Dictionary = seen_bystanders.get_or_add(event_uid, {})
	if seen.has(actor_id) or not can_request(actor_id):
		return {}
	seen[actor_id] = true
	if rng.randf() >= BYSTANDER_CHANCE:
		return {}
	var tier := bystander_tier(desire)
	var raw := select_template(actor_id, speaker.char_id, tier)
	var bubble := _show(speaker, event_uid, raw, _theme(tier), context, true)
	if not bubble.is_empty():
		bubble.tier = tier
	return bubble


func request_pair(event_uid: String, first: Dictionary, second: Dictionary, category: String, zone_id: String) -> Dictionary:
	if not can_request(first.get("actor_id", "")) or rng.randf() >= PAIR_CHANCE:
		return {}
	var context := {"partner": second.get("name", ""), "zone_id": zone_id}
	var dialogue := rng.randf() < DIALOGUE_CHANCE
	if (dialogue and not second.is_empty() and second.get("visible", true)
			and active_bubbles.is_empty() and pending_replies.is_empty()):
		var cross: bool = (first.get("faction") == "ally" and second.get("faction") == "enemy") \
			or (first.get("faction") == "enemy" and second.get("faction") == "ally")
		var cross_pool := cross and rng.randf() < CROSS_FACTION_CHANCE
		var lines: Array = data.paired_cross_faction if cross_pool else data.paired_dialogues.filter(
			func(row): return category in row.get("categories", []))
		var options := lines.filter(func(row): return not _is_recent(first.actor_id, row.a) and not _is_recent(second.actor_id, row.b))
		if options.is_empty():
			options = lines.filter(func(row): return not _is_latest(first.actor_id, row.a) and not _is_latest(second.actor_id, row.b))
		if not options.is_empty():
			var turn: Dictionary = options[rng.randi_range(0, options.size() - 1)]
			var bubble := _show(first, event_uid, turn.a, "flirt", context, true)
			if not bubble.is_empty():
				bubble.cross_faction = cross_pool
				pending_replies.append({"event_uid": event_uid, "delay": rng.randf_range(2.6, 3.4),
					"actor_id": second.actor_id, "char_id": second.char_id, "partner_name": first.get("name", ""),
					"zone_id": zone_id, "raw_text": turn.b, "theme": "flirt"})
			return bubble
	var pool: Array = data.paired_single.get(category, data.paired_single.generic)
	return _show(first, event_uid, _pick_raw(first.actor_id, pool), "flirt", context, true)


func request_battle_prep(speaker: Dictionary, opponent: Dictionary = {}) -> Dictionary:
	var actor_id: String = speaker.get("actor_id", "")
	var bp: Dictionary = data.get("battle_prep", {})
	if bp.is_empty() or not can_request(actor_id) or rng.randf() >= BATTLE_PREP_CHANCE:
		return {}
	var event_uid := "battle_prep"
	if (not opponent.is_empty() and opponent.get("visible", true)
			and active_bubbles.is_empty() and pending_replies.is_empty()
			and rng.randf() < BATTLE_PREP_BANTER_CHANCE):
		var banter: Array = bp.get("banter", [])
		var options := banter.filter(func(row): return not _is_recent(actor_id, row.a) and not _is_recent(opponent.actor_id, row.b))
		if options.is_empty():
			options = banter
		if not options.is_empty():
			var turn: Dictionary = options[rng.randi_range(0, options.size() - 1)]
			var bubble := _show(speaker, event_uid, turn.a, "flirt", {"partner": opponent.get("name", ""), "zone_id": "l1_courtyard"}, true)
			if not bubble.is_empty():
				bubble.battle_prep_banter = true
				pending_replies.append({"event_uid": event_uid, "delay": rng.randf_range(2.6, 3.4),
					"actor_id": opponent.actor_id, "char_id": opponent.char_id, "partner_name": speaker.get("name", ""),
					"zone_id": "l1_courtyard", "raw_text": turn.b, "theme": "flirt"})
			return bubble
	var side := "enemy" if speaker.get("faction", "ally") == "enemy" else "ally"
	var class_key := "%s_%s" % [side, String(speaker.get("class_id", ""))]
	var class_pool: Array = bp.get("classes", {}).get(class_key, [])
	var meta_pool: Array = bp.get("meta", [])
	var side_pool: Array = bp.get(side, [])
	var roll := rng.randf()
	var pool: Array = class_pool if (roll < 0.45 and not class_pool.is_empty()) else (meta_pool if (roll < 0.75 and not meta_pool.is_empty()) else side_pool)
	if pool.is_empty():
		pool = side_pool if not side_pool.is_empty() else meta_pool
	var raw := _pick_raw(actor_id, pool)
	return _show(speaker, event_uid, raw, "flirt", {"zone_id": "l1_courtyard"}, true)


func request_corpse_carry(speaker: Dictionary) -> Dictionary:
	var actor_id: String = speaker.get("actor_id", "")
	var cc: Dictionary = data.get("corpse_carry", {})
	if cc.is_empty() or not can_request(actor_id) or rng.randf() >= CORPSE_CARRY_CHANCE:
		return {}
	var target_char_id: String = String(speaker.get("target_char_id", ""))
	var target_is_lively: bool = data.personality_map.get(target_char_id, "") == "lively"
	var mode: String = String(speaker.get("transport", "drag"))
	var pool: Array = []
	if target_is_lively and rng.randf() < LIVELY_CONTRAST_CHANCE:
		pool = cc.get("lively_contrast", [])
	elif speaker.get("cross_faction", false) and rng.randf() < CARRY_CROSS_FACTION_CHANCE:
		pool = cc.get("cross_faction", [])
	if pool.is_empty():
		pool = cc.get(mode, cc.get("drag", []))
	var raw := _pick_raw(actor_id, pool)
	return _show(speaker, "corpse_carry", raw, "flirt",
		{"target": String(speaker.get("target_name", "")), "zone_id": String(speaker.get("zone_id", "b1_spa"))}, true)


func request_interaction(speaker: Dictionary, line: String, immediate := false) -> Dictionary:
	if not can_request(str(speaker.get("actor_id", "")), immediate):
		return {}
	return _show(speaker, "", line, "calm", {}, true)


func request_bug_reaction(subkind: String, speaker: Dictionary, context: Dictionary = {}) -> Dictionary:
	var actor_id: String = speaker.get("actor_id", "")
	var br: Dictionary = data.get("bug_reactions", {})
	if br.is_empty() or not can_request(actor_id, true) or clock < actor_cooldowns.get(actor_id, 0.0):
		return {}
	if rng.randf() >= BUG_REACTION_CHANCE:
		return {}
	var char_id: String = String(speaker.get("char_id", ""))
	var ov: Array = br.get("overrides", {}).get(char_id, {}).get(subkind, [])
	var base_pool: Array = br.get(subkind, br.get("bug_interrupted", []))
	var pool: Array = ov if (not ov.is_empty() and rng.randf() < 0.55) else base_pool
	var raw := _pick_raw(actor_id, pool)
	return _show(speaker, "bug:" + subkind, raw, "meta", context, true)


func step(delta: float, reply_visible: Callable = Callable()) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	clock += delta
	for i in range(active_bubbles.size() - 1, -1, -1):
		active_bubbles[i].remaining -= delta
		if active_bubbles[i].remaining <= 0.0:
			active_bubbles.remove_at(i)
	for i in range(pending_replies.size() - 1, -1, -1):
		var reply := pending_replies[i]
		reply.delay -= delta
		if reply.delay > 0.000001:
			continue
		pending_replies.remove_at(i)
		if not reply_visible.is_valid() or reply_visible.call(reply.actor_id, reply.event_uid):
			_show(reply, reply.event_uid, reply.raw_text, reply.theme,
				{"partner": reply.partner_name, "zone_id": reply.zone_id}, false)


func cancel_event(event_uid: String) -> void:
	for i in range(pending_replies.size() - 1, -1, -1):
		if pending_replies[i].event_uid == event_uid:
			pending_replies.remove_at(i)
	seen_bystanders.erase(event_uid)


func clear_all() -> void:
	active_bubbles.clear()
	pending_replies.clear()


func select_template(actor_id: String, char_id: String, event_key: String) -> String:
	var personality: String = data.personality_map.get(char_id, "composed")
	var persona: Array = data.personalities.get(personality, data.personalities.composed).get(event_key, [])
	var override: Array = data.character_overrides.get(char_id, {}).get(event_key, [])
	var use_override := not override.is_empty() and rng.randf() < OVERRIDE_CHANCE
	var preferred := override if use_override else persona
	var alternate := persona if use_override else override
	var fresh := preferred.filter(func(raw): return not _is_recent(actor_id, raw))
	if fresh.is_empty():
		fresh = alternate.filter(func(raw): return not _is_recent(actor_id, raw))
	if not fresh.is_empty():
		return fresh[rng.randi_range(0, fresh.size() - 1)]
	return _pick_raw(actor_id, preferred + alternate)


func expand_template(raw: String, context: Dictionary) -> String:
	var line := raw
	for token: String in data.wildcards:
		# Each token in a line shares one draw. Expand built-in fields after wildcard
		# substitution so a wildcard such as excuse can reference the location.
		if line.contains("{" + token + "}"):
			var words: Array = data.wildcards[token]
			if not words.is_empty():
				line = line.replace("{" + token + "}", String(words[rng.randi_range(0, words.size() - 1)]))
	var zone: String = data.zone_names.get(context.get("zone_id", ""), data.zone_names.default)
	var partner: String = context.get("partner", "")
	var target: String = context.get("target", "")
	return line.replace("{partner}", partner if not partner.is_empty() else "你") \
		.replace("{target}", target if not target.is_empty() else "她") \
		.replace("{master}", "主人").replace("{place}", zone).strip_edges()


func _show(speaker: Dictionary, event_uid: String, raw: String, theme: String,
		context: Dictionary, independent: bool) -> Dictionary:
	if raw.is_empty() or active_bubbles.size() >= MAX_ACTIVE_BUBBLES:
		return {}
	var text := expand_template(raw, context)
	if text.is_empty() or text.contains("{") or text.contains("}"):
		return {}
	var id: String = speaker.actor_id
	var duration := FADE_IN + rng.randf_range(3.2, 4.2) + FADE_OUT
	var bubble := {"bubble_id": _next_id, "actor_id": id, "char_id": String(speaker.get("char_id", "")),
		"event_uid": event_uid, "text": text, "raw_text": raw, "theme": theme, "remaining": duration, "duration": duration}
	_next_id += 1
	active_bubbles.append(bubble)
	actor_cooldowns[id] = maxf(actor_cooldowns.get(id, 0.0), clock + rng.randf_range(14.0, 20.0))
	if independent:
		next_independent_at = maxf(next_independent_at, clock + rng.randf_range(3.5, 5.0))
	var recent: Array = recent_templates.get_or_add(id, [])
	recent.append(raw)
	if recent.size() > RECENT_LIMIT:
		recent.pop_front()
	return bubble


func _is_recent(actor_id: String, text: String) -> bool:
	return text in recent_templates.get(actor_id, [])


func _is_latest(actor_id: String, text: String) -> bool:
	var recent: Array = recent_templates.get(actor_id, [])
	return not recent.is_empty() and recent[-1] == text


func _pick_raw(actor_id: String, pool: Array) -> String:
	if pool.is_empty():
		return ""
	var fresh := pool.filter(func(raw): return not _is_recent(actor_id, raw))
	if not fresh.is_empty():
		return fresh[rng.randi_range(0, fresh.size() - 1)]
	var recent: Array = recent_templates.get(actor_id, [])
	for text: String in recent:
		if text in pool and not _is_latest(actor_id, text):
			return text
	return pool[rng.randi_range(0, pool.size() - 1)]


static func _theme(event_key: String) -> String:
	return "calm" if event_key in ["bystander_low", "daily_flavor", "endure_pause"] else "flirt"
