extends RefCounted
## Deterministic layered joint motions: physical anchors in metres, not a retarget of seated knees.
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const IDS := ["lumine", "layla", "kirara", "yoimiya"]
const PERIOD := 12.0
const ANGLES := [6.0,-65.0,-40.0,-64.0]
var seats := [Vector3(64.604,4.694,57.013), Vector3(66.02,4.683,57.008), Vector3(67.24,4.,57.503), Vector3(66.03,4.15,58.211)]
var actors := {}
var art
var base := {}
var kirara_tails := []
var reset_ids := ["Spine","Chest","Neck","Head","LeftEye","RightEye"]
var face_targets := {}
var palm_errors := {}

func prepare(host, kit):
	art = kit
	for side in ["Left", "Right"]:
		for part in ["UpperArm", "LowerArm", "Hand", "UpperLeg","LowerLeg","Foot"]:
			reset_ids.append(side+part)
	for i in IDS.size():
		var id = IDS[i]
		var m = MOTION.new()
		m.name = "Lounge_" + id
		m.preview_pose_only = true
		m.model_resource = "res://assets/characters/vrm_roster/%s/%s.vrm" % [id,id]
		m.motion_resource = "res://assets/animations/menu_lounge/menu_stand_base.tres" if i==2 else "res://assets/animations/menu_lounge/menu_seat_base.tres"
		m.rotation.y = deg_to_rad(ANGLES[i])
		m.position = seats[i]
		host.add_child(m)
		MTOON.apply(m.character,id,id!="lumine")
		m.sample_time(.5)
		if i==2:
			m.position.y += 4.105 - bone(m,"LeftFoot").y
		else:
			m.character.global_position += seats[i] - bone(m,"Hips")
		actors[id] = m
		base[id] = {}
		for role in reset_ids:
			if m.semantic_bones.has(role):
				var index: int = m.semantic_bones[role]
				base[id][index] = m.skeleton.get_bone_pose_rotation(index)
		if id == "kirara":
			kirara_tails.clear()
			for idx in m.skeleton.get_bone_count():
				var bname := str(m.skeleton.get_bone_name(idx))
				if bname.begins_with("W_"):
					base[id][idx] = m.skeleton.get_bone_pose_rotation(idx)
					var seg := int(bname.get_slice("_", 1).get_slice(".", 0))
					var phase_off := 0.0 if bname.ends_with(".R") else 1.15
					kirara_tails.append({"idx": idx, "name": bname, "seg": seg, "phase": phase_off})
					m.semantic_bones[bname] = idx
	for m in actors.values():
		for side in ["Left","Right"]:
			for digit in ["Index","Middle","Ring","Little"]:
				var k = 0
				for joint in ["Proximal","Intermediate","Distal"]:
					var role: String = side+digit+joint
					if not m.semantic_bones.has(role): continue
					var amount := 0.
					if m==actors.kirara and side=="Left": amount = ([13.,29.,25.] if digit=="Index" else [16.,31.,28.])[k]
					elif m==actors.layla: amount = [7.,14.,9.][k]
					elif m==actors.yoimiya: amount = [6.,12.,12.][k]
					elif m==actors.lumine and side=="Right": amount = [7.,14.,10.][k]
					elif side=="Left": amount = [8.,15.,10.][k]
					var idx: int = m.semantic_bones[role]
					m.skeleton.set_bone_pose_rotation(idx,m.skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()*Quaternion(Vector3.RIGHT,deg_to_rad(amount)))
					k+=1
	_drape(actors.lumine)
	_settle_hem(actors.yoimiya,4.012,["裙_","衣襬_"])
	_settle_hem(actors.layla,4.537,["Q_","QD_","D2_"])
	sample(0.0)

func _settle_hem(m, plane:float, prefixes:Array):
	# Turn only the links which would pass the support. Work from the pelvis
	# outward, so attached tails inherit the rotation of the skirt first.
	var sk:Skeleton3D=m.skeleton
	var hip:=bone(m,"Hips")
	for idx in sk.get_bone_count():
		var name:=str(sk.get_bone_name(idx))
		if not prefixes.any(func(p):return name.begins_with(p)):continue
		var p:=sk.to_global(sk.get_bone_global_pose(idx).origin)
		for child in sk.get_bone_children(idx):
			var role:=str(sk.get_bone_name(child))
			if role.get_slice("_",0)!=name.get_slice("_",0): continue
			var q:=sk.to_global(sk.get_bone_global_pose(child).origin)
			if q.y>plane+.013:continue
			var dir:Vector3=(p-hip).slide(Vector3.UP).normalized()
			if m==actors.layla and dir.z<0.:dir.z*=.39
			var drop=clampf((plane-p.y)/maxf(.001,p.distance_to(q)),-.73,.55)
			var goal:Vector3=dir.normalized()*sqrt(1.-drop*drop)+Vector3.UP*drop
			m.semantic_bones[name]=idx
			m.semantic_bones[role]=child
			aim(m,name,role,p+goal)
			break

