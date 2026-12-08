extends Node3D
## SILLAGE / S04: standalone original dorsal-arm movement study for Jean.
## 1 portrait / 2 reverse / 3 arm detail / 4 isolated mechanism, drag to orbit.
const ACTOR := preload("res://scripts/characters/shared_humanoid_motion.gd")
const ASSET := "res://assets/characters/equipment/jean/sillage_s04.glb"
const BAR_REACH := .089
const BAR_ELBOW := Vector3(.038,0.0,.000)
const BAR_FORE := Vector3(.037,-.078,.000)
const BASE := "res://assets/animations/koikatsu_battle/locomotion/"
var camera: Camera3D
var orbit := .40
var elevation := .07
var zoom := 1.0
var view := 1
var clock := 1.70
var paused := false
var inspecting := false
var actor: ACTOR
var rig_parts: Array[Dictionary] = []
var saddle: Node3D
var right := Vector3.LEFT
var forward := Vector3.BACK
var up := Vector3.UP
var arm_error := 0.0
var marker: Label
var bench := false
var studio_floor: MeshInstance3D
var studio_anchor := Vector3.ZERO
var studio_scale := 1.0
var studio_screen_right := Vector3.RIGHT
var studio_controls: VBoxContainer
const STUDIO_DISTANCE := 2.72
const STUDIO_VIEWS := ["01  全身","02  背面","03  手臂近景","04  独立机械臂"]
const STUDIO_YAWS := [.46,2.96,1.00,1.14]
const STUDIO_PITCHES := [.105,.085,.14,.17]
var review_pose := 0
const LOCOMOTION := ["shared_world_A01.tres", "shared_world_A05.tres", "shared_world_A06.tres"]
const MOTION_LABELS := ["展示 / A01", "步行 / A05", "奔跑 / A06"]
const CHANGE_TIME := .18
var motion_mode := 0
var clip_clock := 0.0
var stage_front := Vector3.BACK
var stage_right := Vector3.LEFT
var swing := [Vector2.ZERO, Vector2.ZERO]
var swing_from := [Vector2.ZERO, Vector2.ZERO]
var swing_blend := CHANGE_TIME

var channels: Dictionary = {}
var _baseline_meshes: Dictionary = {}
var lens: Environment
var emissive := true
var silhouettes := false
var solid: StandardMaterial3D
var _mini_ui: Label
const FWD := [0.0,.03]
const SIDE := [PI*.5,.045]
const REAR := [PI,.05]

func _ready() -> void:
	_build_stage()
	actor = ACTOR.new()
	actor.model_resource = "res://assets/characters/vrm_roster/jean/jean.vrm"
	actor.motion_resource = BASE + "shared_world_A01.tres"
	actor.preview_pose_only = true
	actor.horizontal_motion_enabled = false
	actor.environment_collision_enabled = false
	actor.expressions_enabled = false
	add_child(actor)
	lens = (find_children("*","WorldEnvironment",false,false)[0] as WorldEnvironment).environment
	solid = StandardMaterial3D.new()
	solid.albedo_color = Color("#121018")
	solid.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if not _make_rig():
		push_error("Sillage S04: incomplete arm rig")
		get_tree().quit(15)
		return
	for child in actor.character.find_children("*","MeshInstance3D",true,false):
		var mi := child as MeshInstance3D
		_baseline_meshes[mi.get_instance_id()] = [mi,mi.mesh,mi.material_override]
	_build_ui()
	_create_controls()
	_update_display()
	_refresh_shader()
	stage_right = (_bone("RightUpperArm") - _bone("LeftUpperArm")).slide(Vector3.UP).normalized()
	stage_front = Vector3.UP.cross(stage_right).normalized()
	if stage_front.dot(_bone("LeftToes") - _bone("LeftFoot")) < 0.0:
		stage_front = -stage_front
	_calibrate_studio()
	_change_motion(1, false)
	_set_view(1)
	for arg in OS.get_cmdline_user_args():
		if arg == "--sillage-studio-smoke": _studio_smoke.call_deferred()
		if arg.begins_with("--sillage-studio-views="):
			_studio_views.call_deferred(arg.trim_prefix("--sillage-studio-views="))
		if arg == "--sillage-locomotion-smoke": _locomotion_smoke.call_deferred()
		if arg.begins_with("--sillage-locomotion-capture="):
			_locomotion_capture.call_deferred(arg.trim_prefix("--sillage-locomotion-capture="))
		if arg == "--sillage-s04-smoke": _s04_smoke.call_deferred()
		if arg.begins_with("--sillage-s04-capture="):
			_s04_capture.call_deferred(arg.trim_prefix("--sillage-s04-capture="))
		if arg.begins_with("--sillage-s04-motion="):
			_s04_motion.call_deferred(arg.trim_prefix("--sillage-s04-motion="))

