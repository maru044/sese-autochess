extends Node3D
## A single light rig for Clover Island and its isolated title shot.
## This node never creates a character and never controls a camera or a pose.
const ART := preload("res://scripts/island/l1_lounge_relief.gd")
const WALL_POS := Vector3(70.539,6.02,55.531)
var island:Node3D
var art := ART.new()
var fills:Array[AreaLight3D] = []
var wall_lamp:AreaLight3D
var wall:MeshInstance3D
var stones := {}
var wall_on := true
enum Lighting { BASE, FIRST, PEOPLE, ROOM }
var deck_response:ShaderMaterial
var floor_contrast := true
var fill_on := true
var lighting := Lighting.ROOM
var window_fill: Array[AreaLight3D] = []
var bounce: Array[AreaLight3D] = []

# Render layers are shared across storeys. Restrict the moving receivers
# to 1F: a local area source can otherwise reach a guest upstairs.
const LOUNGE_BOUNDS := AABB(Vector3(59.5,2.55,51.8),Vector3(12.1,3.85,11.8))
var receivers: Array[MeshInstance3D] = []
var people_layer := 0

func install(scene:Node3D):
	island = scene
	_install_lighting()
	_setup_deck_response()
	if people_layer == 0: return
	for n in island.find_children("*","MeshInstance3D",true,false):
		_on_mesh_added(n)
	# Spawn-time hook only; no per-frame scene scan. It is disconnected with this node.
	get_tree().node_added.connect(_on_mesh_added)

func _on_mesh_added(n:Node):
	if not n is MeshInstance3D or not n.get_parent() is Skeleton3D: return
	var mesh := n as MeshInstance3D
	if not mesh.mesh or not island.is_ancestor_of(mesh): return
	if mesh.mesh.resource_path.begins_with("res://assets/characters/") and not mesh in receivers:
		receivers.append(mesh)
		mesh.tree_exiting.connect(_unregister.bind(mesh),CONNECT_ONE_SHOT)
		_set_local(mesh,LOUNGE_BOUNDS.has_point(mesh.global_position))

func _unregister(mesh:MeshInstance3D):
	receivers.erase(mesh)

func _process(_delta:float):
	# Only already-registered skeleton meshes. No scene traversal or bone reads.
	for mesh in receivers:
		var here := LOUNGE_BOUNDS.has_point(mesh.global_position)
		if mesh.get_layer_mask_value(people_layer)!=here:
			_set_local(mesh,here)

func _set_local(mesh:MeshInstance3D, here:bool):
	# 4.7.2 can leave a stale area-light pair if a previously visible mesh
	# changes its receiver mask while crossing a light volume. Reinsert the
	# instance synchronously, before the next draw. Never unhide a hidden actor.
	var relink := mesh.is_visible_in_tree() and mesh.get_layer_mask_value(people_layer)!=here
	if relink: mesh.hide()
	mesh.set_layer_mask_value(people_layer,here)
	if relink: mesh.show()

func register_visual(visual:Node3D):
	if people_layer == 0: return
	for mesh:MeshInstance3D in visual.find_children("*","MeshInstance3D",true,false):
		if not mesh in receivers: mesh.set_layer_mask_value(people_layer,true)

func toggle_deck():
	floor_contrast = not floor_contrast
	_update_deck_response()

func _area(pos:Vector3,target:Vector3,extent:Vector2,reach:float,power:float,tint:Color,mask:int) -> AreaLight3D:
	var n := AreaLight3D.new()
	add_child(n)
	n.global_position = pos
	n.look_at(target)
	n.area_size = extent
	n.area_range = reach
	n.area_attenuation = 1.0
	n.light_color = tint
	n.light_energy = power
	n.light_specular = .035
	n.light_cull_mask = mask
	n.shadow_enabled = false
	return n

func _install_lighting():
	# Reserve four unused receiver bits on this island instance, not on the shared resource.
	var occupied := 0
	for mesh in island.find_children("*","VisualInstance3D",true,false):
		if mesh is GeometryInstance3D: occupied |= mesh.layers
	var layers := []
	for i in range(20,0,-1):
		if not occupied & (1 << (i-1)): layers.append(i)
	if layers.size() < 4:
		push_warning("No isolated lighting layers available; keep the source lighting.")
		return
	var people:int = layers[0]
	var stone:int = layers[1]
	people_layer = people
	fills.append(_area(Vector3(63.65,5.60,58.26),Vector3(65.32,4.97,57.08),Vector2(2.05,1.25),3.56,.57,Color("ffddbe"),1 << (people-1)))
	fills.append(_area(Vector3(66.29,5.93,59.09),Vector3(66.50,4.98,57.74),Vector2(2.40,1.42),2.75,.39,Color("ffebd8"),1 << (people-1)))
	wall = island.get_node("Landscape/Structures/PublicLounge/Joinery").find_child("Feature_Wall_Tidal_Relief",true,false)
	art.make_relief(self)
	var normal := Vector3(-.906,0,-.423).normalized()
	var tangent := Vector3(normal.z,0,-normal.x)
	var center := WALL_POS+normal*.048+Vector3.UP*.04
	art.emblem.global_transform = Transform3D(Basis(tangent,Vector3.UP,normal),center)
	art.emblem.rotation.z = PI*.09
	wall.set_layer_mask_value(stone,true)
	for n in art.emblem.find_children("*","MeshInstance3D",true,false): n.set_layer_mask_value(stone,true)
	for i in wall.mesh.get_surface_count():
		var source = wall.mesh.surface_get_material(i)
		if source == null or source.resource_name!="Lounge_IvoryStone": continue
		var cut = wall.get_active_material(i).duplicate()
		if cut is ShaderMaterial: cut.set_shader_parameter("base_color",Color("b9ac9e"))
		elif cut is StandardMaterial3D: cut.albedo_color = Color("b9ac9e")
		stones[i] = [wall.get_surface_override_material(i),cut]
	wall_lamp = _area(center+normal*.36+tangent*.84+Vector3.UP*.24,center,Vector2(.29,.99),1.5,.56,Color("ffdeb7"),1 << (stone-1))
	relief(true)
	_install_window_bounce(1 << (people-1),1 << (layers[2]-1),1 << (layers[3]-1))
	select_lighting(Lighting.ROOM if not bounce.is_empty() else Lighting.FIRST)

