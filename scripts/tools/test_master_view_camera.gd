extends "res://scripts/tools/test_autochess_tab.gd"
const Motion=preload("res://scripts/characters/shared_humanoid_motion.gd")
const Mtoon=preload("res://scripts/characters/mtoon_materials.gd")
const Glass=preload("res://scripts/ui/sea_glass_theme.gd")
const BASE="res://.godot/master_eye_game"
func _both_full()->void:
	pass
func _run()->void:
	if not OS.get_user_data_dir().replace("\\","/").begins_with(ProjectSettings.globalize_path("res://.godot/glass_dialogue_lab_")):
		quit(2)
		return
	await super._run()

func _actor(path:String, point:Vector3, heading:float,sit:=false)->Motion:
	var model:=Motion.new()
	model.preview_model=load(path)
	model.motion_resource="res://assets/animations/daily_life/daily_sit_talk.tres" if sit else Motion.DAILY_IDLE
	model.translation_policy="shared_world"
	model.position=point
	model.rotation.y=heading
	_group.add_child(model)
	Mtoon.apply(model.character,path.get_file().get_basename(),true)
	return model

func _bone(actor:Motion, name:String)->Transform3D:
	var sk:=actor.skeleton
	return sk.global_transform*sk.get_bone_global_pose(sk.find_bone(name))

func _eyes(actor:Motion)->Vector3:
	return (_bone(actor,"LeftEye").origin+_bone(actor,"RightEye").origin)*.5

func _save(name:String)->Image:
	await _frames(6)
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	test(img.save_png(BASE+name+".png")==OK,name)
	return img



const H := preload("res://scripts/island/island_h_interaction_controller.gd")
const AT := Vector3(65.6, 4.01, 58.2)
const ID := "neutral_camera_fixture"
var _group: Node3D
var _h: H

func _fixture(seated:=false, master:=true, supported:=true)->Dictionary:
	_group=Node3D.new()
	_group.hide()
	_h.add_child(_group)
	var guest:=_actor("res://assets/characters/vrm_roster/barbara/barbara.vrm", AT+Vector3.FORWARD*.50,0)
	var actors:Array[Motion]=[guest]
	var point:=AT
	var cast:=[{"char_id":"barbara"}]
	var slots:=[8420]
	if master:
		var avatar:=_actor(_h._player.get_h_performance_model_path() if supported else "res://assets/characters/vrm_roster/ganyu/ganyu.vrm",AT+Vector3.BACK*.50,PI,seated)
		if seated:
			var row:Dictionary=_h.daily_slots.slots["lounge_sofa_02"]
			var tier:Dictionary=_h.daily_slots.motions.seat_height_tiers[row.seat_height_tier]
			avatar.position=Vector3(row.seat_pos.x,row.approach_pos.y,row.seat_pos.z)
			avatar.rotation.y=row.facing_yaw
			point=avatar.position
			guest.position=point+Vector3.BACK*1.8+Vector3.RIGHT*1.9
			guest.rotation.y=PI
			await _frames(8)
			avatar.sample_time(3.36)
			avatar.position+=row.seat_pos+Vector3.UP*tier.pelvis_above_seat_m-_bone(avatar,"Hips").origin
		actors.append(avatar)
		slots.append(H.MASTER_ID)
		cast.append({"char_id":"lumine"})
	_h._anchor_rows[ID]={"zone_id":"lounge","anchor_type":"neutral","floor_world_y":point.y,"surface_rel_y":0.,
		"interact_pos":[point.x,point.y,point.z],"world_origin":[point.x,point.y,point.z],"allowed_phases":[_h._phase.get_clock_text()]}
	var staged:={"group":_group,"actors":actors,"speech_cast":cast,"duration":actors[-1].duration,"elapsed":0.0,"category":"",
		"loading_time":0.0,"ready":false,"seamless":true}
	var prep:={"members":{},"includes_master":master,"staged":staged,"profile":{},"fit":{"standing_normal":Vector3.UP},"replacing_master":false}
	return {"slots":slots,"prep":prep}

func _mouse(button:MouseButton,down:bool)->void:
	var e:=InputEventMouseButton.new()
	e.button_index=button
	e.position=Vector2(764,495)
	e.pressed=down
	root.push_input(e,true)

func _look(delta:Vector2)->void:
	_mouse(MOUSE_BUTTON_RIGHT,true)
	var m:=InputEventMouseMotion.new()
	m.relative=delta
	m.position=Vector2(764,495)
	root.push_input(m,true)
	_mouse(MOUSE_BUTTON_RIGHT,false)

