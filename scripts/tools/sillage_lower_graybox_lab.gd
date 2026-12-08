extends "res://scripts/tools/alcyon_motion_lab.gd"
## Isolated digital graybox. Moves no original assets and has no gameplay hooks.
const FLOOR := -.015
const STEP := 1.0/60.0
const F := Vector3.BACK
const R := Vector3.LEFT
const SIDES := ["Left","Right"]
const PERIOD := [2.5416667,1.3333333,.7916667]
const SPEED := [0.0,.76,2.38]
const DUTY := [1.0,.57,.32]
const LIFT := [0.0,.134,.292]
const YAW := [0.0,PI*.5,PI*1.20]
const CAMERA_LABEL := ["正面","侧面","背面 3/4"]
const LAB_SCALE := .022
const SEG1 := .458
const SEG2 := .495
const BOX_NAMES := ["hip","upper","knee","shin","ankle","tread","mount"]
const BOX_SZ := [
	Vector3(.104,.117,.094), Vector3(.070,.378,.065), Vector3(.092,.093,.098),
	Vector3(.064,.427,.063), Vector3(.076,.085,.076), Vector3(.086,.041,.181), Vector3(.060,.056,.065)
]
var sets: Array[Array] = []
var state: Array[Dictionary] = []
var leg_records: Array[Dictionary] = []
var source_sample: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var source_rotation: Dictionary = {}
var gray_mode := 0
var elapsed := 0.0
var sim_distance := 0.0
var gait_phase := 0.0
var speed_now := 0.0
var period_now := PERIOD[1]
var duty_now := DUTY[1]
var lift_now := LIFT[1]
var raw_replay := false
var layout := 1
var ready_lab := false
var last_camera := 1
var wait_from := 0.0
var queued := -1
var request_t := -1.0
var last_wait := 0.0
var ui_status: Label
var dump: FileAccess
var jean_mi: MeshInstance3D
var sample_group := ""