func _install_window_bounce(people:int, upholstery:int, teak:int):
	# All probes see the ceiling, not open sky. Use only the bearing of the
	# original sun for broad reflected sources below it. Never write to the sun.
	var sun := island.find_child("Sun",true,false) as DirectionalLight3D
	var sofa := island.get_node_or_null("Landscape/Structures/PublicLounge/Joinery/Sofa_Atrium") as MeshInstance3D
	var floor_mesh := island.get_node_or_null("Landscape/Structures/Pavilion/02_TeakDeck") as MeshInstance3D
	if not sun or not sofa or not floor_mesh: return
	var from_sun := sun.global_basis.z.normalized()
	sofa.layers |= upholstery
	floor_mesh.layers |= teak
	var near_head := Vector3(64.88,4.95,57.015)
	var far_head := Vector3(66.76,4.99,57.68)
	window_fill.append(_area(near_head+from_sun*1.70,near_head,Vector2(1.92,1.14),2.81,.78,Color("ffce9c"),people))
	window_fill.append(_area(far_head+from_sun*1.72,far_head,Vector2(2.10,1.37),2.70,.27,Color("ffe1c0"),people))
	var seat := Vector3(64.63,4.53,56.99)
	var mid_deck := Vector3(66.80,4.,57.96)
	var near_deck := Vector3(64.95,4.,57.80)
	# A weak diffuse return faces the cushions. The other three panels receive
	# animated occlusion only from the live cast and props, not a window gobo.
	bounce.append(_area(seat+Vector3(.64,1.32,.41),seat,Vector2(2.27,1.23),2.76,.67,Color("fff2eb"),upholstery))
	bounce.append(_area(mid_deck+from_sun*1.62,mid_deck,Vector2(2.08,1.0),2.92,3.08,Color("ffe2ca"),teak))
	bounce.append(_area(near_deck+from_sun*1.56,near_deck,Vector2(2.18,1.16),2.66,2.56,Color("ffdcbd"),teak))
	bounce.append(_area(seat+from_sun*1.74,seat,Vector2(2.34,1.12),2.90,.75,Color("ffe5ce"),upholstery))
	for i in range(1,bounce.size()):
		var lamp := bounce[i]
		lamp.shadow_enabled = true
		lamp.shadow_caster_mask = people
		lamp.shadow_blur = 1.35
		lamp.shadow_bias = .016
		lamp.shadow_normal_bias = .023
		lamp.light_size = .11

func select_lighting(preset:int):
	if preset == Lighting.BASE:
		fill(false)
		return
	lighting = preset if not bounce.is_empty() else Lighting.FIRST
	fill(true)

func relief(value:bool):
	if not wall: return
	wall_on = value
	art.emblem.visible = value
	wall_lamp.visible = value
	for idx in stones: wall.set_surface_override_material(idx,stones[idx][int(value)])

func fill(value:bool):
	if fills.size() < 2: return
	fill_on = value
	var first := lighting == Lighting.FIRST
	fills[0].light_color = Color("ffddbe") if first else Color("e3f2ff")
	fills[1].light_color = Color("ffebd8") if first else Color("e6f1ff")
	fills[0].light_energy = .57 if first else .57*.59
	fills[1].light_energy = .39 if first else .39*.52
	for n in fills: n.visible = value
	for n in window_fill: n.visible = value and not first
	for n in bounce: n.visible = value and lighting == Lighting.ROOM
	_update_deck_response()

# Applied only to the rendered top face of the complete Level 1 teak deck.
# Its original material and the pre-existing contact pass remain intact.
func _setup_deck_response():
	var deck := island.get_node("Landscape/Structures/Pavilion/02_TeakDeck") as MeshInstance3D
	deck_response = ShaderMaterial.new()
	deck_response.shader = preload("res://shaders/render/l1_lounge_deck.gdshader")
	deck_response.render_priority = -15
	deck_response.next_pass = deck.material_overlay
	deck.material_overlay = deck_response
	_update_deck_response()

func _update_deck_response():
	if deck_response:
		deck_response.set_shader_parameter("enabled",floor_contrast and fill_on and lighting == Lighting.ROOM)

