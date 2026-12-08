extends "res://scripts/tools/sillage_folded_graybox_lab.gd"
## C validation only. The imported VRM and both previous test scenes stay immutable.
## C duplicates the exact previously inspected 12 / 116 / .230 / 84 / .46 values.
const C_POSE := Vector4(12.0,116.0,.230,84.0)
const RUNBOOK := {"A01":154,"A05":161,"A06":97,"ROUTE":330,"PHASE0":249,"PHASE1":249,"PHASE2":249,"PHASE3":249}
const CLIP_YAW := [PI*.5,PI*.79,PI*1.21]
var experimental_spring: SkeletonModifier3D
var dyn_q: Array[int]=[]
var dyn_pj: Array[int]=[]
var dyn_tips: Array[int]=[]
var live := false
var busy := false
var exit_bad := false
var pre_pose: Dictionary={}
var diag: Dictionary={}
var viewport_jobs: Array[SubViewport]=[]
var gui_value: Label
var no_world := false
var rig_ticks_in_case := 0

func _ready() -> void:
	super._ready()
	inspecting=true
	_apply_C()
	_step(false)
	_start_case_driver.call_deferred()

func _apply_C() -> void:
	fold_tag="B" # Same asymmetric side adjustments as the tested C alias.
	options=C_POSE
	calf_ratio=.46

func _make_lab_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var c := VBoxContainer.new()
	layer.add_child(c)
	c.position=Vector2(23,22)
	c.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_studio_label(c,"SILLAGE · C 深后折 / 动态灰盒",26,Color("#ece8de"))
	_studio_label(c,"1～4 侧与背侧   /   5 步行   6 奔跑   7 展示   /   空格 暂停",15,Color("#cdd4df"))
	gui_value=_studio_label(c,"",15,Color("#cdd4df"))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var m := -1
		match event.keycode:
			KEY_5: m=1
			KEY_6: m=2
			KEY_7: m=0
		if m>=0:
			_request_motion(m)
			return
		if event.keycode in [KEY_9,KEY_0,KEY_MINUS,KEY_8]:return
	super._unhandled_input(event)

func _process(_delta: float) -> void:
	# No inherited in-place sampler interleaves with spring advancement.
	pass

func _physics_process(_delta: float) -> void:
	if live and not paused and not busy and not exit_bad:
		_live_tick()

func _start_case_driver() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not _use_native_spring():
		get_tree().quit(22)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sillage-c-audit="):
			await _audit_C(arg.trim_prefix("--sillage-c-audit="))
			return
		if arg.begins_with("--sillage-c-video="):
			await _record_C(arg.trim_prefix("--sillage-c-video="),false)
			return
		if arg.begins_with("--sillage-c-stills="):
			await _record_C(arg.trim_prefix("--sillage-c-stills="),true)
			return
		if arg=="--sillage-c-probe":
			await _probe_C()
			return
	live=true

func _use_native_spring() -> bool:
	# As in the shared actor's non-preview initialization, reuse native asset
	# configuration but duplicate every spring resource before writing anything.
	actor.controller=actor.character.find_child("VRMSpringBoneController",true,false)
	if not actor.controller:
		push_error("C audit: imported spring controller missing")
		return false
	experimental_spring=actor.skeleton.get_node_or_null("VRMSpringBoneSimulation")
	if not experimental_spring:
		push_error("C audit: native VRMSpringBoneSimulation unavailable")
		return false
	actor.simulation=experimental_spring
	actor.character.process_mode=Node.PROCESS_MODE_INHERIT
	actor.controller.process_mode=Node.PROCESS_MODE_DISABLED
	actor.collider_groups=actor.controller.collider_groups
	actor.all_springs.clear()
	actor.physical_indices.clear()
	actor.skeleton.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	var qs := 0
	var ps := 0
	for spring in actor.controller.spring_bones:
		if spring==null or spring.joint_nodes.is_empty(): continue
		var copy: Resource=spring.duplicate(false)
		copy.enable_environment_collision=false
		copy.environment_collision_mask=0
		actor.all_springs.append(copy)
		var q := str(copy.joint_nodes[0]).begins_with("q_")
		var pj := str(copy.joint_nodes[0]).begins_with("PJ_")
		if q: qs+=1
		if pj: ps+=1
		for name in copy.joint_nodes:
			var i := actor.skeleton.find_bone(name)
			if i<0: continue
			if not actor.physical_indices.has(i): actor.physical_indices.append(i)
			if q and not dyn_q.has(i): dyn_q.append(i)
			if pj and not dyn_pj.has(i): dyn_pj.append(i)
		if not q and not pj:continue
		var tip := actor.skeleton.find_bone(copy.joint_nodes[-1])
		if tip>=0 and not dyn_tips.has(tip):dyn_tips.append(tip)
	for m in actor.skeleton.get_children():
		if m is SkeletonModifier3D and m!=experimental_spring: m.active=false
	if not experimental_spring.modification_processed.is_connected(actor._capture_physics_pose):
		experimental_spring.modification_processed.connect(actor._capture_physics_pose)
	experimental_spring.modification_processed.connect(_on_native_spring_sample)
	actor.set_physics_enabled(true,true)
	print("C_SPRINGS native=",experimental_spring.get_class()," q_ chains=",qs," PJ_ chains=",ps," q_ bones=",dyn_q.size()," PJ_ bones=",dyn_pj.size()," total=",actor.all_springs.size()," original_body_colliders=",actor.collider_groups.size()," manual=",actor.skeleton.modifier_callback_mode_process)
	return qs>0 and ps>0 and experimental_spring.active

