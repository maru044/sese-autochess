extends Node3D
## Place Prism Route's wind grass on the small island's own elevation mask.

const GRASS_MODEL := preload("res://assets/vegetation/models/grass_star_3card_gust_v7.glb")
const GRASS_ATLAS := preload("res://assets/vegetation/textures/grass_tuft_straw_minimal_v5.png")
const GRASS_SHADER := preload("res://assets/vegetation/shaders/grass_world_wind.gdshader")
const WIND_SETTINGS := preload("res://scripts/grass_wind_settings.gd")
const GRASS_INTERACTION := preload("res://scripts/grass_interaction.gd")
const MASK_SIZE := 256
const STRUCTURE_CLEARANCE := 0.8
const STRUCTURE_FEATHER := 1.6
const TILE_SIZE := 8.0
const ROOT_SPACING := 0.16
# U bounds of the grass atlas silhouette, from root to tip, padded for filtering.
# Fit each mesh LOD separately so a straight edge cannot cut across a visible leaf.
const CARD_OUTLINES := [
	[Vector2(0.45, 0.55), Vector2(0.29, 0.78), Vector2(0.08, 0.94), Vector2(0.16, 0.79), Vector2(0.52, 0.54)],
	[Vector2(0.46, 0.55), Vector2(0.09, 1.00), Vector2(0.22, 0.58)],
	[Vector2(0.19, 1.00), Vector2(0.11, 0.81)],
]

var _mask: Image
var _domain: float
var _wind_material: ShaderMaterial
var _wind_time := 0.0
var _grass_interaction := GRASS_INTERACTION.new()


