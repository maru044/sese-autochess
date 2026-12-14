extends SceneTree

const ESC := preload("res://scripts/island/island_escape_menu.gd")
const M := ESC.MOUNT
const SAVE := ESC.SAVE
const STAGE := M.ACTIONS.Stage
const PHASE := M.DAY.Phase
var passed := 0
var total := 0
var mount: M
var menu: ESC
var master: M.MASTER
var shop: SAVE.SHOP
var phase: M.DAY
var shore: Vector3


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	total += 1
	if ok:
		passed += 1
	else:
		push_error("CP24B " + label)
	return ok


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event,true)
	event.pressed = false
	root.push_input(event,true)


func tick(frames: int) -> void:
	for i in frames:
		mount._physics_process(1.0/60.0)


func _counter() -> void:
	var keeper := menu.token_shop_keeper
	var cam := Camera3D.new()
	current_scene.add_child(cam)
	cam.make_current()
	master.global_position = M.SHOP.world_point(0.7,7)
	cam.global_position = master.global_position + Vector3.UP * 1.5
	cam.look_at(keeper.global_position + Vector3.UP*1.4)
	key(KEY_E)
	check(keeper.is_open(),"shop")
	var button: Button = keeper._buttons.centaur_amber
	var store := shop.token_store
	store.tokens = 3
	store.changed.emit()
	check(button.disabled and not store.buy("centaur_amber") and store.tokens==3,"cost")
	store.tokens = 8
	store.changed.emit()
	var gold := shop.gold
	check(button.text=="购买" and not button.disabled,"fifth button")
	button.pressed.emit()
	check(store.tokens==4 and shop.gold==gold and not store.buy("centaur_amber") and store.tokens==4,"one purchase")
	check(button.text=="呼唤安柏" and not button.disabled,"recall caption")
	shore = mount.global_position
	mount.position.x += 3
	button.pressed.emit()
	check(mount.global_position.is_equal_approx(shore) and store.tokens==4,"free recall")
	key(KEY_ESCAPE)
	cam.free()
	master.camera.make_current()


func _modal() -> void:
	for k in [KEY_F,KEY_H,KEY_Q,KEY_R]:
		key(k)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_MIDDLE
	click.pressed = true
	root.push_input(click,true)
	click.pressed = false
	root.push_input(click,true)
	check(not menu.f_interaction.is_ui_open() and not menu.signal_magazine.is_open() and not menu._interaction.assignment_active and not menu.board_carry.is_busy(),"conflicts")
	check(not menu._interaction.set_assignment_mode(true) and not menu.signal_magazine.open_magazine(),"direct modal guards")
	check(not menu.token_shop_keeper.press_interact() and not mount.recall(),"busy recall")
	for k in [KEY_TAB,KEY_M,KEY_ESCAPE]:
		key(k)
		check(menu._terminal.is_open() if k==KEY_TAB else (menu.f_interaction.llm_panel.visible if k==KEY_M else menu.is_open()),"modal opens "+str(k))
		var before := mount.global_position
		tick(6)
		check(before==mount.global_position and mount.active(),"modal freezes")
		key(KEY_ESCAPE)
		check(not menu._terminal.is_open() and not menu.is_open() and not menu.f_interaction.is_ui_open(),"modal closes")
		tick(3)
		check(mount.global_position.distance_to(before)>0.01,"resume")


