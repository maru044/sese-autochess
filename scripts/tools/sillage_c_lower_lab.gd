extends "res://scripts/tools/sillage_folded_motion_lab.gd"
## Jean C production geometry preview; not instantiated by gameplay.
## Lower equipment inherits raw thigh/knee/ankle/toe poses BEFORE the C render override.
const LOWER := "res://assets/characters/equipment/jean/sillage_c_lower.glb"
const NATIVE_KEYS := ["UpperLeg","LowerLeg","Foot","Toes"]
const GEAR_KEYS := ["Hip","Knee","Ankle","Toe"]
const VIEWS_C := [.40,PI*.5,PI*1.20]
const MIRROR_WAIST := Vector3(0,.021635,-.029386)
var equip: Node3D
var cap_waist: Node3D
var rig: Array[Array]=[]
var raw: Dictionary={}
var lower_draw: Array[MeshInstance3D]=[]
var lower_ui: Label
var raw_preview:=false
var loading:=false
var original_actor: ACTOR
var original_mesh: MeshInstance3D
var source_basis_error:=0.0
var check_count:=0
var source_position_error:=0.0
var gear_position_error:=0.0
var gear_direction_error:=0.0
var native_ankle_ranges: Array[Vector2]=[Vector2(INF,0),Vector2(INF,0),Vector2(INF,0)]
var native_toe_angles: Array[Vector2]=[Vector2(INF,-INF),Vector2(INF,-INF),Vector2(INF,-INF)]
var motion_ground_min: Array[float]=[INF,INF,INF]
var native_width: Array[Vector2]=[Vector2(INF,0),Vector2(INF,0),Vector2(INF,0)]
var proof_result: FileAccess
const ARM_NECK_PICK:=2
const ARM_ASYM_PICK:=4
var arm_pose_preview:=ARM_NECK_PICK # Approved default for this preview; Z still selects waist.
var arm_stride_settle:=0.0
var arm_run_enter:=0.0
var arm_pose_label: Label

func _ready() -> void:
	super._ready()
	for line in sets:
		for box in line: box.visible=false
	if not _load_equipment():
		push_error("Sillage C Model: GLB or FK anchors unavailable")
		get_tree().quit(31)
		return
	_fold_view(0)
	_set_mode(0,false)
	_apply_C()
	_tick(0.0)

func _make_lab_ui() -> void:
	var layer:=CanvasLayer.new()
	add_child(layer)
	var labels:=VBoxContainer.new()
	layer.add_child(labels)
	labels.position=Vector2(24,23)
	labels.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_studio_label(labels,"S I L L A G E   /   C  原步态",26,Color("#ece8de"))
	lower_ui=_studio_label(labels,"",16,Color("#cdd4df"))
	_studio_label(labels,"1/2/3 视角  ·  5/6/7 走/跑/展示  ·  N 原腿对照  ·  空格暂停",15,Color("#cdd4df"))
	arm_pose_label=_studio_label(labels,"",15,Color("#dec4a0"))

func _load_equipment() -> bool:
	if FileAccess.file_exists(LOWER):
		var doc:=GLTFDocument.new()
		var st:=GLTFState.new()
		if doc.append_from_file(LOWER,st)==OK: equip=doc.generate_scene(st)
	if not equip and ResourceLoader.exists(LOWER,"PackedScene"):equip=(load(LOWER) as PackedScene).instantiate()
	if not equip: return false
	add_child(equip)
	cap_waist=equip.find_child("LumbarSaddle",true,false)
	for side in ["L","R"]:
		var chain: Array[Node3D]=[]
		for n in GEAR_KEYS:
			var b := equip.find_child(n+"_"+side,true,false) as Node3D
			if not b: return false
			chain.append(b)
		rig.append(chain)
	for n in equip.find_children("*","MeshInstance3D",true,false):
		var mi := n as MeshInstance3D
		lower_draw.append(mi)
		for surface in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(surface) as StandardMaterial3D
			if mat and mat.emission_enabled:
				var local := mat.duplicate() as StandardMaterial3D
				local.emission_energy_multiplier=1.34
				mi.set_surface_override_material(surface,local)
	return cap_waist!=null and lower_draw.size()==17

func _start_case_driver() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not equip: return
	var available := _use_native_spring()
	if not available:
		push_warning("Sillage C Model: VRM spring dynamics unavailable; FK can still be inspected")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sillage-c-upper-trials="):
			await _arm_pose_capture(arg.trim_prefix("--sillage-c-upper-trials="),true)
			return
		if arg.begins_with("--sillage-c-upper-audit="):
			await _arm_pose_audit(arg.trim_prefix("--sillage-c-upper-audit="))
			return
		if arg.begins_with("--sillage-c-upper-moving-capture="):
			await _upper_moving_capture(arg.trim_prefix("--sillage-c-upper-moving-capture="))
			return
		if arg.begins_with("--sillage-c-upper-moving-audit="):
			await _upper_motion_audit(arg.trim_prefix("--sillage-c-upper-moving-audit="))
			return
		if arg.begins_with("--sillage-c-upper-capture="):
			await _arm_pose_capture(arg.trim_prefix("--sillage-c-upper-capture="),false)
			return
		if arg.begins_with("--sillage-c-lower-audit="):
			await _proof(arg.trim_prefix("--sillage-c-lower-audit="))
			return
		if arg.begins_with("--sillage-c-lower-capture="):
			await _stills(arg.trim_prefix("--sillage-c-lower-capture="))
			return
		if arg.begins_with("--sillage-c-lower-video="):
			await _film(arg.trim_prefix("--sillage-c-lower-video="))
			return
	live=true

