extends Node3D
## Orbit, framing and timeline controls shared by the standalone paired-motion viewer.
const FPS := 30.0
var duration := 16.0
var character: Node3D
var skeleton: Skeleton3D
var player: AnimationPlayer
var clip_name: StringName
var camera: Camera3D
var timeline := HSlider.new()
var status := Label.new()
var play_button := Button.new()
var playing := true
var time := 0.0
var yaw := 0.35
var pitch := 0.15
var distance := 3.0
var camera_target := Vector3.ZERO
var dragging := false
var environment: Environment
var sun_light: DirectionalLight3D
var fill_light: DirectionalLight3D
var overlay := MeshInstance3D.new()
var overlay_lines := ImmediateMesh.new()
var overlay_material := StandardMaterial3D.new()
var body_bones := ["下半身", "上半身", "上半身2", "首", "頭", "肩.L", "腕.L", "ひじ.L", "手首.L", "肩.R", "腕.R", "ひじ.R", "手首.R", "足.L", "ひざ.L", "足首.L", "つま先.L", "足.R", "ひざ.R", "足首.R", "つま先.R"]

func _build_stage(bounds: AABB) -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("192431")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c2cde0")
	env.ambient_light_energy = 0.30
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	world.environment = env
	environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.light_color = Color(1.0, 0.98, 0.95)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 14.0
	sun.shadow_bias = 0.04
	sun_light = sun
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 145, 0)
	fill.light_color = Color(0.92, 0.95, 1.0)
	fill.light_energy = 0.20
	fill_light = fill
	add_child(fill)
	var floor_node := MeshInstance3D.new()
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(8, 8)
	floor_node.mesh = floor_mesh
	floor_node.position = Vector3(camera_target.x, minf(0, bounds.position.y - 0.02), camera_target.z)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("384650")
	material.roughness = 1.0
	floor_node.material_override = material
	add_child(floor_node)
	camera = Camera3D.new()
	camera.fov = 38
	camera.near = 0.02
	camera.current = true
	add_child(camera)
	_update_camera()

func seek_frame(frame: int) -> void:
	time = clampf(float(frame) / FPS, 0.0, duration)
	_seek_animation(time)
	timeline.set_value_no_signal(time)
	_refresh_ui()

func _refresh_ui() -> void:
	status.text = "帧 %03d / %d  |  %.2f s" % [roundi(time * FPS), roundi(duration * FPS), time]
	play_button.text = "暂停" if playing else "播放"

func _seek_animation(value: float) -> void:
	player.seek(value, true)
	skeleton.force_update_all_bone_transforms()

func _advance_animation(delta: float) -> void:
	time = minf(time + delta, duration)
	player.seek(time, true)

func _update_camera() -> void:
	camera.position = camera_target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.look_at(camera_target)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT: dragging = event.pressed
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance * (0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 0.8, 8.0)
			_update_camera()
	elif event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * 0.008
		pitch = clampf(pitch + event.relative.y * 0.008, -0.7, 1.1)
		_update_camera()
	elif event.is_action_pressed("ui_accept"):
		playing = not playing
		_refresh_ui()
