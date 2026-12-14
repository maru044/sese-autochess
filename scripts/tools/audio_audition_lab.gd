extends Control

const AUDIO := preload("res://scripts/audio/island_audio_manager.gd")
const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const DESIGN := Vector2(1480,858)
var audio := AUDIO.new()
var canvas := Control.new()
var status: Label
var buttons := {}
var sliders := {}
var _prior := {}
var _last := ""


func _ready() -> void:
	add_child(audio)
	audio.played.connect(_playing)
	var backdrop := TextureRect.new()
	var sky := GradientTexture2D.new()
	sky.gradient = Gradient.new()
	sky.gradient.colors = PackedColorArray([Color("#ecfaff"),Color("#81cedc"),Color("#4b93b1")])
	sky.gradient.offsets = PackedFloat32Array([0,0.54,1])
	sky.fill_to = Vector2(0.87,1.0)
	backdrop.texture = sky
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(canvas)
	canvas.size = DESIGN
	resized.connect(_layout)
	_layout()
	UI.label(canvas,"四叶岛  /  音效试听室",Rect2(29,8,620,66),38,false)
	UI.label(canvas,"重复点击可切换同组音轨，按空格重播，Esc 停止。",Rect2(760,16,680,48),21)
	_section("01    海岛风声与海浪", "ambient", 85, ["室外","露台","室内","地下温泉"])
	_section("02    脚步与马蹄","step",205)
	_section("03    商店与界面","ui",325)
	_section("04    午后战斗","battle",445)
	_section("05    亲密音声","h",565)
	UI.sheet(canvas,Rect2(20,696,1440,147),UI.DRAWER,18)
	status = UI.label(canvas,"请选择想听的音效",Rect2(52,701,1370,58),24,false)
	_slider("Master",54)
	_slider("SFX",635)
	var stop := UI.button(canvas,"全部停止",Rect2(1224,764,198,54),stop_all,23,UI.PINK)
	stop.focus_mode = Control.FOCUS_NONE


func _layout() -> void:
	canvas.scale = Vector2.ONE * minf(size.x/DESIGN.x,size.y/DESIGN.y)
	canvas.position = (size-canvas.scale*DESIGN)/2.0


func _section(title: String, family: String, y: int, zones := []) -> void:
	UI.sheet(canvas,Rect2(20,y,1440,109),UI.FROST,17)
	UI.label(canvas,title,Rect2(43,y+3,580,40),21,false)
	var keys := AUDIO.keys_for(family)
	if not zones.is_empty():
		keys.append_array(PackedStringArray(AUDIO.AMBIENCE.keys()))
	var width := minf(220,1396.0/keys.size())
	for i in keys.size():
		var key := keys[i]
		var text: String
		if key in AUDIO.AMBIENCE:
			text = zones[i-4]
		else:
			var row: Array = AUDIO.TRACKS[key]
			text = "招募出售" if key=="coin" else row[1]
			if row[4].size()>1:
				text += " ×%d" % row[4].size()
		var button := UI.button(canvas,text,Rect2(42+i*width,y+45,width-9,50),listen.bind(key),20)
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = key
		buttons[key] = button


func _slider(bus: String, x: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	_prior[idx] = [AudioServer.get_bus_volume_db(idx),AudioServer.is_bus_mute(idx)]
	UI.label(canvas,bus,Rect2(x,767,122,46),22,false)
	var label := UI.label(canvas,"",Rect2(x+436,767,84,46),21)
	var slider := HSlider.new()
	UI.place(canvas,slider,Rect2(x+114,770,310,40))
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.focus_mode = Control.FOCUS_NONE
	slider.value = 0 if _prior[idx][1] else roundf(db_to_linear(_prior[idx][0])*100)
	label.text = "%d%%" % slider.value
	slider.value_changed.connect(func(value: float):
		AudioServer.set_bus_mute(idx,value==0)
		AudioServer.set_bus_volume_db(idx,linear_to_db(maxf(0.0001,value/100)))
		label.text = "%d%%" % value)
	sliders[bus] = slider


func _playing(key: String, path: String, db: float) -> void:
	status.text = "正在试听    %s    /    %s      %.1f dB" % [AUDIO.TRACKS[key][1],path.get_file(),db]


func listen(key: String) -> void:
	_last = key
	audio.preview(key)
	for id in buttons:
		buttons[id].highlight(id==key)


func _process(_delta: float) -> void:
	if not audio.environment.is_empty():
		status.text = "海浪  sea_waves.ogg    %.1f dB       /       风吹树叶  wind_leaves.ogg    %.1f dB" % [
			audio._loops.sea.player.volume_db,audio._loops.wind.player.volume_db]
	elif not _last.is_empty() and audio._active.is_empty() and audio._loops.is_empty() and status.text.begins_with("正在试听"):
		status.text = status.text.replace("正在试听","播放完毕")


func stop_all() -> void:
	audio.stop_all()
	status.text = "已停止播放"
	for button in buttons.values():
		button.highlight(false)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.keycode == KEY_ESCAPE:
		stop_all()
	elif event.keycode == KEY_SPACE and not _last.is_empty():
		audio.replay(_last)
		buttons[_last].highlight(true)


func _exit_tree() -> void:
	for idx in _prior:
		AudioServer.set_bus_volume_db(idx,_prior[idx][0])
		AudioServer.set_bus_mute(idx,_prior[idx][1])
