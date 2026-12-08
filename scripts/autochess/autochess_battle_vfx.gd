class_name AutochessBattleVFX
extends Node3D

const SLASH := preload("res://shaders/vfx/vfx_slash_arc.gdshader")
const IMPACT := preload("res://shaders/vfx/vfx_impact_ring.gdshader")
const AOE := preload("res://shaders/vfx/vfx_aoe_ring.gdshader")
const SHIELD := preload("res://shaders/vfx/vfx_shield_dome.gdshader")
const HEAL := preload("res://shaders/vfx/vfx_heal_wave.gdshader")
const SHOWCASE := preload("res://scripts/autochess/autochess_battle_roster_vfx.gd")
const STATUS := preload("res://shaders/vfx/vfx_status_ring.gdshader")

var _quad := QuadMesh.new()
var _box := BoxMesh.new()
var _sphere := SphereMesh.new()
var _cylinder := CylinderMesh.new()
var _gem: ArrayMesh
var _markers: Node3D
var _turrets: Dictionary = {}
var _charges: Dictionary = {}
var _materials: Dictionary = {}
var _luminous: Dictionary = {}
var showcase: SHOWCASE


func _ready() -> void:
	_quad.size = Vector2.ONE
	_box.size = Vector3.ONE
	_sphere.radius = 0.5
	_sphere.height = 1.0
	_sphere.radial_segments = 12
	_sphere.rings = 6
	_cylinder.top_radius = 0.5
	_cylinder.bottom_radius = 0.5
	_cylinder.height = 1.0
	_cylinder.radial_segments = 12
	_cylinder.cap_top = false
	_cylinder.cap_bottom = false
	_gem = _build_prism()
	_markers = Node3D.new()
	add_child(_markers)
	showcase = SHOWCASE.new()
	showcase.name = "BattleVFXShowcase"
	add_child(showcase)


func slash_arc(start: Vector3, finish: Vector3, tint: Color) -> MeshInstance3D:
	var span := _horizontal(finish - start)
	if span.length_squared() < 0.01:
		return null
	var point := start + span.limit_length(1.36) * 0.40 + Vector3.UP * 1.03
	var along := span.normalized()
	var slope := (along * 0.76 + Vector3.UP * 0.64).normalized()
	var across := along.cross(Vector3.UP)
	var blade := _surface(_quad, SLASH, point, tint)
	var scale := Vector3(2.15, 1.88, 1.0)
	blade.global_basis = Basis(across, slope, across.cross(slope)).scaled_local(scale)
	return _pulse(blade, 0.67)


func impact_ring(point: Vector3, tint: Color, radius := 0.68) -> MeshInstance3D:
	return _pulse(_ground_disk(IMPACT, point, radius, tint, 0.059), 0.56)


func aoe_ring(point: Vector3, radius: float, tint: Color) -> MeshInstance3D:
	return _pulse(_ground_disk(AOE, point, radius, tint, 0.045), 0.94)


func cleave_beam(start: Vector3, finish: Vector3, tint: Color) -> MeshInstance3D:
	return _beam(start, finish, 0.82, tint, 0.070, 0.78)


func dash_ribbon(start: Vector3, finish: Vector3, tint: Color) -> MeshInstance3D:
	return _beam(start, finish, 0.34, Color(tint, 0.60), 0.22, 0.39)


func shield_dome(point: Vector3, tint: Color) -> MeshInstance3D:
	var dome := _surface(_sphere, SHIELD, point + Vector3.UP * 0.94, tint)
	dome.scale = Vector3(1.64, 2.14, 1.64)
	return _pulse(dome, 0.79)


func heal_wave(point: Vector3, tint: Color) -> MeshInstance3D:
	var wave := _surface(_cylinder, HEAL, point + Vector3.UP * 0.69, tint)
	wave.scale = Vector3(1.30, 1.30, 1.30)
	return _pulse(wave, 0.93)


func status_ring(point: Vector3, tint: Color, radius := 0.63, height := 0.081) -> MeshInstance3D:
	return _pulse(_ground_disk(STATUS, point, radius, tint, height), 0.88)


func projectile(style: String, start: Vector3, finish: Vector3, tint: Color) -> MeshInstance3D:
	var initial := start + Vector3.UP * 0.98
	var destination := finish + Vector3.UP * 0.94
	var travel := destination - initial
	if travel.length_squared() < 0.01:
		return null
	var direction := travel.normalized()
	var node: MeshInstance3D
	var duration: float
	match style:
		"arrow":
			node = _mesh(_gem, _glow(tint, true), initial, self)
			node.global_basis = _long_axis(direction).scaled_local(Vector3(0.095, 0.88, 0.095))
			duration = 0.59
		"tracer":
			node = _mesh(_box, _glow(tint.lerp(Color.WHITE, 0.26)), initial, self)
			node.global_basis = Basis.looking_at(direction).scaled_local(Vector3(0.045, 0.045, clampf(travel.length() * 0.66, 0.40, 3.2)))
			duration = 0.20
		"orb":
			node = _mesh(_sphere, _glow(tint), initial, self)
			node.scale = Vector3.ONE * 0.25
			duration = 0.70
		_:
			return null
	var shot := node.create_tween().set_parallel(true)
	shot.tween_property(node, "global_position", destination, duration)
	shot.tween_property(node, "transparency", 1.0, 0.19).set_delay(maxf(0.0, duration - 0.05))
	shot.chain().tween_callback(node.queue_free)
	return node


