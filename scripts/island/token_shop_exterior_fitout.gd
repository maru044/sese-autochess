extends Node3D
## Run after the source shop has created its colliders and assigned its placeholder materials.
## Local axes are U (arc tangent at the doorway), vertical, and OUT toward the beach.
const SURFACE := preload("res://assets/clover_island/token_shop_fitout/exterior/facade.gdshader")
const PACKED_GRAIN := preload("res://assets/clover_island/token_shop_fitout/exterior/stone_oak_grain.res")
const UP := Vector3.UP
const COIN_U := 3.32
const COIN_H := 3.0744
const EYE := Vector3(COIN_U,COIN_H,-4.9954)
var _brass: StandardMaterial3D
var _opal: StandardMaterial3D
var _bezel: StandardMaterial3D

func _ready() -> void:
	var model := get_parent().get_node("Model")
	global_transform = Transform3D(Basis(Vector3(-.866025404,0.,.5),UP,Vector3(-.5,0.,-.866025404)),Vector3(40.05,0.,28.05))
	_brass = _metal("Rim • satin brass", "d8903d", .47, "482708")
	_opal = _metal("Opal • warm white diffuser", "fff6e0", .0, "ffc064", 3.10)
	_bezel = _metal("Bronze • recessed socket", "6b401f", .53, "2c1709")
	var facade := _surface("Plaster • outer pier",0,"f3d0a0","553211",.36)
	var sign_wall := _surface("Plaster • annular backwash",5,"f3d0a0","553211",.36)
	var paving := _surface("Limestone • treads",1,"c2986e","542912",.29)
	var nosing := _surface("Limestone • curved roof lip",2,"f5d7a8","49311b",.25)
	var sill := _surface("Oak • curved timber",3,"ba7830","48220a",.80)
	var jambs := _surface("Brushed metal • bronze jambs",4,"976329","422207",.26)
	var glass := StandardMaterial3D.new()
	glass.resource_name="Clear warm glazing"
	glass.albedo_color=Color(.94,.88,.73,.078)
	glass.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode=BaseMaterial3D.CULL_DISABLED
	glass.roughness=.22
	glass.metallic_specular=.32
	var token_base := _metal("Token • honey bronze", "c17a29", .37, "743904")
	var field := _metal("Token • matte recessed field", "a65a1c", .23, "663907")
	var highlight := _metal("Token • embossed leaf", "ffce56", .16, "ffba3b", .50)
	var medallion_basis := Basis(UP,atan(.122*COIN_U))
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var part := String(mesh.name)
		if part.begins_with("Solid_Step") or part=="Solid_Landing":
			mesh.material_override=paving
		elif part=="Trim_StoneBow":
			mesh.material_override=nosing
		elif part=="Solid_FrontRight":
			mesh.material_override=sign_wall
		elif part=="Solid_FrontLeft":
			mesh.material_override=facade
		elif part=="Solid_Glass":
			mesh.material_override=glass
		elif part=="Solid_Sill" or part=="Solid_Transom":
			mesh.material_override=sill
		elif part.begins_with("Trim_Frame"):
			mesh.material_override=jambs
		elif part.begins_with("Trim_cloverrelief"):
			# The original relief disks intersect, even at close range. Replace only their
			# decorative surfaces with distinct rounded petals in the same medallion.
			mesh.visible=false
		elif part in ["Trim_clovercoin","Trim_innerrelieffield","Trim_brushedinset"]:
			var local := global_transform.affine_inverse()*mesh.global_transform
			mesh.global_transform=global_transform*Transform3D(medallion_basis,EYE-medallion_basis*EYE)*local
			mesh.material_override=field if part=="Trim_brushedinset" else (token_base if part=="Trim_clovercoin" else _brass)
	_sign(medallion_basis,highlight)
	_can_lights()
	for u in [.016,2.524]:
		_step_light(u)

func _surface(label:String,code:int,color:String,emission:String,strength:float)->ShaderMaterial:
	var mat:=ShaderMaterial.new()
	mat.resource_name=label
	mat.shader=SURFACE
	mat.set_shader_parameter("surface_map",PACKED_GRAIN)
	mat.set_shader_parameter("tint",Color(color))
	mat.set_shader_parameter("warm_bounce",Color(emission))
	mat.set_shader_parameter("grain",strength)
	mat.set_shader_parameter("finish",code)
	return mat

func _metal(label:String,color:String,metal:float,emission:String,energy:=1.0)->StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.resource_name=label
	mat.albedo_color=Color(color)
	mat.metallic=metal
	mat.roughness=.39
	mat.emission_enabled=true
	mat.emission=Color(emission)
	mat.emission_energy_multiplier=energy
	return mat

func _fixture(label:String,shape:Mesh,mat:Material,point:Vector3,rot:=Basis.IDENTITY)->void:
	var node:=MeshInstance3D.new()
	node.name=label
	node.mesh=shape
	node.material_override=mat
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform=Transform3D(rot,point)
	add_child(node,true)