func _make_rig() -> bool:
	var template: Node3D
	# Local review reads the exact saved GLB; packaged builds still use Godot import resources.
	if FileAccess.file_exists(ASSET):
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(ASSET,st)==OK: template=doc.generate_scene(st)
	elif ResourceLoader.exists(ASSET,"PackedScene"):
		var imported := load(ASSET) as PackedScene
		if imported: template=imported.instantiate()
	if not template: return false
	for i in 2:
		var rig: Node3D = template.duplicate()
		rig.name = "S04_Left" if i==0 else "S04_Right"
		add_child(rig)
		var p: Dictionary = {"root":rig}
		for key in ["Dock","Brachium","Radius","Carpus","Brace","Saddle"]:
			p[key]=rig.find_child(key,true,false)
			if not p[key]:
				template.free()
				return false
		var holder := Node3D.new()
		holder.name = "S04_NativeCuff"
		add_child(holder)
		var brace: Node3D = p.Brace
		brace.reparent(holder,false)
		p["cuff_carrier"]=holder
		var dorsal: Node3D = p.Saddle
		if i==0:
			dorsal.reparent(self,false)
			saddle=dorsal
		else: dorsal.free()
		var digits: Array[Node3D] = []
		for k in 4:
			for j in 3: digits.append(rig.find_child("Digit%d_%d"%[k,j],true,false))
		for j in 3: digits.append(rig.find_child("Pollex%d"%j,true,false))
		if digits.has(null):
			template.free()
			return false
		p["digits"]=digits
		rig_parts.append(p)
		for key in ["StayBody","StayRod"]:
			var piece := rig.find_child(key,true,false) as Node3D
			if not piece:
				template.free()
				return false
			p[key]=piece
		for n in rig.find_children("*","MeshInstance3D",true,false)+holder.find_children("*","MeshInstance3D",true,false):
			_track_emission(n)
		if i==0:
			if saddle is MeshInstance3D: _track_emission(saddle)
			for n in saddle.find_children("*","MeshInstance3D",true,false): _track_emission(n)
	template.free()
	return true

func _track_emission(n: MeshInstance3D) -> void:
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for j in n.mesh.get_surface_count():
		var src := n.mesh.surface_get_material(j) as StandardMaterial3D
		if not src: continue
		var name := src.resource_name
		if not name.begins_with("S04_") or not src.emission_enabled: continue
		var factor := 1.23
		if name.ends_with("SkyWindow"): factor=2.08
		if name.ends_with("PearlCore"): factor=2.35
		if not channels.has(name):
			var channel := src.duplicate() as StandardMaterial3D
			channel.emission_energy_multiplier = factor
			channels[name] = channel
		n.set_surface_override_material(j,channels[name])

func _refresh_shader() -> void:
	if not lens: return
	lens.background_color = Color("#6c7282") if silhouettes else Color("#343c50")
	lens.glow_enabled = emissive and not silhouettes
	for mat in channels.values(): mat.emission_enabled=emissive
	var nodes: Array[Node] = []
	for p in rig_parts:
		nodes.append_array(p.root.find_children("*","MeshInstance3D",true,false))
		nodes.append_array(p.cuff_carrier.find_children("*","MeshInstance3D",true,false))
	if saddle is MeshInstance3D: nodes.append(saddle)
	if saddle: nodes.append_array(saddle.find_children("*","MeshInstance3D",true,false))
	for n in nodes:
		(n as MeshInstance3D).material_override = solid if silhouettes else null
	if _mini_ui:
		_mini_ui.text = "AZURE ENAMEL   /   " + MOTION_LABELS[motion_mode]
		_mini_ui.text += "     /     " + ("ARM SILHOUETTE" if silhouettes else ("EMISSION ON" if emissive else "EMISSION OFF"))

func _update_display() -> void:
	lens.ambient_light_energy=.40
	lens.ambient_light_color=Color("#dfe6f5")
	lens.glow_blend_mode=Environment.GLOW_BLEND_MODE_SCREEN
	lens.glow_strength=.67
	lens.glow_intensity=.59
	lens.glow_hdr_threshold=1.13
	lens.glow_hdr_scale=1.26
	lens.glow_bloom=0.0
	for i in 7: lens.set_glow_level(i,0.0 if i<1 or i>4 else [.0,.48,.68,.38,.13][i])
	_light(Vector3(.2,2.5,3.6),Color("#e8eef9"),.28,false)
	_light(Vector3(2,1.4,-3.3),Color("#a2cbf3"),.30,false)

func _bone(key: String) -> Vector3:
	return actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(actor.semantic_bones[key]).origin)

func _aim(key: String, end: String, goal: Vector3) -> void:
	var sk := actor.skeleton
	var b: int = actor.semantic_bones[key]
	var here := sk.get_bone_global_pose(b)
	var dir := (sk.to_local(_bone(end)) - here.origin).normalized()
	var dest := (sk.to_local(goal) - here.origin).normalized()
	var par := sk.get_bone_parent(b)
	var parent_rot := sk.get_bone_global_pose(par).basis.orthonormalized().get_rotation_quaternion()
	var global_rot := Quaternion(dir,dest) * here.basis.orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(b,(parent_rot.inverse()*global_rot).normalized())
	sk.force_update_all_bone_transforms()

func _pose_arm(key: String, side: float) -> void:
	var a := key+"UpperArm"; var b := key+"LowerArm"; var c := key+"Hand"
	var shoulder := _bone(a)
	var l1 := shoulder.distance_to(_bone(b)); var l2 := _bone(b).distance_to(_bone(c))
	var hip := (_bone("LeftUpperLeg")+_bone("RightUpperLeg"))*.5
	var target := hip + up*(.122 + side*.026) - forward*(.165 + side*.017) - right*side*.026
	var offset := target-shoulder
	var d := clampf(offset.length(),absf(l1-l2)+.001,l1+l2-.001)
	var axis := offset.normalized()
	var pole := (right*side*.96 - forward*.94 - up*.44).slide(axis).normalized()
	var proj := (l1*l1 - l2*l2 + d*d)/(2.0*d)
	var elbow := shoulder + axis*proj + pole*sqrt(maxf(0.0,l1*l1-proj*proj))
	var goal := shoulder + axis*d
	_aim(a,b,elbow)
	_aim(b,c,goal)
	arm_error = maxf(arm_error,_bone(c).distance_to(goal))
	var cuff: Node3D = rig_parts[1 if side > 0 else 0].cuff_carrier
	var cy := (_bone(b)-_bone(c)).normalized()
	var cx := forward.cross(cy).normalized()
	cuff.global_transform = Transform3D(Basis(cx,cy,cx.cross(cy)),_bone(c)+cy*.03)

