extends "res://scripts/autochess/autochess_battle_showcase_vfx.gd"
## Art families for the roster. Uses the same bounded mesh/label pools as the four approved samples.

const INK := preload("res://shaders/vfx/vfx_roster_ink.gdshader")
const PLAN := preload("res://scripts/autochess/autochess_battle_vfx_plan.gd")

const READING := preload("res://scripts/autochess/autochess_battle_readability.gd")
var reading := READING.new()
var _symbols := {}
var _arcs := {}
var _roster_totems := {}
var _roster_zones := {}
var _detail_scale := 1.0


func set_roster_density(count: int) -> void:
	_detail_scale = 1.0 if count <= 7 else (0.74 if count <= 12 else 0.53)


func _ready() -> void:
	super._ready()
	add_child(reading)
	var material := ShaderMaterial.new()
	material.shader = INK
	_materials[INK] = material


func clear() -> void:
	reading.clear()
	for id: int in _roster_totems.keys():
		roster_expire(id, false)
	for id: int in _roster_zones.keys():
		roster_zone_end(id)
	super.clear()


func _process(delta: float) -> void:
	super._process(delta)
	for id: int in _roster_totems:
		var obj: Dictionary = _roster_totems[id]
		obj.age += delta
		var time: float = obj.age
		var origin: Vector3 = obj.point
		var hover := sin(time*2.4+float(id))*0.085
		var stroke := Vector3.UP*(0.49+hover)
		var shape := StringName(obj.skin.motif)
		obj.core.global_position = origin+stroke
		obj.core.rotation.y = time*(1.7 if shape==&"quill" else 0.9)
		obj.emblem.global_transform = Transform3D(_surface_basis(_view_direction(origin)).rotated(Vector3.UP,0.11*sin(time*2.0)).scaled(Vector3.ONE*(0.32+sin(time*2.0)*0.028)),origin+stroke)
	for id: int in _roster_zones:
		var zone: Dictionary = _roster_zones[id]
		zone.age += delta
		var point: Vector3 = zone.point
		var axis := _orientation(Vector3(0.06,-1.0,-0.07)).rotated(Vector3.UP,0.35*float(zone.age))
		var height := 0.46+sin(float(zone.age)*1.6)*0.11 if zone.charged else 0.24
		zone.core.global_transform = Transform3D(axis.scaled_local(Vector3(0.18,0.66 if zone.charged else 0.24,0.16)),point+Vector3.UP*height)


func roster_bolt(origin: Vector3, destination: Vector3, dwell: float, late: float, skin: Dictionary, long_cast: bool, index: int) -> void:
	var distance := origin.distance_to(destination)
	if distance < 0.08 or late >= dwell:
		return
	var mode := StringName(skin.basic)
	var ink := _color(skin,"ink")
	var bright := _color(skin,"bright")
	var hue := bright.lerp(Color("#fff3d7"),0.44)
	var tail := 0.69 if long_cast else 0.46
	var width := 0.055
	var gravity := 0.12
	var profile := Vector3(0.095,0.22,0.08)
	var core_mesh := _prism
	match mode:
		&"arrow":
			core_mesh = _arrowhead
			profile = Vector3(0.10,0.29 if long_cast else 0.23,0.075)
			gravity = 0.09
		&"tracer":
			tail = 0.63
			width = 0.030 if not long_cast else 0.048
			profile = Vector3(0.047,0.27,0.047)
			gravity = 0.015
		&"cannon":
			width = 0.105
			profile = Vector3(0.18,0.29,0.13)
			gravity = 0.035
		&"disc":
			profile = Vector3(0.23,0.085,0.13)
			gravity = 0.29
		&"gem":
			profile = Vector3(0.12,0.23,0.12)
			gravity = 0.15 + float(index)*0.11
		&"sigil":
			core_mesh = _emblem(StringName(skin.motif))
			profile = Vector3(0.14,0.14,0.14)
			gravity = 0.18
		_:
			profile = Vector3(0.16,0.18,0.16)
			gravity = 0.22
	var tangent := (destination-origin).normalized()
	var shaft := _lease(_ribbon_mesh(origin,destination,gravity,width,false),RIBBON,origin,ink,hue)
	var halo: MeshInstance3D = null
	if long_cast and (_detail_scale>0.70 or mode in [&"gem",&"cannon"]) and mode in [&"gem",&"arrow",&"orb",&"cannon"]:
		halo = _lease(_ribbon_mesh(origin,destination,gravity,width*1.62,true),RIBBON,origin,ink,bright)
	var core := _lease(core_mesh, INK if mode==&"sigil" else CRYSTAL,origin,ink,bright)
	if shaft == null and core == null:
		_put(halo)
		return
	if index == 0 and late < 0.14:
		if mode == &"cannon":
			_streaks(origin,tangent,ink,hue,6,0.40,0.18,late)
			_ring(origin,tangent,0.37,ink,bright,0.17)
		elif mode == &"tracer":
			_streaks(origin,tangent,ink,hue,3,0.24,0.12,late)
		elif mode == &"arrow":
			_streaks(origin,tangent,ink,hue,2,0.24,0.14,late)
		else:
			_symbol(origin,skin,_view_direction(origin),0.28 if long_cast else 0.17,0.20,false)
	_job(dwell,late,func(t: float) -> void:
		var point := _curve(origin,destination,gravity,t)
		if shaft != null:
			_parameters(shaft,Vector4(t,maxf(0.24,tail),0.88,0.0))
		if halo != null:
			_parameters(halo,Vector4(t,tail,0.56,1.0))
		if core != null:
			var axis := _surface_basis(_view_direction(point)) if mode==&"sigil" else _orientation(tangent)
			if mode in [&"disc",&"gem"]:
				axis = axis.rotated(axis.x, t*TAU)
			core.global_transform = Transform3D(axis.scaled_local(profile),point)
			_parameters(core, Vector4(0.2+t*0.09,0.99,1.0,1.0))
	,func() -> void:
		_put(shaft)
		_put(halo)
		_put(core))


