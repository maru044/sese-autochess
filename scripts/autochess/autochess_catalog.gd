class_name AutochessCatalog
extends RefCounted

const MOTIONS_PATH := "res://data/autochess/unit_motions_48.json"
const MOTION_ROOT := "res://assets/animations/koikatsu_battle/"
const WEAPON_GROUPS := [
	"greatsword", "sword", "sword_shield", "polearm", "hammer_scythe", "dual_blades_1", "dual_blades_2",
	"bow", "rifle", "pistol_1", "pistol_2", "spellbook", "staff", "throwing",
]
const PROJECTILE_STYLES := ["none", "arrow", "tracer", "orb"]
const SKILLS_PATH := "res://data/autochess/skills_48.json"
const RARITY_COLORS := [Color("#eef4fa"), Color("#1482ff"), Color("#a242ff"), Color("#ff4fb0"), Color("#ffbe2e")]
const UNITS_PATH := "res://data/autochess/units_48.json"
const SYNERGIES_PATH := "res://data/autochess/synergies.json"
const ECONOMY_PATH := "res://data/autochess/economy_rules.json"
const MANIFEST_PATH := "res://assets/characters/vrm_roster/roster_manifest.json"
const CLASS_IDS := ["defender", "warrior", "striker", "sniper", "caster", "support"]
const FACTION_IDS := [
	"mondstadt", "liyue", "inazuma", "sumeru_fontaine", "xianzhou",
	"express_belobog", "stellaron_penacony", "zzz",
]
const SKILL_ARCHETYPES := [
	"aoe_blast", "line_cleave", "group_heal", "team_shield",
	"buff_tempo", "burst_execute", "summon_turret", "dot_debuff",
]
const SKILL_CHOICES := {
	"blink": ["adjacent", "behind", "flank", "retreat"], "center": ["self"], "detonate_scope": ["target"],
	"shape": ["line", "fan", "cross", "global"], "target_order": ["attack", "frontline_and_carry"],
	"target_order_enemy": ["max_hp"],
}
const SKILL_INTEGERS := [
	"activity_limit", "activity_max", "ally_radius", "basic_hits", "cd_reduction", "charge_per_tick",
	"charge_required", "delay_ticks", "dot_duration", "duration", "freeze", "hits", "knockback",
	"length", "max_summons", "move_add", "radius", "range", "range_bonus", "repeat_ticks", "targets", "taunt_radius",
]
const SKILL_RATIOS := [
	"area_low_hp", "armor_pierce", "basic_lifesteal", "crit_chance", "drain", "execute_below", "lifesteal",
	"recovery_below", "self_hp_cost", "share", "skill_crit",
]
const SKILL_NUMBERS := [
	"activity_gain", "ap_add", "area_low_hp_bonus", "attack_add", "basic_hit", "basic_splash", "charge_per_action",
	"cleave", "crit_damage_add", "damage_add", "dot", "drain_power", "follow_up", "heal", "hit", "hot",
	"missing_hp_bonus", "next_basic_heal", "next_hit", "on_hit_dot", "recovery", "reduction_subtract", "retaliate",
	"self_shield", "shield", "shield_attack", "shielded_bonus", "skill_crit_multiplier", "true_fraction", "vulnerability",
]
const SKILL_FLAGS := [
	"ally_action_charge", "ap", "backline", "cd_reset", "charge_triggers", "cleanse", "crit_per_cast", "decoy",
	"dense", "detonate", "exclude_self", "kill_assist", "kill_refresh", "random_target",
]
const UNIT_TEXT_FIELDS := [
	"char_id", "display_name", "faction_id", "faction_name", "class_id", "class_name",
	"vrm_path", "skill_id", "skill_name", "skill_archetype", "skill_summary",
]
const POSITIVE_UNIT_FIELDS := ["init_cd", "loop_cd", "base_hp", "base_atk", "range", "move"]

