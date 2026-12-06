extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const VFX := preload("res://scripts/autochess/autochess_battle_vfx.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const ISLAND := preload("res://scripts/clover_island.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")
const WEAPON_ROSTER := {
	"greatsword": "noelle eula navia himeko stelle",
	"sword": "raiden_shogun jingliu acheron miyabi ayaka keqing nilou layla lynette yanagi",
	"sword_shield": "caesar fu_xuan",
	"polearm": "hutao shenhe rosaria feixiao ellen",
	"hammer_scythe": "seele herta",
	"dual_blades_1": "silver_wolf",
	"dual_blades_2": "firefly",
	"bow": "fischl ganyu yoimiya yukong faruzan",
	"rifle": "bronya zhu_yuan",
	"pistol_1": "kafka",
	"pistol_2": "nicole",
	"spellbook": "barbara mona ningguang yae_miko kokomi black_swan xianyun",
	"staff": "furina ruan_mei tingyun huahuo",
	"throwing": "qingque kirara",
}

var _catalog := CATALOG.new()
var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "catalog loads full motion data " + _catalog.last_error):
		_test_catalog()
		_test_clip_selection()
		_test_real_phase_step()
		_test_preview_tick()
		await _test_vfx()
	print("Autochess checkpoint 06A: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_catalog() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG.MOTIONS_PATH))
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG.MOTION_ROOT + "manifest.json"))
	var rows: Dictionary = data.motions
	var roster := _catalog.get_units()
	_check(rows.size() == 48 and roster.size() == 48, "motion registry is exactly the 48-unit roster")
	var clips := {}
	var styles := {}
	for unit in roster:
		var profile := _catalog.get_unit_motion(unit.char_id)
		var group := str(profile.get("weapon_group", ""))
		_check(WEAPON_ROSTER.has(group) and unit.char_id in WEAPON_ROSTER[group].split(" "), "authored weapon assignment for " + unit.char_id)
		styles[profile.projectile_style] = true
		var paths: Array = profile.basic_clips + [profile.skill_clip, profile.guard_clip, profile.down_clip]
		for path in paths:
			if not clips.has(path):
				var clip := load(path) as Animation
				_check(path.begins_with(CATALOG.MOTION_ROOT) and FileAccess.file_exists(path) and CATALOG.is_valid_motion_clip(clip),
					"verified shared humanoid motion " + path.get_file())
				clips[path] = clip
	_check(clips.size() == 70 and styles.size() == 4, "70 clips span all weapon variants and four projectile styles")
	_check(CATALOG.is_valid_motion_clip(DIRECTOR.RUN) and DIRECTOR.RUN.resource_path.get_file() == "shared_world_A06.tres",
		"shared phase-step run clip has schema one")
	var invalid := rows.duplicate()
	invalid.erase("layla")
	_check(not _catalog._index_motions(invalid, manifest.clips), "motion validator rejects a missing roster ID")
	invalid = rows.duplicate(true)
	invalid.layla.down_clip = rows.caesar.down_clip
	_check(not _catalog._index_motions(invalid, manifest.clips), "motion validator rejects an existing clip from a different group")
	invalid = rows.duplicate(true)
	invalid.layla.basic_clips.reverse()
	_check(not _catalog._index_motions(invalid, manifest.clips), "motion validator rejects swapped basic clip slots")
	invalid = rows.duplicate(true)
	invalid.layla.vfx_tint = "#BADC0Z"
	_check(not _catalog._index_motions(invalid, manifest.clips), "motion validator rejects malformed tint")
	_check(_catalog._index_motions(rows, manifest.clips), "valid motion data can be indexed again")