func _physics_process(delta: float) -> void:
	if not live or paused or not equip: return
	_tick(delta)
	# Manual modifier scheduling happens once on the actual render pose, never before raw FK extraction.
	if experimental_spring: actor.skeleton.advance(delta)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_1,KEY_2,KEY_3]:
			orbit=VIEWS_C[event.keycode-KEY_1]
			elevation=.06
			zoom=1.0
			_update_camera()
			return
		if event.keycode in [KEY_5,KEY_6,KEY_7]:
			_set_mode({KEY_5:1,KEY_6:2,KEY_7:0}[event.keycode],not paused)
			if paused: _tick(0.0)
			return
		if event.keycode in [KEY_Z,KEY_X,KEY_C]:
			arm_pose_preview={KEY_Z:0,KEY_X:ARM_NECK_PICK,KEY_C:ARM_ASYM_PICK}[event.keycode]
			_tick(0.0)
			if paused and experimental_spring:actor.skeleton.advance(STEP)
			get_viewport().set_input_as_handled()
			return
		if event.keycode==KEY_N:
			raw_preview=not raw_preview
			_tick(0.0)
			if paused and experimental_spring:actor.skeleton.advance(STEP)
			return
		if event.keycode in [KEY_9,KEY_0,KEY_MINUS,KEY_8]:return
	super._unhandled_input(event)

func _set_mode(mode: int, blend_on: bool) -> void:
	# Retain the previous RAW pose as the transition source; C is not fed into the clip blend.
	if motion_mode!=mode and blend_on and arm_pose_preview!=0:
		# Reassemble the old waist pose before the clip transition snapshots a pose.
		var held:=arm_pose_preview
		arm_pose_preview=0
		_tick(0.0)
		arm_pose_preview=held
	if mode!=motion_mode:
		arm_stride_settle=CHANGE_TIME if mode==0 and blend_on else 0.0
		arm_run_enter=.232 if mode==2 and blend_on else 0.0
	elif not blend_on:
		arm_stride_settle=0.0
		arm_run_enter=0.0
	_change_for_lab(mode,blend_on)
	if not blend_on:
		actor.apply_pose_blend(1.0)
		clock=0.0
		clip_clock=0.0

func _tick(delta: float) -> void:
	if not equip:return
	clock+=delta
	clip_clock+=delta
	arm_stride_settle=maxf(0.0,arm_stride_settle-delta)
	arm_run_enter=maxf(0.0,arm_run_enter-delta)
	_sample(clock,delta)
	_grab_raw()
	_apply_gear()
	var hip_center:=(_bone("LeftUpperLeg")+_bone("RightUpperLeg"))*.5
	var axis:=(_bone("RightUpperLeg")-_bone("LeftUpperLeg")).slide(Vector3.UP).normalized()
	var facing:=axis.cross(Vector3.DOWN).normalized()
	if facing.dot(F)<0.0:facing=-facing
	if not raw_preview:
		for i in 2:_suspend_native(i,hip_center,axis,facing)
	equip.visible=not raw_preview
	if arm_pose_label:
		var case_label: String="腰后 · A"
		if arm_pose_preview in [1,2]:case_label="后颈合手 · B"
		elif arm_pose_preview in [3,4]:case_label="背中合手 · C（右肘高）"
		arm_pose_label.text=case_label+"   /   Z 腰后  X 后颈  C 背中"
	if lower_ui:
		lower_ui.text=MOTION_LABELS[motion_mode]+("  /  同帧原生下肢" if raw_preview else "  /  原生 FK  →  外腿，后折仅用于原腿显示")

func _grab_raw() -> void:
	source_rotation.clear()
	raw.clear()
	var sk := actor.skeleton
	for name in SIDES:
		for key in NATIVE_KEYS:
			var n: String=name+key
			var j: int=actor.semantic_bones[n]
			source_rotation[j]=sk.get_bone_pose_rotation(j)
			raw[n]=_matrix_native(j)
	var pelvis: int=actor.semantic_bones.Hips
	raw["Hips"]=_matrix_native(pelvis)

func _matrix_native(i: int, use_actor: ACTOR=null) -> Transform3D:
	if not use_actor: use_actor=actor
	var sk:=use_actor.skeleton
	var tr:=sk.get_bone_global_pose(i)
	var standard:=use_actor.rest_world[i].basis.orthonormalized()
	return Transform3D((sk.global_basis * tr.basis.orthonormalized() * standard.inverse()).orthonormalized(),sk.to_global(tr.origin))

func _apply_gear() -> void:
	var h: Transform3D=raw["Hips"]
	var a: Transform3D=raw["LeftUpperLeg"]
	var b: Transform3D=raw["RightUpperLeg"]
	cap_waist.global_transform=Transform3D(h.basis,(a.origin+b.origin)*.5+h.basis*MIRROR_WAIST)
	for i in 2:
		for j in NATIVE_KEYS.size():
			var dst: Node3D=rig[i][j]
			dst.global_transform=raw[SIDES[i]+NATIVE_KEYS[j]]

func _proof_header() -> void:
	tracked_binds.clear()
	var data := _mesh_data()
	var parts := []
	for mi in lower_draw:
		var positions := []
		var faces := mi.mesh.get_faces()
		for v in faces:positions.append(_v(v))
		var bb:=mi.get_aabb()
		parts.append({"name":mi.name,"v":positions,"aabb":[_v(bb.position),_v(bb.end)]})
	data["equipment"]=parts
	data["raw_groups"]=NATIVE_KEYS
	proof_result.store_line(JSON.stringify(data))

