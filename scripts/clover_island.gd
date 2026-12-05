extends "res://scripts/cove.gd"
## Clover Island Pavilion with gentle expanded sandy beach, base limestone reefs,
## Clearwater Cove ocean/sand/grass simulation, and Lumine player controller.

const AUTOCHESS_BATTLE := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const AUTOCHESS_DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const AUTOCHESS_RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const AUTOCHESS_BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const AUTOCHESS_TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const AUTOCHESS_SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const SUMMONING_SHOP := preload("res://scripts/island/l1_summoning_shop_controller.gd")

const ISLAND_BED := "res://assets/clover_island/clover_island_bed.f32"
const ISLAND_CELLS := 512
const ISLAND_CELL := 0.20
const ISLAND_SIZE := ISLAND_CELLS * ISLAND_CELL
const ISLAND_CENTER := ISLAND_SIZE * 0.5
const GROUND_SAMPLES := ISLAND_CELLS * 2
const TERRAIN_GRID_CELLS := 256
const TERRAIN_GRID_STEP := ISLAND_SIZE / TERRAIN_GRID_CELLS
const FOOTPRINT_SURFACE_CELLS := 20
const FOOTPRINT_SURFACE_SIZE := FOOTPRINT_SURFACE_CELLS * TERRAIN_GRID_STEP
const OFFSHORE_DEPTH := 1.75
const OFFSHORE_RETURN_DEPTH := 1.55
const OFFSHORE_RETURN_DELAY := 0.65
const TREE_SHADOW_RECEIVER_LAYER := 19
const CEILING_WASH_RECEIVER_LAYER := 13
const INTERIOR_WALL_WASH_RECEIVER_LAYER := 12
const NORTHWEST_CONNECTOR_LIGHT_LAYER := 10
const REEF_SHADER := preload("res://shaders/render/limestone.gdshader")
const CEDAR_SHADER := preload("res://shaders/render/cedar_planks.gdshader")
const FURNISHING_FINISH := preload("res://shaders/render/lounge_furnishing.gdshader")
const CLEAR_GLASS := preload("res://assets/island/sunroom_glass.tres")
const ISLAND_VEGETATION := preload("res://scripts/island_vegetation.gd")
const TREE_SHADOW_CASTER := preload("res://scripts/tree_shadow_caster.gd")
const SAND_GRAINS := preload("res://scripts/characters/sand_grains.gd")
const B1_SPA := preload("res://scripts/b1_spa.gd")

var _battle_director: AUTOCHESS_BATTLE
var ground_samples: PackedFloat32Array
var footprint_surface: MeshInstance3D
var island_sand_material: ShaderMaterial
var coast_paint: Image
var pavilion_colliders: Array[Node] = []
var b1_pool_water: MeshInstance3D
var b1_spa := B1_SPA.new()
var _time_in_deep_water := 0.0

@onready var island_model: Node3D = $Landscape/IslandGeometry
@onready var vegetation: ISLAND_VEGETATION = $Landscape/Vegetation
@onready var pavilion: Node3D = $Landscape/Structures/Pavilion
@onready var shore_spawn: Marker3D = $Landscape/Structures/ShoreSpawn
@onready var central_courtyard: Node3D = get_node_or_null("Landscape/Structures/CentralCourtyard")
@onready var sand_grains: SAND_GRAINS = $Gameplay/SandGrains


func _ready() -> void:
	ground_samples = FileAccess.get_file_as_bytes(ISLAND_BED).to_float32_array()
	if ground_samples.size() != GROUND_SAMPLES * GROUND_SAMPLES or island_model == null:
		push_error("Missing Blender island geometry or baked seabed.")
		get_tree().quit(1)
		return
	super._ready()
	if player != null:
		vegetation.set_grass_actor(player)
		$Landscape/Structures/SouthRainforestGarden.bind_player(player)
		_attach_autochess()
		player.respawned.connect(vegetation.reset_grass_interaction)
		player.braked.connect(_on_player_braked)
		player.water_surface = _mean_water_level
		player.actor.enable_sand_foot_contact(player)
		player.respawned.connect(player.actor.sand_foot_contact.clear_footprints)
	_update_footprint_surface()
	_build_tree_shadows()


func _attach_autochess() -> void:
	var controller := $Landscape/Structures/SummoningShop/ShopController as SUMMONING_SHOP
	controller.bind_player(player)
	var shop := controller.shop_system
	var day_phase := AUTOCHESS_DAY_PHASE.new()
	var board_view := AUTOCHESS_BOARD_VIEW.new()
	board_view.name = "AutochessBoardView"
	central_courtyard.add_child(board_view)
	board_view.bind(shop, central_courtyard, day_phase)
	var residents := AUTOCHESS_RESIDENTS.new()
	residents.name = "AutochessHomeResidents"
	add_child(residents)
	residents.bind(shop, central_courtyard, board_view, day_phase)
	var terminal := AUTOCHESS_TERMINAL.new()
	terminal.name = "AutochessTacticalTerminal"
	add_child(terminal)
	terminal.bind(shop, board_view, player, day_phase)

	var flags := OS.get_cmdline_user_args()
	var battle := "--battle-preview" in flags
	_battle_director = AUTOCHESS_BATTLE.new()
	_battle_director.name = "AutochessBattleDirector"
	_battle_director.preview = battle
	add_child(_battle_director)
	_battle_director.bind(shop, day_phase, residents, board_view, central_courtyard)
	var daily := "--daily-preview" in flags
	var prep := "--prep-preview" in flags
	if battle:
		if not capture_dir.is_empty():
			var target := ProjectSettings.globalize_path(capture_dir)
			if not target.is_absolute_path():
				target = ProjectSettings.globalize_path("res://").path_join(target)
			if DirAccess.make_dir_recursive_absolute(target) != OK:
				push_error("Could not create battle preview capture directory: " + target)
				get_tree().quit(1)
				return
			capture_dir = target
		_deploy_board_preview(shop, true)
		controller.sync_initial_offers()
		day_phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.BATTLE)
		if capture_dir.is_empty():
			_set_review_camera(0)
	elif daily or prep:
		_deploy_daily_preview(shop)
		controller.sync_initial_offers()
		if prep:
			day_phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.BATTLE_PREP)
		if capture_dir.is_empty():
			_set_review_camera(0)
	elif "--board-preview" in flags:
		_deploy_board_preview(shop)
		controller.sync_initial_offers()
		board_view.set_inspection(Vector2i(4, 2), true)
		if capture_dir.is_empty():
			_set_review_camera(0)