func roster_strike(origin: Vector3, target: Vector3, skin: Dictionary, active: bool, seq: int) -> void:
	var kind := StringName(skin.basic)
	var direction := Vector3(target.x-origin.x,0.0,target.z-origin.z).normalized()
	if direction.length_squared() < 0.01:
		direction = Vector3.BACK
	var reach := origin.distance_to(target)
	var slide := origin.lerp(target,minf(0.43,0.88/maxf(reach,0.8)))
	var basis := _surface_basis(Vector3.UP)
	var outward := Vector3.UP*0.92
	var scale := Vector3(0.98,0.68,1.0)
	var style := &"edge"
	var tilt := 0.42 * (-1 if seq%2==1 else 1)
	match kind:
		&"lance":
			style = &"lance"
			scale = Vector3(0.75,0.94,1.0)
			tilt *= 0.66
		&"heavy", &"maul":
			style = &"heavy"
			scale = Vector3(1.12,0.81,1.0)
		&"scythe":
			style = &"scythe"
			scale = Vector3(1.09,0.82,1.0)
		&"twin", &"knife":
			style = &"twin"
			scale = Vector3(0.75,0.62,1.0)
	var ink := _color(skin,"ink")
	var bright := _color(skin,"bright")
	var axis := Basis(direction.cross(Vector3.UP).normalized(),direction,Vector3.UP)
	basis = axis.rotated(direction,tilt).scaled_local(scale*(1.10 if active else 0.80))
	var stroke := _lease(_weapon_arc(style),INK,slide+outward,ink,bright)
	if stroke == null:
		return
	stroke.global_basis = basis
	_job(0.30 if active else 0.23,0.0,func(t: float) -> void:
		stroke.global_position = slide+outward+direction*(t*0.23)
		_parameters(stroke,Vector4(t,(1.0-smoothstep(0.30,1.0,t))*(0.91 if active else 0.77),smoothstep(0.0,0.44,t)*1.14,1.0))
	,func() -> void: _put(stroke))


