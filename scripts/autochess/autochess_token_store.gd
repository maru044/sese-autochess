class_name AutochessTokenStore
extends RefCounted

signal item_bought(id: String)
signal gift_given(id: String)
signal changed
signal token_awarded(day: int, total: int)

const ITEMS := {
	"gift_box": ["精致礼盒", 1, "送给心仪的她，本番配合度 +15，最高 +60。"],
	"bitch_duty_collar": ["【母狗当番】项圈", 2, "解锁当番邀请，按 F 为她戴上项圈。"],
	"remote_egg": ["随身遥控跳蛋", 3, "按 F 开关跳蛋，换个时段就会自动关掉。"],
	"aphrodisiac_aroma": ["海岛催情香薰", 3, "让全岛的性欲增长加快到 1.8 倍，随时可关。"],
	"centaur_amber": ["半人马安柏", 4, "在店外找安柏，骑着她去海边兜风。"],
}
var tokens := 0
var awarded_days: Array[int] = []
var gift_count := 0
var honban_affinity := {}
var recent_gift_chars := {}
var unlocked := {}
var aroma_enabled := false


func award_battle_victory(day: int) -> bool:
	if day <= 0 or day in awarded_days:
		return false
	awarded_days.append(day)
	tokens += 1
	token_awarded.emit(day, tokens)
	changed.emit()
	return true


## Debug grants are not battle victories: don't change awarded days or emit victory feedback.
func debug_grant_tokens(amount: int) -> bool:
	if not OS.is_debug_build() or amount <= 0 or amount > 9999 or tokens > 9223372036854775807 - amount:
		return false
	tokens += amount
	changed.emit()
	return true


func is_unlocked(id: String) -> bool:
	return unlocked.has(id)


func can_buy(id: String) -> bool:
	return ITEMS.has(id) and not is_unlocked(id) and tokens >= ITEMS[id][1]


func buy(id: String) -> bool:
	if not can_buy(id):
		return false
	tokens -= int(ITEMS[id][1])
	if id == "gift_box":
		gift_count += 1
	else:
		unlocked[id] = true
	item_bought.emit(id)
	changed.emit()
	return true


func get_honban_bonus(char_id: String) -> int:
	return honban_affinity.get(char_id, 0)


func consume_gift(char_id: String, day: int) -> bool:
	if gift_count <= 0 or day <= 0 or char_id.strip_edges().is_empty():
		return false
	gift_count -= 1
	honban_affinity[char_id] = mini(60, get_honban_bonus(char_id) + 15)
	recent_gift_chars[char_id] = day
	gift_given.emit(char_id)
	changed.emit()
	return true


func set_aroma_enabled(enabled: bool) -> void:
	if is_unlocked("aphrodisiac_aroma") and aroma_enabled != enabled:
		aroma_enabled = enabled
		changed.emit()


func capture_snapshot() -> Dictionary:
	return {"tokens":tokens, "awarded_days":awarded_days, "gift_count":gift_count,
		"honban_affinity":honban_affinity, "recent_gift_chars":recent_gift_chars,
		"unlocked":unlocked, "aroma_enabled":aroma_enabled}.duplicate(true)


func restore_snapshot(data: Variant) -> void:
	if not data is Dictionary:
		data = {}
	tokens = maxi(0, data.tokens) if data.get("tokens") is int else 0
	gift_count = maxi(0, data.gift_count) if data.get("gift_count") is int else 0
	awarded_days.clear()
	var seen := {}
	if data.get("awarded_days") is Array:
		for day in data.awarded_days:
			if day is int and day > 0 and not seen.has(day):
				awarded_days.append(day)
				seen[day] = true
	unlocked.clear()
	if data.get("unlocked") is Dictionary:
		for id in ["bitch_duty_collar", "remote_egg", "aphrodisiac_aroma", "centaur_amber"]:
			if data.unlocked.get(id) == true:
				unlocked[id] = true
	aroma_enabled = is_unlocked("aphrodisiac_aroma") and data.get("aroma_enabled") == true
	honban_affinity.clear()
	recent_gift_chars.clear()
	for key in ["honban_affinity", "recent_gift_chars"]:
		if data.get(key) is Dictionary:
			for id in data[key]:
				var value: Variant = data[key][id]
				if id is String and not id.is_empty() and value is int and value > 0:
					if key == "honban_affinity":
						honban_affinity[id] = mini(60, value)
					else:
						recent_gift_chars[id] = value
	changed.emit()
