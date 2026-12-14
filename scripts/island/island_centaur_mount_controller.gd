class_name IslandCentaurMountController
extends CharacterBody3D

signal hoof_changed(mode: String)
signal hoof_landed(point: Vector3)
var _hoof := ""

func _hoof_mode(mode: String) -> void:
	if mode != _hoof:
		_hoof = mode
		hoof_changed.emit(mode)


const ACTIONS := preload("res://scripts/characters/centaur_riding/riding_actions.gd")
const LEAP := preload("res://scripts/tools/centaur_rider_jump.gd")
const SHOP := preload("res://scripts/island/hillside_token_shop.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const STORE := preload("res://scripts/autochess/autochess_token_store.gd")
const MASTER := preload("res://scripts/world_character_controller.gd")
const HUD := preload("res://scripts/ui/sea_glass_hud.gd")
const RIDE := "[E] 下马 · S 倒退 · Shift 疾驰 · Space 跳跃"
const WALK := 2.35
const RUN := 6.5
const STEERING := preload("res://scripts/island/centaur_steering.gd")

# Share the fitted sockets, clip slicing and retargeter only. No lab camera, lights or input.
class AmberRig extends "res://scripts/tools/centaur_motion_lab.gd":
	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)

	func _label() -> void:
		pass

	func assemble() -> bool:
		var pack := load(DIR + "centaur_horse_short.glb") as PackedScene
		var upper := load(DIR + "centaur_amber_upper.vrm") as PackedScene
		var belt := load(DIR + "centaur_waist.glb") as PackedScene
		if not pack or not upper or not belt or not _load_horse(pack):
			return false
		socket = Node3D.new()
		add_child(socket)
		torso_mount = Node3D.new()
		torso_mount.position = TORSO_REAR_OFFSET
		socket.add_child(torso_mount)
		waist = belt.instantiate()
		torso_mount.add_child(waist)
		human = upper.instantiate()
		torso_mount.add_child(human)
		human.position = Vector3(0, -HUMAN_CUT, -0.025)
		human_skel = _skel(human)
		if not human_skel or not rig.setup(human_skel):
			return false
		for ap: AnimationPlayer in human.find_children("*","AnimationPlayer",true,false):
			ap.stop()
		human_skel.reset_bone_poses()
		expr.bind(human)
		for profile in PROFILES:
			var clip := load(HUM + profile[1] + ".tres") as Animation
			if not clip:
				return false
			modes.append(clip)
			var mapping := {}
			for i in clip.get_track_count():
				if clip.track_get_type(i) != Animation.TYPE_ROTATION_3D:
					continue
				var key := str(clip.track_get_path(i).get_subname(0))
				if rig.semantic_bones.has(key):
					mapping[key] = i
					if _is_upper(key):
						owned[rig.semantic_bones[key]] = key
			tracks.append(mapping)
		_play(0)
		_advance(0)
		return true

	func sync_socket() -> void:
		var bone := horse_skel.global_transform * horse_skel.get_bone_global_pose(spine)
		var q := bone.basis.orthonormalized().get_rotation_quaternion()
		socket.global_transform = Transform3D(Basis((q * WITHERS_BIND_ROT.normalized().inverse()).normalized()), bone * HORSE_SOCKET)
		human_skel.force_update_all_bone_transforms()


var rig: AmberRig
var rider: ACTIONS
var _master: MASTER
var _phase: DAY
var _store: STORE
var _height: Callable
var _blocked: Callable
var _hint: HUD.Strip
var _body := CapsuleShape3D.new()
var _upper := CapsuleShape3D.new()
const BODY_OFFSET := Vector3(0, .61, 0)
const AMBER_OFFSET := Vector3(0, 1.24, .35)
const RIDER_OFFSET := Vector3(0, 1.23, -.05)
var _foot := CapsuleShape3D.new()
var _saved := {}
var _braking := false
var _settle := 0.0
var _message := ""
var _timeout := 0.0
var _leap := LEAP.new()
var flight := -1.0
var _landing := 0.0
var _last_safe := Vector3.INF
var _approaching := false
var _steering_lean := 0.0
var _steering := STEERING.new()
var _turn_stride := 0.0
var _ground_angles := Vector2.ZERO
const MAX_SLOPE := deg_to_rad(46.0)
const HALF_STRIDE := 0.61
const HALF_TRACK := 0.24


