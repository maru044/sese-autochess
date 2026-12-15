extends RefCounted
## Checkpoint for the player economy, isolated AI and shared phase.
## Active battle VFX and world actors are rebuilt, not stored as objects.

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const AI := preload("res://scripts/autochess/autochess_ai_opponent.gd")
const SCHEMA := 1
const RUN_PATH := "user://autochess_checkpoint20.save"
const MAX_BYTES := 2 * 1024 * 1024
const SLOTS := ["auto", "slot_1", "slot_2", "slot_3"]
const THUMBS := "res://assets/ui/menu_thumbnails/thumb_villa_%s.png"
static var slot_prefix := "autochess_"


static func slot_path(id: String) -> String:
	if id not in SLOTS:
		return ""
	return "user://" + slot_prefix + ("checkpoint20" if id == "auto" else id) + ".save"


static func thumbnail(stage: int) -> String:
	if stage < DAY.Phase.NOON_ACTIVITY:
		return THUMBS % "morning"
	if stage < DAY.Phase.POST_BATTLE_REST:
		return THUMBS % "noon_terrace"
	return THUMBS % "sunset_spa"


static func _metadata(payload: Dictionary, id: String, timestamp: float) -> Dictionary:
	var difficulty: String = payload.opponent.difficulty_id
	var name := difficulty
	var presets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AI.PRESET_PATH))
	for preset in presets.difficulties:
		if preset.id == difficulty:
			name = preset.name
			break
	var local_time := int(timestamp) + int(Time.get_time_zone_from_system().bias) * 60
	return {
		"slot_id": id, "label": "自动存档" if id == "auto" else "手动存档 0" + id.right(1),
		"saved_at": Time.get_datetime_string_from_unix_time(local_time, true).left(16),
		"timestamp": timestamp, "day": payload.player.day, "phase": payload.phase,
		"clock_text": DAY.CLOCK_TEXT[payload.phase], "difficulty_id": difficulty,
		"difficulty_name": name, "level": payload.player.level, "gold": payload.player.gold,
	}


static func save_slot(id: String, shop: SHOP, phase: DAY, ai: AI,
		assistant_history: Array = [], dialogue_history: Array = [], report: Dictionary = {}) -> bool:
	report.clear()
	var payload := capture(shop, phase, ai)
	if id not in SLOTS or payload.is_empty():
		return false
	payload.meta = _metadata(payload, id, Time.get_unix_time_from_system())
	if not assistant_history.is_empty():
		payload.assistant_history = assistant_history
	if not dialogue_history.is_empty():
		payload.dialogue_history = dialogue_history
	return write_checkpoint(payload, slot_path(id), report)


static func read_slot(id: String) -> Dictionary:
	return read_checkpoint(slot_path(id))


static func delete_slot(id: String) -> bool:
	var path := slot_path(id)
	return _safe_path(path) and DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


static func list_slots() -> Dictionary:
	var slots := {}
	var probe := SHOP.new()
	for id in SLOTS:
		var path := slot_path(id)
		var payload := read_slot(id)
		if payload.is_empty() or not probe.start_new_run(1).ok or restore_startup(payload, probe, DAY.new()) == null:
			continue
		var stamp := float(FileAccess.get_modified_time(path))
		if payload.get("meta") is Dictionary and payload.meta.get("timestamp") is float:
			var saved: float = payload.meta.timestamp
			if is_finite(saved) and saved > 0.0 and saved < 253402300799.0:
				stamp = saved
		slots[id] = _metadata(payload, id, stamp)
	return slots


static func latest_slot(slots: Dictionary = list_slots()) -> String:
	var latest := ""
	for id in slots:
		if latest.is_empty() or slots[id].timestamp > slots[latest].timestamp:
			latest = id
	return latest