func _test_clip_selection() -> void:
	var director := DIRECTOR.new()
	for unit in _catalog.get_units():
		var fighter := DIRECTOR.Fighter.new()
		var profile := _catalog.get_unit_motion(unit.char_id)
		director._load_fighter_motions(fighter, profile, _catalog.get_skill(unit.char_id))
		var basic := {"kind": &"basic", "class_id": unit.class_id}
		var skill := {"kind": &"skill", "class_id": unit.class_id}
		var first := director._select_action_clip(fighter, basic)
		var active := director._select_action_clip(fighter, skill)
		var second := director._select_action_clip(fighter, basic)
		var third := director._select_action_clip(fighter, basic)
		var expected := str(profile.guard_clip) if fighter.guard_skill else str(profile.skill_clip)
		_check(first.resource_path == profile.basic_clips[0] and second.resource_path == profile.basic_clips[1] and third == first
			and active.resource_path == expected and fighter.down_clip.resource_path == profile.down_clip
			and fighter.projectile_style == profile.projectile_style and fighter.vfx_tint == Color(profile.vfx_tint),
			"alternating basics, active, defeat and effect profile for " + unit.char_id)
	var guard := DIRECTOR.Fighter.new()
	director._load_fighter_motions(guard, _catalog.get_unit_motion("layla"), _catalog.get_skill("layla"))
	_check(guard.guard_skill and director._select_action_clip(guard, {"kind": &"skill"}) == guard.guard_clip
		and guard.guard_clip != guard.skill_clip and guard.down_clip != guard.guard_clip, "Layla's defensive action selects the distinct guard clip")
	var attacker := DIRECTOR.Fighter.new()
	director._load_fighter_motions(attacker, _catalog.get_unit_motion("nilou"), _catalog.get_skill("nilou"))
	_check(not attacker.guard_skill and director._select_action_clip(attacker, {"kind": &"skill"}) == attacker.skill_clip, "offensive spell selects skill clip")
	_check(guard.guard_clip == attacker.guard_clip and director._motion_cache.size() == 70, "same weapon clips are cached by resource path")
	director.free()


func _test_real_phase_step() -> void:
	var courtyard := COURTYARD.instantiate()
	root.add_child(courtyard)
	var director := DIRECTOR.new()
	courtyard.add_child(director)
	director.set_pose_scheduling(false)
	director._courtyard = courtyard
	director._effects = VFX.new()
	director.add_child(director._effects)
	var fighter := DIRECTOR.Fighter.new()
	fighter.id = -1
	fighter.allied = false
	fighter.anchor = Node3D.new()
	director.add_child(fighter.anchor)
	var avatar := MOTION.new()
	avatar.preview_model = load(_catalog.get_unit("keqing").vrm_path) as PackedScene
	avatar.motion_resource = DIRECTOR.IDLE.resource_path
	avatar.preview_pose_only = true
	avatar.horizontal_motion_enabled = false
	fighter.anchor.add_child(avatar)
	fighter.avatar = avatar
	director._fighters[fighter.id] = fighter
	director._load_fighter_motions(fighter, _catalog.get_unit_motion("keqing"), _catalog.get_skill("keqing"))
	var start := Vector2i(3, 4)
	var finish := Vector2i(5, 4)
	fighter.anchor.global_position = director._world(start)
	director._tick_script = {
		"moves": [{"unit_id": -1, "from": start, "to": finish, "path": [Vector2i(4, 4), finish], "phase_step": true}],
		"actions": [],
	}
	director._prepare_moves()
	var duration := fighter.anchor.global_position.distance_to(director._world(finish)) / DIRECTOR.PHASE_STEP_SPEED
	_check(avatar.ready_for_review and avatar.motion_resource == DIRECTOR.RUN.resource_path
		and is_equal_approx(director._move_duration, duration), "real Striker rig plays A06 at phase-step speed")
	var previous := director._effects.get_child_count()
	director._play_moves(0.12, 0.12)
	_check(is_equal_approx(avatar.time, 0.12) and director._effects.get_child_count() == previous + 1, "phase-step samples 1x and produces a ribbon")
	director._play_moves(duration, duration - 0.12)
	_check(fighter.anchor.global_position == director._world(finish) and avatar.motion_resource == DIRECTOR.IDLE.resource_path, "phase-step ends at the reserved cell and idles")
	director._start_fall(fighter)
	director._update_falls(0.07)
	_check(avatar.motion_resource == fighter.down_clip.resource_path and is_equal_approx(avatar.time, 0.07), "real defeat uses the mapped authored clip")
	director._update_falls(fighter.down_clip.length)
	_check(is_equal_approx(avatar.time, fighter.down_clip.length), "defeat holds the final frame of its own clip")
	courtyard.free()


