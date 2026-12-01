extends Node3D
## A mirrored frustum per flat glazing surface, shared by the panes on that surface.

const CLEAR_GLASS := preload("res://assets/island/sunroom_glass.tres")
const GLASS_TRANSMISSION := preload("res://shaders/render/sunroom_glass_transmission.gdshader")
const GLASS_LAYER := 1 << 1
const REFLECTION_SORT_OFFSET := 0.005
const REFLECTION_RANGE := 26.0
const SHOWER_REFLECTION_RANGE := 12.0
const ROOF_NORMAL := Vector3(-0.105, 1.0, 0.0)

@export var transmission_absorption_per_meter := Vector3.ZERO


class GlazingPlane:
	var center: Vector3
	var normal: Vector3
	var up: Vector3
	var span: Vector2
	var capture_range: float
	var viewport: SubViewport
	var camera: Camera3D
	var material: ShaderMaterial


var _planes: Array[GlazingPlane] = []


func _ready() -> void:
	_add_plane("West", Vector3(-2.191, 2.5, 0), Vector3.LEFT, Vector3.UP, 3.16, Vector2i(560, 224))
	_add_plane("East", Vector3(2.209, 2.5, 0), Vector3.RIGHT, Vector3.UP, 3.16, Vector2i(560, 224))
	_add_plane("Sea", Vector3(0, 2.5, -3.809), Vector3.FORWARD, Vector3.UP, 3.16, Vector2i(336, 224))
	_add_plane("Shore", Vector3(0, 2.5, 3.809), Vector3.BACK, Vector3.UP, 3.16, Vector2i(336, 224))
	_add_plane("Roof", Vector3(0, 3.771, 0), ROOF_NORMAL, Vector3.BACK, 8.32, Vector2i(240, 384))
	_add_plane("ShowerAisle", Vector3(0.78, 2.186, 1.23), Vector3.LEFT, Vector3.UP, 2.24,
		Vector2i(192, 216), SHOWER_REFLECTION_RANGE)
	_add_plane("ShowerEast", Vector3(2.06, 2.186, 1.23), Vector3.RIGHT, Vector3.UP, 2.24,
		Vector2i(192, 216), SHOWER_REFLECTION_RANGE)
	_add_plane("ShowerEnd", Vector3(1.42, 2.186, 0.25), Vector3.FORWARD, Vector3.UP, 2.24,
		Vector2i(128, 216), SHOWER_REFLECTION_RANGE)
	var transmission: ShaderMaterial
	if not transmission_absorption_per_meter.is_zero_approx():
		transmission = ShaderMaterial.new()
		transmission.shader = GLASS_TRANSMISSION
		transmission.set_shader_parameter("absorption_per_meter", transmission_absorption_per_meter)
	for pane: MeshInstance3D in $Architecture.find_children("*", "MeshInstance3D", true, false):
		if pane.get_active_material(0) != CLEAR_GLASS:
			continue
		var center := to_local(pane.global_position)
		_bind_glass(pane, _plane_for(center).material, transmission)


func _bind_glass(pane: MeshInstance3D, reflection: ShaderMaterial, transmission: ShaderMaterial) -> void:
	pane.layers = GLASS_LAYER
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pane.material_override = reflection
	if transmission == null:
		return
	# Keep both draws at pane depth and put reflection just after its own filter.
	pane.sorting_offset = REFLECTION_SORT_OFFSET
	var filter := MeshInstance3D.new()
	filter.name = "Transmission"
	filter.mesh = pane.mesh
	filter.layers = GLASS_LAYER
	filter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	filter.material_override = transmission
	pane.add_child(filter)
	var thickness := 0.010 if str(pane.name).begins_with("ShowerGlass_") else 0.018
	filter.set_instance_shader_parameter("glass_thickness", thickness)


func _plane_for(center: Vector3) -> GlazingPlane:
	var closest: GlazingPlane
	var closest_distance := INF
	for plane in _planes:
		var distance := absf((center - plane.center).dot(plane.normal))
		if distance < closest_distance:
			closest = plane
			closest_distance = distance
	return closest


func _add_plane(label: String, center: Vector3, normal: Vector3, up: Vector3, height: float,
		pixels: Vector2i, capture_range := REFLECTION_RANGE) -> void:
	var plane := GlazingPlane.new()
	plane.center = center
	plane.normal = normal.normalized()
	plane.up = up
	plane.span = Vector2(height * float(pixels.x) / pixels.y, height)
	plane.capture_range = capture_range
	plane.viewport = SubViewport.new()
	plane.viewport.name = label + "Reflection"
	plane.viewport.size = pixels
	plane.viewport.use_hdr_2d = true
	plane.viewport.positional_shadow_atlas_size = 0
	plane.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(plane.viewport)

	plane.camera = Camera3D.new()
	plane.camera.keep_aspect = Camera3D.KEEP_HEIGHT
	plane.camera.cull_mask &= ~GLASS_LAYER
	plane.viewport.add_child(plane.camera)
	plane.camera.make_current()

	plane.material = CLEAR_GLASS.duplicate()
	plane.material.set_shader_parameter("local_reflection", plane.viewport.get_texture())
	plane.material.set_shader_parameter("reflection_texel", Vector2.ONE / Vector2(pixels))
	_planes.append(plane)


func _process(_delta: float) -> void:
	var eye := get_viewport().get_camera_3d()
	if eye == null:
		return
	var frustum := eye.get_frustum()
	var eye_position := eye.get_camera_transform().origin
	for plane in _planes:
		_update_plane(plane, eye_position, eye.far, frustum)


func _update_plane(plane: GlazingPlane, eye: Vector3, far: float, frustum: Array[Plane]) -> void:
	var center := to_global(plane.center)
	var normal := (global_basis * plane.normal).normalized()
	var offset := eye - center
	var height := offset.dot(normal)
	var distance := absf(height)
	var back := -normal * signf(height)
	var right := (global_basis * plane.up).cross(back).normalized()
	var up := back.cross(right)
	var weight := smoothstep(0.055, 0.20, distance) * (1.0
		- smoothstep(plane.capture_range * (19.0 / REFLECTION_RANGE), plane.capture_range, offset.length()))
	if weight > 0.0 and not _overlaps_view(center, right * plane.span.x * 0.5, up * plane.span.y * 0.5, frustum):
		weight = 0.0
	if weight <= 0.0:
		plane.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		plane.material.set_shader_parameter("local_reflection_weight", 0.0)
		return

	# Aim the reflection camera straight through the pane. Its offset frustum has the
	# pane as its near plane, so objects behind the reflective surface cannot appear in it.
	var mirror := eye - 2.0 * height * normal
	var clip := distance + 0.025
	var scale_at_clip := clip / distance
	var shift := Vector2((center - mirror).dot(right), (center - mirror).dot(up)) * scale_at_clip
	plane.camera.global_transform = Transform3D(Basis(right, up, back), mirror)
	plane.camera.set_frustum(plane.span.y * scale_at_clip, shift, clip, far + clip)
	plane.material.set_shader_parameter("reflection_center", center)
	plane.material.set_shader_parameter("reflection_right", right / plane.span.x)
	plane.material.set_shader_parameter("reflection_up", up / plane.span.y)
	plane.material.set_shader_parameter("local_reflection_weight", weight)
	plane.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _overlaps_view(center: Vector3, right: Vector3, up: Vector3, frustum: Array[Plane]) -> bool:
	for edge in frustum:
		var extent := absf(edge.normal.dot(right)) + absf(edge.normal.dot(up))
		if edge.distance_to(center) > extent:
			return false
	return true
