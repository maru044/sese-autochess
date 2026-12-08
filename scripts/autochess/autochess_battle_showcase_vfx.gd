extends Node3D
## Four deliberately small, deterministic showcase families. No gameplay state is read here.

const RIBBON := preload("res://shaders/vfx/vfx_showcase_ribbon.gdshader")
const CRYSTAL := preload("res://shaders/vfx/vfx_showcase_crystal.gdshader")
const FLOOR := preload("res://shaders/vfx/vfx_showcase_floor.gdshader")
const EMBER := Color("#e94016")
const FIRE_WHITE := Color("#fff1b0")
const OCHRE := Color("#995126")
const GOLD := Color("#ffc768")
const ABYSS := Color("#3f087a")
const ETHER := Color("#d665fb")
const SEA := Color("#117377")
const MINT := Color("#a7fff1")
const SUPPORT := Color("#acffd0")

const MAX_TRANSIENT := 98
const WARD_RADIUS := 0.72
const TRAIL_SEGMENTS := 14

var _materials := {}
var _jobs: Array[Dictionary] = []
var _pool: Array[MeshInstance3D] = []
var _glyph_pool: Array[Label3D] = []
var _wards := {}
var _areas := {}
var _running := 0
var _prism: ArrayMesh
var _arrowhead: ArrayMesh
var _facet: ArrayMesh
var _plate: ArrayMesh
var _ward_shapes := {}
var _disk := QuadMesh.new()


func _ready() -> void:
	_prism = _build_shard()
	_arrowhead = _build_arrowhead()
	_facet = _build_warp_facet()
	_plate = _build_panels()
	_disk.size = Vector2(2.0, 2.0)
	for shader: Shader in [RIBBON, CRYSTAL, FLOOR]:
		var material := ShaderMaterial.new()
		material.shader = shader
		_materials[shader] = material


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	for i in range(_jobs.size() - 1, -1, -1):
		var job := _jobs[i]
		job.age += delta
		var t := clampf(job.age / job.duration, 0.0, 1.0)
		job.update.call(t)
		if t >= 1.0:
			if job.release.is_valid():
				job.release.call()
			_jobs.remove_at(i)
	for id: int in _wards.keys():
		var ward: Dictionary = _wards[id]
		if not is_instance_valid(ward.anchor):
			drop_ward(id, false)
			continue
		ward.node.global_position = ward.anchor.global_position
		ward.age += delta
		ward.flash = maxf(0.0, ward.flash - delta * 4.5)
		var forming := smoothstep(0.0, 0.22, ward.age)
		var amplitude := (1.0 - smoothstep(0.0, 0.40, ward.age)) * 0.10
		ward.node.scale = Vector3.ONE * (1.0 + amplitude)
		var direction := Vector3(ward.incoming)
		ward.node.set_instance_shader_parameter(&"strike", Vector4(direction.x, direction.y, direction.z, ward.flash))
		_parameters(ward.node, Vector4(ward.age, clampf(0.46 + 0.30*ward.level + ward.flash*0.18, 0.4, 1.0), forming, 0.0))


func clear() -> void:
	for job in _jobs:
		if job.release.is_valid():
			job.release.call()
	_jobs.clear()
	for id: int in _wards.keys():
		drop_ward(id, false)
	for id: int in _areas.keys():
		_release_area(id)
	_running = 0


func _job(duration: float, seed_age: float, update: Callable, release: Callable = Callable()) -> void:
	var age := maxf(0.0, seed_age)
	update.call(clampf(age / duration, 0.0, 1.0))
	if age >= duration:
		if release.is_valid():
			release.call()
		return
	_jobs.append({"duration": duration, "age": age, "update": update, "release": release})


func _lease(mesh: Mesh, shader: Shader, point: Vector3, ink: Color, bright: Color, protected := false) -> MeshInstance3D:
	if not protected and _running >= MAX_TRANSIENT:
		return null
	var node: MeshInstance3D
	if not _pool.is_empty():
		node = _pool.pop_back()
	else:
		node = MeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	_running += 1
	node.mesh = mesh
	node.material_override = _materials[shader]
	node.transparency = 0.0
	node.global_transform = Transform3D(Basis.IDENTITY, point)
	node.set_instance_shader_parameter(&"ink", ink)
	node.set_instance_shader_parameter(&"bright", bright)
	if shader == CRYSTAL:
		node.set_instance_shader_parameter(&"strike", Vector4.ZERO)
	_parameters(node,Vector4.ZERO)
	node.show()
	return node