func _proof_row(mode: int,k: int, geometry: bool) -> void:
	var src := {}
	var fitted := {}
	for i in 2:
		for j in NATIVE_KEYS.size():
			var key: String=SIDES[i]+NATIVE_KEYS[j]
			var dest: Node3D=rig[i][j]
			var tr: Transform3D=raw[key]
			var jref: int=original_actor.semantic_bones[key]
			var ref := _matrix_native(jref,original_actor)
			gear_position_error=maxf(gear_position_error,dest.global_position.distance_to(tr.origin))
			gear_direction_error=maxf(gear_direction_error,maxf(dest.global_basis.y.distance_to(tr.basis.y),dest.global_basis.z.distance_to(tr.basis.z)))
			if mode<3:
				source_position_error=maxf(source_position_error,ref.origin.distance_to(tr.origin))
				source_basis_error=maxf(source_basis_error,maxf(ref.basis.y.distance_to(tr.basis.y),ref.basis.z.distance_to(tr.basis.z)))
			src[key]=_rows(ref)
			fitted[key]=_rows(dest.global_transform)
	var l: Transform3D=raw["LeftFoot"]
	var r: Transform3D=raw["RightFoot"]
	var xl: Transform3D=raw["LeftUpperLeg"]
	var xr: Transform3D=raw["RightUpperLeg"]
	var xaxis := (xl.origin-xr.origin).slide(Vector3.UP).normalized()
	if mode<3:
		var spread := absf((l.origin-r.origin).dot(xaxis))
		var flat := Vector2(l.origin.x-r.origin.x,l.origin.z-r.origin.z)
		native_width[mode].x=minf(native_width[mode].x,spread)
		native_width[mode].y=maxf(native_width[mode].y,spread)
		native_ankle_ranges[mode].x=minf(native_ankle_ranges[mode].x,flat.length())
		native_ankle_ranges[mode].y=maxf(native_ankle_ranges[mode].y,flat.length())
		for i in 2:
			var tr: Transform3D=raw[SIDES[i]+"Toes"]
			var tb: Transform3D=raw[SIDES[i]+"Foot"]
			var forward_vec := tb.basis.inverse()*tr.basis.z
			var ang:=rad_to_deg(atan2(forward_vec.y,forward_vec.z))
			native_toe_angles[mode].x=minf(native_toe_angles[mode].x,ang)
			native_toe_angles[mode].y=maxf(native_toe_angles[mode].y,ang)
	check_count+=1
	if not geometry:return
	var bm := {}
	for q in tracked_binds:
		var ji := _bind_bone(q)
		var tr: Transform3D=actor.last_physics_globals.get(ji,actor.skeleton.get_bone_global_pose(ji))
		bm[str(q)]=_rows(jean_mi.global_transform*tr*jean_mi.skin.get_bind_pose(q))
	var ref_bm := {}
	if mode<3 and original_mesh:
		for q in tracked_binds:
			var label := original_mesh.skin.get_bind_name(q)
			var j := original_actor.skeleton.find_bone(label) if not label.is_empty() else original_mesh.skin.get_bind_bone(q)
			ref_bm[str(q)]=_rows(original_mesh.global_transform*original_actor.skeleton.get_bone_global_pose(j)*original_mesh.skin.get_bind_pose(q))
	var matrices := []
	for mesh in lower_draw:matrices.append(_rows(mesh.global_transform))
	proof_result.store_line(JSON.stringify({"type":"frame","mode":mode,"k":k,"source":actor.time,
		"native":src,"gear":fitted,"rig":matrices,"bone":bm,"fold":raw_native,
		"native_bone":ref_bm,"spring_steps":actor.simulation_steps}))

func _proof(out: String) -> void:
	proof_result=FileAccess.open(out,FileAccess.WRITE)
	if not proof_result:
		get_tree().quit(32)
		return
	_proof_header()
	original_actor=ACTOR.new()
	original_actor.model_resource=actor.model_resource
	original_actor.motion_resource=BASE+"shared_world_A01.tres"
	original_actor.preview_pose_only=true
	original_actor.horizontal_motion_enabled=actor.horizontal_motion_enabled
	original_actor.expressions_enabled=false
	original_actor.position.y=actor.position.y
	original_actor.visible=false
	add_child(original_actor)
	for n in original_actor.character.find_children("*","MeshInstance3D",true,false):
		var mi:=n as MeshInstance3D
		if mi.skin and mi.mesh:
			original_mesh=mi
			break
	for m in [0,1,2]:
		_set_mode(m,false)
		original_actor.set_motion(actor.motion_resource,false,false)
		if experimental_spring: actor.set_physics_enabled(true,true)
		var dur:=actor.duration
		var span:=int(ceil(dur * 60.0 * (1.0 if m==0 else 2.0)))
		for k in span+1:
			_tick(0.0 if k==0 else STEP)
			original_actor.sample_time(actor.time)
			await _render_spring()
			# Complete 60 Hz FK data; bounded contact audit plus the three old worst source times.
			var force_row: bool =  (m==1 and absf(actor.time-.916667)<.0001) or (m==2 and (absf(actor.time-.366667)<.0001 or absf(actor.time-.185)<.009))
			_proof_row(m,k,k%3==0 or force_row)
		print("LOWER_NATIVE ",LOCOMOTION[m]," ankle transverse m ",native_width[m]," horizontal m ",native_ankle_ranges[m]," toe rel pitch ° ",native_toe_angles[m])
	_set_mode(0,false)
	for k in 342:
		if k==26:_set_mode(1,true)
		elif k==118:_set_mode(2,true)
		elif k==199:_set_mode(1,true)
		elif k==278:_set_mode(0,true)
		_tick(STEP)
		await _render_spring()
		_proof_row(3,k,k%4==0)
	proof_result.close()
	print("LOWER_FK_CHECK frames=",check_count," source_vs_original_m=",source_position_error,
		" lower_anchor_vs_original_sample_m=",gear_position_error," basis_max_unit_vector_error=",gear_direction_error," source_basis_error=",source_basis_error,
		" spring_real_callbacks=",actor.simulation_steps," C unchanged angles=",C_POSE," parts=",lower_draw.size()," audit=",out)
	get_tree().quit(0 if source_position_error<.00001 and gear_position_error<.00001 and gear_direction_error<.00004 and source_basis_error<.00004 else 33)

