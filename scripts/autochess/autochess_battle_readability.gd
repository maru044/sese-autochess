extends Node3D
## Authored combat readability cues. A separate, keyed layer: one marker per fact,
## never one slot per decorative shard. The ordinary 98-slot pool is unchanged.
const INK := preload("res://shaders/vfx/vfx_battle_readability.gdshader")
const FAMILIES := {&"ganyu":0, &"mona":1, &"nicole":2, &"miyabi":3, &"fu_xuan":4,
	&"silver_wolf":6, &"himeko":7, &"ningguang":8, &"caesar":9, &"kokomi":10, &"lynette":11,
	&"kafka":13,&"yanagi":14,&"black_swan":15,&"eula":16,&"yae_miko":17,&"stelle":18,
	&"ayaka":19,&"raiden_shogun":20,&"huahuo":21,&"tingyun":22,&"ruan_mei":23,&"barbara":24,
	&"layla":26,&"seele":27,&"acheron":28,&"feixiao":29,&"shenhe":30,&"firefly":31,
	&"rosaria":32,&"xianyun":34,&"jingliu":36,&"noelle":37,&"keqing":38,&"bronya":39,
	&"faruzan":42,&"furina":44,&"herta":46,&"yukong":47,&"yoimiya":48}
const WIND_AP := 43
const FANFARE := 45
const BOW := 48
const FROST_LANCE := 33
const HASTE := 35
const CLOUD_HEAL := 40
const UNMARKED := 41
const CLOCK := 25
const DIAL_SOURCES := [&"huahuo",&"tingyun",&"raiden_shogun",&"seele",&"acheron"]
const LAYER_FAMILIES := {&"burn":7,&"shock":12,&"thread":13,&"arcana":15}
const COLORS := [Color("#097cb5"),Color("#4636be"),Color("#a00b83"),Color("#1779b9"),Color("#b52b79"),Color("#b52b79"),
	Color("#3634b2"),Color("#cc350d"),Color("#ad6208"),Color("#94631b"),Color("#007c95"),Color("#047672"),Color("#6231b7"),
	Color("#b01259"),Color("#7445cb"),Color("#533c96"),Color("#176fbe"),Color("#b22e78"),Color("#c8491f"),
	Color("#1877c2"),Color("#6632c9"),Color("#cd2052"),Color("#b76009"),Color("#037564"),Color("#2055c9"),Color("#36457d"),
	Color("#3559bf"),Color("#8326b8"),Color("#9e124c"),Color("#008067"),Color("#0c86b0"),Color("#258442"),
	Color("#af265b"),Color("#1764b8"),Color("#077568"),Color("#006d9e"),Color("#244da7"),
	Color("#9b5718"),Color("#7227ca"),Color("#25488e"),Color("#008269"),Color("#704081"),
	Color("#076969"),Color("#008263"),Color("#12428d"),Color("#3b40ad"),Color("#6f289d"),
	Color("#135f59"),Color("#be3711")]
const LIGHTS := [Color("#b9ffff"),Color("#ebceff"),Color("#ffb3eb"),Color("#c8ffff"),Color("#ffcced"),Color("#ffe5a5"),
	Color("#68ffff"),Color("#ffe997"),Color("#fff390"),Color("#ffec87"),Color("#acffed"),Color("#aeffeb"),Color("#f0b8ff"),
	Color("#ffbed7"),Color("#f8d9ff"),Color("#ead7ff"),Color("#c3faff"),Color("#ffd1e8"),Color("#ffea9b"),
	Color("#c8ffff"),Color("#f7d0ff"),Color("#ffd6d8"),Color("#fff389"),Color("#b7ffdd"),Color("#dffaff"),Color("#fff29d"),
	Color("#fff6b2"),Color("#ffbcfa"),Color("#ffaccb"),Color("#c7fff1"),Color("#ddffff"),Color("#edff99"),
	Color("#ffe4a0"),Color("#b3faff"),Color("#e3ff98"),Color("#b7ffff"),Color("#b6f6ff"),
	Color("#fff592"),Color("#f8beff"),Color("#d6eeff"),Color("#beffcc"),Color("#ffe3ff"),
	Color("#b6ffff"),Color("#eeff93"),Color("#b5faff"),Color("#ffed99"),Color("#f9bdff"),
	Color("#ffdd89"),Color("#ffef91")]
# The caster seal and the outer rim share a colour but not a silhouette.
const RIM_INSET := {0:0.449,1:0.472,2:0.399,3:0.429,7:0.395,8:0.459,15:0.420,16:0.467,19:0.418,20:0.465,32:0.398,33:0.468,36:0.432,42:0.461,46:0.40}
var _surface := ShaderMaterial.new()
var _quad := QuadMesh.new()
var _active := {}
var _pool: Array[MeshInstance3D] = []
var _badges := {}
var _zones := {}
var _crossings := {}
var _contacts := {}
var _layers := {}
var _swords := {}
var _flashes := {}

func _ready() -> void:
	_surface.shader = INK
	_surface.render_priority = 9
	_quad.size = Vector2.ONE
	set_process(false)


func _acquire(key: String, mesh: Mesh, family: int, mode: int) -> MeshInstance3D:
	_release(key)
	var node: MeshInstance3D
	if _pool.is_empty():
		node = MeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.material_override = _surface
		add_child(node)
	else:
		node = _pool.pop_back()
	node.mesh = mesh
	node.transform = Transform3D.IDENTITY
	node.set_instance_shader_parameter(&"hue",COLORS[family])
	node.set_instance_shader_parameter(&"shine",LIGHTS[family])
	node.set_instance_shader_parameter(&"badge",Vector2.ZERO)
	node.set_instance_shader_parameter(&"stack_count",0.0)
	node.set_instance_shader_parameter(&"cue",Vector4(mode,family,0.0,1.0))
	node.show()
	_active[key] = {"node":node,"family":family,"mode":mode,"seconds":0.0,"age":0.0}
	return node