func _put(node: MeshInstance3D) -> void:
	if is_instance_valid(node) and node.visible:
		node.hide()
		node.mesh = null
		_pool.append(node)
		_running -= 1


func _parameters(node: MeshInstance3D, state: Vector4) -> void:
	node.set_instance_shader_parameter(&"state", state)


func fire_arrow(origin: Vector3, endpoint: Vector3, seconds: float, age: float, variant: int) -> void:
	var span := origin.distance_to(endpoint)
	if span < 0.12 or age >= seconds:
		return
	var curve_height := minf(0.085 + span * 0.012, 0.20)
	var length := clampf(1.32 / span, 0.26, 0.83)
	var near_ribbon := _lease(_ribbon_mesh(origin, endpoint, curve_height, 0.100, false), RIBBON, origin, EMBER, FIRE_WHITE)
	var outer_ribbon := _lease(_ribbon_mesh(origin, endpoint, curve_height, 0.150, true), RIBBON, origin, Color("#a22021"), Color("#ff8b24"))
	var head := _lease(_arrowhead, CRYSTAL, origin, Color("#cf220b"), Color("#fffbed"), true)
	var forward := (endpoint - origin).normalized()
	# Warm star and a split flare attach at the bow, never at feet.
	_streaks(origin, forward, EMBER, FIRE_WHITE, 4, 0.39, 0.15, age)
	if age < 0.15 and variant == 0:
		_ring(origin,forward,0.25,Color("#c12e0a"),Color("#ffd379"),0.15)
	for i in 4:
		if variant > 0 and i >= 2:
			break
		var fraction := (i + 1.0) * 0.15
		var emit := _curve(origin, endpoint, curve_height, fraction)
		var drift := _orientation(forward).x * (0.13 if i%2 == 0 else -0.17) + Vector3.UP * (0.10 + i*0.022) + forward*0.17
		_fleck(emit,drift,EMBER,FIRE_WHITE,0.10 + i*0.019,0.30,-seconds*fraction + age)
	var original_size := Vector3(0.14, clampf(span*0.190,0.27,0.44), 0.11)
	_job(seconds, age, func(t: float) -> void:
		var p := _curve(origin,endpoint,curve_height,t)
		var aim := _curve(origin,endpoint,curve_height,minf(t+0.025,1.0)) - _curve(origin,endpoint,curve_height,maxf(t-0.025,0.0))
		head.global_transform = Transform3D(_orientation(aim).scaled_local(original_size),p)
		_parameters(head,Vector4(t,1.0,0.0,1.0))
		if near_ribbon != null:
			_parameters(near_ribbon,Vector4(t,length,0.91,0.0))
		if outer_ribbon != null:
			_parameters(outer_ribbon,Vector4(t,length*1.15,0.64,1.0))
	, func() -> void:
		_put(head)
		_put(near_ribbon)
		_put(outer_ribbon))


func arrow_hit(point: Vector3, incoming: Vector3, absorbed: bool, hp_hit: bool, evaded: bool, strength := 1.0) -> void:
	if evaded:
		var sideways := _orientation(incoming).x
		_streaks(point,sideways,Color("#bf5541"),Color("#fbd5a0"),2,0.26,0.13,0.0)
	elif absorbed:
		_streaks(point, incoming.cross(Vector3.UP), GOLD, FIRE_WHITE, 5, 0.39*strength, 0.20, 0.0)
		_ring(point, incoming, 0.55, OCHRE, GOLD, 0.22)
		_contact_plate(point, incoming)
	elif hp_hit:
		_streaks(point,incoming,EMBER,FIRE_WHITE,6,0.46*strength,0.20,0.0)