func _render_spring() -> void:
	if not experimental_spring:return
	var previous:=actor.simulation_steps
	actor.skeleton.advance(STEP)
	await get_tree().process_frame
	for _i in 2:
		if actor.simulation_steps>previous:break
		await get_tree().process_frame
	if actor.simulation_steps==previous:
		push_error("No callback for promised VRM spring frame")

func _make_view(sz: Vector2i,angle: float, y: float=0.796,scale_y: float=1.80) -> SubViewport:
	var vp:=SubViewport.new()
	vp.world_3d=get_world_3d()
	vp.size=sz
	vp.msaa_3d=Viewport.MSAA_4X
	add_child(vp)
	var vc:=Camera3D.new()
	vp.add_child(vc)
	vc.current=true
	_lab_frame(vc,angle,.050,scale_y/1.80)
	vc.position.y+=y-.796
	return vp

func _draw_view(vp: SubViewport,path: String) -> bool:
	for _i in 2:
		vp.render_target_update_mode=SubViewport.UPDATE_ONCE
		await get_tree().process_frame
		RenderingServer.force_draw(false)
		await get_tree().process_frame
	var t:=vp.get_texture().get_image()
	return not t.is_empty() and t.save_png(path)==OK

func _seek_static(m: int,tm: float,with_springs: bool) -> void:
	_set_mode(m,false)
	var s:=int(floor(tm*60.0+1e-4))
	_tick(0.0)
	for k in s:
		_tick(STEP)
		if with_springs: await _render_spring()

func _stills(out: String) -> void:
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(34)
		return
	if experimental_spring: experimental_spring.active=false
	var decks := [[0,.60,"A01"],[1,.916667,"A05"],[2,.366667,"A06"]]
	for row in decks:
		await _seek_static(row[0],row[1],false)
		for j in VIEWS_C.size():
			var vp:=_make_view(Vector2i(660,784),VIEWS_C[j])
			if not await _draw_view(vp,out.path_join("%s_%d.png"%[row[2],j])):get_tree().quit(35); return
			vp.queue_free()
		raw_preview=true
		_tick(0.0)
		for j in [0,1]:
			var vp:=_make_view(Vector2i(660,784),VIEWS_C[j])
			if not await _draw_view(vp,out.path_join("%s_RAW_%d.png"%[row[2],j])):get_tree().quit(35); return
			vp.queue_free()
		raw_preview=false
		_tick(0.0)
	# Lower assembly isolated only for modeling comparison, never the normal C preview.
	await _seek_static(0,.60,false)
	actor.visible=false
	saddle.visible=false
	for a in rig_parts:
		a.root.visible=false
		a.cuff_carrier.visible=false
	for j in VIEWS_C.size():
		var vp:=_make_view(Vector2i(680,740),VIEWS_C[j],.444,1.12)
		if not await _draw_view(vp,out.path_join("DETAIL_%d.png"%j)):get_tree().quit(35); return
		vp.queue_free()
	for j in 3:
		var sizes:=[.43,.48,.34]
		var levels:=[.82,.52,.16]
		var vp:=_make_view(Vector2i(780,525),1.16,levels[j],sizes[j])
		if not await _draw_view(vp,out.path_join("PART_%d.png"%j)):get_tree().quit(35); return
		vp.queue_free()
	print("LOWER_STILLS ",out)
	get_tree().quit()

func _film(out: String) -> void:
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(34)
		return
	var vps: Array[SubViewport]=[]
	for y in VIEWS_C:vps.append(_make_view(Vector2i(410,545),y))
	var labels:=FileAccess.open(out.path_join("levels.csv"),FileAccess.WRITE)
	labels.store_line("frame,tick,mode,source")
	_set_mode(0,false)
	if experimental_spring:actor.set_physics_enabled(true,true)
	for k in 342:
		if k==26:_set_mode(1,true)
		elif k==118:_set_mode(2,true)
		elif k==199:_set_mode(1,true)
		elif k==278:_set_mode(0,true)
		_tick(STEP)
		await _render_spring()
		if k%3!=0:continue
		var n:int=k/3
		labels.store_line("%d,%d,%d,%.6f"%[n,k,motion_mode,actor.time])
		for _w in 2:
			for vp in vps:vp.render_target_update_mode=SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		for j in vps.size():
			var im:=vps[j].get_texture().get_image()
			if im.is_empty() or im.save_png(out.path_join("%d_%03d.png"%[j,n]))!=OK:
				get_tree().quit(35)
				return
	labels.close()
	print("LOWER_FILM ",out)
	get_tree().quit()