func _release(key: String) -> void:
	if not _active.has(key):
		return
	var node: MeshInstance3D = _active[key].node
	node.hide()
	node.mesh = null
	_pool.append(node)
	_active.erase(key)


func clear() -> void:
	for key: String in _active.keys():
		_release(key)
	_badges.clear()
	_zones.clear()
	_crossings.clear()
	_contacts.clear()
	_swords.clear()
	_flashes.clear()
	_layers.clear()
	set_process(false)


func _animate(key: String, seconds: float, age := 0.0) -> void:
	var fx: Dictionary = _active[key]
	fx.seconds = maxf(0.01,seconds)
	fx.age = age
	set_process(true)
	_sample(fx,clampf(age/fx.seconds,0.0,1.0))


func _sample(fx: Dictionary,t: float) -> void:
	if fx.age<0.0:
		fx.node.set_instance_shader_parameter(&"cue",Vector4(fx.mode,fx.family,0,0))
		return
	var strength := 1.0-smoothstep(0.65,1.0,t)
	if fx.mode == 0:
		strength *= smoothstep(0.0,0.12,t)
		if fx.family==8:
			strength *= 0.48
	elif fx.mode == 1:
		strength = 1.0-smoothstep(0.88,1.0,t)
	elif fx.mode==2 and fx.family in [28,29,38]:
		strength = 1.0
	elif fx.mode == 2 and fx.family not in [19,20]:
		strength = 1.0-smoothstep(0.34,1.0,t)
	fx.node.set_instance_shader_parameter(&"cue",Vector4(fx.mode,fx.family,t,strength))


func _process(delta: float) -> void:
	var animating := false
	for key: String in _active.keys():
		var fx: Dictionary = _active[key]
		if fx.seconds <= 0.0:
			continue
		fx.age += delta
		if fx.age >= fx.seconds:
			_release(key)
		else:
			_sample(fx,fx.age/fx.seconds)
			animating = true
	set_process(animating)


func _disc(key: String, point: Vector3, family: int, mode: int, size: float, flat := false) -> void:
	var node := _acquire(key,_quad,family,mode)
	var view: Vector3 = Vector3.UP if flat else get_parent()._view_direction(point)
	var axis: Basis = get_parent()._surface_basis(view)
	node.global_transform = Transform3D(axis.scaled_local(Vector3(size,size,1.0)),point)


func _guide(key: String, start: Vector3, finish: Vector3, family: int, seconds: float, late: float, rise: float, width: float) -> void:
	if start.distance_squared_to(finish)<0.012 or late>=seconds:
		return
	var mesh: ArrayMesh = get_parent()._ribbon_mesh(start,finish,rise,width,false)
	var line := _acquire(key,mesh,family,1)
	line.global_position = start
	_animate(key,seconds,late)


func _perimeter(key: String, cells: Array, world: Callable, family: int) -> void:
	if cells.is_empty():
		return
	var base: Vector3 = world.call(cells[0])
	var east: Vector3 = world.call(Vector2i.RIGHT)-world.call(Vector2i.ZERO)
	var south: Vector3 = world.call(Vector2i.DOWN)-world.call(Vector2i.ZERO)
	var mask := {}
	for tile: Vector2i in cells:
		mask[tile]=true
	var brush := SurfaceTool.new()
	brush.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tile: Vector2i in cells:
		var pos: Vector3 = world.call(tile)-base
		for side: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			if mask.has(tile+side):
				continue
			var normal := east*side.x+south*side.y
			var along := east if side.x==0 else south
			get_parent()._quad(brush,pos+normal*RIM_INSET[family],along*0.50,normal*0.050)
	var rim := _acquire(key,brush.commit(),family,0)
	rim.global_position = base+Vector3.UP*(0.040+0.002*family)


func field(ch: StringName, row: Dictionary, origin: Vector3, world: Callable, duration: float, late: float, tick: int) -> void:
	if ch not in [&"ganyu",&"mona",&"nicole",&"miyabi",&"himeko",&"black_swan",&"eula"]:
		return
	var family: int = FAMILIES[ch]
	var center: Vector3 = world.call(row.cell)
	var id := int(row.get("vfx_zone",0))
	var repeat := id>0 and (int(row.get("vfx_zone_end",tick))<=tick or _zones.has(id))
	var key := "field:%d:%s" % [row.source_id,row.cell]
	var cells: Array = row.get("vfx_cells",row.get("cells",[]))
	if cells.is_empty():
		return
	_perimeter(key,cells,world,family)
	_animate(key,duration+0.52,late)
	if repeat:
		if ch==&"eula":
			var tip := center+Vector3.UP*1.88
			_guide(key+":cut",tip,center+Vector3.UP*0.05,16,duration+0.04,late,0.0,0.235)
			_disc(key+":release",center+Vector3.UP*0.13,16,6,1.83,true)
			_animate(key+":release",duration+0.31,late)
		# The second impact originates from the standing seal, never from a dead caster.
		return
	if ch==&"himeko":
		# A high targeting beacon, then a vertical pulse. Leave the low orbit to Mona.
		var beacon := center+Vector3.UP*2.10
		_disc(key+":source",origin,7,4,0.63)
		_animate(key+":source",duration*0.87,late)
		_guide(key+":guide",origin,beacon,7,duration*0.79,late,0.54,0.12)
		_disc(key+":seal",beacon,7,4,0.89)
		_animate(key+":seal",duration+0.18,late)
		_guide(key+":drop",beacon,center+Vector3.UP*0.07,7,duration+0.07,late,0.0,0.16)
		return
	var end := center+Vector3.UP*(1.84 if ch==&"ganyu" else 0.28)
	var height := 0.72 if ch==&"ganyu" else (0.12 if ch==&"miyabi" else 0.59)
	_disc(key+":source",origin,family,4,0.73)
	_animate(key+":source",duration*0.85,late)
	_guide(key+":guide",origin,end,family,duration,late,height,0.113)
	_disc(key+":seal",end,family,4,0.94,ch!=&"ganyu")
	_animate(key+":seal",duration+0.22,late)