func give_ward(id: int, anchor: Node3D, level: float, show_form := true, skin: Dictionary = {}) -> void:
	var ink := Color(skin.get("ink",OCHRE))
	var light := Color(skin.get("bright",GOLD))
	var code := StringName(skin.get("motif",&"kite"))
	var panel := _plate
	if not skin.is_empty():
		if not _ward_shapes.has(code):
			match code:
				&"box": _ward_shapes[code] = _build_panels(4,1.23,0.85)
				&"star": _ward_shapes[code] = _build_panels(5,0.92,1.19)
				&"hex", &"chevron": _ward_shapes[code] = _build_panels(6,1.10,0.78)
				&"orbit", &"planet": _ward_shapes[code] = _build_panels(8,0.80,0.91)
				&"quill", &"lance": _ward_shapes[code] = _build_panels(5,0.76,1.12)
				_: _ward_shapes[code] = _build_panels(6,0.88,0.86)
		panel = _ward_shapes[code]
	if not _wards.has(id):
		var node := _lease(panel, CRYSTAL, anchor.global_position, ink, light, true)
		_wards[id] = {"node":node,"anchor":anchor,"level":level,"age": 0.0 if show_form else 1.0,
			"incoming":Vector3.ZERO,"flash":0.0,"ink":ink,"bright":light,"sample":skin.is_empty()}
	else:
		var ward: Dictionary = _wards[id]
		ward.level = level
		if show_form:
			ward.age = 0.065
			ward.ink = ink
			ward.bright = light
			ward.sample = skin.is_empty()
			ward.node.mesh = panel
			ward.node.set_instance_shader_parameter(&"ink",ink)
			ward.node.set_instance_shader_parameter(&"bright",light)
	if show_form:
		var around := anchor.global_position + Vector3.UP*1.02
		_orbit(around, light, Color("#fff1af") if skin.is_empty() else light.lerp(Color.WHITE,0.58), 0.67, 0.28, 0.74, false)
		for i in 4:
			var a := i*TAU/4.0 + 0.68
			var outward := Vector3(cos(a),0.0,sin(a))
			_fleck(around + outward*0.94,outward*-0.32 + Vector3.UP*((i%2)*0.65-0.22), ink, light, 0.32, 0.28, 0.0)


func has_ward(id: int) -> bool:
	return _wards.has(id)


func ward_value(id: int, level: float) -> void:
	if _wards.has(id):
		_wards[id].level = level


func ward_hit(id: int, incoming: Vector3, exhausted: bool) -> void:
	if not _wards.has(id):
		return
	var ward: Dictionary = _wards[id]
	var direction := Vector3(incoming.x, 0.10, incoming.z).normalized()
	ward.incoming = direction
	ward.flash = 1.0
	var impact: Vector3 = ward.anchor.global_position + Vector3.UP*1.05 + direction*WARD_RADIUS
	_ring(impact,direction,0.54,ward.ink,ward.bright,0.27)
	_streaks(impact,direction.cross(Vector3.UP),ward.ink,Color("#ffe1a3") if ward.sample else ward.bright.lerp(Color.WHITE,0.4),4,0.32,0.22,0.0)
	if exhausted:
		drop_ward(id,true)


func drop_ward(id: int, shattered: bool) -> void:
	if not _wards.has(id):
		return
	var ward: Dictionary = _wards[id]
	var origin := Vector3(ward.node.global_position)
	_put(ward.node)
	_wards.erase(id)
	if shattered:
		_orbit(origin + Vector3.UP*0.70,ward.ink,ward.bright,0.83,0.31,0.85,false)
		for i in 7:
			var angle := i*TAU/7.0 + 0.32
			var radial := Vector3(cos(angle),0.0,sin(angle))
			var pivot := origin + radial*(WARD_RADIUS-0.04) + Vector3.UP*(0.46 + i%3*0.37)
			_fleck(pivot,radial*0.40 + Vector3.UP*(0.19 + float(i%2)*0.31),ward.ink,ward.bright,0.28 + (i%3)*0.075,0.38,0.0)


