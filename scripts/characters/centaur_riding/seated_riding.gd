extends Node3D
## Lumine, seated on Amber. The saddle supplies the only rider translation.
## Canonical seated motion for idle, walk, gallop and jump. The two palm anchors follow Amber.
const MODEL := preload("res://assets/characters/roster/lumine/lumine.vrm")
const RIG := preload("res://scripts/characters/humanoid_rig.gd")
const SADDLE_BONE := &"Spine1_03"
const SEAT_OFFSET := Vector3(0.0, 0.133, -0.091)
const SIDES := ["Left", "Right"]
# (cushion shift, torso pitch degrees, heel tuck) at normalized pose phases.
const IDLE := [Vector3(0, 10.5, 0), Vector3(.002, 11.4, 0), Vector3(.004, 12.3, 0), Vector3(.002, 11.4, 0), Vector3(0, 10.5, 0)]
const WALK := [Vector3(-.001, 12.0, 0), Vector3(.004, 14.4, .006), Vector3(0, 12.1, .002), Vector3(.0035, 14.2, .006), Vector3(-.001, 12.0, 0)]
const RUN := [Vector3(-.004, 13.8, .004), Vector3(.006, 13.5, .018), Vector3(.008, 11.6, .024), Vector3(-.002, 16.5, .013), Vector3(-.004, 17.5, .004)]
const JUMP_TIMES := [0.0, .16, .31, .58, .83, 1.04, 1.26]
const JUMP := [Vector3(0, 10.5, 0), Vector3(-.009, 14.5, .009), Vector3(.002, 16.0, .024), Vector3(.004, 14.2, .034), Vector3(-.004, 16.6, .020), Vector3(-.009, 15.2, .008), Vector3(0, 10.5, 0)]
var model: Node3D
var skeleton: Skeleton3D
var rider_skel: Skeleton3D
var amber: Skeleton3D
var horse: Skeleton3D
var horse_skel: Skeleton3D
var saddle_index := -1
var pelvis_index := -1
var body_spine := -1
var body_chest := -1
var gait_clearance := 0.0
var amber_chest := -1
var saddle_frame := Transform3D.IDENTITY
var saddle_world := Vector3.ZERO
var seat_world := Vector3.ZERO
var pose: Vector3
var skirt_float := 0.0
var head_relief := 0.0
var ready_rider := false
var palm_targets := PackedVector3Array()
var palm_actuals := PackedVector3Array()
var knee_world := PackedVector3Array()
var boot_world := PackedVector3Array()
var elbow_world := PackedVector3Array()
var rig = RIG.new()
var rest_saddle_inverse := Quaternion.IDENTITY
var arm_data: Array[Dictionary] = []
var leg_data: Array[Dictionary] = []

