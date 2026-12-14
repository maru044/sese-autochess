extends "res://scripts/tools/test_autochess_tab.gd"
## Run against the shipped island, with isolated save slots inherited from the title fixture.
const SHOP_SPACE := preload("res://scripts/island/hillside_token_shop.gd")
const MOUNT := preload("res://scripts/island/island_centaur_mount_controller.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const WALK_AREA := Vector2(11.26, -3.5)


func _ticks(number: int) -> void:
	for i in number:
		await physics_frame


func _camera(p: PLAYER, facing: Vector3, pitch: float = -0.25) -> void:
	p.camera_pivot.rotation = Vector3(pitch, atan2(-facing.x, -facing.z), 0.0)
	p._camera_target_pitch = pitch


func _plant(m: MOUNT, at: Vector2, facing: Vector3) -> void:
	var pos := m._floor_at(SHOP_SPACE.world_point(at.x, at.y))
	test(pos.is_finite(), "fixture terrain valid")
	if pos.is_finite():
		m.global_transform = Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.z)), pos)
	m.velocity = Vector3.ZERO


func _exercise() -> void:
	var island := current_scene
	var p: PLAYER = island.player
	var m: MOUNT = island.get_node("IslandCentaurMount")
	var store = island._checkpoint_shop.token_store
	test(store.debug_grant_tokens(4) and store.buy("centaur_amber") and is_instance_valid(m.rig), "purchase recalls real Amber")
	if not is_instance_valid(m.rig):
		return
	m.rider.sample(0, m.rig.anim_t, 0)
	var foot := m._left_point()
	test(foot.is_finite(), "shore mounting point")
	if not foot.is_finite():
		return
	p.global_position = foot
	p.velocity = Vector3.ZERO
	p.automation_enabled = true
	await _ticks(4)
	_key(KEY_E)
	await _ticks(140)
	test(m.active() and m.rider.stage == MOUNT.ACTIONS.Stage.RIDING, "actual E mounts on shore")
	if not m.active():
		return
	var inland := Vector3(SHOP_SPACE.INLAND.x, 0, SHOP_SPACE.INLAND.y)
	var across := Vector3(SHOP_SPACE.ACROSS.x, 0, SHOP_SPACE.ACROSS.y)
	_plant(m, WALK_AREA, inland)
	_camera(p, inland, -0.9)
	var old_heading := m.rotation.y
	await _ticks(20)
	_camera(p, across, -1.0)
	await _ticks(20)
	test(absf(angle_difference(old_heading, m.rotation.y)) < 0.01, "looking around alone never steers")
	_camera(p, inland, -0.8)
	p.test_move = Vector2.RIGHT
	var max_tick := 0.0
	var first_turn_yaw := m.rotation.y
	var first_turn_pos := m.global_position
	for i in 66:
		var previous := m.rotation.y
		await physics_frame
		max_tick = maxf(max_tick, absf(angle_difference(previous, m.rotation.y)))
	var angle := absf(angle_difference(first_turn_yaw, m.rotation.y))
	var turned := m.global_position.distance_to(first_turn_pos)
	test(angle > deg_to_rad(75) and max_tick < deg_to_rad(5), "slow 90deg turn without snapping")
	test(turned > 0.48, "turn uses steps on the ground, not a stationary spin")
	print("MOUNT WALK turn degrees=", rad_to_deg(angle), " max_tick=", rad_to_deg(max_tick), " distance=", turned)
	p.test_move = Vector2.ZERO
	await _ticks(48)
	_plant(m, Vector2(-8.5, 2.0), inland)
	_camera(p, inland)
	p.test_move = Vector2.UP
	var y0 := m.global_position.y
	await _ticks(305)
	var top := m.global_position
	var uphill := top.y - y0
	test(uphill > 3.5, "climbs the spawn-side natural slope")
	var turn_start := m.rotation.y
	_camera(p, -inland)
	p.test_move = Vector2.UP
	await _ticks(300)
	var y1 := m.global_position.y
	print("MOUNT SLOPE height=", uphill, " descent=", top.y - y1, " turn degrees=", rad_to_deg(absf(angle_difference(turn_start, m.rotation.y))))
	test(top.y - y1 > 2.8, "reverses and descends the same hill")
	if top.y - y1 <= 2.8:
		var here := m.global_transform
		print("MOUNT STUCK top=", top, " current=", here.origin, " yaw=", rad_to_deg(m.rotation.y))
		for offset in [0.0, -6.0, 6.0, -12.0, 12.0, -22.0, 22.0, 45.0, -45.0, 90.0, -90.0]:
			var frame := here.basis.rotated(Vector3.UP, deg_to_rad(offset))
			m.global_transform = here
			var pt := m._floor_at(here.origin + frame.z*0.05)
			var angles := m._support_angles(pt, frame) if pt.is_finite() else Vector2.INF
			print("MOUNT CLEAR yaw offset=",offset," floor=",pt," angles=",angles," forward=",m._try_ground_move(frame,0.05))
		m.global_transform = here
	p.test_move = Vector2.ZERO
	await _ticks(45)
	_plant(m, WALK_AREA, inland)
	_camera(p, inland)
	var camera := p.camera_pivot
	var cam_yaw := camera.rotation.y
	p.test_move = Vector2.UP
	p.test_running = true
	await _ticks(39)
	var speed_before := m.velocity.length()
	var fast_heading := m.rotation.y
	p.test_move = Vector2.RIGHT
	await _ticks(18)
	var fast_angle := absf(angle_difference(fast_heading, m.rotation.y))
	print("MOUNT RUN speed=", speed_before, " early_angle=", rad_to_deg(fast_angle), " speed_after=", m.velocity.length())
	test(speed_before > 4.0 and fast_angle > 0.05 and fast_angle < deg_to_rad(70), "sprint follows a non-instant arc")
	test(is_equal_approx(cam_yaw, camera.rotation.y), "no automatic camera yaw on turns")
	p.test_move = Vector2.ZERO
	p.test_running = false
	await _ticks(60)
	_plant(m, WALK_AREA, inland)
	_camera(p, inland)
	_key(KEY_SPACE)
	await _ticks(5)
	test(m.flight > 0, "Space starts existing mounted leap")
	await _ticks(125)
	test(m.flight < 0 and m.active(), "mounted leap lands cleanly")
	var image_path := OS.get_environment("CENTAUR_HANDLING_IMAGE")
	if not image_path.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		test(root.get_texture().get_image().save_png(image_path) == OK, "mounted gameplay screenshot")
	_key(KEY_E)
	await _ticks(150)
	test(not m.active() and not p.is_riding_amber and p.visual.visible, "E dismount restores player")
	completed = true
