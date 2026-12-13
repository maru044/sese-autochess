extends RefCounted
## Screen-sized details use a single swept surface, not a node per line segment.
var emblem: Node3D
var _materials := {}

func material(hex: String, glow := 0.0) -> StandardMaterial3D:
	var token := hex + str(glow)
	if _materials.has(token):
		return _materials[token]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = 0.54
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow > 0:
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = glow
	_materials[token] = m
	return m

func branch(parent: Node, title: String) -> Node3D:
	var n := Node3D.new()
	n.name = title
	parent.add_child(n)
	return n

func part(parent: Node3D, mesh: Mesh, center: Vector3, m: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(n)
	n.position = center
	return n

func slab(parent: Node3D, size: Vector3, center: Vector3, m: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	return part(parent, box, center, m)

func stroke(parent: Node3D, path: PackedVector3Array, radius: float, m: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := path.size() - 1
	var closed := path[0].distance_to(path[last]) < 0.00005
	var u := Vector3.FORWARD
	for i in range(last + 1):
		var next := 1 if closed and i == last else mini(i + 1, last)
		var prev := last - 1 if closed and i == 0 else maxi(i - 1, 0)
		var tangent := (path[next] - path[prev]).normalized()
		if i == 0 and absf(tangent.dot(u)) > .92:
			u = Vector3.UP
		u = u.slide(tangent).normalized()
		var v := tangent.cross(u)
		for j in 10:
			var n := u * cos(TAU*j/10) + v * sin(TAU*j/10)
			st.set_normal(n)
			st.add_vertex(path[i] + radius*n)
			if i:
				var a := (i-1)*10+j
				var b := (i-1)*10+(j+1)%10
				for idx in [a,a+10,b,b,a+10,b+10]:
					st.add_index(idx)
	return part(parent,st.commit(),Vector3.ZERO,m)

func make_relief(parent: Node3D):
	emblem = branch(parent,"CastClover")
	var path := PackedVector3Array()
	# Four heart lobes recessed at the crown, with a brass return behind the light.
	for i in 4:
		var center := TAU*i/4.
		for k in 40:
			var t := TAU*k/40.
			var x := .068*pow(sin(t),3.)
			var y := .124+.00575*(13.*cos(t)-5.*cos(2*t)-2.*cos(3*t)-cos(4*t))
			path.append(Vector3(x,y,0.).rotated(Vector3.BACK,center))
		path.append(path[i*41])
		var tile := path.slice(i*41,i*41+41)
		stroke(emblem,tile,.021,material("b77f43")).position.z = -.019
		stroke(emblem,tile,.0125,material("ffde91",2.0))
	var pin := slab(emblem,Vector3(.035,.035,.018),Vector3.ZERO,material("fff3bc",1.1))
	pin.rotation.z = PI*.25