func _test_preview_tick() -> void:
	var shop := SHOP.new(_catalog)
	var island := ISLAND.new()
	island._deploy_board_preview(shop, true)
	island.free()
	var engine := ENGINE.new(_catalog)
	if not _check(engine.start_battle(shop.board, engine.get_wave(1), 140, shop.gold), "seeded battle preview starts"):
		return
	var director := DIRECTOR.new()
	director._engine = engine
	var result := {}
	for i in 3:
		result = engine.step_tick()
		director._tick_script = result
		if director._preview_has_skill():
			break
	director.free()
	var styles := {}
	for action in result.actions:
		for unit in result.units:
			if unit.id == action.unit_id:
				styles[_catalog.get_unit_motion(unit.char_id).projectile_style] = true
	_check(styles.size() == 4, "preview reaches melee, arrow, tracer and orb actions")
	_check(result.buffs.any(func(row: Dictionary) -> bool: return row.kind == &"aoe")
		and result.heals.any(func(row: Dictionary) -> bool: return row.amount > 0.0)
		and result.shields.any(func(row: Dictionary) -> bool: return row.amount > 0.0)
		and result.summons.any(func(row: Dictionary) -> bool: return row.kind == &"spawn"),
		"preview's first captured skill Tick includes an AOE, healing, shielding and a turret")


func _test_vfx() -> void:
	for shader: Shader in [VFX.SLASH, VFX.IMPACT, VFX.AOE, VFX.SHIELD, VFX.HEAL, VFX.STATUS]:
		_check(load(shader.resource_path) == shader and shader.get_mode() == Shader.MODE_SPATIAL and shader.code.contains("instance uniform float progress"),
			"loads spatial shader " + shader.resource_path.get_file())
	var vfx := VFX.new()
	root.add_child(vfx)
	var point := Vector3(1.0, 0.0, 1.0)
	var target := Vector3(4.0, 0.0, 2.0)
	var tint := Color("#8aceff")
	var slash := vfx.slash_arc(point, target, tint)
	var impact := vfx.impact_ring(point, tint)
	var aoe := vfx.aoe_ring(point, 2.0, tint)
	var beam := vfx.cleave_beam(point, target, tint)
	var dome := vfx.shield_dome(point, tint)
	var heal := vfx.heal_wave(point, tint)
	var status := vfx.status_ring(point, tint)
	var dash := vfx.dash_ribbon(point, target, tint)
	_check(_shader_is(slash, VFX.SLASH) and _shader_is(impact, VFX.IMPACT), "melee crescent and impact use the distinct slash and shockwave shaders")
	_check(_shader_is(aoe, VFX.AOE) and _shader_is(beam, VFX.AOE) and _shader_is(dash, VFX.AOE)
		and aoe.mesh == beam.mesh and beam.material_override == dash.material_override, "AOE, cleave and ribbon share a quad and shader material")
	_check(_shader_is(dome, VFX.SHIELD) and dome.mesh is SphereMesh and _shader_is(heal, VFX.HEAL)
		and heal.mesh is CylinderMesh and _shader_is(status, VFX.STATUS), "shield dome, life wave and status runes use the expected geometry and shaders")
	var arrow := vfx.projectile("arrow", point, target, tint)
	var tracer := vfx.projectile("tracer", point, target, tint)
	var orb := vfx.projectile("orb", point, target, tint)
	_check(arrow.mesh is ArrayMesh and tracer.mesh is BoxMesh and orb.mesh is SphereMesh and vfx.projectile("none", point, target, tint) == null,
		"arrow, tracer and orb use three distinct lightweight silhouettes")
	var turret := vfx.spawn_turret(13, point, tint)
	var charge := vfx.start_charge(42, target, tint)
	_check(turret.global_position == point and turret.get_child(0).mesh == arrow.mesh
		and _shader_is(turret.get_child(1), VFX.STATUS) and charge.get_child(0).mesh == arrow.mesh, "turret and charge use reusable faceted solids and a persistent base rune")
	await create_timer(1.06).timeout
	_check(not is_instance_valid(slash) and not is_instance_valid(impact) and not is_instance_valid(aoe)
		and not is_instance_valid(beam) and not is_instance_valid(dome) and not is_instance_valid(heal)
		and not is_instance_valid(status) and not is_instance_valid(dash) and not is_instance_valid(arrow)
		and not is_instance_valid(tracer) and not is_instance_valid(orb), "all temporary effects release after their tweens")
	_check(vfx.get_turret(13) == turret and vfx.get_charge(42) == charge, "persistent markers survive the transient effects")
	vfx.expire_turret(13)
	_check(vfx.get_turret(13) == null and not turret.visible, "expiry immediately hides the turret")
	vfx.clear()
	_check(vfx.get_charge(42) == null and not charge.visible, "battle cleanup hides the remaining marker")
	vfx.free()


func _shader_is(node: MeshInstance3D, shader: Shader) -> bool:
	return node != null and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
		and node.material_override is ShaderMaterial and node.material_override.shader == shader


func _check(condition: bool, message: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL: ", message)
	return condition
