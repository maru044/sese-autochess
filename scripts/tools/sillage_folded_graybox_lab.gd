extends "res://scripts/tools/sillage_lower_graybox_lab.gd"
## Isolated S04 lab: test the visible, fully clothed character's true folded pose.
## Uses the previous virtual mechanical gait as a control without altering its resources.
const FACE := [PI*.5, PI*.79, -PI*.5, PI*1.21, 0.0]
const SETUP := {
	"mild": Vector4.ZERO,
	"A": Vector4(10.0,132.0,.022,102.0),
	"B": Vector4(13.0,119.0,.104,81.0),
}
var options := Vector4(13.0,119.0,.104,81.0)
var fold_tag := "B"
var raw_native: Array[Dictionary] = [{},{}]
var hand_nodes: Array[MeshInstance3D] = []
var q_spring_bones: Array[int] = []
var is_drape_audited := false
var folder := ""
var profile_cam := 0
var calf_ratio := .46

func _ready() -> void:
	super._ready()
	_fold_view(0)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sillage-fold-static="):
			_fold_static.call_deferred(arg.trim_prefix("--sillage-fold-static="))
		if arg.begins_with("--sillage-fold-screen="):
			_fold_screen.call_deferred(arg.trim_prefix("--sillage-fold-screen="))
		if arg.begins_with("--sillage-fold-scan="):
			_fold_scan.call_deferred(arg.trim_prefix("--sillage-fold-scan="))
		if arg.begins_with("--sillage-fold-edge="):
			_fold_edge.call_deferred(arg.trim_prefix("--sillage-fold-edge="))
		if arg.begins_with("--sillage-fold-motion="):
			_fold_motion.call_deferred(arg.trim_prefix("--sillage-fold-motion="))

func _make_lab_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var labels := VBoxContainer.new()
	layer.add_child(labels)
	labels.position=Vector2(24,23)
	labels.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_studio_label(labels,"SILLAGE / 深后折验证",26,Color("#ece8de"))
	_studio_label(labels,"1~4 侧与背侧  /  9 旧轻屈  •  0 A 紧折  •  - B 侧缘",16,Color("#cdd4df"))
	_studio_label(labels,"平地灰盒  •  不修改原衣料  •  左键拖动与滚轮",15,Color("#cdd4df"))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_1,KEY_2,KEY_3,KEY_4]:
			_fold_view(event.keycode-KEY_1)
			return
		if event.keycode in [KEY_9,KEY_0,KEY_MINUS]:
			_select({KEY_9:"mild",KEY_0:"A",KEY_MINUS:"B"}[event.keycode])
			_step(false)
			return
		if event.keycode in [KEY_5,KEY_6,KEY_7,KEY_8]:
			return # Static user entry never silently enables an unapproved dynamic layout.
	super._unhandled_input(event)

func _fold_view(i: int) -> void:
	profile_cam=i
	orbit=FACE[i]
	elevation=.046 if i%2==0 else .076
	zoom=1.0
	_update_camera()

func _select(tag: String) -> void:
	fold_tag=tag
	options=SETUP[tag]
	calf_ratio=.46
	for arg in OS.get_cmdline_user_args():
		if tag=="B" and arg.begins_with("--sillage-fold-calf="): calf_ratio=arg.trim_prefix("--sillage-fold-calf=").to_float()
	for arg in OS.get_cmdline_user_args():
		if tag!="B" or not arg.begins_with("--sillage-fold-pose="): continue
		var vals := arg.trim_prefix("--sillage-fold-pose=").split(",")
		if vals.size()==4: options=Vector4(vals[0].to_float(),vals[1].to_float(),vals[2].to_float(),vals[3].to_float())

func _suspend_native(i: int, center: Vector3, axis: Vector3, facing: Vector3) -> void:
	var who: String=SIDES[i]
	var side := -1.0 if i==0 else 1.0
	if fold_tag=="mild":
		super._suspend_native(i,center,axis,facing)
	else:
		var hi := _bone(who+"UpperLeg")
		var l1 := hi.distance_to(_bone(who+"LowerLeg"))
		var l2 := _bone(who+"LowerLeg").distance_to(_bone(who+"Foot"))
		var th := deg_to_rad(options.x + side*(1.6 if fold_tag=="B" else .4))
		var flex := deg_to_rad(options.y + side*(2.2 if fold_tag=="B" else .5))
		var sh := th-flex
		var knee_direction := (-Vector3.UP*cos(th) + facing*sin(th) + axis*side*(options.z/l1)).normalized()
		var shin_direction := (-Vector3.UP*cos(sh) + facing*sin(sh) + axis*side*(options.z*calf_ratio/l2)).normalized()
		_aim(who+"UpperLeg",who+"LowerLeg",hi+knee_direction*l1)
		var knee := _bone(who+"LowerLeg")
		_aim(who+"LowerLeg",who+"Foot",knee+shin_direction*l2)
		var pitch := options.w + side*(5.0 if fold_tag=="B" else 1.0)
		var yaw := atan2(facing.x,facing.z) - side*(.20 if fold_tag=="B" else .038)
		var q := Quaternion(Vector3.UP,yaw) * Quaternion(Vector3.RIGHT,deg_to_rad(pitch))
		for suffix in ["Foot","Toes"]:
			var idx: int=actor.semantic_bones[who+suffix]
			var par := actor.skeleton.get_bone_parent(idx)
			var parq := actor.skeleton.get_bone_global_pose(par).basis.orthonormalized().get_rotation_quaternion()
			var restq := actor.rest_world[idx].basis.orthonormalized().get_rotation_quaternion()
			actor.skeleton.set_bone_pose_rotation(idx,(parq.inverse()*q*restq).normalized())
			actor.skeleton.force_update_all_bone_transforms()
	var h := _bone(who+"UpperLeg")
	var k := _bone(who+"LowerLeg")
	var a := _bone(who+"Foot")
	raw_native[i]={"hip":_v(h),"knee":_v(k),"ankle":_v(a),"toe":_v(_bone(who+"Toes")),
		"flex":rad_to_deg((k-h).angle_to(a-k)),"rise":(a-k).y,"back":-(a-k).dot(facing),"ankle_back_hip":-(a-h).dot(facing)}

