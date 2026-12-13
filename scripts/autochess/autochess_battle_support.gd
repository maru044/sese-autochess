extends RefCounted
## Read-only, per-instance facts from resolved ticks. Never infer prevented damage,
## provider-specific shield absorption, or cooldown time from a cast request.
const TAGS := {
	"damage_add":"伤害加成", "attack_add":"攻击提升", "ap_add":"法强提升",
	"crit_chance":"暴击率提升", "crit_damage_add":"暴伤提升", "move_add":"移动强化",
	"basic_hits":"普攻连击", "basic_hit":"普攻强化", "basic_splash":"普攻溅射", "basic_lifesteal":"普攻吸血",
	"frozen":"冻结", "reduction_subtract":"削弱减伤", "vulnerability":"易伤",
	"on_hit_dot":"附加持续伤害", "true_fraction":"附加真实伤害", "next_hit":"强化下次攻击",
}
const ACTIONS := {"shield_tempo":"持盾强化", "share":"分摊保护", "cleanse":"净化", "knockback":"击退",
	"taunt":"嘲讽", "hot":"持续治疗", "debuff":"施加减益", "tempo":"施加增益"}
const ORDER := ["伤害加成","分摊伤害","强化攻击","净化","击退","冷却重置","缩短冷却","冻结","嘲讽",
	"易伤","削弱减伤","分摊保护","强化下次攻击","恢复生命","施加护盾"]
var _history := {}
var _names := {}
var _counts := {}


func reset(units: Dictionary) -> void:
	_history.clear()
	_names.clear()
	_counts.clear()
	var copies := {}
	for row: Dictionary in units.values():
		var key := str(row.side, ":", row.display_name)
		copies[key] = copies.get(key, 0) + 1
		_counts[row.side] = _counts.get(row.side, 0) + 1
	for row: Dictionary in units.values():
		var duplicate: bool = copies[str(row.side, ":", row.display_name)] > 1
		_names[row.id] = row.display_name + ("·%d" % absi(row.id) if duplicate else "")


func title(id: int) -> String:
	return _names.get(id, "未知")


func ingest(script: Dictionary) -> void:
	var tick := int(script.tick)
	var groups := {}
	var boost := {}
	for event: Dictionary in script.get("buffs", []):
		var kind := String(event.kind)
		var source := int(event.get("source_id", 0))
		var target := int(event.get("target_id", 0))
		if kind == "damage_share":
			_collect(groups, tick, target, source, "分摊伤害", event, event.get("amount", 0.0))
		elif kind == "next_hit":
			# source is the attacker, not the support that granted this hit.
			_collect(groups, tick, int(event.get("vfx_origin", 0)), source, "强化攻击", event)
		elif ACTIONS.has(kind):
			var labels := PackedStringArray()
			if kind in ["tempo", "debuff"]:
				for tag in event.get("vfx_tags", []):
					if TAGS.has(tag):
						labels.append(TAGS[tag])
			var label := String(ACTIONS[kind]) if labels.is_empty() else "、".join(labels)
			if event.has("vfx_encore") and event.vfx_encore.has("bonus"):
				boost[source] = float(event.vfx_encore.bonus)
			_collect(groups, tick, source, target, label, event)
	for event: Dictionary in script.get("vfx_cooldowns", []):
		var saved := int(event.before) - int(event.after)
		if saved > 0:
			_collect(groups, tick, event.source_id, event.target_id,
				"冷却重置" if event.get("reset", false) else "缩短冷却", event, saved)
	for key in ["heals","shields"]:
		for event: Dictionary in script.get(key, []):
			if float(event.amount) > 0.0 and event.get("vfx_kind", "") != &"lifesteal":
				_collect(groups, tick, int(event.source_id), int(event.target_id),
					"恢复生命" if key == "heals" else "施加护盾", event, event.amount)
	for fact: Dictionary in groups.values():
		if fact.action == "伤害加成" and boost.has(fact.id):
			fact.bonus = boost[fact.id]
		_history.get_or_add(fact.id, []).append(fact)


func _collect(groups: Dictionary, tick: int, id: int, target: int, action: String, event: Dictionary, amount := 0.0) -> void:
	if not _names.has(id) or not _names.has(target):
		return
	var first := int(event.get("start_tick", tick))
	var last := int(event.get("end_tick", first))
	var key := str(id, ":", action, ":", first, ":", last)
	if not groups.has(key):
		groups[key] = {"id":id, "action":action, "tick":tick, "first":first, "last":last,
			"targets":[], "amount":0.0, "count":0}
	var fact: Dictionary = groups[key]
	if not fact.targets.has(target):
		fact.targets.append(target)
	fact.amount += amount
	fact.count += 1


