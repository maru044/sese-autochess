class_name AutochessFInteractionLogic
extends RefCounted
## Pure logic for F-key character interaction: target selection, COC D100 Honban checks,
## max-2 follower queue, bitch-duty & tactile memory, and context-adaptive menu actions.

const MAX_FOLLOWERS := 2
const INTERACT_RADIUS := 2.9
const LIGHT_H_CATEGORIES := ["oral", "foreplay", "intimate_daily", "yuri"]
const HONBAN_CATEGORIES := ["intercourse"]
const BASE_HONBAN_WIL := 15
const FLIRTY_HONBAN_WIL := 25
const TACTILE_MEMORY_SEC := 120.0
const FLIRTY_CHAR_IDS := [
	"huahuo", "sparkle", "hutao", "yae_miko", "lisa",
	"kafka", "black_swan", "yelan", "nicole", "silver_wolf",
]

var followers: Array[int] = []
var token_store := preload("res://scripts/autochess/autochess_token_store.gd").new()
var remote_eggs := {}
var bitch_duty: Dictionary = {}
var daily_consent: Dictionary = {}
var tactile_memory: Dictionary = {}
var last_check_result: Dictionary = {}
var rng := RandomNumberGenerator.new()


func _init(seed_val := -1) -> void:
	if seed_val < 0:
		rng.randomize()
	else:
		rng.seed = seed_val


