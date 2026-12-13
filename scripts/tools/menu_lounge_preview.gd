extends Node3D
## T toggles the deck response in D.
## F6 design proof. The live island scene belongs only to this instance.
## 1 title / 2 difficulty / 3 clean / 4 reference. F toggle fill, G toggle relief.
## 5–8 choose A / B / C / D lighting; F compares to A. Space pauses, R rewinds. The pictures are registration plates, not controls.
const ART := preload("res://scripts/tools/menu_lounge_props.gd")
const POSE := preload("res://scripts/characters/menu_lounge_motions/menu_lounge_pose.gd")
const REF_TITLE := preload("res://docs/ui_mockups/mockup_a_v2_clean_title.png")
const REF_DRAWER := preload("res://docs/ui_mockups/mockup_a_v2_drawer_open.png")
const OVERLAY := preload("res://scripts/tools/menu_lounge_mask.gdshader")
const CAMERA_POS := Vector3(62.98,5.51,57.39)
const CAMERA_TARGET := Vector3(63.935,5.205,57.437)
const CAMERA_FOV := 54.0
var island:Node3D
var lens:Camera3D
var art := ART.new()
var poses := POSE.new()
var plate:TextureRect
var aperture:CanvasLayer
var at := 0.0
var mode := 1
var live := false
var still := false
const LOUNGE := preload("res://scripts/island/l1_lounge_lighting.gd")
var rig:LOUNGE

func _ready():
	island = load("res://scenes/clover_island.tscn").instantiate()
	island.set_script(preload("res://scripts/tools/menu_lounge_island.gd"))
	add_child(island)
	island.process_mode = Node.PROCESS_MODE_DISABLED
	for n in island.find_children("*","CanvasLayer",true,false):
		n.hide()
		n.process_mode = Node.PROCESS_MODE_DISABLED
	lens = Camera3D.new()
	add_child(lens)
	set_shot(CAMERA_POS,CAMERA_TARGET,CAMERA_FOV)
	art.make_book(self)
	art.make_cup(self)
	poses.prepare(self,art)
	rig = island.get_node("LoungeLighting")
	for id in poses.actors:
		rig.register_visual(poses.actors[id].character)
	for prop in [art.book,art.cup]: rig.register_visual(prop)
	_contact_pass()
	_build_mask()
	get_viewport().size_changed.connect(_layout)
	_layout()
	display(1)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	live = true

func set_shot(pos:Vector3, target:Vector3, fov:float):
	lens.global_position = pos
	lens.look_at(target)
	lens.fov = fov
	lens.make_current()

func _build_mask():
	aperture = CanvasLayer.new()
	aperture.layer = 110
	add_child(aperture)
	plate = TextureRect.new()
	plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plate.texture = REF_TITLE
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cut := ShaderMaterial.new()
	cut.shader = OVERLAY
	plate.material = cut
	aperture.add_child(plate)

func _layout():
	var rect := get_viewport().get_visible_rect()
	var w := rect.size.y*16./9.
	plate.size = Vector2(w,rect.size.y)
	plate.position.x = (rect.size.x-w)*.5

func display(which:int):
	mode = which
	plate.visible = mode!=3
	plate.texture = REF_DRAWER if mode==2 else REF_TITLE
	plate.material.set_shader_parameter("view",mode)

func _process(delta):
	if not live or still: return
	at = fposmod(at + delta, POSE.PERIOD)
	poses.sample(at)

func _input(e):
	if not live or not (e is InputEventKey and e.pressed and not e.echo): return
	match e.keycode:
		KEY_1,KEY_2,KEY_3,KEY_4: display(e.keycode-KEY_1+1)
		KEY_5,KEY_6,KEY_7,KEY_8: rig.select_lighting(e.keycode-KEY_5)
		KEY_F: rig.fill(not rig.fill_on)
		KEY_G: rig.relief(not rig.wall_on)
		KEY_T: rig.toggle_deck()
		KEY_SPACE: still = not still
		KEY_R:
			at = 0.0
			poses.sample(at)
		KEY_ESCAPE: get_tree().quit()
		_: return
	get_viewport().set_input_as_handled()

func _contact_pass():
	# Short-range, fixed contact patches only on the original receiving geometry.
	# No baked shadow floating in the air and no change to the world environment.
	var sofa = island.get_node("Landscape/Structures/PublicLounge/Joinery/Sofa_Atrium")
	var teak = island.get_node("Landscape/Structures/Pavilion/02_TeakDeck")
	var upholstery = []
	var deck = []
	for id in poses.actors:
		var m = poses.actors[id]
		var h = poses.bone(m,"Hips")
		if id in ["lumine","layla"]:
			upholstery.append([Vector3(h.x,4.527,h.z),Vector3(.48,.31,.49)])
			deck.append([Vector3(h.x,4.,h.z+.31),Vector3(.43,.37,.18)])
		if id=="lumine":
			upholstery.append([poses.bone(m,"RightHand") + Vector3(-.066,-.018,-.017),Vector3(.139,.08,.43)])
		if id=="yoimiya":
			deck.append([Vector3(h.x,4.,h.z),Vector3(.35,.285,.57)])
		if id=="kirara":
			deck.append([Vector3(h.x,4.,h.z),Vector3(.35,.38,.22)])
		for s in ["Left","Right"]:
			var p = poses.bone(m,s+"Foot").lerp(poses.bone(m,s+"Toes"),.52)
			deck.append([Vector3(p.x,4.,p.z),Vector3(.153,.131,.48 if id!="layla" else .19)])
	_patch(sofa,upholstery)
	_patch(teak,deck)

func _patch(target:MeshInstance3D, marks:Array):
	if target.material_overlay and target.material_overlay != rig.deck_response: return
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/tools/menu_lounge_contact.gdshader")
	var anchors:=PackedVector3Array()
	var spans:=PackedVector3Array()
	for data in marks:
		anchors.append(data[0])
		spans.append(data[1])
	anchors.resize(12)
	spans.resize(12)
	mat.set_shader_parameter("anchors",anchors)
	mat.set_shader_parameter("spans",spans)
	mat.set_shader_parameter("count",marks.size())
	if target.material_overlay == rig.deck_response and rig.deck_response:
		rig.deck_response.next_pass=mat
	else:
		target.material_overlay=mat