# Presentation-only arm posing: X is nape, C is the opposed reach.
# The hands of both cases share an anchor. The external S04 rig is not a target.
func _pose_arm(key: String, side: float) -> void:
	if arm_pose_preview==0:
		super._pose_arm(key,side)
		return
	var a:=key+"UpperArm"
	var b:=key+"LowerArm"
	var c:=key+"Hand"
	var shoulder:=_bone(a)
	var l1:=shoulder.distance_to(_bone(b))
	var l2:=_bone(b).distance_to(_bone(c))
	if l1<.001 or l2<.001:
		super._pose_arm(key,side)
		return
	var flank:=right*side
	var nape:=arm_pose_preview<=2
	var overhead:=(arm_pose_preview==4 and key=="Right") or (arm_pose_preview==3 and key=="Left")
	var target:=Vector3.ZERO
	var pole_hint:=Vector3.ZERO
	var finger_goal:=Vector3.ZERO
	var palm_sign:=1.0
	var palm_facing:=forward
	var locked_hand_pair:=false
	if nape:
		var deep:=arm_pose_preview==2
		var packet:=_bone("Head").lerp(_bone("Neck"),.40)
		var hb:=_matrix_native(actor.semantic_bones["Head"]).basis
		var hu:=up
		var hf:=(hb*F).slide(hu).normalized()
		var hr:=hf.cross(hu).normalized()
		if hr.dot(right)<0.0:hr=-hr
		var hh:=hr*side
		var moving_weight:=1.0 if motion_mode!=0 else smoothstep(0.0,CHANGE_TIME,arm_stride_settle)
		var drift_guard:=.022*moving_weight+.044*smoothstep(0.0,.062,arm_run_enter)
		target=packet+hh*.063+hu*(.057+side*.017+.024*moving_weight)-hf*((.184 if deep else .170)+side*.021+drift_guard)
		if moving_weight>0.0:
			# Lock hand-to-hand orientation to the same anchor as the wrists.
			# Opposite sways of the two elbows must not rotate gloves into each other.
			palm_facing=hf
			locked_hand_pair=true
		pole_hint=flank*.86-forward*.70-up*.02
		finger_goal=-hh*.94+hu*.10-hf*.045
	else:
		var shoulders:=(_bone("LeftUpperArm")+_bone("RightUpperArm"))*.5
		var meet:=shoulders-up*.073-forward*.211
		if overhead:
			target=meet+up*.099+flank*.014-forward*.006
			pole_hint=up*.98+flank*.34-forward*.34
			finger_goal=-up*.96-flank*.21-forward*.11
		else:
			target=meet-up*.097+flank*.014-forward*.033
			pole_hint=-up*.99+flank*.49-forward*.13
			finger_goal=up*.97-flank*.12-forward*.10
			palm_sign=-1.0
	var delta:=target-shoulder
	var distance:=clampf(delta.length(),absf(l1-l2)+.0005,l1+l2-.0005)
	var axis:=delta.normalized()
	var pole:=pole_hint.slide(axis).normalized()
	if pole.length_squared()<.01:pole=flank.slide(axis).normalized()
	var projected:=(l1*l1-l2*l2+distance*distance)/(2.0*distance)
	var elbow:=shoulder+axis*projected+pole*sqrt(maxf(0.0,l1*l1-projected*projected))
	_aim(a,b,elbow)
	_aim(b,c,shoulder+axis*distance)
	_arm_stage_hand(key,side,finger_goal,palm_sign,palm_facing,locked_hand_pair)
	var cy:=(_bone(b)-_bone(c)).normalized()
	var cx:=forward.slide(cy).normalized()
	if cx.length_squared()<.01:cx=flank.slide(cy).normalized()
	cx=cx.cross(cy).normalized()
	var cuff: Node3D=rig_parts[0 if key=="Left" else 1].cuff_carrier
	cuff.global_transform=Transform3D(Basis(cx,cy,cx.cross(cy)),_bone(c)+cy*.019)
	arm_error=maxf(arm_error,_bone(c).distance_to(shoulder+axis*distance))

func _arm_stage_hand(key: String, side: float, finger_goal: Vector3, palm_sign: float, palm_facing: Vector3, locked_hand_pair: bool) -> void:
	var s:=actor.skeleton
	var j: int=actor.semantic_bones[key+"Hand"]
	var index: int=actor.semantic_bones.get(key+"IndexProximal",-1)
	var middle: int=actor.semantic_bones.get(key+"MiddleProximal",-1)
	var little: int=actor.semantic_bones.get(key+"LittleProximal",-1)
	if min(index,middle,little)<0:return
	var bind:=actor.rest_world[j]
	var rest_inv:=bind.basis.orthonormalized().inverse()
	var v:=(rest_inv*(actor.rest_world[middle].origin-bind.origin)).normalized()
	var a:=(rest_inv*(actor.rest_world[index].origin-actor.rest_world[little].origin)).slide(v).normalized()
	var n:=v.cross(a).normalized()
	var fore:=(_bone(key+"Hand")-_bone(key+"LowerArm")).normalized()
	var dest_f:=finger_goal.normalized() if locked_hand_pair else (finger_goal.normalized()*.87+fore*.13).normalized()
	var dest_n:=(-palm_facing*side*palm_sign).slide(dest_f).normalized()
	if dest_n.length_squared()<.01:dest_n=up.slide(dest_f).normalized()
	var desired:=Basis(dest_f,dest_n.cross(dest_f),dest_n)*Basis(v,a,n).inverse()
	var parent:=s.get_bone_global_pose(s.get_bone_parent(j)).basis.orthonormalized()
	var skel:=s.global_basis.orthonormalized()
	s.set_bone_pose_rotation(j,(parent.inverse()*skel.inverse()*desired.orthonormalized()).get_rotation_quaternion().normalized())
	# A01 has gesture tracks; bent display fingers would point away from the meeting
	# even with the right wrist. Reset just the native fingers in the two new poses.
	for finger in ["Thumb","Index","Middle","Ring","Little"]:
		for segment in ["Metacarpal","Proximal","Intermediate","Distal"]:
			var digit: int=actor.semantic_bones.get(key+finger+segment,-1)
			if digit>=0:s.set_bone_pose_rotation(digit,s.get_bone_rest(digit).basis.orthonormalized().get_rotation_quaternion())
	s.force_update_all_bone_transforms()