func _exercise()->void:
	_h=current_scene._h_interaction
	var v:=_h._master_view
	var p:=_h._player
	var start:=AT+Vector3(1.9,0.,0.)
	p.global_position=start
	p.velocity=Vector3.ZERO
	await _frames(12)
	var cam:=root.get_camera_3d()
	var pivot:=p.camera_pivot.transform
	var distance:=p.spring_arm.spring_length
	test(cam==p.camera and not v.button.visible,"ordinary third person")
	_key(KEY_C)
	test(not v.first_person and cam==root.get_camera_3d(),"C outside stage")
	var a:=await _fixture()
	test(_h._queue_f_stage_walk(ID,"idle",a.slots,a.prep),"original route")
	await _frames(4)
	test(_h._f_walks.has(ID) and not p.is_h_performance_view_active() and not v.button.visible and cam==root.get_camera_3d(),"no view while walking")
	for k in 220:
		if _h._f_walks.is_empty(): break
		await _frames(1)
	print("walk ",start," -> ",p.global_position," committed=",_h.get_master_anchor()," pending=",v._auto_pending)
	test(_h.get_master_anchor()==ID and p.global_position.distance_to(start)>.8,"original arrival commits")
	await _frames(15)
	test(v.first_person and root.get_camera_3d()==v.eye_camera and v.button.visible,"default on ready")
	if not v.first_person:
		print("state ",_h.get_master_anchor()," actor ",v._actor," eye cam ",v.eye_camera," pending ",v._auto_pending," body ",v.body.source)
		return
	print("eye ",v.eye_camera.global_position," forward ",-v.eye_camera.global_basis.z," fov ",v.eye_camera.fov)
	test(v.eye_camera.global_position.distance_to(_eyes(v._actor))<.025,"follows staged eyes")
	test(v.body.proxy.is_visible_in_tree() and v.body.proxy.mesh.get_surface_count()==6 and v.body.proxy.cast_shadow==0,"one body")
	test(v.body.source.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and v.body.source.layers==v.body.proxy.layers,"original shadow")
	test(root.get_visible_rect().encloses(v.button.get_global_rect()) and not v.button.get_global_rect().intersects(_h._master_notice.get_global_rect()),"button fit")
	_move(Vector2(1000,800))
	await _save("_standing")
	var old_arm:=p.spring_arm.spring_length
	var old_pivot:=p.camera_pivot.transform
	var pitch:=v.eye_camera.rotation.x
	_look(Vector2(0,200))
	_mouse(MOUSE_BUTTON_WHEEL_UP,true)
	_mouse(MOUSE_BUTTON_WHEEL_UP,false)
	await _frames(6)
	test(v.first_person and v.eye_camera.rotation.x<pitch-.2 and is_zero_approx(v.eye_camera.rotation.z),"drag and no roll")
	test(is_equal_approx(p.spring_arm.spring_length,old_arm) and p.camera_pivot.transform.is_equal_approx(old_pivot),"wheel and drag isolated")
	_click(v.button)
	await _frames(22)
	test(not v.first_person and v.button.visible and p.camera.current and v.body.source.cast_shadow==1 and not v.body.proxy.visible,"click orbit persists")
	_look(Vector2(-108,17))
	_mouse(MOUSE_BUTTON_WHEEL_UP,true)
	_mouse(MOUSE_BUTTON_WHEEL_UP,false)
	await _frames(25)
	test(not v.first_person and p.spring_arm.spring_length<old_arm and not p.camera_pivot.transform.is_equal_approx(old_pivot),"real orbit controls")
	_move(Vector2(995,799))
	await _save("_third")
	_key(KEY_C)
	var resumed:=p.camera_pivot.transform
	var length:=p.spring_arm.spring_length
	await _frames(5)
	test(v.first_person,"C to first")
	_key(KEY_C)
	await _frames(12)
	test(not v.first_person and p.camera_pivot.transform.is_equal_approx(resumed) and is_equal_approx(length,p.spring_arm.spring_length),"orbit restored")
	root.size=Vector2i(1366,768)
	await _frames(9)
	_click(v.button)
	await _frames(6)
	test(v.first_person and root.get_visible_rect().encloses(v.button.get_global_rect()),"small window click")
	_key(KEY_TAB)
	await _frames(4)
	test(_h._terminal.is_open() and not v.button.visible,"TAB owns UI")
	_key(KEY_C)
	_key(KEY_ESCAPE)
	await _frames(4)
	test(not _h._terminal.is_open() and v.first_person and v.button.visible,"escape terminal")
	var obstacle:=StaticBody3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(.24,.24,.24)
	var solid:=CollisionShape3D.new()
	solid.shape=box
	obstacle.add_child(solid)
	current_scene.add_child(obstacle)
	obstacle.global_position=v.eye_camera.global_position
	await _frames(10)
	test(not v.first_person and not v.button.visible and p.camera.current and v.body.source.cast_shadow==1,"wall fallback")
	obstacle.queue_free()
	await _frames(9)
	test(not v.first_person and v.button.visible,"no repeated auto after wall")
	_key(KEY_C)
	await _frames(4)
	test(v.first_person,"resume after wall")
	_key(KEY_ESCAPE)
	await _frames(5)
	test(_h.get_master_anchor().is_empty() and not p.is_h_performance_view_active() and p.is_physics_processing() and p.visual.visible,"escape restores")
	test(not v.button.visible and v.eye_camera==null and v.body.proxy==null and cam==root.get_camera_3d(),"no camera residue")
	test(p.camera_pivot.transform.is_equal_approx(pivot) and p.spring_arm.spring_length==distance,"player orbit restored")
	var b:=await _fixture(true)
	_h._commit_performance(ID,"daily_talk",b.slots,b.prep)
	await _frames(16)
	test(v.first_person,"new stage new automatic entry")
	if v.first_person:
		_look(Vector2(0,233))
		_move(Vector2(1000,800))
		await _frames(5)
		_h._groups[ID].elapsed=3.26
		await _save("_seated")
		print("seat pitch ",v.eye_camera.rotation," actor ",v._actor.global_position)
		test(v.body.proxy.is_visible_in_tree() and v.eye_camera.global_position.distance_to(_eyes(v._actor))<.03,"seated body and viewpoint")
		for side in ["LeftHand","RightHand"]:
			test(v.eye_camera.is_position_in_frustum(_bone(v._actor,side).origin),"visible hand: "+side)
		_key(KEY_H)
		await _frames(6)
		test(_h.assignment_active and not v.button.visible and p.camera.current and not v.first_person,"H assignment")
		_look(Vector2(9,4))
		test(p.camera.current and not v.first_person,"assignment keeps original orbit")
		_key(KEY_ESCAPE)
		await _frames(4)
		test(not _h.assignment_active and v.button.visible,"return from H")
		_key(KEY_C)
		await _frames(4)
		test(v.first_person,"manual return after assignment")
		var old_proxy:=v.body.proxy
		var old_eye:=v.eye_camera
		var replacement:=await _fixture()
		_h._commit_performance(ID,"idle",replacement.slots,replacement.prep)
		await _frames(17)
		test(v.first_person and not is_instance_valid(old_eye) and not is_instance_valid(old_proxy),"replacement disposes old camera/body")
		current_scene.review_camera.make_current()
		await _frames(4)
		test(current_scene.review_camera.current and not v.first_person and not v.button.visible and not v.body.proxy.visible,"external camera unaffected")
		p.camera.make_current()
		await _frames(6)
		test(not v.first_person and v.button.visible,"return from external stays orbit")
		_key(KEY_C)
		await _frames(3)
		test(v.first_person,"manual after external")
		v._left=-1
		await _frames(3)
		test(not v.first_person and not v.button.visible and p.camera.current and not v.body.proxy.visible,"unavailable eye restores orbit")
	_h.stop_performance(ID)
	await _frames(3)
	var c:=await _fixture(false,false)
	_h._commit_performance(ID,"idle",c.slots,c.prep)
	await _frames(16)
	test(not v.button.visible and not v.first_person and not p.is_h_performance_view_active() and p.camera.current,"spectator untouched")
	_h.stop_performance(ID)
	var d:=await _fixture(false,true,false)
	_h._commit_performance(ID,"idle",d.slots,d.prep)
	await _frames(15)
	test(not v.button.visible and not v.first_person and p.camera.current,"unknown model stays third")
	_h.stop_performance(ID)
	await _frames(5)
	var e:=await _fixture()
	test(_h._queue_f_stage_walk(ID,"idle",e.slots,e.prep),"cancellable route")
	_h._cancel_f_stage_walk(ID)
	await _frames(4)
	test(v.eye_camera==null and not v.button.visible and p.visual.visible and p.camera.current,"cancelled walk")
	completed=true
