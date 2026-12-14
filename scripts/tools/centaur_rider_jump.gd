extends RefCounted
## Authored, self-contained jumping pose. Coordinates in metres, +Z forward.
## Each planted hoof stays at its own take-off / landing point, not at the body origin.
const DURATION := 1.26
const TRAVEL := .29
var sk: Skeleton3D
var body: Node3D
var base_pos := Vector3.ZERO
var base_rot := Vector3.ZERO
var points := []
var bind := {}
var base_bone_positions := {}
var legs := []
var floor0 := []
var good := false
func _idx(k:String) -> int:
	for i in sk.get_bone_count():
		if str(sk.get_bone_name(i)).begins_with(k):return i
	return -1
func _wp(i:int)->Vector3:return sk.to_global(sk.get_bone_global_pose(i).origin)
func start(s:Skeleton3D,h:Node3D)->void:
	sk=s;body=h;base_pos=h.position;base_rot=h.rotation;bind.clear();legs.clear();points.clear();floor0.clear()
	for i in sk.get_bone_count():
		bind[i]=sk.get_bone_pose_rotation(i);base_bone_positions[i]=sk.get_bone_pose_position(i)
	for side in ["Left","Right"]:
		for rear in [false,true]:
			var a:=_idx(side+("Leg_" if rear else "Arm_"))
			var b:=_idx(side+("Foot_" if rear else "ForeArm_"))
			var c:=_idx(side+("FootHoof_Tip_" if rear else "FingerBaseTip_"))
			var extra:=_idx(side+("UpLeg_" if rear else "Hand_"))
			if mini(mini(a,b),mini(c,extra))<0:return
			legs.append([a,b,c,extra,rear])
			points.append(_wp(c))
			floor0.append(_wp(c).y)
	good=true
# Smooth cubic interpolation. The velocity at an interior key is the shared centered
# tangent unless this is a turning point/plateau; monotone limiter avoids ground overshoot.
func _curve(t:float,keys:Array)->float:
	if t<=keys[0][0]:return float(keys[0][1])
	for i in range(keys.size()-1):
		var a:Vector2=keys[i];var b:Vector2=keys[i+1]
		if t>b.x:continue
		var dt:=b.x-a.x;var q:float=clampf((t-a.x)/dt,0,1);var slope:float=(b.y-a.y)/dt
		var m0:=0.;var m1:=0.
		if i>0:
			var prev:Vector2=keys[i-1];var k:float=(a.y-prev.y)/(a.x-prev.x)
			if k*slope>0:m0=signf(slope)*minf(absf((k+slope)*.5),2.*minf(absf(k),absf(slope)))
		if i+2<keys.size():
			var nex:Vector2=keys[i+2];var k:float=(nex.y-b.y)/(nex.x-b.x)
			if k*slope>0:m1=signf(slope)*minf(absf((k+slope)*.5),2.*minf(absf(k),absf(slope)))
		return (2*q*q*q-3*q*q+1)*a.y+(q*q*q-2*q*q+q)*dt*m0+(-2*q*q*q+3*q*q)*b.y+(q*q*q-q*q)*dt*m1
	return float(keys[-1][1])
func _direct(i:int,dir:Vector3,target:Vector3)->void:
	if dir.length_squared()<1e-9 or target.length_squared()<1e-9:return
	var w:=sk.get_bone_global_pose(i).basis.orthonormalized().get_rotation_quaternion()
	var par:=sk.get_bone_parent(i)
	var parent_rot:=Quaternion.IDENTITY if par<0 else sk.get_bone_global_pose(par).basis.orthonormalized().get_rotation_quaternion()
	var localq:Quaternion=(parent_rot.inverse()*Quaternion(dir.normalized(),target.normalized())*w).normalized()
	sk.set_bone_pose_rotation(i,localq)
func _rotate_world(i:int,degrees:float)->void:
	var q:=sk.get_bone_global_pose(i).basis.orthonormalized().get_rotation_quaternion()
	var par:=sk.get_bone_parent(i);var pr:=sk.get_bone_global_pose(par).basis.orthonormalized().get_rotation_quaternion()
	var ax:=sk.global_basis.orthonormalized().inverse()*Vector3.RIGHT
	sk.set_bone_pose_rotation(i,(pr.inverse()*Quaternion(ax,deg_to_rad(degrees))*q).normalized())