func area_preview(id: int, cells: Array, world: Callable, enemy: bool, skin: Dictionary = {}) -> void:
	_release_area(id)
	if cells.is_empty():
		return
	var base: Vector2i = cells[0]
	var origin: Vector3 = world.call(base)
	var east: Vector3 = world.call(Vector2i(1,0)) - world.call(Vector2i.ZERO)
	var south: Vector3 = world.call(Vector2i(0,1)) - world.call(Vector2i.ZERO)
	var mask := {}
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for cell: Vector2i in cells:
		mask[cell] = true
		var center: Vector3 = world.call(cell) - origin
		_quad(surface,center,east*0.5,south*0.5)
	var tint := Color("#721645") if enemy else ABYSS
	var edge := Color("#ff83a3") if enemy else Color("#c866fa")
	if not skin.is_empty():
		var family_ink := Color(skin.get("ink",tint))
		var family_light := Color(skin.get("bright",edge))
		tint = family_ink.lerp(tint,0.46 if enemy else 0.12)
		edge = family_light.lerp(edge,0.55 if enemy else 0.11)
	var fill := _lease(surface.commit(), FLOOR, origin + Vector3.UP*0.022, tint,edge,true)
	var edge_builder := SurfaceTool.new()
	edge_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for cell: Vector2i in cells:
		var center: Vector3 = world.call(cell) - origin
		for side: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			if mask.has(cell+side):
				continue
			var normal := east*side.x + south*side.y
			var tangent := east if side.x == 0 else south
			var boundary := center + normal*0.444
			_quad(edge_builder,boundary,tangent*0.50,normal*0.026)
			# Solid short angular crown at exterior corners; not a line across the interior.
			for s: int in [-1,1]:
				var neighbor := Vector2i(s,0) if side.x == 0 else Vector2i(0,s)
				if not mask.has(cell + neighbor):
					var corner := boundary + tangent*float(s)*0.382
					_quad(edge_builder,corner,tangent*0.108,normal*0.055)
	var rim := _lease(edge_builder.commit(), FLOOR, origin + Vector3.UP*0.030,tint,edge,true)
	_areas[id] = [fill,rim]
	_job(0.18,0.0,func(t: float) -> void:
		if _areas.get(id,[]) == [fill,rim]:
			_parameters(fill,Vector4(t,smoothstep(0.0,0.78,t),0.0,0.0))
			_parameters(rim,Vector4(t,smoothstep(0.0,0.54,t),0.0,1.0)))


func area_resolve(id: int, center: Vector3, targets: Array[Vector3]) -> void:
	var parts: Array = _areas.get(id,[])
	if parts.size() == 2:
		_job(0.47,0.0,func(t: float) -> void:
			if _areas.get(id,[]) != parts:
				return
			var reveal := 1.0 - smoothstep(0.33,1.0,t)
			_parameters(parts[0],Vector4(t,reveal,1.0-t,0.0))
			_parameters(parts[1],Vector4(t,reveal,1.0-t,1.0))
		, func() -> void:
			if _areas.get(id,[]) == parts:
				_release_area(id))
	_ring(center+Vector3.UP*0.065,Vector3.UP,1.46,ABYSS,ETHER,0.41)
	_ether_fold(center + Vector3.UP*0.13)
	for i in 5:
		var a := i * TAU/5.0 + 0.12
		var radial := Vector3(cos(a),0.0,sin(a))
		_fleck(center + Vector3.UP*0.19 + radial*0.18, radial*0.38 + Vector3.UP*(0.23+0.09*(i%3)),
			ABYSS,ETHER,0.38 + 0.10*(i%3),0.44,0.0)
	for target in targets:
		_streaks(target + Vector3.UP*0.12,Vector3.UP,Color("#6d0aad"),Color("#ff9ff0"),3,0.32,0.20,0.0)


func _release_area(id: int) -> void:
	for part in _areas.get(id,[]):
		_put(part)
	_areas.erase(id)


func heal_source(origin: Vector3) -> void:
	_glyph(origin+Vector3.UP*0.08,"♪", 0.26, SEA,MINT, 0.34, 0.26)
	var view := _view_direction(origin)
	_ring(origin,view,0.31,SEA,MINT,0.30)


func heal_arc(origin: Vector3, end: Vector3, seconds: float, age: float) -> void:
	if origin.distance_squared_to(end) < 0.26 or age >= seconds:
		return
	var height := clampf(origin.distance_to(end)*0.16,0.24,0.59)
	var ribbon := _lease(_ribbon_mesh(origin,end,height,0.087,false),RIBBON,origin,SEA,MINT)
	if ribbon == null:
		return
	var bead := _take_glyph("♪",0.26)
	_job(seconds,age,func(t: float) -> void:
		_parameters(ribbon,Vector4(t,0.78,0.88,1.0))
		var p := smoothstep(0.04,0.19,t)*(1.0-smoothstep(0.89,1.0,t))
		bead.global_position = _curve(origin,end,height,t) + Vector3.UP*0.11
		bead.modulate = Color(MINT, p)
		bead.outline_modulate = Color(Color("#006a70"), p)
	,func() -> void:
		_put(ribbon)
		_return_glyph(bead))


