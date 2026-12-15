extends RefCounted

const PATH := "user://game_settings.cfg"
const RESOLUTIONS := [Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]
const MODES := [Window.MODE_WINDOWED, Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
const DEFAULTS := {
	"mode": 1, "resolution": 2, "quality": 1, "vsync": true,
	"master": 85, "music": 70, "sfx": 85, "voice": 90,
	"sensitivity": 1.0, "invert_y": false, "smooth": true
}

var values := DEFAULTS.duplicate()


func reset() -> void:
	values = DEFAULTS.duplicate()


func read(path := PATH) -> bool:
	reset()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return false
	for key in DEFAULTS:
		var value: Variant = config.get_value("game", key, DEFAULTS[key])
		if typeof(value) != typeof(DEFAULTS[key]):
			continue
		match key:
			"mode", "resolution", "quality":
				values[key] = clampi(value, 0, 2)
			"master", "music", "sfx", "voice":
				values[key] = clampi(value, 0, 100)
			"sensitivity":
				if is_finite(value):
					values[key] = clampf(value, 0.2, 2.0)
			_:
				values[key] = value
	return true


func save(path := PATH) -> bool:
	var config := ConfigFile.new()
	for key in DEFAULTS:
		config.set_value("game", key, values[key])
	return config.save(path) == OK


func apply(window: Window, resize := true) -> void:
	for bus in ["Master", "Music", "SFX", "Voice"]:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0:
			var volume := float(values[bus.to_lower()]) / 100.0
			AudioServer.set_bus_mute(index, volume == 0.0)
			AudioServer.set_bus_volume_db(index, linear_to_db(maxf(0.0001, volume)))
	window.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][values.quality]
	if DisplayServer.get_name() == "headless":
		if resize and MODES[values.mode] == Window.MODE_WINDOWED:
			window.size = RESOLUTIONS[values.resolution]
		return
	if resize and not Engine.is_embedded_in_editor():
		window.mode = MODES[values.mode]
		var resolution: Vector2i = RESOLUTIONS[values.resolution]
		if window.mode == Window.MODE_WINDOWED:
			window.size = resolution
			window.move_to_center()
		window.scaling_3d_scale = 1.0 if window.mode == Window.MODE_WINDOWED else minf(1.0, float(resolution.y) / window.size.y)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if values.vsync else DisplayServer.VSYNC_DISABLED)
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 8192][values.quality], true)
	RenderingServer.environment_set_ssao_quality([RenderingServer.ENV_SSAO_QUALITY_LOW,
		RenderingServer.ENV_SSAO_QUALITY_MEDIUM, RenderingServer.ENV_SSAO_QUALITY_HIGH][values.quality],
		values.quality == 0, 0.5, 2, 50.0, 300.0)