func resolve_zone(row: Dictionary, world: Callable, tick: int) -> void:
	var id := int(row.get("vfx_zone",0))
	if id<=0:
		return
	var key := "ice:%d" % id
	if int(row.get("vfx_zone_end",tick))<=tick:
		_zones.erase(id)
		_release(key)
		_release(key+":seal")
	else:
		_zones[id]=true
		_perimeter(key,row.vfx_cells,world,0)
		_active[key].node.set_instance_shader_parameter(&"cue",Vector4(0.0,0.0,0.1,0.62))
		_disc(key+":seal",world.call(row.cell)+Vector3.UP*0.068,0,6,1.18,true)


func contact(ch: StringName, source_id: int, target_id: int, point: Vector3, hit: Dictionary) -> void:
	if not FAMILIES.has(ch) or hit.is_empty() or hit.get("dodged",false) or hit.get("decoy",false):
		return
	if hit.get("vfx_redirected",false) or hit.get("vfx_bypass",false) or float(hit.get("amount",0.0))+float(hit.get("absorbed",0.0))<=0.0:
		return
	var pair := Vector2i(source_id,target_id)
	if _contacts.has(pair):
		return
	_contacts[pair]=true
	var key := "contact:%d:%d" % [source_id,target_id]
	var normal: Vector3 = get_parent()._view_direction(point)
	var family: int = FROST_LANCE if ch==&"rosaria" else FAMILIES[ch]
	var shield_only := float(hit.get("amount",0.0))<=0.0
	if ch==&"himeko":
		point += Vector3.UP*0.31
	if ch==&"keqing":
		var cuts := clampi(int(hit.get("vfx_packets",1)),1,3)
		_disc(key,point+normal*(0.78 if shield_only else 0.47),family,2,1.76)
		_active[key].node.set_instance_shader_parameter(&"stack_count",float(cuts))
		_animate(key,0.158*cuts)
		return
	if ch in [&"acheron",&"feixiao"]:
		var passes := clampi(int(hit.get("vfx_packets",1)),1,5 if family==29 else 2)
		_disc(key,point+normal*(0.77 if shield_only else 0.41),family,2,1.58 if family==29 else 1.41)
		_active[key].node.set_instance_shader_parameter(&"stack_count",float(passes))
		_animate(key,passes*(0.106 if family==29 else 0.172))
		return
	if ch in [&"ayaka",&"raiden_shogun"]:
		# One keyed plane, not three impacts leased from the fragment pool.
		_disc(key,point+normal*(0.77 if shield_only else 0.35),family,2,1.27 if family==19 else 1.55)
		var count := clampi(int(hit.get("vfx_packets",1)),1,3) if family==19 else 1
		_active[key].node.set_instance_shader_parameter(&"stack_count",float(count))
		_animate(key,0.145*count if family==19 else 0.40)
		return
	_disc(key,point+normal*(0.75 if shield_only else 0.31),family,2,0.67 if shield_only else 0.82)
	_animate(key,0.39)


# Shape cells are emitted in scan order, not in order of travel.
static func slash_end(row: Dictionary) -> Vector2i:
	var end: Vector2i = row.origin
	var step: Vector2i = (row.cell-row.origin).sign()
	if step==Vector2i.ZERO:
		return end
	for i in row.cells.size():
		if not row.cells.has(end+step):
			break
		end += step
	return end


func slash(ch: StringName, row: Dictionary, world: Callable, duration: float, late: float) -> void:
	if row.cells.is_empty():
		return
	var family: int = FAMILIES[ch]
	var key := "slash:%d"%row.source_id
	var origin: Vector3 = world.call(row.origin)
	# A fan converges on its primary tile, not the last square on the diagonal.
	var finish: Vector3 = world.call(row.cell if ch==&"jingliu" else slash_end(row))
	_perimeter(key,row.cells,world,family)
	_animate(key,duration+0.43,late)
	_disc(key+":source",origin+Vector3.UP*0.94,family,4,0.74)
	_animate(key+":source",duration,late)
	if not finish.is_equal_approx(origin):
		_guide(key+":edge",origin+Vector3.UP*0.84,finish+Vector3.UP*0.41,family,
			duration+0.12,late,0.045,0.207 if family==19 else 0.289)


func wind_window(row: Dictionary, start: Vector3, world: Callable, seconds: float, late: float) -> void:
	if row.vfx_cells.is_empty():
		return
	var key := "wind:%d"%row.source_id
	var destination: Vector3 = world.call(row.cell)+Vector3.UP*0.19
	_perimeter(key,row.vfx_cells,world,42)
	_animate(key,seconds+0.39,late)
	_disc(key+":feather",start,WIND_AP,4,0.75)
	_animate(key+":feather",seconds,late)
	_guide(key+":path",start,destination,42,seconds,late,0.39,0.141)
	_disc(key+":lock",destination,42,4,1.28,true)
	_animate(key+":lock",seconds+0.17,late)


