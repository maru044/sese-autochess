extends "res://scripts/tools/test_autochess_checkpoint17b.gd"
## Offline integration tests against the real villa collision, VRMs, F UI and movement.
## Run with Godot Forward+ --script res://scripts/tools/test_autochess_17b_follow_edges.gd (not --headless).
const MAIN := preload("res://scenes/clover_island.tscn")
const DT := 1./60.
func _run() -> void:
	var island := MAIN.instantiate()
	root.add_child(island)
	var ctrl: F_CTRL = island.get_node("IslandFInteraction")
	var home: RESIDENTS=ctrl._residents
	var player: F_CTRL.PLAYER=ctrl._player
	var shop: SHOP=ctrl._shop
	ctrl.set_process(false);ctrl.set_physics_process(false)
	home.set_process(false); player.set_physics_process(false)
	ctrl._autonomous.set_process(false)
	shop.start_new_run(148);shop.gold=200
	var ids:Array[int]=[]
	for character:String in ["keqing","ganyu","noelle"]:
		shop.offers[0] = _offer(shop,character)
		ids.append(int(shop.buy_offer(0).get("instance_id",0)))
	var deadline:=Time.get_ticks_msec()+25000
	while not ids.all(func(k): return home._active.has(k)) and Time.get_ticks_msec()<deadline:
		home._poll_actor_load()
		await process_frame
	if not ids.all(func(k): return home._active.has(k)):
		print("SETUP FAIL ",ids,home._active.keys());quit(6);return
	var id:=ids[0]
	print("MAIN ",island.scene_file_path," IDs ",ids," actual speed ",player.walking_speed,"/",player.running_speed)
	var floor:=StaticBody3D.new()
	var sh:=CollisionShape3D.new();var box:=BoxShape3D.new()
	box.size=Vector3(100,0.2,320);sh.shape=box;floor.add_child(sh);island.add_child(floor)
	var origin:=Vector3(500.,4.,500.);floor.global_position=origin+Vector3.DOWN*.1
	await physics_frame;await physics_frame
	var space:=player.get_world_3d().direct_space_state
	player.visual.rotation.y=0.
	var seed_pos:=origin
	for scenario in ["walk","run_stop","far"]:
		ctrl.release_all_followers();player.global_position=seed_pos
		_set_resident(home,id,seed_pos+Vector3.FORWARD*(19. if scenario=="far" else 2.))
		home.begin_autonomous_control(id,RESIDENTS.CONTROL_FOLLOWER);ctrl.logic.add_follower(id)
		var clips:Array[String]=[];var speeds:Array[float]=[];var max_step:=0.
		for frame in 600:
			var leader_speed:=player.walking_speed if scenario=="walk" else (player.running_speed if scenario=="run_stop" and frame<360 else 0.)
			player.global_position+=Vector3.BACK*leader_speed*DT
			var p:=home.get_resident_position(id)
			ctrl._step_single_follower(id,0,player.global_position,space,DT)
			var step:=home.get_resident_position(id).distance_to(p)
			max_step=maxf(max_step,step);speeds.append(step/DT)
			clips.append(home.autonomous_avatar(id).motion_resource.get_file())
		var gap:=home.get_resident_position(id).distance_to(player.global_position)
		var changes:=0
		for i in range(1,clips.size()):
			if clips[i]!=clips[i-1]:changes+=1
		print(scenario," gait transitions=",changes," final gap=",gap," peak frame step=",max_step," stop samples=",speeds.slice(358,374))
		_check(gap >= 1.55 and gap <= 2.42,"settled in formation: "+scenario)
		match scenario:
			"walk":
				_check(clips.slice(90).all(func(c):return c=="shared_world_A05.tres"),"steady walking never returns to idle")
				_check(absf(speeds[540]-player.walking_speed)<.05,"match player's actual walk speed")
			"run_stop":
				_check(clips.slice(120,356).all(func(c):return c=="shared_world_A06.tres"),"steady sprint uses a real stable run cycle")
				_check(speeds[360]>1. and speeds[365]<speeds[360] and speeds[390]<.08,"stop uses braking steps before idling")
			"far": _check(max_step<.12,"far catch-up never snaps")
	ctrl.release_all_followers()
	# The low crate blocks the mover's waist, but not its high straight-line sight
	# test. Progress monitoring must issue a graph replan without snapping.
	player.global_position=origin
	var crate:=StaticBody3D.new()
	var crate_sh:=CollisionShape3D.new()
	var crate_box:=BoxShape3D.new()
	crate_box.size=Vector3(3.0, .70, .15)
	crate_sh.shape=crate_box
	crate.add_child(crate_sh)
	island.add_child(crate)
	crate.global_position=origin+Vector3(0,.35,-4.7)
	await physics_frame
	await physics_frame
	_set_resident(home,id,origin+Vector3.FORWARD*5.)
	home.begin_autonomous_control(id,RESIDENTS.CONTROL_FOLLOWER)
	ctrl.logic.add_follower(id)
	var max_block_step:=0.0
	var last_pos:=home.get_resident_position(id)
	for i in 130:
		ctrl._step_single_follower(id,0,origin,space,DT)
		var next_pos:=home.get_resident_position(id)
		max_block_step=maxf(max_block_step,last_pos.distance_to(next_pos));last_pos=next_pos
	_check(ctrl._follower_states[id].route_plans>0 and max_block_step<.15,"sustained lack of actual progress replans, without blinking past an obstacle")
	crate.queue_free()
	ctrl.release_all_followers()
	var slots:Dictionary=home._daily.slots
	for pair:Array in [["spa_soak_01","dining_table_01"],["l2_suite_01_bed_01","lounge_sofa_01"],["lounge_sofa_01","l2_suite_02_bed_01"]]:
		var start:Vector3=slots[pair[0]].approach_pos;var goal:Vector3=slots[pair[1]].approach_pos
		player.global_position=goal
		_set_resident(home,id,start);home.begin_autonomous_control(id,RESIDENTS.CONTROL_FOLLOWER);ctrl.logic.add_follower(id)
		var max_step:=0.;var p:=start;var settled_ticks:=0;var arrival:=-1.
		for f in 3600:
			ctrl._step_single_follower(id,0,goal,space,DT)
			var n:=home.get_resident_position(id)
			max_step=maxf(max_step,n.distance_to(p));p=n
			if absf(p.y-goal.y)<.55 and p.distance_to(goal)<2.45:
				settled_ticks+=1
				if settled_ticks==30:arrival=(f-29)*DT
			else:settled_ticks=0
		print("route ",pair," arrival s=",arrival," final gap=",p.distance_to(goal)," peak step=",max_step)
		_check(settled_ticks>30 and arrival>=0 and max_step<.14,"arrives on the correct floor without a warp: "+str(pair))
		ctrl.release_all_followers()
	# Actual wardrobe collision from the audit; the old F panel opened through it.
	var pc:=Vector3(55.06579,7.8,66.11948);var npc:Vector3=slots["l2_suite_03_bed_01"].approach_pos
	player.global_position=pc;_set_resident(home,id,npc)
	player.camera.global_position=pc+Vector3.UP*1.1;player.camera.look_at(npc+Vector3.UP*.65);player.camera.make_current()
	var row:=_candidate(ctrl,"villa_resident",id)
	_check(not row.is_empty() and player.camera.is_position_in_frustum(npc+Vector3.UP*.65),"occluded NPC really is within the camera frustum")
	ctrl._process(DT)
	_check(ctrl._hover_target.get("instance_id",0)!=id,"wardrobe blocks hover")
	ctrl.open_menu_for_target(row)
	_check(not ctrl.is_menu_open(),"wardrobe blocks stale hint/open too")
	# A low dining table, unlike the wardrobe, should not hide an NPC's upper body.
	pc=slots["dining_table_07"].approach_pos;npc=slots["dining_table_01"].seat_pos
	player.global_position=pc;_set_resident(home,id,npc);row=_candidate(ctrl,"villa_resident",id)
	ctrl.open_menu_for_target(row)
	_check(ctrl.is_menu_open(),"talk across the low dining table");ctrl.close_menu()
	# A thin horizontal rail covers the lower sample only.
	player.global_position=origin;_set_resident(home,id,origin+Vector3.FORWARD*2.)
	var rail:=StaticBody3D.new();var rail_shape:=CollisionShape3D.new();var rail_box:=BoxShape3D.new()
	rail_box.size=Vector3(2.,.10,.10);rail_shape.shape=rail_box;rail.add_child(rail_shape);island.add_child(rail)
	rail.global_position=origin+Vector3(0,1.01,-1)
	await physics_frame;await physics_frame
	ctrl.open_menu_for_target(_candidate(ctrl,"villa_resident",id));_check(ctrl.is_menu_open(),"a narrow railing still permits interaction");ctrl.close_menu()
	var mismatches:Array=[]
	for key:String in slots:
		var slot:Dictionary=slots[key]
		var expected:String=ctrl.F_ZONE_NAMES.get(slot.zone_id,"")
		var from_pos:=ctrl._infer_villa_location(slot.seat_pos)
		if from_pos!=expected or expected.is_empty():mismatches.append(key)
	_check(mismatches.is_empty(),"every authored seat/point resolves to its own zone: "+str(mismatches))
	_check(ctrl._infer_villa_location(origin,{"location_zone":"dining"})==ctrl.F_ZONE_NAMES.dining,"authoritative occupied slot overrides approximate world position")
	print("zones correct ",slots.size()-mismatches.size(),"/",slots.size())
	player.global_position=origin
	for i in 2:
		_set_resident(home,ids[i],origin+Vector3.RIGHT*(6. if i==0 else .9));home.begin_autonomous_control(ids[i],RESIDENTS.CONTROL_FOLLOWER);ctrl.logic.add_follower(ids[i])
	var partner:=ids[1]
	_set_resident(home,ids[2],origin+Vector3.LEFT*.8)
	ctrl.open_menu_for_target(_candidate(ctrl,"villa_resident",ids[2]))
	var chosen:=false
	for btn:Button in ctrl._action_box.get_children():
		if btn.text.contains("撮合") and btn.text.contains(ctrl._display_name_for_id(partner)):chosen=true
	_check(chosen,"menu offers eligible second follower when oldest is far")
	home._residents[ids[0]].position=origin+Vector3.RIGHT*1.5
	_check(ctrl._nearest_match_partner(ids[2])==partner,"both eligible: choose actual nearest, not insertion order")
	home._residents[partner].position=origin+Vector3.RIGHT*5.
	ctrl._trigger_matchmake_yuri(partner,ids[2],origin)
	_check(ctrl.is_menu_open() and ctrl._feedback_label.text.contains("重新选择") and ctrl._h_interaction._f_walks.is_empty(),"stale partner cannot be substituted at click time")
	ctrl.close_menu();ctrl.release_all_followers()
	island.queue_free();await process_frame;await process_frame
	print("F 17B live edge regressions: %d/%d PASS"%[_passed,_passed+_failed]);quit(int(_failed!=0))
