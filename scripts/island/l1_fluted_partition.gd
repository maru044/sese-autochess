extends ArrayMesh
## Split just the two 1F elevation pairs on a local copy after building the original collider.
## Do not edit the shared GLB or the shell material. The datum is in pavilion metres.
const FLUTED := preload("res://shaders/environment/l1_fluted_partition.gdshader")
const WALLS := [
	# Origin, horizontal axis, end of opening, total length, C's broad-wall gain.
	[Vector3(18.0446,4.,7.4904), Vector3(.42261826,0,-.90630779), 2.2563, 5.5320, .94],
	[Vector3(22.2340,4.,11.3579), Vector3(.90630779,0,-.42261826), 2.0927, 4.8976, .841],
]
var original: Mesh


func install(wall: MeshInstance3D) -> void:
	if wall == null or wall.mesh == null or wall.mesh.get_surface_count() != 1:
		push_warning("11_Partitions layout changed; retaining original finish.")
		return
	var shell := wall.get_active_material(0) as StandardMaterial3D
	original = wall.mesh
	var src := original.surface_get_arrays(0)
	var vertices: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	if shell == null or idx.is_empty() or idx.size() % 3 != 0:
		push_warning("11_Partitions source changed; retaining original finish.")
		return
	var bins := [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	for j in range(0, idx.size(), 3):
		var dest := _surface_for(vertices[idx[j]], vertices[idx[j+1]], vertices[idx[j+2]])
		bins[dest].append(idx[j])
		bins[dest].append(idx[j+1])
		bins[dest].append(idx[j+2])

	# Six triangles each side, including the two over the door; no soffits or reveals.
	if bins[1].size() != 36 or bins[2].size() != 36 or bins[0].is_empty():
		push_warning("1F partition openings changed; retaining original finish.")
		return
	for k in bins.size():
		var data := src.duplicate()
		data[Mesh.ARRAY_INDEX] = bins[k]
		add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		if k == 0:
			surface_set_material(k, shell)
			continue
		var spec: Array = WALLS[k-1]
		var mat := ShaderMaterial.new()
		mat.shader = FLUTED
		mat.set_shader_parameter("origin_m", spec[0])
		mat.set_shader_parameter("tangent_m", spec[1])
		mat.set_shader_parameter("opening_end", spec[2])
		mat.set_shader_parameter("span", spec[3])
		mat.set_shader_parameter("broad_panel_gain", spec[4])
		mat.set_shader_parameter("original", shell.albedo_color)
		surface_set_material(k, mat)
	wall.mesh = self
	wall.material_override = null


static func _surface_for(a: Vector3, b: Vector3, c: Vector3) -> int:
	if maxf(a.y,maxf(b.y,c.y)) > 7.46 or minf(a.y,minf(b.y,c.y)) < 3.96:
		return 0
	var normal := (b-a).cross(c-a).normalized()
	for k in WALLS.size():
		var axis: Vector3 = WALLS[k][1]
		var face := axis.cross(Vector3.UP)
		if absf(normal.dot(face)) < .9999:
			continue
		var aligned := true
		for point: Vector3 in [a,b,c]:
			var offset: Vector3 = point - WALLS[k][0]
			var d := offset.dot(face)
			var s := offset.dot(axis)
			if minf(absf(d), absf(d-.2)) > .002 or s < -.002 or s > WALLS[k][3]+.002:
				aligned = false
				break
		if aligned:
			return k+1
	return 0

