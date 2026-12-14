extends Node3D
## Sucrose stays outside the chess roster.
const SHOP := preload("res://scripts/island/hillside_token_shop.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const HUD := preload("res://scripts/ui/sea_glass_hud.gd")
const MODEL := "res://assets/characters/vrm_roster/sucrose/sucrose.vrm"
const PROMPT := "[E] 与砂糖交谈"
const STORE := preload("res://scripts/autochess/autochess_token_store.gd")
const UI := HUD.GLASS
var summon_amber: Callable
var store: STORE
var _modal: Control
var _panel: Control
var _balance: Label
var _note: Label
var _buttons := {}
var _mouse_mode := Input.MOUSE_MODE_VISIBLE

var _player: PLAYER
var _day: DAY
var _blocked: Callable
var _avatar: MOTION
var _body: StaticBody3D
var _strip: HUD.Strip
var _speaking := false
var _clock := 0.0
var _elapsed := 0.0


func bind(player: PLAYER, day: DAY, blocked: Callable, inventory: STORE) -> void:
	_player = player
	_day = day
	_blocked = blocked
	store = inventory
	store.changed.connect(_refresh)
	_day.phase_changed.connect(_on_phase)
	global_position = SHOP.world_point(.70, 8.82)
	look_at(SHOP.world_point(.70, 6.0), Vector3.UP, true)
	_avatar = MOTION.new()
	_avatar.name = "Sucrose"
	_avatar.position.y = .0122 # Shoe sole calibration for this VRM with the shared idle.
	_avatar.model_resource = MODEL
	_avatar.motion_resource = MOTION.DAILY_IDLE
	_avatar.preview_pose_only = true
	_avatar.horizontal_motion_enabled = false
	add_child(_avatar)
	MTOON.apply(_avatar.character, "sucrose", true)
	_body = StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.height = 1.5
	capsule.radius = .22
	collider.shape = capsule
	collider.position.y = .75
	_body.add_child(collider)
	add_child(_body)
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	_strip = HUD.strip(layer, HUD.Lane.SHOP)
	_strip.text = PROMPT
	var overlay := CanvasLayer.new()
	overlay.layer = 110
	add_child(overlay)
	_modal = Control.new()
	overlay.add_child(_modal)
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.hide()
	_panel = Control.new()
	UI.place(_modal, _panel, Rect2(0,0,780,552))
	UI.hud_surface(_panel, 25)
	_modal.resized.connect(_layout)
	_layout()
	UI.label(_panel, "砂糖的令牌商店", Rect2(36,16,340,46), 30, false)
	HUD.button(_panel, "关闭", Rect2(646,22,108,44), dismiss)
	_balance = UI.label(_panel, "", Rect2(36,62,690,34), 21, false)
	for id: String in STORE.ITEMS:
		var row: Array = STORE.ITEMS[id]
		var y := 108 + _buttons.size() * 79
		var card := Control.new()
		UI.place(_panel, card, Rect2(22,y,736,72))
		UI.hud_surface(card, 12)
		UI.label(card, row[0], Rect2(20,4,460,32), 22, false)
		UI.label(card, row[2], Rect2(20,36,480,29), 17, false, UI.SECONDARY)
		UI.label(card, "%d 枚" % row[1], Rect2(495,10,85,52), 21)
		var button := HUD.button(card, "", Rect2(583,12,135,48), _trade.bind(id), id == "gift_box")
		button.add_theme_color_override("font_disabled_color", UI.SECONDARY)
		_buttons[id] = button
	_note = UI.label(_panel, "", Rect2(22,503,736,36), 19)
	_refresh()


func _layout() -> void:
	var ratio := minf(1.0, minf(_modal.size.x / 808.0, _modal.size.y / 580.0))
	_panel.scale = Vector2.ONE * ratio
	_panel.position = (_modal.size - _panel.size * ratio) * 0.5


func _refresh() -> void:
	_balance.text = "四叶草令牌：%d 枚　　精致礼盒库存：%d" % [store.tokens, store.gift_count]
	for id: String in _buttons:
		var button: Button = _buttons[id]
		button.disabled = not store.can_buy(id)
		button.text = "购买" if not button.disabled else "令牌不足"
		if id == "centaur_amber" and store.is_unlocked(id):
			button.disabled = false
			button.text = "呼唤安柏"
		elif store.is_unlocked(id):
			button.text = "已解锁"
			if id == "aphrodisiac_aroma":
				button.disabled = false
				button.text = "关闭香薰" if store.aroma_enabled else "开启香薰"


func _trade(id: String) -> void:
	if not _speaking or not _at_counter():
		dismiss()
		return
	if id == "centaur_amber" and store.is_unlocked(id):
		_note.text = "安柏在店外的沙滩上等您啦！" if summon_amber.is_valid() and summon_amber.call() else "请稍等一会儿，再呼唤安柏吧。"
	elif id == "aphrodisiac_aroma" and store.is_unlocked(id):
		store.set_aroma_enabled(not store.aroma_enabled)
		_note.text = "香气已经随海风飘开了。" if store.aroma_enabled else "香薰已经熄灭了。"
	elif store.buy(id):
		_note.text = "礼盒帮您包好啦！" if id == "gift_box" else "已解锁%s。" % STORE.ITEMS[id][0]


func _on_phase(_from: int, _to: int, _index: int) -> void:
	dismiss()


func is_open() -> bool:
	return _speaking


func _at_counter() -> bool:
	var pos := _player.global_position
	var toward := global_position - pos
	if absf(toward.y) > .45 or toward.length_squared() > 2.9 * 2.9:
		return false
	# Only from the customer side: never from the aisles, roof or back of the counter.
	var uv := SHOP.shop_coords(Vector2(pos.x, pos.z))
	if uv.x < -.77 or uv.x > 2.68 or uv.y > 7.62:
		return false
	return _day.get_phase() != DAY.Phase.BATTLE


func _can_talk() -> bool:
	if not _at_counter():
		return false
	var pos := _player.global_position
	var toward := global_position - pos
	if (_player.tactical_input_locked
			or _player.corpse_dragging or _player.daily_walk_target.is_finite()
			or _player.is_h_performance_view_active() or _blocked.call()):
		return false
	var camera := get_viewport().get_camera_3d()
	var eye := global_position + Vector3.UP * 1.4
	if camera == null or not camera.is_position_in_frustum(eye):
		return false
	var forward := -camera.global_basis.z.slide(Vector3.UP).normalized()
	if forward.dot(toward.slide(Vector3.UP).normalized()) < .5:
		return false
	# A head-height segment clears the worktop while still respecting walls and glass.
	var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.4, eye, 1,
			[_player.get_rid(), _body.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func press_interact() -> bool:
	if not _can_talk():
		return false
	_speaking = true
	_mouse_mode = Input.mouse_mode
	_player.dragging_camera = false
	_player.set_tactical_input_locked(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_strip.hide()
	_note.text = "欢迎光临！赢下每天的战斗，就能带回一枚四叶草令牌。"
	_refresh()
	_modal.show()
	return true


func dismiss() -> bool:
	if not _speaking:
		return false
	_speaking = false
	_modal.hide()
	if is_instance_valid(_player):
		_player.set_tactical_input_locked(false)
	Input.mouse_mode = _mouse_mode
	return true


func _exit_tree() -> void:
	dismiss()


func _process(delta: float) -> void:
	if not is_instance_valid(_player):
		return
	_clock += delta
	_elapsed += delta
	if _elapsed >= 1.0 / 30.0:
		var step := _elapsed
		_elapsed = 0.0
		if _player.global_position.distance_squared_to(global_position) < 25.0 * 25.0 and MOTION.pose_in_view(get_viewport().get_camera_3d(), global_position):
			_avatar.sample_time(fmod(_clock, _avatar.duration))
			# Turn toward the customer during the greeting, keeping the same footprint.
			var local := to_local(_player.global_position)
			var yaw := clampf(atan2(local.x, local.z), -.40, .40) if _speaking else 0.0
			_avatar.rotation.y = lerp_angle(_avatar.rotation.y, yaw, 1.0 - exp(-step * 7.0))
	_strip.visible = not _speaking and _can_talk()
	if _speaking and not _at_counter():
		dismiss()