func hammer(row: Dictionary, world: Callable, seconds: float, late: float) -> void:
	if row.vfx_cells.is_empty():
		return
	var key := "hammer:%d"%row.source_id
	var center: Vector3 = world.call(row.cell)
	_perimeter(key,row.vfx_cells,world,46)
	_animate(key,seconds+0.35,late)
	var empowered := bool(row.get("vfx_low_hp",false))
	# The same perimeter is used either way; the double wave is a modifier,
	# never a larger hitbox, a second hit or a critical hit.
	_disc(key+":spin",center+Vector3.UP*0.123,46,6,world.call(Vector2i.RIGHT).distance_to(world.call(Vector2i.ZERO))*3.0,true)
	_active[key+":spin"].node.set_instance_shader_parameter(&"stack_count",float(empowered))
	_animate(key+":spin",seconds+0.28,late)
	if empowered:
		_disc(key+":star",center+Vector3.UP*1.51,46,4,0.81)
		_animate(key+":star",seconds+0.11,late)


func wings(row: Dictionary, start: Vector3, target: Vector3, seconds: float, late: float) -> void:
	var key := "wing:%d:%d"%[row.source_id,row.target_id]
	var finish := target+Vector3.UP*0.18
	if row.source_id!=row.target_id:
		_guide(key,start,finish,47,seconds,late,0.48,0.113)
	_disc(key+":crest",finish+get_parent()._view_direction(finish)*0.39,47,4,0.76)
	_animate(key+":crest",seconds+0.21,late)


func fanfare(row: Dictionary, point: Vector3, seconds: float, late: float) -> void:
	grant_wave(&"furina",row.source_id,point,seconds,late)
	var key := "grant:%d"%row.source_id
	_active[key]["cast"]=row.vfx_encore.duplicate(false)
	_active[key].node.set_instance_shader_parameter(&"stack_count",float(row.vfx_encore.level))


func frost_lance(row: Dictionary, world: Callable, seconds: float, late: float) -> void:
	var aura: Dictionary = row.get("vfx_aura",{})
	if aura.is_empty() or aura.cells.is_empty() or row.vfx_cells.is_empty():
		return
	var key := "lance:%d"%row.source_id
	_perimeter(key+":allies",aura.cells,world,32)
	_animate(key+":allies",seconds+0.31,late)
	_perimeter(key+":foes",row.vfx_cells,world,FROST_LANCE)
	_animate(key+":foes",seconds+0.50,late)
	var origin: Vector3 = world.call(aura.origin)
	var center: Vector3 = world.call(row.cell)
	_disc(key+":rose",origin+Vector3.UP*0.10,32,4,1.02,true)
	_animate(key+":rose",seconds+0.37,late)
	var tip := center+Vector3.UP*1.67
	_guide(key+":arc",origin+Vector3.UP*1.11,tip,FROST_LANCE,seconds*0.60,late,0.28,0.114)
	_guide(key+":drop",tip,center+Vector3.UP*0.07,FROST_LANCE,seconds*0.52,late-seconds*0.48,0.0,0.255)


func sacrifice(row: Dictionary, donor: Vector3, caster: Vector3, late: float) -> void:
	if row.amount<=0.0 or row.source_id==row.target_id:
		return
	var key := "offer:%d:%d"%[row.source_id,row.target_id]
	_guide(key,donor,caster,36,0.36,late,0.24,0.134)


func grant_wave(ch: StringName, id: int, point: Vector3, seconds: float, late: float) -> void:
	var family: int = FAMILIES[ch]
	var key := "grant:%d"%id
	_disc(key,point+Vector3.UP*1.29,family,4,0.85)
	_animate(key,seconds+0.08,late)
	_disc(key+":wave",point+Vector3.UP*0.078,family,6,2.91,true)
	_animate(key+":wave",seconds,late)


func recovery_mark(row: Dictionary, point: Vector3, family: int) -> void:
	var key := "recovery:%d:%d"%[row.source_id,row.target_id]
	if row.get("amount",0.0)<=0.0 or _active.has(key):
		return
	var normal: Vector3 = get_parent()._view_direction(point)
	_disc(key,point+normal*0.46-Vector3.UP*0.21,family,4 if family==37 else 2,0.72)
	_animate(key,0.52)


func rose_charge(row: Dictionary, point: Vector3) -> void:
	var used: bool = row.kind==&"heal_ready_used"
	var key := ("spent:" if used else "prepared:")+str(row.source_id)
	var normal: Vector3 = get_parent()._view_direction(point)
	_disc(key,point+normal*0.52+Vector3.UP.cross(normal).normalized()*0.32,37,8 if used else 4,0.87)
	_animate(key,0.50)


func shatter(row: Dictionary, point: Vector3) -> void:
	var removed: Dictionary = row.get("vfx_removed",{})
	if removed.is_empty():
		return
	var family: int = LAYER_FAMILIES.get(removed.effect,FAMILIES.get(removed.character,UNMARKED))
	var key := "cleanse:%d:%d"%[row.target_id,removed.id]
	var normal: Vector3 = get_parent()._view_direction(point)
	_disc(key,point+normal*0.61-Vector3.UP.cross(normal).normalized()*0.27,family,8,1.03)
	_active[key]["removed"]=removed.id
	_animate(key,0.58)


func relay(ch: StringName, row: Dictionary, start: Vector3, finish: Vector3, duration: float, late: float) -> void:
	var key := "relay:%d:%d"%[row.source_id,row.target_id]
	var family: int = FAMILIES[ch]
	var lift := 0.44 if family==21 else 0.08
	var destination := finish + Vector3.UP*(0.18 if family==21 else -0.24)
	_disc(key+":source",start,family,4,0.67)
	_animate(key+":source",duration,late)
	_guide(key,start,destination,family,duration,late,lift,0.117)
	_disc(key+":gift",destination+get_parent()._view_direction(destination)*0.29,family,4,0.59)
	_animate(key+":gift",duration+0.20,late)