func configure(amber_skeleton: Skeleton3D, horse_skeleton: Skeleton3D) -> bool:
	if ready_rider:
		return amber == amber_skeleton and horse == horse_skeleton
	if amber_skeleton == null or horse_skeleton == null:
		return false
	amber=amber_skeleton
	horse=horse_skeleton
	horse_skel=horse
	saddle_index=horse.find_bone(SADDLE_BONE)
	if saddle_index < 0:
		return false
	rest_saddle_inverse=horse.get_bone_global_rest(saddle_index).basis.orthonormalized().get_rotation_quaternion().inverse()
	model=MODEL.instantiate() as Node3D
	model.name="LumineRider"
	add_child(model)
	skeleton=model.find_child("GeneralSkeleton",true,false) as Skeleton3D
	rider_skel=skeleton
	if skeleton==null or not rig.setup(skeleton):
		return false
	for player: AnimationPlayer in model.find_children("*","AnimationPlayer",true,false):
		player.stop()
	skeleton.reset_bone_poses()
	pelvis_index=skeleton.find_bone(&"Hips")
	body_spine=skeleton.find_bone(&"Spine")
	body_chest=skeleton.find_bone(&"Chest")
	amber_chest=amber.find_bone(&"Chest")
	if mini(mini(pelvis_index,body_spine),mini(body_chest,amber_chest))<0:
		return false
	for side: String in SIDES:
		var arm := _chain(side+"UpperArm",side+"LowerArm",side+"Hand")
		var leg := _chain(side+"UpperLeg",side+"LowerLeg",side+"Foot")
		if arm.is_empty() or leg.is_empty():
			return false
		var middle:=skeleton.find_bone(side+"MiddleProximal")
		var index:=skeleton.find_bone(side+"IndexProximal")
		var clav:=skeleton.find_bone(side+"Shoulder")
		if middle<0 or index<0 or clav<0:
			return false
		var hand_rest:=skeleton.get_bone_global_rest(arm.end)
		var palm:=skeleton.get_bone_global_rest(middle).origin-hand_rest.origin
		arm["palm_axis"]=palm.normalized()
		arm["rest_palm_ref"]=(skeleton.get_bone_global_rest(index).origin-skeleton.get_bone_global_rest(middle).origin).normalized()
		arm["palm_local"]=hand_rest.basis.inverse()*(palm*.72)
		arm["clav"]=clav
		arm_data.append(arm)
		leg_data.append(leg)
	palm_targets.resize(2);palm_actuals.resize(2)
	knee_world.resize(2);boot_world.resize(2);elbow_world.resize(2)
	ready_rider=true
	sample(0,0,0)
	return true

func _chain(a: String,b: String,c: String) -> Dictionary:
	var i:=skeleton.find_bone(a)
	var j:=skeleton.find_bone(b)
	var k:=skeleton.find_bone(c)
	if mini(mini(i,j),k)<0:
		return {}
	var u:=skeleton.get_bone_global_rest(j).origin-skeleton.get_bone_global_rest(i).origin
	var v:=skeleton.get_bone_global_rest(k).origin-skeleton.get_bone_global_rest(j).origin
	return {"upper":i,"lower":j,"end":k,"v0":u,"v1":v,"l0":u.length(),"l1":v.length()}

func _keys(keys: Array, t: float) -> Vector3:
	var a:=clampf(t,0,1)*float(keys.size()-1)
	var i:=mini(floori(a),keys.size()-2)
	return Vector3(keys[i]).lerp(Vector3(keys[i+1]), smoothstep(0,1,a-float(i)))

func _jump(t: float) -> Vector3:
	for i in JUMP.size()-1:
		if t <= JUMP_TIMES[i+1]:
			return JUMP[i].lerp(JUMP[i+1],smoothstep(JUMP_TIMES[i],JUMP_TIMES[i+1],t))
	return JUMP[-1]

