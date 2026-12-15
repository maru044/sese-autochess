class_name IslandTutorialTipsController
extends CanvasLayer

const UI := preload("res://scripts/ui/sea_glass_theme.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const CELL := preload("res://scripts/autochess/autochess_board_carry_logic.gd")
const DURATION := 9.0
const FADE := 0.35
const TIPS := {
	"welcome_roam": ["探索四叶岛", "用 WASD 移动，按住 Shift 奔跑，拖动鼠标右键转动镜头。按 Esc 查看完整键位或存读档。"],
	"board_deploy": ["棋盘布阵", "按 Tab 打开布阵面板，或站在棋格上按 Q 选人、搬棋。搬运时按 X 撤回备战席，右键取消。"],
	"day_phase_advance": ["推进时段", "按 T 或点击右上角的「下一时段」，依次进入热身、午餐和备战。14:00 自动开战。"],
	"daily_furniture_q": ["家具互动", "靠近家具按 Q 坐下或使用。坐着时再按 Q 切换姿势，按 Esc 起身。"],
	"npc_interact_f": ["角色互动与爱抚", "靠近角色按 F 对话、赠礼或使用道具。对准胸部或胯下，长按鼠标左键即可爱抚。"],
	"h_spot_assign": ["互动指派", "按 H 打开互动指派，左键点选家具安排角色演出。亲自参与时，就位后按 C 切换第一或第三人称。"],
	"signal_magazine": ["信号菜单", "按鼠标中键打开信号菜单，用数字键 1–5 快速呼唤角色集合或调整状态。"],
	"battle_controls": ["自动战斗", "战斗会自动进行。按 Space 暂停或继续，按 V 展开或收起统计栏。结算后按 Enter 进入休息。"],
	"post_battle_drag": ["战后搬运", "对准倒地的角色按 E 拖动，再按 E 放下。送到 B1 温泉池里就能让她恢复。"],
	"token_shop": ["四叶草令牌", "获胜可得四叶草令牌。去出生点后方的山坡找砂糖，按 E 选购礼盒、当番项圈、跳蛋或半人马安柏。"],
	"assistant_m": ["游戏助手", "按 M 或在暂停菜单里选择「游戏助手」，可以咨询阵容搭配，也可以让助手安排别墅互动。"],
}
const KEYS := {
	"welcome_roam": [KEY_ESCAPE], "board_deploy": [KEY_TAB],
	"day_phase_advance": [KEY_T], "npc_interact_f": [KEY_F],
	"h_spot_assign": [KEY_H], "battle_controls": [KEY_SPACE, KEY_V],
	"assistant_m": [KEY_M],
}

var _shop: DAY.SHOP
var _phase: DAY
var _player: CharacterBody3D
var _residents: Node
var _board: Node
var _daily: Node
var _interaction: Node
var _spa: Node
var _keeper: Node3D
var _blocked: Callable
var _queue: Array[String] = []
var _current_id := ""
var _remaining := 0.0
var _roam := 0.0
var _scan_in := 0.0
var _opacity := 0.0
var _card := Control.new()
var _title: Label
var _body := RichTextLabel.new()
var _keys := RegEx.new()


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	UI.place(self, _card, Rect2(24,128,360,190))
	var glass := UI.sheet(_card, Rect2(0,0,360,190), UI.FROST, 16)
	glass.set_shader_parameter("quiet", true)
	var accent := ColorRect.new()
	accent.color = Color("#46b6cd")
	UI.place(_card, accent, Rect2(14,18,4,28))
	_title = UI.label(_card, "", Rect2(28,10,315,42), 24, false)
	UI.place(_card, _body, Rect2(22,55,316,124))
	_body.bbcode_enabled = true
	_body.scroll_active = false
	_body.focus_mode = Control.FOCUS_NONE
	_body.add_theme_font_override("normal_font", UI.font())
	_body.add_theme_font_size_override("normal_font_size", 19)
	_body.add_theme_color_override("default_color", UI.INK)
	_body.add_theme_constant_override("line_separation", 3)
	_keys.compile("WASD|Shift|Space|Enter|Esc|Tab|鼠标中键|鼠标左键|右键|左键|1–5|[QXTFHCVEM]")
	hide()


func bind(player: CharacterBody3D, shop: DAY.SHOP, phase: DAY, residents: Node,
		board: Node, daily: Node, interaction: Node, spa: Node, keeper: Node3D, ui_blocked: Callable) -> void:
	_player = player
	_shop = shop
	_phase = phase
	_residents = residents
	_board = board
	_daily = daily
	_interaction = interaction
	_spa = spa
	_keeper = keeper
	_blocked = ui_blocked
	shop.transaction_finished.connect(_transaction)
	shop.token_store.token_awarded.connect(func(_day, _total): _enqueue("token_shop"))
	phase.phase_changed.connect(_changed)
	_changed(-1, phase.get_phase(), shop.day)
	_check_board()


func _enqueue(id: String) -> void:
	if _shop.mark_tutorial_seen(id):
		_queue.append(id)


func _transaction(op: StringName, result: Dictionary) -> void:
	if not result.ok:
		return
	if op == &"start_new_run":
		_queue.clear()
		_current_id = ""
		_remaining = 0
		_roam = 0
		_scan_in = 0
		_opacity = 0
		hide()
		return
	if op == &"buy_offer" and _owns_units():
		_enqueue("board_deploy")
	if op == &"record_battle_outcome" and not result.won:
		_enqueue("assistant_m")
	_check_board()


func _owns_units() -> bool:
	return not _shop.bench.is_empty() or not _shop.board.is_empty()


func _check_board() -> void:
	if _shop.day==1 and _phase.get_phase()==DAY.Phase.MORNING_SHOP and not _shop.board.is_empty():
		_enqueue("day_phase_advance")


func _changed(previous: int, next: int, _day: int) -> void:
	if previous==DAY.Phase.MORNING_SHOP:
		complete("day_phase_advance")
		_queue.erase("day_phase_advance")
	match next:
		DAY.Phase.ENEMY_ARRIVAL: _enqueue("signal_magazine")
		DAY.Phase.BATTLE_PREP: _enqueue("assistant_m")
		DAY.Phase.BATTLE:
			# Reserve combat for its own card. Resume the normal FIFO afterwards.
			if not _current_id.is_empty() and _remaining>FADE:
				_queue.push_front(_current_id)
			_current_id = ""
			hide()
			_enqueue("battle_controls")
		DAY.Phase.POST_BATTLE_REST:
			complete("battle_controls")
			_queue.erase("battle_controls")


func _modal() -> bool:
	return get_tree().paused or (_blocked.is_valid() and _blocked.call())


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or _modal() or _phase.get_phase()==DAY.Phase.BATTLE:
		return
	if _player.is_riding_amber or _player.is_h_performance_view_active() or _player.tactical_input_locked:
		return
	if not _shop.has_tutorial_seen("welcome_roam") and _player.is_physics_processing() and _player.get_position_delta().slide(Vector3.UP).length_squared()>0.000001:
		_count_motion(delta)
	_scan_in -= delta
	if _scan_in<=0:
		_scan_in = 0.25
		_scan()


func _count_motion(delta: float) -> void:
	_roam += delta
	if _roam>=1.0:
		_enqueue("welcome_roam")


func _scan() -> void:
	var pos := _player.global_position
	if not _shop.has_tutorial_seen("token_shop") and is_instance_valid(_keeper) and pos.distance_to(_keeper.global_position)<=4.5:
		_enqueue("token_shop")
	if _phase.get_phase()==DAY.Phase.POST_BATTLE_REST and is_instance_valid(_spa) and not _shop.has_tutorial_seen("post_battle_drag"):
		for id in _spa.bodies:
			if _spa.can_begin_master_carry(id) or _spa._hover.get("id")==id:
				_enqueue("post_battle_drag")
				break
	if _owns_units():
		if not _shop.has_tutorial_seen("board_deploy") and CELL.is_board_cell(_board.world_to_cell(pos)):
			_enqueue("board_deploy")
		if not _shop.has_tutorial_seen("npc_interact_f"):
			for row in _residents.autonomous_roster().values():
				if row.present and not _residents.is_h_performance_borrowed(row.instance_id) and pos.distance_to(row.position)<=3.2:
					_enqueue("npc_interact_f")
					break
		if not _shop.has_tutorial_seen("h_spot_assign"):
			for anchor in _interaction.catalog.list_anchors():
				if pos.distance_to(_interaction.autonomous_anchor_point(anchor.id))<=3.5:
					_enqueue("h_spot_assign")
					break
	if not _shop.has_tutorial_seen("daily_furniture_q") and _can_use_furniture():
		_enqueue("daily_furniture_q")


func _can_use_furniture() -> bool:
	if not is_instance_valid(_daily) or _daily.has_activity() or _player.corpse_dragging:
		return false
	if _phase.get_phase()<DAY.Phase.BATTLE and CELL.is_friendly_cell(_board.world_to_cell(_player.global_position)):
		return false
	var camera := get_viewport().get_camera_3d()
	if camera==null:
		return false
	var row: Dictionary = _daily.choose_slot(_player.global_position, -camera.global_basis.z, _player.visual.global_basis.z, not _daily._logic_only)
	return row.has("slot_id")


func complete(id: String) -> void:
	if _current_id==id:
		_remaining = minf(_remaining, FADE)


func _input(event: InputEvent) -> void:
	if _current_id.is_empty() or _modal() or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_MIDDLE:
		complete("signal_magazine")
	elif event is InputEventKey:
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if key in KEYS.get(_current_id, []):
			complete(_current_id)
		elif key==KEY_Q and CELL.is_friendly_cell(_board.world_to_cell(_player.global_position)):
			complete("board_deploy")


func _process(delta: float) -> void:
	if not is_instance_valid(_player):
		return
	if is_instance_valid(_keeper) and _keeper.is_open():
		complete("token_shop")
	if is_instance_valid(_daily) and _daily.has_activity():
		complete("daily_furniture_q")
	if is_instance_valid(_spa) and _spa.master_body!=0:
		complete("post_battle_drag")
	if _modal():
		hide()
		_opacity = 0
		return
	if _current_id.is_empty():
		var index := _queue.find("battle_controls") if _phase.get_phase()==DAY.Phase.BATTLE else 0
		if index<0 or _queue.is_empty():
			hide()
			return
		_current_id = _queue.pop_at(index)
		_remaining = DURATION
		_opacity = 0
		_title.text = TIPS[_current_id][0]
		_body.text = _keys.sub(TIPS[_current_id][1], "[color=#00658a]$0[/color]", true)
	_remaining = maxf(0, _remaining-delta)
	_opacity = minf(_opacity+delta/0.25, smoothstep(0, FADE, _remaining))
	_card.modulate.a = _opacity
	_card.position.x = lerpf(-12,24,_opacity)
	visible = _remaining>0
	if not visible:
		_current_id = ""
