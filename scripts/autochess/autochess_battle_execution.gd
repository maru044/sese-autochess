class_name AutochessBattleExecution
extends RefCounted

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const CONTACT := preload("res://scripts/autochess/autochess_battle_ground_contact.gd")
const BOARD_CLEARANCE := 0.004
const CATALOG_PATH := "res://assets/animations/execution_preview/catalog.json"
const DIRECTORY := "res://assets/animations/execution_preview/motions/"
const FRONT := ["exec_basara_choke", "exec_belly_punch", "exec_bearhug_front", "exec_vampire_bite", "exec_birdy_kiss"]
const BACK := ["exec_hand_smother", "exec_hitman_subdue"]
const SOLO := ["death_butt_up", "death_valkyrie_defeat", "death_tranquilized", "death_yixuan_clean"]
const FINAL := "exec_chloroform_carry"
const BREATHING := "death_downed_breathing"
const LIFT := "carry_princess_lift"
const PRINCESS := &"princess_carry"
const OTS := &"ots_carry"
const PAIR_LIMIT := 2
const ALIGN_TIME := 0.30

const INDIRECT := [&"dot", &"detonate", &"splash", &"death_splash", &"turret", &"hp_cost"]
const CARRY_BONES := ["Spine", "Chest", "UpperChest", "LeftShoulder", "RightShoulder"]
var _rng := RandomNumberGenerator.new()
var _used := {}
var _last := {}
static var _clips: Dictionary[String, Animation] = {}


func reset() -> void:
	_used.clear()
	_last.clear()
	_rng.randomize()


static func path(pack: String, victim := false) -> String:
	return DIRECTORY + pack + ("_b.tres" if victim else "_a.tres")


static func clip(pack: String, victim := false) -> Animation:
	var resource := path(pack, victim)
	if not _clips.has(resource):
		_clips[resource] = load(resource) as Animation
	return _clips[resource]


static func duration(pack: String, paired := false) -> float:
	var seconds := clip(pack).length
	if paired:
		seconds = minf(seconds, clip(pack, true).length)
	return minf(seconds, 12.0) if pack == "exec_birdy_kiss" else seconds


func plan(tick: Dictionary, facings: Dictionary) -> Dictionary:
	var units := {}
	for unit: Dictionary in tick.get("units", []):
		units[unit.id] = unit
	var deaths: Array = tick.get("deaths", [])
	var final_id := 0
	if tick.get("finished", false) and tick.get("winner", &"") in [&"player", &"enemy"]:
		var loser := &"enemy" if tick.winner == &"player" else &"player"
		if int(tick.get("enemy_alive" if loser == &"enemy" else "player_alive", 1)) == 0:
			for death: Dictionary in deaths:
				if death.side == loser:
					final_id = int(death.unit_id)
	var candidates: Array[Dictionary] = []
	var singles: Array[Dictionary] = []
	for death: Dictionary in deaths:
		var victim_id := int(death.unit_id)
		var killer_id := int(death.get("killer_id", 0))
		var killer: Dictionary = units.get(killer_id, {})
		var victim: Dictionary = units.get(victim_id, {})
		var hit := _lethal_hit(tick, killer_id, victim_id)
		var contact: bool = not killer.is_empty() and not victim.is_empty() and killer.alive and killer.side != victim.side
		if contact:
			var diff: Vector2i = killer.cell - death.cell
			contact = maxi(absi(diff.x), absi(diff.y)) <= 1 and not _indirect(tick, killer_id, hit)
		var row := {"victim": victim_id, "killer": killer_id, "final": victim_id == final_id,
			"star": int(killer.get("star", 0)), "victim_star": int(victim.get("star", 0)),
			"magic": _magic(tick, killer, victim_id, hit)}
		if contact:
			var view: Dictionary = facings.get(victim_id, {})
			var attacker_view: Dictionary = facings.get(killer_id, {})
			var forward: Vector3 = view.get("forward", Vector3.BACK)
			var separation: Vector2i = killer.cell - victim.cell
			var approximate := Vector3(separation.x, 0.0, separation.y)
			var direction: Vector3 = attacker_view.get("point", approximate) - view.get("point", Vector3.ZERO)
			row.behind = forward.dot(direction.slide(Vector3.UP).normalized()) < -0.15
			row.back = row.behind or _flanked(tick, killer_id) or row.final
			candidates.append(row)
		else:
			singles.append(row)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.final != b.final:
			return a.final
		if a.star != b.star:
			return a.star > b.star
		if a.victim_star != b.victim_star:
			return a.victim_star > b.victim_star
		return a.victim < b.victim)
	var pairs: Array[Dictionary] = []
	for i in candidates.size():
		var row := candidates[i]
		if i >= PAIR_LIMIT:
			singles.append(row)
			continue
		row.pack = FINAL if row.final else _pick("back", BACK) if row.back else _pick("front", FRONT)
		pairs.append(row)
	# Reserve the finishing blow first, then stage it last so its pose reaches the report.
	if pairs.size() > 1 and pairs[0].final:
		pairs.append(pairs.pop_front())
	for row in singles:
		row.pack = _pick("solo", SOLO, "death_tranquilized" if row.magic else "")
	return {"pairs": pairs, "solo": singles}


func _pick(pool_name: String, pool: Array, preferred := "") -> String:
	var played: Array = _used.get(pool_name, [])
	if played.size() >= pool.size():
		played.clear()
	var choices := pool.filter(func(value: String) -> bool: return value not in played and value != _last.get(pool_name, ""))
	if choices.is_empty():
		choices = pool.filter(func(value: String) -> bool: return value not in played)
	var pick: String = preferred if preferred in choices else choices[_rng.randi_range(0, choices.size() - 1)]
	played.append(pick)
	_used[pool_name] = played
	_last[pool_name] = pick
	return pick