func roster_contact(point: Vector3, toward: Vector3, skin: Dictionary, packet: Dictionary, route: StringName, count: int) -> void:
	var ink := _color(skin,"ink")
	var bright := _color(skin,"bright")
	var direction := toward.normalized() if toward.length_squared()>0.01 else _view_direction(point)
	if packet.get("dodged",false) or packet.get("decoy",false):
		_streaks(point-direction*0.31,direction.cross(Vector3.UP),ink,bright,2,0.24,0.16,0.0)
		return
	if float(packet.get("absorbed",0.0))>0.0:
		var shield_point := point+direction*WARD_RADIUS
		if not packet.get("roster_ward",false):
			_ring(shield_point,direction,0.42,ink,bright,0.20)
		if packet.get("vfx_piercing",false):
			_streaks(shield_point,-direction,ink,bright,4,0.52,0.22,0.0)
		if float(packet.get("amount",0.0))<=0.0:
			return
	if float(packet.get("amount",0.0))<=0.0:
		return
	var multiple := clampi(count,1,5)
	var strength := 0.31 if route in [&"strike",&"projectile"] else 0.38
	var size := (strength if not packet.get("vfx_critical",false) else 0.56) + float(multiple-1)*0.026
	if route in [&"dot",&"true_damage"]:
		_symbol(point,skin,_view_direction(point),0.18,0.25,false)
	elif route == &"execute":
		_ring(point,Vector3.UP,0.65,ink,bright,0.29)
		_streaks(point,Vector3.UP,ink,Color("#ffe4e6"),6,0.56,0.28,0.0)
	elif route in [&"detonate",&"death_splash",&"splash"]:
		_ring(point-Vector3.UP*0.38,Vector3.UP,0.63,ink,bright,0.28)
		_streaks(point,direction,ink,bright,5,0.39,0.24,0.0)
	elif route == &"hp_cost":
		_symbol(point-Vector3.UP*0.32,skin,Vector3.UP,0.43,0.32,true)
	else:
		var pieces := maxi(2,roundi((4 + int(packet.get("vfx_critical",false)))*_detail_scale))
		for i in multiple:
			var offset := (float(i)-(float(multiple)-1.0)*0.5)*0.10
			_streaks(point+_orientation(direction).x*offset,direction,ink,bright,
				pieces if i == 0 else maxi(1,roundi(2.0*_detail_scale)),size*(1.0-float(i)*0.07),0.19+float(i)*0.014,0.0)


func roster_cast(point: Vector3, skin: Dictionary) -> void:
	var signature := StringName(skin.signature)
	var radius := 0.40 if signature in [&"ritual",&"charge",&"stance"] else 0.25
	_symbol(point,skin,_view_direction(point),radius,0.42,false)
	if signature in [&"charge",&"stance"]:
		_ring(point-Vector3.UP*0.50,Vector3.UP,0.53,_color(skin,"ink"),_color(skin,"bright"),0.38)


func roster_blink(start: Vector3, end: Vector3, skin: Dictionary) -> void:
	if start.distance_squared_to(end)>0.02:
		_thread(start+Vector3.UP*0.72,end+Vector3.UP*0.91,skin,0.18,0.23,0.10)
		_symbol(start+Vector3.UP*0.37,skin,_view_direction(start),0.24,0.25,false)
	_symbol(end+Vector3.UP*0.28,skin,Vector3.UP,0.47,0.29,true)


func roster_status(point: Vector3, source: Vector3, skin: Dictionary, route: StringName, event: Dictionary, is_first: bool) -> void:
	var ink := _color(skin,"ink")
	var bright := _color(skin,"bright")
	var motif := skin
	var normal := _view_direction(point)
	var place := point+Vector3.UP*1.02
	var radius := 0.22
	var duration := 0.41
	match route:
		&"cd",&"cd_reset":
			motif = skin.merged({"motif":"bars"},true)
			place += Vector3.UP*0.18
			radius = 0.30
			if is_first and point.distance_squared_to(source)>0.30:
				_thread(source+Vector3.UP*1.05,place,skin,0.10,0.28,0.14)
		&"tempo",&"shield_tempo":
			place -= Vector3.UP*0.52
			normal = Vector3.UP
			radius = 0.42
			if is_first and point.distance_squared_to(source)>0.30 and route == &"tempo":
				_thread(source+Vector3.UP*1.03,point+Vector3.UP*0.76,skin,0.09,0.29,0.13)
		&"debuff",&"dot",&"taunt":
			var freeze: bool = &"frozen" in event.get("vfx_tags",[])
			motif = skin.merged({"motif":"frost" if freeze else skin.motif},true)
			place -= Vector3.UP*(0.66 if freeze else 0.18)
			normal = Vector3.UP if freeze else normal
			radius = 0.41 if freeze else 0.27
			if freeze:
				for i in 3:
					var n := Vector3(cos(i*TAU/3.0),0.1,sin(i*TAU/3.0))
					_fleck(point+n*0.28,n*0.20+Vector3.UP*0.38,ink,bright,0.35,0.36,0.0)
		&"cleanse":
			_ring(place,normal,0.43,ink,bright,0.26)
			_streaks(place,normal,ink,bright,4,0.32,0.24,0.0)
			motif = skin.merged({"motif":"chevron"},true)
		&"retaliate",&"heal_ready",&"heal_ready_used",&"next_hit":
			place -= Vector3.UP*0.23
			radius = 0.30
		&"damage_share":
			if point.distance_squared_to(source)>0.02:
				_thread(source+Vector3.UP*1.01,place,skin,0.12,0.27,0.16)
			radius = 0.27
		&"knockback":
			roster_blink(source,point,skin)
			return
		&"charge_meter",&"activity":
			radius = 0.18 if float(event.get("level",0)) < float(event.get("maximum",1)) else 0.30
			duration = 0.25
	_symbol(place,motif,normal,radius,duration,normal.y>0.95)