func sample(gait: int, phase_seconds: float, dt: float) -> void:
	if not ready_rider:
		return
	var authored:=Vector3.ZERO
	skirt_float=0.0 if gait!=3 else smoothstep(.24,.52,phase_seconds)*(1.0-smoothstep(.68,.98,phase_seconds))
	head_relief=0.0 if gait!=3 else smoothstep(.52,.74,phase_seconds)*(1.0-smoothstep(.83,1.02,phase_seconds))
	match gait:
		1: authored=_keys(WALK,fposmod(phase_seconds,1.3666667)/1.3666667)
		2: authored=_keys(RUN,fposmod(phase_seconds,.6666667)/.6666667)
		3: authored=_jump(phase_seconds)
		_: authored=_keys(IDLE,fposmod(phase_seconds,2.6)/2.6)
	# Component follow avoids popping between differently pitched authored loops.
	pose=authored if dt<=0 else pose.lerp(authored,1-exp(-maxf(dt,0)*24.0))
	var mb:=horse.get_bone_global_pose(saddle_index)
	var world_horse:=horse.global_basis.orthonormalized()
	var saddle_delta:=(mb.basis.orthonormalized().get_rotation_quaternion()*rest_saddle_inverse).normalized()
	# Keep yaw and saddle translation. Damp roll/pitch (not rider world translation).
	var ypr:=Basis(saddle_delta).get_euler()
	ypr.x=clampf(ypr.x*.66,-.40,.40)
	ypr.z=clampf(ypr.z*.65,-.16,.16)
	saddle_frame=Transform3D(world_horse*Basis.from_euler(ypr),horse.to_global(mb.origin))
	saddle_world=saddle_frame.origin
	seat_world=saddle_frame*Vector3(SEAT_OFFSET.x,SEAT_OFFSET.y+pose.x,SEAT_OFFSET.z)
	var mount_basis:=saddle_frame.basis
	skeleton.reset_bone_poses()
	var pel:=skeleton.get_bone_global_rest(pelvis_index).origin
	global_transform=Transform3D(mount_basis,seat_world-mount_basis*pel)
	# Apply lean to the chest rather than sliding the hips across the back.
	_local_pitch("Hips",1.0)
	_local_pitch("Spine",pose.y*.62-2.6)
	_local_pitch("Chest",pose.y*.38-1.1)
	_local_pitch("Neck",-pose.y*.63-3.0-5.0*head_relief)
	_local_pitch("Head",-pose.y*.06)
	var extras := 1.0 if gait == 2 else 0.0
	gait_clearance = extras if dt <= 0 else move_toward(gait_clearance,extras,dt*16.0)

	# Amber is driven only by her original solo locomotion blend.
	_hug_balance()
	_dress()
	for j in 2:
		_legs(j,pel)
	for j in 2:
		_arms(j)
	skeleton.force_update_all_bone_transforms()

func _local_pitch(label: String, degrees: float) -> void:
	var i:=skeleton.find_bone(label)
	if i<0:
		return
	var p:=skeleton.get_bone_parent(i)
	var rq:=skeleton.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion()
	var pw:=Quaternion.IDENTITY if p<0 else skeleton.get_bone_global_pose(p).basis.orthonormalized().get_rotation_quaternion()
	var q:=Quaternion(pw.inverse()*Vector3.RIGHT,deg_to_rad(degrees))
	skeleton.set_bone_pose_rotation(i,(q*rq).normalized())
	skeleton.force_update_all_bone_transforms()

func _dress() -> void:
	# Ride-only poses on the existing cloth bones. Rear hem lies over the croup;
	# the two front sides follow the outward thigh lines instead of digging in.
	var pitch := [-28.0,-19.0,-9.0,11.0,35.0,51.0,35.0,11.0,-9.0,-19.0]
	var spread := [0.0,20.0,23.0,27.0,20.0,0.0,-20.0,-27.0,-23.0,-20.0]
	for j in 10:
		var i:=skeleton.find_bone("Q_0_"+str(j))
		if i<0:
			continue
		var rp:=skeleton.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion()
		var p:=skeleton.get_bone_parent(i)
		var par:=skeleton.get_bone_global_pose(p).basis.orthonormalized().get_rotation_quaternion()
		var add:=Quaternion(Vector3.BACK,deg_to_rad(spread[j]))*Quaternion(Vector3.RIGHT,deg_to_rad(pitch[j]+pose.z*70.0+skirt_float*(12.0 if j==5 else (9.0 if j in [4,6] else 0.0))))
		skeleton.set_bone_pose_rotation(i,(par.inverse()*add*par*rp).normalized())
	skeleton.force_update_all_bone_transforms()
	# Shape the lower rear folds back down; a single root angle makes the
	# petticoat read like a rigid shelf instead of cloth falling off the rump.
	for j in [4,5,6]:
		for row in [2,4]:
			var k:=skeleton.find_bone("Q_"+str(row)+"_"+str(j))
			if k<0:
				continue
			var p:=skeleton.get_bone_parent(k)
			var qb:=skeleton.get_bone_global_pose(p).basis.orthonormalized().get_rotation_quaternion()
			var r:=skeleton.get_bone_rest(k).basis.get_rotation_quaternion()
			var curl:=(-21.0 if row==2 else -12.0) if j==5 else (-13.0 if row==2 else -8.0)
			skeleton.set_bone_pose_rotation(k,(Quaternion(qb.inverse()*Vector3.RIGHT,deg_to_rad(curl+skirt_float*(4.0 if j==5 else 3.0)))*r).normalized())
			skeleton.force_update_all_bone_transforms()