var loaded := false
var last_error := ""
var _units: Dictionary = {}
var _by_cost: Dictionary = {}
var _by_faction: Dictionary = {}
var _by_class: Dictionary = {}
var _synergies: Dictionary = {}
var _economy: Dictionary = {}
var _skills: Dictionary = {}
var _motions: Dictionary = {}
var enemy_receives_faction_economy := false


func load_data() -> bool:
	loaded = false
	last_error = ""
	_units.clear()
	_by_cost.clear()
	_by_faction.clear()
	_by_class.clear()
	_synergies.clear()
	_skills.clear()
	_motions.clear()
	_economy = _read_object(ECONOMY_PATH)
	var unit_data := _read_object(UNITS_PATH)
	var synergy_data := _read_object(SYNERGIES_PATH)
	var manifest := _read_object(MANIFEST_PATH)
	var skill_data := _read_object(SKILLS_PATH)
	var motion_data := _read_object(MOTIONS_PATH)
	var motion_manifest := _read_object(MOTION_ROOT + "manifest.json")
	if last_error != "":
		return false
	for data in [_economy, unit_data, synergy_data, manifest, skill_data, motion_data, motion_manifest]:
		if data.get("schema") != 1:
			return _invalid("Unsupported catalog schema")
	if not _index_synergies(synergy_data.get("classes"), CLASS_IDS, [3, 6], false):
		return false
	if not _index_synergies(synergy_data.get("factions"), FACTION_IDS, [3, 5], true):
		return false
	if not _index_units(unit_data.get("units"), manifest.get("characters")):
		return false
	if not _index_skills(skill_data.get("skills")) or not _index_motions(motion_data.get("motions"), motion_manifest.get("clips")):
		return false
	enemy_receives_faction_economy = bool(synergy_data.get("enemy_receives_faction_economy", false))
	loaded = _validate_economy()
	return loaded


func _index_motions(rows: Variant, manifest: Variant) -> bool:
	if not rows is Dictionary or rows.size() != _units.size() or not manifest is Array:
		return _invalid("Motion profiles must cover the entire roster")
	var clips := {}
	for entry in manifest:
		if not entry is Dictionary:
			continue
		var id := str(entry.get("id", ""))
		var group := id.left(-3)
		var path := str(entry.get("tres_path", ""))
		if group in WEAPON_GROUPS and path.begins_with(MOTION_ROOT + "kk_battle_" + group + "_") and path.ends_with(".tres") and FileAccess.file_exists(path):
			clips[path] = [group, entry.get("clip_name", "")]
	var groups := {}
	for id in _units:
		var row: Variant = rows.get(id)
		if not _valid_motion_profile(row, clips):
			return _invalid("Missing or invalid motion profile: " + str(id))
		groups[row.weapon_group] = true
	if groups.size() != WEAPON_GROUPS.size():
		return _invalid("Motion profiles must cover all weapon variants")
	_motions = rows
	return true


func _valid_motion_profile(row: Variant, clips: Dictionary) -> bool:
	if not row is Dictionary or row.get("weapon_group") not in WEAPON_GROUPS or row.get("projectile_style") not in PROJECTILE_STYLES:
		return false
	var group: String = row.weapon_group
	var basics: Variant = row.get("basic_clips")
	var tint: Variant = row.get("vfx_tint")
	if not basics is Array or basics.size() != 2 or not tint is String or tint.length() != 7 or not tint.begins_with("#") or not Color.html_is_valid(tint):
		return false
	var skill: Array = clips.get(row.get("skill_clip"), [])
	return clips.get(basics[0]) == [group, "attack_00"] and clips.get(basics[1]) == [group, "attack_01"] \
		and skill.size() == 2 and skill[0] == group and skill[1] in ["attack_02", "attack_03"] \
		and clips.get(row.get("guard_clip")) == [group, "defense_00"] and clips.get(row.get("down_clip")) == [group, "down_00"]


static func is_valid_motion_clip(clip: Animation) -> bool:
	return clip != null and clip.length > 0.0 and clip.get_track_count() > 0 and clip.get_meta("shared_humanoid_schema", 0) == 1