func build(ground_height: Callable, domain: float, terrain_material: ShaderMaterial,
		pavilion: Node3D, coast_paint: Image) -> void:
	_domain = domain
	var noise := FastNoiseLite.new()
	noise.seed = 22837
	noise.frequency = 0.31
	noise.fractal_octaves = 3
	_mask = Image.create_empty(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_RG8)
	var cell_size := domain / MASK_SIZE
	var footprint := _pavilion_footprint(pavilion, cell_size)
	var structure_visibility := _feather_footprint(footprint, cell_size)
	var first := Vector2i(MASK_SIZE, MASK_SIZE)
	var last := Vector2i(-1, -1)
	for row in MASK_SIZE:
		for column in MASK_SIZE:
			var cell := Vector2i(column, row)
			var visibility := structure_visibility[row * MASK_SIZE + column]
			if visibility == 0.0:
				continue
			var point := (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size
			var elevation: float = ground_height.call(point)
			var border_variation := noise.get_noise_2dv(point) * 0.46
			var cover := smoothstep(0.76, 1.40, elevation + border_variation) * smoothstep(0.64, 0.85, elevation)
			if coast_paint != null:
				var paint := (coast_paint.get_pixel(column, row) + coast_paint.get_pixel(column + 1, row)
					+ coast_paint.get_pixel(column, row + 1) + coast_paint.get_pixel(column + 1, row + 1)) * 0.25
				var painted_grass := smoothstep(-0.02, 0.11, paint.g - paint.r)
				cover *= lerpf(1.0, painted_grass, paint.a)
			_mask.set_pixel(column, row, Color(cover * visibility, visibility, 0.0))
			if _mask.get_pixel(column, row).r > 0.0:
				first = first.min(cell)
				last = last.max(cell)
	terrain_material.set_shader_parameter("island_turf_mask", ImageTexture.create_from_image(_mask))
	if last.x < 0:
		return

	_wind_material = _grass_material()
	WIND_SETTINGS.update_shared_curve(_wind_material, _wind_time)
	var source := GRASS_MODEL.instantiate()
	var blade := source as MeshInstance3D
	if blade == null:
		blade = source.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
	var mesh := _grass_mesh(blade.mesh.get_aabb().size, _wind_material)
	source.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 168526
	# The shared mask is bilinear, so include the neighboring texels at the edge.
	var first_tile := Vector2i((Vector2(first - Vector2i.ONE).max(Vector2.ZERO) * cell_size / TILE_SIZE).floor())
	var last_tile := Vector2i((Vector2(last + Vector2i.ONE) * cell_size / TILE_SIZE).floor())
	for z in range(first_tile.y, last_tile.y + 1):
		for x in range(first_tile.x, last_tile.x + 1):
			_plant_tile(Vector2i(x, z), ground_height, mesh, noise, rng)


func _pavilion_footprint(pavilion: Node3D, cell_size: float) -> PackedByteArray:
	var occupied := PackedByteArray()
	occupied.resize(MASK_SIZE * MASK_SIZE)
	for mesh: MeshInstance3D in pavilion.find_children("*", "MeshInstance3D", true, false):
		var name_on_import := str(mesh.name)
		if not (name_on_import.begins_with("02_TeakDeck")
				or name_on_import.begins_with("05_Bridges")
				or name_on_import.begins_with("08_Courtyard")):
			continue
		var faces := mesh.mesh.get_faces()
		var placement := mesh.global_transform
		for i in range(0, faces.size(), 3):
			var a := placement * faces[i]
			var b := placement * faces[i + 1]
			var c := placement * faces[i + 2]
			_rasterize_footprint(occupied, Vector2(a.x, a.z) / cell_size,
				Vector2(b.x, b.z) / cell_size, Vector2(c.x, c.z) / cell_size)
	return occupied


func _feather_footprint(occupied: PackedByteArray, cell_size: float) -> PackedFloat32Array:
	var visibility := PackedFloat32Array()
	visibility.resize(occupied.size())
	visibility.fill(1.0)
	# Keep the trim and grass blades clear, then fade outwards in world metres.
	var radius := ceili((STRUCTURE_CLEARANCE + STRUCTURE_FEATHER) / cell_size + 0.5)
	for y in MASK_SIZE:
		for x in MASK_SIZE:
			var index := y * MASK_SIZE + x
			if occupied[index] == 0:
				continue
			visibility[index] = 0.0
			if x > 0 and x < MASK_SIZE - 1 and y > 0 and y < MASK_SIZE - 1 \
					and occupied[index - 1] != 0 and occupied[index + 1] != 0 \
					and occupied[index - MASK_SIZE] != 0 and occupied[index + MASK_SIZE] != 0:
				continue
			for row in range(maxi(0, y - radius), mini(MASK_SIZE, y + radius + 1)):
				for column in range(maxi(0, x - radius), mini(MASK_SIZE, x + radius + 1)):
					var neighbor := row * MASK_SIZE + column
					if occupied[neighbor] != 0:
						continue
					var distance := (Vector2(column - x, row - y).length() - 0.5) * cell_size
					var fade := smoothstep(STRUCTURE_CLEARANCE, STRUCTURE_CLEARANCE + STRUCTURE_FEATHER, distance)
					visibility[neighbor] = minf(visibility[neighbor], fade)
	return visibility


func _rasterize_footprint(occupied: PackedByteArray, a: Vector2, b: Vector2, c: Vector2) -> void:
	var ab := b - a
	var bc := c - b
	var ca := a - c
	var winding := signf(ab.cross(c - a))
	if is_zero_approx(winding):
		return
	var top_left := Vector2i(a.min(b).min(c).floor()).max(Vector2i.ZERO)
	var bottom_right := Vector2i(a.max(b).max(c).ceil()).min(Vector2i.ONE * MASK_SIZE)
	for row in range(top_left.y, bottom_right.y):
		for column in range(top_left.x, bottom_right.x):
			var p := Vector2(column + 0.5, row + 0.5)
			if winding * ab.cross(p - a) >= -0.0001 and winding * bc.cross(p - b) >= -0.0001 \
					and winding * ca.cross(p - c) >= -0.0001:
				occupied[row * MASK_SIZE + column] = 1


func set_grass_actor(actor: Node3D) -> void:
	_grass_interaction.set_actor(actor)


func reset_grass_interaction() -> void:
	_grass_interaction.reset()


func _process(delta: float) -> void:
	if _wind_material == null:
		return
	_wind_time += delta
	_wind_material.set_shader_parameter("gust_time", _wind_time)
	WIND_SETTINGS.update_shared_curve(_wind_material, _wind_time)
	_grass_interaction.update(delta, _wind_material)


func coverage_at(point: Vector2) -> float:
	if _mask == null:
		return 0.0
	var limits := Vector2.ONE * (MASK_SIZE - 1)
	var texel := (point * (MASK_SIZE / _domain) - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, limits)
	var cell := Vector2i(texel).min(Vector2i.ONE * (MASK_SIZE - 2))
	var fraction := texel - Vector2(cell)
	var a := _mask.get_pixel(cell.x, cell.y).r
	var b := _mask.get_pixel(cell.x + 1, cell.y).r
	var c := _mask.get_pixel(cell.x, cell.y + 1).r
	var d := _mask.get_pixel(cell.x + 1, cell.y + 1).r
	return lerpf(lerpf(a, b, fraction.x), lerpf(c, d, fraction.x), fraction.y)


func _plant_tile(tile: Vector2i, ground_height: Callable, mesh: Mesh, noise: FastNoiseLite,
		rng: RandomNumberGenerator) -> void:
	var origin := Vector2(tile) * TILE_SIZE
	var samples := roundi(TILE_SIZE / ROOT_SPACING)
	var step_size := TILE_SIZE / samples
	var transforms: Array[Transform3D] = []
	var color_variation: Array[Color] = []
	for z in samples:
		for x in samples:
			var jitter := Vector2(rng.randf_range(0.08, 0.92), rng.randf_range(0.08, 0.92))
			var offset := (Vector2(x, z) + jitter) * step_size
			var point := origin + offset
			var cover := coverage_at(point)
			var meadow := 0.89 + 0.10 * noise.get_noise_2d(point.x * 0.55 + 137.0, point.y * 0.55)
			if rng.randf() >= cover * lerpf(0.55, 1.0, cover) * meadow:
				continue
			var elevation: float = ground_height.call(point)
			var growth := lerpf(0.29, 1.0, smoothstep(0.0, 0.90, cover))
			# Sample in world metres so a patch continues across tile boundaries.
			var patch := noise.get_noise_2dv(point * 0.34 + Vector2(259.0, -173.0))
			var detail := noise.get_noise_2dv(point * 1.45 + Vector2(-91.0, 117.0))
			var inland := smoothstep(0.95, 1.95, elevation) * smoothstep(0.38, 0.88, cover)
			var patch_growth := clampf(0.5 + patch * 0.78 + detail * 0.12, 0.0, 1.0)
			var tuft_growth := clampf(lerpf(0.18, patch_growth, inland) + rng.randf_range(-0.06, 0.06), 0.0, 1.0)
			var height := growth * lerpf(0.47, 1.08, tuft_growth)
			var width := growth * rng.randf_range(0.68, 0.95)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(width, height, width))
			transforms.append(Transform3D(basis, Vector3(offset.x, elevation - 0.025, offset.y)))
			# Keep hue mostly tied to height, with overlapping colours in each patch.
			var green := clampf(0.22 + 0.74 * tuft_growth + 0.035 * detail + rng.randf_range(-0.035, 0.035), 0.0, 1.0)
			color_variation.append(Color(green, rng.randf(), 0.0, 0.0))
	if transforms.is_empty():
		return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for i in transforms.size():
		batch.set_instance_transform(i, transforms[i])
		batch.set_instance_custom_data(i, color_variation[i])
	var grass := MultiMeshInstance3D.new()
	grass.name = "Grass_%02d_%02d" % [tile.x, tile.y]
	grass.position = Vector3(origin.x, 0.0, origin.y)
	grass.multimesh = batch
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass.extra_cull_margin = 0.65
	$Grass.add_child(grass)