func _deploy_daily_preview(shop: AUTOCHESS_SHOP) -> void:
	if not shop.start_new_run(140).ok:
		return
	for i in range(4):
		if not shop.buy_offer(i).ok:
			return
	for cell in [Vector2i(3, 1), Vector2i(5, 2), Vector2i(7, 1)]:
		if shop.bench.is_empty():
			return
		shop.deploy_from_bench(0, cell.x, cell.y)


func _deploy_board_preview(shop: AUTOCHESS_SHOP, forward := false) -> void:
	if not shop.start_new_run(140).ok or not shop.buy_exp().ok:
		return
	var cells := [Vector2i(2, 1), Vector2i(4, 2), Vector2i(6, 2), Vector2i(7, 1)]
	if forward:
		cells = [Vector2i(2, 3), Vector2i(4, 4), Vector2i(6, 4), Vector2i(7, 3)]
	for i in shop.offers.size():
		if shop.board.size() == cells.size():
			break
		if not shop.buy_offer(i).ok or shop.bench.is_empty():
			continue
		var cell: Vector2i = cells[shop.board.size()]
		shop.deploy_from_bench(shop.bench.size() - 1, cell.x, cell.y)


func _build_lighting() -> void:
	super._build_lighting()
	for path in [^"Landscape/Structures/Pavilion/02_TeakDeck", ^"Landscape/Structures/PublicLounge/Joinery/Ceiling_Teak_Slats"]:
		var wood := get_node_or_null(path) as MeshInstance3D
		if wood != null:
			wood.set_layer_mask_value(CEILING_WASH_RECEIVER_LAYER, true)
	for path in [^"01_WhiteShell", ^"11_Partitions"]:
		var wall := pavilion.get_node_or_null(path) as MeshInstance3D
		if wall != null:
			wall.set_layer_mask_value(INTERIOR_WALL_WASH_RECEIVER_LAYER, true)
			wall.set_layer_mask_value(NORTHWEST_CONNECTOR_LIGHT_LAYER, true)
	for detail: MeshInstance3D in $Landscape/Structures/NorthwestViewingConnector/Details.find_children("*", "MeshInstance3D", true, false):
		detail.set_layer_mask_value(NORTHWEST_CONNECTOR_LIGHT_LAYER, true)
	var lighting := _scene_section("Lighting")
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	sun.light_energy = 0.85
	sun.shadow_opacity = 0.33
	sun.shadow_blur = 1.7
	sun.directional_shadow_max_distance = 78.0

	var world_light := lighting.get_node("WorldEnvironment") as WorldEnvironment
	var environment := world_light.environment
	var sky_material := environment.sky.sky_material as ShaderMaterial
	sky_material.set_shader_parameter("mirror_below_horizon", true)
	environment.ambient_light_color = Color("#e0ebfb")
	environment.ambient_light_energy = 0.66
	environment.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
	environment.tonemap_exposure = 1.10
	environment.tonemap_white = 1.16
	environment.adjustment_color_correction = _make_daylight_grade()
	environment.adjustment_enabled = environment.adjustment_color_correction != null
	environment.ssao_enabled = true
	environment.ssao_radius = 0.4
	environment.ssao_intensity = 0.55


func _make_daylight_grade() -> ImageTexture3D:
	const SIZE := 33
	const SRGB_LUMA := Vector3(0.2126, 0.7152, 0.0722)
	var slices: Array[Image] = []
	for b in SIZE:
		var slice := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for g in SIZE:
			for r in SIZE:
				var rgb := Vector3(r, g, b) / float(SIZE - 1)
				var luma := rgb.dot(SRGB_LUMA)
				var lift := 0.075 * smoothstep(0.0, 0.18, luma) * (1.0 - smoothstep(0.28, 0.84, luma))
				# Raise the channels together, with a ceiling at the brightest channel.
				var peak := maxf(rgb.x, maxf(rgb.y, rgb.z))
				var gain := minf(1.0 + lift / maxf(luma, 0.001), 1.0 / maxf(peak, 0.001))
				var graded := rgb * gain
				slice.set_pixel(r, g, Color(graded.x, graded.y, graded.z))
		slices.append(slice)
	var lut := ImageTexture3D.new()
	if lut.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, slices) != OK:
		return null
	return lut


func _build_tree_shadows() -> void:
	if footprint_surface == null:
		return
	for receiver: GeometryInstance3D in $Landscape.find_children("*", "GeometryInstance3D", true, false):
		receiver.set_layer_mask_value(TREE_SHADOW_RECEIVER_LAYER, true)

	var lighting := _scene_section("Lighting")
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	# The two contributions cancel except where a tree blocks the positive light.
	var tree_light := sun.duplicate() as DirectionalLight3D
	tree_light.name = "TreeShadowLight"
	tree_light.light_energy = sun.light_energy * (1.0 - sun.shadow_opacity)
	tree_light.light_cull_mask = 1 << (TREE_SHADOW_RECEIVER_LAYER - 1)
	tree_light.shadow_caster_mask = 1 << (TREE_SHADOW_CASTER.LAYER - 1)
	tree_light.shadow_opacity = 1.0
	tree_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	tree_light.light_bake_mode = Light3D.BAKE_DISABLED
	tree_light.light_volumetric_fog_energy = 0.0

	var tree_light_balance := tree_light.duplicate() as DirectionalLight3D
	tree_light_balance.name = "TreeShadowBalance"
	tree_light_balance.shadow_enabled = false
	tree_light_balance.light_negative = true
	lighting.add_child(tree_light)
	lighting.add_child(tree_light_balance)