func _priority(fact: Dictionary) -> int:
	var index := ORDER.find(fact.action)
	return 10 if index < 0 else index


func _names_for(fact: Dictionary) -> String:
	var names := PackedStringArray()
	for id: int in fact.targets:
		names.append("自己" if id == fact.id else title(id))
	return "、".join(names)


func _period(fact: Dictionary) -> String:
	if fact.action == "持盾强化":
		return "第 %d 回合起 · 持盾期间" % fact.first
	if fact.first == fact.last:
		return "第 %d 回合" % fact.first
	return "第 %d–%d 回合" % [fact.first, fact.last]


func _value(fact: Dictionary) -> String:
	if fact.has("bonus"):
		return "+" + String.num(100.0 * fact.bonus, 2).trim_suffix(".0") + "%"
	match fact.action:
		"恢复生命","施加护盾","分摊伤害": return str(roundi(fact.amount))
		"缩短冷却": return "%d 回合" % roundi(fact.amount)
		"净化","击退","强化攻击","冷却重置": return "%d 次" % fact.count
	return "%d 人" % fact.targets.size()


func _line(fact: Dictionary) -> String:
	return "%s  %s %s · %s" % [_period(fact), fact.action, _value(fact), _names_for(fact)]


func cards(units: Array[Dictionary]) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for unit in units:
		if not _history.has(unit.id):
			continue
		var facts: Array = _history[unit.id]
		var main: Dictionary = facts.back()
		for fact: Dictionary in facts:
			if _priority(fact) < _priority(main) or (_priority(fact) == _priority(main) and fact.tick >= main.tick):
				main = fact
		var secondary := {}
		var cover := {}
		var caption := String(main.action)
		var value := _value(main)
		var detail := caption
		var note := _names_for(main)
		var hint := ""
		var icon := "diamond"
		var other := PackedStringArray()
		var repeats := 0
		var accumulated := 0.0
		for i in range(facts.size()-1,-1,-1):
			var fact: Dictionary = facts[i]
			if fact.action == main.action:
				repeats += 1
				accumulated += float(fact.amount)
			if is_same(fact, main):
				continue
			if secondary.is_empty() and fact.action in ["恢复生命","施加护盾"]:
				secondary = fact
			elif main.action == "分摊伤害" and fact.action == "分摊保护" and cover.is_empty() and fact.first <= main.tick and fact.last >= main.tick:
				cover = fact
			else:
				other.append(_line(fact))
		match main.action:
			"伤害加成":
				caption = "全队增伤" if main.targets.size() == _counts[unit.side] else "伤害加成"
				value = "%d 人" % main.targets.size()
				hint = "伤害仍计入各自的输出。"
				icon = "wand"
			"分摊伤害":
				caption = "替%s分摊" % note if main.targets.size() == 1 else "分摊伤害"
				detail = caption+"伤害" if main.targets.size() == 1 else caption
				if not cover.is_empty():
					other.append(_line(cover))
					if main.targets.size() == 1:
						note = "阵法覆盖"+_names_for(cover)+"。"
				icon = "shield"
			"强化攻击":
				if main.targets.size() == 1:
					caption = "强化%s攻击" % note
			"分摊保护":
				icon = "shield"
			"施加护盾":
				hint = "护盾量不等于实际抵挡的伤害。"
				icon = "shield"
		if repeats > 1 and main.action in ["恢复生命", "施加护盾", "分摊伤害"]:
			caption = "累计" + main.action
			value = str(roundi(accumulated))
		var sub := ""
		var sub_value := ""
		if not secondary.is_empty():
			var who := _names_for(secondary) if secondary.targets.size()==1 else "%d 人" % secondary.targets.size()
			sub = "为"+who+secondary.action
			sub_value = _value(secondary)
			if secondary.targets.size()>1 or secondary.tick != main.tick:
				other.insert(0, _line(secondary))
			if secondary.action == "施加护盾":
				hint = "护盾量不等于实际抵挡的伤害。"
		rows.append({"unit":unit, "caption":caption, "value":value, "icon":icon, "priority":_priority(main),
			"period":_period(main), "label":detail, "number":_value(main), "targets":note,
			"sub":sub, "sub_value":sub_value, "hint":hint, "other":other})
	rows.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return a.unit.id < b.unit.id if a.priority == b.priority else a.priority < b.priority)
	return rows