func _ready() -> void:
	super._ready()
	actor.position.y=LAB_SCALE
	for side in 2:
		var list: Array[MeshInstance3D] = []
		for j in BOX_SZ.size():
			var mi := _box(BOX_SZ[j], Color("#93abb4") if side==0 else Color("#aab4b8"))
			if j==0 or j==2 or j==4 or j==6: mi.material_override.albedo_color=Color("#596d77")
			mi.name = SIDES[side] + "_" + BOX_NAMES[j]
			list.append(mi)
		sets.append(list)
		state.append({})
		leg_records.append({})
	_change_for_lab(0,false)
	_reset_route()
	ready_lab=true
	var vc := get_children().filter(func(n): return n is CanvasLayer)
	for old in vc: old.hide()
	_make_lab_ui()
	_view_lab(1)
	_step(false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sillage-lower-dump="):
			_audit.call_deferred(arg.trim_prefix("--sillage-lower-dump="))
		if arg.begins_with("--sillage-lower-capture="):
			_capture.call_deferred(arg.trim_prefix("--sillage-lower-capture="))
		if arg.begins_with("--sillage-lower-video="):
			_capture_sequence.call_deferred(arg.trim_prefix("--sillage-lower-video="))

func _box(sz: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size=sz
	mi.mesh=m
	var mat := StandardMaterial3D.new()
	mat.albedo_color=col
	mat.roughness=.86
	mat.metallic=.08
	mi.material_override=mat
	add_child(mi)
	return mi

func _make_lab_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var c := VBoxContainer.new()
	layer.add_child(c)
	c.position=Vector2(29,24)
	c.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_studio_label(c,"SILLAGE / LOWER  •  GREYBOX",25,Color("#e9e5dd"))
	ui_status = _studio_label(c,"",18,Color("#c1d9e6"))
	_studio_label(c,"1 正面   2 侧面   3 背侧   /   5 步行   6 奔跑   7 展示",15,Color("#cdd4df"))
	_studio_label(c,"8 原始轨迹对照   /   空格暂停   /   拖动与滚轮",15,Color("#cdd4df"))

func _change_for_lab(m: int, blend: bool) -> void:
	queued=-1
	last_wait=elapsed-request_t if request_t>=0.0 else 0.0
	request_t=-1.0
	if not source_rotation.is_empty():
		for i in source_rotation:
			actor.skeleton.set_bone_pose_rotation(i,source_rotation[i])
		actor.skeleton.force_update_all_bone_transforms()
	gray_mode=m
	_change_motion(m,blend)
	if not blend:
		clip_clock=0.0
		clock=0.0
	wait_from=elapsed

func _request_motion(m: int) -> void:
	if m==gray_mode:
		queued=-1
		request_t=-1.0
		return
	if gray_mode==2 and m!=2 and not paused and not bool(state[0].plant) and not bool(state[1].plant):
		queued=m
		request_t=elapsed
	else:
		_change_for_lab(m,not paused)

func _reset_route() -> void:
	queued=-1
	request_t=-1.0
	last_wait=0.0
	sim_distance=0.0
	elapsed=0.0
	wait_from=0.0
	lift_now=LIFT[gray_mode]
	duty_now=DUTY[gray_mode] if gray_mode!=0 else DUTY[1]
	speed_now=SPEED[gray_mode]
	period_now=PERIOD[gray_mode] if gray_mode!=0 else PERIOD[1]
	# The A05 right heel lands around 0.03 s; A06 right about 0.05 s.
	gait_phase = -.025 if gray_mode==1 else (-.055 if gray_mode==2 else 0.0)
	for i in 2:
		var p := fposmod(gait_phase+(0.0 if i==1 else .507),1.0)
		var stance := gray_mode==0 or p<duty_now
		var anchor := (.050 if i==0 else -.050) if gray_mode==0 else (duty_now*.5-p)*speed_now*period_now
		state[i]={"active":gray_mode!=0,"first":false,"plant":stance,"anchor":anchor,"z":anchor,"h":0.0,
			"start":0.0,"duration":.3,"height":lift_now,"limit":(duty_now-p)*period_now,"launch":anchor}
		if not stance:
			var span := period_now*(1.0-duty_now)
			var swing_elapsed := (p-duty_now)*period_now
			state[i].start=-swing_elapsed
			state[i].duration=span
			state[i].launch=-speed_now*(duty_now*.5*period_now+swing_elapsed)
			state[i].z=state[i].launch

func _process(delta: float) -> void:
	if not ready_lab or inspecting or paused: return
	# Audit uses the same step but drives it directly at 60 Hz.
	clock_accum+=minf(delta,.12)
	while clock_accum>=STEP:
		_step(true)
		clock_accum-=STEP

var clock_accum := 0.0
var ground_travel_rate := 0.0
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_1,KEY_2,KEY_3]:
			_view_lab(event.keycode-KEY_1+1)
			return
		if event.keycode in [KEY_5,KEY_6,KEY_7]:
			_request_motion({KEY_5:1,KEY_6:2,KEY_7:0}[event.keycode])
			if paused: _step(false)
			return
		if event.keycode==KEY_8:
			raw_replay=not raw_replay
			if paused: _step(false)
			return
		if event.keycode in [KEY_4,KEY_L,KEY_S]: return
	super._unhandled_input(event)

func _view_lab(v: int) -> void:
	last_camera=v
	orbit=YAW[v-1]
	zoom=1.0
	elevation=.046 if v!=3 else .075
	_update_camera()

func _update_camera() -> void:
	if not ready_lab:
		super._update_camera()
		return
	_lab_frame(camera,orbit,elevation,zoom)

func _lab_frame(c: Camera3D, angle: float, pitch: float, magnify: float) -> void:
	c.projection=Camera3D.PROJECTION_ORTHOGONAL
	c.keep_aspect=Camera3D.KEEP_HEIGHT
	c.size=1.80*magnify
	var point := Vector3(0,.796,.035)
	var dir := (F*cos(angle)-Vector3.RIGHT*sin(angle))*cos(pitch)+Vector3.UP*sin(pitch)
	c.position=point+dir*3.16
	c.look_at(point)

func _step(advance: bool) -> void:
	var dt := STEP if advance else 0.0
	elapsed+=dt
	if queued>=0 and (bool(state[0].plant) or bool(state[1].plant)):
		_change_for_lab(queued,true)
	clock+=dt
	clip_clock+=dt
	# Read original track first. _sample is still the exact approved upper preview.
	var t := fposmod(clock if motion_mode==0 else clip_clock,actor.duration)
	actor.sample_time(t)
	for i in 2: source_sample[i]=_bone(SIDES[i]+"Foot")
	_sample(clock,dt)
	source_rotation.clear()
	for side in SIDES:
		for suffix in ["UpperLeg","LowerLeg","Foot","Toes"]:
			var idx: int=actor.semantic_bones[side+suffix]
			source_rotation[idx]=actor.skeleton.get_bone_pose_rotation(idx)
	var hip_center := (_bone("LeftUpperLeg")+_bone("RightUpperLeg"))*.5
	var axis := (_bone("RightUpperLeg")-_bone("LeftUpperLeg")).slide(Vector3.UP).normalized()
	var facing := axis.cross(Vector3.DOWN).normalized()
	if facing.dot(F)<0.0: facing=-facing
	for i in 2: _suspend_native(i,hip_center,axis,facing)
	var follow := 1.0-exp(-dt/.097)
	speed_now=lerpf(speed_now,SPEED[gray_mode],follow)
	if gray_mode!=0:
		period_now=lerpf(period_now,PERIOD[gray_mode],follow)
		duty_now=lerpf(duty_now,DUTY[gray_mode],follow)
	lift_now=lerpf(lift_now,LIFT[gray_mode],follow)
	# In walk, do not drag the last sole out of its reachable range while its partner finishes a swing.
	var travel_speed := speed_now
	if gray_mode==1 and bool(state[0].plant)!=bool(state[1].plant):
		var holding := 0 if bool(state[0].plant) else 1
		var extending_hip := _gray_hip(holding,hip_center)
		var side := -1.0 if holding==0 else 1.0
		var foot_axis := R*side*(.219 if layout==1 else .229)
		var y := extending_hip.y-(FLOOR+.090)+.018
		var span := sqrt(maxf(0.0,pow(SEG1+SEG2-.009,2)-y*y-pow(foot_axis.x-extending_hip.x,2)))
		var available := maxf(0.0,minf(.302,span-extending_hip.z)-sim_distance+float(state[holding].anchor))
		travel_speed *= smoothstep(0.0,.055,available)
		if dt>0.0: travel_speed=minf(travel_speed,available/dt)
	ground_travel_rate=travel_speed
	sim_distance+=travel_speed*dt
	gait_phase+=dt/period_now
	for i in 2: _drive_gray(i,hip_center,dt)
	if ui_status:
		ui_status.text=CAMERA_LABEL[last_camera-1]+"  /  "+MOTION_LABELS[gray_mode]+("  /  原始脚踝直拷" if raw_replay else "  /  外腿世界锁步")

func _suspend_native(i: int, center: Vector3, axis: Vector3, facing: Vector3) -> void:
	var side := -1.0 if i==0 else 1.0
	var who: String=SIDES[i]
	var hi := _bone(who+"UpperLeg")
	var kn := _bone(who+"LowerLeg")
	var an := _bone(who+"Foot")
	var l1 := hi.distance_to(kn)
	var l2 := kn.distance_to(an)
	var target := center + R*side*.055 - F*(.174 + side*.023) - Vector3.UP*(.664-side*.007)
	var knee := _bend(hi,target,l1,l2,(facing*.76 - axis*side*.12).normalized())
	_aim(who+"UpperLeg",who+"LowerLeg",knee)
	_aim(who+"LowerLeg",who+"Foot",target)
	var q := Quaternion(Vector3.UP,atan2(facing.x,facing.z)+side*-.075) * Quaternion(Vector3.RIGHT,deg_to_rad(6.0+side*3.0))
	for suffix in ["Foot","Toes"]:
		var idx: int=actor.semantic_bones[who+suffix]
		var par := actor.skeleton.get_bone_parent(idx)
		var parent_rotation := actor.skeleton.get_bone_global_pose(par).basis.orthonormalized().get_rotation_quaternion()
		var local := parent_rotation.inverse()*q*actor.rest_world[idx].basis.orthonormalized().get_rotation_quaternion()
		actor.skeleton.set_bone_pose_rotation(idx,local.normalized())
		actor.skeleton.force_update_all_bone_transforms()

func _bend(hip: Vector3,target: Vector3,l1: float,l2: float,pole: Vector3) -> Vector3:
	var d := clampf(hip.distance_to(target),absf(l1-l2)+.001,l1+l2-.001)
	var v := (target-hip).normalized()
	var u := pole.slide(v).normalized()
	var proj := (l1*l1-l2*l2+d*d)/(2.0*d)
	return hip+v*proj+u*sqrt(maxf(l1*l1-proj*proj,0.0))

func _swing_begin(s: Dictionary, dur: float, up_amount: float) -> void:
	s.plant=false
	s.start=elapsed
	s.launch=s.anchor
	s.duration=dur
	s.height=up_amount

func _guided(i: int, _dt: float) -> Vector3:
	var s := state[i]
	# Plant points live in the translated world frame. A clip switch cannot
	# rewrite a plant point, shorten a swing already underway, or rewind phase.
	if gray_mode!=0 and not bool(s.active):
		s.active=true
		s.first=true
		s.limit=elapsed+(.06 if i==1 else .33)
	if bool(s.plant):
		if gray_mode!=0:
			var local_z := float(s.anchor)-sim_distance
			if (gray_mode==2 or bool(state[1-i].plant)) and (elapsed>=float(s.limit)-.00001 or local_z<(-.267 if gray_mode==2 else -.337)):
				var effective_duty: float = DUTY[gray_mode]
				var d: float = PERIOD[gray_mode]*(1.0-effective_duty)
				if bool(s.first) and gray_mode==1: d=.414
				s.first=false
				_swing_begin(s,d,LIFT[gray_mode])
		elif bool(s.active) and elapsed-wait_from>.11:
			var stopping_z := float(s.anchor)-sim_distance
			var other: Dictionary=state[1-i]
			var idle_feet_close := absf(float(s.anchor)-float(other.anchor))<.055
			if bool(other.plant) and (stopping_z<-.144 or stopping_z>.175 or (i==0 and idle_feet_close and absf(stopping_z-.06)>.04)):
				_swing_begin(s,.34,.065)
			elif bool(other.plant) and absf(stopping_z)<.15:
				s.active=false
	if not bool(s.plant):
		var w := clampf((elapsed-float(s.start))/float(s.duration),0.0,1.0)
		var remaining := float(s.duration)*(1.0-w)
		var lead := speed_now*period_now*duty_now*.5
		var look_ahead := remaining*speed_now+clampf(lead,0.0,.300)
		if gray_mode==0:
			look_ahead=.061 if i==0 else -.060
		var future := sim_distance+look_ahead
		s.z=lerpf(float(s.launch),future,smoothstep(0.0,1.0,w))
		s.h=float(s.height)*pow(maxf(0.0,sin(PI*w)),1.18)
		if w>=.9999:
			s.plant=true
			s.anchor=s.z
			s.limit=elapsed+ period_now*duty_now
			s.h=0.0
	else:
		s.z=s.anchor
		s.h=0.0
	return Vector3(float(s.z)-sim_distance,float(s.h),1.0 if bool(s.plant) else 0.0)

func _gray_hip(i: int, center: Vector3) -> Vector3:
	var side := -1.0 if i==0 else 1.0
	var hip_x := .239 if layout==1 else .250
	return center+R*side*hip_x+F*(.102 if layout==1 else .122)+Vector3.UP*.022

func _drive_gray(i: int, center: Vector3, dt: float) -> void:
	var side := -1.0 if i==0 else 1.0
	var track_x := .219 if layout==1 else .229
	var hip := _gray_hip(i,center)
	var cmd := _guided(i,dt)
	var ankle_y := .090
	if raw_replay:
		cmd.x=(source_sample[i]-center).dot(F)
		cmd.y=source_sample[i].y-.128
	var goal := R*side*track_x+F*cmd.x+Vector3.UP*(FLOOR+ankle_y+cmd.y)
	var d := (goal-hip).normalized()
	var ankle := hip+d*minf(hip.distance_to(goal),SEG1+SEG2-.002)
	var rear := smoothstep(.105,.410,hip.z-ankle.z)
	var knee := _bend(hip,ankle,SEG1,SEG2,F*.95+R*side*lerpf(.21,.54,rear))
	var part:=sets[i]
	var orient := Basis.IDENTITY
	part[0].global_transform=Transform3D(orient,hip)
	_line(part[1],hip.lerp(knee,.50),knee-hip)
	part[2].global_transform=Transform3D(orient,knee)
	_line(part[3],knee.lerp(ankle,.50),ankle-knee)
	part[4].global_transform=Transform3D(orient,ankle)
	part[5].global_transform=Transform3D(orient,ankle+F*.034-Vector3.UP*(ankle_y-BOX_SZ[5].y*.5))
	part[6].global_transform=Transform3D(orient,hip-R*side*.048+F*.018-Vector3.UP*.009)
	var sole: Vector3 = part[5].global_position-Vector3.UP*(BOX_SZ[5].y*.5)
	leg_records[i]={"plant":cmd.z>.5,"sole":_v(sole),"goal":_v(goal),"ankle":_v(ankle),"knee":_v(knee),"hip":_v(hip),"src":_v(source_sample[i]),"native":_v(_bone(SIDES[i]+"Foot")),"err":ankle.distance_to(goal),"travel":sim_distance}

func _line(mi: MeshInstance3D, mid: Vector3, along: Vector3) -> void:
	var y := along.normalized()
	var x := Vector3.RIGHT.slide(y).normalized()
	var z := x.cross(y).normalized()
	mi.global_transform=Transform3D(Basis(x,y,z),mid)

func _v(p: Vector3) -> Array: return [p.x,p.y,p.z]
func _rows(t: Transform3D) -> Array:
	return [[t.basis.x.x,t.basis.y.x,t.basis.z.x,t.origin.x],[t.basis.x.y,t.basis.y.y,t.basis.z.y,t.origin.y],[t.basis.x.z,t.basis.y.z,t.basis.z.z,t.origin.z]]

var tracked_binds: Array[int] = []
func _mesh_data() -> Dictionary:
	for obj in actor.character.find_children("*","MeshInstance3D",true,false):
		var m := obj as MeshInstance3D
		if m.skin and m.mesh:
			jean_mi=m
			break
	if not jean_mi: return {}
	var surfaces := {}
	var used := {}
	for s in [2,5,6,7,8]:
		var arr := jean_mi.mesh.surface_get_arrays(s)
		var name := jean_mi.mesh.surface_get_material(s).resource_name
		var verts := []
		for v: Vector3 in arr[Mesh.ARRAY_VERTEX]: verts.append([v.x,v.y,v.z,1.0])
		var bind := Array(arr[Mesh.ARRAY_BONES])
		var w := Array(arr[Mesh.ARRAY_WEIGHTS])
		var ind := Array(arr[Mesh.ARRAY_INDEX])
		for k in bind.size():
			if w[k]>.0000001: used[bind[k]]=true
		surfaces[str(s)]={"name":name,"v":verts,"b":bind,"w":w,"i":ind}
	for ii in used.keys(): tracked_binds.append(ii)
	tracked_binds.sort()
	var binds := {}
	for j in tracked_binds:
		var bi := _bind_bone(j)
		binds[str(j)]={"bone":bi,"name":str(actor.skeleton.get_bone_name(bi))}
	var half := []
	for q in BOX_SZ: half.append(_v(q*.5))
	return {"type":"mesh","surfaces":surfaces,"binds":binds,"box_name":BOX_NAMES,"half":half,"ground":FLOOR,"hz":60,"root_start_x":LAB_SCALE}

func _bind_bone(j: int) -> int:
	var bind := jean_mi.skin.get_bind_bone(j)
	var label := jean_mi.skin.get_bind_name(j)
	return actor.skeleton.find_bone(label) if not label.is_empty() else bind

func _dump_frame(k: int) -> void:
	var m := {}
	for j in tracked_binds:
		var bone := _bind_bone(j)
		m[str(j)] = _rows(jean_mi.global_transform*actor.skeleton.get_bone_global_pose(bone)*jean_mi.skin.get_bind_pose(j))
	var tforms := []
	for chain in sets:
		var v := []
		for mi: MeshInstance3D in chain: v.append(_rows(mi.global_transform))
		tforms.append(v)
	dump.store_line(JSON.stringify({"type":"frame","group":sample_group,"k":k,"t":elapsed,"clip_t":actor.time,"mode":gray_mode,"queued":queued,"wait":last_wait,"rate":ground_travel_rate,"raw":raw_replay,"layout":layout,"legs":leg_records,"box":tforms,"bone":m}))

func _audit(out: String) -> void:
	inspecting=true
	dump=FileAccess.open(out,FileAccess.WRITE)
	if not dump:
		push_error("Cannot write audit")
		get_tree().quit(2)
		return
	var mesh := _mesh_data()
	if mesh.is_empty():
		push_error("No actual Jean surface or skin found")
		get_tree().quit(3)
		return
	dump.store_line(JSON.stringify(mesh))
	var args := OS.get_cmdline_user_args()
	layout=2 if args.has("--sillage-lower-wide") else 1
	var compact := args.has("--sillage-lower-one-cycle")
	for raw in [false,true]:
		raw_replay=raw
		for mode in ( [0,1,2] if not raw else [1,2] ):
			_change_for_lab(mode,false)
			actor.apply_pose_blend(1.0)
			_reset_route()
			sample_group= ("RAW_" if raw else "GUIDED_")+str(mode)
			for k in int(ceil(PERIOD[mode]*60.0*(1.0 if compact or mode==0 else 2.0)))+1:
				_step(k!=0)
				_dump_frame(k)
		if raw: continue
		_change_for_lab(0,false)
		_reset_route()
		sample_group="TRANSITIONS"
		for k in 312:
			if k==30: _request_motion(1)
			elif k==111: _request_motion(2)
			elif k==181: _request_motion(1)
			elif k==260: _request_motion(0)
			_step(k!=0)
			_dump_frame(k)
		if not compact:
			for q in 4:
				_change_for_lab(1,false)
				_reset_route()
				sample_group="PHASE_"+str(q+1)
				for k in 249:
					if k==64+q*17: _request_motion(2)
					elif k==142+q*13:
						_request_motion(0 if q%2==1 else 1)
					_step(k!=0)
					_dump_frame(k)
	dump.close()
	print("LOWER AUDIT COMPLETE ",out)
	get_tree().quit()

func _capture(out: String) -> void:
	inspecting=true
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(3)
		return
	var args := OS.get_cmdline_user_args()
	layout=2 if args.has("--sillage-lower-wide") else 1
	var present := SubViewport.new()
	present.world_3d=get_world_3d()
	present.size=Vector2i(670,776)
	present.msaa_3d=Viewport.MSAA_4X
	add_child(present)
	var c := Camera3D.new()
	present.add_child(c)
	c.current=true
	var deck := [[0,0,false,"A01"],[1,24,false,"A05"],[2,17,false,"A06"],[2,32,false,"GUIDED_A06_MATCH"],[2,32,true,"RAW_A06"]]
	for item in deck:
		_change_for_lab(item[0],false)
		actor.apply_pose_blend(1.0)
		_reset_route()
		raw_replay=item[2]
		_step(false)
		for _i in int(item[1]): _step(true)
		for j in YAW.size():
			_lab_frame(c,YAW[j],.045 if j!=2 else .075,1.0)
			for _i in 3:
				present.render_target_update_mode=SubViewport.UPDATE_ONCE
				await get_tree().process_frame
				RenderingServer.force_draw(false)
				await get_tree().process_frame
			var i:=present.get_texture().get_image()
			if i.is_empty() or i.save_png(out.path_join("%s_%d.png"%[item[3],j+1]))!=OK:
				get_tree().quit(6)
				return
	print("LOWER CAPTURE COMPLETE ",out)
	get_tree().quit()

func _capture_sequence(out: String) -> void:
	inspecting=true
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(3)
		return
	var targets: Array[SubViewport] = []
	for j in [1,2]:
		var vp := SubViewport.new()
		vp.world_3d=get_world_3d()
		vp.size=Vector2i(426,536)
		vp.msaa_3d=Viewport.MSAA_2X
		add_child(vp)
		var c := Camera3D.new()
		vp.add_child(c)
		c.current=true
		_lab_frame(c,YAW[j],.045 if j==1 else .075,1.0)
		targets.append(vp)
	var timings := FileAccess.open(out.path_join("labels.csv"),FileAccess.WRITE)
	timings.store_line("index,sample,mode,queued,source_time")
	_change_for_lab(0,false)
	_reset_route()
	raw_replay=false
	for k in 330:
		if k==30: _request_motion(1)
		elif k==111: _request_motion(2)
		elif k==181: _request_motion(1)
		elif k==260: _request_motion(0)
		_step(k!=0)
		if k%3!=0: continue
		var n := k/3
		for _j in (4 if k==0 else 2):
			for vp in targets: vp.render_target_update_mode=SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		timings.store_line("%d,%d,%d,%d,%.6f"%[n,k,gray_mode,queued,actor.time])
		for j in targets.size():
			var i:=targets[j].get_texture().get_image()
			if i.is_empty() or i.save_png(out.path_join("%d_%03d.png"%[j,n]))!=OK:
				timings.close()
				get_tree().quit(6)
				return
	timings.close()
	print("LOWER VIDEO CAPTURE COMPLETE ",out)
	get_tree().quit()