func plum_wave(id: int, point: Vector3, seconds: float, late: float) -> void:
	var key := "plum:%d"%id
	_disc(key,point+Vector3.UP*1.40,23,4,0.85)
	_animate(key,seconds+0.10,late)
	_disc(key+":wave",point+Vector3.UP*0.078,23,6,2.91,true)
	_animate(key+":wave",seconds,late)


# Quills mark the actual recipients via status snapshots; one source pulse
# avoids drawing a spiderweb over every front-line unit.
func release_seal(id: int, point: Vector3, family: int, seconds: float, late: float) -> void:
	var key := "seal:%d:%d"%[id,family]
	_disc(key,point+Vector3.UP*1.48,family,4,1.11)
	_animate(key,seconds+0.12,late)
	if family==28:
		_disc(key+":horizon",point+Vector3.UP*0.09,28,6,3.32,true)
		_animate(key+":horizon",seconds+0.16,late)


func reprisal(row: Dictionary, origin: Vector3, point: Vector3) -> void:
	# The ward has already absorbed this attack. Multiple hits from one
	# attacker share a trail; stars on that trail preserve the actual count.
	var key := "return:%d:%d"%[row.source_id,row.target_id]
	var flash := "moon:%d"%row.source_id
	if not _active.has(flash):
		_disc(flash,origin+get_parent()._view_direction(origin)*0.44,26,4,0.79)
		_animate(flash,0.23)
	if not _active.has(key):
		_guide(key,origin,point,26,0.31,-0.045,0.42,0.16)
		_disc(key+":hit",point+get_parent()._view_direction(point)*0.37,26,2,0.85)
		_animate(key+":hit",0.30,-0.30)
	if _active.has(key):
		var trail: Dictionary = _active[key]
		trail["stars"]=int(trail.get("stars",0))+1
		trail.node.set_instance_shader_parameter(&"stack_count",float(trail.stars))


func reappear(row: Dictionary, origin: Vector3, point: Vector3, seconds: float, late: float, windup: bool) -> void:
	var key := "butterfly:%d:%d"%[row.source_id,row.target_id]
	if windup:
		_guide(key,origin,point,27,seconds,late,0.53,0.134)
		_disc(key+":wing",origin+Vector3.UP*0.24,27,4,0.79)
		_animate(key+":wing",seconds,late)
	else:
		var normal: Vector3 = get_parent()._view_direction(point)
		_disc(key+":hook",point+normal*0.52+Vector3.UP.cross(normal).normalized()*0.32,27,2,1.08)
		_animate(key+":hook",0.41)


func execution(row: Dictionary, point: Vector3) -> void:
	var key := "sever:%d:%d"%[row.source_id,row.target_id]
	_disc(key,point+get_parent()._view_direction(point)*0.42,28,2,1.83)
	_active[key].node.set_instance_shader_parameter(&"stack_count",-1.0)
	_animate(key,0.48)


func spread(row: Dictionary, primary: int, origin: Vector3, point: Vector3) -> void:
	var key := "spray:%d:%d"%[row.source_id,row.target_id]
	_guide(key,origin,point,31,0.215,0.0,0.17,0.128)
	_disc(key+":hit",point+get_parent()._view_direction(point)*0.30,31,2,0.68)
	_active[key+":hit"]["primary"]=primary
	_animate(key+":hit",0.29,-0.15)


func drain(row: Dictionary, origin: Vector3, point: Vector3) -> void:
	var key := "drain:%d:%d"%[row.vfx_drain,row.target_id]
	_guide(key,origin,point,31,0.31,-0.16,-0.17,0.098)
	var glow := "renew:%d"%row.target_id
	if not _active.has(glow):
		_disc(glow,point+get_parent()._view_direction(point)*0.33,31,4,0.74)
		_animate(glow,0.33,-0.39)


func echo(hit: Dictionary, origin: Vector3, point: Vector3, providers: Array, ice := false, thunder := true) -> void:
	# Matching accents, not a second projectile. Merge overlapping recipients.
	var family := 23 if hit.has("vfx_plum") else (22 if thunder else 30)
	var root := "echo:%d:"%family
	var source_key := root+"from:%d"%hit.source_id
	var key := root+"to:%d"%hit.target_id
	# Mixed ice/thunder is one packet with two providers, not two hits.
	if ice:
		key += ":%d"%hit.source_id
	if not _active.has(source_key):
		var start := origin+Vector3.UP*(0.92 if family==22 else 0.53)
		_disc(source_key,start+get_parent()._view_direction(start)*0.33,family,2,0.49)
		_animate(source_key,0.37)
	if not _active.has(key):
		var normal: Vector3 = get_parent()._view_direction(point)
		var along := Vector3.UP.cross(normal).normalized()
		var size := 0.95 if ice and thunder else (0.74 if family==22 else 0.61)
		_disc(key,point+normal*0.59+along*(0.34 if family==22 else -0.35),family,2,size)
		_animate(key,0.44)
		_active[key]["providers"]=hit.get("vfx_plum",providers)
		if ice and thunder:
			_active[key].node.set_instance_shader_parameter(&"stack_count",2.0)
			_active[source_key].node.set_instance_shader_parameter(&"stack_count",2.0)