func _arm_spatial_landmarks(key: String) -> Array:
	var w:=_bone(key+"Hand")
	var p:=w.lerp(_bone(key+"MiddleProximal"),.65)
	var distal:=_bone(key+"MiddleDistal")
	var tip:=distal+(distal-_bone(key+"MiddleIntermediate"))*.80
	return [_v(_bone(key+"UpperArm")),_v(_bone(key+"LowerArm")),_v(w),_v(p),_v(tip)]

func _arm_pose_capture(out: String, trials: bool) -> void:
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(51)
		return
	var ids:=[0,1,2,3,4] if trials else [0,ARM_NECK_PICK,ARM_ASYM_PICK]
	var names:=["A_WAIST","B_NECK","C_OFFSET"]
	var views: Array[SubViewport]=[]
	views.append(_arm_pose_view(Vector2i(654,604),0.0,.09,1.245,.958))
	views.append(_arm_pose_view(Vector2i(654,604),PI*.5,.05,1.245,.958))
	views.append(_arm_pose_view(Vector2i(654,604),PI*1.13,.13,1.245,.958))
	views.append(_arm_pose_view(Vector2i(720,665),PI+.33,.025,1.221,.665))
	views.append(_arm_pose_view(Vector2i(720,665),PI*.50,.033,1.221,.665))
	if not trials:views.append(_arm_game_view())
	for i in ids.size():
		arm_pose_preview=ids[i]
		if experimental_spring:actor.set_physics_enabled(true,true)
		await _seek_static(0,.6,true)
		var stage:=[];
		for key in ["Head","Neck","LeftUpperArm","LeftLowerArm","LeftHand","RightUpperArm","RightLowerArm","RightHand"]:
			stage.append([key,_bone(key)])
		print("UPPER_PREVIEW ",arm_pose_preview," ",stage," source=",actor.time," spring=",actor.simulation_steps)
		for j in views.size():
			var stem: String="trial_%d"%ids[i] if trials else names[i]
			if not await _draw_view(views[j],out.path_join("%s_%d.png"%[stem,j])):
				get_tree().quit(52)
				return
	print("UPPER_CAPTURE ",out)
	get_tree().quit()

func _arm_game_view() -> SubViewport:
	var vp:=_arm_pose_view(Vector2i(770,635),PI,.16,.96,1.80)
	var cam:=vp.get_camera_3d()
	# Same default lens/pivot inputs as the project's world-character camera.
	# Stage has no walls, so no level-specific SpringArm obstruction is simulated.
	cam.projection=Camera3D.PROJECTION_PERSPECTIVE
	cam.fov=55.0
	var pivot:=Vector3(0,.96,.035)
	cam.position=pivot+(-F*cos(.16)+Vector3.UP*sin(.16))*4.0
	cam.look_at(pivot)
	return vp

func _arm_pose_view(sz: Vector2i, angle: float, pitch: float, center_y: float, coverage: float) -> SubViewport:
	var vp:=SubViewport.new()
	vp.world_3d=get_world_3d()
	vp.size=sz
	vp.msaa_3d=Viewport.MSAA_4X
	add_child(vp)
	var cam:=Camera3D.new()
	vp.add_child(cam)
	cam.current=true
	_lab_frame(cam,angle,pitch,coverage/1.80)
	cam.position.y+=center_y-.796
	return vp

var upper_audit_mesh: MeshInstance3D
var upper_audit_binds: Array[int]=[]
var upper_audit_gear: Array[MeshInstance3D]=[]
var upper_audit_handle: FileAccess
var upper_native_base:=[]
var upper_invariant_error:=0.0
var upper_checks:=0

func _arm_audit_header() -> void:
	for item in actor.character.find_children("*","MeshInstance3D",true,false):
		var m:=item as MeshInstance3D
		if m.mesh and m.skin:
			upper_audit_mesh=m
			break
	var surfaces:={}
	var unique:={}
	for idx in [1,2,4,5,6,8]:
		var a:=upper_audit_mesh.mesh.surface_get_arrays(idx)
		var vs:=[]
		for v: Vector3 in a[Mesh.ARRAY_VERTEX]:vs.append([v.x,v.y,v.z,1.])
		var bones:=Array(a[Mesh.ARRAY_BONES])
		var w:=Array(a[Mesh.ARRAY_WEIGHTS])
		for k in bones.size():
			if w[k]>.0000001:unique[bones[k]]=true
		surfaces[str(idx)]={"v":vs,"bones":bones,"w":w,"i":Array(a[Mesh.ARRAY_INDEX])}
	upper_audit_binds.clear()
	for b in unique:upper_audit_binds.append(b)
	upper_audit_binds.sort()
	var sk:=actor.skeleton
	var bindmap:={}
	for b in upper_audit_binds:
		var label:=upper_audit_mesh.skin.get_bind_name(b)
		var j:=sk.find_bone(label) if not label.is_empty() else upper_audit_mesh.skin.get_bind_bone(b)
		bindmap[str(b)]=[j,str(sk.get_bone_name(j))]
	var geos:=[]
	var arm_gear: Array[Node]=[]
	for p in rig_parts:
		arm_gear.append_array([p.root,p.cuff_carrier])
	arm_gear.append(saddle)
	for p in arm_gear:
		var scope:=str(p.name)
		if p==rig_parts[0].cuff_carrier:scope="Cuff_L"
		elif p==rig_parts[1].cuff_carrier:scope="Cuff_R"
		elif p==saddle:scope="Dorsal_"
		if p is MeshInstance3D:_arm_audit_rigid(p,scope,geos)
		for q in p.find_children("*","MeshInstance3D",true,false):_arm_audit_rigid(q,scope,geos)
	var rest:={}
	for key in ["Head","Neck","Chest","LeftUpperArm","RightUpperArm","LeftHand","RightHand","LeftLowerArm","RightLowerArm"]:
		if actor.semantic_bones.has(key):rest[key]=_v(actor.rest_world[actor.semantic_bones[key]].origin)
	upper_audit_handle.store_line(JSON.stringify({"surfaces":surfaces,"binds":bindmap,"semantics":actor.semantic_bones,"gear":geos,"rest":rest}))

