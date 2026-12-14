extends "res://scripts/characters/centaur_riding/seated_riding.gd"
## Reusable two-character action, with one writer (Lumine) and two read-only
## anchors (Amber and horse). Parent/game controller owns horse locomotion.
signal boarding_changed(state: int)
signal grounded_at(root_transform: Transform3D)
enum Stage { RIDING, DISMOUNTING, GROUND, MOUNTING }
const MOUNT_SECONDS := 1.84
const DISMOUNT_SECONDS := 1.54
const IDLE_CLIP := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
var stage: int = Stage.RIDING
var elapsed := 0.
var ground_height := 0.
var stage_origin := Vector3.ZERO
var stage_basis := Basis.IDENTITY
var idle_clock := 0.
var idle_tracks: Dictionary = {}
var progress := 0.
var actual_ankles := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var actual_palms := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
# Staging coordinates are in metres: +X anatomical left, +Z forward,
# y above ground. Keyed endpoints below are ankle/wrist paths, not mesh pivots.
const UP_T := [0.,.14,.28,.40,.49,.58,.68,.78,.90,1.]
const UP_H := [Vector3(.48,.890,-.055),Vector3(.465,.875,-.044),Vector3(.415,.765,-.050),Vector3(.335,.810,-.061),Vector3(.235,.900,-.067),Vector3(.143,.920,-.070),Vector3(.074,.920,-.035),Vector3(.025,.910,-.012),Vector3(.001,.910,0),Vector3.ZERO]
const UP_L := [Vector3(.540,.081,.031),Vector3(.540,.081,.031),Vector3(.540,.081,.031),Vector3(.540,.081,.031),Vector3(.514,.107,.041),Vector3(.400,.238,.031),Vector3(.311,.350,.001),Vector3(.270,.364,-.049),Vector3(.254,.289,-.092),Vector3(.254,.283,-.114)]
const UP_R := [Vector3(.409,.081,-.108),Vector3(.409,.081,-.108),Vector3(.398,.106,-.129),Vector3(.389,.262,-.223),Vector3(.356,.540,-.309),Vector3(.251,.865,-.352),Vector3(-.023,1.084,-.305),Vector3(-.259,.750,-.184),Vector3(-.277,.375,-.136),Vector3(-.253,.283,-.132)]
const UP_ANGLES := [Vector3(-54,0,0),Vector3(-55,7,-2),Vector3(-53,23,-6),Vector3(-48,32,-10),Vector3(-38,40,-13),Vector3(-25,45,-15),Vector3(-13,38,-12),Vector3(-4,12,-6),Vector3(0,8,0),Vector3.ZERO]
const DOWN_T := [0.,.12,.23,.34,.47,.57,.68,.76,.86,1.]
const DOWN_H := [Vector3.ZERO,Vector3(.008,.926,-.014),Vector3(.045,.919,-.044),Vector3(.097,.922,-.074),Vector3(.193,.890,-.086),Vector3(.279,.850,-.083),Vector3(.358,.777,-.075),Vector3(.407,.735,-.070),Vector3(.457,.796,-.055),Vector3(.480,.890,-.055)]
const DOWN_L := [Vector3(.254,.283,-.114),Vector3(.260,.302,-.109),Vector3(.275,.337,-.090),Vector3(.312,.363,-.057),Vector3(.393,.247,-.016),Vector3(.507,.130,.020),Vector3(.540,.081,.031),Vector3(.540,.081,.031),Vector3(.540,.081,.031),Vector3(.540,.081,.031)]
const DOWN_R := [Vector3(-.253,.283,-.132),Vector3(-.260,.325,-.140),Vector3(-.292,.572,-.242),Vector3(-.194,.887,-.301),Vector3(.007,1.095,-.325),Vector3(.256,.777,-.346),Vector3(.378,.490,-.279),Vector3(.403,.266,-.213),Vector3(.407,.092,-.115),Vector3(.409,.081,-.108)]
const DOWN_ANGLES := [Vector3.ZERO,Vector3(-2,13,-4),Vector3(-7,36,-12),Vector3(-19,43,-15),Vector3(-31,40,-15),Vector3(-43,20,-16),Vector3(-51,20,-10),Vector3(-54,23,-7),Vector3(-54,11,-2),Vector3(-54,0,0)]