func _measure_begin(out: String) -> void:
	inspecting=true
	tracked_binds.clear()
	hand_nodes.clear()
	var m := _mesh_data()
	dump=FileAccess.open(out,FileAccess.WRITE)
	if not dump or m.is_empty():
		push_error("fold audit: can not create audit or skin missing")
		get_tree().quit(7)
		return
	var hands := []
	for p in rig_parts:
		var n: Node3D=p.Carpus
		var meshes: Array[Node]=n.find_children("*","MeshInstance3D",true,false)
		if n is MeshInstance3D: meshes.push_front(n)
		for x in meshes:
			var mi := x as MeshInstance3D
			if not mi or not mi.mesh: continue
			hand_nodes.append(mi)
			var points: PackedVector3Array=mi.mesh.get_faces()
			var vs := []
			for v in points: vs.append(_v(v))
			var b:=mi.get_aabb()
			hands.append({"name":mi.name,"center":_v(b.get_center()),"half":_v(b.size*.5),"v":vs})
	m["hands"]=hands
	dump.store_line(JSON.stringify(m))

func _sample_record(k: int, updated := {}) -> void:
	var m := {}
	for j in tracked_binds:
		var biome := _bind_bone(j)
		var pose: Transform3D = updated.get(biome,actor.skeleton.get_bone_global_pose(biome))
		m[str(j)] = _rows(jean_mi.global_transform*pose*jean_mi.skin.get_bind_pose(j))
	var bs:= []
	for chain in sets:
		var v:= []
		for mi: MeshInstance3D in chain: v.append(_rows(mi.global_transform))
		bs.append(v)
	var hs := []
	for mi in hand_nodes: hs.append(_rows(mi.global_transform))
	dump.store_line(JSON.stringify({"type":"frame","group":sample_group,"tag":fold_tag,
		"options":[options.x,options.y,options.z,options.w,calf_ratio],"k":k,"t":elapsed,"clip_t":actor.time,
		"mode":gray_mode,"queued":queued,"legs":leg_records,"native":raw_native,
		"box":bs,"hand":hs,"bone":m,"springs":updated.size(),"world_speed":ground_travel_rate}))

func _a01_setup(tag: String) -> void:
	_change_for_lab(0,false)
	actor.apply_pose_blend(1.0)
	_reset_route()
	_select(tag)
	_step(false)

func _fold_static(out: String) -> void:
	_measure_begin(out)
	for tag in ["mild","A","B"]:
		_a01_setup(tag)
		sample_group=tag
		for k in 154:
			if k!=0: _step(true)
			_sample_record(k)
	dump.close()
	print("FOLD_STATIC count=462 audit=",out)
	get_tree().quit()

func _fold_scan(out: String) -> void:
	_measure_begin(out)
	sample_group="scan"
	var n := 0
	for spread in [.052,.083,.104,.128,.153,.179]:
		for flex in [111.0,119.0,127.0,135.0]:
			for tilt in [3.0,13.0,22.0]:
				for toe in [74.0,98.0]:
					_a01_setup("B")
					options=Vector4(tilt,flex,spread,toe)
					_step(false)
					_sample_record(n)
					n+=1
	dump.close()
	print("FOLD_SCAN count=",n," audit=",out)
	get_tree().quit()

func _fold_edge(out: String) -> void:
	_measure_begin(out)
	sample_group="scan"
	var n := 0
	for spread in [.140,.165,.187,.210,.230]:
		for flex in [116.0,124.0,132.0,140.0]:
			for tilt in [3.0,12.0,19.0]:
				for return_to_center in [-.5,-.15,.23,.46]:
					_a01_setup("B")
					calf_ratio=return_to_center
					options=Vector4(tilt,flex,spread,84.0+(flex-116.0)*.40)
					_step(false)
					_sample_record(n)
					n+=1
	dump.close()
	print("FOLD_EDGE count=",n," audit=",out)
	get_tree().quit()

func _fold_screen(out: String) -> void:
	inspecting=true
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		get_tree().quit(4)
		return
	var vp:=SubViewport.new()
	vp.world_3d=get_world_3d()
	vp.size=Vector2i(640,756)
	vp.msaa_3d=Viewport.MSAA_4X
	add_child(vp)
	var c:=Camera3D.new()
	vp.add_child(c)
	c.current=true
	for tag in ["mild","A","B"]:
		_a01_setup(tag)
		var target_frame:=0
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--sillage-fold-frame="): target_frame=arg.trim_prefix("--sillage-fold-frame=").to_int()
		for _i in target_frame: _step(true)
		for j in FACE.size():
			_lab_frame(c,FACE[j],.046 if j%2==0 else .076,1.0)
			for _q in 3:
				vp.render_target_update_mode=SubViewport.UPDATE_ONCE
				await get_tree().process_frame
				RenderingServer.force_draw(false)
				await get_tree().process_frame
			var im:=vp.get_texture().get_image()
			if im.is_empty() or im.save_png(out.path_join("%s_%d.png"%[tag,j]))!=OK:
				get_tree().quit(8)
				return
	print("FOLD_SCREEN count=15 dir=",out)
	get_tree().quit()

func _fold_motion(_out: String) -> void:
	push_error("Dynamic test explicitly gated by the static geometry check.")
	get_tree().quit(10)