func _change_motion(mode: int, blend := true) -> void:
	if mode == motion_mode: return
	var phase := fposmod(clip_clock, actor.duration) / actor.duration if motion_mode != 0 else 0.0
	if blend: actor.begin_pose_blend(CHANGE_TIME)
	if not actor.set_motion(BASE + LOCOMOTION[mode], false, false):
		push_error("Sillage: missing locomotion clip")
		return
	swing_from = swing.duplicate()
	swing_blend = 0.0 if blend else CHANGE_TIME
	motion_mode = mode
	clip_clock = phase * actor.duration
	_refresh_shader()

func _sample(t: float, delta := 0.0) -> void:
	var sample_t := t if motion_mode == 0 else clip_clock
	actor.sample_time(fposmod(sample_t,actor.duration))
	if motion_mode != 0:
		_read_native_swing(delta)
	actor.apply_pose_blend(delta)
	right = (_bone("RightUpperArm")-_bone("LeftUpperArm")).normalized()
	var l := _bone("LeftUpperArm")
	var r := _bone("RightUpperArm")
	var chest := (l+r)*.5
	up = (chest-(_bone("LeftUpperLeg")+_bone("RightUpperLeg"))*.5).slide(right).normalized()
	forward=up.cross(right).normalized()
	if forward.dot(stage_front) < 0.0: forward = -forward
	saddle.global_transform=Transform3D(Basis(right,up,forward),chest+up*.005-forward*.119)
	for i in 2:
		var side := -1.0 if i==0 else 1.0
		var key := "Left" if i==0 else "Right"
		var p := rig_parts[i]
		var n: Node3D = p.root
		var shoulder := l if i==0 else r
		n.global_transform=Transform3D(Basis(right*side,up,forward),shoulder+right*side*.067+forward*.038+up*.019)
		_pose_arm(key,side)
		if motion_mode == 0: _drive(p,t,i)
		else: _drive_locomotion(p,i)
		# Original arms are posed separately; the native hand and cuff do not drive external wrists.
		if bench:
			n.visible=i==1
			if i==1: n.global_transform=Transform3D(Basis(right,up,forward),chest+right*.25)
		else: n.visible=true
		_drive_stay(p)
	actor.visible=not bench
	saddle.visible=not bench
	for p in rig_parts: p.cuff_carrier.visible=not bench

func _read_native_swing(delta: float) -> void:
	# Read gameplay arm swing before posing the visible original arms behind the back.
	var l := _bone("LeftUpperArm")
	var r := _bone("RightUpperArm")
	var axis_r := (r-l).normalized()
	var axis_u := ((r+l)*.5-(_bone("LeftUpperLeg")+_bone("RightUpperLeg"))*.5).slide(axis_r).normalized()
	var axis_f := axis_u.cross(axis_r)
	if axis_f.dot(stage_front) < 0.0: axis_f = -axis_f
	swing_blend = minf(CHANGE_TIME, swing_blend + delta)
	var blend := smoothstep(0.0, CHANGE_TIME, swing_blend)
	for i in 2:
		var key := "Left" if i == 0 else "Right"
		var first := (_bone(key+"LowerArm") - _bone(key+"UpperArm")).normalized()
		var second := (_bone(key+"Hand") - _bone(key+"LowerArm")).normalized()
		var pitch := -rad_to_deg(atan2(first.dot(axis_f), -first.dot(axis_u)))
		var bend := -rad_to_deg(first.angle_to(second))
		var goal := Vector2(clampf(pitch,-51.0,43.0),clampf(bend,-100.0,-10.0))
		swing[i] = (swing_from[i] as Vector2).lerp(goal, blend)

func _drive_locomotion(p: Dictionary, i: int) -> void:
	var angles: Vector2 = swing[i]
	var lateral := 28.0
	p.Brachium.rotation_degrees = Vector3(angles.x,0.0,lateral)
	p.Radius.rotation_degrees = Vector3(angles.y,0.0,0.0)
	p.Carpus.rotation_degrees = Vector3(-2.0,-16.0,5.0)
	for k in 4:
		for j in 3:
			var digit: Node3D = p.digits[k*3+j]
			digit.rotation_degrees = Vector3((float(k)-1.55)*(.83 if j==0 else .12),0.0,-(9.0+2.0*k+6.0*j))
	for j in 3:
		var thumb: Node3D = p.digits[12+j]
		thumb.rotation_degrees = Vector3(-53.0 if j==0 else -3.0,0.0,-(17.0+3.0*j))

func _drive_stay(p: Dictionary) -> void:
	# The short visible bar follows the revolute bearing and stops inside the forearm socket.
	# Unlike the previous model it is rigid, not an exposed telescoping rod.
	if not p.has("StayBody") or not p.has("StayRod"): return
	var rad: Node3D = p.Radius
	var a := rad.to_global(BAR_ELBOW)
	var b := rad.to_global(BAR_FORE)
	var d := b-a
	if d.length_squared()<.000001: return
	var y := -d.normalized()
	var ref := rad.global_basis.x
	var x := ref.slide(y).normalized()
	var handed := -1.0 if rad.global_basis.determinant()<0 else 1.0
	var basis := Basis(x,y,x.cross(y)*handed)
	var h: Node3D = p.StayBody
	var r: Node3D = p.StayRod
	var housing_len := minf(.061,d.length()*.72)
	h.global_transform=Transform3D(basis.scaled_local(Vector3(1.0,housing_len/.061,1.0)),a)
	r.global_transform=Transform3D(basis.scaled_local(Vector3(1.0,d.length()/BAR_REACH,1.0)),a)