func _setup_simulation() -> void:
	simulation = BeachSim.new()
	simulation.nw = ISLAND_CELLS
	simulation.dxw = ISLAND_CELL
	simulation.dt = 0.005
	simulation.max_substeps = 8
	simulation.offshore_depth = OFFSHORE_DEPTH
	simulation.relax_cells = 56
	simulation.flags = BeachSim.FLAG_SEA | BeachSim.FLAG_INFILTRATION | BeachSim.FLAG_OPEN_OCEAN
	simulation.thermal_iterations = 0
	simulation.swash_wetness_time = 2.8
	simulation.foam_particle_rate = 4.25
	simulation.footprint_subdivisions = 8
	simulation.waves = _incident_waves()

	var sand := PackedFloat32Array()
	sand.resize(ground_samples.size() * 4)
	for i in ground_samples.size():
		var height := ground_samples[i]
		var texel := i * 4
		sand[texel] = height
		sand[texel + 1] = 1.0 if height < 0.0 else clampf(1.0 - height / 0.45, 0.0, 1.0) * 0.9
		sand[texel + 2] = 0.9 if height < 0.1 else 0.6
	simulation.setup(sand, 0.0)


func _incident_waves() -> Array[Vector4]:
	var args := OS.get_cmdline_user_args()
	if "--island-still" in args:
		return []
	if "--island-single-wave" in args:
		return [Vector4(0.13, 4.6, 0.25, 0.64)]
	return [
		Vector4(0.13, 4.8, 0.25, 0.16),
		Vector4(0.083, 4.2, 2.05, PI + 0.29),
		Vector4(0.075, 3.6, 3.41, -1.44),
		Vector4(0.055, 5.7, 1.21, 1.24),
	]


func _configure_water_material() -> void:
	shore_water.render_priority = -1
	var shader_waves := PackedVector4Array(simulation.waves)
	shader_waves.resize(4)
	shore_water.set_shader_parameter("waves", shader_waves)
	shore_water.set_shader_parameter("use_common_bed", true)
	shore_water.set_shader_parameter("draw_waterline", false)
	shore_water.set_shader_parameter("ocean_blend_width", 4.4)
	shore_water.set_shader_parameter("offshore_shimmer", 0.28)
	shore_water.set_shader_parameter("water_contact_gain", 1.9)
	shore_water.set_shader_parameter("sky_panorama", SKY_PANORAMA)
	shore_water.set_shader_parameter("sky_yaw", SKY_YAW)
	shore_water.set_shader_parameter("sky_panorama_strength", 0.23)
	shore_water.set_shader_parameter("mirror_far_ocean", true)
	b1_pool_water = b1_spa.configure(pavilion, shore_water)


func _build_ground(sand: ShaderMaterial, _sand_palette: Dictionary) -> void:
	sand.set_shader_parameter("use_mesh_height", true)
	sand.set_shader_parameter("island_grass", true)
	sand.set_shader_parameter("sand_color_bands", false)
	sand.set_shader_parameter("sand_ripple_strength", 0.0)
	sand.set_shader_parameter("sand_wet_color_strength", 0.58)
	sand.set_shader_parameter("swash_wetness_tex", simulation.swash_wetness_tex)
	sand.set_shader_parameter("swash_wetness_strength", 0.20)
	sand.set_shader_parameter("ivory_sand_color", preload("res://assets/environment/beach_sand/ivory_shore/ivory_sand_col.png"))
	sand.set_shader_parameter("ivory_grain_normal", preload("res://assets/environment/beach_sand/ivory_shore/ivory_grain_nor.png"))
	sand.set_shader_parameter("shore_ripples_normal", preload("res://assets/environment/beach_sand/ivory_shore/shore_ripples_nor.png"))
	sand.set_shader_parameter("shore_relief_roughness", preload("res://assets/environment/beach_sand/ivory_shore/shore_relief_roughness.png"))
	sand.set_shader_parameter("ivory_sand_color_gain", Vector3(0.90, 1.105, 1.42))
	sand.set_shader_parameter("ivory_shore_warmth", 1.0)
	sand.set_shader_parameter("ivory_shore_region", Vector4(48.0, 56.0, 26.0, 26.0))
	sand.set_shader_parameter("ivory_shore_amount", 1.0)

	var reef_material := _material(REEF_SHADER, {
		"caustic_tex": simulation.caustic_tex,
		"water_tex": simulation.water_tex,
		"water_domain": ISLAND_SIZE,
		"dynamic_water": true,
	})
	for mesh: MeshInstance3D in island_model.find_children("*", "MeshInstance3D", true, false):
		mesh.create_trimesh_collision()
		if mesh.name == &"IslandTerrain":
			mesh.material_override = sand
			_build_footprint_surface(mesh, sand)
		elif str(mesh.name).begins_with("Reef_"):
			mesh.material_override = reef_material

	_setup_pavilion_materials_and_collision(reef_material)


