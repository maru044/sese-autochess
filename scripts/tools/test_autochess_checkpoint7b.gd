extends SceneTree

const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const DAILY := preload("res://scripts/island/island_daily_interaction_controller.gd")
const PLAYER := preload("res://scenes/characters/world_lumine.tscn")
const PLAYER_SCRIPT := preload("res://scripts/world_character_controller.gd")
const COURT_SCRIPT := preload("res://scripts/l1_central_courtyard.gd")
const ISLAND := preload("res://scenes/clover_island.tscn")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MENU := preload("res://scripts/island/island_escape_menu.gd")

var _passed := 0
var _failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var slots := SLOTS.new()
	_check(slots.load_data(), "daily data loads")
	var furniture := slots.slots.values().filter(func(row): return not row.get("npc_only", false))
	_check(furniture.size() == 75, "75 existing player and resident furniture slots")
	_check(slots.slots.size() - furniture.size() == 9, "nine separate resident scenic stops")
	var world := ISLAND.instantiate() as Node3D
	var script: Script = world.get_script()
	world.set_script(null)
	root.add_child(world)
	world.set_script(script)
	world.set_process(false)
	world.set_physics_process(false)
	world.pavilion = world.get_node("Landscape/Structures/Pavilion")
	world._setup_pavilion_materials_and_collision(ShaderMaterial.new())
	var pawn := PLAYER.instantiate() as PLAYER_SCRIPT
	world.add_child(pawn)

	var daily := DAILY.new()
	world.add_child(daily)
	daily.bind(pawn, slots)
	var menu := MENU.new()
	world.add_child(menu)
	menu.bind(pawn, null, null)
	menu.daily_interaction = daily
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	await physics_frame
	await physics_frame
	_check_surfaces(world, slots, pawn)
	_check_paths(world, slots)
	await _exercise_player(world, slots, pawn, daily, camera)
	daily.interrupt()
	pawn.set_physics_process(false)
	_check_master_pool_motion(slots, pawn, daily)
	await _exercise_home(world, slots)
	world.queue_free()
	await process_frame
	print("Autochess checkpoint 07B: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))

func _check_paths(world: Node3D, slots: SLOTS) -> void:
	var points := HOME.DAILY_GRAPH.duplicate()
	for id in HOME.WAYPOINTS.size():
		points[id] = HOME.WAYPOINTS[id]
	for key: String in slots.routing.points:
		var xyz: Array = slots.routing.points[key]
		points[int(key)] = Vector3(xyz[0], xyz[1], xyz[2])
	var space := world.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1
	var edges := {}
	for path: Array in slots.routing.paths:
		for i in range(1, path.size()):
			var first := int(path[i - 1])
			var last := int(path[i])
			if first == last or edges.has(Vector2i(first, last)):
				continue
			edges[Vector2i(first, last)] = true
			var a: Vector3 = points[first]
			var b: Vector3 = points[last]
			var samples := maxi(1, ceili(a.distance_to(b) / 0.18))
			var unsupported: Variant = null
			for j in range(samples + 1):
				var point := a.lerp(b, float(j) / samples)
				ray.from = point + Vector3.UP * 0.22
				ray.to = point - Vector3.UP * 0.22
				var hit := space.intersect_ray(ray)
				if hit.is_empty() or hit.normal.y < 0.55:
					unsupported = point
					break
			_check(unsupported == null, "routed walk has support %d to %d at %s" % [first, last, unsupported])


func _check_surfaces(world: Node3D, slots: SLOTS, pawn: PLAYER_SCRIPT) -> void:
	var counts := {}
	var anchors: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/autochess/h_interaction_anchors.json"))
	var known := {}
	for anchor: Dictionary in anchors.anchors:
		known[anchor.id] = true
	var cached := {}
	for row: Dictionary in slots.slots.values():
		if row.get("batch") != "07b":
			continue
		var kind: String = row.activity_type
		counts[kind] = counts.get(kind, 0) + 1
		var standing: Vector3 = row.exit_pos
		var ray := PhysicsRayQueryParameters3D.create(standing + Vector3.UP * 0.11, standing - Vector3.UP * 0.14, 1, [pawn.get_rid()])
		var ground := world.get_world_3d().direct_space_state.intersect_ray(ray)
		_check(not ground.is_empty(), "usable floor at " + row.slot_id)
		var name: String = row.surface_mesh
		if not cached.has(name):
			var mesh: MeshInstance3D = world.find_child(name, true, false)
			cached[name] = mesh.global_transform * mesh.mesh.get_faces()
		var support: Vector3 = row.seat_pos
		if kind == "pool_soak":
			support.y = row.support_floor_y
		_check(_near_surface(cached[name], support, 0.033), "mesh support " + row.slot_id)
		if kind == "lie":
			_check(_near_surface(cached[name], SLOTS.TRANSITION.bed_edge(row), 0.033), "mattress supports the bedside sitting point " + row.slot_id)
			_check_bed_stages(row)
		_check(slots.routing.points.has(str(int(row.routing_node))), "routing join for " + row.slot_id)
		var token := slots.reserve(row.slot_id, 302)
		_check(token != 0 and slots.occupy(302, token), "claim " + row.slot_id)
		for h_id: String in row.mutex_h_anchor_ids:
			_check(known.has(h_id), "real H association " + h_id)
			slots.begin_h(h_id)
			_check(slots.claim_slot(302).is_empty() and not slots.available(row.slot_id, 302), "two-way H exclusion " + row.slot_id)
			slots.end_h(h_id)
			token = slots.reserve(row.slot_id, 302)
		slots.release(302, token)
	_check(counts == {"lie": 8, "sit": 16, "pool_soak": 7, "pool_sit": 6}, "new batch distribution")

func _check_bed_stages(row: Dictionary) -> void:
	var observed: Array[StringName] = []
	var position := SLOTS.TRANSITION.occupied_position(row)
	var flow := SLOTS.TRANSITION.enter(row, position, row.facing_yaw)
	var stays_on_bedside := true
	for entering in [true, false]:
		if not entering:
			flow = SLOTS.TRANSITION.leave(row, position, row.facing_yaw)
		for i in 120:
			if flow.stage == null:
				break
			var clip: StringName = flow.stage.motion
			if clip != &"idle" and (observed.is_empty() or observed[-1] != clip):
				observed.append(clip)
			flow.step(1.0 / 60.0)
			stays_on_bedside = stays_on_bedside and flow.position.is_equal_approx(position)
	_check(observed == [&"sit_enter", &"lie_sleep", &"sit_idle", &"sit_exit"] and stays_on_bedside,
		"bedside sitting, reclining, sitting up and standing sequence " + row.slot_id)


func _near_surface(faces: PackedVector3Array, point: Vector3, tolerance: float) -> bool:
	var from := point + Vector3.UP * tolerance
	for i in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(from, Vector3.DOWN,
			faces[i], faces[i + 1], faces[i + 2])
		if hit != null and absf(hit.y - point.y) <= tolerance:
			return true
	return false

func _exercise_player(world: Node3D, slots: SLOTS, pawn: PLAYER_SCRIPT, daily: DAILY, camera: Camera3D) -> void:
	for scenario: Array in [
		["spectator_sofa_03", Vector3(74.089, 7.8, 69.228), KEY_W],
		["spectator_sofa_01", Vector3(74.60, 8.25, 66.73), KEY_SPACE],
		["spectator_sofa_01", Vector3(74.546, 7.8, 64.878), KEY_ESCAPE],
		["l2_suite_01_bed_01", slots.slots.l2_suite_01_bed_01.approach_pos, KEY_W],
		["round_pool_soak_03", slots.slots.round_pool_soak_03.approach_pos, KEY_SPACE],
		["spa_submerged_seat_01", slots.slots.spa_submerged_seat_01.approach_pos, KEY_ESCAPE],
	]:
		var row: Dictionary = slots.slots[scenario[0]]
		pawn.global_position = scenario[1] + Vector3.UP * 0.012
		pawn.velocity = Vector3.ZERO
		camera.global_position = pawn.global_position + Vector3.UP * 1.43
		camera.look_at(row.seat_pos + Vector3.UP * 0.24)
		await physics_frame
		await process_frame
		_key(KEY_Q)
		var picked := slots.claim_slot(SLOTS.PLAYER_ID)
		_check(picked.begins_with(row.furniture_id) or (row.zone_id == "spa" and picked.begins_with("spa_")),
			"real Q selects furniture from " + str(scenario[1]) + " selected " + picked)
		for i in 420:
			if daily.state in [DAILY.State.IDLE, DAILY.State.OCCUPY]:
				break
			await physics_frame
		_check(daily.state == DAILY.State.OCCUPY, "real collision walk and entry from " + str(scenario[1]) + " at " + str(pawn.global_position))
		if daily.state == DAILY.State.OCCUPY:
			var selected: Dictionary = slots.slots[picked]
			await process_frame
			if selected.activity_type == "lie":
				_check(daily._sampler.motion_resource == slots.motion_for("lie_sleep"), "live A32 sleep sampler")
				var hips := daily._sampler._daily_bone_world("Hips")
				var chest := daily._sampler._daily_bone_world("Chest")
				_check(absf(minf(hips.y, chest.y) - selected.seat_pos.y - 0.105) < 0.025,
					"reclining body uses rendered mattress plane")
				var mattress: MeshInstance3D = world.find_child(selected.surface_mesh, true, false)
				var faces: PackedVector3Array = mattress.global_transform * mattress.mesh.get_faces()
				for semantic in ["Head", "LeftToes", "RightToes"]:
					var point := daily._sampler._daily_bone_world(semantic)
					point.y = selected.seat_pos.y
					_check(_near_surface(faces, point, 0.035), semantic + " stays over the mattress")
			if selected.has("water_surface_y"):
				_check(pawn.visual.global_position.y < float(selected.water_surface_y), "visible avatar is below water")
				_check(pawn.global_position.distance_to(selected.approach_pos) < 0.16, "player collision remains on dry deck")
			_key(scenario[2])
			for i in 340:
				if not daily.has_activity():
					break
				await physics_frame
			_check(not daily.has_activity() and slots.claim_slot(SLOTS.PLAYER_ID).is_empty()
				and pawn.global_position.distance_to(selected.exit_pos) < 0.16
				and pawn.is_physics_processing(), "actual input exits to dry wood " + picked)
		daily.interrupt()

func _check_master_pool_motion(slots: SLOTS, pawn: PLAYER_SCRIPT, daily: DAILY) -> void:
	var pools := 0
	for row: Dictionary in slots.slots.values():
		if not row.has("pose_steps"):
			continue
		pools += 1
		pawn.visual.global_rotation.y = row.facing_yaw
		var claimed := daily.request_slot(row.slot_id, true)
		_check(claimed, "Master claims pool slot " + row.slot_id)
		if not claimed:
			continue
		_check_master_pool_leg(pawn, daily, &"sit_enter")
		_check(daily.state == DAILY.State.OCCUPY and pawn.visual.global_position.is_equal_approx(row.pose_steps[-1]),
			"Master sits at the end of the walking path " + row.slot_id)
		daily.try_exit()
		_check_master_pool_leg(pawn, daily, &"sit_exit")
		_check(not daily.has_activity() and slots.claim_slot(SLOTS.PLAYER_ID).is_empty()
			and pawn.global_position.distance_to(row.exit_pos) < 0.025, "Master returns to dry ground " + row.slot_id)
		daily.interrupt()
	_check(pools == 13, "Master forward-motion checks cover all 13 pool paths")


func _check_master_pool_leg(pawn: PLAYER_SCRIPT, daily: DAILY, stationary_motion: StringName) -> void:
	var flow := daily._transition
	var forward_steps := 0
	var clip_steps := 0
	var stationary_frames := 0
	var aligned := true
	var separated := true
	var forward_playback := true
	for i in 480:
		if flow == null or flow.stage == null:
			break
		var before := flow.stage.motion
		var position_before := pawn.visual.global_position
		var distance_before := flow.walk_distance
		var sampler := daily._sampler
		var path_before := "" if sampler == null else sampler.motion_resource
		var time_before := 0.0 if sampler == null else sampler.time
		daily.step_logic(1.0 / 60.0)
		var travel := (pawn.visual.global_position - position_before).slide(Vector3.UP)
		var stride := flow.walk_distance - distance_before
		aligned = aligned and stride >= 0.0
		if travel.length_squared() > 0.00000001:
			var forward := pawn.visual.global_basis.z.normalized()
			aligned = aligned and forward.dot(travel.normalized()) > 0.5 and stride > 0.0
			separated = separated and (stationary_frames == 0 if stationary_motion == &"sit_enter" else stationary_frames > 0)
			forward_steps += 1
		if flow.stage == null:
			continue
		if before == stationary_motion and flow.stage.motion == stationary_motion:
			separated = separated and pawn.visual.global_position.is_equal_approx(position_before)
			stationary_frames += 1
		if stride > 0.0 and before == &"walk" and flow.stage.motion == &"walk" and path_before == MOTION.DAILY_WALK:
			var clip_delta := fposmod(sampler.time - time_before, sampler.duration)
			forward_playback = forward_playback and sampler.motion_resource == MOTION.DAILY_WALK and clip_delta > 0.0
			forward_playback = forward_playback and absf(clip_delta - stride / SLOTS.TRANSITION.WALK_SPEED) < 0.0001
			clip_steps += 1
	_check(aligned and forward_steps > 0, "Master " + String(stationary_motion) + " keeps facing aligned on water steps")
	_check(separated and stationary_frames > 0, "Master " + String(stationary_motion) + " stays at a fixed point")
	_check(forward_playback and clip_steps > 0, "Master " + String(stationary_motion) + " samples A05 forward at travel cadence")


func _exercise_home(world: Node3D, slots: SLOTS) -> void:
	var court := world.get_node("Landscape/Structures/CentralCourtyard") as COURT_SCRIPT
	var shop := SHOP.new()
	shop.start_new_run(140)
	shop.gold = 40
	for i in 3:
		_check(shop.buy_offer(i).ok, "buy daily resident")
	var ids: Array[int] = []
	for unit in shop.bench:
		ids.append(int(unit.instance_id))
	var phase := DAY.new()
	var board := BOARD.new()
	board.headless_logic_only = true
	court.add_child(board)
	board.bind(shop, court, phase)
	var home := HOME.new()
	home.headless_logic_only = true
	world.add_child(home)
	home.bind(shop, court, board, phase, slots)
	var children := world.get_child_count()
	var nodes := get_node_count()
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for day in range(1, 9):
		phase.set_phase(DAY.Phase.BATTLE_PREP)
		home.release_daily_slot(ids[0])
		_check(home.assign_daily_slot(ids[0], "spectator_sofa_02"), "NPC reserves spectator from home")
		for i in 440:
			home.step_logic(0.10)
			if home.get_resident_state(ids[0]) == HOME.ResidentState.DAILY_OCCUPY:
				break
		_check(home.get_resident_state(ids[0]) == HOME.ResidentState.DAILY_OCCUPY, "NPC approaches and sits at 13:00")
		phase.set_phase(DAY.Phase.BATTLE)
		_check(home.get_daily_slot(ids[0]) == "spectator_sofa_02", "bench stays seated at 14:00")
		phase.set_phase(DAY.Phase.POST_BATTLE_REST)
		home.release_daily_slot(ids[1])
		home.release_daily_slot(ids[2])
		var room := "l2_suite_%02d_bed_01" % (1 + (day - 1) % 4)
		_check(home.assign_daily_slot(ids[1], room), "NPC reserves a suite")
		_check(home.assign_daily_slot(ids[2], "spa_submerged_seat_01"), "ordinary NPC reserves SPA")
		var seen := [false, false]
		for i in 720:
			home.step_logic(0.10)
			for j in 2:
				seen[j] = seen[j] or (home.get_resident_state(ids[j + 1]) == HOME.ResidentState.DAILY_OCCUPY
					and home.get_daily_slot(ids[j + 1]) == [room, "spa_submerged_seat_01"][j])
			if seen[0] and seen[1]:
				break
		_check(seen[0] and seen[1], "suite and B1 arrival on day %d" % day)
		phase.advance_phase(shop)
		for id in ids:
			_check(slots.claim_slot(id).is_empty(), "clean dawn reservation")
		await process_frame
		_check(children == world.get_child_count() and nodes == get_node_count()
			and orphans == Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
			"nodes and orphans remain stable")
	home.queue_free()
	board.queue_free()
	await process_frame

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)

func _check(ok: bool, description: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + description)