func _drive(p: Dictionary,t: float,i: int) -> void:
	# Asymmetric inspect / flex, with a minimum lateral angle for anatomical separation.
	var w := t*.92 + float(i)*2.57
	var f := .5-.5*cos(w)
	var g := .5+.5*sin(w)
	var h := .5+.5*sin(t*1.08 + float(i)*2.1)
	p.Brachium.rotation_degrees = Vector3(-3.0-27.0*f,3.0+10.0*g,29.0+13.0*g)
	p.Radius.rotation_degrees = Vector3(-15.0-72.0*f,0,0)
	p.Carpus.rotation_degrees = Vector3(-9.0+18.0*g,-37.0+70.0*h,3.0+8.0*g)
	if review_pose!=0:
		var open := review_pose==1 or review_pose==4
		p.Brachium.rotation_degrees = Vector3(-10.0 if open else -7.0,-7.0 if open else 0.0,50.0 if open else 18.0)
		p.Radius.rotation_degrees = Vector3(-22.0 if open else (-56.0 if review_pose==3 else -12.0),0.0,10.0 if open else 0.0)
		p.Carpus.rotation_degrees = Vector3(-6.0 if open else 1.0,-88.0 if open else -13.0,7.0)
	for k in 4:
		var curl := .5+.5*sin(t*1.16+float(i)*2.5+float(k)*.19)
		if review_pose!=0: curl = .22 if review_pose==2 else (.01+float(k)*.016 if review_pose==4 else .095+float(k)*.022)
		for j in 3:
			var n: Node3D = p.digits[k*3+j]
			n.rotation_degrees = Vector3((float(k)-1.55)*(.83 if j==0 else .12),0,-(5.0+curl*(37.0 if j!=1 else 58.0)+k*1.2))
	for j in 3:
		var n: Node3D = p.digits[12+j]
		n.rotation_degrees=Vector3(-53.0 if j==0 else -3.0,0,-(12+g*(21 if j<2 else 38)))

func _process(delta: float) -> void:
	if not actor or rig_parts.size()!=2 or inspecting: return
	if not paused:
		clock=fmod(clock+delta,120.0)
		clip_clock += delta
		_sample(clock,delta)

func _set_view(v: int) -> void:
	view = v
	bench = v==4
	orbit = STUDIO_YAWS[v-1]
	elevation = STUDIO_PITCHES[v-1]
	zoom = 1.0
	_sample(clock)
	_update_camera()
	if marker: marker.text = STUDIO_VIEWS[v-1]

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1,KEY_2,KEY_3,KEY_4: _set_view(event.keycode-KEY_1+1)
			KEY_SPACE: paused = not paused
			KEY_5,KEY_6,KEY_7:
				_change_motion({KEY_5:1,KEY_6:2,KEY_7:0}[event.keycode],not paused)
				if paused: _sample(clock,CHANGE_TIME)
			KEY_L:
				emissive = not emissive
				_refresh_shader()
			KEY_S:
				silhouettes = not silhouettes
				_refresh_shader()
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		# Grab the subject, not the camera: a point facing this view slides with the drag.
		orbit = wrapf(orbit+event.relative.x*.008,-PI,PI)
		elevation = clampf(elevation+event.relative.y*.005,-.17,.78)
		_update_camera()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom=maxf(.43,zoom*.89)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom=minf(2.25,zoom*1.12)
			_update_camera()

func _calibrate_studio() -> void:
	# One neutral-pose read, before any clip is started. The studio does not
	# reference active bones, animated axes, the character or the mechanical arm.
	var shoulder := (_bone("LeftUpperArm")+_bone("RightUpperArm"))*.5
	studio_anchor = Vector3(shoulder.x,0.0,shoulder.z)
	studio_scale = clampf(shoulder.y/1.20,.7,1.5)
	studio_screen_right = Vector3.UP.cross(stage_front).normalized()

func _studio_preset(v: int) -> Vector4:
	match v:
		1: return Vector4(0.0,.81,0.0,1.94)
		2: return Vector4(0.0,1.020,.012,1.33)
		3: return Vector4(.29,1.057,.19,.91)
		4: return Vector4(.29,1.070,.191,.86)
	return Vector4(0.0,.81,0.0,1.94)

func _frame(cam: Camera3D, v: int, az: float, el: float, zoom_factor: float) -> void:
	var p := _studio_preset(v)
	var c := studio_anchor + (stage_right*p.x+Vector3.UP*p.y+stage_front*p.z)*studio_scale
	var around := stage_front*cos(az)-studio_screen_right*sin(az)
	var direction := (around*cos(el)+Vector3.UP*sin(el)).normalized()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = p.w*studio_scale*zoom_factor
	cam.near = .03
	cam.far = 150.0
	cam.position = c+direction*STUDIO_DISTANCE
	cam.look_at(c,Vector3.UP)

func _update_camera() -> void:
	_frame(camera,view,orbit,elevation,zoom)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var top := VBoxContainer.new()
	ui.add_child(top)
	top.position=Vector2(35,30)
	top.mouse_filter=Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation",6)
	_studio_label(top,"S I L L A G E   /   S 0 4",29,Color("#efe5d4"))
	marker=_studio_label(top,STUDIO_VIEWS[0],16,Color("#b2c4db"))
	studio_controls=VBoxContainer.new()
	ui.add_child(studio_controls)
	# Bottom anchored: never relies on the desktop/window size at startup.
	studio_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	studio_controls.offset_left=35
	studio_controls.offset_right=-35
	studio_controls.offset_top=-102
	studio_controls.offset_bottom=-30
	studio_controls.mouse_filter=Control.MOUSE_FILTER_IGNORE
	studio_controls.add_theme_constant_override("separation",5)