func heal_recover(point: Vector3, quiet: bool) -> void:
	_orbit(point+Vector3.UP*0.15,SEA,MINT,0.47,0.45 if quiet else 0.59,0.65 if quiet else 0.95,true)
	_glyph(point+Vector3.UP*1.31 + _orientation(_view_direction(point)).x*0.18,"+",0.20 if quiet else 0.31,Color("#126454"),SUPPORT,0.25,0.53)
	if not quiet:
		var ax := _orientation(_view_direction(point)).x * 0.25
		_glyph(point+Vector3.UP*0.75+ax,"♪",0.21,SEA,MINT,0.34,0.58)
		_glyph(point+Vector3.UP*0.65-ax*1.4,"♪",0.16,SEA,MINT,0.38,0.46)


func _glyph(point: Vector3, symbol: String, size: float, ink: Color, tint: Color, rise: float, duration: float) -> void:
	var label := _take_glyph(symbol, size)
	_job(duration,0.0,func(t: float) -> void:
		label.global_position = point + Vector3.UP*(t*rise)
		var alpha: float = smoothstep(0.0,0.13,t) * (1.0-smoothstep(0.53,1.0,t))
		label.modulate = Color(tint,alpha)
		label.outline_modulate = Color(ink,alpha*0.88)
	,func() -> void: _return_glyph(label))


func _take_glyph(symbol: String, size: float) -> Label3D:
	var label: Label3D
	if not _glyph_pool.is_empty():
		label = _glyph_pool.pop_back()
	else:
		label = Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 92
		label.outline_size = 15
		add_child(label)
	label.text = symbol
	label.pixel_size = size/92.0
	label.show()
	return label


func _return_glyph(label: Label3D) -> void:
	label.hide()
	_glyph_pool.append(label)


func _orbit(point: Vector3, ink: Color, bright: Color, radius: float, seconds: float, alpha: float, rises: bool) -> void:
	var edge := _lease(_disk,FLOOR,point,ink,bright)
	if edge == null:
		return
	var basis := Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP).scaled_local(Vector3(radius,radius,1.0))
	_job(seconds,0.0,func(t: float) -> void:
		edge.global_transform = Transform3D(basis,point + Vector3.UP*((0.59 if rises else 0.17)*t))
		_parameters(edge,Vector4(0.56 + t*0.29,(1.0-smoothstep(0.38,1.0,t))*alpha,0.0,2.0))
	,func() -> void: _put(edge))


func _contact_plate(point: Vector3, direction: Vector3) -> void:
	var plate := _lease(_facet,CRYSTAL,point,Color("#8b5528"),Color("#ffe18d"))
	if plate == null:
		return
	var front := direction.normalized()
	var side := Vector3.UP.cross(front).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var basis := Basis(side,front.cross(side).normalized(),front)
	var start := point + front*0.036
	_job(0.30,0.0,func(t: float) -> void:
		var fade := (1.0-smoothstep(0.18,1.0,t))*0.9
		plate.global_transform = Transform3D(basis.scaled_local(Vector3(0.67,0.67,0.67)*(0.64+0.36*smoothstep(0.0,0.28,t))),start)
		plate.set_instance_shader_parameter(&"strike",Vector4(front.x,front.y,front.z,fade*0.6))
		_parameters(plate,Vector4(t,fade,1.0,0.0))
	,func() -> void: _put(plate))


func _ether_fold(origin: Vector3) -> void:
	for i in 3:
		var turn := TAU*float(i)/3.0+0.22
		var outward := Vector3(cos(turn),0.0,sin(turn))
		var crest := _lease(_prism,CRYSTAL,origin,Color("#4a0084"),Color("#bd38fa"),i==0)
		if crest == null:
			continue
		var rest := _orientation(Vector3.UP*0.78+outward*0.74)
		var size := 0.76 if i==0 else 0.53
		_job(0.41,0.0,func(t: float) -> void:
			var lift := 0.16+0.77*smoothstep(0.0,0.25,t)
			var fade := 1.0-smoothstep(0.30,0.99,t)
			var dimensions := Vector3(size*0.77,size,size*0.49)*maxf(0.13,fade)
			crest.global_transform = Transform3D(rest.rotated(Vector3.UP,0.86*t).scaled_local(dimensions),origin+outward*(0.09+0.23*t)+Vector3.UP*(lift*size*0.39))
			_parameters(crest,Vector4(t,fade,0.0,1.0))
		,func() -> void: _put(crest))