static func capture(shop: SHOP, phase: DAY, ai: AI) -> Dictionary:
	if shop == null or phase == null or ai == null or shop.day <= 0:
		return {}
	var stage := phase.get_phase()
	var result := shop.get_battle_outcome(shop.day)
	# Re-enter an unsettled battle from prep with the same deterministic battle
	# seed. A settled battle instead resumes after combat and is never paid again.
	if stage == DAY.Phase.BATTLE:
		stage = DAY.Phase.BATTLE_PREP if result.is_empty() else DAY.Phase.POST_BATTLE_REST
	if stage >= DAY.Phase.ENEMY_ARRIVAL and ai.decided_day != shop.day:
		return {}
	var player := {
		"day": shop.day, "level": shop.level, "exp": shop.exp, "gold": shop.gold,
		"free_refreshes": shop.free_refreshes, "win_streak": shop.win_streak,
		"loss_streak": shop.loss_streak, "seed": shop._rng.seed, "rng_state": shop._rng.state,
		"next_instance_id": shop._next_instance_id, "pool_counts": shop.pool_counts.duplicate(true),
		"offers": shop.offers.duplicate(true), "bench": shop.bench.duplicate(true),
		"board": shop.board.duplicate(true), "battle_outcomes": shop._battle_outcomes.duplicate(true),
	}
	return {"schema": SCHEMA, "phase": stage, "player": player, "opponent": ai.snapshot(),
		"tutorial_flags": shop.tutorial_flags.duplicate(true),
		"token_store": shop.token_store.capture_snapshot()}


static func _latest_for_budget(turn: Dictionary, budget: int) -> Dictionary:
	if var_to_bytes(turn).size() <= budget:
		return turn
	# Drop alternate generations before touching the active answer or its continuations.
	var copy := turn.duplicate()
	var replies: Array = turn.get("replies", [])
	var active := int(turn.get("active", -1))
	if active >= 0 and active < replies.size() and replies[active] is Dictionary:
		copy.replies = [replies[active]]
		copy.active = 0
		if var_to_bytes(copy).size() <= budget:
			return copy
	# A very large turn is for display only. Keep a bounded preview, leaving room for
	# earlier complete turns instead of spending an entire slot on unusable context.
	var notice := "存档容量不足，本轮仅保留片段，不参与后续对话。"
	copy.result = {"save_truncated": true, "incomplete": true, "notice": notice, "status": notice}
	copy.user = str(turn.get("user", "")).left(2000)
	copy.replies = []
	copy.active = -1
	if active >= 0 and active < replies.size() and replies[active] is Dictionary:
		var reply: Dictionary = replies[active]
		var preview := str(reply.get("text", "")).left(8192)
		for part: Dictionary in reply.get("continuations", []):
			if preview.length() >= 8192:
				break
			preview += str(part.get("text", "")).left(8192 - preview.length())
		copy.replies = [{"text": preview, "note": notice}]
		copy.active = 0
	return copy if var_to_bytes(copy).size() <= budget else {}


static func _fit_history_budget(entries: Array, budget: int) -> Dictionary:
	var kept: Array = []
	var used := 0
	for i in range(entries.size() - 1, -1, -1):
		var turn: Dictionary = entries[i]
		if kept.is_empty():
			turn = _latest_for_budget(turn, budget)
		var size := var_to_bytes(turn).size()
		if turn.is_empty() or used + size > budget:
			break
		kept.append(turn)
		used += size
	kept.reverse()
	return {"kept": kept, "used": used}