func roster_heal_arc(source: Vector3, target: Vector3, skin: Dictionary, seconds: float, late: float) -> void:
	var tints := skin.merged({"bright":_color(skin,"bright").lerp(Color("#b1fada"),0.34)},true)
	if source.distance_squared_to(target) >= 0.25 and late < seconds:
		_thread(source,target,tints,0.075,seconds-late,0.30)


func roster_lifeforce(source: Vector3, target: Vector3, skin: Dictionary) -> void:
	_thread(source,target,skin.merged({"ink":Color("#4a2346"),"bright":Color("#d082b7")},true),0.072,0.24,0.10)


func roster_heal_avail(point: Vector3, skin: Dictionary, phase: StringName) -> void:
	var quiet := phase in [&"hot",&"reaction",&"lifesteal"]
	var ink := _color(skin,"ink").lerp(Color("#1b8269"),0.48)
	var bright := _color(skin,"bright").lerp(Color("#b7ffdc"),0.50)
	var desc := skin.merged({"ink":ink,"bright":bright},true)
	_orbit(point+Vector3.UP*0.18,ink,bright,0.44 if quiet else 0.63,0.45 if quiet else 0.55,0.62 if quiet else 0.96,true)
	_symbol(point+Vector3.UP*0.69,desc,_view_direction(point),0.20 if quiet else 0.33,0.49,false)
	if not quiet:
		_glyph(point+Vector3.UP*1.29,"+",0.24,Color("#19594b"),bright,0.27,0.47)


func roster_field(id: int, cells: Array, world: Callable, enemy: bool, center: Vector3, skin: Dictionary, shape: StringName, to_contact:=0.0) -> void:
	if shape != &"global":
		area_preview(id,cells,world,enemy,skin)
	else:
		# Aim is global, but a full-board transparent mask makes every other event unreadable.
		_symbol(center+Vector3.UP*0.05,skin,Vector3.UP,1.05,0.49,true)
	_symbol(center+Vector3.UP*0.067,skin,Vector3.UP,0.53,0.53,true)
	if to_contact>0.18 and shape==&"square" and skin.motif in ["orbit","frost"]:
		var sample := skin
		var orbit: bool = skin.motif == "orbit"
		var speed := 0.22 if orbit else 0.27
		_job(maxf(0.02,to_contact-speed),0.0,func(t: float) -> void:
			if t >= 1.0:
				for i in (1 if orbit else maxi(1,roundi(3.0*_detail_scale))):
					var ground := center + Vector3(cos(i*2.1)*0.17,0.12,sin(i*2.1)*0.17)
					roster_bolt(ground+Vector3.UP*2.16,ground,speed,0.0,
						sample.merged({"basic":"cannon" if orbit else "gem"},true),true,i))