func _legs(j: int,pel: Vector3) -> void:
	var sign_x:=1.0 if j==0 else -1.0
	var ch:=leg_data[j]
	var a:=skeleton.get_bone_global_pose(ch.upper).origin
	var end:=pel+Vector3(sign_x*.255,-.638+pose.z,-.087-.29*pose.z)
	var pole:=a+Vector3(sign_x*.24,-.15,.60)
	_solve(ch,end,pole,Vector3.BACK,Vector3.BACK,false)
	# Boots stay in riding pitch rather than inheriting abrupt tibia twist.
	var boot_basis:=Basis(Vector3.UP,sign_x*deg_to_rad(9))*Basis(Vector3.RIGHT,deg_to_rad(11))
	_global_basis(ch.end,boot_basis*skeleton.get_bone_global_rest(ch.end).basis)
	knee_world[j]=skeleton.to_global(skeleton.get_bone_global_pose(ch.lower).origin)
	boot_world[j]=skeleton.to_global(skeleton.get_bone_global_pose(ch.end).origin)

# Rider overlay only. Amber's source clip remains authoritative and is
# never overwritten by the passenger.
func _hug_balance() -> void:
	# The horse rolls independently of Amber's upper body. When their shoulders
	# drift laterally, let Lumine counterbalance from her spine rather than
	# forcing her inside forearm through Amber's moving shoulder cap.
	var c := skeleton.get_bone_global_pose(body_chest).origin
	var target := amber.get_bone_global_pose(amber_chest).origin
	var world_frame := amber.global_basis.orthonormalized()
	var offset := skeleton.to_global(c)-amber.to_global(target)
	var drift := offset.dot(world_frame.x)
	var roll := signf(drift) * minf(.182, maxf(0.0, absf(drift)-.012)*4.0) * smoothstep(.015,.045,absf(drift))
	# During the rearward part of a stride there isn't room to go around
	# the shoulder with a straight arm. Follow the stride at the ribcage.
	var lag := -offset.dot(world_frame.z)
	var pitch := minf(.195, maxf(0.0,lag-.212)*3.65) * smoothstep(.218,.245,lag)
	if absf(roll)+pitch < .0001:
		return
	var local_frame := skeleton.global_basis.orthonormalized().inverse()*world_frame
	var balance := Basis(local_frame.z.normalized(),roll)*Basis(local_frame.x.normalized(),pitch)
	_global_basis(body_spine,balance*skeleton.get_bone_global_pose(body_spine).basis.orthonormalized())
	# Keep her gaze level as the ribs incline. Correct the neck separately
	# so the face doesn't follow the shoulders into Amber's loose hair.
	if pitch > .0001:
		var axis := local_frame.x.normalized()
		for part in [["Neck", 1.17],["Head", .22]]:
			var idx := skeleton.find_bone(part[0])
			if idx >= 0:
				var level := Basis(axis,-pitch*float(part[1]))
				_global_basis(idx,level*skeleton.get_bone_global_pose(idx).basis.orthonormalized())


