extends RefCounted
## Opt-in checkpoint for the player economy, isolated AI and shared phase.
## Active battle VFX and world actors are rebuilt, not stored as objects.

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const AI := preload("res://scripts/autochess/autochess_ai_opponent.gd")
const SCHEMA := 1
const RUN_PATH := "user://autochess_checkpoint20.save"
const MAX_BYTES := 2 * 1024 * 1024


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
	return {"schema": SCHEMA, "phase": stage, "player": player, "opponent": ai.snapshot()}


static func write_checkpoint(payload: Dictionary, path: String = RUN_PATH) -> bool:
	if payload.is_empty() or not _safe_path(path):
		return false
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_var(payload)
	file.flush()
	var stored := file.get_error() == OK
	file.close()
	if not stored:
		return false
	var from := ProjectSettings.globalize_path(temporary)
	var dest := ProjectSettings.globalize_path(path)
	return DirAccess.rename_absolute(from, dest) == OK


static func read_checkpoint(path: String = RUN_PATH) -> Dictionary:
	if not _safe_path(path) or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return {}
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