func _drape(m):
	# User's rig has a ten-panel, skinned skirt. Fan it across the lap and break
	# the vertical hanging chains over the cushion. Do this once in rest space.
	for panel in 10:
		var a := panel*TAU/10.
		for k in 9:
			var name := "Q_%d_%d" % [k,panel]
			var child := "Q_%d_%d" % [k+1,panel]
			var idx:int=m.skeleton.find_bone(name)
			var dst:int=m.skeleton.find_bone(child)
			if idx<0 or dst<0: continue
			m.semantic_bones[name]=idx
			m.semantic_bones[child]=dst
			var p:=bone(m,name)
			var v:=Vector3(sin(a)*.70,0,cos(a))
			if panel in [0,1,9]:
				v=Vector3(sin(a)*.32,.072-.028*k,1.)
			elif panel in [2,8]:
				v=Vector3(sin(a)*.22,-.55+.08*k,.79)
			else:
				v.y=-1.68 if p.y>4.57 else -.14
				if panel in [6,7]:v.x*=.22
				if panel==7: v.z=-.82
			aim(m,name,child,p+m.global_basis*v)

func bone(m, role: String) -> Vector3:
	return m.skeleton.to_global(m.skeleton.get_bone_global_pose(m.semantic_bones[role]).origin)

func axes(m,role: String) -> Basis:
	return m.skeleton.global_basis*m.skeleton.get_bone_global_pose(m.semantic_bones[role]).basis

func rotate_by(m,role: String,q: Quaternion):
	var idx: int = m.semantic_bones[role]
	var par: int = m.skeleton.get_bone_parent(idx)
	var parent: Basis = m.skeleton.global_basis if par<0 else m.skeleton.global_basis*m.skeleton.get_bone_global_pose(par).basis
	var delta := parent.orthonormalized().get_rotation_quaternion()
	var old: Quaternion = m.skeleton.get_bone_pose_rotation(idx)
	m.skeleton.set_bone_pose_rotation(idx,(delta.inverse()*q*delta*old).normalized())

func aim(m,b: String,c: String,t: Vector3):
	var p := bone(m,b)
	rotate_by(m,b,Quaternion((bone(m,c)-p).normalized(),(t-p).normalized()))

func ik(m,chain:Array,target:Vector3,pole:Vector3):
	var a := bone(m,chain[0])
	var b := bone(m,chain[1])
	var c := bone(m,chain[2])
	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	var axis := (target-a).normalized()
	var d := clampf(a.distance_to(target),absf(l1-l2)+.001,l1+l2-.001)
	var radius := (l1*l1-l2*l2+d*d)/(2.*d)
	var mid := a+axis*radius+(pole-a).slide(axis).normalized()*sqrt(maxf(0.,l1*l1-radius*radius))
	aim(m,chain[0],chain[1],mid)
	aim(m,chain[1],chain[2],a+axis*d)

func wrist(m,s:String,t:Vector3,pole:Vector3,fingers_dir:Vector3,palm:Vector3):
	ik(m,[s+"UpperArm",s+"LowerArm",s+"Hand"],t,pole)
	var y := fingers_dir.normalized()
	var z := palm.slide(y).normalized()
	var desired := Basis(y.cross(z),y,z)
	rotate_by(m,s+"Hand",(desired*axes(m,s+"Hand").orthonormalized().inverse()).get_rotation_quaternion())
	palm_errors[str(m.name)+s] = t.distance_to(bone(m,s+"Hand"))

func foot(m,s:String,t:Vector3,pole:Vector3,toe_angle:float):
	var frame := axes(m,s+"Foot").orthonormalized()
	ik(m,[s+"UpperLeg",s+"LowerLeg",s+"Foot"],t,pole)
	var desired := frame.rotated(Vector3.UP,deg_to_rad(toe_angle))
	if m==actors.lumine: desired=desired.rotated(Vector3.RIGHT,deg_to_rad(23. if s=="Left" else 19.))
	rotate_by(m,s+"Foot",(desired*axes(m,s+"Foot").orthonormalized().inverse()).get_rotation_quaternion())