func roster_resolve_field(id: int, center: Vector3, skin: Dictionary, shape: StringName, has_damage: bool, critical: bool) -> void:
	var parts: Array = _areas.get(id,[])
	if parts.size() == 2:
		_job(0.40,0.0,func(t: float) -> void:
			if _areas.get(id,[]) == parts:
				var a := 1.0-smoothstep(0.29,1.0,t)
				_parameters(parts[0],Vector4(t,a,0.63*(1.0-t),0.0))
				_parameters(parts[1],Vector4(t,a,0.69*(1.0-t),1.0))
		,func() -> void: _release_area(id) if _areas.get(id,[]) == parts else null)
	var ink := _color(skin,"ink")
	var light := _color(skin,"bright")
	var mode := StringName(skin.motif)
	if not has_damage:
		_symbol(center+Vector3.UP*0.48,skin,_view_direction(center),0.71,0.52,false)
		return
	match mode:
		&"orbit":
			_streaks(center+Vector3.UP*0.34,Vector3.UP,ink,light,5,0.40,0.22,0.0)
			_ring(center+Vector3.UP*0.05,Vector3.UP,1.10,ink,light,0.37)
		&"frost",&"thorn":
			for j in maxi(3,roundi(5.0*_detail_scale)):
				var side := Vector3(cos(j*TAU/5.0),0.0,sin(j*TAU/5.0))
				_fleck(center+Vector3.UP*0.14+side*0.23,side*0.22+Vector3.UP*(0.35+(j%3)*0.18),ink,light,0.48,0.38,0.0)
			_ring(center+Vector3.UP*0.06,Vector3.UP,0.95,ink,light,0.33)
		&"petal",&"planet":
			_symbol(center+Vector3.UP*0.42,skin,Vector3.UP,0.92,0.40,false)
			_ring(center+Vector3.UP*0.05,Vector3.UP,1.06,ink,light,0.32)
		&"tile":
			for j in (8 if critical else 4):
				var side := Vector3(cos(j*TAU/8.0+0.3),0.0,sin(j*TAU/8.0+0.3))
				_fleck(center+Vector3.UP*0.34+side*0.28,side*0.62+Vector3.UP*0.33,ink,light,0.33,0.35,0.0)
		_:
			_streaks(center+Vector3.UP*0.33,Vector3.UP,ink,light,5,0.64 if shape==&"global" else 0.44,0.28,0.0)
	_symbol(center+Vector3.UP*0.067,skin,Vector3.UP,0.87 if critical else 0.67,0.41,true)


func roster_long_cut(origin: Vector3, finish: Vector3, shape: StringName, skin: Dictionary) -> void:
	match shape:
		&"line":
			_thread(origin+Vector3.UP*0.79,finish+Vector3.UP*0.88,skin,0.27,0.31,0.05)
		&"cross":
			var size := 0.91
			for n in [Vector3.RIGHT, Vector3.FORWARD]:
				var extent: Vector3 = n*size
				_thread(finish-extent+Vector3.UP*0.70,finish+extent+Vector3.UP*0.78,skin,0.17,0.24,0.04)
		&"global":
			_thread(origin+Vector3.UP*1.65,finish+Vector3.UP*0.41,skin,0.29,0.36,0.05)
		_:
			roster_strike(origin,finish,skin,true,0)


func roster_summon(id: int, point: Vector3, skin: Dictionary) -> void:
	roster_expire(id,false)
	var ink := _color(skin,"ink")
	var bright := _color(skin,"bright")
	var shape := StringName(skin.motif)
	var core := _lease(_prism,CRYSTAL,point+Vector3.UP*0.50,ink,bright,true)
	var emblem := _lease(_emblem(shape),INK,point+Vector3.UP*0.5,ink,bright,true)
	var size := Vector3(0.20,0.41,0.20)
	if shape == &"quill":
		size = Vector3(0.31,0.23,0.24)
	elif shape == &"mask":
		size = Vector3(0.28,0.29,0.29)
	core.scale = size
	_parameters(core,Vector4(0.12,1.0,0.0,1.0))
	_parameters(emblem,Vector4(0.13,0.87,1.13,0.0))
	_roster_totems[id] = {"core":core,"emblem":emblem,"point":point,"age":0.0,"skin":skin}
	_symbol(point+Vector3.UP*0.08,skin,Vector3.UP,0.65,0.43,true)


func roster_totem_origin(id: int, fallback: Vector3) -> Vector3:
	var totem: Dictionary = _roster_totems.get(id,{})
	return fallback if totem.is_empty() else totem.core.global_position


func roster_expire(id: int, animate: bool) -> void:
	if not _roster_totems.has(id):
		return
	var obj: Dictionary = _roster_totems[id]
	_put(obj.core)
	_put(obj.emblem)
	_roster_totems.erase(id)
	if animate:
		_symbol(obj.point+Vector3.UP*0.42,obj.skin,_view_direction(obj.point),0.44,0.29,false)