static func _lethal_hit(tick: Dictionary, killer: int, victim: int) -> Dictionary:
	for hit: Dictionary in tick.get("damages", []):
		# The first matching hit with excess HP damage is lethal. Exact-HP hits
		# have zero overkill, so retain the latest effective hit as the fallback.
		if hit.source_id == killer and hit.target_id == victim and hit.get("amount", 0.0) > hit.get("overkill", 0.0):
			if hit.get("overkill", 0.0) > 0.0:
				return hit
	var damages: Array = tick.get("damages", [])
	for i in range(damages.size() - 1, -1, -1):
		var hit: Dictionary = damages[i]
		if hit.source_id == killer and hit.target_id == victim and hit.get("amount", 0.0) > hit.get("overkill", 0.0):
			return hit
	return {}


static func _indirect(tick: Dictionary, killer: int, hit: Dictionary) -> bool:
	var kind: StringName = hit.get("kind", &"")
	if kind in INDIRECT:
		return true
	if kind != &"skill":
		return false
	if tick.get("buffs", []).any(func(event): return event.kind == &"aoe" and event.get("source_id", 0) == killer):
		return true
	var targets := {}
	for packet: Dictionary in tick.get("damages", []):
		if packet.source_id == killer and packet.kind == &"skill":
			targets[packet.target_id] = true
	return targets.size() > 1


static func _magic(tick: Dictionary, killer: Dictionary, victim: int, hit: Dictionary) -> bool:
	return (killer.get("class_id", "") in ["caster", "support"]
		or hit.get("kind") in [&"dot", &"detonate"]
		or tick.get("buffs", []).any(func(event): return event.get("target_id") == victim and event.kind in [&"debuff", &"dot", &"knockback"]))


static func _flanked(tick: Dictionary, killer: int) -> bool:
	return (tick.get("moves", []).any(func(move): return move.unit_id == killer and move.get("phase_step", false))
		or tick.get("buffs", []).any(func(event): return event.kind == &"blink" and event.get("source_id") == killer))


static func initial_offset(pack: String, victim := false, horizontal := true) -> Vector3:
	var animation := clip(pack, victim)
	for i in animation.get_track_count():
		if animation.track_get_type(i) == Animation.TYPE_POSITION_3D:
			var offset := animation.position_track_interpolate(i, 0.0)
			return offset if horizontal else Vector3(0.0, offset.y, 0.0)
	return Vector3.ZERO


static func stage_transform(pack: String, midpoint: Vector3, attacker_side: Vector3) -> Transform3D:
	var left := initial_offset(pack)
	var right := initial_offset(pack, true)
	var authored := (left - right).slide(Vector3.UP)
	var turn := atan2(attacker_side.x, attacker_side.z) - atan2(authored.x, authored.z)
	var basis := Basis(Vector3.UP, turn)
	return Transform3D(basis, midpoint - basis * ((left + right) * 0.5).slide(Vector3.UP))


static func switch_pose(avatar: MOTION, resource: String, shared: bool, horizontal: bool, blend := 0.18) -> void:
	avatar.begin_pose_blend(blend)
	avatar.translation_policy = "shared_world" if shared else "height_scaled"
	avatar.horizontal_motion_enabled = horizontal
	avatar.set_motion(resource, false, false)


## Work in root-relative height so repeated samples cannot accumulate an offset.
static func fit_board_pose(floor_y: float, anchor: Node3D, contact: CONTACT,
		partner: Node3D = null, partner_contact: CONTACT = null, settle_gap := 0.0) -> void:
	var low := INF if contact == null else contact.lowest_y() - anchor.global_position.y
	if partner_contact != null:
		low = minf(low, partner_contact.lowest_y() - partner.global_position.y)
	if not is_finite(low):
		return
	var root_y := floor_y + BOARD_CLEARANCE + settle_gap - low
	anchor.global_position.y = root_y
	if partner != null:
		partner.global_position.y = root_y


static func capture_battle_pose(avatar: MOTION, floor_frame: Transform3D) -> Dictionary:
	var bones: Array[Transform3D] = []
	for index in avatar.skeleton.get_bone_count():
		bones.append(avatar.skeleton.get_bone_pose(index))
	return {"model": floor_frame.affine_inverse() * avatar.character.global_transform, "bones": bones}


static func restore_battle_pose(avatar: MOTION, frame: Transform3D, pose: Dictionary) -> void:
	avatar.character.global_transform = frame * pose.model
	for index in avatar.skeleton.get_bone_count():
		avatar.skeleton.set_bone_pose(index, pose.bones[index])
	avatar.skeleton.force_update_all_bone_transforms()


static func carry_upper_body(avatar: MOTION) -> Dictionary:
	var pose := {}
	for name: String in avatar.semantic_bones:
		if name in CARRY_BONES or name.contains("Arm") or name.contains("Hand") or name.contains("Thumb") or name.contains("Proximal") or name.contains("Distal") or name.contains("Intermediate"):
			var bone: int = avatar.semantic_bones[name]
			pose[bone] = avatar.skeleton.get_bone_pose_rotation(bone)
	return pose


static func apply_carry_upper_body(avatar: MOTION, pose: Dictionary) -> void:
	for index: int in pose:
		avatar.skeleton.set_bone_pose_rotation(index, pose[index])
	avatar.skeleton.force_update_all_bone_transforms()