func _setup_pavilion_materials_and_collision(reef_material: ShaderMaterial) -> void:
	if pavilion == null:
		return
	var mat_shell := StandardMaterial3D.new()
	mat_shell.albedo_color = Color(0.95, 0.95, 0.94)
	mat_shell.roughness = 0.28

	var mat_cedar := _material(CEDAR_SHADER, {
		"plank_albedo": preload("res://assets/clover_island/cedar_planks_albedo.png"),
		"plank_normal": preload("res://assets/clover_island/cedar_planks_normal.png"),
		"plank_color_gain": Vector3(1.34, 1.13, 0.76),
	})
	var mat_bridge := mat_cedar.duplicate() as ShaderMaterial
	mat_bridge.set_shader_parameter("bridge_boards", true)

	var mat_plaster := StandardMaterial3D.new()
	mat_plaster.albedo_color = Color(0.86, 0.82, 0.77)
	mat_plaster.roughness = 0.55

	var mat_stone := StandardMaterial3D.new()
	mat_stone.albedo_color = Color(0.90, 0.86, 0.79)
	mat_stone.roughness = 0.56

	var mat_turf := StandardMaterial3D.new()
	mat_turf.albedo_color = Color(0.28, 0.48, 0.18)
	mat_turf.roughness = 0.85

	var mat_pool := StandardMaterial3D.new()
	mat_pool.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_pool.albedo_color = Color(0.08, 0.68, 0.76, 0.62)
	mat_pool.roughness = 0.06

	var mat_glass := CLEAR_GLASS.duplicate()
	mat_glass.set_shader_parameter("local_reflection_weight", 0.0)
	var mat_framed_glass := mat_glass.duplicate() as ShaderMaterial
	mat_framed_glass.set_shader_parameter("face_reflectance", 0.09)
	var mat_b1_reef := reef_material.duplicate() as ShaderMaterial
	mat_b1_reef.set_shader_parameter("natural_bedding", 0.74)
	var reef_center := pavilion.to_global(B1_SPA.CENTER)
	mat_b1_reef.set_shader_parameter("bedding_center", Vector2(reef_center.x, reef_center.z))

	var mat_arch_glass := mat_glass.duplicate() as ShaderMaterial
	mat_arch_glass.set_shader_parameter("face_reflectance", 0.14)

	var mat_spiral_brass := StandardMaterial3D.new()
	mat_spiral_brass.albedo_color = Color(0.76, 0.65, 0.44)
	mat_spiral_brass.metallic = 0.86
	mat_spiral_brass.roughness = 0.28

	var mat_spiral_led := StandardMaterial3D.new()
	mat_spiral_led.albedo_color = Color(1.0, 0.62, 0.18)
	mat_spiral_led.emission_enabled = true
	mat_spiral_led.emission = Color(1.0, 0.45, 0.08)
	mat_spiral_led.emission_energy_multiplier = 2.6

	var mat_sea_bar_led := mat_spiral_led.duplicate() as StandardMaterial3D
	mat_sea_bar_led.albedo_color = Color(1.0, 0.78, 0.52)
	mat_sea_bar_led.emission = Color(1.0, 0.64, 0.33)
	mat_sea_bar_led.emission_energy_multiplier = 1.15

	var furnishing_finishes: Dictionary[String, ShaderMaterial] = {}
	pavilion_colliders.clear()
	for mesh: MeshInstance3D in pavilion.find_children("*", "MeshInstance3D", true, false):
		var mname := str(mesh.name)
		if mname.contains("03_Glass") or mname.contains("Spiral_Bridge_GlassRailing"):
			mesh.material_override = mat_glass if mname.contains("Pods") else mat_framed_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname.contains("Spiral_GlassBridge_Deck"):
			mesh.material_override = mat_arch_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.contains("Spiral_Bridge_BrassStructure") or mname.contains("Spiral_Column_Decor") or mname.contains("L2_East_Sofa_Trim") or mname.contains("L2_East_SeaBar_Brass"):
			mesh.material_override = mat_spiral_brass
			continue
		elif mname.contains("Spiral_Outer_Stringer") or mname.contains("L2_East_Grandstand_White"):
			mesh.material_override = mat_shell
			continue
		elif mname.contains("L2_East_Grandstand_Wood"):
			mesh.material_override = mat_cedar
			continue
		elif mname.contains("Spiral_Warm_LEDs") or mname.contains("L2_East_Grandstand_LED") or mname.contains("L2_East_Pool_LED") or mname == "L2_East_SeaBar_LED":
			mesh.material_override = mat_sea_bar_led if mname == "L2_East_SeaBar_LED" else mat_spiral_led
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.contains("L2_East_Pool_Water"):
			mesh.material_override = mat_pool
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.contains("L2_East_Pool_Shell") or mname.contains("L2_East_SeaBar_White"):
			mesh.material_override = mat_shell
		elif mname == "L2_East_Sofa_BackLED":
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.begins_with("L2_East_Sofa_") or mname in ["L2_East_SeaBar_Wood", "L2_East_SeaBar_Cushion"]:
			_apply_east_furnishing_finishes(mesh, furnishing_finishes)
			# The imported collision proxies retain the established furniture footprint.
			continue
		elif mname.contains("L2_East_Planter_Pebbles"):
			mesh.material_override = mat_stone
			continue
		elif mname.contains("L2_East_Planter_Monstera") or mname.contains("L2_East_Planter_Fern"):
			continue
		elif mname.contains("02_TeakDeck"):
			mesh.material_override = mat_cedar
		elif mname.contains("05_Bridges"):
			mesh.material_override = mat_bridge
		elif mname.contains("01_WhiteShell") or mname.contains("09_Guardrails") or mname.contains("11_Partitions"):
			mesh.material_override = mat_shell
		elif mname.contains("04_InteriorStairs"):
			mesh.material_override = mat_plaster
		elif mname.contains("08_Courtyard"):
			mesh.material_override = mat_stone
		elif mname.contains("07_RoofLawn"):
			mesh.material_override = mat_turf
		elif mname.contains("06_PoolWater"):
			mesh.material_override = mat_pool
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname in ["B1_Spa_Stair_Glass", "B1_Spa_Landing_Glass"]:
			mesh.material_override = mat_framed_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname in ["B1_Spa_Layered_Reef_Facing", "B1_Spa_Reef_Soffit_Closure"]:
			mesh.material_override = mat_b1_reef

		if B1_SPA.is_non_colliding_detail(mname):
			continue

		# The imported -colonly ramps supply continuous footing under the visible treads.
		if mname.contains("04_InteriorStairs") or mname.contains("08_Courtyard") or mname.contains("10_B1PoolSteps"):
			continue
		# The glazing already supplies collision along the mullions and handrails.
		if mname.contains("12_CurtainWallFrames") or mname.contains("13_GlassRailingFrames"):
			continue
		mesh.create_trimesh_collision()
		if mname.begins_with("03_Glass") or mname in ["B1_Spa_Stair_Glass", "B1_Spa_Landing_Glass", "B1_Spa_Layered_Reef_Facing"] or mname.contains("Spiral_Bridge_GlassRailing"):
			for shape_node: CollisionShape3D in mesh.find_children("*", "CollisionShape3D", true, false):
				var glazing_shape := shape_node.shape as ConcavePolygonShape3D
				if glazing_shape != null:
					glazing_shape.backface_collision = true

	for collider: StaticBody3D in pavilion.find_children("*", "StaticBody3D", true, false):
		pavilion_colliders.append(collider)

	_setup_spiral_stair_lights()


func _apply_east_furnishing_finishes(mesh: MeshInstance3D, finishes: Dictionary[String, ShaderMaterial]) -> void:
	for surface in mesh.mesh.get_surface_count():
		var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if source == null:
			continue
		var finish_name := source.resource_name
		if not finishes.has(finish_name):
			var finish_type := 0
			if finish_name.ends_with("_Teak"):
				finish_type = 1
			elif finish_name.ends_with("_Stone"):
				finish_type = 2
			finishes[finish_name] = _material(FURNISHING_FINISH, {
				"base_color": source.albedo_color,
				"surface_roughness": source.roughness,
				"finish_type": finish_type,
			})
		mesh.set_surface_override_material(surface, finishes[finish_name])