func bind(master: MASTER, phase: DAY, store: STORE, terrain: Callable, blocked: Callable) -> void:
	_master = master
	_phase = phase
	_store = store
	_height = terrain
	_blocked = blocked
	collision_layer = 0
	collision_mask = 9
	# Fitted to the visible rig, excluding free-swinging sleeves and tail.
	# The body does not fill a 2.5m-tall rectangle from nose to tail.
	_body.radius = .30
	_body.height = 1.52
	_upper.radius = .33
	_upper.height = 1.20
	_add_shell(_body, BODY_OFFSET, Basis(Vector3.RIGHT, PI * .5))
	_add_shell(_upper, AMBER_OFFSET, Basis.IDENTITY)
	_add_shell(_upper, RIDER_OFFSET, Basis.IDENTITY)
	_foot.radius = 0.26
	_foot.height = 1.62
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	_hint = HUD.strip(layer, HUD.Lane.INTERACTION)
	_store.changed.connect(_sync)
	_phase.phase_changing.connect(_before_phase)
	_phase.phase_changed.connect(_after_phase)
	_sync()


func active() -> bool:
	return not _saved.is_empty()


func _sync() -> void:
	if not _store.is_unlocked("centaur_amber"):
		_release()
		if rig:
			rig.hide()
			rig.queue_free()
			rig = null
			rider = null
		_hint.hide()
	elif not rig:
		recall()


func recall() -> bool:
	if active() or not _store.is_unlocked("centaur_amber") or _phase.get_phase() == DAY.Phase.BATTLE:
		return false
	var facing := Vector3(-SHOP.ACROSS.x, 0, -SHOP.ACROSS.y)
	var basis_at_shore := Basis(Vector3.UP, atan2(facing.x,facing.z))
	for u in [-2.5,-3.8,5.0,6.5,-5.6]:
		var point := _floor_at(SHOP.world_point(u,1.1))
		if not point.is_finite() or not _mount_clear(point, basis_at_shore):
			continue
		global_transform = Transform3D(basis_at_shore,point)
		if not rig:
			rig = AmberRig.new()
			add_child(rig)
			rider = ACTIONS.new()
			rider.hide()
			rig.add_child(rider)
			if not rig.assemble() or not rider.configure_on_ground(rig.human_skel,rig.horse_skel,point.y):
				rig.queue_free()
				rig = null
				rider = null
				return false
			rider.grounded_at.connect(_grounded)
		_reset_idle()
		_fit_slope(0.0)
		rig._advance(0)
		return true
	return false


func _reset_idle() -> void:
	_steering.reset()
	_turn_stride = 0.0
	velocity = Vector3.ZERO
	flight = -1.0
	_landing = 0
	_braking = false
	_approaching = false
	_timeout = 0
	_steering_lean = 0.0
	_leap = LEAP.new()
	rig.horse.position = Vector3.ZERO
	rig.horse.rotation = Vector3.ZERO
	rig.player.speed_scale = 1.0
	rig._play(0)
	rig._advance(0)
	rider.stage = ACTIONS.Stage.GROUND
	rider.hide()