func local(m,v:Vector3) -> Vector3:
	return bone(m,"Hips")+m.global_basis*v

func look(m,goal:Vector3,roll_deg:float,eye_share:=.13):
	var eye := (bone(m,"LeftEye")+bone(m,"RightEye"))*.5
	var dir := (goal-eye).normalized()
	var from := axes(m,"LeftEye").y.normalized()
	var q := Quaternion(from,dir)
	rotate_by(m,"Neck",Quaternion.IDENTITY.slerp(q,.32))
	rotate_by(m,"Head",Quaternion(dir,deg_to_rad(roll_deg))*Quaternion.IDENTITY.slerp(q,.68-eye_share))
	for side in ["LeftEye","RightEye"]:
		var delta := Quaternion(axes(m,side).y.normalized(),dir)
		rotate_by(m,side,delta)
	face_targets[str(m.name)] = goal

func beat(t: float, start: float, peak: float, release: float, end: float) -> float:
	return smoothstep(start,peak,t)*(1.-smoothstep(release,end,t))

func expression(m,t,offset,amount,smile=0.):
	if not m.expression_driver.is_bound(): return
	var phase := fposmod(t-offset,PERIOD)
	var blink := beat(phase,.20,.272,.302,.41)+beat(phase,4.65,4.72,4.748,4.87)+beat(phase,8.19,8.254,8.293,8.398)
	m.expression_driver.apply_weights({"blink":blink,"happy":amount,"relaxed":smile})

func sample(time:float):
	var t := fposmod(time,PERIOD)
	for id in IDS:
		var m=actors[id]
		for index in base[id]:
			m.skeleton.set_bone_pose_rotation(index,base[id][index])
	_lumine(actors.lumine,t)
	_reader(actors.layla,t)
	_toast(actors.kirara,t)
	_floor(actors.yoimiya,t)

func _lumine(m,t):
	var glance := beat(t,1.45,2.45,3.40,4.50)
	var breath := sin(TAU*2.0*t/PERIOD)
	rotate_by(m,"Spine",Quaternion(Vector3.BACK,deg_to_rad(11.))*Quaternion(Vector3.UP,deg_to_rad(4.)))
	rotate_by(m,"Chest",Quaternion(Vector3.UP,deg_to_rad(-4.+2.5*glance))*Quaternion(m.global_basis.x,deg_to_rad(-2.5+1.4*breath)))
	look(m,Vector3(62.97,5.47+.06*breath,57.42+glance*.48),4.5+.9*glance+.6*breath,.10)
	var h:=bone(m,"Hips")
	wrist(m,"Right",h+Vector3(-.244,-.142,-.085),h+Vector3(-.31,.105,-.17),Vector3(-.95,-.121,-.28),Vector3.DOWN)
	wrist(m,"Left",h+Vector3(.132,-.042,.196),h+Vector3(.245,.075,.065),Vector3(-.18,-.22,1.),Vector3.DOWN)
	foot(m,"Left",h+Vector3(.112,4.111-h.y,.438),h+Vector3(.055,.052,.42),10.)
	foot(m,"Right",h+Vector3(-.024,4.107-h.y,.402),h+Vector3(-.052,.055,.49),6.)
	expression(m,t,.33,.18+.20*(1.-glance),.12)

func _reader(m,t):
	var turn := beat(t,2.20,3.10,3.80,5.00)
	var peek := beat(t,7.20,8.20,9.50,10.80)
	var breath := sin(TAU*2.0*t/PERIOD+1.75)
	var h := bone(m,"Hips")
	var b: Basis = m.global_basis
	rotate_by(m,"Chest",Quaternion(b.x,deg_to_rad(1.2*breath+1.0-2.5*peek)))
	art.book.global_position = local(m,Vector3(.014,.21+.014*turn+.004*breath,.285))
	art.book.global_basis = b.rotated(b.x,deg_to_rad(-37.-4.5*turn)).rotated(b.z,deg_to_rad(5.+turn*3.))
	var interest: Vector3 = art.book.to_global(Vector3(.028*sin(TAU*3.0*t/PERIOD),.025,.003))
	var cam_glance := Vector3(62.98,5.44,57.44)
	var look_goal := interest.lerp(h+b*Vector3(-.57,.55,1.),.12+turn*.22).lerp(cam_glance,peek*.82)
	look(m,look_goal,-3.+2.*turn+4.5*peek,.22)
	for side in ["Left","Right"]:
		var s:= 1. if side=="Left" else -1.
		var goal: Vector3 = art.book.to_global(Vector3(s*.124,.004,-.063+(.028*turn if s<0 else 0.)))
		wrist(m,side,goal,local(m,Vector3(s*.245,.006,.09)),art.book.global_basis*Vector3(-s*.36,.085,1.),art.book.global_basis.y)
	foot(m,"Left",h+Vector3(-.157,4.099-h.y,.386),h+Vector3(-.05,.076,.45),30.)
	foot(m,"Right",h+Vector3(-.105,4.19-h.y,.499),h+Vector3(-.224,.057,.43),25.)
	expression(m,t,2.69,.04+.18*peek,.10+.12*peek)