func roster_zone(id: int, point: Vector3, skin: Dictionary, sword: bool) -> void:
	if id <= 0 or _roster_zones.has(id):
		return
	var core := _lease(_prism,CRYSTAL,point+Vector3.UP*0.38,_color(skin,"ink"),_color(skin,"bright"),true)
	_parameters(core,Vector4(0.16,0.62,1.0,1.0))
	_roster_zones[id] = {"core":core,"point":point,"age":0.0,"charged":sword}
	_symbol(point+Vector3.UP*0.055,skin,Vector3.UP,0.57,0.48,true)


func roster_zone_end(id: int) -> void:
	if _roster_zones.has(id):
		_put(_roster_zones[id].core)
		_roster_zones.erase(id)


func _thread(start: Vector3, finish: Vector3, skin: Dictionary, width: float, seconds: float, rise: float) -> void:
	if start.distance_squared_to(finish)<0.007:
		return
	var line := _lease(_ribbon_mesh(start,finish,rise,width,false),RIBBON,start,_color(skin,"ink"),_color(skin,"bright"))
	if line == null:
		return
	_job(seconds,0.0,func(t: float) -> void:
		_parameters(line,Vector4(t,0.67,(1.0-smoothstep(0.67,1.0,t))*0.91,1.0))
	,func() -> void: _put(line))


func _symbol(point: Vector3, skin: Dictionary, normal: Vector3, size: float, seconds: float, flat: bool) -> void:
	var node := _lease(_emblem(StringName(skin.motif)),INK,point,_color(skin,"ink"),_color(skin,"bright"))
	if node == null:
		return
	var basis := _surface_basis(normal)
	_job(seconds,0.0,func(t: float) -> void:
		var ratio := size*(0.57+0.43*smoothstep(0.0,0.34,t))
		var motion := Vector3.UP*(0.20*t if not flat else 0.0)
		node.global_transform = Transform3D(basis.scaled_local(Vector3.ONE*ratio),point+motion)
		_parameters(node,Vector4(t,smoothstep(0.0,0.11,t)*(1.0-smoothstep(0.60,1.0,t)),smoothstep(0.0,0.31,t)*1.12,0.0))
	,func() -> void: _put(node))


static func _surface_basis(direction: Vector3) -> Basis:
	var n := direction.normalized() if direction.length_squared()>0.01 else Vector3.BACK
	var helper := Vector3.FORWARD if absf(n.y)>0.96 else Vector3.UP
	var x := helper.cross(n).normalized()
	return Basis(x,n.cross(x).normalized(),n)


static func _color(skin: Dictionary,k: String) -> Color:
	return Color(skin.get(k,Color.WHITE))



func _weapon_arc(style: StringName) -> ArrayMesh:
	if _arcs.has(style):
		return _arcs[style]
	var b := SurfaceTool.new()
	b.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stream: Array = []
	match style:
		&"lance":
			stream.append(_sweep(Vector2(0,-0.12),0.34,0.82,0.22,2.81,11,0.07))
			stream.append(PackedVector2Array([Vector2(-0.05,-0.49),Vector2(-0.11,0.34),Vector2(0.02,0.89)]))
		&"heavy":
			stream.append(_sweep(Vector2(0,-0.27),0.96,0.86,0.01,3.15,16,0.0))
			stream.append(_sweep(Vector2(0,-0.25),0.78,0.68,0.29,2.58,13,0.0))
		&"scythe":
			stream.append(_sweep(Vector2(-0.06,-0.47),1.0,1.36,-0.20,3.03,17,0.14))
			stream.append(_sweep(Vector2(-0.13,-0.41),0.73,1.10,-0.15,2.58,15,0.19))
		&"twin":
			stream.append(_sweep(Vector2(-0.38,-0.09),0.58,0.64,0.06,2.89,13,-0.41))
			stream.append(_sweep(Vector2(0.29,-0.18),0.61,0.68,0.22,2.91,13,0.26))
		_:
			stream.append(_sweep(Vector2(-0.12,-0.25),0.84,0.84,0.07,3.13,17,0.24))
	for j in stream.size():
		var path: PackedVector2Array = stream[j]
		for i in path.size()-1:
			var phase := float(i)/float(path.size()-1)
			var dusk := 0.037+sin(phase*PI)*((0.20 if style == &"heavy" else 0.13) if j == 0 else 0.05)
			_stroke(b,path[i],path[i+1],dusk,phase,float(i+1)/float(path.size()-1))
	var result := b.commit()
	_arcs[style] = result
	return result