func stage_title() -> String:
	return ["乘骑","下马","地面待机","上马"][stage]

func request_dismount() -> bool:
	if not ready_rider or stage != Stage.RIDING: return false
	var f := horse.global_basis.orthonormalized().z.slide(Vector3.UP).normalized()
	stage_basis=Basis(Vector3.UP.cross(f),Vector3.UP,f).orthonormalized()
	stage_origin=Vector3(seat_world.x,ground_height,seat_world.z)
	elapsed=0.; progress=0.;stage=Stage.DISMOUNTING;boarding_changed.emit(stage)
	return true

func request_mount() -> bool:
	if not ready_rider or stage != Stage.GROUND:return false
	elapsed=0.;progress=0.;stage=Stage.MOUNTING;boarding_changed.emit(stage)
	return true

func sample(gait:int,phase_seconds:float,dt:float)->void:
	super.sample(gait,phase_seconds,dt)
	if not ready_rider or stage==Stage.RIDING:return
	idle_clock+=maxf(dt,0.)
	if stage==Stage.GROUND:
		_board(false,1.)
		return
	elapsed+=maxf(dt,0.)
	var up:=stage==Stage.MOUNTING
	progress=clampf(elapsed/(MOUNT_SECONDS if up else DISMOUNT_SECONDS),0.,1.)
	if not up or progress < 1.:_board(up,progress)
	if progress>=1.:
		stage=Stage.RIDING if up else Stage.GROUND
		boarding_changed.emit(stage)
		if not up:grounded_at.emit(global_transform)

# Shape-preserving C1 Hermite curves: no pause at every drawing key, no
# overshoot below the floor where ankle height is explicitly held constant.
func _slope(a:float,b:float)->float:
	return 2.*a*b/(a+b) if a*b>0. else 0.
func _path(t:float,times:Array,values:Array)->Vector3:
	var i:=0
	while i<times.size()-2 and t>times[i+1]:i+=1
	var h:float=times[i+1]-times[i]
	var x:=clampf((t-float(times[i]))/h,0.,1.)
	var a:Vector3=values[i];var b:Vector3=values[i+1]
	var d:Vector3=(b-a)/h
	var p:=Vector3.ZERO;var q:=Vector3.ZERO
	for axis in 3:
		if i>0:p[axis]=_slope((a[axis]-float(values[i-1][axis]))/(float(times[i])-float(times[i-1])),d[axis])
		if i+2<times.size():q[axis]=_slope(d[axis],(float(values[i+2][axis])-b[axis])/(float(times[i+2])-float(times[i+1])))
	return a*(2.*x*x*x-3.*x*x+1.)+p*h*(x*x*x-2.*x*x+x)+b*(-2.*x*x*x+3.*x*x)+q*h*(x*x*x-x*x)
func _world(v:Vector3)->Vector3:return stage_origin+stage_basis*v

# Start from the same retargeted idle family as formal gameplay, never a T-pose.
func _idle_body()->void:
	if idle_tracks.is_empty():
		for k in IDLE_CLIP.get_track_count():
			if IDLE_CLIP.track_get_type(k)!=Animation.TYPE_ROTATION_3D:continue
			var role:=str(IDLE_CLIP.track_get_path(k).get_subname(0))
			if rig.semantic_bones.has(role):idle_tracks[int(rig.semantic_bones[role])]=k
	var qs:Array[Quaternion]=[];qs.resize(skeleton.get_bone_count())
	for idx:int in rig.order:
		var parent:int=rig.parents[idx]
		var pq:=Quaternion.IDENTITY if parent<0 else qs[parent]
		var local:Quaternion=rig.rest_local[idx].basis.get_rotation_quaternion()
		if idle_tracks.has(idx):
			var desired:Quaternion=IDLE_CLIP.rotation_track_interpolate(idle_tracks[idx],fposmod(idle_clock,IDLE_CLIP.length))*rig.rest_world[idx].basis.get_rotation_quaternion()
			local=(pq.inverse()*desired).normalized()
			skeleton.set_bone_pose_rotation(idx,local)
		qs[idx]=pq*local
	skeleton.force_update_all_bone_transforms()