func _toast(m,t):
	var raise := beat(t,.8,2.0,3.1,4.6)+.52*beat(t,7.6,8.7,9.4,10.8)
	var shift := sin(TAU*1.0*t/PERIOD+1.2)
	var b:Basis = m.global_basis
	rotate_by(m,"Spine",Quaternion(b.z,deg_to_rad(2.2*shift)))
	rotate_by(m,"Chest",Quaternion(b.z,deg_to_rad(3.5+1.8*shift))*Quaternion(b.x,deg_to_rad(4.5+1.6*raise)))
	look(m,Vector3(63.,5.42+raise*.08,57.56+shift*.32),-4.5-3.2*raise+1.5*shift,.14)
	var h := bone(m,"Hips")
	var point := local(m,Vector3(.185-.025*raise,.192+.105*raise,.19+.044*raise))
	wrist(m,"Left",point,h+b*Vector3(.25,-.02,.077),b*Vector3(-.24,.56,.71),-b.x)
	art.cup.global_basis = b.rotated(Vector3.UP,deg_to_rad(33.)).rotated(b.x,-.045*raise)
	art.cup.global_position = bone(m,"LeftHand")+b*Vector3(-.076,.044,.041)
	wrist(m,"Right",h+b*Vector3(-.238-.035*raise,-.045+.035*raise,.072-.020*raise),h+b*Vector3(-.30,.08,-.05),b*Vector3(-.12-.14*raise,-.94,.26+.10*raise),b.x)
	for entry: Dictionary in kirara_tails:
		var seg: int = entry.seg
		var wave := sin(TAU*2.0*t/PERIOD - float(seg)*0.48 + float(entry.phase))
		var amp := 4.0 + float(seg) * 1.15
		rotate_by(m,str(entry.name),Quaternion(b.y,deg_to_rad(wave*amp))*Quaternion(b.x,deg_to_rad(wave*amp*0.35)))
	expression(m,t,1.5,.24+.58*raise,.14)

func _floor(m,t):
	var nod := beat(t,5.8,6.9,7.9,9.3)
	var breath := sin(TAU*2.0*t/PERIOD+3.1)
	var foot_sway := sin(TAU*2.0*t/PERIOD)
	var h := bone(m,"Hips")
	var b:Basis = m.global_basis
	rotate_by(m,"Chest",Quaternion(b.z,deg_to_rad(3.8*nod+1.2*breath))*Quaternion(b.x,deg_to_rad(-4.+1.4*breath+4.8*nod)))
	look(m,Vector3(63.0,5.60-nod*.55,57.64+nod*.65),5.5-7.5*nod+1.2*breath,.11)
	foot(m,"Left",h+Vector3(-.313,4.118-h.y,.109),h+b*Vector3(.12,.48,.21),8.+3.5*foot_sway)
	foot(m,"Right",h+Vector3(-.426,4.118-h.y,-.039),h+b*Vector3(-.13,.55,.2),-3.-3.5*foot_sway)
	var a := bone(m,"RightLowerLeg")
	var c := bone(m,"LeftLowerLeg")
	wrist(m,"Right",a+b*Vector3(.052,.080,.074),h+b*Vector3(-.235,.185,.175),b*Vector3(.95,-.20,.06),Vector3.DOWN)
	wrist(m,"Left",c+b*Vector3(-.050,.048,.080),h+b*Vector3(.225,.170,.185),b*Vector3(-.93,-.12,.18),-b.z)
	expression(m,t,3.5,.06+.14*nod,0.)