func _ik(a:int,b:int,c:int,toe:Vector3,rear:bool)->void:
	var x:=sk.get_bone_global_pose(a).origin;var y:=sk.get_bone_global_pose(b).origin;var z:=sk.get_bone_global_pose(c).origin
	var goal:=sk.to_local(toe);var d:Vector3=(goal-x).normalized();var l1:=x.distance_to(y);var l2:=y.distance_to(z)
	var l:=clampf(goal.distance_to(x),absf(l1-l2)+.001,l1+l2-.001)
	var proj:float=(l1*l1+l*l-l2*l2)/(2*l)
	var flat:Vector3=(sk.global_basis.orthonormalized().inverse()*(Vector3.FORWARD if rear else Vector3.BACK)).slide(d).normalized()
	# Preserve the natural small outward / inward pole as the legs unfold.
	var pole:Vector3=(y-x).slide(d)
	if pole.length_squared()>0.002 and pole.normalized().dot(flat)>.20:flat=flat.lerp(pole.normalized(),.12).normalized()
	var mid:=x+d*proj+flat*sqrt(maxf(0.,l1*l1-proj*proj))
	_direct(a,y-x,mid-x)
	y=sk.get_bone_global_pose(b).origin;z=sk.get_bone_global_pose(c).origin
	_direct(b,z-y,x+d*l-y)
func pose(t:float)->void:
	if not good:return
	t=clampf(t,0,DURATION)
	for i in bind:
		sk.set_bone_pose_rotation(i,bind[i]);sk.set_bone_pose_position(i,base_bone_positions[i])
	var y:=_curve(t,[Vector2(0,0),Vector2(.18,-.062),Vector2(.295,.018),Vector2(.55,.29),Vector2(.81,.064),Vector2(.975,-.061),Vector2(1.20,0),Vector2(DURATION,0)])
	var z:=TRAVEL*_curve(t,[Vector2(0,0),Vector2(.18,-.025),Vector2(.32,.095),Vector2(.78,.77),Vector2(.99,.99),Vector2(1.17,1),Vector2(DURATION,1)])
	var pitch:=_curve(t,[Vector2(0,0),Vector2(.18,3.1),Vector2(.33,-7.0),Vector2(.51,-3.8),Vector2(.79,7.0),Vector2(.94,3.),Vector2(1.19,0),Vector2(DURATION,0)])
	body.position=base_pos+Vector3(0,y,z);body.rotation=base_rot+Vector3(deg_to_rad(pitch),0,0)
	for j in legs.size():
		var data:Array=legs[j];var rear:bool=data[4]
		# Lead forefoot and diagonal hindfoot vary by 18 ms; the four feet do not leave as one bar.
		var u:=clampf(t+(0.009 if j in [0,3] else -.009),0,DURATION)
		var fy:float;var forward:float;var extra:float
		if rear:
			fy=_curve(u,[Vector2(0,0),Vector2(.325,0),Vector2(.405,.068),Vector2(.57,.325),Vector2(.69,.355),Vector2(.84,.19),Vector2(1.00,0),Vector2(DURATION,0)])
			forward=_curve(u,[Vector2(0,0),Vector2(.325,0),Vector2(.455,-.028),Vector2(.60,.085),Vector2(.77,.24),Vector2(.99,TRAVEL),Vector2(DURATION,TRAVEL)])
			extra=_curve(u,[Vector2(0,0),Vector2(.18,-7),Vector2(.35,9),Vector2(.62,-15),Vector2(.84,-7),Vector2(1,0),Vector2(DURATION,0)])
		else:
			fy=_curve(u,[Vector2(0,0),Vector2(.215,0),Vector2(.315,.10),Vector2(.49,.38),Vector2(.60,.395),Vector2(.725,.20),Vector2(.862,0),Vector2(DURATION,0)])
			forward=_curve(u,[Vector2(0,0),Vector2(.215,0),Vector2(.355,.045),Vector2(.51,.05),Vector2(.67,.20),Vector2(.825,TRAVEL),Vector2(DURATION,TRAVEL)])
			extra=_curve(u,[Vector2(0,0),Vector2(.23,0),Vector2(.50,24),Vector2(.67,14),Vector2(.81,-4),Vector2(.90,0),Vector2(DURATION,0)])
		_rotate_world(int(data[3]),extra)
		var target:Vector3=points[j]+Vector3(0,fy,forward)
		_ik(data[0],data[1],data[2],target,rear)
	var mixw:=smoothstep(0.,.080,t)*(1.-smoothstep(1.13,DURATION,t))
	if mixw<.99999:
		for i in bind:sk.set_bone_pose_rotation(i,Quaternion(bind[i]).slerp(sk.get_bone_pose_rotation(i),mixw))
	sk.force_update_all_bone_transforms()
func finish()->void:
	if not good:return
	body.position=base_pos+Vector3(0,0,TRAVEL);body.rotation=base_rot
	for i in bind:
		sk.set_bone_pose_rotation(i,bind[i]);sk.set_bone_pose_position(i,base_bone_positions[i])
	sk.force_update_all_bone_transforms()
	good=false
