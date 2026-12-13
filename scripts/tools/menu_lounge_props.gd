extends "res://scripts/island/l1_lounge_relief.gd"
## Props held only in the staged title shot.
var book: Node3D
var cup: Node3D
var page: Node3D

func make_book(parent: Node3D):
	book = branch(parent,"NightAtlas")
	var cover := material("203c69")
	var paper := material("fff1d3")
	var foil := material("ffce72", .13)
	var ink := material("797498")
	for sign_x in [-1,1]:
		var half := branch(book,"West" if sign_x < 0 else "East")
		half.rotation.z = deg_to_rad(sign_x*18.)
		slab(half,Vector3(.133,.008,.205),Vector3(sign_x*.066,-.009,0),cover)
		slab(half,Vector3(.124,.016,.194),Vector3(sign_x*.064,.002,0),paper)
		slab(half,Vector3(.108,.001,.003),Vector3(sign_x*.064,.011,-.069),ink)
		for k in 6:
			slab(half,Vector3(.068+.018*cos(k*2.8),.001,.002),Vector3(sign_x*.064,.011,-.043+k*.016),ink)
		var ring := PackedVector3Array()
		for i in 41:
			ring.append(Vector3(sign_x*.066+.037*cos(TAU*i/40),-.0145,.037*sin(TAU*i/40)))
		stroke(half,ring,.0027,foil)
		for z in [-.085,.085]:
			slab(half,Vector3(.101,.002,.004),Vector3(sign_x*.066,-.0145,z),foil)
		var star := slab(half,Vector3(.018,.003,.018),Vector3(sign_x*.066,-.015,0),foil)
		star.rotation.y = PI*.25
	slab(book,Vector3(.012,.02,.205),Vector3(0,-.004,0),cover)
	slab(book,Vector3(.012,.002,.076),Vector3(.031,-.001,.115),material("ce5a3f"))

func make_cup(parent: Node3D):
	cup = branch(parent,"CoveSoda")
	var glass := material("289bac")
	for row in [[.044,.034,.11,0.,glass],[.046,.046,.009,.054,material("f5eacf")],[.039,.038,.009,-.021,material("6dd6cd")],[.041,.041,.002,.013,material("ffe9ba")],
			[.042,.042,.003,.060,material("367685")],[.037,.036,.005,-.052,material("fff1c8")]]:
		var mesh := CylinderMesh.new()
		mesh.radial_segments = 36
		mesh.top_radius = row[0]
		mesh.bottom_radius = row[1]
		mesh.height = row[2]
		part(cup,mesh,Vector3.UP*row[3],row[4])
	stroke(cup,[Vector3(.01,.05,0), Vector3(.003,.106,0),Vector3(.001,.114,0),Vector3(-.026,.128,0)],.004,material("25415c"))
	var path := PackedVector3Array()
	for j in 25:
		var a := TAU*j/24
		path.append(Vector3(-.04-.023*cos(a),.002+.031*sin(a),0.))
	stroke(cup,path,.006,glass)
	var star := slab(cup,Vector3(.022,.022,.003),Vector3(.0,.009,.04),material("ffe6a2"))
	star.rotation.z = PI*.25