func note(id: int, point: Vector3, hot: bool) -> void:
	var key := "note:%d"%id
	if _active.has(key):
		return
	var pos := point+Vector3.UP*0.93
	var normal: Vector3 = get_parent()._view_direction(pos)
	_disc(key,pos+normal*0.42+Vector3.UP.cross(normal).normalized()*0.30,24,2,0.65 if hot else 0.78)
	_animate(key,0.51)


func _clock_pulses(fighters: Dictionary, script: Dictionary) -> void:
	for change: Dictionary in script.get("vfx_cooldowns",[]):
		var actor = fighters.get(change.source_id)
		var key := "clock:%d"%change.target_id
		if actor==null or actor.character not in DIAL_SOURCES or change.after>=change.before:
			continue
		# One pulse per recipient; a real reset takes precedence over a partial cut.
		if _active.has(key) and not change.reset:
			continue
		_acquire(key,_quad,FAMILIES[actor.character],7)
		_flashes[key]=change.target_id
		_animate(key,0.82)


func volley(row: Dictionary, world: Callable, fighters: Dictionary, seconds: float, late: float) -> void:
	var key := "window:%d"%row.source_id
	_perimeter(key,row.vfx_cells,world,8)
	if _active.has(key):
		_animate(key,seconds+0.05,late)
	for target_id: int in row.vfx_target_ids:
		var foe = fighters.get(target_id)
		if foe==null:
			continue
		var mark := "gem:%d:%d"%[row.source_id,target_id]
		var point: Vector3 = foe.anchor.global_position+Vector3.UP*1.25
		var forward: Vector3 = get_parent()._view_direction(point)
		var side := Vector3.UP.cross(forward).normalized()
		_disc(mark,point+side*0.32+forward*0.34,8,4,0.72)
		_animate(mark,seconds+0.11,late)


func hack(caster: int, target: int, origin: Vector3, point: Vector3, seconds: float, late: float) -> void:
	var key := "hack:%d:%d"%[caster,target]
	_disc(key,point+Vector3.UP*0.24,6,4,0.76)
	_animate(key,seconds+0.20,late)
	_guide(key+":scan",origin+Vector3.UP*1.14,point,6,seconds+0.06,late,0.09,0.115)


func tide(caster: int, origin: Vector3, seconds: float, late: float) -> void:
	var key := "tide:%d"%caster
	_disc(key,origin+Vector3.UP*1.71,10,4,0.92)
	_animate(key,seconds+0.21,late)
	_disc(key+":ripple",origin+Vector3.UP*0.066,10,6,2.03,true)
	_animate(key+":ripple",seconds+0.06,late)


func recover(target: int, point: Vector3, periodic: bool) -> void:
	var key := "heal:%d"%target
	if _active.has(key):
		return
	var pos := point+Vector3.UP*0.68
	_disc(key,pos+get_parent()._view_direction(pos)*0.32,10,2,0.49 if periodic else 0.68)
	_animate(key,0.43)


func periodic(target: int, point: Vector3, effect: StringName) -> void:
	var family: int = LAYER_FAMILIES.get(effect,7)
	var key := "periodic:%d:%d"%[target,family]
	var view: Vector3 = get_parent()._view_direction(point)
	var side := Vector3.UP.cross(view).normalized()
	var glyph := point+view*0.34+side*(0.18 if family in [12,13] else -0.18)
	if family in [13,15]:
		glyph += Vector3.UP*0.32
	_disc(key,glyph,family,2,0.49)
	_animate(key,0.37)


func box(id: int, cell: Vector3, seconds: float, late: float) -> void:
	var key := "box:%d"%id
	var center := cell+Vector3.UP*0.50
	_disc(key,center,11,4,0.82)
	_animate(key,seconds+0.08,late)


func intercept(packet: Dictionary, cell: Vector3, protected: Vector3) -> void:
	var key := "catch:%d"%packet.vfx_decoy_id
	_release("box:%d"%packet.vfx_decoy_id)
	var center := cell+Vector3.UP*0.50
	_disc(key,center+get_parent()._view_direction(center)*0.15,11,2,1.01)
	_animate(key,0.59)
	_guide(key+":cover",protected+Vector3.UP*0.91,center,11,0.34,0.0,0.20,0.096)


func crossing(source_id: int, host_id: int, start: Vector3, finish: Vector3) -> void:
	var pair := Vector2i(source_id,host_id)
	if _crossings.has(pair):
		return
	_crossings[pair] = true
	_guide("share:%d:%d"%[source_id,host_id],start,finish,4,0.46,0.0,0.21,0.084)
	var key := "receive:%d"%host_id
	_disc(key,finish,5,4,0.86)
	_animate(key,0.53)


# Windup links are sparse: the mark on each real recipient answers one
# matching pulse at the source. No web of cross-board lightning.
func resonate(ch: StringName, event: Dictionary, origin: Vector3, point: Vector3, seconds: float, late: float, windup: bool) -> void:
	var family: int = FAMILIES[ch]
	var key := "release:%d"%event.source_id
	if windup:
		if not _active.has(key):
			_disc(key,origin+Vector3.UP*1.62,family,4,0.97)
			_animate(key,seconds+0.13,late)
		return
	if event.amount+event.absorbed<=0.0:
		return
	key += ":%d"%event.target_id
	if not _active.has(key):
		_disc(key,point+Vector3.UP*0.58,family,2,1.04)
		_animate(key,0.50)


func infuse(source_id: int, origin: Vector3, seconds: float, late: float) -> void:
	var key := "infuse:%d"%source_id
	_disc(key,origin+Vector3.UP*1.53,14,4,0.85)
	_animate(key,seconds+0.08,late)
	_disc(key+":wave",origin+Vector3.UP*0.086,14,6,2.48,true)
	_animate(key+":wave",seconds,late)