func _add_spiral_omni_light(parent: Node3D, light_name: String, pos: Vector3, color: Color, energy: float, range_m: float, attenuation: float, specular: float) -> void:
	var light := OmniLight3D.new()
	light.name = light_name
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_m
	light.omni_attenuation = attenuation
	light.light_specular = specular
	light.shadow_enabled = false
	parent.add_child(light)


func _setup_spiral_stair_lights() -> void:
	var existing := pavilion.get_node_or_null("SpiralStairLights")
	if existing != null:
		existing.queue_free()
	var holder := Node3D.new()
	holder.name = "SpiralStairLights"
	pavilion.add_child(holder)

	var sp_center := Vector3(21.64, 0.0, 22.00)
	var tread_angles := [45.0, 135.0, 225.0, 315.0]
	var tread_heights := [4.65, 5.60, 6.55, 7.50]
	for i in tread_angles.size():
		var rad := deg_to_rad(tread_angles[i])
		var pos := Vector3(sp_center.x + 0.85 * cos(rad), tread_heights[i], sp_center.z - 0.85 * sin(rad))
		_add_spiral_omni_light(holder, "TreadLight_%d" % i, pos, Color(1.0, 0.72, 0.42), 0.32, 2.6, 1.8, 0.15)

	_add_spiral_omni_light(holder, "ColumnCapLight", Vector3(sp_center.x, 8.12, sp_center.z), Color(1.0, 0.74, 0.44), 0.45, 3.4, 1.7, 0.20)

	var bridge_angles := [85.0, 185.0]
	for i in bridge_angles.size():
		var rad := deg_to_rad(bridge_angles[i])
		var pos := Vector3(sp_center.x + 1.05 * cos(rad), 8.15, sp_center.z - 1.05 * sin(rad))
		_add_spiral_omni_light(holder, "BridgeLight_%d" % i, pos, Color(1.0, 0.70, 0.38), 0.38, 2.8, 1.8, 0.18)

	# Warm-amber accent lights for L2 East Grandstand & Open-Air Circular Pool
	var main_center := Vector3(15.0, 0.0, 15.0)
	for i in 2:
		var ang := deg_to_rad(-11.5 + i * 11.0)
		var gpos := Vector3(main_center.x + 9.57 * cos(ang), 9.13, main_center.z - 9.57 * sin(ang))
		_add_spiral_omni_light(holder, "GrandstandLight_%d" % i, gpos, Color(1.0, 0.85, 0.66), 0.24, 1.7, 1.45, 0.04)
	var pool_rad := deg_to_rad(24.0)
	var pool_pos := Vector3(main_center.x + 11.75 * cos(pool_rad), 8.45, main_center.z - 11.75 * sin(pool_rad))
	_add_spiral_omni_light(holder, "EastPoolLight", pool_pos, Color(1.0, 0.76, 0.46), 1.05, 4.5, 1.35, 0.35)
	for i in 2:
		var bang := deg_to_rad(-9.0 + i * 14.0)
		var bpos := Vector3(main_center.x + 12.78 * cos(bang), 8.25, main_center.z - 12.78 * sin(bang))
		_add_spiral_omni_light(holder, "SeaBarLight_%d" % i, bpos, Color(1.0, 0.83, 0.62), 0.16, 2.2, 1.5, 0.04)


func _build_footprint_surface(terrain: MeshInstance3D, sand: ShaderMaterial) -> void:
	var side := TERRAIN_GRID_CELLS + 1
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	for row in side:
		for column in side:
			heights[row * side + column] = _ground_height(Vector2(column, row) * TERRAIN_GRID_STEP)
	for surface in terrain.mesh.get_surface_count():
		var arrays := terrain.mesh.surface_get_arrays(surface)
		if arrays[Mesh.ARRAY_COLOR] == null:
			continue
		if coast_paint == null:
			coast_paint = Image.create_empty(side, side, false, Image.FORMAT_RGBAF)
		_rasterize_coast_paint(arrays, terrain.global_transform)
	var height_image := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	island_sand_material = sand
	sand.set_shader_parameter("island_vertex_heights", ImageTexture.create_from_image(height_image))
	if coast_paint != null:
		sand.set_shader_parameter("island_coast_paint", ImageTexture.create_from_image(coast_paint))
		sand.set_shader_parameter("use_island_coast_paint", true)

	var step_size := simulation.dxw / simulation.footprint_subdivisions
	var coordinates := PackedFloat32Array()
	coordinates.resize(roundi(FOOTPRINT_SURFACE_SIZE / step_size) + 1)
	for i in coordinates.size():
		coordinates[i] = i * step_size
	footprint_surface = MeshInstance3D.new()
	footprint_surface.name = "FootprintSurface"
	footprint_surface.mesh = _grid_surface(coordinates, coordinates, true)
	footprint_surface.material_override = sand
	footprint_surface.set_instance_shader_parameter("detailed_footprint_surface", true)
	var terrain_box := terrain.get_aabb()
	footprint_surface.custom_aabb = AABB(Vector3(0.0, terrain_box.position.y - 0.1, 0.0),
		Vector3(FOOTPRINT_SURFACE_SIZE, terrain_box.size.y + 0.2, FOOTPRINT_SURFACE_SIZE))
	footprint_surface.hide()
	$Landscape.add_child(footprint_surface)


func _rasterize_coast_paint(arrays: Array, placement: Transform3D) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var grid := PackedVector2Array()
	grid.resize(vertices.size())
	for i in vertices.size():
		var world := placement * vertices[i]
		grid[i] = Vector2(world.x, world.z) / TERRAIN_GRID_STEP
	for i in range(0, indices.size(), 3):
		var ca := colors[indices[i]]
		var cb := colors[indices[i + 1]]
		var cc := colors[indices[i + 2]]
		if maxf(ca.a, maxf(cb.a, cc.a)) < 0.001:
			continue
		var a := grid[indices[i]]
		var b := grid[indices[i + 1]]
		var c := grid[indices[i + 2]]
		var ab := b - a
		var ac := c - a
		var area := ab.cross(ac)
		if is_zero_approx(area):
			continue
		var first := Vector2i((a.min(b).min(c) - Vector2.ONE * 0.0001).ceil()).max(Vector2i.ZERO)
		var last := Vector2i((a.max(b).max(c) + Vector2.ONE * 0.0001).floor()).min(Vector2i.ONE * TERRAIN_GRID_CELLS)
		for row in range(first.y, last.y + 1):
			for column in range(first.x, last.x + 1):
				var delta := Vector2(column, row) - a
				var u := delta.cross(ac) / area
				var v := ab.cross(delta) / area
				if minf(u, v) >= -0.0001 and u + v <= 1.0001:
					coast_paint.set_pixel(column, row, ca + (cb - ca) * u + (cc - ca) * v)


