extends "res://scripts/tools/test_autochess_tab.gd"
## Launch the real title/new game; sample the live beach, then invoke its stride signal.
const WATER_AUDIO := preload("res://scripts/audio/island_audio_manager.gd")
const SPA_WATER := preload("res://scripts/b1_spa.gd")


func _exercise() -> void:
	var island := current_scene
	var a: WATER_AUDIO = island.get_node("IslandAudioManager")
	var hero = island.player
	hero.set_physics_process(false)
	await _frames(42)
	var events: Array[String] = []
	a.played.connect(func(key: String, _path: String, _db: float) -> void: events.append(key))
	for i in range(161):
		var mix := WATER_AUDIO.sea_step_mix(i * 0.005)
		var overlap := 0
		for j in range(4):
			if mix[j] > 0.001:
				overlap += 1
		test(is_equal_approx(mix.x + mix.y + mix.z + mix.w, 1.0) and overlap <= 2, "continuous adjacent gains")
	test(WATER_AUDIO.sea_step_mix(0.0325).is_equal_approx(Vector4(0.5,0.5,0,0)), "wet sand crossing")
	test(WATER_AUDIO.sea_step_mix(0.1075).is_equal_approx(Vector4(0,0.5,0.5,0)), "shallow crossing")
	test(WATER_AUDIO.sea_step_mix(0.28).is_equal_approx(Vector4(0,0,0.5,0.5)), "deep crossing")
	var center := Vector3(66,4,66)
	a.stop_all()
	test(not a.play_footstep("wood", center) and events.is_empty() and not a._cooldowns.has("stride"), "wood silent without consuming stride")
	var wood_point := Vector3.INF
	for x in range(60, 74):
		for z in range(60, 74):
			var q := Vector3(x, 4.2, z)
			var kind := WATER_AUDIO.surface_at(q, a.residents.follower_location_zone_at(q),
				a.board.world_to_cell(q) != a.board.NO_CELL, SPA_WATER.contains_water_point(a.pool, q))
			if kind == "wood":
				wood_point = q
				break
		if wood_point.is_finite():
			break
	test(wood_point.is_finite(), "found non-board villa wood location")
	if wood_point.is_finite():
		hero.stride.emit(wood_point, false, false)
	test(events.is_empty(), "wood actual stride silent")
	var board_point: Vector3 = a.board.cell_to_world(Vector2i(2,3))
	hero.stride.emit(board_point, false, false)
	test(events == ["board_glass", "glass"], "board remains audible immediately after wood")
	var circle := Vector3(76.93,8,61.42)
	a.stop_all()
	events.clear()
	hero.stride.emit(circle, false, false)
	test(events == ["water"], "round pool remains on original water sound")
	var spa: MeshInstance3D = a.pool
	var bounds: Rect2 = spa.get_meta("spa_water_bounds")
	var spa_point := Vector3.INF
	for ix in range(15):
		for iz in range(15):
			var xz := bounds.position + bounds.size * Vector2((ix+0.5)/15.0,(iz+0.5)/15.0)
			var p := Vector3(xz.x,0.4,xz.y)
			if SPA_WATER.contains_water_point(spa,p):
				spa_point = p
				break
		if spa_point.is_finite():
			break
	a.stop_all()
	events.clear()
	test(spa_point.is_finite(), "spa test point")
	if spa_point.is_finite():
		hero.stride.emit(spa_point, false, false)
		test(events == ["water"], "B1 spa keeps original water sound")
	# Read the same water surface as gameplay, not a stub. Find actual depths
	# on the beach near spawn and exercise the installed scene's stride handler.
	var targets := [0.0325,0.060,0.1075,0.17,0.28,0.42]
	var expected := [["sand","sea_shallow"],["sea_shallow"],["sea_wade","sea_shallow"],
		["sea_wade"],["sea_deep","sea_wade"],["sea_deep"]]
	var anchor: Vector2 = island._player_spawn()
	var pts: Array[Vector3] = []
	var errors: Array[float] = []
	for depth in targets:
		pts.append(Vector3.INF)
		errors.append(INF)
	for ix in range(-22,23):
		for iz in range(-23,24):
			var xz := anchor + Vector2(ix,iz) * 0.65
			var p := Vector3(xz.x,island._ground_height(xz),xz.y)
			if p.y > 0.85 or p.y < -0.9 or WATER_AUDIO.zone_at(p, a.residents.follower_location_zone_at(p)) != "outside":
				continue
			var d: float = float(hero.water_surface.call(p)) - p.y
			for k in range(targets.size()):
				var err := absf(d - targets[k])
				if err < errors[k]:
					errors[k] = err
					pts[k] = p
	for k in range(targets.size()):
		test(pts[k].is_finite() and errors[k] < 0.024, "found real coastal depth "+str(targets[k]))
		if not pts[k].is_finite() or errors[k] >= 0.024:
			continue
		a.stop_all()
		events.clear()
		hero.stride.emit(pts[k],false,false)
		var d: float = float(hero.water_surface.call(pts[k])) - pts[k].y
		var match_keys: bool = events.size() == expected[k].size()
		for key in expected[k]:
			match_keys = match_keys and events.has(key)
		test(match_keys,"coast depth %0.3f expected %s got %s" % [d,expected[k],events])
		for slot in a._active:
			test(slot.player is AudioStreamPlayer3D and slot.player.stream.get_length() > 0.0, "3D decoded source")
		print("COAST y=%.3f depth=%.3f sounds=%s" % [pts[k].y,d,events])
		var before := events.size()
		hero.stride.emit(pts[k],true,false)
		test(events.size() == before, "same-step throttle")
	a.stop_all()
	completed = true