func borrowed(row: Dictionary, start: Vector3, point: Vector3) -> void:
	var key := "borrowed:%d"%row.source_id
	_disc(key,start+Vector3.UP*1.22,14,2,0.50)
	_animate(key,0.36)
	var mark := "apply:%d"%row.target_id
	if not _active.has(mark):
		_disc(mark,point+Vector3.UP*0.72,12,4,0.52)
		_animate(mark,0.34)


func focus(row: Dictionary, start: Vector3, finish: Vector3, duration: float, late: float) -> void:
	var key := "focus:%d:%d"%[row.target_id,row.source_id]
	_guide(key,start+Vector3.UP*0.29,finish+Vector3.UP*0.31,18,duration,late,0.07,0.113)
	if not _active.has(key+":shield"):
		_disc(key+":shield",finish+Vector3.UP*0.83,18,4,0.76)
		_animate(key+":shield",duration+0.13,late)


func seed(key: String, family: int, start: Vector3, point: Vector3, seconds: float, late: float) -> void:
	_guide(key,start,point,family,seconds,late,0.62,0.13)
	_disc(key+":mark",point,family,4,0.80)
	_animate(key+":mark",seconds+0.12,late)


func sakura(row: Dictionary, start: Vector3, point: Vector3, seconds: float, late: float) -> void:
	var key := "sakura:%d"%row.id
	_disc(key,start,17,4,0.68)
	_animate(key,seconds+0.14,late)
	var height := 0.27 if row.id%2==0 else 0.58
	_guide(key+":ray",start,point,17,seconds,late,height,0.131)


func blossom(row: Dictionary, point: Vector3, start: Vector3) -> void:
	var key := "blossom:%d"%row.vfx_summon
	_disc(key,point+point.direction_to(start)*0.20,17,2,0.63)
	_animate(key,0.35)


func _sword(row: Dictionary, tick: int) -> void:
	var zone: Dictionary = get_parent()._roster_zones.get(row.vfx_id,{})
	if zone.is_empty():
		return
	var key := "badge:sword:%d"%row.vfx_id
	var point: Vector3 = zone.point+Vector3.UP*1.03
	_disc(key,point+get_parent()._view_direction(point)*0.12,16,3,0.64)
	var blade: MeshInstance3D = _active[key].node
	blade.set_instance_shader_parameter(&"badge",Vector2(maxi(0,row.end_tick-tick),0.0))
	blade.set_instance_shader_parameter(&"stack_count",float(row.vfx_charge))
	_swords[key]=true


func sync(fighters: Dictionary, script: Dictionary, opening: bool) -> void:
	if opening:
		_contacts.clear()
		_crossings.clear()
		_clock_pulses(fighters,script)
	var wanted := {}
	_layers.clear()
	for key: String in _swords:
		_release(key)
	_swords.clear()
	var tick := int(script.get("tick",0))
	for row: Dictionary in script.get("vfx_opening" if opening else "vfx_active",[]):
		var target: int = row.target_id
		if row.character==&"eula" and row.has("vfx_charge"):
			_sword(row,tick)
			continue
		var tag: StringName = row.get("vfx_effect",&"")
		var family: int = LAYER_FAMILIES[tag] if LAYER_FAMILIES.has(tag) else FAMILIES[row.character]
		if row.has("vfx_activity"):
			_add_badge(wanted,target,family,0,false)
			var crown: Dictionary=wanted["badge:%d:%d"%[target,family]]
			crown.stacks=row.vfx_activity
			crown["activity"]=true
			continue
		if tag==&"wind_ap":
			family=WIND_AP
		elif tag==&"fanfare":
			family=FANFARE
		if tag==&"haste":
			family=HASTE
		if row.has("vfx_meter"):
			_add_badge(wanted,target,family,0,false)
			var meter: Dictionary=wanted["badge:%d:%d"%[target,family]]
			meter.stacks=row.vfx_meter
			meter["ready"]=row.vfx_ready
			continue
		if row.has("vfx_id"):
			_layers[row.vfx_id]=row
		_add_badge(wanted,target,family,row.end_tick-tick+1,false)
		if family==FANFARE:
			var chorus: Dictionary=wanted["badge:%d:%d"%[target,family]]
			chorus.get_or_add("grants",{})[row.source_id]=row.vfx_bonus
		if family==4:
			_add_badge(wanted,row.source_id,5,row.end_tick-tick+1,false)
	if not opening:
		for ev: Dictionary in script.get("buffs",[]):
			var caster = fighters.get(ev.get("source_id",0))
			if caster==null:
				continue
			var pending_cd: bool = ev.kind in [&"cd",&"cd_reset"] and caster.character in DIAL_SOURCES and ev.get("next_tick",0)>tick
			if not pending_cd and ev.get("start_tick",tick)<=tick:
				continue
			var frozen: bool = caster.character==&"miyabi" and &"frozen" in ev.get("vfx_tags",[])
			var hot: bool = caster.character in [&"kokomi",&"barbara"] and ev.kind==&"hot"
			var blessing: bool = (caster.character in [&"tingyun",&"shenhe"] and "next_hit" in ev.get("vfx_tags",[])) or (caster.character==&"firefly" and "basic_splash" in ev.get("vfx_tags",[]))
			var tag: StringName = ev.get("vfx_effect",&"")
			var taunt: bool = ev.kind==&"taunt" and caster.character==&"stelle"
			var prepared: bool = (caster.character==&"noelle" and ev.kind==&"heal_ready") or (
				caster.character==&"yoimiya" and "basic_hits" in ev.get("vfx_tags",[]))
			if not prepared and not frozen and not hot and not taunt and not blessing and not pending_cd and not LAYER_FAMILIES.has(tag):
				continue
			if taunt and not script.units.any(func(u: Dictionary): return u.id==ev.source_id and u.alive):
				continue
			for unit: Dictionary in script.units:
				if unit.id==ev.target_id and unit.alive:
					if ev.has("vfx_id"):
						_layers[ev.vfx_id]=ev
					var family: int = LAYER_FAMILIES[tag] if LAYER_FAMILIES.has(tag) else FAMILIES[caster.character]
					_add_badge(wanted,unit.id,CLOCK if pending_cd else family,0,true)
	for old: String in _badges.keys():
		if not wanted.has(old):
			_release(old)
			_release(old+":ice")
			_release(old+":bow")
	_badges = wanted
	var by_unit := {}
	for key: String in _badges:
		var facts: Dictionary = _badges[key]
		var fighter = fighters.get(facts.unit)
		if fighter==null or not is_instance_valid(fighter.status):
			continue
		if not by_unit.has(facts.unit):
			by_unit[facts.unit]=[]
		by_unit[facts.unit].append(key)
		if not _active.has(key):
			_acquire(key,_quad,facts.family,3)
		var badge_node: MeshInstance3D = _active[key].node
		if facts.has("activity"):
			badge_node.set_instance_shader_parameter(&"stack_count",float(facts.stacks))
		elif facts.has("ready"):
			badge_node.set_instance_shader_parameter(&"badge",Vector2(0.0,float(facts.ready)))
			badge_node.set_instance_shader_parameter(&"stack_count",float(facts.stacks))
		else:
			badge_node.set_instance_shader_parameter(&"badge",Vector2(0 if facts.left>3 else facts.left,float(facts.queued)))
			badge_node.set_instance_shader_parameter(&"stack_count",float(facts.stacks if facts.stacks>1 else 0))
		if facts.family==BOW and not facts.queued:
			if not _active.has(key+":bow"):
				_acquire(key+":bow",_quad,BOW,4)
		else:
			_release(key+":bow")
		if facts.family==3 and not facts.queued:
			if not _active.has(key+":ice"):
				_disc(key+":ice",fighter.anchor.global_position+Vector3.UP*0.088,3,5,1.15,true)
		else:
			_release(key+":ice")
	for unit_id: int in by_unit:
		var keys: Array = by_unit[unit_id]
		keys.sort()
		for i in keys.size():
			var columns := mini(4,keys.size()-4*floori(float(i)/4.0))
			_badges[keys[i]].offset = (float(i%4)-float(columns-1)*0.5)*0.219
			_badges[keys[i]].line = floori(float(i)/4.0)
	follow(fighters)