func _studio_label(parent: Node,value: String, font_size: int,tint: Color) -> Label:
	var label:=Label.new()
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.text=value
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",tint)
	parent.add_child(label)
	return label

func _create_controls() -> void:
	_mini_ui = _studio_label(studio_controls,"",19,Color("#a9d4e5"))
	_studio_label(studio_controls,"1 全身   2 背面   3 手臂   4 单臂      •      5 走路   6 跑步   7 原展示",19,Color("#e9e4db"))
	_studio_label(studio_controls,"左键拖动旋转   /   滚轮缩放   /   空格暂停   /   L 发光   /   S 轮廓",18,Color("#b2c1d2"))

func _s04_smoke() -> void:
	inspecting=true
	_change_motion(0, false)
	var travel := [0.0,0.0]
	var start := [Vector3.ZERO,Vector3.ZERO]
	var min_shell_separation := 1.0
	var stay_length_min := INF
	var stay_length_max := 0.0
	var stay_endpoint_error := 0.0
	var link_rotation := 0.0
	var initial_link := [Vector3.ZERO,Vector3.ZERO]
	arm_error = 0.0
	for k in 180:
		_sample(float(k)/18.0)
		for i in 2:
			var p := rig_parts[i]
			var wrist: Vector3 = p.Carpus.global_position
			var slider: Node3D = p.StayRod
			var anchor: Vector3 = p.Radius.to_global(BAR_FORE)
			var axis := slider.global_basis.y.normalized()
			if k==0: initial_link[i] = axis
			link_rotation=maxf(link_rotation,axis.angle_to(initial_link[i]))
			var rod_end := slider.to_global(Vector3(0.0,-BAR_REACH,0.0))
			stay_endpoint_error = maxf(stay_endpoint_error,rod_end.distance_to(anchor))
			stay_length_min = minf(stay_length_min,slider.global_position.distance_to(rod_end))
			stay_length_max = maxf(stay_length_max,slider.global_position.distance_to(rod_end))
			if not wrist.is_finite() or p.digits.size()!=15:
				get_tree().quit(18)
				return
			if k==0: start[i]=wrist
			travel[i]=maxf(travel[i],wrist.distance_to(start[i]))
			var shoulder_c := (_bone("RightUpperArm")+_bone("LeftUpperArm"))*.5
			var side := -1.0 if i==0 else 1.0
			for at in [p.Radius.global_position,wrist,p.digits[5].global_position]:
				min_shell_separation=minf(min_shell_separation,(at-shoulder_c).dot(right)*side)
	for v in range(1,5): _set_view(v)
	if actor.visible or rig_parts[0].root.visible or not rig_parts[1].root.visible:
		get_tree().quit(22)
		return
	_set_view(1)
	if not actor.visible or not rig_parts[0].root.visible or not rig_parts[1].root.visible:
		get_tree().quit(22)
		return
	silhouettes = true
	_refresh_shader()
	silhouettes = false
	emissive=false
	_refresh_shader()
	for record in _baseline_meshes.values():
		if record[0].mesh!=record[1] or record[0].material_override!=record[2]:
			get_tree().quit(21)
			return
	print("S04_SMOKE samples=180 native_ik_residual_m=",arm_error," wrist_travel_m=",travel," landmark_midline_min_m=",min_shell_separation," digits_each=15 views_ok=true"," emission_groups=",channels.size()," original_vrm_preserved=true fixed_link_length_m=",stay_length_max," link_sweep_deg=",rad_to_deg(link_rotation)," stay_endpoint_error_m=",stay_endpoint_error)
	get_tree().quit(0 if arm_error<.002 and travel[0]>.12 and travel[1]>.12 and min_shell_separation>.02 and channels.size()==3 and not lens.glow_enabled and stay_endpoint_error<.0005 and stay_length_max-stay_length_min<.0005 and link_rotation>.12 else 20)

func _s04_capture(folder: String) -> void:
	inspecting=true
	_change_motion(0, false)
	var vp := SubViewport.new()
	vp.world_3d=get_world_3d()
	vp.msaa_3d=Viewport.MSAA_4X
	vp.size=Vector2i(1100,1100)
	add_child(vp)
	var c := Camera3D.new()
	vp.add_child(c)
	c.current=true
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		get_tree().quit(23)
		return
	var shots := [
		["s04_portrait",1,.38,.060,.94,1.85,true,false,1],
		["s04_front",1,FWD[0],FWD[1],.92,1.85,true,false,1],
		["s04_side",2,SIDE[0],SIDE[1],1.02,1.85,true,false],
		["s04_rear",1,REAR[0],REAR[1],.94,1.85,true,false,2],
		["s04_back_carrier",7,PI-.09,.12,1.11,1.85,true,false,2],
		["s04_elbow_ref",5,1.60,.20,.84,1.85,true,false,3],
		["s04_palm_ref",6,1.30,.14,.72,1.85,true,false,4],
		["s04_detail_on",3,1.06,.20,1.22,2.37,true,false],
		["s04_detail_off",3,1.06,.20,1.22,2.37,false,false],
		["s04_mechanism",4,1.16,.15,1.03,1.02,true,false],
		["s04_mechanism_side",4,1.62,.16,1.10,1.0,true,false],
		["s04_compare",1,FWD[0],FWD[1],.92,1.85,false,true],
		["s04_flex",2,.63,.09,.93,4.75,true,false]
	]
	for shot in shots:
		clock=shot[5]
		review_pose = shot[8] if shot.size()>8 else 0
		emissive=shot[6]
		silhouettes=shot[7]
		_refresh_shader()
		if shot[1]>4:
			_set_view(2 if shot[1]==7 else 4)
			_detail_frame(c,shot[1],shot[4])
		else:
			_set_view(shot[1])
			_frame(c,shot[1],shot[2],shot[3],shot[4])
		for j in 5:
			vp.render_target_update_mode=SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		var im:=vp.get_texture().get_image()
		if not im or im.is_empty() or im.save_png(folder.path_join(shot[0]+".png"))!=OK:
			get_tree().quit(24)
			return
		print("S04_RENDER ",shot[0])
	get_tree().quit()

