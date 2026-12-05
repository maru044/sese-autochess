extends Node

func _ready() -> void:
	if not OS.has_feature("pc") or Engine.is_embedded_in_editor() or DisplayServer.get_name() == "headless":
		return

	var window := get_window()
	if window.mode != Window.MODE_WINDOWED:
		return
	var screen := window.current_screen
	var screen_size := DisplayServer.screen_get_size(screen)
	var usable_size := DisplayServer.screen_get_usable_rect(screen).size
	if usable_size.x <= 0 or usable_size.y <= 0:
		return

	var preferred := Vector2i(
		ProjectSettings.get_setting("display/window/size/window_width_override"),
		ProjectSettings.get_setting("display/window/size/window_height_override")
	)
	var decorated_window := DisplayServer.window_get_size_with_decorations()
	var decoration := decorated_window - DisplayServer.window_get_size()
	# Godot applies launch-time sizes before this node starts. Preserve an explicitly
	# smaller window, while still adapting if the OS has clamped the default to an edge.
	if window.size != preferred and decorated_window.x < usable_size.x and decorated_window.y < usable_size.y:
		return
	window.mode = _preferred_mode(preferred, screen_size, usable_size, decoration)


static func _preferred_mode(preferred: Vector2i, screen_size: Vector2i, usable_size: Vector2i,
		decoration: Vector2i) -> Window.Mode:
	# Use the native QHD panel without losing pixels to the taskbar or title bar.
	if screen_size == preferred:
		return Window.MODE_FULLSCREEN
	var decorated_size := preferred + decoration.max(Vector2i.ZERO)
	if usable_size.x < decorated_size.x or usable_size.y < decorated_size.y:
		return Window.MODE_MAXIMIZED
	return Window.MODE_WINDOWED