func spawn_turret(id: int, point: Vector3, tint: Color) -> Node3D:
	expire_turret(id)
	var marker := _add_marker(point)
	var prism := _mesh(_gem, _glow(tint, true), point + Vector3.UP * 0.48, marker)
	prism.scale = Vector3(0.39, 0.74, 0.39)
	var base := _ground_disk(STATUS, point, 0.53, tint, 0.088, marker)
	base.set_instance_shader_parameter(&"persistent", true)
	var spin := prism.create_tween().set_loops()
	spin.tween_property(prism, "rotation:y", TAU, 2.8).from(0.0)
	_turrets[id] = marker
	return marker


func expire_turret(id: int) -> void:
	_release_marker(_turrets, id)


func get_turret(id: int) -> Node3D:
	return _turrets.get(id)


func start_charge(id: int, point: Vector3, tint: Color) -> Node3D:
	end_charge(id)
	var marker := _add_marker(point)
	var prism := _mesh(_gem, _glow(tint, true), point + Vector3.UP * 1.06, marker)
	prism.scale = Vector3(0.28, 0.47, 0.28)
	var hover := prism.create_tween().set_loops()
	hover.tween_property(prism, "position:y", 1.29, 0.72).set_trans(Tween.TRANS_SINE)
	hover.tween_property(prism, "position:y", 1.06, 0.72).set_trans(Tween.TRANS_SINE)
	_charges[id] = marker
	return marker


func end_charge(id: int) -> void:
	_release_marker(_charges, id)


func get_charge(id: int) -> Node3D:
	return _charges.get(id)


func floating_text(point: Vector3, words: String, color: Color, font: Font, outline: Color, lifetime: float) -> void:
	var label := Label3D.new()
	label.text = words
	label.font = font
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 45
	label.outline_size = 9
	label.outline_modulate = outline
	label.modulate = color
	label.pixel_size = 0.0045
	add_child(label)
	label.global_position = point
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "global_position", point + Vector3.UP * 0.47, lifetime)
	tween.tween_property(label, "modulate:a", 0.0, lifetime * 0.42).set_delay(lifetime * 0.58)
	tween.chain().tween_callback(label.queue_free)


func clear_markers() -> void:
	for id in _turrets.keys():
		expire_turret(id)
	for id in _charges.keys():
		end_charge(id)


func clear() -> void:
	clear_markers()
	showcase.clear()
	for node in get_children():
		if node != _markers and node != showcase:
			node.hide()
			node.queue_free()


func _ground_disk(shader: Shader, point: Vector3, radius: float, tint: Color, height: float, parent: Node3D = null) -> MeshInstance3D:
	var node := _surface(_quad, shader, point + Vector3.UP * height, tint, parent)
	node.global_basis = Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP).scaled_local(Vector3(radius * 2.0, radius * 2.0, 1.0))
	return node


func _beam(start: Vector3, finish: Vector3, width: float, tint: Color, height: float, duration: float) -> MeshInstance3D:
	var delta := _horizontal(finish - start)
	if delta.length_squared() < 0.0009:
		return null
	var direction := delta.normalized()
	var node := _surface(_quad, AOE, start + delta * 0.5 + Vector3.UP * height, tint)
	node.global_basis = Basis(direction.cross(Vector3.UP), direction, Vector3.UP).scaled_local(Vector3(width, delta.length(), 1.0))
	node.set_instance_shader_parameter(&"directional", true)
	return _pulse(node, duration)


func _pulse(node: MeshInstance3D, duration: float) -> MeshInstance3D:
	var tween := node.create_tween()
	tween.tween_method(func(value: float) -> void: node.set_instance_shader_parameter(&"progress", value), 0.0, 1.0, duration)
	tween.tween_callback(node.queue_free)
	return node


func _surface(mesh: Mesh, shader: Shader, point: Vector3, tint: Color, parent: Node3D = null) -> MeshInstance3D:
	if not _materials.has(shader):
		var material := ShaderMaterial.new()
		material.shader = shader
		_materials[shader] = material
	var node := _mesh(mesh, _materials[shader], point, parent if parent != null else self)
	node.set_instance_shader_parameter(&"tint", tint)
	return node


func _mesh(mesh: Mesh, material: Material, point: Vector3, parent: Node3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	node.global_position = point
	return node


func _glow(tint: Color, faceted := false) -> StandardMaterial3D:
	var key := Vector2i(tint.to_rgba32(), int(faceted))
	if not _luminous.has(key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(tint, 0.92)
		material.vertex_color_use_as_albedo = faceted
		material.emission_enabled = true
		material.emission = tint
		material.emission_energy_multiplier = 0.32
		_luminous[key] = material
	return _luminous[key]


func _add_marker(point: Vector3) -> Node3D:
	var node := Node3D.new()
	_markers.add_child(node)
	node.global_position = point
	return node


func _release_marker(markers: Dictionary, id: int) -> void:
	var node: Node3D = markers.get(id)
	if is_instance_valid(node):
		node.hide()
		node.queue_free()
	markers.erase(id)


func _build_prism() -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 6:
		var a := TAU * float(side) / 6.0
		var b := TAU * float(side + 1) / 6.0
		var first := Vector3(cos(a) * 0.5, 0.0, sin(a) * 0.5)
		var second := Vector3(cos(b) * 0.5, 0.0, sin(b) * 0.5)
		builder.set_color(Color.WHITE.lerp(Color(0.36, 0.61, 0.75), 0.35 * float(side % 3)))
		for vertex: Vector3 in [Vector3.UP * 0.5, first, second, Vector3.DOWN * 0.5, second, first]:
			builder.add_vertex(vertex)
	builder.generate_normals()
	return builder.commit()


static func _horizontal(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)


static func _long_axis(direction: Vector3) -> Basis:
	var hint := Vector3.FORWARD if absf(direction.y) > 0.95 else Vector3.UP
	var across := direction.cross(hint).normalized()
	return Basis(across, direction, across.cross(direction))