# The collision surface, not a map rectangle, decides whether this is outdoor
# ground. Never promote an interior floor, roof, wall or prop into a hoof surface.
func _floor_at(p: Vector3, require_traversable_normal := true) -> Vector3:
	var xz := Vector2(p.x, p.z)
	var y: float = _height.call(xz)
	if not is_finite(y) or y < 0.12:
		return Vector3.INF
	p.y = y
	var uv := SHOP.shop_coords(xz)
	var near_porch := absf(uv.x) < 5.2 and uv.y > 0.20 and uv.y < 4.60
	var top := maxf(y + 0.65, SHOP.SHOP_FLOOR + 0.22) if near_porch else y + 0.65
	var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x, top, p.z), p - Vector3.UP * 0.55, 9, [get_rid(), _master.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		var land: bool = hit.collider.name == &"IslandTerrain_col"
		var porch: bool = near_porch and hit.collider.name in [&"TokenShopStair", &"Solid_Landing_col"]
		if (not land and not porch) or (land and absf(hit.position.y - y) > 0.16):
			return Vector3.INF
		if require_traversable_normal and hit.normal.y < cos(MAX_SLOPE):
			return Vector3.INF
		p.y = hit.position.y
	elif DisplayServer.get_name() != "headless":
		return Vector3.INF
	return p


func _clear(shape: Shape3D, point: Vector3, facing := Basis.IDENTITY) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(facing,point)
	q.collision_mask = 9
	q.exclude = [get_rid(),_master.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()


func _add_shell(shape: Shape3D, offset: Vector3, axis: Basis) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = Transform3D(axis, offset)
	add_child(node)


func _mount_clear(point: Vector3, slope: Basis) -> bool:
	return _clear(_body, point + slope * BODY_OFFSET, slope * Basis(Vector3.RIGHT, PI * .5)) \
		and _clear(_upper, point + slope * AMBER_OFFSET, slope) \
		and _clear(_upper, point + slope * RIDER_OFFSET, slope)


func _left_point() -> Vector3:
	var p := _floor_at(rider.seat_world + global_basis * Vector3(0.48,0,-0.055))
	if not _safe_foot(p) or absf(p.y-global_position.y)>0.19:
		return Vector3.INF
	return p


func _safe_foot(p: Vector3) -> bool:
	return p.is_finite() and _clear(_foot,p+Vector3.UP*0.87)


func _near() -> bool:
	return rig != null and not active() and _phase.get_phase()!=DAY.Phase.BATTLE and not _blocked.call() \
		and not _master.tactical_input_locked and not _master.corpse_dragging and not _master.has_board_ots_pose() \
		and not _master.daily_walk_target.is_finite() and not _master.is_h_performance_view_active() \
		and _master.global_position.distance_to(global_position)<2.25 and absf(_master.global_position.y-global_position.y)<0.55


func interact() -> bool:
	if active():
		if _blocked.call() or _master.tactical_input_locked:
			return false
		if flight >= 0:
			_notice("等安柏落地再下马吧。")
		elif rider.stage == ACTIONS.Stage.RIDING and not _braking:
			_braking = true
			_settle = 0.24
		return true
	if not _near():
		return false
	rider.sample(0,rig.anim_t,0)
	var p := _left_point()
	if not p.is_finite():
		_notice("安柏左边有点挤，换个地方再试吧。")
		return true
	# Check the short approach before transferring control.
	for i in range(1,11):
		if not _safe_foot(_floor_at(_master.global_position.lerp(p,i/10.0))):
			_notice("请走到安柏左边再上马。")
			return true
	_saved = {"layer":_master.collision_layer,"mask":_master.collision_mask,"physics":_master.is_physics_processing(),
		"visible":_master.visual.visible,"pivot":_master.camera_pivot.position,"start":_master.global_position}
	_last_safe = p
	_master.is_riding_amber = true
	_master.set_physics_process(false)
	_master.velocity = Vector3.ZERO
	_master.jump_requested = false
	_master.greeting = false
	_master.collision_layer = 0
	_master.collision_mask = 0
	_approaching = true
	_approach(0)
	return true


func _approach(dt: float) -> void:
	var delta := (_last_safe - _master.global_position).slide(Vector3.UP)
	if delta.length() > 0.035:
		var p := _floor_at(_master.global_position.move_toward(_last_safe,dt*2.1))
		if not _safe_foot(p):
			_release()
			return
		_master.global_position = p
		_master.visual.rotation.y = atan2(delta.x,delta.z)
		_master.actor.set_state(&"walk")
		return
	_approaching = false
	_master.actor.set_state(&"idle")
	_master.visual.hide()
	rider.stage_origin = Vector3(rider.seat_world.x,_last_safe.y,rider.seat_world.z)
	rider.stage_basis = global_basis
	rider.ground_height = _last_safe.y
	rider.request_mount()
	rider.sample(0,rig.anim_t,0)
	rider.show()


func _notice(line: String) -> void:
	_message = line
	_timeout = 2.0


func jump() -> void:
	if active() and not _blocked.call() and rider.stage==ACTIONS.Stage.RIDING and not _braking and flight<0:
		_hoof_mode("")
		flight = 0
		rig._play(0)


func _animate(dt: float) -> void:
	var speed := velocity.length()
	var stride := maxf(speed, _turn_stride) if rider.stage == ACTIONS.Stage.RIDING else speed
	# Reuse stepping during a tight pivot instead of rotating the idle pose.
	var gait := 0 if flight >= 0.0 else (2 if speed > 3.5 else (1 if stride > 0.08 else 0))
	var backing := gait == 1 and velocity.dot(global_basis.z) < -0.03
	rig.player.speed_scale = -1.0 if backing else 1.0
	_hoof_mode(["","horse_walk","horse_gallop"][gait])
	if gait != rig.active_mode:
		rig._play(gait)
	var cadence := clampf(stride / WALK, 0.46, 1.08) if gait == 1 else 1.0
	rig._advance(dt * cadence)
	if flight>=0:
		# The authored hoof targets are in a +Z frame. Keep their travel local at every heading.
		var frame := rig.global_transform
		rig.global_transform = Transform3D.IDENTITY
		if flight==0:
			_leap.start(rig.horse_skel,rig.horse)
		flight = minf(flight+dt,LEAP.DURATION)
		_leap.pose(flight)
		rig.horse.position.z = 0
		rig.global_transform = frame
		rig.sync_socket()
		rider.sample(3,flight,dt)
		if flight>=LEAP.DURATION:
			_leap.finish()
			hoof_landed.emit(global_position)
			rig.horse.position.z = 0
			flight = -1.0
			_landing = 0.18
		return
	if _landing>0:
		_landing = maxf(0,_landing-dt)
		var w := smoothstep(0.0,0.18,0.18-_landing)
		var sk := rig.horse_skel
		for i in _leap.bind:
			var q: Quaternion = _leap.bind[i]
			var p: Vector3 = _leap.base_bone_positions[i]
			sk.set_bone_pose_rotation(i,q.slerp(sk.get_bone_pose_rotation(i),w))
			sk.set_bone_pose_position(i,p.lerp(sk.get_bone_pose_position(i),w))
		rig.sync_socket()
	rider.sample(gait,rig.anim_t,dt)


func _drive(dt: float, direction: Vector3, fast: bool, reverse := false, reverse_turn := 0.0) -> void:
	if _braking:
		direction = Vector3.ZERO
		reverse = false
	var old_heading := rotation.y
	var signed_speed := velocity.dot(global_basis.z)
	var plan := _steering.step(dt, old_heading, signed_speed, direction,
			RUN if fast else WALK, flight >= 0.0, reverse, reverse_turn)
	var frame := Basis(Vector3.UP, plan.x)
	var turn := absf(angle_difference(old_heading, plan.x))
	_turn_stride = 0.0
	if absf(plan.y) <= 0.001 and turn <= 0.0001:
		velocity = Vector3.ZERO
		_steering_lean = _steering.bank
		return
	if _try_ground_move(frame, plan.y * dt):
		velocity = frame.z * plan.y
		_steering_lean = _steering.bank
		_turn_stride = 0.42 * turn / dt
	else:
		# A blocked forward step must not take away steering. Rotate only if
		# the entire horse still fits; do not slide the horse sideways.
		velocity = Vector3.ZERO
		_steering_lean = move_toward(_steering_lean, 0.0, 0.45 * dt)
		if turn > 0.0001 and _try_ground_move(frame, 0.0):
			_turn_stride = 0.42 * turn / dt


# Approximate the supporting plane from fore/aft and lateral contacts. The capsule
# of the rider stays upright; the long mount clearance box follows this plane.
func _support_angles(point: Vector3, frame: Basis) -> Vector2:
	var fore := _floor_at(point + frame.z * HALF_STRIDE, false)
	var rear := _floor_at(point - frame.z * HALF_STRIDE, false)
	var left := _floor_at(point + frame.x * HALF_TRACK, false)
	var right := _floor_at(point - frame.x * HALF_TRACK, false)
	if not (fore.is_finite() and rear.is_finite() and left.is_finite() and right.is_finite()):
		return Vector2.INF
	var limit := tan(MAX_SLOPE)
	if maxf(absf(fore.y-point.y),absf(rear.y-point.y)) > HALF_STRIDE * limit + .03 \
			or maxf(absf(left.y-point.y),absf(right.y-point.y)) > HALF_TRACK * limit + .03:
		return Vector2.INF
	var dz := (fore.y - rear.y) / (2.0 * HALF_STRIDE)
	var dx := (left.y - right.y) / (2.0 * HALF_TRACK)
	if dx*dx + dz*dz > limit*limit:
		return Vector2.INF
	var pitch := -atan(dz)
	return Vector2(pitch, atan(dx * cos(pitch)))


func _try_ground_move(frame: Basis, distance: float) -> bool:
	var next := _floor_at(global_position + frame.z * distance)
	if not next.is_finite() or absf(next.y-global_position.y) > minf(.18, absf(distance)*tan(MAX_SLOPE)+.045):
		return false

	var angles := _support_angles(next, frame)
	if not angles.is_finite():
		return false
	var slope := frame * Basis.from_euler(Vector3(angles.x,0,angles.y))
	# The offsets use the support normal, so belly clearance is independent of slope.
	if not _mount_clear(next, slope):
		return false
	_ground_angles = angles
	global_transform = Transform3D(frame, next)
	return true


func _fit_slope(dt: float) -> void:
	if dt == 0.0:
		var initial := _support_angles(global_position, global_basis)
		_ground_angles = initial if initial.is_finite() else Vector2.ZERO
	var bank := _steering_lean if flight < 0.0 else 0.0
	var blend := 1.0 if dt == 0 else 1.0-exp(-25*dt)
	rig.rotation.x = lerp_angle(rig.rotation.x, _ground_angles.x, blend)
	rig.rotation.z = lerp_angle(rig.rotation.z, clampf(_ground_angles.y + bank, -.42, .42), blend)


func _physics_process(dt: float) -> void:
	if not rig:
		return
	_timeout -= dt
	_hint.visible = not _blocked.call() and (active() or _near())
	if _hint.visible:
		_hint.text = _message if _timeout>0 else (RIDE if active() else "[E] 骑乘安柏")
	if not active():
		rig._advance(dt)
		return
	if _blocked.call() or _master.tactical_input_locked:
		_hoof_mode("")
		return
	if _approaching:
		_approach(dt)
		return
	if rider.stage==ACTIONS.Stage.RIDING:
		var axis := _master.test_move if _master.automation_enabled else Vector2(
			int(Input.is_physical_key_pressed(KEY_D))-int(Input.is_physical_key_pressed(KEY_A)),
			int(Input.is_physical_key_pressed(KEY_S))-int(Input.is_physical_key_pressed(KEY_W)))
		# Horizontal camera intention; looking down cannot distort diagonal WASD.
		var yaw := _master.camera_pivot.global_rotation.y
		var direction := Basis(Vector3.UP, yaw) * Vector3(axis.x, 0.0, axis.y).normalized()
		var fast := _master.test_running if _master.automation_enabled else Input.is_physical_key_pressed(KEY_SHIFT)
		_drive(dt, direction, fast, axis.y > 0.5, axis.x)
		_fit_slope(dt)
	_animate(dt)
	if not active():
		return
	if _braking and velocity.is_zero_approx():
		_settle -= dt
		if _settle<=0:
			_braking = false
			var p := _left_point()
			if p.is_finite():
				_last_safe = p
				rider.ground_height = p.y
				rider.request_dismount()
			else:
				_notice("左边没有落脚的地方，往空地挪一挪吧。")
	var amount := 1.0
	if rider.stage!=ACTIONS.Stage.RIDING:
		amount = smoothstep(0,1,rider.progress if rider.stage==ACTIONS.Stage.MOUNTING else 1.0-rider.progress)
	_master.global_position = _last_safe.lerp(global_position,amount)
	_master.camera_pivot.position = _saved.pivot + Vector3.UP*0.55*amount


func _grounded(root: Transform3D) -> void:
	var p := _floor_at(root.origin)
	if not _safe_foot(p) or absf(p.y-rider.ground_height)>0.1:
		rider.stage = ACTIONS.Stage.RIDING
		_notice("左边被挡住了，换个位置再下马吧。")
		return
	_restore(p,root.basis.get_euler().y)


func _restore(point: Vector3, yaw: float) -> void:
	_steering.reset()
	_steering_lean = 0.0
	_turn_stride = 0.0
	rider.hide()
	_master.global_position = point
	_master.visual.rotation.y = yaw
	_master.visual.visible = _saved.visible
	_master.camera_pivot.position = _saved.pivot
	_master.collision_layer = _saved.layer
	_master.collision_mask = _saved.mask
	_master.velocity = Vector3.ZERO
	_master.jump_requested = false
	_master.actor.set_state(&"idle")
	_master.is_riding_amber = false
	_master.set_physics_process(_saved.physics)
	_hoof_mode("")
	_saved.clear()
	velocity = Vector3.ZERO
	_timeout = 0


func _release() -> void:
	if not active() or not is_instance_valid(_master):
		return
	var p := _floor_at(_master.global_position) if _approaching else _left_point()
	if not p.is_finite():
		for offset in [Vector3(-0.8,0,0),Vector3(0,0,-1.2),Vector3(0,0,1.2)]:
			p = _floor_at(to_global(offset))
			if _safe_foot(p):
				break
	if not _safe_foot(p):
		p = _saved.start
	_restore(p,rotation.y-0.94)
	_reset_idle()


func _before_phase(next: int) -> void:
	if next==DAY.Phase.BATTLE:
		_release()


func _after_phase(_previous: int, next: int, _day: int) -> void:
	if next != DAY.Phase.BATTLE and not rig:
		_sync()


func _exit_tree() -> void:
	if active() and is_instance_valid(_master):
		_restore(_last_safe,rotation.y)