# An elbow is not a free point. Place it on the wrist sphere, clip to
# the clavicle/upper-arm reach shell, then solve the collar for that bend.
# Neither forearm nor upper arm is stretched or translated.
func _underarm_reach(ch: Dictionary, wrist: Vector3, near_elbow: Vector3, open: Vector3) -> Vector3:
	var ci: int=ch.clav
	var clav := skeleton.get_bone_global_pose(ci)
	var sh := skeleton.get_bone_global_pose(ch.upper).origin
	var center := clav.origin
	var c := sh.distance_to(center)
	var upper: float = ch.l0
	var lower: float = ch.l1
	var to_c := center-wrist
	var dist := to_c.length()
	var axis := to_c.normalized()
	var want := (near_elbow-wrist).normalized()
	var side := want.slide(axis).normalized()
	if side.length_squared()<.0001: side=open.slide(axis).normalized()
	var dc := clampf((wrist+want*lower).distance_to(center),absf(upper-c)+.003,upper+c-.003)
	var u := clampf((dist*dist+lower*lower-dc*dc)/(2.0*maxf(.001,dist*lower)),-1.0,1.0)
	var el := wrist+lower*(axis*u+side*sqrt(maxf(0.0,1-u*u)))
	var qe := el-center
	var d := qe.length()
	var line := qe.normalized()
	var off := open.slide(line).normalized()
	var v := clampf((d*d+c*c-upper*upper)/(2.0*maxf(d*c,.001)),-1.0,1.0)
	var shoulder_dir := line*v+off*sqrt(maxf(0.,1-v*v))
	_global_basis(ci,Basis(Quaternion((sh-center).normalized(),shoulder_dir.normalized()))*clav.basis.orthonormalized())
	return el

func _arms(j: int) -> void:
	var side: float = 1.0 if j == 0 else -1.0
	var ch := arm_data[j]
	# The garment frame follows Amber's animated torso, not the mount's yaw.
	var anchor := amber.get_bone_global_pose(amber_chest)
	var rest_basis := amber.get_bone_global_rest(amber_chest).basis.orthonormalized()
	var frame := (amber.global_basis * anchor.basis.orthonormalized() * rest_basis.inverse()).orthonormalized()
	var across := frame.x * side
	var fore := frame.z
	var up := frame.y
	var origin := amber.to_global(anchor.origin)
	# Stagger the two hand layers to clear both the garment trim and each other.
	var contact := origin + across * .063 + fore * (.084 if j == 0 else .074) + up * (.047 if j == 0 else -.003)
	palm_targets[j] = contact
	var local_frame := skeleton.global_basis.orthonormalized().inverse()
	# Roll the independent clavicle forward. This keeps the saddle and the
	# head in their approved poses, without stretching either arm segment.
	var open := (local_frame * (across*.45 + fore*.64 - up*.60)).normalized()
	var toward := (-across*.94 + fore*.44 + up*(.24 if j==0 else .03)).normalized()
	var thumb_side := (up + fore*.15).normalized()
	var hb := _frame(local_frame*toward,local_frame*thumb_side) * _frame(ch.palm_axis,ch.rest_palm_ref).inverse() * skeleton.get_bone_global_rest(ch.end).basis
	var wrist := skeleton.to_local(contact)-hb*Vector3(ch.palm_local)
	var gate := skeleton.to_local(origin + across*(.111 if j == 0 else .130) - up*(.048 if j == 0 else .055) - fore*.129)
	var pole := _underarm_reach(ch,wrist,gate,open)
	_solve(ch,wrist,pole,Vector3.UP,Vector3.UP,true)
	# Left sleeve seam passes very close to the upper arm during a gallop.
	# Roll its upper segment without changing elbow position, wrist or hand.
	if j == 0 and gait_clearance > .0001:
		var upper_pose := skeleton.get_bone_global_pose(ch.upper)
		var lower_pose := skeleton.get_bone_global_pose(ch.lower)
		var twist_axis := (lower_pose.origin-upper_pose.origin).normalized()
		_global_basis(ch.upper,Basis(twist_axis,deg_to_rad(-16.0*gait_clearance))*upper_pose.basis.orthonormalized())
		_global_basis(ch.lower,lower_pose.basis.orthonormalized())
	_global_basis(ch.end,hb)
	_curl(j, hb, local_frame * (-fore))
	elbow_world[j]=skeleton.to_global(skeleton.get_bone_global_pose(ch.lower).origin)
	palm_actuals[j]=skeleton.to_global(skeleton.get_bone_global_pose(ch.end)*Vector3(ch.palm_local))