func _on_native_spring_sample() -> void:
	# Godot will restore base poses after this signal; the shared capture used
	# below contains the actual modifier result delivered to the renderer.
	if pre_pose.is_empty():return
	var mxq := 0.0
	var mxpj := 0.0
	var tq := -1
	var tp := -1
	var maxq_deg := 0.0
	var maxpj_deg := 0.0
	for i in dyn_q+dyn_pj:
		var old: Transform3D=pre_pose[i]
		var new_pose: Transform3D=actor.skeleton.get_bone_global_pose(i)
		var delta := old.origin.distance_to(new_pose.origin)
		var angle_deg := rad_to_deg(old.basis.get_rotation_quaternion().angle_to(new_pose.basis.get_rotation_quaternion()))
		if dyn_q.has(i):
			if delta>mxq: mxq=delta; tq=i
			maxq_deg=maxf(maxq_deg,angle_deg)
		else:
			if delta>mxpj: mxpj=delta; tp=i
			maxpj_deg=maxf(maxpj_deg,angle_deg)
	var tip_points := {}
	for tip in dyn_tips:
		tip_points[str(actor.skeleton.get_bone_name(tip))]=_v(actor.skeleton.get_bone_global_pose(tip).origin)
	diag={"q_m":mxq,"pj_m":mxpj,"q_deg":maxq_deg,"pj_deg":maxpj_deg,
		"q_bone":str(actor.skeleton.get_bone_name(tq)) if tq>=0 else "",
		"pj_bone":str(actor.skeleton.get_bone_name(tp)) if tp>=0 else "",
		"tips":tip_points,"callbacks":actor.simulation_steps}

func _post_step(record_pre: bool) -> bool:
	# Reposition the stage only while evaluating the same in-place source pose.
	# Before the physical clock advances, the original spring skeleton receives
	# the accumulated translational trajectory in actual world coordinates.
	global_position=Vector3.ZERO
	_step(true)
	global_position=F*sim_distance if not no_world else Vector3.ZERO
	force_update_transform()
	actor.force_update_transform()
	actor.character.force_update_transform()
	actor.skeleton.force_update_transform()
	pre_pose.clear()
	diag={}
	var basis_before := {}
	for i in dyn_q+dyn_pj: pre_pose[i]=actor.skeleton.get_bone_global_pose(i)
	if record_pre:
		for j in tracked_binds:
			var i := _bind_bone(j)
			if not pre_pose.has(i):continue
			basis_before[str(j)]=_rows(jean_mi.global_transform*(pre_pose[i] as Transform3D)*jean_mi.skin.get_bind_pose(j))
	var old := actor.simulation_steps
	actor.skeleton.advance(STEP)
	await get_tree().process_frame
	# In manual mode one call is permitted per actual SceneTree frame.
	for _i in 3:
		if actor.simulation_steps>old and not diag.is_empty(): break
		await get_tree().process_frame
	if actor.simulation_steps-old!=1 or diag.is_empty():
		push_error("C audit expected 1 spring callback, got %d"%[actor.simulation_steps-old])
		exit_bad=true
		return false
	rig_ticks_in_case+=1
	var measured_treads := []
	for list in sets:
		var mi: MeshInstance3D=list[5]
		measured_treads.append(_v(mi.global_position-Vector3.UP*BOX_SZ[5].y*.5))
	leg_records[0]["probe"]={"native":diag,"world_treads":measured_treads,"world_root":_v(global_position),
		"q_n_bones":dyn_q.size(),"pj_n_bones":dyn_pj.size(),"pre":basis_before,"gait_frame":rig_ticks_in_case}
	pre_pose.clear()
	if gui_value: gui_value.text=MOTION_LABELS[gray_mode]+" / VRM 原衣料步数："+str(actor.simulation_steps)
	return true

func _live_tick() -> void:
	busy=true
	if not await _post_step(false):paused=true
	busy=false