func select_target(candidates: Array[Dictionary], player_pos: Vector3, camera_forward: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_score := INF
	var fwd := Vector3(camera_forward.x, 0.0, camera_forward.z)
	if fwd.length_squared() > 0.0001:
		fwd = fwd.normalized()
	else:
		fwd = Vector3.FORWARD
	for row: Dictionary in candidates:
		var pos: Vector3 = row.get("position", Vector3.INF)
		if not pos.is_finite():
			continue
		var diff := pos - player_pos
		if absf(diff.y) > 1.8:
			continue
		var horiz := Vector2(diff.x, diff.z).length()
		if horiz > INTERACT_RADIUS:
			continue
		var dir := Vector3(diff.x, 0.0, diff.z)
		var align := 1.0
		if dir.length_squared() > 0.0004:
			align = fwd.dot(dir.normalized())
		# Strongly prefer targets in front of the camera while still allowing close-by selection
		var penalty := 0.0 if align >= 0.15 else (0.85 + (0.15 - align) * 1.4)
		var score := horiz + penalty
		if score < best_score:
			best_score = score
			best = row
	return best


func is_follower(id: int) -> bool:
	return id in followers


func add_follower(id: int, replace_oldest := false) -> Dictionary:
	if id == 0:
		return {"ok": false, "reason": "invalid_id"}
	if id in followers:
		return {"ok": true, "already": true, "followers": followers.duplicate()}
	if followers.size() >= MAX_FOLLOWERS:
		if not replace_oldest:
			return {
				"ok": false,
				"reason": "full",
				"oldest_id": followers[0],
				"followers": followers.duplicate(),
			}
		var removed := followers[0]
		followers.remove_at(0)
		followers.append(id)
		return {"ok": true, "replaced_id": removed, "followers": followers.duplicate()}
	followers.append(id)
	return {"ok": true, "followers": followers.duplicate()}


func remove_follower(id: int) -> bool:
	var idx := followers.find(id)
	if idx < 0:
		return false
	followers.remove_at(idx)
	return true


func clear_followers() -> void:
	followers.clear()


func other_follower_for(target_id: int) -> int:
	for fid: int in followers:
		if fid != target_id:
			return fid
	return 0


func set_bitch_duty(id: int, active: bool) -> void:
	if active and token_store.is_unlocked("bitch_duty_collar"):
		bitch_duty[id] = true
	else:
		bitch_duty.erase(id)


func is_bitch_duty(id: int) -> bool:
	return bitch_duty.get(id, false) == true


func clear_bitch_duty() -> void:
	bitch_duty.clear()
	remote_eggs.clear()


func reset_run() -> void:
	clear_followers()
	clear_bitch_duty()
	daily_consent.clear()
	tactile_memory.clear()
	last_check_result.clear()


func record_tactile(id: int, climax: bool, now_sec: float) -> void:
	var prev: Dictionary = tactile_memory.get(id, {})
	var was_climax: bool = bool(prev.get("climax", false)) and float(prev.get("expires_at", 0.0)) > now_sec
	tactile_memory[id] = {
		"climax": climax or was_climax,
		"expires_at": now_sec + TACTILE_MEMORY_SEC,
	}


func get_tactile_memory_tag(id: int, now_sec: float) -> String:
	var rec: Dictionary = tactile_memory.get(id, {})
	if rec.is_empty() or float(rec.get("expires_at", 0.0)) <= now_sec:
		tactile_memory.erase(id)
		return ""
	return "climax" if bool(rec.get("climax", false)) else "aroused"


func has_daily_consent(id: int, day_index: int) -> bool:
	return int(daily_consent.get(id, -1)) == day_index


func grant_daily_consent(id: int, day_index: int) -> void:
	daily_consent[id] = day_index


func compute_honban_wil(actor_info: Dictionary, day_index: int, now_sec: float) -> Dictionary:
	var id := int(actor_info.get("instance_id", 0))
	var char_id := str(actor_info.get("char_id", ""))
	var consent := has_daily_consent(id, day_index)
	var base_wil := FLIRTY_HONBAN_WIL if char_id in FLIRTY_CHAR_IDS else BASE_HONBAN_WIL
	var mods: Array[Dictionary] = []
	var total := base_wil
	var bonus := token_store.get_honban_bonus(char_id)
	if bonus > 0:
		mods.append({"label":"精致礼盒", "delta":bonus})
		total += bonus

	var desire := float(actor_info.get("desire", 0.0))
	var is_sage := bool(actor_info.get("is_sage", false))
	if is_sage:
		mods.append({"label": "贤者时间", "delta": -25})
		total -= 25
	elif desire >= 70.0:
		mods.append({"label": "性欲高涨", "delta": 25})
		total += 25
	elif desire >= 45.0:
		mods.append({"label": "微微动情", "delta": 10})
		total += 10

	if is_bitch_duty(id):
		mods.append({"label": "母狗当番", "delta": 50})
		total += 50

	var tac := get_tactile_memory_tag(id, now_sec)
	if tac == "climax":
		mods.append({"label": "刚被摸到高潮", "delta": 30})
		total += 30
	elif tac == "aroused":
		mods.append({"label": "刚被揉胸挑逗", "delta": 15})
		total += 15

	if is_follower(id):
		mods.append({"label": "随行约会", "delta": 10})
		total += 10

	if bool(actor_info.get("revived_today", false)):
		mods.append({"label": "战败复苏余韵", "delta": 10})
		total += 10

	var target_wil := 100 if consent else clampi(total, 5, 95)
	return {
		"base_wil": base_wil,
		"modifiers": mods,
		"target_wil": target_wil,
		"has_consent": consent,
	}


func roll_honban_check(actor_info: Dictionary, day_index: int, now_sec: float, forced_roll := -1) -> Dictionary:
	var id := int(actor_info.get("instance_id", 0))
	var calc := compute_honban_wil(actor_info, day_index, now_sec)
	var target_wil: int = int(calc.target_wil)
	var has_consent: bool = bool(calc.has_consent)
	var roll := 0
	if not has_consent:
		roll = forced_roll if forced_roll >= 1 and forced_roll <= 100 else rng.randi_range(1, 100)
	var passed := has_consent or roll <= target_wil
	var critical := ""
	if not has_consent:
		if roll <= 10 and passed:
			critical = "critical_pass"
		elif roll >= 91 and not passed:
			critical = "critical_fail"
	if passed and id != 0:
		grant_daily_consent(id, day_index)
	last_check_result = {
		"instance_id": id,
		"passed": passed,
		"roll": roll,
		"target_wil": target_wil,
		"has_consent": has_consent,
		"critical": critical,
		"modifiers": calc.modifiers,
	}
	return last_check_result


func build_menu_actions(target: Dictionary, ctx: Dictionary) -> Array[Dictionary]:
	var mode := str(target.get("mode", "villa_resident"))
	var id := int(target.get("instance_id", 0))
	var actions: Array[Dictionary] = []

	if mode == "shop_pedestal":
		actions.append({"id": "chat", "label": "自由对话（橱窗闲聊）"})
		actions.append({"id": "solo_exhibit", "label": "原地自慰展示（站台验货）"})
		var cost := int(target.get("cost", 0))
		actions.append({"id": "shop_buy", "label": "买下并领下站台 (%dG)" % cost})
		return actions

	if mode == "corpse_down":
		actions.append({"id": "carry_princess", "label": "亲自公主抱送去 B1 SPA 池"})
		actions.append({"id": "carry_ots", "label": "亲自肩扛送去 B1 SPA 池"})
		actions.append({"id": "chat", "label": "自由对话（软绵绵战后对话）"})
		return actions

	if mode == "paired_h_npc":
		if bool(target.get("can_replace_top", true)):
			actions.append({"id": "replace_top", "label": "换我上（替掉竿役）"})
		actions.append({"id": "chat", "label": "自由对话（边做边聊）"})
		actions.append({"id": "stop_h", "label": "结束当前 H"})
		return actions

	if mode == "board_unit":
		actions.append({"id": "chat", "label": "自由对话（棋盘闲聊 / 乞命）"})
		actions.append({"id": "inspect_stats", "label": "查看棋子详细面板"})
		actions.append({"id": "solo_exhibit", "label": "原地自慰展示（棋盘公开调教）"})
		return actions

	# Default: villa_resident (roam / seated / spa / solo / endure)
	actions.append({"id": "chat", "label": "自由对话（LLM）"})
	actions.append({"id": "solo_exhibit", "label": "原地自慰展示"})
	actions.append({"id": "light_h", "label": "要求轻度侍奉（口交 / 把玩）"})

	var day_index := int(ctx.get("day_index", 1))
	var now_sec := float(ctx.get("now_sec", 0.0))
	var wil := compute_honban_wil(target, day_index, now_sec)
	var honban_label := "要求本番（已合意 · 直接同意）" if bool(wil.has_consent) else ("要求本番（COC 检定 · %d%%）" % int(wil.target_wil))
	actions.append({"id": "honban_h", "label": honban_label, "target_wil": int(wil.target_wil), "has_consent": bool(wil.has_consent)})

	if is_follower(id):
		actions.append({"id": "follow_toggle", "label": "取消跟随（当前随行 %d/%d）" % [followers.size(), MAX_FOLLOWERS]})
	elif followers.size() >= MAX_FOLLOWERS:
		var oldest_name := str(ctx.get("oldest_follower_name", "最早随行者"))
		actions.append({"id": "follow_toggle", "label": "跟随已满 2/2（替换 %s）" % oldest_name})
	else:
		actions.append({"id": "follow_toggle", "label": "要求跟随（当前随行 %d/%d）" % [followers.size(), MAX_FOLLOWERS]})

	var partner_id := int(ctx.get("match_partner_id",other_follower_for(id)))
	if partner_id != 0 and bool(ctx.get("matchmaking_available", true)):
		var partner_name := str(ctx.get("other_follower_name", "随行姬友"))
		actions.append({"id": "matchmake_yuri", "label": "撮合百合（和 %s 一起贴贴）" % partner_name, "partner_id": partner_id})

	actions.append({"id": "give_items", "label": "给予小道具 ▸"})
	return actions
