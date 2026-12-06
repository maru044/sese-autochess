extends SceneTree

const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")
const MENU := preload("res://scripts/island/island_escape_menu.gd")
const H := preload("res://scripts/island/island_h_interaction_controller.gd")
const RUN := preload("res://scripts/autochess/autochess_run_state.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const IDS := ["noelle", "lynette", "barbara", "fischl", "ningguang", "stelle", "ellen", "nicole",
	"yukong", "kirara", "qingque", "tingyun"]

var _passed := 0
var _failed := 0
var _faces_by_name := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var slots := SLOTS.new()
	if _check(slots.load_data(), "daily slots and motion catalog load"):
		_check_assets(slots)
		_check_surfaces(slots)
		_check_locks(slots)
		await _check_live_pose(slots)
	await _check_integration()
	print("Autochess checkpoint 07A: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _check_assets(slots: SLOTS) -> void:
	_check(slots.motions.clips.size() == 6 and slots.motions.seat_height_tiers.has_all(["low", "regular", "high"]), "six clips and all three first-batch height tiers")
	var animations := {}
	for id: String in slots.motions.clips:
		var row: Dictionary = slots.motions.clips[id]
		var clip := load(row.path) as Animation
		_check(clip != null and clip.get_meta("shared_humanoid_schema", 0) == 1
			and clip.length > 0.0 and (clip.loop_mode != Animation.LOOP_NONE) == row.loop, "daily shared animation " + id)
		animations[id] = clip
	var idle: Animation = animations.sit_idle
	var dine: Animation = animations.sit_dine
	for role: String in ["Hips", "LeftUpperLeg", "RightLowerLeg", "LeftFoot", "RightToes"]:
		var path := NodePath("GeneralSkeleton:" + role)
		var first := idle.find_track(path, Animation.TYPE_ROTATION_3D)
		var second := dine.find_track(path, Animation.TYPE_ROTATION_3D)
		_check(first >= 0 and second >= 0 and absf(idle.rotation_track_interpolate(first, 0.0).dot(
			dine.rotation_track_interpolate(second, 1.0))) > 0.995, "dining preserves seated lower body " + role)
	var wrist := dine.find_track(^"GeneralSkeleton:RightHand", Animation.TYPE_ROTATION_3D)
	_check(wrist >= 0 and absf(dine.rotation_track_interpolate(wrist, 0.0).dot(
		dine.rotation_track_interpolate(wrist, 0.9))) < 0.9995, "dining applies a distinct upper-body gesture")


func _check_surfaces(slots: SLOTS) -> void:
	var island := (load("res://scenes/clover_island.tscn") as PackedScene).instantiate()
	var structure := island.get_node("Landscape/Structures")
	var batch_a := slots.slots.values().filter(func(row): return row.get("batch") != "07b")
	_check(batch_a.size() == 38, "exactly 38 first-batch slot IDs")
	var distribution := {}
	for row: Dictionary in batch_a:
		distribution[row.zone_id] = int(distribution.get(row.zone_id, 0)) + 1
		_check(_near_surface(_faces(structure, row.surface_mesh), row.seat_pos, 0.035), "seat height " + row.slot_id)
		var floor := _faces(structure, row.standing_mesh)
		_check(_near_surface(floor, row.approach_pos, 0.045) and _near_surface(floor, row.exit_pos, 0.045),
			"approach and exit supported " + row.slot_id)
	_check(distribution == {"lounge": 14, "dining": 12, "west_garden": 4, "connector": 5, "spectator": 3}, "expected capacity per area")
	_check_routes(structure, slots)
	_faces_by_name.clear()
	island.free()


func _check_routes(structure: Node, slots: SLOTS) -> void:
	var floor := PackedVector3Array()
	for name in ["02_TeakDeck", "L2_East_Grandstand_Wood", "Spiral_GlassBridge_Deck", "01_WhiteShell"]:
		floor.append_array(_faces(structure, name))
	for name in ["22_SpiralWalk", "25_SpiralBridgeWalk"]:
		var collider := structure.get_node("Pavilion/" + name) as Node3D
		var shape := collider.get_node("CollisionShape3D") as CollisionShape3D
		var pavilion := collider.get_parent() as Node3D
		floor.append_array(pavilion.transform * collider.transform * shape.transform * shape.shape.get_faces())
	var points := HOME.DAILY_GRAPH.duplicate()
	for i in HOME.WAYPOINTS.size():
		points[i] = HOME.WAYPOINTS[i]
	var stairs: Array[int] = [50]
	for i in HOME.SPIRAL.size():
		points[100 + i] = HOME.SPIRAL[i]
		stairs.append(100 + i)
	stairs.append(51)
	var paths := HOME.DAILY_PATHS.duplicate()
	paths.append(stairs)
	for path: Array in paths:
		for i in range(1, path.size()):
			_check(_supported_segment(floor, points[path[i - 1]], points[path[i]]),
				"authored access path %d to %d" % [path[i - 1], path[i]])
	for row: Dictionary in slots.slots.values():
		if row.get("batch") == "07b":
			continue
		_check(_supported_segment(floor, points[int(row.routing_node)], row.approach_pos), "authored approach path " + row.slot_id)


func _supported_segment(floor: PackedVector3Array, start: Vector3, finish: Vector3) -> bool:
	var samples := maxi(2, ceili(start.distance_to(finish) / 0.17))
	for i in range(samples + 1):
		if not _near_surface(floor, start.lerp(finish, float(i) / samples), 0.18):
			return false
	return true


func _faces(structure: Node, name: String) -> PackedVector3Array:
	if not _faces_by_name.has(name):
		var faces := PackedVector3Array()
		for mesh: MeshInstance3D in structure.find_children(name, "MeshInstance3D", true, false):
			var xf := Transform3D.IDENTITY
			var node := mesh as Node3D
			while node != null:
				xf = node.transform * xf
				node = node.get_parent() as Node3D
			faces.append_array(xf * mesh.mesh.get_faces())
		_faces_by_name[name] = faces
	return _faces_by_name[name]


func _near_surface(faces: PackedVector3Array, point: Vector3, tolerance: float) -> bool:
	for i in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(point + Vector3.UP * tolerance, Vector3.DOWN,
			faces[i], faces[i + 1], faces[i + 2])
		if hit != null and absf(hit.y - point.y) <= tolerance:
			return true
	return false


func _check_locks(slots: SLOTS) -> void:
	slots.set_phase("12:00")
	var id := "dining_table_01"
	_check(slots.reserve(id, 1) == 0 and slots.available(id, SLOTS.PLAYER_ID), "player lunch grace")
	slots.step(8.0)
	var first := slots.reserve(id, 1, 0.25)
	_check(first > 0 and slots.reserve(id, 2) == 0 and slots.reserve("dining_table_02", 1) == 0, "unique owner and slot")
	slots.step(0.25)
	var second := slots.reserve(id, 2)
	_check(second > first and not slots.release(1, first) and slots.occupy(2, second), "deadline and stale token protection")
	_check(slots.begin_exit(2, second) and slots.get_status(id) == SLOTS.Status.EXITING, "exit holds lock until released")
	slots.begin_h("l1_dining_table")
	_check(slots.claim_slot(2).is_empty() and not slots.available(id, 3), "H evicts and blocks conflicting furniture")
	slots.end_h("l1_dining_table")
	_check(slots.available(id, 3), "releasing H frees daily furniture")
	slots.clear_claims()


func _check_live_pose(slots: SLOTS) -> void:
	var catalog := CATALOG.new()
	catalog.load_data()
	var models: Array = catalog.get_units().map(func(row): return {"id": row.char_id, "path": row.vrm_path})
	models.append({"id": "lumine", "path": "res://assets/characters/roster/lumine/lumine.vrm"})
	_check(models.size() == 49, "validate all 48 owned VRMs and the Master model")
	for entry: Dictionary in models:
		var id: String = entry.id
		var pose := MOTION.new()
		pose.model_resource = entry.path
		pose.motion_resource = slots.motion_for("sit_idle")
		pose.preview_pose_only = true
		root.add_child(pose)
		await process_frame
		await process_frame
		for slot in ["lounge_sofa_02", "dining_table_02", "spectator_sofa_01"]:
			var row: Dictionary = slots.slots[slot]
			pose.global_position = Vector3(row.seat_pos.x, row.approach_pos.y, row.seat_pos.z)
			pose.rotation.y = row.facing_yaw
			var tier: Dictionary = slots.motions.seat_height_tiers[row.seat_height_tier]
			pose.sample_time(0.7)
			pose.fit_daily_seat(row.seat_pos, row.approach_pos.y, tier.pelvis_above_seat_m, 0.004, 1.0)
			var adjusted := pose.skeleton.to_global(pose.skeleton.get_bone_global_pose(pose.pelvis).origin)
			_check(adjusted.distance_to(row.seat_pos + Vector3.UP * float(tier.pelvis_above_seat_m)) < 0.01,
				"pose pelvis matches measured seat " + id + " " + slot)
			for side in ["Left", "Right"]:
				var foot := _bone_height(pose, side + "Foot")
				var toes := _bone_height(pose, side + "Toes")
				var height: float = minf(foot, toes) - row.approach_pos.y
				_check(height >= -0.006 and height <= 0.095, "feet grounded " + id + " " + slot + " " + side + str(height))
		pose.queue_free()
		await process_frame


func _bone_height(pose: MOTION, id: String) -> float:
	var index: int = pose.semantic_bones.get(id, pose.skeleton.find_bone(id))
	return pose.skeleton.to_global(pose.skeleton.get_bone_global_pose(index).origin).y


func _check_integration() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var shop := SHOP.new()
	shop.start_new_run(140)
	shop.gold = 100
	shop.level = 8
	for i in IDS.size():
		var char_id: String = IDS[i]
		if not shop.offers[0].is_empty():
			shop.pool_counts[shop.offers[0].char_id] += 1
		shop.pool_counts[char_id] -= 1
		shop.offers[0] = {"char_id": char_id, "cost": int(shop.get_unit_config(char_id).cost)}
		_check(shop.buy_offer(0).ok, "buy resident " + char_id)
		if i < 4:
			shop.deploy_from_bench(0, i, 0)
	var slots := SLOTS.new()
	slots.load_data()
	var phase := PHASE.new()
	var court := COURT.instantiate()
	host.add_child(court)
	court.position = Vector3(51.2, 0.0, 51.2)
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	host.add_child(home)
	home.bind(shop, court, board, phase, slots)
	var player := PLAYER.instantiate()
	host.add_child(player)
	player.set_physics_process(false)
	var daily := DAILY.new()
	host.add_child(daily)
	daily.bind(player, slots, true)
	var interaction := H.new()
	interaction.logic_only = true
	host.add_child(interaction)
	interaction.bind(RUN.new(shop), phase, home, player)
	interaction.daily_slots = slots
	var menu := MENU.new()
	host.add_child(menu)
	menu.bind(player, null, interaction)
	menu.daily_interaction = daily
	await process_frame
	phase.set_phase(PHASE.Phase.NOON_ACTIVITY)
	var hit := slots.reserve("dining_table_01", SLOTS.PLAYER_ID)
	slots.release(SLOTS.PLAYER_ID, hit)
	var watched := {}
	for i in 390:
		home.step_logic(0.10)
		for id: int in range(1, 13):
			if home.get_resident_state(id) == HOME.ResidentState.DAILY_OCCUPY:
				watched[id] = home.get_daily_slot(id)
	_check(watched.size() == 12 and watched.values().all(func(id): return id.begins_with("dining_table")),
		"all 12 residents can reach lunch during the scheduled phase")
	_check(watched.values().size() == _unique(watched.values()), "lunch assignments use distinct seats")
	_check(IDS.size() == watched.keys().filter(func(id): return home.get_resident_state(id) == HOME.ResidentState.DAILY_OCCUPY).size(),
		"twelve residents remain seated at once")
	phase.set_phase(PHASE.Phase.BATTLE_PREP)
	for id in range(1, 5):
		_check(slots.claim_slot(id).is_empty() and home.get_resident_state(id) == HOME.ResidentState.MARCH_TO_BOARD,
			"deployed releases daily before walking to board")
	for i in 8:
		home.step_logic(0.1)
	var bench := 5
	home.release_daily_slot(bench)
	_check(home.assign_daily_slot(bench, "spectator_sofa_01", true), "bench can reserve lookout at prep")
	home.step_logic(0.9)
	phase.set_phase(PHASE.Phase.BATTLE)
	_check(home.get_resident_state(bench) == HOME.ResidentState.DAILY_OCCUPY
		and home.get_daily_slot(bench) == "spectator_sofa_01", "bench keeps seat during battle")
	phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
	var target: Dictionary = slots.slots.lounge_sofa_04
	var forward := Vector3(0, 0, -1)
	var where: Vector3 = target.seat_pos + Vector3(0, -0.527, 1.0)
	var blocked := slots.reserve(target.slot_id, 72)
	var picked := daily.choose_slot(where, forward, forward)
	_check(blocked > 0 and picked.get("furniture_id") == target.furniture_id and picked.get("slot_id") != target.slot_id,
		"look at an occupied sofa seat and select an empty neighbor")
	_check(daily.choose_slot(where, -forward, -forward).is_empty(), "avoid target behind camera")
	slots.release(72, blocked)
	player.global_position = where
	player.camera.global_position = where + Vector3(0, 1.15, 1.35)
	player.camera.look_at(target.seat_pos)
	player.camera.make_current()
	_key(KEY_Q)
	daily.step_logic(1.5)
	daily.step_logic(0.9)
	_check(daily.state == DAILY.State.OCCUPY and slots.get_status(slots.claim_slot(SLOTS.PLAYER_ID)) == SLOTS.Status.OCCUPIED,
		"Q enters and occupies through the shared router")
	var pose_index: int = daily._pose_index
	_key(KEY_Q)
	_check(daily._pose_index != pose_index, "Q cycles pose while seated")
	_key(KEY_W)
	daily.step_logic(0.5)
	_check(not daily.has_activity() and slots.claim_slot(SLOTS.PLAYER_ID).is_empty(), "WASD exits cleanly")
	_check(daily.request_slot("lounge_sofa_03", true), "stage seat for Escape")
	daily.step_logic(0.9)
	_key(KEY_ESCAPE)
	daily.step_logic(0.5)
	_check(not daily.has_activity() and not menu.is_open(), "Escape leaves seat before quit confirmation")
	home.release_daily_slot(6)
	_check(home.assign_daily_slot(6, "lounge_sofa_01", true), "reserve sofa before H")
	home.step_logic(0.9)
	_check(interaction.start_performance("l1_lounge_sofa", "mmd_beee0d2eb57b_all", [7, 8]).ok, "H starts on the actual matching anchor")
	_check(slots.claim_slot(6).is_empty() and not slots.available("lounge_sofa_02", 6), "H preempts current users and blocks free slots")
	interaction.stop_performance("l1_lounge_sofa")
	_check(slots.available("lounge_sofa_02", 6), "normal activity returns after H ends")
	phase.advance_phase(shop)
	_check(slots._claims.is_empty(), "new day clears all prior claims")
	var orphan_baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for day in range(2, 9):
		phase.advance_phase(shop)
		phase.advance_phase(shop)
		for step in 160:
			home.step_logic(0.2)
		var live_residents := home.get_resident_count() + home.get_enemy_visitors().size()
		_check(not slots._claims.is_empty() and slots._claims.size() <= live_residents
			and slots._claims.values().size() == _unique(slots._owners.values()),
			"daily reservations stay bounded on day " + str(day))
		phase.set_phase(PHASE.Phase.BATTLE_PREP)
		home.step_logic(0.5)
		phase.set_phase(PHASE.Phase.BATTLE)
		phase.set_phase(PHASE.Phase.POST_BATTLE_REST)
		phase.advance_phase(shop)
		_check(slots._claims.is_empty() and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphan_baseline,
			"dawn leaves no reservations or new orphans on day " + str(day))
	host.queue_free()
	await process_frame


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)


func _unique(values: Array) -> int:
	var seen := {}
	for value in values:
		seen[value] = true
	return seen.size()


func _check(ok: bool, description: String) -> bool:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + description)
	return ok