func _update_footprint_surface() -> void:
	if footprint_surface == null or player == null:
		return
	var point := Vector2(player.global_position.x, player.global_position.z)
	var center := (point / TERRAIN_GRID_STEP).round() * TERRAIN_GRID_STEP
	var corner := (center - Vector2.ONE * FOOTPRINT_SURFACE_SIZE * 0.5).clamp(
		Vector2.ZERO, Vector2.ONE * (ISLAND_SIZE - FOOTPRINT_SURFACE_SIZE))
	var origin := Vector3(corner.x, 0.0, corner.y)
	if footprint_surface.visible and footprint_surface.position.is_equal_approx(origin):
		return
	footprint_surface.position = origin
	var end := corner + Vector2.ONE * FOOTPRINT_SURFACE_SIZE
	island_sand_material.set_shader_parameter("footprint_surface_bounds", Vector4(corner.x, corner.y, end.x, end.y))
	footprint_surface.show()


func _build_scenery() -> void:
	vegetation.build(_ground_height, ISLAND_SIZE, island_sand_material, pavilion, coast_paint)


func _player_spawn() -> Vector2:
	if shore_spawn != null:
		return Vector2(shore_spawn.global_position.x, shore_spawn.global_position.z)
	return Vector2(53.94, 48.29)


func _ground_height(point: Vector2) -> float:
	var texels := GROUND_SAMPLES - 1
	var uv := (point / ISLAND_SIZE * GROUND_SAMPLES - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2.ONE * texels)
	var cell := Vector2i(uv.floor()).min(Vector2i.ONE * (texels - 1))
	var fraction := uv - Vector2(cell)
	var top := cell.y * GROUND_SAMPLES + cell.x
	return lerpf(lerpf(ground_samples[top], ground_samples[top + 1], fraction.x),
		lerpf(ground_samples[top + GROUND_SAMPLES], ground_samples[top + GROUND_SAMPLES + 1], fraction.x), fraction.y)


func _in_courtyard_sand(point: Vector2) -> bool:
	var d := point - Vector2(66.2, 66.2)
	var r := d.length()
	const INV_SQ2 := 0.70710678
	var u := absf((d.x + d.y) * INV_SQ2)
	var v := absf((-d.x + d.y) * INV_SQ2)
	return r <= 7.18 and maxf(u, v) >= 5.10


func _allows_footprints(point: Vector2) -> bool:
	if _in_courtyard_sand(point) and player != null and absf(player.global_position.y - 3.40) <= 0.35:
		return true
	return _ground_height(point) < 0.90 and vegetation.coverage_at(point) < 0.40


func _footprint_depth(running: bool) -> float:
	return 0.036 if running else 0.030


func _stamp_footprint(point: Vector2, yaw: float, left: bool, depth: float) -> void:
	super._stamp_footprint(point, yaw, left, depth)
	player.actor.sand_foot_contact.mark_footprint(int(not left), point, depth)


func _mean_water_level(point: Vector3) -> float:
	if B1_SPA.contains_water_point(b1_pool_water, point):
		return b1_pool_water.global_position.y + b1_pool_water.get_aabb().position.y
	var depth := simulation.pick_depth(point.x, point.z)
	if is_nan(depth):
		return simulation.tide
	return _ground_height(Vector2(point.x, point.z)) + depth if depth > 0.002 else -10000.0


func _on_foot_planted(point: Vector2, yaw: float, left: bool, running: bool) -> void:
	if b1_spa.add_water_contact(b1_pool_water, Vector3(point.x, player.global_position.y, point.y),
			animation_time, 0.014 if running else 0.009):
		return
	if _in_courtyard_sand(point) and player != null and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, yaw, left, _footprint_depth(running))
		player.actor.sand_foot_contact.mark_footprint(int(not left), point, _footprint_depth(running))
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		sand_grains.kick(Vector3(point.x, 3.406, point.y), trailing, 0.65 if running else 0.22, 8 if running else 3)
	elif not _on_pavilion_surface():
		super._on_foot_planted(point, yaw, left, running)
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		_emit_sand_grains(point, trailing, 0.65 if running else 0.22, 8 if running else 3)


func _on_player_landed(impact_speed: float) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	var pool_strength := lerpf(0.014, 0.024, smoothstep(2.0, 7.0, impact_speed))
	if b1_spa.add_water_contact(b1_pool_water, player.global_position, animation_time, pool_strength):
		return
	if _in_courtyard_sand(point) and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, player.rotation.y, true, 0.036)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		var grains := roundi(lerpf(3.0, 12.0, strength))
		if grains > 0:
			sand_grains.kick(Vector3(point.x, 3.406, point.y), Vector2.ZERO, strength, grains)
	elif not _on_pavilion_surface():
		super._on_player_landed(impact_speed)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		_emit_sand_grains(point, Vector2.ZERO, strength, roundi(lerpf(3.0, 12.0, strength)))


func _on_player_braked(travel: Vector2) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	if _in_courtyard_sand(point) and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, player.rotation.y, true, 0.036)
		sand_grains.kick(Vector3(point.x, 3.406, point.y), travel.normalized(), 0.82, 9)
	elif not _on_pavilion_surface():
		_emit_sand_grains(point, travel.normalized(), 0.82, 9)


func _emit_sand_grains(point: Vector2, direction: Vector2, strength: float, count: int) -> void:
	if not _allows_footprints(point):
		return
	var wet := simulation.pick_wetness(point.x, point.y)
	if is_nan(wet):
		return
	var dry := (1.0 - smoothstep(0.24, 0.78, wet)) * (1.0 - smoothstep(0.001, 0.012, _contact_water_depth(point)))
	var grains := roundi(count * dry)
	if grains == 0:
		return
	var ground := _ground_height(point)
	if absf(player.global_position.y - ground) <= 0.22:
		sand_grains.kick(Vector3(point.x, ground, point.y), direction, strength * dry, grains)