func _add_badge(wanted: Dictionary,id: int,family: int,remaining: int,queued: bool) -> void:
	var key := "badge:%d:%d"%[id,family]
	var stacks := 1
	if wanted.has(key):
		if family==FANFARE:
			# Overlapping performances can have different owners and expiry ticks.
			wanted[key].left=maxi(wanted[key].left,remaining)
			return
		stacks = wanted[key].stacks+int(family in [7,12,13,15] and queued==wanted[key].queued)
		if queued or wanted[key].left>=remaining:
			wanted[key].stacks=stacks
			return
	wanted[key]={"unit":id,"family":family,"left":remaining,"queued":queued,"offset":0.0,"stacks":stacks}


func follow(fighters: Dictionary) -> void:
	for key: String in _flashes.keys():
		if not _active.has(key):
			_flashes.erase(key)
			continue
		var owner_unit = fighters.get(_flashes[key])
		var pulse: MeshInstance3D = _active[key].node
		pulse.visible = owner_unit!=null and is_instance_valid(owner_unit.status) and owner_unit.status.is_visible_in_tree()
		if pulse.visible:
			var clock_transform: Transform3D = owner_unit.status.global_transform
			clock_transform.origin += clock_transform.basis*Vector3(0.275,0.18,0.028)
			pulse.global_transform = Transform3D(clock_transform.basis.scaled_local(Vector3(0.31,0.31,1.0)),clock_transform.origin)
	for key: String in _badges:
		if not _active.has(key):
			continue
		var facts: Dictionary = _badges[key]
		var fighter = fighters.get(facts.unit)
		var node: MeshInstance3D = _active[key].node
		node.visible = fighter!=null and is_instance_valid(fighter.status) and fighter.status.is_visible_in_tree()
		if node.visible:
			var tr: Transform3D = fighter.status.global_transform
			tr.origin += tr.basis*Vector3(facts.offset,-0.18-0.21*facts.line,0.018)
			node.global_transform = Transform3D(tr.basis.scaled_local(Vector3(0.235,0.235,1.0)),tr.origin)
		if _active.has(key+":bow"):
			var bow: MeshInstance3D = _active[key+":bow"].node
			bow.visible=node.visible
			if bow.visible:
				var hand: Vector3=fighter.anchor.global_position+Vector3.UP*1.11
				if is_instance_valid(fighter.avatar) and is_instance_valid(fighter.avatar.skeleton):
					var bone:=int(fighter.avatar.semantic_bones.get("LeftHand",-1))
					if bone>=0:
						hand=fighter.avatar.skeleton.to_global(fighter.avatar.skeleton.get_bone_global_pose(bone).origin)
				var normal: Vector3=get_parent()._view_direction(hand)
				bow.global_transform=Transform3D(get_parent()._surface_basis(normal).scaled_local(Vector3(0.39,0.39,1.0)),hand+normal*0.07)
		if _active.has(key+":ice"):
			var ice: MeshInstance3D = _active[key+":ice"].node
			ice.visible = node.visible
			if node.visible:
				ice.global_position = fighter.anchor.global_position+Vector3.UP*0.088