func _index_skills(skills: Variant) -> bool:
	if not skills is Dictionary or skills.size() != _units.size():
		return _invalid("Custom skills must cover the entire roster")
	for id in _units:
		if not _valid_skill(skills.get(id), _units[id].skill_archetype):
			return _invalid("Missing or invalid custom skill: " + str(id))
	_skills = skills
	return true


func _valid_skill(skill: Variant, archetype: String) -> bool:
	if not skill is Dictionary or skill.get("archetype") != archetype or archetype not in SKILL_ARCHETYPES:
		return false
	var description: Variant = skill.get("description")
	var params: Variant = skill.get("parameters")
	if not description is String or description.strip_edges().is_empty() or not params is Dictionary or params.is_empty():
		return false
	for key in params:
		if not _valid_skill_parameter(key, params[key]):
			return false
	if params.has("delay_ticks") and not params.has("radius"):
		return false
	if params.has("on_hit_dot") and not params.has("dot_duration"):
		return false
	if params.has("charge_triggers") and not params.has("charge_required"):
		return false
	if params.has("basic_hits") and not params.has("basic_hit"):
		return false
	if params.has("area_low_hp") != params.has("area_low_hp_bonus"):
		return false
	match archetype:
		"aoe_blast": return params.has_all(["radius", "hit"])
		"line_cleave": return params.has("hit") and (params.has("shape") or params.has("delay_ticks"))
		"group_heal": return params.has("heal")
		"team_shield": return params.has("shield")
		"buff_tempo": return ["attack_add", "damage_add", "ap_add", "next_hit", "cd_reset", "cd_reduction"].any(func(key: String) -> bool: return params.has(key))
		"burst_execute": return params.has("hit") or params.has("basic_hits") or params.has("self_shield")
		"summon_turret": return params.has_all(["duration", "range", "hit"])
		"dot_debuff": return ["dot", "reduction_subtract", "detonate", "ally_radius", "decoy"].any(func(key: String) -> bool: return params.has(key))
	return false


func _valid_skill_parameter(key: String, value: Variant) -> bool:
	if SKILL_CHOICES.has(key):
		return value in SKILL_CHOICES[key]
	if key in SKILL_FLAGS:
		return value is bool
	if key == "ally_classes":
		return value is Array and not value.is_empty() and value.all(func(id: Variant) -> bool: return id in CLASS_IDS)
	if not (value is int or value is float) or not is_finite(float(value)):
		return false
	if key in SKILL_INTEGERS:
		return value >= 1 and value <= 99 and float(value) == floorf(float(value))
	if key in SKILL_RATIOS:
		return value > 0.0 and value <= 1.0
	return key in SKILL_NUMBERS and value > 0.0


func get_unit(char_id: String) -> Dictionary:
	var unit: Dictionary = _units.get(char_id, {})
	return unit.duplicate(true)


func get_skill(char_id: String) -> Dictionary:
	var skill: Dictionary = _skills.get(char_id, {})
	return skill.duplicate(true)


func get_unit_motion(char_id: String) -> Dictionary:
	var motion: Dictionary = _motions.get(char_id, {})
	return motion.duplicate(true)


func get_units() -> Array[Dictionary]:
	return _copy_units(_units.values())


func get_units_by_cost(cost: int) -> Array[Dictionary]:
	return _copy_units(_by_cost.get(cost, []))


func get_units_by_faction(faction_id: String) -> Array[Dictionary]:
	return _copy_units(_by_faction.get(faction_id, []))


func get_units_by_class(class_id: String) -> Array[Dictionary]:
	return _copy_units(_by_class.get(class_id, []))


func get_synergy(id: String) -> Dictionary:
	var synergy: Dictionary = _synergies.get(id, {})
	return synergy.duplicate(true)


func get_economy_rules() -> Dictionary:
	return _economy.duplicate(true)