func _on_pavilion_surface() -> bool:
	var feet := player.global_position
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.08,
		feet - Vector3.UP * 0.14, player.collision_mask, [player.get_rid()])
	var support := get_world_3d().direct_space_state.intersect_ray(query)
	return support.get("collider") in pavilion_colliders


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_4:
			review_camera.position = Vector3(95.0, 22.0, 95.0)
			review_camera.look_at(Vector3(64.0, 5.0, 64.0))
			review_camera.fov = 48.0
			review_camera.make_current()
		elif event.keycode == KEY_5:
			review_camera.position = Vector3(24.0, 19.0, 24.0)
			review_camera.look_at(Vector3(58.0, 4.5, 58.0))
			review_camera.fov = 52.0
			review_camera.make_current()
		elif event.keycode == KEY_6:
			review_camera.position = Vector3(45.0, 4.5, 94.0)
			review_camera.look_at(Vector3(66.2, 4.2, 66.2))
			review_camera.fov = 50.0
			review_camera.make_current()
		elif event.keycode == KEY_7:
			var amount: float = island_sand_material.get_shader_parameter("ivory_shore_amount")
			island_sand_material.set_shader_parameter("ivory_shore_amount", 1.0 - amount)
	super._unhandled_input(event)


func _run_east_walkability_test() -> void:
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.60
	var c_world := Vector2(66.2, 66.2)
	var waypoints: Array[Array] = [
		# Route A: Direct L2 East main walkway (Spiral stair -> outside platform -> inside pool -> North suites)
		[-28.0, 11.2, 7.80, "A_spiral_exit"],
		[-22.0, 11.2, 7.80, "A_south_clear"],
		[-16.0, 11.0, 7.80, "A_behind_plat_1"],
		[-10.0, 11.0, 7.80, "A_behind_plat_2"],
		[-4.0, 11.0, 7.80, "A_behind_plat_3"],
		[2.0, 10.8, 7.80, "A_behind_plat_4"],
		[8.0, 10.2, 7.80, "A_transition_1"],
		[13.0, 9.8, 7.80, "A_transition_2"],
		[18.0, 9.65, 7.80, "A_past_pool_1"],
		[24.0, 9.65, 7.80, "A_past_pool_2"],
		[30.0, 9.90, 7.80, "A_past_pool_3"],
		[36.0, 10.50, 7.80, "A_north_entry"],
		[42.0, 10.70, 7.80, "A_north_suite"],
		# Route B: Stepping up onto the 1-tier sofa viewing platform & back down
		[-21.0, 8.45, 7.80, "B_south_approach"],
		[-17.5, 8.45, 8.03, "B_south_ramp"],
		[-12.0, 8.45, 8.25, "B_plat_south"],
		[-6.0, 8.45, 8.25, "B_plat_mid"],
		[0.0, 8.45, 8.25, "B_plat_north"],
		[5.5, 8.45, 8.03, "B_north_ramp"],
		[9.0, 8.45, 7.80, "B_north_exit"],
	]
	var passed := 0
	var failed_msgs: Array[String] = []
	for wp in waypoints:
		var ang := deg_to_rad(wp[0])
		var r: float = wp[1]
		var exp_y: float = wp[2]
		var label: String = wp[3]
		var wx := c_world.x + r * cos(ang)
		var wz := c_world.y - r * sin(ang)
		var ray := PhysicsRayQueryParameters3D.create(Vector3(wx, exp_y + 0.9, wz), Vector3(wx, exp_y - 0.6, wz))
		if player != null:
			ray.exclude = [player.get_rid()]
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			failed_msgs.append("%s: NO_FLOOR" % label)
			continue
		var fy: float = hit.position.y
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, Vector3(wx, fy + 0.98, wz))
		if player != null:
			q.exclude = [player.get_rid()]
		var cols := space.intersect_shape(q, 4)
		if cols.size() > 0:
			var names: Array[String] = []
			for c in cols:
				var col_node := c.collider as Node
				names.append(col_node.get_parent().name if col_node != null and col_node.get_parent() != null else str(col_node))
			failed_msgs.append("%s: BLOCKED(fy=%.2f, hits=%s)" % [label, fy, str(names)])
		else:
			passed += 1
	print("L2_EAST_WALKABILITY_TEST: %d/%d PASS | failures=%s" % [passed, waypoints.size(), str(failed_msgs)])