func _ring(point: Vector3, normal: Vector3, radius: float, ink: Color, bright: Color, seconds: float) -> void:
	var node := _lease(_disk,FLOOR,point,ink,bright)
	if node == null:
		return
	var z := normal.normalized()
	var up := Vector3.FORWARD if absf(z.y)>0.98 else Vector3.UP
	var x := up.cross(z).normalized()
	node.global_basis = Basis(x,z.cross(x).normalized(),z).scaled_local(Vector3(radius,radius,1.0))
	_job(seconds,0.0,func(t: float) -> void:
		_parameters(node,Vector4(t,1.0-smoothstep(0.44,1.0,t),0.0,2.0))
	,func() -> void: _put(node))


func _streaks(point: Vector3, toward: Vector3, ink: Color, bright: Color, count: int, size: float, seconds: float, elapsed: float) -> void:
	var axis := _orientation(toward)
	for i in count:
		var angle := i*TAU/float(count) + 0.24
		var direction := (axis.x*cos(angle) + axis.z*sin(angle) + axis.y*(0.30 if i%2 == 0 else -0.38)).normalized()
		_fleck(point,direction*size*(0.8+0.1*(i%3)),ink,bright,size*(0.58+0.17*(i%3)),seconds,elapsed)


func _fleck(point: Vector3, drift: Vector3, ink: Color, bright: Color, size: float, seconds: float, elapsed: float) -> void:
	if elapsed >= seconds:
		return
	if elapsed < 0.0:
		# A deterministic delayed particle. Slots only exist during useful life.
		_job(-elapsed,0.0,func(t: float) -> void:
			if t >= 1.0:
				_fleck(point,drift,ink,bright,size,seconds,0.0))
		return
	var particle := _lease(_prism,CRYSTAL,point,ink,bright)
	if particle == null:
		return
	var axis := _orientation(drift)
	_job(seconds,elapsed,func(t: float) -> void:
		var ease_out := 1.0-pow(1.0-t,2.2)
		var shrink := maxf(0.045,1.0-smoothstep(0.58,1.0,t))
		var dimensions := Vector3(size*0.31,size,size*0.23)*shrink
		var transform := axis.rotated(axis.y, t*1.5 + size*4.0).scaled_local(dimensions)
		particle.global_transform = Transform3D(transform,point + ease_out*drift)
		_parameters(particle,Vector4(t,shrink,0.0,1.0))
	,func() -> void: _put(particle))


func _view_direction(point: Vector3) -> Vector3:
	var camera := get_viewport().get_camera_3d()
	return (camera.global_position-point).normalized() if camera != null else Vector3.BACK


func _ribbon_mesh(start: Vector3, finish: Vector3, height: float, width: float, alternate: bool) -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var direction := (finish-start).normalized()
	var view := _view_direction(start.lerp(finish,0.5))
	var wing := view.cross(direction).normalized()
	if wing.length_squared() < 0.01:
		wing = _orientation(direction).x
	if alternate:
		wing = wing.rotated(direction,0.53)
	for i in TRAIL_SEGMENTS:
		var a := float(i)/float(TRAIL_SEGMENTS)
		var b := float(i+1)/float(TRAIL_SEGMENTS)
		var p := _curve(start,finish,height,a)-start
		var q := _curve(start,finish,height,b)-start
		var stretch := wing*width
		var offset := Vector3.UP*0.038 if alternate else Vector3.ZERO
		_face(builder,p-stretch+offset,q-stretch+offset,q+stretch+offset,Vector2(a,0),Vector2(b,0),Vector2(b,1))
		_face(builder,p-stretch+offset,q+stretch+offset,p+stretch+offset,Vector2(a,0),Vector2(b,1),Vector2(a,1))
	return builder.commit()


static func _curve(start: Vector3, finish: Vector3, height: float, x: float) -> Vector3:
	return start.lerp(finish,x) + Vector3.UP*(4.0*x*(1.0-x)*height)


static func _orientation(direction: Vector3) -> Basis:
	var y := direction.normalized() if direction.length_squared() > 0.00001 else Vector3.UP
	var up := Vector3.FORWARD if absf(y.y)>0.96 else Vector3.UP
	var x := y.cross(up).normalized()
	return Basis(x,y,x.cross(y).normalized())