func _detail_frame(c: Camera3D,kind: int,zoom_factor: float) -> void:
	var p := rig_parts[1]
	var wrist: Node3D = p.Carpus
	var lower: Node3D = p.Radius
	var upper: Node3D = p.Brachium
	c.projection=Camera3D.PROJECTION_ORTHOGONAL
	c.keep_aspect=Camera3D.KEEP_HEIGHT
	var point: Vector3
	var dir: Vector3
	if kind==7:
		point=saddle.global_position+up*.037
		dir=(-forward+up*.04+right*.03).normalized()
		c.size=.49*zoom_factor
	elif kind==5:
		point=lower.to_global(Vector3(0,-.062,0)).lerp(upper.to_global(Vector3(0,-.160,0)),.21)
		dir=(lower.global_basis.x*.94+lower.global_basis.z*.29+lower.global_basis.y*.17).normalized()
		c.size=.40*zoom_factor
	else:
		point=wrist.to_global(Vector3(0,-.053,0))
		dir=(-wrist.global_basis.x*.95+wrist.global_basis.y*.09+wrist.global_basis.z*.05).normalized()
		c.size=.316*zoom_factor
	c.position=point+dir*.48
	c.look_at(point)
	
func _s04_motion(folder: String) -> void:
	inspecting=true
	_change_motion(0, false)
	clock=0.0
	emissive=true
	_refresh_shader()
	_set_view(2)
	var vp := SubViewport.new()
	vp.world_3d=get_world_3d()
	vp.msaa_3d=Viewport.MSAA_2X
	vp.size=Vector2i(672,672)
	add_child(vp)
	var c := Camera3D.new()
	vp.add_child(c)
	c.current=true
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		get_tree().quit(23)
		return
	for j in 82:
		clock=.08*float(j)
		_sample(clock)
		_frame(c,2,.58+clock*.39,.078,1.0)
		for q in (3 if j==0 else 2):
			vp.render_target_update_mode=SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		var im:=vp.get_texture().get_image()
		if not im or im.is_empty() or im.save_png(folder.path_join("frame_%03d.png"%j))!=OK:
			get_tree().quit(24)
			return
	print("S04_MOTION 82 Godot viewport frames")
	get_tree().quit()

func _build_stage() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("#312d3b")
	world.environment.sky = _studio_reflections()
	world.environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("#e7f2ff")
	world.environment.ambient_light_energy = .39
	world.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(world)
	_light(Vector3(.94,6.5,1.55),Color("#fff0dc"),.88,true)
	_light(Vector3(-3,2,-3),Color("#c3d9ff"),.68,false)
	_light(Vector3(-3,1,3),Color("#e1ecff"),.30,false)
	# Seamless studio sweep. Smoothly vanishes into the environment instead of
	# exposing the far edge of an opaque PlaneMesh as a moving horizon.
	studio_floor = MeshInstance3D.new()
	studio_floor.name = "FixedStudioSweep"
	var plane := PlaneMesh.new()
	plane.size = Vector2(32.0,32.0)
	studio_floor.mesh=plane
	studio_floor.position=Vector3(0,-.015,0)
	studio_floor.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat:=ShaderMaterial.new()
	var soft_floor:=Shader.new()
	soft_floor.code="""
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back;
uniform vec3 tone : source_color = vec3(.26,.305,.39);
varying vec2 floor_uv;
void vertex() {
	floor_uv = VERTEX.xz;
}
void fragment() {
	float radius = length(floor_uv);
	float pool = exp(-2.1*radius*radius);
	vec2 footprint = floor_uv / vec2(.30,.42);
	float contact = exp(-dot(footprint,footprint));
	ALBEDO = tone * (.86+.14*pool-.19*contact);
	ROUGHNESS = .96;
	SPECULAR = .10;
	ALPHA = 1.0-smoothstep(.78,8.5,radius);
}
"""
	mat.shader=soft_floor
	studio_floor.material_override=mat
	add_child(studio_floor)
	camera = Camera3D.new()
	camera.name = "StudioCamera"
	add_child(camera)
	camera.current=true

func _light(loc: Vector3, tint: Color, power: float, shadow: bool) -> void:
	var light := DirectionalLight3D.new()
	light.light_color = tint; light.light_energy = power; light.shadow_enabled = shadow
	if shadow:
		light.light_angular_distance = 2.4
		light.shadow_blur = 1.6
		light.shadow_opacity = .74
		light.directional_shadow_max_distance = 9.0
	add_child(light)
	light.position = loc
	light.look_at(Vector3(0,1,0))


func _studio_reflections() -> Sky:
	# A neutral studio dome with strip softboxes: gives turned metal readable
	# highlights without tinting the anime skin or relying on an external HDRI.
	var im := Image.create_empty(256,128,false,Image.FORMAT_RGBH)
	for y in 128:
		var v := (y+.5)/128.0
		for x in 256:
			var u := (x+.5)/256.0
			var base := Color(.13,.12,.15).lerp(Color(.38,.34,.32),1.-v)
			for box in [Vector4(.17,.29,.037,.21),Vector4(.63,.32,.125,.075),Vector4(.87,.44,.022,.27)]:
				var dx := absf(wrapf(u-box.x,-.5,.5))
				var w := (1.-smoothstep(box.z*.82,box.z,dx))*(1.-smoothstep(box.w*.78,box.w,absf(v-box.y)))
				base += Color(2.1,1.97,1.85)*w
			im.set_pixel(x,y,base)
	var mat := PanoramaSkyMaterial.new()
	mat.panorama = ImageTexture.create_from_image(im)
	var sky := Sky.new()
	sky.sky_material = mat
	return sky



