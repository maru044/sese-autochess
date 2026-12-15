extends Node3D
## Projects dialogue above the current speaking avatar and listens to villa activity.

signal bubble_spoken(char_id: String, actor_id: String, raw_text: String, avatar: Node3D)
signal bubbles_cleared

const BUBBLES := preload("res://scripts/autochess/autochess_bubble_director.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const AUTONOMOUS := preload("res://scripts/island/island_autonomous_h_controller.gd")
const PERFORMANCES := preload("res://scripts/island/island_h_interaction_controller.gd")
const TACTILE := preload("res://scripts/island/island_tactile_interaction_controller.gd")
const RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")

const NEAR_DISTANCE := 9.0
const FAR_DISTANCE := 16.0
const BYSTANDER_RADIUS := 5.5
const SCAN_INTERVAL := 0.25
const REACTION_TIME := 0.8
const SOLO_INTERVAL := 13.0
const PAIR_WARMUP := 4.0
const PAIR_INTERVAL := 11.0
const DAILY_INTERVAL := 16.0
const PREP_INTERVAL := 11.0
const CARRY_INTERVAL := 10.0
const PAPER := Color(0.98, 0.985, 0.99, 0.92)
const CALM := Color("#7eb8da")
const FLIRT := Color("#f29cb8")
const META := Color("#a78bfa")
const ZONE_ALIASES := {
	"lounge": "l1_lounge", "dining": "l1_dining", "spa": "b1_spa",
	"west_garden": "l1_west_entry", "l1_west_garden": "l1_west_entry",
	"connector": "l1_hall", "l1_open_connector": "l1_hall",
	"spectator": "l2_east_sofa", "l2_east_terrace": "l2_east_sofa",
	"seabar": "l2_east_bar", "rainforest": "l2_rainforest",
	"l2_south_rainforest": "l2_rainforest", "northwest_walk": "l2_nw_corridor",
	"round_pool": "l2_east_sofa",
}


class SpeechEvent:
	var speakers: Array[Dictionary] = []
	var category := ""
	var zone_id := ""
	var next_sample := INF
	var solo := false


class Reaction:
	var avatar: MOTION
	var channel := ""
	var strength := 0.0
	var remaining := REACTION_TIME
	var base: Dictionary = {}
	var applied: Dictionary = {}


class BubbleView extends Control:
	var panel: PanelContainer
	var tail: Polygon2D
	var separation := 0.0


var director := BUBBLES.new()
var _home: HOME
var _auto: AUTONOMOUS
var _recovery: RECOVERY
var _player: Node3D
var _phase: PHASE
var _shop: SHOP
var _ui_blocked: Callable
var _events: Dictionary[String, SpeechEvent] = {}
var _speakers: Dictionary = {}
var _views: Dictionary[int, BubbleView] = {}
var _reactions: Dictionary[String, Reaction] = {}
var _layer: CanvasLayer
var _overlay: Control
var _font: SystemFont
var _next_scan := 0.0
var _next_daily := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 12
	_layer = CanvasLayer.new()
	_layer.name = "VillaSpeechLayer"
	_layer.layer = 7
	add_child(_layer)
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC", "sans-serif"])


func bind(home: HOME, autonomous: AUTONOMOUS, performances: PERFORMANCES, tactile: TACTILE,
		recovery: RECOVERY, player: Node3D, phase: PHASE, shop: SHOP, ui_blocked: Callable) -> bool:
	if not director.load_data():
		push_error("Could not load villa speech data")
		set_process(false)
		return false
	_home = home
	_auto = autonomous
	_recovery = recovery
	_player = player
	_phase = phase
	_shop = shop
	_ui_blocked = ui_blocked
	autonomous.speech_activity_started.connect(_on_resident_activity)
	autonomous.speech_activity_ended.connect(_finish_event)
	autonomous.speech_bug_cue.connect(_on_bug_cue)
	performances.speech_performance_started.connect(_on_stage_started)
	performances.speech_performance_ended.connect(_finish_event)
	tactile.speech_contact_cue.connect(_on_tactile_cue)
	if is_instance_valid(recovery):
		recovery.speech_bug_cue.connect(_on_bug_cue)
	phase.phase_changed.connect(_on_phase_changed)
	return true


func _on_phase_changed(_old: int, next: int, _day: int) -> void:
	_next_daily = director.clock
	if next == PHASE.Phase.BATTLE:
		clear_all()


func _blocked() -> bool:
	return (_phase == null or _phase.get_phase() == PHASE.Phase.BATTLE
		or get_tree().paused or (_ui_blocked.is_valid() and _ui_blocked.call()))


func request_interaction_line(id: int, line: String, happy := false, immediate := false) -> void:
	if _blocked():
		return
	var row := _home.speech_actor(id)
	if not row.is_empty() and _in_view(row.avatar):
		_attach(director.request_interaction(row, line, happy or immediate), row.avatar)
		if happy:
			_start_reaction(row, "gift")
			_reactions[row.actor_id].channel = "happy"
			_reactions[row.actor_id].strength = 0.75


func _on_resident_activity(kind: String, id: int, event_uid: String) -> void:
	var speaker := _home.speech_actor(id)
	if speaker.is_empty():
		return
	if kind == "solo_masturbate":
		var event := SpeechEvent.new()
		event.speakers.append(speaker)
		event.zone_id = _zone(speaker.zone_id)
		event.solo = true
		event.next_sample = director.clock + SOLO_INTERVAL
		_events[event_uid] = event
	_request(kind, speaker, event_uid)


func _on_stage_started(event_uid: String, speakers: Array[Dictionary], category: String, zone_id: String) -> void:
	if speakers.is_empty():
		return
	var event := SpeechEvent.new()
	event.speakers = speakers
	event.zone_id = _zone(zone_id)
	event.category = category
	event.solo = speakers.size() == 1
	event.next_sample = director.clock + (SOLO_INTERVAL if event.solo else PAIR_WARMUP)
	_events[event_uid] = event
	if event.solo:
		_request("solo_masturbate", speakers[0], event_uid)


func _finish_event(event_uid: String) -> void:
	_events.erase(event_uid)
	director.cancel_event(event_uid)


func _on_bug_cue(kind: String, id: int, target_name: String) -> void:
	if _blocked():
		return
	var speaker := _home.speech_actor(id) if id > 0 else {}
	if speaker.is_empty() and id < 0 and is_instance_valid(_recovery):
		var haulers: Array[Dictionary] = []
		_recovery.collect_speech_haulers(haulers)
		var key := str(HOME.enemy_visitor_id(id))
		for row in haulers:
			if row.actor_id == key:
				speaker = row
				break
	if speaker.is_empty() or not _in_view(speaker.avatar):
		return
	var ctx := {"target": target_name, "zone_id": _zone(speaker.get("zone_id", ""))}
	_attach(director.request_bug_reaction(kind, speaker, ctx), speaker.avatar)


func _on_tactile_cue(kind: String, avatar: Node3D, source: Node, owner: int) -> void:
	if _blocked():
		return
	var speaker := _home.speech_actor(owner) if source == _home else {}
	if source is PERFORMANCES:
		for event: SpeechEvent in _events.values():
			for candidate: Dictionary in event.speakers:
				if candidate.avatar == avatar:
					speaker = candidate
					break
	elif source.has_method("get_slot_offer"):
		var offer: Dictionary = source.get_slot_offer(owner)
		if not offer.is_empty():
			var config := _shop.get_unit_config(offer.character_id)
			speaker = {"actor_id": "offer:%d" % avatar.get_instance_id(), "avatar": avatar,
				"char_id": String(offer.character_id), "name": config.get("display_name", offer.character_id),
				"zone_id": "l1_hall", "faction": "ally"}
	if not speaker.is_empty():
		_request(kind, speaker)


func _process(delta: float) -> void:
	if _phase == null:
		return
	if _blocked():
		clear_all()
		director.step(delta)
		_step_events(false)
		return
	_layer.show()
	director.step(delta, _reply_in_view)
	for bubble: Dictionary in director.active_bubbles:
		var id := int(bubble.bubble_id)
		if not _speakers.has(id):
			var av := _event_avatar(bubble.actor_id, bubble.event_uid)
			_speakers[id] = av
			if is_instance_valid(av):
				bubble_spoken.emit(String(bubble.get("char_id", "")), String(bubble.get("actor_id", "")),
					String(bubble.get("raw_text", "")), av)
	_step_events(true)
	if director.clock >= _next_scan:
		_next_scan = director.clock + SCAN_INTERVAL
		_scan_residents()
	_step_reactions(delta)
	_project_views(delta)


func _step_events(enabled: bool) -> void:
	for uid: String in _events.keys():
		var event := _events[uid]
		if event.speakers.all(func(row): return not is_instance_valid(row.avatar)):
			_finish_event(uid)
			continue
		if director.clock < event.next_sample:
			continue
		var interval := SOLO_INTERVAL if event.solo else PAIR_INTERVAL
		if not enabled:
			event.next_sample = director.clock + interval * director.rng.randf_range(0.8, 1.2)
			continue
		if event.solo:
			if not _in_view(event.speakers[0].avatar):
				event.next_sample = director.clock + 2.0
				continue
			event.next_sample = director.clock + interval * director.rng.randf_range(0.8, 1.2)
			_request("solo_masturbate", event.speakers[0], uid, true)
			continue
		var first := event.speakers[0]
		var second := event.speakers[1]
		if not _in_view(first.avatar):
			first = second
			second = event.speakers[0]
		if not _in_view(first.avatar):
			event.next_sample = director.clock + 2.0
			continue
		event.next_sample = director.clock + interval * director.rng.randf_range(0.8, 1.2)
		var partner := second.duplicate()
		partner.visible = _in_view(second.avatar)
		_attach(director.request_pair(uid, first, partner, event.category, event.zone_id), first.avatar)


func _scan_residents() -> void:
	var daily_due := director.clock >= _next_daily and _phase.get_phase() != PHASE.Phase.BATTLE
	if _events.is_empty() and not daily_due:
		return
	var residents: Array[Dictionary] = []
	_home.collect_speech_residents(residents)
	if daily_due and _phase.get_phase() == PHASE.Phase.POST_BATTLE_REST and is_instance_valid(_recovery):
		_recovery.collect_speech_spa_seats(residents)
	var visible: Array[Dictionary] = []
	for row in residents:
		if _in_view(row.avatar):
			visible.append(row)
	_scan_bystanders(visible)
	if not daily_due:
		return
	var phase := _phase.get_phase()
	if phase == PHASE.Phase.BATTLE_PREP:
		var board_actors := visible.filter(func(row): return row.get("on_board", false))
		if not board_actors.is_empty():
			_next_daily = director.clock + PREP_INTERVAL * director.rng.randf_range(0.85, 1.15)
			var speaker: Dictionary = board_actors[director.rng.randi_range(0, board_actors.size() - 1)]
			var foes := board_actors.filter(func(row): return row.faction != speaker.faction)
			var opponent: Dictionary = foes[director.rng.randi_range(0, foes.size() - 1)].duplicate() if not foes.is_empty() else {}
			if not opponent.is_empty():
				opponent.visible = true
			_attach(director.request_battle_prep(speaker, opponent), speaker.avatar)
			return
	if phase == PHASE.Phase.POST_BATTLE_REST and is_instance_valid(_recovery):
		var haulers: Array[Dictionary] = []
		_recovery.collect_speech_haulers(haulers)
		var visible_haulers := haulers.filter(func(row): return _in_view(row.avatar))
		if not visible_haulers.is_empty():
			_next_daily = director.clock + CARRY_INTERVAL * director.rng.randf_range(0.85, 1.15)
			var carrier: Dictionary = visible_haulers[director.rng.randi_range(0, visible_haulers.size() - 1)]
			_attach(director.request_corpse_carry(carrier), carrier.avatar)
			return
	var candidates := visible
	if phase == PHASE.Phase.NOON_ACTIVITY:
		var dining := visible.filter(func(row): return row.get("dining", false))
		if not dining.is_empty():
			candidates = dining
	elif phase == PHASE.Phase.POST_BATTLE_REST:
		var spa := visible.filter(func(row): return row.get("spa_seated", false))
		if not spa.is_empty():
			candidates = spa
	if not candidates.is_empty():
		_next_daily = director.clock + DAILY_INTERVAL * director.rng.randf_range(0.9, 1.1)
		_request("daily_flavor", candidates[director.rng.randi_range(0, candidates.size() - 1)])


func _scan_bystanders(visible: Array[Dictionary]) -> void:
	for uid: String in _events:
		var event := _events[uid]
		var participants := {}
		var locations: Array[Vector3] = []
		for speaker: Dictionary in event.speakers:
			participants[speaker.actor_id] = true
			if is_instance_valid(speaker.avatar) and speaker.avatar.is_visible_in_tree():
				locations.append(speaker.avatar.global_position)
		if locations.is_empty():
			continue
		for row in visible:
			if not row.get("bystander", false) or participants.has(row.actor_id):
				continue
			var point: Vector3 = row.avatar.global_position
			if not locations.any(func(pos: Vector3): return pos.distance_squared_to(point) <= BYSTANDER_RADIUS * BYSTANDER_RADIUS):
				continue
			var actor: AUTONOMOUS.DESIRE.ActorState = _auto.desire.actors.get(row.actor_id)
			var level := actor.desire if actor != null else 0.0
			var bubble := director.request_bystander(row, uid, level,
				{"target": event.speakers[0].name, "zone_id": event.zone_id})
			if not bubble.is_empty():
				_attach(bubble, row.avatar)
				_start_reaction(row, bubble.tier)


func _start_reaction(row: Dictionary, tier: String) -> void:
	_restore_reaction(row.actor_id)
	var reaction := Reaction.new()
	reaction.avatar = row.avatar
	reaction.channel = "surprised" if tier == "bystander_low" else "blush"
	reaction.strength = 0.30 if tier == "bystander_high" else 0.20
	_reactions[row.actor_id] = reaction


func _step_reactions(delta: float) -> void:
	for id: String in _reactions.keys():
		var reaction := _reactions[id]
		reaction.remaining -= delta
		if reaction.remaining <= 0.0 or not is_instance_valid(reaction.avatar) or not reaction.avatar.is_visible_in_tree():
			_restore_reaction(id)
			continue
		var driver := reaction.avatar.expression_driver
		if driver == null:
			continue
		var current := driver.get_last_weights()
		if reaction.applied.is_empty() or current != reaction.applied:
			reaction.base = current
		var weights := reaction.base.duplicate()
		var pulse := sin(PI * reaction.remaining / REACTION_TIME) * reaction.strength
		weights[reaction.channel] = maxf(float(weights.get(reaction.channel, 0.0)), pulse)
		driver.apply_weights(weights)
		reaction.applied = weights


func _restore_reaction(id: String) -> void:
	var reaction: Reaction = _reactions.get(id)
	if reaction == null:
		return
	_reactions.erase(id)
	if is_instance_valid(reaction.avatar):
		var driver := reaction.avatar.expression_driver
		if driver != null and driver.get_last_weights() == reaction.applied and not reaction.applied.is_empty():
			driver.apply_weights(reaction.base)


func _request(kind: String, speaker: Dictionary, uid := "", ongoing := false) -> void:
	if _blocked() or not _in_view(speaker.avatar):
		return
	var zone := _zone(speaker.get("zone_id", ""))
	_attach(director.request(kind, speaker, uid, {"zone_id": zone}, ongoing), speaker.avatar)


static func _zone(zone_id: String) -> String:
	return ZONE_ALIASES.get(zone_id, zone_id)


func _attach(bubble: Dictionary, avatar: MOTION) -> void:
	if not bubble.is_empty():
		_speakers[int(bubble.bubble_id)] = avatar
		bubble_spoken.emit(String(bubble.get("char_id", "")), String(bubble.get("actor_id", "")),
			String(bubble.get("raw_text", "")), avatar)


func _event_avatar(actor_id: String, event_uid: String) -> MOTION:
	var event: SpeechEvent = _events.get(event_uid)
	if event != null:
		for row: Dictionary in event.speakers:
			if row.actor_id == actor_id:
				return row.avatar if is_instance_valid(row.avatar) else null
	if event_uid == "battle_prep" and is_instance_valid(_home) and actor_id.is_valid_int():
		var row := _home.speech_actor(int(actor_id))
		if not row.is_empty() and is_instance_valid(row.avatar):
			return row.avatar
	return null


func _reply_in_view(actor_id: String, event_uid: String) -> bool:
	return _in_view(_event_avatar(actor_id, event_uid))


func _drop_invisible() -> void:
	for i in range(director.active_bubbles.size() - 1, -1, -1):
		var bubble := director.active_bubbles[i]
		if not _in_view(_speakers.get(int(bubble.bubble_id))):
			director.active_bubbles.remove_at(i)


func _head(avatar: MOTION) -> Vector3:
	var head := int(avatar.semantic_bones.get("Head", -1))
	if head >= 0 and is_instance_valid(avatar.skeleton):
		return avatar.skeleton.to_global(avatar.skeleton.get_bone_global_pose(head).origin) + Vector3.UP * 0.26
	return avatar.global_position + Vector3.UP * 1.62


func _distance(point: Vector3, camera: Camera3D) -> float:
	var distance := camera.global_position.distance_to(point)
	if is_instance_valid(_player):
		distance = minf(distance, _player.global_position.distance_to(point))
	return distance


func _in_view(avatar: Variant) -> bool:
	if not is_instance_valid(avatar) or not avatar.is_visible_in_tree():
		return false
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	var point := _head(avatar as MOTION)
	return camera.is_position_in_frustum(point) and _distance(point, camera) <= FAR_DISTANCE


func _project_views(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var current := {}
	var previous := Rect2()
	var active_ids := {}
	for bubble: Dictionary in director.active_bubbles:
		var id := int(bubble.bubble_id)
		active_ids[id] = true
		var raw_avatar: Variant = _speakers.get(id)
		if not is_instance_valid(raw_avatar) or not _in_view(raw_avatar):
			if _views.has(id):
				_views[id].hide()
			continue
		var avatar := raw_avatar as MOTION
		var view: BubbleView = _views.get(id)
		if view == null:
			view = _build_view(bubble)
			_views[id] = view
		view.show()
		var point := _head(avatar)
		var distance := _distance(point, camera)
		var falloff := inverse_lerp(NEAR_DISTANCE, FAR_DISTANCE, clampf(distance, NEAR_DISTANCE, FAR_DISTANCE))
		var age := float(bubble.duration) - float(bubble.remaining)
		var opening := smoothstep(0.0, BUBBLES.FADE_IN, age)
		var closing := smoothstep(0.0, BUBBLES.FADE_OUT, float(bubble.remaining))
		var scale_factor := lerpf(1.0, 0.84, falloff) * (lerpf(0.94, 1.0, opening) + sin(PI * opening) * 0.045)
		view.scale = Vector2.ONE * scale_factor
		view.modulate.a = opening * closing * (1.0 - smoothstep(0.0, 1.0, falloff))
		var size := view.panel.size * scale_factor
		var anchor := camera.unproject_position(point)
		var position := anchor - Vector2(size.x * 0.5, size.y + 10.0 + 10.0 * (1.0 - closing))
		var bounds := get_viewport().get_visible_rect()
		position.x = clampf(position.x, bounds.position.x + 8.0, maxf(bounds.position.x + 8.0, bounds.end.x - size.x - 8.0))
		var rect := Rect2(position, size)
		var spacing := 0.0
		if previous.has_area() and rect.intersects(previous.grow(4.0)):
			spacing = maxf(size.y + 8.0, rect.end.y - previous.position.y + 8.0)
		view.separation = maxf(spacing, lerpf(view.separation, spacing, 1.0 - exp(-15.0 * delta)))
		rect.position.y -= view.separation
		if rect.position.y < bounds.position.y + 8.0:
			rect.position.y = bounds.position.y + 8.0
			if previous.has_area() and rect.intersects(previous.grow(4.0)):
				var left := previous.position.x - size.x - 8.0
				var right := previous.end.x + 8.0
				if left >= bounds.position.x + 8.0:
					rect.position.x = left
				elif right + size.x <= bounds.end.x - 8.0:
					rect.position.x = right
				else:
					rect.position.y = previous.end.y + 8.0
		view.position = rect.position
		view.tail.position = Vector2(clampf((anchor.x - rect.position.x) / scale_factor, 10.0,
			view.panel.size.x - 10.0), view.panel.size.y - 1.0)
		current[id] = true
		previous = rect
	for id: int in _views.keys():
		if not active_ids.has(id):
			_views[id].hide()
			_views[id].queue_free()
			_views.erase(id)
	for id: int in _speakers.keys():
		if not active_ids.has(id):
			_speakers.erase(id)


func _build_view(bubble: Dictionary) -> BubbleView:
	var view := BubbleView.new()
	view.name = "VillaBubble_%d" % int(bubble.bubble_id)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(view)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.panel = panel
	var tint := META if bubble.theme == "meta" else (CALM if bubble.theme == "calm" else FLIRT)
	var backing := StyleBoxFlat.new()
	backing.bg_color = PAPER
	backing.border_color = tint
	backing.set_border_width_all(1)
	backing.set_corner_radius_all(12)
	backing.content_margin_left = 13.0
	backing.content_margin_right = 13.0
	backing.content_margin_top = 7.0
	backing.content_margin_bottom = 7.0
	backing.shadow_color = Color(0.13, 0.22, 0.30, 0.16)
	backing.shadow_size = 4
	panel.add_theme_stylebox_override("panel", backing)
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = bubble.text
	label.add_theme_font_override("font", _font)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color("#253540"))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var max_width := minf(330.0, get_viewport().get_visible_rect().size.x - 44.0)
	label.custom_minimum_size.x = clampf(ceilf(_font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x), 48.0, maxf(48.0, max_width))
	panel.add_child(label)
	view.add_child(panel)
	panel.size = panel.get_combined_minimum_size()
	var tail := Polygon2D.new()
	tail.color = tint
	tail.polygon = PackedVector2Array([Vector2(-7, 0), Vector2(7, 0), Vector2(0, 7)])
	tail.position = Vector2(panel.size.x * 0.5, panel.size.y - 1.0)
	view.add_child(tail)
	view.tail = tail
	var inset := Polygon2D.new()
	inset.color = PAPER
	inset.polygon = PackedVector2Array([Vector2(-5, -1), Vector2(5, -1), Vector2(0, 5)])
	tail.add_child(inset)
	return view


func clear_all() -> void:
	var had_any := not director.active_bubbles.is_empty() or not _speakers.is_empty()
	director.clear_all()
	_speakers.clear()
	for id: String in _reactions.keys():
		_restore_reaction(id)
	for view: BubbleView in _views.values():
		view.hide()
		view.queue_free()
	_views.clear()
	if is_instance_valid(_layer):
		_layer.hide()
	if had_any:
		bubbles_cleared.emit()


func _exit_tree() -> void:
	clear_all()