func _board(up:bool,t:float)->void:
	var seated_root:=global_transform
	var seated_rot:Array[Quaternion]=[]
	var seated_hand:=PackedVector3Array()
	var seated_arm := _arm_snapshot()
	for ch in arm_data:seated_hand.append(skeleton.to_global(skeleton.get_bone_global_pose(ch.end).origin))
	for i in skeleton.get_bone_count():seated_rot.append(skeleton.get_bone_pose_rotation(i))
	var times:Array=UP_T if up else DOWN_T
	var hips:Array=UP_H.duplicate() if up else DOWN_H.duplicate()
	hips[-1 if up else 0]=stage_basis.inverse()*(seat_world-stage_origin)
	var hip:=_world(_path(t,times,hips))
	var angles:=_path(t,times,UP_ANGLES if up else DOWN_ANGLES)
	var mix:=smoothstep(.845,1.,t) if up else 1.-smoothstep(0.,.20,t)
	if mix>=.999999:return
	var basis:=stage_basis*Basis(Vector3.UP,deg_to_rad(angles.x))
	skeleton.reset_bone_poses()
	global_transform=Transform3D(basis,hip-basis*skeleton.get_bone_global_rest(pelvis_index).origin)
	_idle_body()
	# Tip from the hips toward the back; tip the upper body into the bracing hand.
	var lean:=Basis(Vector3.BACK,deg_to_rad(-angles.z))*Basis(Vector3.RIGHT,deg_to_rad(angles.y))
	_global_basis(body_spine,lean*skeleton.get_bone_global_pose(body_spine).basis)
	for j in 2:
		var side:=1. if j==0 else -1.
		var a:Vector3=_path(t,times,(UP_L if j==0 else UP_R) if up else (DOWN_L if j==0 else DOWN_R))
		# Hold the trailing boot above the wider near half of the croup
		# until it has cleared, rather than dropping from the midline.
		if j==1 and not up:
			a.y+=.084*smoothstep(.47,.535,t)*(1.-smoothstep(.57,.64,t))
		var la:Dictionary=leg_data[j]
		var base:=skeleton.get_bone_global_pose(la.upper).origin
		var rising:=smoothstep(.18,.87,a.y)
		var pole:=base+Vector3(side*(.12+.28*rising),-.18+.20*rising,.62-.15*rising)
		_solve(la,skeleton.to_local(_world(a)),pole,Vector3.BACK,Vector3.BACK,false)
		var pitch:=deg_to_rad(3.+24.*rising)
		var boot:=Basis(Vector3.UP,side*deg_to_rad(6.+9.*rising))*Basis(Vector3.RIGHT,pitch)
		_global_basis(la.end,boot*skeleton.get_bone_global_rest(la.end).basis)
		actual_ankles[j]=skeleton.to_global(skeleton.get_bone_global_pose(la.end).origin)
		var arm:Dictionary=arm_data[j]
		var arm_side:=1. if j==0 else -1.
		var body_hand:=skeleton.to_global(skeleton.get_bone_global_pose(arm.end).origin)
		var from_ground:=smoothstep(.04 if j==1 else .08,.31 if j==1 else .36,t) if up else 1.-smoothstep(.74 if j==0 else .84,.97 if j==0 else 1.,t)
		var take_seat:=smoothstep(.70 if j==0 else .78,.98,t) if up else 1.-smoothstep(0.,.20 if j==0 else .16,t)
		var palm:=_world(Vector3(.058 if j==0 else .024,.826 if j==0 else .868,.044 if j==0 else -.038))
		var mf:Vector3=(stage_basis*Vector3(-.50 if j==0 else -.56,-.16,.83)).normalized()
		var across:Vector3=stage_basis*Vector3(-arm_side*.8,.04,-arm_side*.56)
		var sf:=skeleton.global_basis.orthonormalized().inverse()
		var hb:=_frame(sf*mf,sf*across)*_frame(arm.palm_axis,arm.rest_palm_ref).inverse()*skeleton.get_bone_global_rest(arm.end).basis
		var grip:=palm-skeleton.global_basis*hb*Vector3(arm.palm_local)
		var w:=body_hand.lerp(grip,from_ground).lerp(seated_hand[j],take_seat)
		if from_ground>.00001 or take_seat>.00001:
			var old_wrist:=skeleton.get_bone_global_pose(arm.end).basis.orthonormalized()
			var shoulder:=skeleton.get_bone_global_pose(arm.upper).origin
			_solve(arm,skeleton.to_local(w),shoulder+Vector3(arm_side*.58,-.53,-.15),Vector3.UP,Vector3.UP,true)
			_global_basis(arm.end,old_wrist.slerp(hb.orthonormalized(),from_ground))
		actual_palms[j]=skeleton.to_global(skeleton.get_bone_global_pose(arm.end)*Vector3(arm.palm_local))
	# Unfold the skirt on foot, lift it with the airborne thigh, then settle.
	var cloth:=smoothstep(.23,.65,t) if up else 1.-smoothstep(.52,.91,t)
	if cloth>.0001:
		for j in 10:
			for row in [0,2,4]:
				var b:=skeleton.find_bone("Q_%d_%d"%[row,j])
				if b>=0:skeleton.set_bone_pose_rotation(b,skeleton.get_bone_pose_rotation(b).slerp(seated_rot[b],cloth))
	if mix>0.:
		var active_arm := _arm_snapshot()
		global_transform=global_transform.interpolate_with(seated_root,mix)
		for b in skeleton.get_bone_count():skeleton.set_bone_pose_rotation(b,skeleton.get_bone_pose_rotation(b).slerp(seated_rot[b],mix))
		skeleton.force_update_all_bone_transforms()
		_bridge_arms(active_arm,seated_arm,mix)
	skeleton.force_update_all_bone_transforms()