func _locomotion_smoke() -> void:
	inspecting = true
	arm_error = 0.0
	var link_error := 0.0
	var angle_jump := 0.0
	var min_separation := INF
	var leg_error := 0.0
	var wrist_step := 0.0
	var paths := {}
	var past := [Vector3.ZERO,Vector3.ZERO]
	var step := 1.0/60.0
	for k in 600:
		if k % 150 == 0: _change_motion(1 + (k/150)%2, k!=0)
		clip_clock += step
		var legs := {}
		if k % 150 >= 20:
			actor.sample_time(fposmod(clip_clock,actor.duration))
			for bone in ["LeftUpperLeg","LeftLowerLeg","LeftFoot","RightUpperLeg","RightLowerLeg","RightFoot"]:
				var idx: int = actor.semantic_bones[bone]
				legs[idx] = actor.skeleton.get_bone_pose_rotation(idx)
		var prev := forward
		_sample(float(k)*step,step)
		paths[actor.motion_resource] = true
		if k > 0: angle_jump = maxf(angle_jump,prev.angle_to(forward))
		for idx in legs:
			var q: Quaternion = legs[idx]
			leg_error = maxf(leg_error, q.angle_to(actor.skeleton.get_bone_pose_rotation(idx)))
		var chest := (_bone("LeftUpperArm")+_bone("RightUpperArm"))*.5
		for i in 2:
			var parts := rig_parts[i]
			var wrist: Vector3 = parts.Carpus.global_position
			var side := -1.0 if i == 0 else 1.0
			min_separation = minf(min_separation,(wrist-chest).dot(right)*side)
			var tip: Vector3 = parts.StayRod.to_global(Vector3(0.0,-BAR_REACH,0.0))
			var anchor: Vector3 = parts.Radius.to_global(BAR_FORE)
			link_error = maxf(link_error,tip.distance_to(anchor))
			if not wrist.is_finite() or not forward.is_finite():
				get_tree().quit(26)
				return
			if k > 0: wrist_step = maxf(wrist_step,wrist.distance_to(past[i]))
			past[i] = wrist
	print("LOCOMOTION frames=600 clips=",paths.keys()," body_frame_max_frame_deg=",rad_to_deg(angle_jump)," wrist_max_frame_m=",wrist_step," leg_rotation_error_deg=",rad_to_deg(leg_error)," native_ik_m=",arm_error," link_m=",link_error," wrist_midline_m=",min_separation)
	get_tree().quit(0 if paths.size()==2 and angle_jump<.25 and wrist_step<.08 and arm_error<.002 and link_error<.0005 and leg_error<.002 and min_separation>.12 else 27)

func _locomotion_capture(folder: String) -> void:
	inspecting = true
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		get_tree().quit(23)
		return
	var vp := SubViewport.new()
	vp.world_3d = get_world_3d()
	vp.size = Vector2i(768,648)
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.current = true
	var step := 1.0/24.0
	_change_motion(1,false)
	clip_clock = 0.0
	for k in 252:
		if k % 84 == 43: _change_motion(2)
		if k > 0 and k % 84 == 0: _change_motion(1,false)
		clip_clock += step
		_sample(float(k)*step,step)
		_frame(cam,1,-.68 if k < 84 else (2.72 if k < 168 else 1.57),.035,.91)
		for j in (5 if k==0 else 1):
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		var im := vp.get_texture().get_image()
		if not im or im.is_empty() or im.save_png(folder.path_join("frame_%03d.png"%k))!=OK:
			get_tree().quit(24)
			return
	print("LOCOMOTION_RENDER 252 frames: walk/run from front, rear and side")
	get_tree().quit()