func _ride() -> void:
	var rider := mount.rider
	check(not rider.visible and master.visual.visible and rider.stage==STAGE.GROUND,"one Lumine")
	master.global_position = mount._floor_at(shore+mount.global_basis.x*0.9)
	master.corpse_dragging = true
	check(not mount.interact(),"drag blocks")
	master.corpse_dragging = false
	master.automation_enabled = true
	master.set_physics_process(true)
	var mask := master.collision_mask
	var layer := master.collision_layer
	key(KEY_E)
	if not check(mount.active(),"start"):
		return
	tick(36)
	check(rider.stage==STAGE.MOUNTING and rider.visible and not master.visual.visible and not mount.recall(),"mount pose")
	check(not master.is_physics_processing() and master.collision_mask==0 and master.collision_layer==0,"disable master")
	tick(115)
	check(rider.stage==STAGE.RIDING,"mounted")
	master.camera_pivot.rotation.y = mount.rotation.y + PI
	master.test_move = Vector2.UP
	tick(15)
	check(mount.velocity.length()>2 and mount.rig.active_mode==1 and mount.global_position.distance_to(shore)>0.2,"walk")
	_modal()
	master.test_running = true
	tick(20)
	check(mount.velocity.length()>5 and mount.rig.active_mode==2,"gallop")
	check(absf(current_scene._mount_floor(Vector2(mount.position.x,mount.position.z))-mount.position.y)<0.16,"terrain")
	key(KEY_SPACE)
	tick(33)
	check(mount.flight>0 and mount.rig.horse.position.y>0.2,"jump")
	key(KEY_E)
	check(mount.active() and rider.stage==STAGE.RIDING and mount.flight>0 and not mount._braking,"no airborne dismount")
	tick(50)
	check(mount.flight<0 and mount.rig.horse.position.is_zero_approx(),"land")
	master.test_move = Vector2.ZERO
	tick(40)
	var rock := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = Vector3(0.3,1.6,0.4)
	rock.add_child(collider)
	current_scene.add_child(rock)
	rock.global_position = mount._left_point()+Vector3.UP*0.8
	await physics_frame
	key(KEY_E)
	tick(20)
	check(mount.active() and rider.stage==STAGE.RIDING and not mount._braking and "左边" in mount._message,"wall")
	rock.free()
	master.test_move = Vector2.UP
	tick(10)
	key(KEY_E)
	check(mount._braking and rider.stage==STAGE.RIDING,"brake before exit")
	tick(32)
	check(rider.stage==STAGE.DISMOUNTING and mount.velocity.is_zero_approx() and not mount.recall(),"exit")
	master.test_move = Vector2.ZERO
	tick(100)
	check(not mount.active() and master.visual.visible and not rider.visible,"handoff")
	check(master.is_physics_processing() and master.collision_layer==layer and master.collision_mask==mask and not master.tactical_input_locked,"restore master")
	check(master.global_position.distance_to(rider.global_position)<0.12 and absf(master.global_position.y-rider.ground_height)<0.05,"grounded transform")
	master.set_physics_process(false)
	check(mount.recall(),"recall after dismount")
	check(absf(mount.rig.rotation.x)>0.001,"fit slope")
	check(mount._floor_at(shore).is_equal_approx(shore),"return to shore")
	master.global_position = mount._floor_at(shore+mount.global_basis.x*0.8)
	key(KEY_E)
	tick(153)
	key(KEY_SPACE)
	tick(27)
	check(mount.active() and mount.flight>0,"second ride")
	phase.set_phase(PHASE.BATTLE)
	check(not mount.active() and master.visual.visible and not rider.visible and not master.tactical_input_locked and master.collision_mask==mask,"battle interrupt")
	check(not mount.interact() and not mount.recall(),"battle lock")


func _live() -> void:
	menu = current_scene._escape_menu
	mount = menu.mount
	mount.set_physics_process(false)
	master = current_scene.player
	shop = menu._terminal._shop
	phase = menu._terminal._day_phase
	var ai: SAVE.AI = current_scene._checkpoint_board.get_ai_opponent()
	var blank := SAVE.capture(shop,phase,ai)
	check(not blank.is_empty() and mount.rig==null and not mount.recall(),"locked")
	_counter()
	if not check(mount.rig!=null and mount.rider.ready_rider,"real rig"):
		return
	check(not mount._floor_at(Vector3.ZERO).is_finite() and not mount._floor_at(Vector3(66,0,66)).is_finite() and not mount._floor_at(M.SHOP.world_point(0,7)).is_finite(),"sea villa and shop")
	var full := SAVE.capture(shop,phase,ai)
	check(SAVE.save_slot("slot_3", shop, phase, ai),"save mount")
	await _ride()
	shop.start_new_run(74)
	check(not mount.active() and not mount.rig and not shop.token_store.is_unlocked("centaur_amber"),"new run")
	await process_frame
	check(SAVE.restore_startup(full,shop,phase)!=null and mount.rig!=null and mount.global_position.is_equal_approx(shore) and mount.recall(),"restore purchased")
	master.global_position = mount._floor_at(shore+mount.global_basis.x*0.8)
	key(KEY_E)
	tick(40)
	check(mount.active() and mount.rider.visible,"boarding before reset")
	shop.start_new_run(75)
	check(master.visual.visible and not mount.active() and not mount.rig and not master.is_riding_amber,"reset while boarding")
	shop.token_store.restore_snapshot(full.token_store)
	check(SAVE.restore_startup(blank,shop,phase)!=null and mount.rig==null,"restore locked")


func _run() -> void:
	var prefix := SAVE.slot_prefix
	SAVE.slot_prefix = "autochess_cp24b_%d_" % Time.get_ticks_usec()
	change_scene_to_file("res://scenes/clover_island.tscn")
	await scene_changed
	await physics_frame
	await _live()
	if not SAVE.read_slot("slot_3").is_empty():
		var startup := root.get_node("DisplayStartup")
		startup.pending_launch_mode = "load_slot"
		startup.pending_slot_id = "slot_3"
		change_scene_to_file("res://scenes/clover_island.tscn")
		await scene_changed
		for i in 4:
			await physics_frame
		var loaded: M = current_scene.get_node("IslandCentaurMount")
		check(loaded.rig!=null and not loaded.active() and loaded.global_position.is_equal_approx(shore),"startup from disk")
		check(current_scene._escape_menu.token_shop_keeper._buttons.centaur_amber.text=="呼唤安柏","loaded shop")
	unload_current_scene()
	SAVE.delete_slot("auto")
	SAVE.delete_slot("slot_3")
	SAVE.slot_prefix = prefix
	for i in 12:
		await process_frame
	var count := Node.get_orphan_node_ids().size()
	check(count==0,"cleanup")
	print("Checkpoint 24B: %d/%d %s orphans=%d" % [passed,total,"PASS" if passed==total else "FAIL",count])
	quit(0 if passed==total else 1)
