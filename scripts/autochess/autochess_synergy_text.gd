extends RefCounted

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")

const COMBAT_EFFECTS := {
	"opening_shield": "开场护盾 +%s",
	"attack_flat": "攻击力 +%s",
	"range_add": "普攻射程 +%s 格",
	"dodge_add": "闪避率 +%s 个百分点",
	"ap_add": "法强 +%s 个百分点",
	"max_hp_add": "最大生命值 +%s%%",
	"damage_reduction_add": "减伤 +%s 个百分点",
	"damage_add": "伤害 +%s%%",
	"skill_damage_add": "技能伤害 +%s%%",
	"healing_and_shield_add": "施加的治疗与护盾 +%s%%",
	"skill_and_dot_damage_add": "技能与持续伤害 +%s%%",
	"enemy_damage_reduction_subtract": "敌方减伤 −%s 个百分点",
	"ally_death_splash_hp_fraction": "我方棋子阵亡时，对 1 格内敌人造成等于阵亡者最大生命值 %s%% 的基础技能伤害",
}
const FLAT_EFFECTS := ["opening_shield", "attack_flat", "range_add"]


static func describe(tier: Dictionary) -> String:
	var combat: Dictionary = tier.get("combat", {})
	var effects := PackedStringArray()
	for key in COMBAT_EFFECTS:
		if not combat.has(key):
			continue
		var value := float(combat[key])
		if key not in FLAT_EFFECTS:
			value *= 100.0
		var effect: String = COMBAT_EFFECTS[key] % _format_number(value)
		if key == "dodge_add" and combat.has("dodge_cap"):
			effect += "（上限 %s%%）" % _format_number(ENGINE.DODGE_CAP * 100.0)
		effects.append(effect)
	if combat.has("skill_cd_reduction"):
		effects.append("首次和后续技能冷却 −%d Tick（最低 %d）" % [
			combat.skill_cd_reduction, combat.skill_cd_min,
		])
	if combat.has("initial_cd_reduction"):
		effects.append("首次技能冷却 −%d Tick（最低 %d）" % [
			combat.initial_cd_reduction, combat.get("initial_cd_min", 1),
		])
	var lines := PackedStringArray()
	if not effects.is_empty():
		lines.append("战斗 · " + "，".join(effects))
	var rewards := _describe_rewards(tier.get("economy", {}))
	if not rewards.is_empty():
		lines.append("结算 · " + "，".join(rewards))
	return "\n".join(lines)


static func _format_number(value: float) -> String:
	return str(roundi(value)) if is_equal_approx(value, roundf(value)) else String.num(value, 2)


static func _describe_rewards(rules: Dictionary) -> PackedStringArray:
	var rewards := PackedStringArray()
	if rules.has("fixed_gold"):
		rewards.append("固定获得 %dG" % rules.fixed_gold)
	if rules.has("win_gold"):
		rewards.append("获胜额外 +%dG" % rules.win_gold)
	if rules.has("first_kill_gold"):
		rewards.append("我方拿到首杀 +%dG" % rules.first_kill_gold)
	for bonus in rules.get("savings_bonuses", []):
		rewards.append("开战金币 ≥%dG 额外 +%dG" % [bonus.minimum_gold, bonus.gold])
	for key in ["enemy_knockouts", "ally_deaths"]:
		var rule: Dictionary = rules.get(key, {})
		if rule.is_empty():
			continue
		var event := "击倒敌方" if key == "enemy_knockouts" else "我方阵亡"
		rewards.append("%s每 %d 名 +%dG（上限 %dG）" % [event, rule.per, rule.gold, rule.cap])
		if rule.has("first_death_minimum_gold"):
			rewards.append("我方有棋子阵亡即保底 +%dG" % rule.first_death_minimum_gold)
	for key in ["enemy_knockout_bonus", "ally_death_bonus"]:
		var bonus: Dictionary = rules.get(key, {})
		if bonus.is_empty():
			continue
		var event := "击倒敌方" if key == "enemy_knockout_bonus" else "我方阵亡"
		rewards.append("%s ≥%d 名额外 +%dG" % [event, bonus.minimum, bonus.gold])
	if rules.has("free_refreshes_per_day"):
		rewards.append("获得 %d 次免费商店刷新" % rules.free_refreshes_per_day)
	return rewards