func _studio_smoke() -> void:
	var max_shift := 0.0
	var max_axis := 0.0
	var max_point := 0.0
	var max_size := 0.0
	var max_floor := 0.0
	var drag_min := INF
	var back_drag_min := INF
	var portrait_margin := INF
	var modes := {}
	var marker_at := Vector3(.38,.33,.18)
	var ground := studio_floor.global_transform
	var step := 1.0/60.0
	var vp := SubViewport.new()
	vp.size=Vector2i(960,720)
	vp.world_3d=get_world_3d()
	add_child(vp)
	var check_camera := Camera3D.new()
	vp.add_child(check_camera)
	var samples := 0
	for v in range(1,5):
		_change_motion(1,false)
		_set_view(v)
		var initial := camera.global_transform
		var start_size := camera.size
		_frame(check_camera,v,orbit,elevation,zoom)
		var marker_px := check_camera.unproject_position(marker_at)
		for k in 780:
			if k<600 and k%150==0:
				_change_motion(1+int(k/150)%2,k!=0)
			if k==600: _change_motion(0,true)
			_process(step)
			_frame(check_camera,v,orbit,elevation,zoom)
			max_shift=maxf(max_shift,maxf(camera.global_position.distance_to(initial.origin),check_camera.global_position.distance_to(initial.origin)))
			for axis in 3:
				max_axis=maxf(max_axis,maxf(initial.basis[axis].distance_to(camera.global_basis[axis]),initial.basis[axis].distance_to(check_camera.global_basis[axis])))
			max_floor=maxf(max_floor,studio_floor.global_position.distance_to(ground.origin))
			max_point=maxf(max_point,check_camera.unproject_position(marker_at).distance_to(marker_px))
			max_size=maxf(max_size,maxf(absf(camera.size-start_size),absf(check_camera.size-start_size)))
			modes[motion_mode]=true
			samples+=1
			if v==1:
				var positions := [_bone("Head")+Vector3.UP*.12,_bone("LeftFoot")-Vector3.UP*.06,_bone("RightFoot")-Vector3.UP*.06,rig_parts[0].Carpus.global_position,rig_parts[1].Carpus.global_position]
				for pos in positions:
					var px := check_camera.unproject_position(pos)
					portrait_margin=minf(portrait_margin,minf(minf(px.x,960.0-px.x),minf(px.y,720.0-px.y)))
		var drag := InputEventMouseMotion.new()
		drag.button_mask=MOUSE_BUTTON_MASK_LEFT
		var yaw_before := orbit
		var head := initial.origin
		var pivot := head-initial.basis.z*STUDIO_DISTANCE
		var front_landmark := pivot+initial.basis.z.slide(Vector3.UP).normalized()*.28
		var anchor_px := marker_px
		_frame(check_camera,v,orbit,elevation,zoom)
		anchor_px=check_camera.unproject_position(front_landmark)
		drag.relative=Vector2(55.0,0)
		_unhandled_input(drag)
		_frame(check_camera,v,orbit,elevation,zoom)
		drag_min=minf(drag_min,check_camera.unproject_position(front_landmark).x-anchor_px.x)
		drag.relative=Vector2(-110.0,0)
		_unhandled_input(drag)
		_frame(check_camera,v,orbit,elevation,zoom)
		back_drag_min=minf(back_drag_min,anchor_px.x-check_camera.unproject_position(front_landmark).x)
		var wheel := InputEventMouseButton.new()
		wheel.button_index=MOUSE_BUTTON_WHEEL_UP
		wheel.pressed=true
		_unhandled_input(wheel)
		if camera.size>=start_size or is_equal_approx(yaw_before,orbit):
			get_tree().quit(33)
			return
		drag.relative=Vector2(0,1.0e5)
		_unhandled_input(drag)
		if not is_equal_approx(elevation,.78):
			get_tree().quit(34)
			return
		drag.relative=Vector2(0,-1.0e5)
		_unhandled_input(drag)
		if not is_equal_approx(elevation,-.17) or camera.global_position.y<=studio_floor.global_position.y:
			get_tree().quit(35)
			return
		var key := InputEventKey.new()
		key.pressed=true
		var unchanged := camera.global_transform
		for code in [KEY_5,KEY_6,KEY_7]:
			key.keycode=code
			_unhandled_input(key)
			if camera.global_transform!=unchanged or motion_mode!={KEY_5:1,KEY_6:2,KEY_7:0}[code]:
				get_tree().quit(36)
				return
	print("STUDIO_SMOKE total_samples=",samples," samples_walk_run_per_view=600 samples_review_per_view=180 views=4 motion_modes=",modes.size()," max_camera_shift_m=",max_shift," max_basis_diff=",max_axis," max_landmark_drift_px=",max_point," max_scale_diff=",max_size," max_floor_shift_m=",max_floor," right_drag_min_px=",drag_min," left_drag_min_px=",back_drag_min," portrait_safety_margin_px=",portrait_margin," wheel_and_limits_ok=true")
	get_tree().quit(0 if max_shift<.000001 and max_axis<.000001 and max_point<.001 and max_size<.000001 and max_floor<.000001 and drag_min>1.0 and back_drag_min>1.0 and portrait_margin>22.0 and modes.size()==3 else 37)

func _studio_views(folder: String) -> void:
	inspecting=true
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		get_tree().quit(23)
		return
	var vp:=SubViewport.new()
	vp.world_3d=get_world_3d()
	vp.size=Vector2i(1080,810)
	vp.msaa_3d=Viewport.MSAA_4X
	add_child(vp)
	var cam:=Camera3D.new()
	vp.add_child(cam)
	cam.current=true
	var shots := [
		["front",1,.47,.11,1.0,1,.16], ["rear",2,2.96,.085,1.0,2,.48],
		["detail",3,1.00,.14,1.0,2,.54], ["isolated",4,1.14,.17,1.0,2,.28],
		["front_drag_left",1,-.39,.105,1.0,1,.16], ["front_drag_right",1,.39,.105,1.0,1,.16],
	]
	for shot in shots:
		_change_motion(shot[5],false)
		clip_clock=shot[6]
		_set_view(shot[1])
		_frame(cam,shot[1],shot[2],shot[3],shot[4])
		for repeat in 4:
			vp.render_target_update_mode=SubViewport.UPDATE_ONCE
			await get_tree().process_frame
			RenderingServer.force_draw(false)
			await get_tree().process_frame
		var im:=vp.get_texture().get_image()
		if not im or im.is_empty() or im.save_png(folder.path_join(shot[0]+".png"))!=OK:
			get_tree().quit(24)
			return
	# Main-viewport still preserves the responsive overlay and default walk framing.
	_change_motion(1,false)
	clip_clock=.16
	_set_view(1)
	for repeat in 4:
		await get_tree().process_frame
		RenderingServer.force_draw(false)
		await get_tree().process_frame
	var ui:=get_viewport().get_texture().get_image()
	if not ui or ui.is_empty() or ui.save_png(folder.path_join("ui.png"))!=OK:
		get_tree().quit(24)
		return
	print("STUDIO_RENDER 6 scene stills + main viewport with controls")
	get_tree().quit()