func _begin_case(id: String) -> bool:
	sample_group=id
	global_position=Vector3.ZERO
	_apply_C()
	var start := 0
	if id=="A05" or id.begins_with("PHASE"):start=1
	if id=="A06":start=2
	_change_for_lab(start,false)
	actor.apply_pose_blend(1.0)
	_reset_route()
	raw_replay=false
	rig_ticks_in_case=0
	_step(false)
	pre_pose.clear()
	actor.set_physics_enabled(true,true)
	# seek() above resets native physics. Warm the same pose / gait for every
	# repetition, retaining clip time and world-foot anchors during the audit.
	var warm := 44 if start==0 else (160 if start==1 else 95)
	if id.begins_with("PHASE"):warm=160
	for _i in warm:
		if not await _post_step(false):return false
	return true

func _case_command(id: String,k: int) -> void:
	if id=="ROUTE":
		if k==30: _request_motion(1)
		elif k==111: _request_motion(2)
		elif k==181: _request_motion(1)
		elif k==260: _request_motion(0)
	elif id.begins_with("PHASE"):
		var phase := id.right(1).to_int()
		if k==64+phase*17: _request_motion(2)
		elif k==142+phase*13: _request_motion(0 if phase%2==1 else 1)

func _close_ok(code: int) -> void:
	if dump: dump.close()
	get_tree().quit(code)

func _probe_C() -> void:
	if not await _begin_case("A06"):
		_close_ok(23)
		return
	for _i in 16:
		if not await _post_step(false):
			_close_ok(23)
			return
		var x: Dictionary=leg_records[0].probe.native
		print("C_PROBE tick=",x.callbacks," q mm=",x.q_m*1000.0," PJ mm=",x.pj_m*1000.0," q deg=",x.q_deg," PJ deg=",x.pj_deg," root=",global_position)
	_close_ok(0)

func _audit_C(out: String) -> void:
	_measure_begin(out)
	if not dump: return
	var short := OS.get_cmdline_user_args().has("--sillage-c-quick")
	for id in RUNBOOK:
		if short and id!="A06" and id!="ROUTE":continue
		if not await _begin_case(id):
			_close_ok(23)
			return
		var total: int=RUNBOOK[id]
		for k in total:
			_case_command(id,k)
			if not await _post_step(true):
				_close_ok(23)
				return
			_sample_record(k,actor.last_physics_globals)
		print("C_AUDIT ",id," samples=",total," callbacks=",actor.simulation_steps)
	print("C_AUDIT_COMPLETE ",out)
	_close_ok(0)

func _start_views(sz: Vector2i) -> void:
	for j in CLIP_YAW.size():
		var vp:=SubViewport.new()
		vp.world_3d=get_world_3d()
		vp.size=sz
		vp.msaa_3d=Viewport.MSAA_2X
		add_child(vp)
		var c:=Camera3D.new()
		vp.add_child(c)
		_lab_frame(c,CLIP_YAW[j],.045 if j==0 else .076,1.0)
		c.current=true
		viewport_jobs.append(vp)

func _record_C(folder: String,still: bool) -> void:
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		_close_ok(9)
		return
	var case_id := "ROUTE"
	var tick := 77
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sillage-c-case="):case_id=arg.trim_prefix("--sillage-c-case=")
		if arg.begins_with("--sillage-c-frame="):tick=arg.trim_prefix("--sillage-c-frame=").to_int()
	if not RUNBOOK.has(case_id):_close_ok(24); return
	_start_views(Vector2i(640,756) if still else Vector2i(430,536))
	if not await _begin_case(case_id):
		_close_ok(23)
		return
	var labels:=FileAccess.open(folder.path_join("labels.csv"),FileAccess.WRITE)
	labels.store_line("frame,case_sample,clip,queued,source_t,simulation_tick")
	var size: int=tick+1 if still else RUNBOOK[case_id]
	for k in size:
		_case_command(case_id,k)
		if not await _post_step(false):
			_close_ok(23)
			return
		if (still and k!=tick) or (not still and k%3!=0):continue
		var n:int=k if still else k/3
		labels.store_line("%d,%d,%d,%d,%.6f,%d"%[n,k,gray_mode,queued,actor.time,actor.simulation_steps])
		for j in viewport_jobs.size():
			var c := viewport_jobs[j].get_child(0) as Camera3D
			_lab_frame(c,CLIP_YAW[j],.045 if j==0 else .076,1.0)
			# SubViewport shares the stage world but its camera does not inherit
			# the spatial root; follow root translation, never animated joints.
			c.global_position+=global_position
		for _w in (3 if k==0 else 2):
			for vp in viewport_jobs:vp.render_target_update_mode=SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		for j in viewport_jobs.size():
			var v:=viewport_jobs[j]
			var im:=v.get_texture().get_image()
			if im.is_empty() or im.save_png(folder.path_join("%d_%03d.png"%[j,n]))!=OK:
				labels.close()
				_close_ok(25)
				return
	labels.close()
	print("C_RENDER_COMPLETE ",case_id," ",folder)
	_close_ok(0)