func _arm_audit_rigid(m: MeshInstance3D,scope: String,geos: Array) -> void:
	if not m.mesh: return
	upper_audit_gear.append(m)
	var vs:=[]
	for v in m.mesh.get_faces():vs.append(_v(v))
	geos.append({"name":scope+"/"+str(m.name),"v":vs})

func _arm_record(variant: int,k: int) -> void:
	var mat:={}
	for b in upper_audit_binds:
		var label:=upper_audit_mesh.skin.get_bind_name(b)
		var j:=actor.skeleton.find_bone(label) if not label.is_empty() else upper_audit_mesh.skin.get_bind_bone(b)
		var t:Transform3D=actor.last_physics_globals.get(j,actor.skeleton.get_bone_global_pose(j))
		mat[str(b)]=_rows(upper_audit_mesh.global_transform*t*upper_audit_mesh.skin.get_bind_pose(b))
	var rigid:=[]
	for q in upper_audit_gear:rigid.append(_rows(q.global_transform))
	var hand:=[]
	for key in SIDES:
		hand.append(_arm_spatial_landmarks(key))
	upper_audit_handle.store_line(JSON.stringify({"variant":variant,"tick":k,"source":actor.time,"motion":motion_mode,"selected":arm_pose_preview,"bone":mat,"rigid":rigid,"hand":hand,"head":_v(_bone("Head")),"up":_v(up),"fore":_v(forward),"spring":actor.simulation_steps}))

func _arm_invariants() -> Array[Transform3D]:
	var out:Array[Transform3D]=[saddle.global_transform]
	for p in rig_parts:
		for key in ["root","Dock","Brachium","Radius","Carpus","StayBody","StayRod"]:out.append(p[key].global_transform)
		for q in p.digits:out.append(q.global_transform)
	for mi in lower_draw:out.append(mi.global_transform)
	# Post-C native lower leg and root positions/roll, not only the visible machine.
	var sk:=actor.skeleton
	for side in SIDES:
		for key in NATIVE_KEYS:
			out.append(sk.get_bone_global_pose(actor.semantic_bones[side+key]))
	for key in ["Hips","Head","Neck"]:out.append(sk.get_bone_global_pose(actor.semantic_bones[key]))
	return out

func _arm_verify(current: Array[Transform3D],ref: Array[Transform3D]) -> void:
	for i in current.size():
		var x:=current[i]
		var y:=ref[i]
		upper_invariant_error=maxf(upper_invariant_error,x.origin.distance_to(y.origin))
		upper_invariant_error=maxf(upper_invariant_error,x.basis.x.distance_to(y.basis.x))
		upper_invariant_error=maxf(upper_invariant_error,x.basis.y.distance_to(y.basis.y))
		upper_invariant_error=maxf(upper_invariant_error,x.basis.z.distance_to(y.basis.z))
	upper_checks+=1

func _arm_pose_audit(out: String) -> void:
	upper_audit_handle=FileAccess.open(out,FileAccess.WRITE)
	if not upper_audit_handle:
		get_tree().quit(53)
		return
	_arm_audit_header()
	for variant in [0,1,2,3,4]:
		arm_pose_preview=variant
		_set_mode(0,false)
		if experimental_spring:actor.set_physics_enabled(true,true)
		var span:=ceili(actor.duration*60.0)
		for k in span:
			_tick(0.0 if k==0 else STEP)
			await _render_spring()
			if variant==0:upper_native_base.append(_arm_invariants())
			else:_arm_verify(_arm_invariants(),upper_native_base[k])
			if k in [0,12,24,36,48,60,72,84,96,108,120,132,144]:_arm_record(variant,k)
	upper_audit_handle.close()
	# The arm display preset never changes native or equipment leg and arm anchors.
	for m in [1,2]:
		var standard:=[]
		for v in [0,ARM_NECK_PICK,ARM_ASYM_PICK]:
			arm_pose_preview=v
			_set_mode(m,false)
			for k in ceili(actor.duration*60.0):
				_tick(0.0 if k==0 else STEP)
				if v==0:standard.append(_arm_invariants())
				else:_arm_verify(_arm_invariants(),standard[k])
	print("UPPER_INVARIANTS comparisons=",upper_checks," max component=",upper_invariant_error,
		" spring callbacks=",actor.simulation_steps," file=",out)
	get_tree().quit(0 if upper_invariant_error<.000001 else 54)


const UPPER_MOTION_ROUTE:={0:KEY_7,20:KEY_5,46:KEY_6,73:KEY_5,100:KEY_7,126:KEY_6,154:KEY_7}
const UPPER_INPUT_ROUTE:={0:KEY_X,30:KEY_C,38:KEY_Z,53:KEY_X,61:KEY_C,68:KEY_Z,85:KEY_X,92:KEY_C,135:KEY_Z,141:KEY_C,147:KEY_X}

