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
	var batch_a := slots.slots.values().filter(func(row): return row.get("batch") != "07b" and not row.get("npc_only", false))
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
		if row.get("batch") == "07b" or row.get("npc_only", false):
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
	for i in 60:
		if home.get_resident_state(bench) == HOME.ResidentState.DAILY_OCCUPY:
			break
		home.step_logic(0.05)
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
	_wait_for_daily_state(daily, DAILY.State.OCCUPY)
	_check(daily.state == DAILY.State.OCCUPY and slots.get_status(slots.claim_slot(SLOTS.PLAYER_ID)) == SLOTS.Status.OCCUPIED,
		"Q enters and occupies through the shared router")
	var pose_index: int = daily._pose_index
	_key(KEY_Q)
	_check(daily._pose_index != pose_index, "Q cycles pose while seated")
	_key(KEY_W)
	_wait_for_daily_state(daily, DAILY.State.IDLE)
	_check(not daily.has_activity() and slots.claim_slot(SLOTS.PLAYER_ID).is_empty(), "WASD exits cleanly")
	_check(daily.request_slot("lounge_sofa_03", true), "stage seat for Escape")
	_wait_for_daily_state(daily, DAILY.State.OCCUPY)
	_key(KEY_ESCAPE)
	_wait_for_daily_state(daily, DAILY.State.IDLE)
	_check(not daily.has_activity() and not menu.is_open(), "Escape leaves seat before quit confirmation")
	home.release_daily_slot(6)
	_check(home.assign_daily_slot(6, "lounge_sofa_01", true), "reserve sofa before H")
	home.step_logic(0.9)
	_check(interaction.start_performance("l1_lounge_sofa", "mmd_beee0d2eb57b_all", [7, 8]).ok, "H starts on the actual matching anchor")
	_check(slots.claim_slot(6).is_empty() and not slots.available("lounge_sofa_02", 6), "H preempts current users and blocks free slots")
	interaction.stop_performance("l1_lounge_sofa")
	_check(slots.available("lounge_sofa_02", 6), "normal activity returns after H ends")
	slots.clear_claims()
	_check_resident_pool_motion(home, slots, bench)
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



func _wait_for_daily_state(daily: DAILY, target: DAILY.State) -> void:
	for i in 200:
		if daily.state == target:
			return
		daily.step_logic(0.05)


func _check_resident_pool_motion(home: HOME, slots: SLOTS, id: int) -> void:
	var resident: HOME.Resident = home._residents[id]
	var pool_count := 0
	for row: Dictionary in slots.slots.values():
		if not row.has("pose_steps"):
			continue
		pool_count += 1
		home.release_daily_slot(id)
		if not _check(home.assign_daily_slot(id, row.slot_id, true), "NPC claims pool slot " + row.slot_id):
			continue
		_check_resident_pool_leg(home, id, resident, &"sit_enter")
		_check(resident.state == HOME.ResidentState.DAILY_OCCUPY, "NPC sits after reaching " + row.slot_id)
		home._exit_daily(id, resident)
		_check_resident_pool_leg(home, id, resident, &"sit_exit")
		_check(resident.position.is_equal_approx(row.exit_pos) and slots.claim_slot(id).is_empty(),
			"NPC walks back to dry ground from " + row.slot_id)
	_check(pool_count == 13, "NPC forward-motion checks cover all 13 pool paths")


func _check_resident_pool_leg(home: HOME, id: int, resident: HOME.Resident, stationary_motion: StringName) -> void:
	var flow := resident.daily_transition
	var forward_steps := 0
	var stationary_frames := 0
	var aligned := true
	var separated := true
	for i in 480:
		if flow == null or flow.stage == null:
			break
		var before := flow.stage.motion
		var position_before := resident.position
		var distance_before := flow.walk_distance
		home._step_daily(id, resident, 1.0 / 60.0)
		var travel := (resident.position - position_before).slide(Vector3.UP)
		var stride := flow.walk_distance - distance_before
		aligned = aligned and stride >= 0.0
		if travel.length_squared() > 0.00000001:
			var forward := Vector3(sin(resident.yaw), 0.0, cos(resident.yaw))
			aligned = aligned and forward.dot(travel.normalized()) > 0.5 and stride > 0.0
			separated = separated and (stationary_frames == 0 if stationary_motion == &"sit_enter" else stationary_frames > 0)
			forward_steps += 1
		if flow.stage != null and before == stationary_motion and flow.stage.motion == stationary_motion:
			separated = separated and resident.position.is_equal_approx(position_before)
			stationary_frames += 1
	_check(aligned and forward_steps > 0, "NPC " + String(stationary_motion) + " uses forward travel and positive A05 steps")
	_check(separated and stationary_frames > 0, "NPC " + String(stationary_motion) + " happens at a fixed point")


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