func _copy_units(source: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.assign(source.duplicate(true))
	return result


func _index_synergies(rows: Variant, ids: Array, thresholds: Array, has_economy: bool) -> bool:
	if not rows is Array or rows.size() != ids.size():
		return _invalid("Incorrect synergy count")
	for entry in rows:
		if not entry is Dictionary:
			return _invalid("Invalid synergy entry")
		var id: String = str(entry.get("id", ""))
		if id not in ids or _synergies.has(id) or str(entry.get("name", "")) == "":
			return _invalid("Invalid or duplicate synergy: " + id)
		var tiers: Variant = entry.get("tiers")
		if not tiers is Array or tiers.size() != thresholds.size():
			return _invalid("Incorrect tier count: " + id)
		for i in thresholds.size():
			var tier: Variant = tiers[i]
			if not tier is Dictionary or tier.get("count") != thresholds[i]:
				return _invalid("Invalid synergy threshold: " + id)
			if not tier.get("combat") is Dictionary:
				return _invalid("Missing combat effects: " + id)
			if has_economy and not tier.get("economy") is Dictionary:
				return _invalid("Missing economy effects: " + id)
		_synergies[id] = entry
	return true


func _index_units(rows: Variant, manifest_rows: Variant) -> bool:
	if not rows is Array or rows.size() != 48 or not manifest_rows is Array:
		return _invalid("Incorrect unit count or roster manifest")
	var manifest := {}
	for row in manifest_rows:
		if row is Dictionary:
			manifest[row.get("char_id", "")] = row
	var seen_pairs := {}
	var seen_skills := {}
	var faction_fives := {}
	for row in rows:
		if not row is Dictionary:
			return _invalid("Invalid unit entry")
		for field in UNIT_TEXT_FIELDS:
			if not row.get(field) is String or String(row[field]).is_empty():
				return _invalid("Missing unit field: " + field)
		var char_id: String = row.char_id
		var role: String = row.class_id
		var faction: String = row.faction_id
		var skill: String = row.skill_id
		var asset: Dictionary = manifest.get(char_id, {})
		if _units.has(char_id) or char_id == "lumine" or seen_skills.has(skill):
			return _invalid("Duplicate or excluded unit: " + char_id)
		if asset.get("vrm_path") != row.vrm_path or asset.get("display_name") != row.display_name:
			return _invalid("Unit differs from roster manifest: " + char_id)
		if not FileAccess.file_exists(row.vrm_path):
			return _invalid("Missing VRM file: " + char_id)
		if role not in CLASS_IDS or faction not in FACTION_IDS:
			return _invalid("Unknown class or faction: " + char_id)
		if _synergies[faction].name != row.faction_name or _synergies[role].name != row["class_name"]:
			return _invalid("Unit and synergy names differ: " + char_id)
		var pair := faction + "/" + role
		if seen_pairs.has(pair) or row.skill_archetype not in SKILL_ARCHETYPES:
			return _invalid("Invalid faction, class or skill combination: " + char_id)
		if not _whole_number(row.get("cost"), 1) or int(row.cost) > 5:
			return _invalid("Invalid unit cost: " + char_id)
		if not _validate_stats(row):
			return _invalid("Invalid unit stats: " + char_id)
		var cost := int(row.cost)
		if cost == 5:
			faction_fives[faction] = int(faction_fives.get(faction, 0)) + 1
		seen_pairs[pair] = true
		seen_skills[skill] = true
		_units[char_id] = row
		_append_index(_by_cost, cost, row)
		_append_index(_by_faction, faction, row)
		_append_index(_by_class, role, row)
	for faction in FACTION_IDS:
		if faction_fives.get(faction) != 1:
			return _invalid("Each faction must have one five-cost unit: " + faction)
	for cost in range(1, 6):
		var expected := 8 if cost == 5 else 10
		if _by_cost.get(cost, []).size() != expected:
			return _invalid("Incorrect unit count for cost %d" % cost)
	return true


func _validate_stats(row: Dictionary) -> bool:
	for field in POSITIVE_UNIT_FIELDS:
		if not _whole_number(row.get(field), 1):
			return false
	if not _whole_number(row.get("base_shield"), 0):
		return false
	for field in ["base_ap", "sole_offset", "dodge", "dmg_reduction"]:
		var value: Variant = row.get(field)
		if not _is_number(value) or not is_finite(float(value)) or value < 0:
			return false
	return row.base_ap > 0 and row.dodge <= 1 and row.dmg_reduction <= 1


func _validate_economy() -> bool:
	if _economy.get("starting_level") != 3 or _economy.get("max_level") != 9:
		return _invalid("Expected player levels 3 through 9")
	for field in ["starting_day", "starting_gold", "shop_size", "bench_size", "refresh_cost"]:
		if not _whole_number(_economy.get(field), 1):
			return _invalid("Invalid economy setting: " + field)
	for field in ["daily_exp", "daily_free_refreshes"]:
		if not _whole_number(_economy.get(field), 0):
			return _invalid("Invalid economy setting: " + field)
	var steps: Variant = _economy.get("exp_to_next")
	if not _validate_number_array(steps, 6, 1, int(_economy.get("total_exp", -1))):
		return _invalid("Invalid level experience curve")
	var odds: Variant = _economy.get("odds_by_level")
	if not odds is Dictionary or odds.size() != 7:
		return _invalid("Missing level shop odds")
	for level in range(3, 10):
		if not _validate_number_array(odds.get(str(level)), 5, 0, 100):
			return _invalid("Invalid shop odds for level %d" % level)
	var copies: Variant = _economy.get("pool_copies_by_cost")
	if not _validate_number_array(copies, 5, 1):
		return _invalid("Invalid pool copies by cost")
	var total := 0
	for cost in range(1, 6):
		total += _by_cost[cost].size() * int(copies[cost - 1])
	if total != _economy.get("pool_total") or total != 622:
		return _invalid("Incorrect total pool size")
	var purchase: Variant = _economy.get("exp_purchase")
	var merge: Variant = _economy.get("merge")
	var sale: Variant = _economy.get("sell")
	if not purchase is Dictionary or not _whole_number(purchase.get("exp"), 1) or not _whole_number(purchase.get("gold"), 1):
		return _invalid("Invalid experience purchase rule")
	if not merge is Dictionary or merge.get("copies_per_star") != 3 or merge.get("max_stars") != 3 or not merge.get("allow_full_bench") is bool:
		return _invalid("Invalid merge rule")
	if not sale is Dictionary or not _validate_number_array(sale.get("copies_by_star"), 3, 1):
		return _invalid("Invalid sale inventory rule")
	var sale_copies: Array = sale.copies_by_star
	if sale_copies[0] != 1 or sale_copies[1] != 3 or sale_copies[2] != 9:
		return _invalid("Invalid sale inventory rule")
	for field in ["one_cost_penalty_by_star", "other_cost_penalty_by_star"]:
		if not _validate_number_array(sale.get(field), 3, 0):
			return _invalid("Invalid sale refund rule: " + field)
	return true


func _validate_number_array(values: Variant, size: int, minimum: int, total := -1) -> bool:
	if not values is Array or values.size() != size:
		return false
	var sum := 0
	for value in values:
		if not _whole_number(value, minimum):
			return false
		sum += int(value)
	return total < 0 or sum == total


func _append_index(index: Dictionary, key: Variant, row: Dictionary) -> void:
	if not index.has(key):
		index[key] = []
	index[key].append(row)


func _read_object(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_invalid("Cannot open " + path)
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		_invalid("Invalid JSON in %s at line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	return json.data


func _is_number(value: Variant) -> bool:
	return value is int or value is float


func _whole_number(value: Variant, minimum: int) -> bool:
	return _is_number(value) and is_finite(float(value)) and value >= minimum and value == floorf(float(value))


func _invalid(message: String) -> bool:
	if last_error.is_empty():
		last_error = message
	return false