# Interpolate contact positions in world space. Local-quaternion FK blending
# alone can sweep a wrist to the other side of the chest as elbow rolls cross 180°.
func _arm_snapshot()->Array:
	var out:Array=[]
	for ch in arm_data:
		var row:Array=[]
		for key in ["upper","lower","end"]:
			row.append(skeleton.global_transform*skeleton.get_bone_global_pose(ch[key]))
		out.append(row)
	return out
func _bridge_arms(a:Array,b:Array,w:float)->void:
	var inv:=skeleton.global_basis.orthonormalized().inverse()
	for j in 2:
		var ch:Dictionary=arm_data[j]
		var elbow:Vector3=a[j][1].origin.lerp(b[j][1].origin,w)
		var wrist:Vector3=a[j][2].origin.lerp(b[j][2].origin,w)
		_solve(ch,skeleton.to_local(wrist),skeleton.to_local(elbow),Vector3.UP,Vector3.UP,true)
		var locs:Array=[]
		for k in ["upper","lower","end"]:locs.append(skeleton.to_global(skeleton.get_bone_global_pose(ch[k]).origin))
		for k in 3:
			var idx:int=ch[["upper","lower","end"][k]]
			var ref:Basis=a[j][k].basis.orthonormalized().slerp(b[j][k].basis.orthonormalized(),w)
			if k<2:
				var v:Vector3=ch.v0 if k==0 else ch.v1
				var local_v:=skeleton.get_bone_global_rest(idx).basis.inverse()*v
				var aim:Vector3=(locs[k+1]-locs[k]).normalized()
				ref=Basis(Quaternion((ref*local_v).normalized(),aim))*ref
			_global_basis(idx,inv*ref)

# Ground-spawn initializer is explicit; gameplay chooses the surface and position handoff.
func configure_on_ground(amber_skeleton:Skeleton3D,horse_skeleton:Skeleton3D,floor_y:float)->bool:
	if ready_rider or not configure(amber_skeleton,horse_skeleton):return false
	ground_height=floor_y
	if not request_dismount():return false
	stage=Stage.GROUND;progress=1.;elapsed=DISMOUNT_SECONDS
	sample(0,0.,0.)
	boarding_changed.emit(stage)
	return true
