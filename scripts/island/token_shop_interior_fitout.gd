extends Node3D
## Millwork and lighting for the token exchange. Attach after the shell's
## material/collision pass; all geometry uses metres relative to shop floor.
const INTERIOR := preload("res://assets/clover_island/token_shop_fitout/interior/token_interior.glb")
const SHOP_ORIGIN := Vector3(40.05, 1.3844, 28.05)
const U := Vector3(-0.866025404, 0.0, 0.5)
const INLAND := Vector3(0.5, 0.0, 0.866025404)
const COUNTER_SHIFT := -INLAND * 0.40
const LAMP_TINT := Color("#ffce8e")
const WASH_TINT := Color("#ffd591")

@export var fixtures_enabled := true
@export var lights_enabled := true


func _ready() -> void:
	name = "InteriorFitout"
	global_transform = Transform3D(Basis(U, Vector3.UP, -INLAND), SHOP_ORIGIN)
	if fixtures_enabled:
		var art := INTERIOR.instantiate() as Node3D
		add_child(art)
		# The shell owns the two original solids and their child collision bodies.
		# Move those and the two finish groups together; leave wall shelving in place.
		var shell := get_node_or_null("../Model")
		if shell:
			for part in ["Solid_Counter", "Solid_CounterTop"]:
				var solid := shell.find_child(part, true, false) as Node3D
				if solid:
					solid.global_position += COUNTER_SHIFT
		# Godot can import the first glTF material without COLOR_0 enabled.
		# Share one local override per affected surface material, never alter the GLB.
		var fixes := {}
		for mesh: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
			if mesh.name in [&"Exchange", &"Worktop"]:
				mesh.global_position += COUNTER_SHIFT
			for index in mesh.mesh.get_surface_count():
				var m := mesh.mesh.surface_get_material(index) as StandardMaterial3D
				if m and not m.vertex_color_use_as_albedo:
					if not fixes.has(m):
						var enabled := m.duplicate() as StandardMaterial3D
						enabled.vertex_color_use_as_albedo = true
						fixes[m] = enabled
					mesh.set_surface_override_material(index, fixes[m])
		_add_body("ChartConsole", Vector3(-3.81, .418, -7.35), Vector3(.49, .83, 3.41))
		for k in 3:
			var u := -2.45 + 1.133 * k
			var d := 4.12 + .061 * u * u + .775
			_add_body("WindowSeat%d" % k, Vector3(u, .265, -d), Vector3(1.16, .53, .505), atan(.122 * u))
	if lights_enabled:
		# A broad reflected wash comes from the low side of the wooden vault.
		# The small slotted emitter in the GLB lights the upper edge of the chart.
		for k in 3:
			_omni("Cove%d" % k, Vector3(-3.56, 1.635, -6.14 - 1.26 * k), WASH_TINT, .252, 1.82)
		_omni("OpalPendant", Vector3(.51, 2.1, -8.25), LAMP_TINT, .89, 2.69)
		_omni("ChartLamp", Vector3(-3.591, 1.186, -8.649), Color("#ffbc6a"), .158, .875)
		_omni("CeilingBounce", Vector3(-.13, 2.20, -6.353), Color("#ffdcaf"), .25, 3.02)
		_omni("DisplayGlow", Vector3(1.715, 1.875, -8.844), WASH_TINT, .224, 1.26)


func _omni(label: String, point: Vector3, tint: Color, power: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.name = label
	lamp.light_color = tint
	lamp.light_energy = power
	lamp.light_specular = .45
	lamp.omni_range = reach
	lamp.omni_attenuation = 1.42
	lamp.position = point
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 23.0
	lamp.distance_fade_length = 9.0
	add_child(lamp)


func _add_body(label: String, point: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = point
	body.rotation.y = yaw
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)

