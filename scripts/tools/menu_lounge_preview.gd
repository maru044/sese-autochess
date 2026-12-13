extends "res://scripts/ui/main_menu_controller.gd"
## 1 title, 2 difficulty, 3 unobstructed lounge, 4 saves. Keys 5–8 compare lighting.

var _stage: STAGE


func _ready() -> void:
	super._ready()
	for child in get_children():
		if child is STAGE:
			_stage = child


func display(which: int) -> void:
	_layout.visible = which != 3
	var target := -1
	if which == 2:
		target = 1
	elif which == 4:
		target = 2
	if active != target:
		select(target)


func _input(event: InputEvent) -> void:
	if not _stage or not event is InputEventKey or not event.pressed or event.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		super._input(event)
		return
	var rig := _stage.rig
	match event.keycode:
		KEY_1, KEY_2, KEY_3, KEY_4:
			display(event.keycode - KEY_1 + 1)
		KEY_5, KEY_6, KEY_7, KEY_8:
			rig.select_lighting(event.keycode - KEY_5)
		KEY_F:
			rig.fill(not rig.fill_on)
		KEY_G:
			rig.relief(not rig.wall_on)
		KEY_T:
			rig.toggle_deck()
		KEY_SPACE:
			_stage.still = not _stage.still
		KEY_R:
			_stage.at = 0.0
			_stage.poses.sample(_stage.at)
		KEY_ESCAPE:
			if active < 0:
				get_tree().quit()
			else:
				super._input(event)
		_:
			return
	get_viewport().set_input_as_handled()

