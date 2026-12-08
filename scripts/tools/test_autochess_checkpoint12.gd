extends SceneTree

const EXPRESSIONS := preload("res://scripts/characters/vrm_expression_driver.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const CORPSE := preload("res://scripts/characters/corpse_ragdoll_controller.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var orphan_floor := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_test_vmd_json()
	await _test_vrm_bindings()
	await _test_motion_contexts()
	await _test_ragdoll_closed_eyes()
	await process_frame
	await process_frame
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphan_floor,
		"expression tests leave zero orphan nodes")
	print("Autochess checkpoint 12: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))


func _test_vmd_json() -> void:
	EXPRESSIONS.ensure_vmd_loaded()
	_check(EXPRESSIONS.get_vmd_track_count() >= 32, "loads at least 32 extracted MMD VMD facial tracks")
	_check(EXPRESSIONS.has_vmd_track("mmd_0a3f6ba5f5de_a") and EXPRESSIONS.has_vmd_track("mmd_0a3f6ba5f5de_b"),
		"manifest basenames match extracted VMD expression keys")
	var valid_order := true
	var within_caps := true
	for key: String in EXPRESSIONS._vmd_tracks:
		var channels: Dictionary = EXPRESSIONS._vmd_tracks[key].get("channels", {})
		for ch: String in channels:
			var prev_t := -1.0
			for pair in channels[ch]:
				var t := float(pair[0])
				var v := float(pair[1])
				if t < prev_t:
					valid_order = false
				prev_t = t
				if v < 0.0 or v > 1.0:
					within_caps = false
	_check(valid_order and within_caps, "all VMD expression keyframes are sorted and bounded within [0, 1]")


func _test_vrm_bindings() -> void:
	var catalog := CATALOG.new()
	_check(catalog.load_data(), "loads 48-unit catalog for VRM expression audit")
	var sample_ids := ["keqing", "acheron", "ganyu", "noelle", "barbara"]
	for cid: String in sample_ids:
		var path := String(catalog.get_unit(cid).vrm_path)
		var packed := load(path) as PackedScene
		var inst := packed.instantiate() as Node3D
		root.add_child(inst)
		var driver := EXPRESSIONS.new()
		var ok := driver.bind(inst)
		var core_ok := true
		for ch in ["blink", "aa", "oh", "happy", "relaxed", "angry"]:
			core_ok = core_ok and driver.has_channel(ch)
		_check(ok and core_ok, cid + " binds all core VRM 1.0 facial expression channels")
		driver.apply_weights({"blink": 0.75, "aa": 0.4})
		var mutated := false
		for entry: Dictionary in driver._bindings["blink"]:
			var mesh: MeshInstance3D = entry.mesh
			if mesh.get_blend_shape_value(int(entry.index)) > 0.5:
				mutated = true
		_check(mutated, cid + " applies live blendshape weights directly to its MeshInstance3D")
		driver.reset_neutral()
		inst.queue_free()
	await process_frame


func _test_motion_contexts() -> void:
	var catalog := CATALOG.new()
	catalog.load_data()
	var actor := MOTION.new()
	actor.preview_pose_only = true
	actor.horizontal_motion_enabled = false
	actor.model_resource = String(catalog.get_unit("keqing").vrm_path)
	actor.motion_resource = "res://assets/animations/paired_motion_review/motions/mmd_0a3f6ba5f5de_a.res"
	root.add_child(actor)
	await process_frame
	_check(actor.expression_driver != null and actor.expression_driver.is_bound(),
		"SharedHumanoidMotion auto-binds VrmExpressionDriver")

	# 1. Real MMD VMD expression track varies across timestamps
	var seen_non_empty := false
	var first_snap := {}
	var varied := false
	for sample_t in [0.5, 4.0, 12.0, 24.0, 42.0]:
		actor.sample_time(sample_t)
		var w := actor.expression_driver.get_last_weights()
		if not w.is_empty():
			seen_non_empty = true
			if first_snap.is_empty():
				first_snap = w
			elif w != first_snap:
				varied = true
	_check(seen_non_empty and varied, "MMD H animation drives real time-varying VMD facial expressions")

	# 2. Daily sleep closes eyes
	actor.set_motion("res://assets/animations/daily_life/daily_lie_sleep.tres", false, false)
	actor.sample_time(0.5)
	_check(float(actor.expression_driver.get_last_weights().get("blink", 0.0)) >= 0.95,
		"daily_lie_sleep gently closes the eyes")

	# 3. Battle down closes eyes
	actor.set_motion("res://assets/animations/koikatsu_battle/kk_battle_sword_04_down_00.tres", false, false)
	actor.sample_time(1.0)
	_check(float(actor.expression_driver.get_last_weights().get("blink", 0.0)) >= 0.95,
		"battle down animation closes the eyes")

	# 4. Battle attack uses focused brow
	actor.set_motion("res://assets/animations/koikatsu_battle/kk_battle_sword_00_attack_00.tres", false, false)
	actor.sample_time(1.0)
	_check(float(actor.expression_driver.get_last_weights().get("angry", 0.0)) > 0.15,
		"battle attack applies restrained focused expression")

	# 5. Koikatsu H reuses authentic category-matched MMD VMD facial tracks
	_check(EXPRESSIONS._resolve_mmd_reference_track("kk_nohand_fera_a") == "mmd_16a2ecfb7781_a"
		and EXPRESSIONS._resolve_mmd_reference_track("kk_nohand_fera_b") == "mmd_781d8c87fd79_b"
		and EXPRESSIONS._resolve_mmd_reference_track("kk_oshitsuke_paizuri_a") == "mmd_0a3f6ba5f5de_a"
		and EXPRESSIONS._resolve_mmd_reference_track("kk_isu_onani_a") == "mmd_6e891982bb51_a"
		and EXPRESSIONS._resolve_mmd_reference_track("kk_ekiben_b") == "mmd_c63e75bc7057_a",
		"Koikatsu H motions map by category and role to authentic MMD VMD facial tracks")
	actor.set_motion("res://assets/animations/paired_motion_review/motions/kk_ekiben_b.res", false, false)
	var kk_varied := false
	var kk_first := {}
	for sample_t in [0.5, 4.0, 10.0, 18.0, 26.0]:
		actor.sample_time(sample_t)
		var kw := actor.expression_driver.get_last_weights()
		if not kw.is_empty():
			if kk_first.is_empty():
				kk_first = kw
			elif kw != kk_first:
				kk_varied = true
	_check(not kk_first.is_empty() and kk_varied,
		"Koikatsu H animation drives authentic time-varying MMD facial keyframes")

	# 6. Idle periodic blink fires within a 4.6 s window
	actor.set_motion("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres", false, false)
	var max_blink := 0.0
	for step in 92:
		actor.sample_time(fposmod(step * 0.05, actor.duration))
		max_blink = maxf(max_blink, float(actor.expression_driver.get_last_weights().get("blink", 0.0)))
	_check(max_blink > 0.5, "idle motion performs natural periodic blinking")

	actor.queue_free()
	await process_frame


func _test_ragdoll_closed_eyes() -> void:
	var catalog := CATALOG.new()
	catalog.load_data()
	var body := CORPSE.new()
	body.vrm_path = String(catalog.get_unit("noelle").vrm_path)
	body.current_character_id = "noelle"
	root.add_child(body)
	await process_frame
	_check(body.expression_driver != null and body.expression_driver.is_bound()
		and float(body.expression_driver.get_last_weights().get("blink", 0.0)) >= 0.95,
		"post-battle ragdoll corpse closes eyes automatically")
	body.dispose()
	await process_frame


func _check(ok: bool, detail: String) -> bool:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + detail)
	return ok
