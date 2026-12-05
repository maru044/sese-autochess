extends Node3D
## The roof garden keeps irrigation and its local seed tray independent of the island water.

const IRRIGATION_SHADER := preload("res://shaders/render/roof_garden_irrigation.gdshader")
const FURNISHING := preload("res://shaders/render/lounge_furnishing.gdshader")
const REACH := 0.93
const LEVEL_TOLERANCE := 0.30
const WATER_SECONDS := 5.5
const READY_SECONDS := 1.45

enum Action { NONE, WATER, SEEDS }

@onready var _valve_point: Marker3D = $ValveApproach
@onready var _seed_point: Marker3D = $SeedApproach
@onready var _prompt: Label = $PromptLayer/Prompt
@onready var _wheel := $Joinery.find_child("Rainforest_Irrigation_Handwheel", true, false) as MeshInstance3D
@onready var _rill := $Joinery.find_child("Rainforest_Irrigation_Water", true, false) as MeshInstance3D
@onready var _rain_chain := $Joinery.find_child("Rainforest_Rain_Chain_Flow", true, false) as MeshInstance3D
@onready var _seeds := $Joinery.find_child("Rainforest_Collectable_Seeds", true, false) as MeshInstance3D

var _water := ShaderMaterial.new()
var _player: CharacterBody3D
var _irrigation_clock := 0.0
var _seeds_ready := false
var _harvests := 0
var _feedback_clock := 0.0


func _ready() -> void:
	_water.shader = IRRIGATION_SHADER
	_rill.material_override = _water
	_rill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_chain.material_override = _water
	_rain_chain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_chain.hide()
	_seeds.hide()
	_prompt.hide()
	_apply_furnishing_finishes()


func bind_player(player: CharacterBody3D) -> void:
	_player = player


func _process(delta: float) -> void:
	if _irrigation_clock > 0.0:
		var previous := _irrigation_clock
		_irrigation_clock = maxf(0.0, _irrigation_clock - delta)
		if previous > WATER_SECONDS - READY_SECONDS and _irrigation_clock <= WATER_SECONDS - READY_SECONDS:
			_seeds_ready = true
			_seeds.show()
		_water.set_shader_parameter("flow", smoothstep(0.0, 0.70, _irrigation_clock))
		if _irrigation_clock == 0.0:
			_rain_chain.hide()

	_feedback_clock = maxf(0.0, _feedback_clock - delta)
	var action := _nearest_action()
	if action == Action.NONE:
		_prompt.hide()
		return
	_prompt.show()
	if action == Action.WATER:
		if _irrigation_clock > 0.0:
			_prompt.text = "正在浇灌"
		elif _seeds_ready:
			_prompt.text = "种苗已就绪，去种植架收集"
		else:
			_prompt.text = "E  浇灌雨林花园"
	elif _feedback_clock > 0.0:
		_prompt.text = "已收集种子 ×%d" % _harvests
	elif _seeds_ready:
		_prompt.text = "E  收集种子"
	else:
		_prompt.text = "种苗待浇灌"


func _apply_furnishing_finishes() -> void:
	var finishes: Dictionary[StringName, ShaderMaterial] = {}
	for node_name: String in ["Rainforest_Secluded_Teak_Bench", "Rainforest_Cultivation_Stand_Teak",
			"Rainforest_Nook_Outdoor_Linen", "Rainforest_Cushion_Trim"]:
		var mesh := $Joinery.find_child(node_name, true, false) as MeshInstance3D
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null:
				continue
			var key := StringName(source.resource_name)
			if not finishes.has(key):
				var finish := ShaderMaterial.new()
				finish.shader = FURNISHING
				finish.set_shader_parameter("base_color", source.albedo_color)
				finish.set_shader_parameter("surface_roughness", source.roughness)
				finish.set_shader_parameter("finish_type", 1 if String(key).contains("Teak") else 0)
				finishes[key] = finish
			mesh.set_surface_override_material(surface, finishes[key])


func _nearest_action() -> Action:
	if not is_instance_valid(_player):
		return Action.NONE
	var feet := _player.global_position
	if absf(feet.y - _valve_point.global_position.y) > LEVEL_TOLERANCE:
		return Action.NONE
	var valve_distance := feet.distance_squared_to(_valve_point.global_position)
	var seed_distance := feet.distance_squared_to(_seed_point.global_position)
	if minf(valve_distance, seed_distance) > REACH * REACH:
		return Action.NONE
	return Action.WATER if valve_distance <= seed_distance else Action.SEEDS


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
	if code != KEY_E:
		return
	match _nearest_action():
		Action.WATER:
			if _irrigation_clock <= 0.0 and not _seeds_ready:
				_irrigation_clock = WATER_SECONDS
				_feedback_clock = 0.0
				_rain_chain.show()
				var tween := _wheel.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
				tween.tween_property(_wheel, "rotation:y", _wheel.rotation.y - TAU / 3.0, 0.45)
			get_viewport().set_input_as_handled()
		Action.SEEDS:
			if _seeds_ready:
				_seeds_ready = false
				_seeds.hide()
				_harvests += 1
				_feedback_clock = 2.2
			get_viewport().set_input_as_handled()