static func _trim_histories(original: Dictionary) -> Dictionary:
	var payload := original.duplicate()
	var dialogue: Array = original.get("dialogue_history", [])
	var assistant: Array = original.get("assistant_history", [])
	if dialogue.is_empty() and assistant.is_empty():
		return {}
	payload["history_trimmed"] = true
	for key in ["dialogue_history", "assistant_history"]:
		if original.has(key):
			payload[key] = []
	# store_var encodes a four-byte length followed by the Variant. Only array
	# elements are missing from this exact base size; the empty headers are in it.
	var budget := MAX_BYTES - 4 - var_to_bytes(payload).size()
	if budget <= 0:
		return {}
	var d_last := 0 if dialogue.is_empty() else var_to_bytes(dialogue.back()).size()
	var a_last := 0 if assistant.is_empty() else var_to_bytes(assistant.back()).size()
	# Reserve both latest turns first. Only use 70:30 for competing demands;
	# a short or absent thread never strands the other thread's capacity.
	var a_budget := int(budget * 0.3)
	if d_last + a_last <= budget:
		a_budget = clampi(a_budget, a_last, budget - d_last)
	else:
		a_budget = clampi(a_budget, maxi(0, budget - d_last), mini(budget, a_last))
	var a := _fit_history_budget(assistant, a_budget)
	var d := _fit_history_budget(dialogue, budget - int(a.used))
	if budget - int(d.used) > a_budget:
		a = _fit_history_budget(assistant, budget - int(d.used))
	# Do not overwrite a readable slot with an apparently successful empty history.
	if (not dialogue.is_empty() and d.kept.is_empty()) or (not assistant.is_empty() and a.kept.is_empty()):
		return {}
	if not dialogue.is_empty():
		payload.dialogue_history = d.kept
	if not assistant.is_empty():
		payload.assistant_history = a.kept
	return payload


static func write_checkpoint(payload: Dictionary, path: String = RUN_PATH, report: Dictionary = {}) -> bool:
	report.clear()
	if payload.is_empty() or not _safe_path(path):
		return false
	var encoded := var_to_bytes(payload)
	var trimmed := encoded.size() + 4 > MAX_BYTES
	if trimmed:
		payload = _trim_histories(payload)
		if payload.is_empty():
			return false
		encoded = var_to_bytes(payload)
	if encoded.is_empty() or encoded.size() + 4 > MAX_BYTES:
		return false
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	# Identical to store_var; reuse the exact bytes checked above.
	file.store_32(encoded.size())
	file.store_buffer(encoded)
	file.flush()
	var stored := file.get_error() == OK and file.get_position() == encoded.size() + 4
	file.close()
	if not stored:
		return false
	var from := ProjectSettings.globalize_path(temporary)
	var dest := ProjectSettings.globalize_path(path)
	if DirAccess.rename_absolute(from, dest) != OK:
		return false
	report["trimmed"] = trimmed
	return true


static func read_checkpoint(path: String = RUN_PATH) -> Dictionary:
	if not _safe_path(path) or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 12 or file.get_length() > MAX_BYTES:
		return {}
	if file.get_32() != file.get_length() - 4 or (file.get_32() & 255) != TYPE_DICTIONARY:
		return {}
	file.seek(0)
	var value: Variant = file.get_var(false)
	if not value is Dictionary:
		return {}
	return value if value.get("schema", -1) == SCHEMA else {}


static func restore_startup(payload: Dictionary, shop: SHOP, phase: DAY) -> AI:
	if payload.get("schema", -1) != SCHEMA or shop == null or phase == null or shop.day <= 0:
		return null
	if not payload.get("player") is Dictionary or not payload.get("opponent") is Dictionary:
		return null
	var saved: Dictionary = payload.player
	if not _valid_player(saved, shop):
		return null
	var stage: Variant = payload.get("phase")
	if not stage is int or stage < DAY.Phase.MORNING_SHOP or stage > DAY.Phase.POST_BATTLE_REST or stage == DAY.Phase.BATTLE:
		return null
	var ai := AI.new()
	if not ai.restore_snapshot(payload.opponent):
		return null
	if ai.decided_day > int(saved.day) or int(ai.get_scout_snapshot().day) > int(saved.day):
		return null
	if stage >= DAY.Phase.ENEMY_ARRIVAL and ai.decided_day != int(saved.day):
		return null
	if stage == DAY.Phase.POST_BATTLE_REST and not saved.battle_outcomes.has(saved.day):
		return null
	shop.day = saved.day
	shop.level = saved.level
	shop.exp = saved.exp
	shop.gold = saved.gold
	shop.free_refreshes = saved.free_refreshes
	shop.win_streak = saved.win_streak
	shop.loss_streak = saved.loss_streak
	shop._rng.seed = saved.seed
	shop._rng.state = saved.rng_state
	shop._next_instance_id = saved.next_instance_id
	shop.pool_counts = saved.pool_counts.duplicate(true)
	shop.offers.assign(saved.offers.duplicate(true))
	shop.bench.assign(saved.bench.duplicate(true))
	shop.board.assign(saved.board.duplicate(true))
	shop._battle_outcomes = saved.battle_outcomes.duplicate(true)
	shop.battle_roster_locked = false
	shop.tutorial_flags.clear()
	var flags: Variant = payload.get("tutorial_flags", {})
	if flags is Dictionary:
		for id in flags:
			if id is String and not id.strip_edges().is_empty() and flags[id] is bool:
				shop.tutorial_flags[id] = flags[id]
	shop.token_store.restore_snapshot(payload.get("token_store", {}))
	phase.reset_to_morning(shop.day)
	phase.set_phase(stage)
	return ai


