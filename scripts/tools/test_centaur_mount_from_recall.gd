extends "res://scripts/tools/test_autochess_tab.gd"
## Genuine title, purchase and E mount. No teleporting the horse onto a selected slope.
const MAP := preload("res://scripts/island/hillside_token_shop.gd")
const MOUNT := preload("res://scripts/island/island_centaur_mount_controller.gd")
const HERO := preload("res://scripts/world_character_controller.gd")


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func face(p: HERO, heading: float) -> void:
	var facing := Vector3(MAP.INLAND.x,0,MAP.INLAND.y).rotated(Vector3.UP,deg_to_rad(heading))
	p.camera_pivot.rotation = Vector3(-.30,atan2(-facing.x,-facing.z),0)
	p._camera_target_pitch = -.30


func s_key(down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_S
	event.keycode = KEY_S
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func uv(v: Vector3) -> Vector2:
	return MAP.shop_coords(Vector2(v.x,v.z))


func _exercise() -> void:
	var island := current_scene
	var p: HERO = island.player
	var m: MOUNT = island.get_node("IslandCentaurMount")
	var store = island._checkpoint_shop.token_store
	test(store.debug_grant_tokens(4) and store.buy("centaur_amber") and m.rig != null, "summon actual store mount")
	if m.rig == null:
		return
	m.rider.sample(0,m.rig.anim_t,0)
	var foot := m._left_point()
	test(foot.is_finite(), "valid boarding on summoned shore spot")
	if not foot.is_finite():
		return
	p.global_position = foot
	p.velocity = Vector3.ZERO
	p.automation_enabled = true
	await ticks(6)
	_key(KEY_E)
	await ticks(140)
	test(m.active() and m.rider.stage == MOUNT.ACTIONS.Stage.RIDING, "real E boards")
	if not m.active():
		return
	var start := m.global_position
	face(p,40)
	p.test_move = Vector2.UP
	await ticks(190)
	p.test_move = Vector2.ZERO
	await ticks(37)
	var stopped := m.global_position
	var head := m.rotation.y
	var fwd := m.global_basis.z
	test(m.velocity.length() < .01, "can settle still halfway up")
	test(stopped.y > start.y+.23 and uv(stopped).y > 3.55, "passes former invisible boundary, climbs from real recall position")
	p.test_move = Vector2.ZERO
	p.automation_enabled = false
	s_key(true)
	await ticks(64)
	s_key(false)
	p.automation_enabled = true
	var back := m.global_position
	print("NEAR_SHOP start=",uv(start)," / ",start.y," stop=",uv(stopped)," / ",stopped.y,
		" reverse=",uv(back)," / ",back.y)
	test((back-stopped).dot(fwd)<-.60 and absf(angle_difference(head,m.rotation.y)) < .04, "S backs away from overhang without turning")
	test(m.velocity.dot(fwd) < -.5 and m.velocity.length() <= 1.3 and m.rig.player.speed_scale < 0.0, "reverse is capped at walking pace and hooves step backwards")
	p.test_move = Vector2.ZERO
	await ticks(30)
	face(p,72)
	p.test_move = Vector2.UP
	await ticks(95)
	p.test_move = Vector2.ZERO
	await ticks(42)
	var around := m.global_position
	print("NEAR_SHOP bypass=",uv(around)," / ",around.y)
	test(uv(around).x < -5.8, "steers around the actual roof edge after backing out")
	face(p,16)
	p.test_move = Vector2.UP
	await ticks(104)
	p.test_move = Vector2.ZERO
	await ticks(38)
	var pause := m.global_position
	p.test_move = Vector2.UP
	await ticks(87)
	var restarted := m.global_position
	print("NEAR_SHOP pause=",uv(pause)," / ",pause.y," restart=",uv(restarted)," / ",restarted.y)
	test(restarted.y > pause.y+.20 and uv(restarted).y > uv(pause).y+.65, "stops then restarts on grass slope")
	p.test_move = Vector2.ZERO
	await ticks(40)
	completed = true