func _set_review_camera(index: int) -> void:
	if "--shop-preview" in OS.get_cmdline_user_args():
		var shop := get_node_or_null("Landscape/Structures/SummoningShop/ShopController")
		if index == 0:
			if player != null:
				player.global_position = Vector3(75.5, 4.05, 69.0)
			if shop != null and shop.has_method("request_refresh"):
				shop.request_refresh()
			review_camera.position = Vector3(72.6, 5.55, 67.0)
			review_camera.look_at(Vector3(77.2, 5.0, 66.1))
			review_camera.fov = 58.0
		else:
			if shop != null and shop.has_method("request_refresh"):
				shop.request_refresh()
			review_camera.position = Vector3(73.8, 5.3, 68.5)
			review_camera.look_at(Vector3(77.1, 4.95, 65.8))
			review_camera.fov = 56.0
		review_camera.make_current()
		return
	if "--l2-lighting-check" in OS.get_cmdline_user_args():
		if index == 0:
			# Inside L2 Guest Suite 01 clearly viewing bed, headboard, bedside lamps, reading nook & ceiling
			review_camera.position = Vector3(67.5, 9.35, 54.8)
			review_camera.look_at(Vector3(70.2, 8.75, 55.2))
			review_camera.fov = 66.0
		else:
			# Inside L2 Guest Suite 01 looking toward reading lamp & sea-view curtain wall
			review_camera.position = Vector3(68.8, 9.35, 55.6)
			review_camera.look_at(Vector3(68.2, 8.95, 52.6))
			review_camera.fov = 66.0
		review_camera.make_current()
		return
	if "--grandstand-preview" in OS.get_cmdline_user_args():
		if index == 0:
			_run_east_walkability_test()
			# Exact Master arrival angle from SE spiral stair looking across sofa back, sea bar & pool
			review_camera.position = Vector3(74.8, 10.1, 74.6)
			review_camera.look_at(Vector3(77.2, 8.6, 65.2))
			review_camera.fov = 58.0
		else:
			# Elevated overview of compact 1-tier sofa platform, wide walkway, sea bar & slim circular pool
			review_camera.position = Vector3(81.5, 12.6, 72.5)
			review_camera.look_at(Vector3(73.8, 8.2, 64.8))
			review_camera.fov = 56.0
		review_camera.make_current()
		return
	if "--spiral-preview" in OS.get_cmdline_user_args():
		if index == 0:
			review_camera.position = Vector3(73.8, 9.8, 70.6)
			review_camera.look_at(Vector3(72.0, 7.6, 74.2))
			review_camera.fov = 56.0
		else:
			review_camera.position = Vector3(69.2, 5.4, 71.2)
			review_camera.look_at(Vector3(72.8, 6.4, 73.2))
			review_camera.fov = 56.0
		review_camera.make_current()
		return
	if "--battle-preview" in OS.get_cmdline_user_args():
		var mid: Vector3 = central_courtyard.grid_to_world(5, 5)
		var right: Vector3 = (central_courtyard.grid_to_world(9, 5) - central_courtyard.grid_to_world(0, 5)).normalized()
		var enemy: Vector3 = (central_courtyard.grid_to_world(5, 9) - central_courtyard.grid_to_world(5, 0)).normalized()
		if index == 0:
			review_camera.global_position = mid - right * 6.3 + enemy * 2.8 + Vector3.UP * 4.8
			review_camera.fov = 56.0
		else:
			review_camera.global_position = mid + right * 5.3 - enemy * 3.4 + Vector3.UP * 3.2
			review_camera.fov = 57.0
		review_camera.look_at(mid + Vector3.UP * 0.95)
		review_camera.make_current()
		return
	if "--prep-preview" in OS.get_cmdline_user_args():
		if index == 0:
			review_camera.global_position = Vector3(62.2, 8.45, 68.9)
			review_camera.look_at(Vector3(65.8, 3.55, 61.0))
			review_camera.fov = 56.0
		else:
			review_camera.global_position = Vector3(70.5, 6.7, 64.3)
			review_camera.look_at(Vector3(65.3, 3.9, 60.9))
			review_camera.fov = 57.0
		review_camera.make_current()
		return
	if "--daily-preview" in OS.get_cmdline_user_args():
		if index == 0:
			review_camera.global_position = Vector3(68.8, 9.1, 71.0)
			review_camera.look_at(Vector3(66.1, 3.55, 62.9))
			review_camera.fov = 56.0
		else:
			review_camera.global_position = Vector3(66.9, 5.55, 62.9)
			review_camera.look_at(Vector3(66.25, 4.85, 57.5))
			review_camera.fov = 65.0
		review_camera.make_current()
		return
	if "--board-preview" in OS.get_cmdline_user_args():
		var center: Vector3 = central_courtyard.grid_to_world(4, 3)
		var toward_enemies: Vector3 = (central_courtyard.grid_to_world(4, 9) - central_courtyard.grid_to_world(4, 0)).normalized()
		var across: Vector3 = (central_courtyard.grid_to_world(9, 3) - central_courtyard.grid_to_world(0, 3)).normalized()
		if index == 0:
			review_camera.global_position = center + toward_enemies * 7.9 + across * 2.7 + Vector3.UP * 5.7
			review_camera.look_at(center + Vector3.UP * 0.25)
			review_camera.fov = 54.0
		else:
			review_camera.global_position = center + toward_enemies * 6.2 - across * 4.8 + Vector3.UP * 3.9
			review_camera.look_at(center + Vector3.UP * 0.4)
			review_camera.fov = 58.0
		review_camera.make_current()
		return
	if "--courtyard-preview" in OS.get_cmdline_user_args():
		if index == 0:
			if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
				var preview_steps := [
					Vector2(61.4, 70.2),
					Vector2(61.9, 70.6),
					Vector2(62.2, 71.1),
					Vector2(62.7, 71.4),
					Vector2(63.1, 71.8),
					Vector2(63.6, 72.1),
				]
				for s_i in preview_steps.size():
					central_courtyard.stamp_courtyard_footprint(preview_steps[s_i], 0.95, s_i % 2 == 0, 0.036)
			review_camera.position = Vector3(61.5, 10.6, 71.8)
			review_camera.look_at(Vector3(66.2, 3.45, 66.2))
			review_camera.fov = 58.0
		else:
			review_camera.position = Vector3(59.8, 4.45, 70.2)
			review_camera.look_at(Vector3(64.8, 3.42, 68.5))
			review_camera.fov = 52.0
		review_camera.make_current()
		return
	if index == 0:
		review_camera.position = Vector3(94.0, 23.0, 92.0)
		review_camera.look_at(Vector3(58.0, 4.5, 58.0))
		review_camera.fov = 52.0
	else:
		var spawn := _player_spawn()
		var cam_x := spawn.x + 3.8
		var cam_z := spawn.y + 4.8
		var cam_y := maxf(2.3, _ground_height(Vector2(cam_x, cam_z)) + 1.8)
		review_camera.position = Vector3(cam_x, cam_y, cam_z)
		review_camera.look_at(Vector3(spawn.x, 1.0, spawn.y))
		review_camera.fov = 54.0
	review_camera.make_current()


func _capture() -> void:
	if _battle_director != null and _battle_director.preview and not _battle_director.is_capture_ready(capture_stage):
		return
	super._capture()


func _place_review_player() -> void:
	_place_player(_player_spawn())


func _process(delta: float) -> void:
	super._process(delta)
	b1_spa.expire_water_contacts(animation_time)
	_update_offshore_return(delta)
	_update_footprint_surface()
	if not capture_dir.is_empty() and not capture_busy and _battle_director != null and _battle_director.preview:
		_capture()


func _update_offshore_return(delta: float) -> void:
	if player == null:
		return
	var feet_y := player.global_position.y
	if simulation.tide - feet_y <= OFFSHORE_RETURN_DEPTH:
		_time_in_deep_water = 0.0
		return
	_time_in_deep_water += delta
	if _time_in_deep_water >= OFFSHORE_RETURN_DELAY or feet_y < -OFFSHORE_DEPTH - 0.45:
		_time_in_deep_water = 0.0
		player.reset_to_respawn()