static func _quad(builder: SurfaceTool, center: Vector3, right: Vector3, down: Vector3) -> void:
	var a := center-right-down
	var b := center+right-down
	var c := center+right+down
	var d := center-right+down
	_face(builder,a,b,c,Vector2.ZERO,Vector2.RIGHT,Vector2.ONE)
	_face(builder,a,c,d,Vector2.ZERO,Vector2.ONE,Vector2.DOWN)


static func _face(builder: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, normal := Vector3.UP) -> void:
	for pair: Array in [[a,uv_a],[b,uv_b],[c,uv_c]]:
		builder.set_normal(normal)
		builder.set_uv(pair[1])
		builder.add_vertex(pair[0])


static func _build_shard() -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var a := TAU*i/4.0
		var b := TAU*(i+1)/4.0
		var first := Vector3(0.61*cos(a),-0.18,0.44*sin(a))
		var second := Vector3(0.61*cos(b),-0.18,0.44*sin(b))
		var top := Vector3(0.05,0.60,-0.03)
		var bottom := Vector3(-0.12,-0.53,0.04)
		_face(builder,top,first,second,Vector2(0.50,0.99),Vector2(0.01,0.29),Vector2(0.96,0.29),
			(first-top).cross(second-top).normalized())
		_face(builder,bottom,second,first,Vector2(0.50,0.02),Vector2(0.96,0.29),Vector2(0.01,0.29),
			(second-bottom).cross(first-bottom).normalized())
	return builder.commit()


static func _build_arrowhead() -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: Vector3 in [Vector3.RIGHT,Vector3.BACK]:
		for sign: float in [-1.0,1.0]:
			var tip := Vector3.UP*0.63
			var barb := side*sign*0.62 - Vector3.UP*0.22
			var notch := side*sign*0.14 - Vector3.UP*0.10
			var root := side*sign*0.15 - Vector3.UP*0.52
			_face(builder,tip,barb,notch,Vector2(0.5,1),Vector2(0.02,0.51),Vector2(0.49,0.72))
			_face(builder,tip,notch,root,Vector2(0.5,1),Vector2(0.49,0.72),Vector2(0.59,0.11))
	return builder.commit()


static func _build_warp_facet() -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var a := TAU*i/6.0+0.23
		var b := TAU*(i+1)/6.0+0.23
		var p := Vector3(cos(a)*0.53,sin(a)*0.63,0)
		var q := Vector3(cos(b)*0.53,sin(b)*0.63,0)
		_face(builder,Vector3.BACK*0.06,p,q,Vector2(0.5,0.5),_facet_uv(Vector2(p.x,p.y)),_facet_uv(Vector2(q.x,q.y)),Vector3.BACK)
	return builder.commit()


static func _build_panels(sides:=7, coverage:=1.0, height:=1.0) -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in sides:
		var angle := TAU*i/float(sides) + 0.27
		var n := Vector3(cos(angle),0.0,sin(angle))
		var wing := Vector3(-sin(angle),0.0,cos(angle))
		var center := n*WARD_RADIUS + Vector3.UP*(0.96 + (0.11 if i%2==0 else -0.06))
		var polygon: Array[Vector2] = [
			Vector2(-0.25,-0.37),Vector2(0.14,-0.53),Vector2(0.28,-0.17),
			Vector2(0.24,0.36),Vector2(0.06,0.57),Vector2(-0.25,0.23)]
		for j in polygon.size():
			var p := polygon[j]
			var q := polygon[(j+1)%polygon.size()]
			var a := center + wing*p.x*coverage + Vector3.UP*p.y*height - n*(0.06 + absf(p.y)*0.13)
			var b := center + wing*q.x*coverage + Vector3.UP*q.y*height - n*(0.06 + absf(q.y)*0.13)
			_face(builder,center+n*0.035,a,b,Vector2(0.5,0.5),_facet_uv(p),_facet_uv(q),n)
	return builder.commit()


static func _facet_uv(point: Vector2) -> Vector2:
	# Polygon vertices project onto the shared 0..1 rim rather than each triangle outlining itself.
	var v := Vector2(point.x/0.28,point.y/0.57)
	v /= maxf(absf(v.x),absf(v.y))
	return v*0.5 + Vector2(0.5,0.5)

