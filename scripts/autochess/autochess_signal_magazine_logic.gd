class_name AutochessSignalMagazineLogic
extends RefCounted
## Pure logic for the middle-click Quick Signal Magazine:
## 5 non-intercourse light service / exhibition / gather signals, desire-based candidate scoring,
## and standing vs seated animation routing.

const SIGNAL_ORAL := "oral_service"
const SIGNAL_DAILY_FONDLE := "daily_fondle"
const SIGNAL_FRONT_SOLO := "front_solo"
const SIGNAL_THREESOME := "threesome_daily"
const SIGNAL_GATHER_DISMISS := "gather_or_dismiss"

const STANDING_ORAL_ANIMS: Array[String] = [
	"kk_nohand_fera_all",
	"mmd_fcc0340f8227_all",
	"kk_tachi_paizuri_kuwae_all",
]
const SEATED_ORAL_ANIMS: Array[String] = [
	"mmd_781d8c87fd79_all",
	"kk_bench_fera_all",
	"kk_isu_nohand_sakiname_all",
]
const STANDING_FONDLE_ANIMS: Array[String] = [
	"mmd_86e40adc8f14_all",
]
const SEATED_FONDLE_ANIMS: Array[String] = [
	"mmd_beee0d2eb57b_all",
]
const THREESOME_DAILY_ANIMS: Array[String] = [
	"kk_fera_and_tekoki_all",
	"kk_munemomare_tekoki_all",
]
const SOLO_EXHIBIT_ANIM := "kk_tachi_onani_all"

const NEAR_RADIUS := 10.0
const MAX_RADIUS := 18.0

var rng := RandomNumberGenerator.new()


func _init(seed_val := -1) -> void:
	if seed_val < 0:
		rng.randomize()
	else:
		rng.seed = seed_val


func build_magazine_entries(is_seated: bool, can_dismiss: bool) -> Array[Dictionary]:
	return [
		{
			"id": SIGNAL_ORAL,
			"hotkey": "1",
			"label": "坐姿性处理（口交）" if is_seated else "招手性处理（站姿口交）",
			"needed": 1,
		},
		{
			"id": SIGNAL_DAILY_FONDLE,
			"hotkey": "2",
			"label": "坐姿把玩（膝上怀抱）" if is_seated else "日常侍奉（站姿素股）",
			"needed": 1,
		},
		{
			"id": SIGNAL_FRONT_SOLO,
			"hotkey": "3",
			"label": "面前自慰展示（1人）",
			"needed": 1,
		},
		{
			"id": SIGNAL_THREESOME,
			"hotkey": "4",
			"label": "双人协同侍奉（3P轻度）",
			"needed": 2,
		},
		{
			"id": SIGNAL_GATHER_DISMISS,
			"hotkey": "5",
			"label": "一键解散（恢复自由）" if can_dismiss else "招手集合（前来检阅）",
			"needed": 0 if can_dismiss else 2,
			"dismiss_mode": can_dismiss,
		},
	]


func get_animation_pool(signal_id: String, is_seated: bool) -> Array[String]:
	match signal_id:
		SIGNAL_ORAL:
			return SEATED_ORAL_ANIMS.duplicate() if is_seated else STANDING_ORAL_ANIMS.duplicate()
		SIGNAL_DAILY_FONDLE:
			return SEATED_FONDLE_ANIMS.duplicate() if is_seated else STANDING_FONDLE_ANIMS.duplicate()
		SIGNAL_FRONT_SOLO:
			return [SOLO_EXHIBIT_ANIM]
		SIGNAL_THREESOME:
			return THREESOME_DAILY_ANIMS.duplicate()
	return []


func pick_animation(signal_id: String, is_seated: bool) -> String:
	var pool := get_animation_pool(signal_id, is_seated)
	if pool.is_empty():
		return ""
	return pool[rng.randi_range(0, pool.size() - 1)]


static func all_signal_animation_ids() -> Array[String]:
	var out: Array[String] = []
	for group in [STANDING_ORAL_ANIMS, SEATED_ORAL_ANIMS, STANDING_FONDLE_ANIMS, SEATED_FONDLE_ANIMS, THREESOME_DAILY_ANIMS]:
		for id: String in group:
			if id not in out:
				out.append(id)
	if SOLO_EXHIBIT_ANIM not in out:
		out.append(SOLO_EXHIBIT_ANIM)
	return out


func score_candidate(row: Dictionary, player_pos: Vector3) -> float:
	var pos: Vector3 = row.get("position", Vector3.INF)
	var horiz := Vector2(pos.x - player_pos.x, pos.z - player_pos.z).length()
	var score := float(row.get("desire", 0.0))
	if not bool(row.get("is_sage", false)):
		score += 1000.0
	if bool(row.get("is_bitch_duty", false)):
		score += 40.0
	if bool(row.get("is_follower", false)):
		score += 20.0
	if horiz <= NEAR_RADIUS:
		score += 15.0
	score -= horiz * 0.6
	return score


func select_best_candidates(candidates: Array[Dictionary], player_pos: Vector3, count: int,
		max_radius := MAX_RADIUS) -> Array[Dictionary]:
	if count <= 0:
		return []
	var eligible: Array[Dictionary] = []
	for row: Dictionary in candidates:
		if int(row.get("instance_id", 0)) <= 0:
			continue
		if bool(row.get("busy", false)):
			continue
		var pos: Vector3 = row.get("position", Vector3.INF)
		if not pos.is_finite():
			continue
		if absf(pos.y - player_pos.y) > 2.2:
			continue
		var horiz := Vector2(pos.x - player_pos.x, pos.z - player_pos.z).length()
		if horiz > max_radius:
			continue
		var scored := row.duplicate()
		scored["_signal_score"] = score_candidate(row, player_pos)
		scored["_signal_near"] = horiz <= NEAR_RADIUS
		eligible.append(scored)
	eligible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a._signal_near != b._signal_near:
			return a._signal_near
		return float(a._signal_score) > float(b._signal_score)
	)
	var limit := mini(count, eligible.size())
	var out: Array[Dictionary] = []
	for i in limit:
		out.append(eligible[i])
	return out