func _round(radius:float,height:float,bottom:float)->CylinderMesh:
	var c:=CylinderMesh.new()
	c.top_radius=radius
	c.bottom_radius=bottom
	c.height=height
	c.radial_segments=32
	c.rings=1
	return c

func _ring(r:float,t:float)->TorusMesh:
	var ring:=TorusMesh.new()
	ring.inner_radius=r-t
	ring.outer_radius=r+t
	ring.rings=64
	ring.ring_segments=8
	return ring

# The blade outlines consist of two circular lobes, spreading radially from a single point.
func _leaves()->ArrayMesh:
	var points:=PackedVector2Array()
	points.append(Vector2(0.,.003))
	points.append(Vector2(.104,.116))
	for i in 18:
		var angle:=lerpf(-.71,2.34,float(i)/17.)
		points.append(Vector2(.055,.177)+Vector2(cos(angle),sin(angle))*.081)
	points.append(Vector2(0.,.224))
	for i in range(19,0,-1):
		points.append(Vector2(-points[i].x,points[i].y))
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var basis_leaf:=Basis(Vector3.BACK,i*PI*.5)
		for j in points.size():
			var a:=points[j]
			var b:=points[(j+1)%points.size()]
			var p:=basis_leaf*Vector3(a.x,a.y,.018)
			var q:=basis_leaf*Vector3(b.x,b.y,.018)
			var core:=basis_leaf*Vector3(0.,.151,.034)
			var n:=(p-core).cross(q-core).normalized()
			st.set_normal(n)
			for pt:Vector3 in [core,q,p]:
				st.add_vertex(pt)
			var u:=p-Vector3.BACK*.021
			var v:=q-Vector3.BACK*.021
			st.set_normal((q-p).cross(Vector3.BACK).normalized())
			for pt:Vector3 in [p,q,u,u,q,v]:
				st.add_vertex(pt)
	st.index()
	return st.commit()

func _sign(turn:Basis,highlight:StandardMaterial3D)->void:
	var face:=turn*Basis(Vector3.RIGHT,PI*.5)
	_fixture("StandOff",_round(.33,.10,.33),_bezel,EYE-turn.z*.048,face)
	_fixture("Halo",_ring(.447,.011),_opal,EYE+turn.z*.014,face)
	_fixture("Pressed_Brass",_ring(.41,.012),_brass,EYE+turn.z*.133,face)
	_fixture("Token_Fillet",_ring(.332,.006),highlight,EYE+turn.z*.161,face)
	_fixture("Clover_Four_Hearts",_leaves(),highlight,EYE+turn.z*.169,turn)
	_fixture("Pollen",_round(.039,.016,.055),highlight,EYE+turn.z*.194,face)

func _can_lights()->void:
	var cup:=_round(.104,.031,.089)
	var rim:=_ring(.088,.008)
	var lens:=SphereMesh.new()
	lens.radius=.081
	lens.height=.059
	lens.radial_segments=24
	lens.rings=8
	# Lenses sit just below the curved door header, never intersect the glass.
	for u in [.87,1.49,2.11]:
		var at:=Vector3(u,3.868,-4.408-.061*u*u)
		_fixture("Recess",cup,_bezel,at)
		_fixture("Bezel",rim,_brass,at-UP*.016)
		_fixture("Opal",lens,_opal,at-UP*.020)
		var light:=SpotLight3D.new()
		light.name="EntryDown"
		light.position=at-UP*.061+Vector3.BACK*.06
		light.rotation.x=-PI*.535
		light.light_color=Color("ffae48")
		light.light_energy=1.43
		light.spot_angle=32.
		light.spot_range=3.45
		light.spot_attenuation=.8
		light.spot_angle_attenuation=.65
		light.distance_fade_enabled=true
		light.distance_fade_begin=24.
		light.distance_fade_length=6.
		add_child(light,true)

func _step_light(u:float)->void:
	var p:=Vector3(u,1.31,-2.418)
	var plate:=BoxMesh.new()
	plate.size=Vector3(.145,.069,.012)
	_fixture("StepInset",plate,_bezel,p)
	var visor:=BoxMesh.new()
	visor.size=Vector3(.157,.027,.064)
	_fixture("StepVisor",visor,_brass,p+Vector3(0.,.028,.019),Basis(Vector3.RIGHT,.2))
	var lens:=BoxMesh.new()
	lens.size=Vector3(.113,.022,.039)
	_fixture("StepLens",lens,_opal,p+Vector3(0.,.003,.015),Basis(Vector3.RIGHT,.23))
	var light:=OmniLight3D.new()
	light.name="StepWash"
	light.position=p+Vector3(0.,-.021,.087)
	light.light_energy=.215
	light.light_color=Color("ffad34")
	light.omni_range=.405
	light.omni_attenuation=.99
	light.distance_fade_enabled=true
	light.distance_fade_begin=23.
	light.distance_fade_length=5.
	add_child(light,true)