static func _valid_player(saved: Dictionary, shop: SHOP) -> bool:
	for key in ["day", "level", "exp", "gold", "free_refreshes", "win_streak", "loss_streak",
			"seed", "rng_state", "next_instance_id"]:
		if not saved.get(key) is int:
			return false
	if saved.day < 1 or saved.level < 1 or saved.level > int(shop._rules.get("max_level", 9)):
		return false
	if saved.exp < 0 or saved.gold < 0 or saved.free_refreshes < 0 or saved.win_streak < 0 or saved.loss_streak < 0:
		return false
	if not saved.get("pool_counts") is Dictionary or not saved.get("battle_outcomes") is Dictionary:
		return false
	if saved.pool_counts.size() != shop.pool_counts.size() or saved.battle_outcomes.size() > saved.day:
		return false
	for key in saved.pool_counts:
		if not shop.pool_counts.has(key) or not saved.pool_counts[key] is int or saved.pool_counts[key] < 0:
			return false
	for key in saved.battle_outcomes:
		if not key is int or key < 1 or key > saved.day or not saved.battle_outcomes[key] is Dictionary:
			return false
	for key in ["offers", "bench", "board"]:
		if not saved.get(key) is Array:
			return false
	if saved.offers.size() != shop.offers.size() or saved.bench.size() > int(shop._rules.get("bench_size", 8)):
		return false
	if saved.board.size() > saved.level:
		return false
	for offer in saved.offers:
		if not offer is Dictionary:
			return false
		if not offer.is_empty() and not _known_card(offer, shop):
			return false
	var ids := {}
	var cells := {}
	for group in [saved.bench, saved.board]:
		for card in group:
			if not card is Dictionary or not _known_card(card, shop):
				return false
			var id: Variant = card.get("instance_id")
			var star: Variant = card.get("star")
			if not id is int or id < 1 or id >= saved.next_instance_id or ids.has(id) or not star is int or star < 1 or star > 3:
				return false
			ids[id] = true
	for card in saved.board:
		var x: Variant = card.get("x")
		var y: Variant = card.get("y")
		if not x is int or not y is int or x < 0 or x >= SHOP.BOARD_SIZE or y < 0 or y >= SHOP.DEPLOY_ROWS:
			return false
		var cell := Vector2i(x, y)
		if cells.has(cell):
			return false
		cells[cell] = true
	return saved.next_instance_id >= 1


static func _known_card(card: Dictionary, shop: SHOP) -> bool:
	var char_id: Variant = card.get("char_id")
	return (char_id is String or char_id is StringName) and shop.pool_counts.has(str(char_id))


static func _safe_path(path: String) -> bool:
	# This deliberately accepts a filename below user data, not arbitrary paths.
	var name := path.trim_prefix("user://")
	return name != path and name.begins_with("autochess_") and name.ends_with(".save") and name.get_file() == name