func _upper_pose_key(code: int) -> void:
	var e:=InputEventKey.new()
	e.keycode=code as Key
	e.pressed=true
	_unhandled_input(e)

func _upper_motion_reset(m: int,key: int) -> void:
	arm_pose_preview=0
	_set_mode(0,false)
	if m!=0:_set_mode(m,false)
	swing=[Vector2.ZERO,Vector2.ZERO]
	swing_from=swing.duplicate()
	swing_blend=CHANGE_TIME
	if experimental_spring:actor.set_physics_enabled(true,true)
	_upper_pose_key(key)

func _upper_motion_audit(out: String) -> void:
	if not experimental_spring:
		push_error("Upper motion audit needs actual VRM physics output")
		get_tree().quit(59)
		return
	upper_audit_handle=FileAccess.open(out,FileAccess.WRITE)
	if not upper_audit_handle:
		get_tree().quit(58)
		return
	_arm_audit_header()
	var labels:=[KEY_Z,KEY_X,KEY_C]
	var steady_count:=0
	var route_count:=0
	var input_count:=0
	for mode in [1,2]:
		var standard:=[]
		for key in labels:
			_upper_motion_reset(mode,key)
			var cycles:=ceili(2.0*actor.duration*60.0)+1
			for k in cycles:
				_tick(0.0 if k==0 else STEP)
				await _render_spring()
				if key==KEY_Z:standard.append(_arm_invariants())
				else:_arm_verify(_arm_invariants(),standard[k])
				_arm_record(arm_pose_preview*100+mode,k)
				steady_count+=1
			print("UPPER_STEADY pose=",arm_pose_preview," mode=",mode," frames=",cycles,
				" duration=",actor.duration," springs=",actor.simulation_steps)
	var controls:=[]
	for key in labels:
		_upper_motion_reset(0,key)
		var expected:=arm_pose_preview
		for k in 181:
			if UPPER_MOTION_ROUTE.has(k):_upper_pose_key(UPPER_MOTION_ROUTE[k])
			if arm_pose_preview!=expected:
				push_error("5/6/7 discarded the selected arm pose")
				get_tree().quit(56)
				return
			_tick(STEP)
			await _render_spring()
			if key==KEY_Z:controls.append(_arm_invariants())
			else:
				_arm_verify(_arm_invariants(),controls[k])
				_arm_record(1000+arm_pose_preview,k)
				route_count+=1
	for k in 2:
		_upper_motion_reset(0,KEY_Z)
		for j in 181:
			if UPPER_MOTION_ROUTE.has(j):_upper_pose_key(UPPER_MOTION_ROUTE[j])
			if UPPER_INPUT_ROUTE.has(j):_upper_pose_key(UPPER_INPUT_ROUTE[j] if k==1 else KEY_Z)
			_tick(STEP)
			await _render_spring()
			if k==0:controls[j]=_arm_invariants()
			else:
				_arm_verify(_arm_invariants(),controls[j])
				_arm_record(2000,j)
				input_count+=1
	upper_audit_handle.close()
	print("UPPER_MOVING real_spring_callbacks=",actor.simulation_steps," steady_logged=",steady_count,
		" selected_route_logged=",route_count," mixed_inputs_logged=",input_count,
		" transform_comparisons=",upper_checks," worst_delta_m_or_basis=",upper_invariant_error)
	get_tree().quit(0 if upper_invariant_error<.000002 else 54)

func _upper_moving_capture(out: String) -> void:
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(58)
		return
	var rear:=_arm_pose_view(Vector2i(600,550),PI+.24,.05,1.23,.92)
	var side:=_arm_pose_view(Vector2i(510,550),PI*.55,.06,.796,1.95)
	var csv:=FileAccess.open(out.path_join("levels.csv"),FileAccess.WRITE)
	csv.store_line("frame,motion,pose,tick,source")
	var n:=0
	for mode in [1,2]:
		for key in [KEY_Z,KEY_X,KEY_C]:
			_upper_motion_reset(mode,key)
			var span:=ceili(2.0*actor.duration*60.0)+1
			if key==KEY_Z:span=(39 if mode==1 else 25)+1
			for k in span:
				_tick(0.0 if k==0 else STEP)
				await _render_spring()
				var poster_tick:=39 if mode==1 else 25
				var poster:=k==poster_tick
				var clip: bool=key!=KEY_Z and k%3==0
				if not poster and not clip:continue
				for _i in 2:
					rear.render_target_update_mode=SubViewport.UPDATE_ONCE
					side.render_target_update_mode=SubViewport.UPDATE_ONCE
					await get_tree().process_frame
					RenderingServer.force_draw(false)
					await get_tree().process_frame
				var a:=rear.get_texture().get_image()
				var b:=side.get_texture().get_image()
				if a.is_empty() or b.is_empty():
					get_tree().quit(57)
					return
				if poster:
					var name:="mode%d_pose%d"%[mode,arm_pose_preview]
					if a.save_png(out.path_join(name+"_rear.png"))!=OK or b.save_png(out.path_join(name+"_side.png"))!=OK:
						get_tree().quit(57)
						return
				if clip:
					if a.save_png(out.path_join("rear_%04d.png"%n))!=OK or b.save_png(out.path_join("side_%04d.png"%n))!=OK:
						get_tree().quit(57)
						return
					csv.store_line("%d,%d,%d,%d,%.6f"%[n,mode,arm_pose_preview,k,actor.time])
					n+=1
	csv.close()
	print("UPPER_MOVING_CAPTURE frames=",n," springs=",actor.simulation_steps," out=",out)
	get_tree().quit()