func _emblem(style: StringName) -> ArrayMesh:
	if _symbols.has(style):
		return _symbols[style]
	var b := SurfaceTool.new()
	b.begin(Mesh.PRIMITIVE_TRIANGLES)
	var splines: Array = []
	var thickness := 0.078
	match style:
		&"kite":
			splines.append(_polygon(4,0.99,PI*0.5,Vector2.ZERO,Vector2(0.76,1.0)))
			splines.append(_polygon(4,0.55,PI*0.5))
		&"quill":
			splines.append(_sweep(Vector2(0.11,-0.10),0.48,0.91,0.38,5.68,16,-0.46))
			splines.append(PackedVector2Array([Vector2(-0.47,-0.87),Vector2(0.50,0.75)]))
			for i in 3:
				var x := float(i)*0.22
				splines.append(PackedVector2Array([Vector2(-0.29+x,x-0.68),Vector2(-0.66+x,x-0.14)]))
		&"crescent":
			splines.append(_sweep(Vector2.ZERO,0.92,0.91,0.33,5.15,20,0.58))
			splines.append(_sweep(Vector2(0.27,0.03),0.70,0.76,0.54,4.73,17,0.51))
		&"thorn":
			splines.append(_polygon(3,0.91,PI*0.5))
			for i in 3:
				var n := Vector2.from_angle(i*TAU/3.0+PI*0.5)
				splines.append(PackedVector2Array([n*1.13,n*0.61+n.orthogonal()*0.31,n*0.22]))
		&"planet",&"orbit":
			splines.append(_sweep(Vector2.ZERO,0.98,0.34,0.0,TAU,24,0.63 if style == &"planet" else -0.40))
			splines.append(_sweep(Vector2.ZERO,0.53,0.60,0.0,TAU,22,0))
			splines.append(_polygon(4,0.15,PI/2.0,Vector2(0.68,-0.41)))
		&"flower",&"petal":
			var count := 5 if style == &"flower" else 6
			for i in count:
				var rot := float(i)*TAU/float(count)
				splines.append(_sweep(Vector2.from_angle(rot)*0.47,0.40,0.23 if style == &"flower" else 0.32,0,TAU,11,rot))
		&"music":
			splines.append(_sweep(Vector2(-0.29,-0.35),0.30,0.22,0,TAU,14,0.22))
			splines.append(PackedVector2Array([Vector2(-0.03,-0.33),Vector2(0.02,0.78),Vector2(0.54,0.56),Vector2(0.72,0.40)]))
		&"flame":
			splines.append(PackedVector2Array([Vector2(-0.25,-0.89),Vector2(-0.66,-0.40),Vector2(-0.56,0.24),
				Vector2(-0.34,0.09),Vector2(0.43,0.96),Vector2(0.39,0.29),Vector2(0.71,0.42),Vector2(0.61,-0.58),Vector2(-0.25,-0.89)]))
			splines.append(PackedVector2Array([Vector2(-0.21,-0.55),Vector2(0.08,-0.29),Vector2(0.24,0.18),Vector2(0.34,-0.38)]))
		&"lattice":
			splines.append(_polygon(4,0.98,0))
			splines.append(PackedVector2Array([Vector2(-0.72,-0.41),Vector2(-0.075,-0.07),Vector2(-0.22,0.24),Vector2(0.71,0.54)]))
			splines.append(PackedVector2Array([Vector2(-0.49,0.22),Vector2(-0.02,0.11),Vector2(0.26,-0.49)]))
		&"frost":
			for i in 6:
				var n := Vector2.from_angle(i*TAU/6.0)
				var w := n.orthogonal()
				splines.append(PackedVector2Array([n*0.16,n*0.91]))
				splines.append(PackedVector2Array([n*0.72+w*0.23,n*0.60,n*0.72-w*0.23]))
		&"coin",&"gem":
			splines.append(_polygon(8 if style==&"coin" else 5,0.94,0.38))
			splines.append(_polygon(4,0.48,0,Vector2.ZERO,Vector2(0.76,0.76)))
		&"dove",&"fang",&"butterfly":
			var scale := 0.84 if style == &"butterfly" else 0.57
			for side: float in [-1.0,1.0]:
				var curve := PackedVector2Array([Vector2(0.04*side,-0.52),Vector2(0.19*side,0.07),
					Vector2(0.72*side,scale),Vector2(0.98*side,0.14 if style == &"fang" else scale*0.71),Vector2(0.71*side,-0.43),Vector2(0.27*side,-0.35)])
				splines.append(curve)
			if style == &"butterfly":
				splines.append(PackedVector2Array([Vector2(-0.18,0.40),Vector2(0,0.13),Vector2(0.19,0.40)]))
		&"box",&"tile",&"pixel":
			if style != &"pixel":
				splines.append(_polygon(4,1.10,PI*0.25,Vector2.ZERO,Vector2(0.92,0.80)))
			for i in 4:
				var point := Vector2((i%2)*0.67-0.335, floorf(i/2.0)*0.63-0.32)
				splines.append(_polygon(4,0.20 if style == &"pixel" else 0.086,PI*0.25,point))
		&"star":
			var pts := PackedVector2Array()
			for i in 11:
				pts.append(Vector2.from_angle(i*TAU/10.0+PI*0.5)*(0.97 if i%2==0 else 0.33))
			splines.append(pts)
		&"fish",&"eye",&"mask":
			var scale := 0.52 if style == &"mask" else 0.40
			splines.append(_sweep(Vector2.ZERO,0.88,scale,0,PI,16,0))
			splines.append(_sweep(Vector2.ZERO,0.88,scale,PI,TAU,16,0))
			if style == &"fish":
				splines.append(PackedVector2Array([Vector2(-0.88,0),Vector2(-1.09,0.39),Vector2(-1.07,-0.39),Vector2(-0.88,0)]))
			elif style == &"eye":
				splines.append(_polygon(4,0.38,0))
			else:
				for x: float in [-0.39,0.39]:
					splines.append(_polygon(4,0.18,0,Vector2(x,0.04)))
		&"crown":
			splines.append(PackedVector2Array([Vector2(-0.71,-0.43),Vector2(-0.92,0.43),Vector2(-0.39,0.12),
				Vector2(0,0.81),Vector2(0.39,0.12),Vector2(0.92,0.43),Vector2(0.71,-0.43),Vector2(-0.71,-0.43)]))
		&"bars",&"chevron",&"lance":
			for i in 3:
				var x := float(i)*0.52-0.52
				splines.append(PackedVector2Array([Vector2(x-0.29,-0.46),Vector2(x+0.21,0.02),Vector2(x-0.29,0.51)]))
		&"spiral":
			var curls := PackedVector2Array()
			for i in 26:
				var t := float(i)/25.0
				curls.append(Vector2.from_angle(t*TAU*1.4)*(t*0.86))
			splines.append(curls)
		_:
			splines.append(_polygon(6,0.91,0.19))
			splines.append(_polygon(3,0.57,PI*0.5))
	for poly: PackedVector2Array in splines:
		for i in poly.size()-1:
			_stroke(b,poly[i],poly[i+1],thickness,float(i)/float(poly.size()-1),float(i+1)/float(poly.size()-1))
	var mesh := b.commit()
	_symbols[style] = mesh
	return mesh