func _grass_material() -> ShaderMaterial:
	var wind_noise := NoiseTexture2D.new()
	wind_noise.width = 256
	wind_noise.height = 256
	wind_noise.seamless = true
	var wind := FastNoiseLite.new()
	wind.seed = 1947
	wind.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	wind.frequency = 0.018
	wind.fractal_octaves = 3
	wind_noise.noise = wind
	var material := ShaderMaterial.new()
	material.shader = GRASS_SHADER
	var settings := {
		"albedo_texture": GRASS_ATLAS, "alpha_cutoff": 0.34, "alpha_antialiasing_edge": 0.20,
		"grass_push_margin": GRASS_INTERACTION.MARGIN, "grass_push_vertical_range": GRASS_INTERACTION.VERTICAL_RANGE,
		"light_wrap": 0.46, "canopy_color_uniformity": 1.0, "canopy_base_color": Color.WHITE,
		"root_tone": 0.80, "tip_tone": 1.035,
		"use_noise_wind": true, "wind_noise_texture": wind_noise,
		"wind_direction": Vector2(0.88, 0.34).normalized(), "wind_strength": 0.085,
		"wind_speed": 1.08, "wind_tone_strength": 0.14,
		"gust_mix": 0.44, "gust_shared_curve": true, "gust_distance_lod": true,
		"use_biome_palette": true, "use_multimesh_color_data": true,
		"use_instance_grass_palette": true,
		"palette_dry": Color("a2b654"), "palette_green": Color("5c9f51"),
	}
	for parameter: String in settings:
		material.set_shader_parameter(parameter, settings[parameter])
	WIND_SETTINGS.apply(material, WIND_SETTINGS.DEFAULT_PARAMETERS)
	return material


func _grass_mesh(size: Vector3, material: ShaderMaterial) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var levels: Array[PackedInt32Array] = []
	for outline: Array in CARD_OUTLINES:
		var indices := PackedInt32Array()
		for card in 3:
			var angle := float(card) * PI / 3.0
			var right := Vector3(cos(angle), 0.0, -sin(angle)) * size.x
			for row in outline.size():
				var height := float(row) / float(outline.size() - 1)
				var span: Vector2 = outline[row]
				var base := vertices.size()
				for u: float in [span.x, span.y]:
					vertices.append(right * (u - 0.5) + Vector3.UP * size.y * height)
					normals.append(Vector3.UP)
					colors.append(Color(height, height, height, 1.0))
					uvs.append(Vector2(u, 1.0 - height))
				if row < outline.size() - 1:
					indices.append_array([base, base + 1, base + 3, base, base + 3, base + 2])
		levels.append(indices)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = levels[0]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {
		0.019245: levels[1], 0.047044: levels[2],
	})
	mesh.surface_set_material(0, material)
	return mesh