func _frame(axis: Vector3, hint: Vector3) -> Basis:
	var x:=axis.normalized()
	var y:=hint.slide(x).normalized()
	if y.length_squared()<.02:
		y=Vector3.RIGHT.slide(x).normalized() if absf(x.x)<.8 else Vector3.UP.slide(x).normalized()
	return Basis(x,y,x.cross(y).normalized()).orthonormalized()

func _segment(i: int,rest_vector: Vector3,rest_up: Vector3,axis: Vector3,hint: Vector3) -> void:
	var target:=_frame(axis,hint)*_frame(rest_vector,rest_up).inverse()*skeleton.get_bone_global_rest(i).basis
	_global_basis(i,target)

func _global_basis(i: int,b: Basis) -> void:
	var p:=skeleton.get_bone_parent(i)
	var base:=Basis.IDENTITY if p<0 else skeleton.get_bone_global_pose(p).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(i,(base.inverse()*b).orthonormalized().get_rotation_quaternion())
	skeleton.force_update_all_bone_transforms()

func _solve(ch: Dictionary,t: Vector3,pole: Vector3,r0: Vector3,r1: Vector3, is_arm: bool) -> void:
	var a:=skeleton.get_bone_global_pose(ch.upper).origin
	var line:=t-a
	var dir:=line.normalized() if line.length_squared()>1.e-7 else Vector3.DOWN
	var upper:float=ch.l0
	var lower:float=ch.l1
	var d:=clampf(line.length(),absf(upper-lower)+.008,upper+lower-.006)
	var goal:=a+dir*d
	var bend:=(pole-a).slide(dir).normalized()
	if bend.length_squared()<.02:
		bend=Vector3.FORWARD.slide(dir).normalized()
	var on_axis:=(upper*upper-lower*lower+d*d)/(2*d)
	var joint:=a+dir*on_axis+bend*sqrt(maxf(upper*upper-on_axis*on_axis,0))
	var hint0:=Vector3.UP if is_arm else Vector3.BACK
	var hint1:=Vector3.UP if is_arm else Vector3.BACK
	# The outward knee pole chooses the geometric bend; boot orientation is set separately.
	_segment(ch.upper,ch.v0,r0,joint-a,hint0)
	var b:=skeleton.get_bone_global_pose(ch.lower).origin
	_segment(ch.lower,ch.v1,r1,goal-b,hint1)

func _curl(j: int,hb: Basis,palm_in: Vector3) -> void:
	var side: String=SIDES[j]
	var forward:Vector3=hb*(skeleton.get_bone_global_rest(arm_data[j].end).basis.inverse()*Vector3(arm_data[j].palm_axis))
	var axis:=forward.cross(palm_in).normalized()
	for digit in ["Index","Middle","Ring","Little"]:
		for k in 3:
			var i:=skeleton.find_bone(side+digit+["Proximal","Intermediate","Distal"][k])
			if i<0:
				continue
			var p:=skeleton.get_bone_parent(i)
			var pb:=skeleton.get_bone_global_pose(p).basis.orthonormalized()
			var q:=Quaternion(pb.inverse()*axis,[.035,.09,.055][k])
			skeleton.set_bone_pose_rotation(i,(q*skeleton.get_bone_rest(i).basis.get_rotation_quaternion()).normalized())
			skeleton.force_update_all_bone_transforms()

func diagnostics() -> Dictionary:
	return {"seat":seat_world,"saddle":saddle_world,"hands":palm_actuals,"targets":palm_targets,"knees":knee_world,"boots":boot_world,"elbows":elbow_world}