static func _stroke(b: SurfaceTool, a: Vector2, c: Vector2, thickness: float, u0: float, u1: float) -> void:
	var step := (c-a).orthogonal().normalized()*thickness
	var p := a-step
	var q := c-step
	var h := c+step
	var j := a+step
	_face(b,Vector3(p.x,p.y,0),Vector3(q.x,q.y,0),Vector3(h.x,h.y,0),Vector2(u0,0),Vector2(u1,0),Vector2(u1,1),Vector3.BACK)
	_face(b,Vector3(p.x,p.y,0),Vector3(h.x,h.y,0),Vector3(j.x,j.y,0),Vector2(u0,0),Vector2(u1,1),Vector2(u0,1),Vector3.BACK)


static func _sweep(center: Vector2, rx: float, ry: float, lo: float, hi: float, samples: int, rotate: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in samples+1:
		var theta := lerpf(lo,hi,float(i)/float(samples))
		points.append(center+Vector2(cos(theta)*rx,sin(theta)*ry).rotated(rotate))
	return points


static func _polygon(count: int, radius: float, rotation: float, center:=Vector2.ZERO, shape:=Vector2.ONE) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in count+1:
		var angle := rotation+i*TAU/float(count)
		points.append(center+Vector2.from_angle(angle)*shape*radius)
	return points

