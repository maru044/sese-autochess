extends SceneTree

const ARSENAL := preload("res://scripts/autochess/autochess_weapon_attachment.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const WEAPON_DIR := "res://assets/weapons/toy_arsenal/"
const HEIGHT_SPANS := {
	"bow": 1.3265, "dual_blades": 0.6794, "greatsword": 1.6339, "hammer_scythe": 1.5542,
	"pistol": 0.3262, "polearm": 2.02, "rifle": 0.3134, "shield": 0.7414,
	"spellbook": 0.4571, "staff": 1.8435, "sword": 1.1174, "throwing": 0.4640,
}
const MODELS := {
	"sword": "keqing", "greatsword": "noelle", "staff": "furina", "bow": "fischl", "spellbook": "mona",
	"polearm": "rosaria", "dual_blades_1": "silver_wolf", "dual_blades_2": "firefly",
	"sword_shield": "fu_xuan", "hammer_scythe": "seele", "pistol_1": "kafka", "pistol_2": "nicole",
	"rifle": "bronya", "throwing": "kirara",
}

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var orphan_floor := _orphans()
	var catalog := CATALOG.new()
	if _check(catalog.load_data(), "loads 48-unit catalog"):
		_test_imports()
		_test_catalog(catalog)
		await _test_materials()
		for group: String in MODELS:
			await _test_live_grips(catalog, group)
		await _test_phases()
	_check(_orphans() == orphan_floor, "weapon fixtures restore the original orphan count")
	print("Autochess checkpoint 11: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))


func _test_imports() -> void:
	var files := DirAccess.get_files_at(WEAPON_DIR)
	var models := Array(files).filter(func(file: String) -> bool: return file.ends_with(".glb"))
	_check(models.size() == 12, "the arsenal contains all 12 source GLBs")
	for key: String in HEIGHT_SPANS:
		var file := WEAPON_DIR + "weapon_%s.glb" % key
		var packed := load(file) as PackedScene
		if not _check(packed != null and FileAccess.file_exists(file + ".import"), "Godot imports " + key):
			continue
		var model: Node3D = packed.instantiate()
		root.add_child(model)
		var slots := {}
		var bounds := AABB()
		var features := {}
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			var box := (model.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
			bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
			features[String(mesh.name)] = box
			for surface in mesh.mesh.get_surface_count():
				slots[ARSENAL.material_slot(mesh.mesh.surface_get_material(surface))] = true
		_check(slots.size() == 4 and ARSENAL.MATERIAL_SLOTS.all(func(slot: StringName) -> bool: return slots.has(slot)),
			"four semantic material roles on " + key)
		_check(absf(bounds.size.y - HEIGHT_SPANS[key]) < 0.009 and bounds.has_point(Vector3.ZERO),
			"measured grip-centered Y-up bounds on " + key)
		match key:
			"rifle":
				_check(features.Rifle_MuzzleGem.get_center().z < -0.75 and bounds.end.z > 0.25, "rifle muzzle points down local negative Z")
			"pistol":
				var grip: AABB = features.Pistol_Grip
				_check(bounds.position.z < -0.31 and grip.position.z > -0.04, "pistol barrel extends forward past the grip on negative Z")
			"bow":
				_check(features.Bow_EnergyString.get_center().z > 0.06 and bounds.size.y > 1.3, "bow limbs use Y and the string is behind on positive Z")
		model.free()


func _test_catalog(catalog: CATALOG) -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ARSENAL.ARSENAL_PATH))
	_check(config.weapon_groups.size() == MODELS.size() and catalog.get_units().size() == 48,
		"arsenal covers 14 groups and the catalog has 48 units")
	for unit in catalog.get_units():
		var group := StringName(catalog.get_unit_motion(unit.char_id).weapon_group)
		var entries := ARSENAL.entries_for(group)
		var hands := {}
		for entry: Dictionary in entries:
			hands[entry.bone] = true
		var is_pair := group in [&"sword_shield", &"dual_blades_1", &"dual_blades_2"]
		var left_only := group in [&"bow", &"spellbook"]
		var valid := entries.size() == (2 if is_pair else 1) and hands.size() == entries.size()
		valid = valid and hands.has("LeftHand" if left_only else "RightHand")
		valid = valid and (not is_pair or hands.has("LeftHand"))
		valid = valid and entries.all(func(entry: Dictionary) -> bool:
			return (ResourceLoader.exists(entry.model, "PackedScene") and entry.position.size() == 3
				and entry.rotation_deg.size() == 3 and float(entry.scale) > 0))
		_check(valid, unit.char_id + " resolves calibrated hand attachments")
	var pair := ARSENAL.entries_for(&"sword_shield")
	_check(pair[0].model.ends_with("weapon_sword.glb") and is_equal_approx(pair[0].scale, 0.88)
		and pair[1].model.ends_with("weapon_shield.glb"), "shield group uses compact sword and standalone shield")


func _test_materials() -> void:
	for team: StringName in [ARSENAL.ALLY_THEME, ARSENAL.ENEMY_THEME]:
		var low := ARSENAL._theme_materials(team, 1)
		var middle := ARSENAL._theme_materials(team, 2)
		var high := ARSENAL._theme_materials(team, 3)
		var expected := 1.8 if team == ARSENAL.ALLY_THEME else 1.5
		var allied := team == ARSENAL.ALLY_THEME
		var crystal := Color("#F01AA8") if allied else Color("#148FFA")
		var silicone := Color("#33124D") if allied else Color("#CCEBF9")
		var metal := Color("#754770") if allied else Color("#D6E6F7")
		var ribbon := Color("#5C0D47") if allied else Color("#529EEB")
		_check(low.Mat_AccentCore.emission == crystal and low.Mat_Silicone.albedo_color == silicone
			and low.Mat_RoseGold.albedo_color == metal and low.Mat_Ribbon.albedo_color == ribbon
			and low.Mat_Silicone.clearcoat_enabled and is_equal_approx(low.Mat_Silicone.clearcoat, 0.96 if allied else 0.92)
			and is_equal_approx(low.Mat_RoseGold.metallic, 0.95 if allied else 0.96)
			and low.Mat_RoseGold.roughness > high.Mat_RoseGold.roughness,
			String(team) + " uses its PBR colors and sharper star-tier metal")
		_check(is_equal_approx(low.Mat_AccentCore.emission_energy_multiplier, expected)
			and is_equal_approx(middle.Mat_AccentCore.emission_energy_multiplier, expected * 1.20)
			and is_equal_approx(high.Mat_AccentCore.emission_energy_multiplier, expected * 1.45),
			String(team) + " has exact increasing star emission tiers")
		_check(is_same(high.Mat_AccentCore, ARSENAL._theme_materials(team, 3).Mat_AccentCore),
			String(team) + " reuses its material instances")
	ARSENAL.update_pulse()
	var core: StandardMaterial3D = ARSENAL._theme_materials(ARSENAL.ALLY_THEME, 3).Mat_AccentCore
	var first := core.emission_energy_multiplier
	await create_timer(0.24).timeout
	await process_frame
	ARSENAL.update_pulse()
	_check(not is_equal_approx(first, core.emission_energy_multiplier) and core.emission_energy_multiplier > 1.8 * 1.20,
		"three-star pulse animates without dropping below two-star emission")


func _test_live_grips(catalog: CATALOG, group: String) -> void:
	var char_id: String = MODELS[group]
	var profile := catalog.get_unit_motion(char_id)
	var actor := MOTION.new()
	actor.preview_pose_only = true
	actor.horizontal_motion_enabled = false
	actor.model_resource = catalog.get_unit(char_id).vrm_path
	actor.motion_resource = profile.basic_clips[0]
	root.add_child(actor)
	await process_frame
	await process_frame
	var weapon := ARSENAL.new()
	var palette := ARSENAL.ALLY_THEME if MODELS.keys().find(group) % 2 == 0 else ARSENAL.ENEMY_THEME
	if not _check(weapon.equip(actor, StringName(group), palette, 2), group + " attaches to a real VRM"):
		actor.queue_free()
		return
	var entries := ARSENAL.entries_for(StringName(group))
	var anchored := true
	var in_palm := true
	var aligned := true
	var first_hand := Vector3.INF
	var samples_moved := false
	var aim_checked := false
	for clip: String in [profile.basic_clips[0], profile.skill_clip]:
		actor.set_motion(clip, false, false)
		for phase: float in [0.18, 0.30, 0.48, 0.70]:
			actor.sample_time(actor.duration * phase)
			await process_frame
			for i in weapon._attachments.size():
				var attachment := weapon._attachments[i]
				var grip := attachment.get_node("Grip") as Node3D
				var side := String(entries[i].bone).trim_suffix("Hand")
				var index: int = actor.semantic_bones[entries[i].bone]
				var hand := actor.skeleton.get_bone_global_pose(index)
				anchored = anchored and attachment.get_parent() == actor.skeleton and attachment.bone_idx == index
				anchored = anchored and attachment.transform.origin.distance_to(hand.origin) < 0.0005
				anchored = anchored and attachment.transform.basis.x.normalized().dot(hand.basis.x.normalized()) > 0.999
				if i == 0:
					if first_hand.is_finite():
						samples_moved = samples_moved or hand.origin.distance_to(first_hand) > 0.10
					else:
						first_hand = hand.origin
				var index_knuckle := actor.skeleton.get_bone_global_pose(actor.semantic_bones[side + "IndexProximal"]).origin
				var little_knuckle := actor.skeleton.get_bone_global_pose(actor.semantic_bones[side + "LittleProximal"]).origin
				var middle_knuckle := actor.skeleton.get_bone_global_pose(actor.semantic_bones[side + "MiddleProximal"]).origin
				var indexward := (index_knuckle - little_knuckle).normalized()
				var fingertips := (middle_knuckle - hand.origin).normalized()
				var middle_local := hand.affine_inverse() * middle_knuckle
				var offset_ratio := grip.position.length() / middle_local.length()
				in_palm = in_palm and offset_ratio >= 0.53 and offset_ratio <= 1.40 and grip.position.z > 0.0
				var grip_basis := grip.transform.basis.orthonormalized()
				var shaft := (hand.basis * grip_basis.y).normalized()
				var forward := (hand.basis * -grip_basis.z).normalized()
				if group in ["rifle", "pistol_1", "pistol_2"]:
					aligned = aligned and forward.dot(fingertips) > 0.94 and shaft.dot(indexward) > 0.84
					if clip == profile.basic_clips[0] and phase == 0.30:
						var muzzle := -grip.global_basis.z.normalized()
						aim_checked = muzzle.dot(actor.global_basis.z.normalized()) > 0.88 and absf(muzzle.y) < 0.4
				elif group == "spellbook":
					aligned = aligned and forward.dot(hand.basis.z.normalized()) > 0.99
					if clip == profile.basic_clips[0] and phase == 0.48:
						aim_checked = (-grip.global_basis.z.normalized()).dot(Vector3.UP) > 0.60
				else:
					aligned = aligned and shaft.dot(indexward) > 0.88
					if clip == profile.basic_clips[0] and phase == 0.48 and group == "bow":
						var draw_hand := actor.skeleton.get_bone_global_pose(actor.semantic_bones.RightHand).origin
						var toward_draw := (actor.skeleton.to_global(draw_hand) - grip.global_position).normalized()
						aim_checked = grip.global_basis.y.normalized().dot(Vector3.UP) > 0.87
						aim_checked = aim_checked and grip.global_basis.z.normalized().dot(toward_draw) > 0.86
					elif group == "sword_shield" and i == 1:
						aligned = aligned and forward.dot(fingertips) > 0.81
	_check(anchored and samples_moved, group + " grips follow the moving bone origins and bases through basic and skill clips")
	_check(in_palm and aligned, group + " grip centers and axes match hand anatomy")
	if group in ["bow", "spellbook", "rifle", "pistol_1", "pistol_2"]:
		_check(aim_checked, group + " faces the intended direction at the sampled action beat")
	var overrides := ARSENAL._theme_materials(palette, 2)
	_check(not weapon._surfaces.is_empty() and weapon._surfaces.all(func(surface: Dictionary) -> bool:
		return (surface.mesh.layers == ARSENAL.ACTOR_LAYERS
			and is_same(surface.mesh.get_surface_override_material(surface.index), overrides[surface.slot]))),
		group + " uses cached semantic material overrides on character lighting layers")
	var attachments := weapon._attachments.duplicate()
	weapon.set_weapon_visible(false)
	_check(attachments.all(func(node: BoneAttachment3D) -> bool: return not node.visible), group + " visibility toggle hides every grip")
	weapon.dispose()
	weapon.dispose()
	_check(attachments.all(func(node: Variant) -> bool: return not is_instance_valid(node)), group + " disposes each bone attachment")
	actor.queue_free()
	await process_frame


func _test_phases() -> void:
	var baseline := _orphans()
	var fixture := Node3D.new()
	root.add_child(fixture)
	var shop := SHOP.new()
	var phase := PHASE.new()
	if not _check(shop.start_new_run(140).ok, "starts a real villa battle fixture"):
		fixture.queue_free()
		return
	shop.gold = 100
	if not _check(shop.buy_offer(0).ok and shop.deploy_from_bench(0, 4, 4).ok, "deploys a real owned unit"):
		fixture.queue_free()
		return
	var court := COURT.instantiate()
	court.position = HOME.L1_ORIGIN
	fixture.add_child(court)
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	fixture.add_child(home)
	home.bind(shop, court, board, phase)
	var director := DIRECTOR.new()
	fixture.add_child(director)
	director.bind(shop, phase, home, board, court)
	director.set_process(false)
	var id := int(shop.board[0].instance_id)
	var ally := _activate(home, shop, id)
	_check(ally.weapon == null, "10:00 allied resident has no visible weapon")
	phase.set_phase(PHASE.Phase.ENEMY_ARRIVAL)
	var enemy_id := int(board.get_enemy_wave()[0].instance_id)
	var guest_id := HOME.enemy_visitor_id(enemy_id)
	var enemy := _activate(home, shop, guest_id)
	_check(ally.weapon == null and enemy.weapon == null, "11:00 residents and guests are unarmed")
	phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
	_check(ally.weapon == null and enemy.weapon == null, "12:00 dining keeps weapons hidden")
	phase.set_phase(PHASE.Phase.BATTLE_PREP)
	_check(home.get_resident_state(id) == HOME.ResidentState.MARCH_TO_BOARD and ally.weapon == null and enemy.weapon == null,
		"13:00 weapons stay hidden while units are marching")
	home.complete_board_arrivals_immediately()
	home._update_actor_pose(id, home._residents[id], 0.0)
	home._update_actor_pose(guest_id, home._residents[guest_id], 0.0)
	await process_frame
	_check(home.get_resident_state(id) == HOME.ResidentState.ON_BOARD_READY and _is_shown(ally.weapon, ARSENAL.ALLY_THEME)
		and _is_shown(enemy.weapon, ARSENAL.ENEMY_THEME), "13:00 ready players and enemies use opposing themes")
	var prep_weapon := ally.weapon
	phase.set_phase(PHASE.Phase.BATTLE)
	director._prepare_roster()
	var fighter: DIRECTOR.Fighter = director._fighters[id]
	var foe: DIRECTOR.Fighter = director._fighters[enemy_id]
	_check(fighter.weapon == prep_weapon and _is_shown(fighter.weapon, ARSENAL.ALLY_THEME)
		and _is_shown(foe.weapon, ARSENAL.ENEMY_THEME), "14:00 director reuses resident grips with correct themes")
	if fighter.weapon != null:
		director._start_fall(fighter, true)
		_check(_is_shown(fighter.weapon, ARSENAL.ALLY_THEME), "fallen actor carries the weapon until battle cleanup")
	home.set_h_performance_borrowed(id, true)
	_check(ally.weapon == null, "H borrowing disposes the equipped weapon")
	home.set_h_performance_borrowed(id, false)
	director.enter_rest()
	_check(phase.get_phase() == PHASE.Phase.POST_BATTLE_REST and ally.weapon == null
		and home.set_spa_recovery_borrowed(id, true, false) and ally.weapon == null,
		"15:00 rest and visible SPA haulers keep weapons hidden")
	home.set_spa_recovery_borrowed(id, false)
	phase.advance_phase(shop)
	_check(ally.weapon == null and director._fighters.is_empty(), "10:00 rollover leaves no weapon grips or fighters")
	fixture.queue_free()
	await process_frame
	await process_frame
	_check(_orphans() == baseline, "battle fixture and real avatars leave zero new orphan nodes")


func _activate(home: HOME, shop: SHOP, id: int) -> HOME.Actor:
	var resident: HOME.Resident = home._residents[id]
	var actor := home._create_actor(resident.char_id, load(shop.get_unit_config(resident.char_id).vrm_path) as PackedScene)
	home._activate_actor(id, resident, actor)
	return actor


func _is_shown(weapon: ARSENAL, palette: StringName) -> bool:
	return weapon != null and weapon.theme == palette and not weapon._attachments.is_empty() and weapon._attachments.all(
		func(node: BoneAttachment3D) -> bool: return node.is_visible_in_tree())


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + label)
	return ok
