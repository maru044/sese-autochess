class_name IslandHInteractionController
extends Node3D

signal assignment_changed(active: bool)
signal manual_performance_starting(anchor_id: String, operator_ids: Array)
signal autonomous_group_stopped(anchor_id: String)
signal speech_performance_started(event_uid: String, speakers: Array[Dictionary], category: String, zone_id: String)
signal speech_performance_ended(event_uid: String)

const MASTER_VIEW := preload("res://scripts/island/master_view_camera.gd")
const ANCHORS := preload("res://scripts/autochess/autochess_h_anchor_catalog.gd")
const RUN_STATE := preload("res://scripts/autochess/autochess_run_state.gd")
const DAILY := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const PLAYER := preload("res://scripts/world_character_controller.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const LUMINE_STRAPON := preload("res://scripts/characters/lumine_crystal_strapon.gd")
const GROUND_CONTACT := preload("res://scripts/autochess/autochess_battle_ground_contact.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const MARKER := preload("res://shaders/vfx/vfx_h_anchor_marker.gdshader")
const REVIEW_PATH := "res://assets/animations/paired_motion_review/catalog.json"
const MAX_ACTIVE_GROUPS := 4
const SIGNALS := preload("res://scripts/autochess/autochess_signal_magazine_logic.gd")
const SIGNAL_ANCHOR := "__signal_adhoc__"
const OCCUPIED_SEAT_FIT_ALLOWANCE := 0.025
const SURFACE_CLEARANCE := 0.004
const PLANE_ANCHOR_TYPES := ["floor_open", "bed_surface"]
const SUSPENDED_STANDING_H_IDS := ["mmd_c63e75bc7057_all", "kk_ekiben_all"]
const MASTER_ID := 2147483647
const MASTER_NAME := "Master (主角)"
const PICK_RANGE := 18.0
const HOVER_SETTLE := 0.075

const TAB_LABELS := {
	"all": "全部", "solo": "单人展示", "daily": "前戏 / 日常",
	"oral": "口交 / 乳交", "group": "百合 / 3P", "intercourse": "本番体位",
}
const CATEGORY_TABS := {
	"solo": "solo", "foreplay": "daily", "intimate_daily": "daily",
	"oral": "oral", "yuri": "group", "threesome": "group", "intercourse": "intercourse",
}

@export var logic_only := false

var catalog := ANCHORS.new()
var assignment_active := false
var selected_anchor := ""
var selected_animation := ""

var daily_slots: DAILY
var _state: RUN_STATE
var _residents: RESIDENTS
var _phase: PHASE
var _player: PLAYER
var _terminal: TERMINAL
var _day := 0
var _groups: Dictionary = {}
var _autonomous_reservations: Dictionary[String, Array] = {}
var _pair_profiles: Dictionary[String, Array] = {}
var _busy: Dictionary = {}
var _master_anchor := ""
var _master_notice: Label
var _master_view: MASTER_VIEW
var _packs: Dictionary = {}
var _markers: Dictionary = {}
var _anchor_rows: Dictionary = {}
var _anchor_counts: Dictionary = {}
var _slots: Array[int] = []
var _prior_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _active_tab := "all"
var _hover := ""
var _pending_hover := ""
var _hover_time := 0.0
var _preview_hover := ""
var _rng := RandomNumberGenerator.new()

var _panel: PanelContainer
var _hint: Label
var _bubble: PanelContainer
var _bubble_label: Label
var _title: Label
var _status: Label
var _list: ItemList
var _tab_buttons: Dictionary = {}
var _role_labels: Array[Label] = []
var _role_options: Array[OptionButton] = []
var _start: Button
var _stop: Button
var _random: Button
var _swap: Button


func bind(run_state: RUN_STATE, phase: PHASE, residents: RESIDENTS, player: PLAYER = null, terminal: TERMINAL = null) -> bool:
	if not catalog.load_data():
		push_error(catalog.last_error)
		return false
	var review: Variant = JSON.parse_string(FileAccess.get_file_as_string(REVIEW_PATH))
	if not review is Dictionary or not review.get("packs") is Array:
		push_error("Invalid paired motion catalog")
		return false
	for pack: Dictionary in review.packs:
		_packs[pack.id] = pack
	for anchor: Dictionary in catalog.list_anchors():
		_anchor_rows[anchor.id] = anchor
		var compatible := catalog.list_compatible_animations_for_anchor(anchor.id)
		_anchor_counts[anchor.id] = compatible.size()
		if int(anchor.max_actors) >= 2:
			var pairs := compatible.filter(func(row): return int(row.actor_count) == 2 and row.roles.size() == 2)
			if not pairs.is_empty():
				_pair_profiles[anchor.id] = pairs
	_state = run_state
	_phase = phase
	_residents = residents
	_residents.enemy_guest_entered.connect(_refresh_selection)
	_player = player
	_terminal = terminal
	_day = _state.shop.day
	_rng.randomize()
	if not logic_only:
		_build_ui()
		_build_markers()
	_phase.phase_changed.connect(_on_phase_changed)
	_state.shop.state_changed.connect(_on_roster_changed)
	_state.shop.transaction_finished.connect(_on_transaction)
	if _terminal != null:
		_terminal.open_changed.connect(_on_terminal_changed)
	return true


static func clean_action_name(profile: Dictionary) -> String:
	if String(profile.get("id", "")) == "kk_ekiben_all":
		return "火车便当"
	var text := String(profile.get("display_name", "")).strip_edges()
	if text.begins_with("【"):
		var close_bracket := text.find("】")
		if close_bracket >= 0:
			text = text.substr(close_bracket + 1).strip_edges()
	var open_paren := text.find("(")
	if open_paren >= 0:
		text = text.substr(0, open_paren).strip_edges()
	var open_full_paren := text.find("（")
	if open_full_paren >= 0:
		text = text.substr(0, open_full_paren).strip_edges()
	text = text.replace(" · Koikatsu", "").replace(" · KK", "").strip_edges()
	return text if not text.is_empty() else String(profile.get("display_name", ""))


static func group_actions(actions: Array) -> Dictionary:
	var result := {}
	for key: String in TAB_LABELS:
		result[key] = []
	for row: Dictionary in actions:
		result.all.append(row)
		var key: String = CATEGORY_TABS.get(row.category, "")
		if not key.is_empty():
			result[key].append(row)
	return result


func can_assign() -> bool:
	return _phase != null and _phase.get_clock_text() in ANCHORS.PHASES


func set_assignment_mode(active: bool) -> bool:
	if active and is_instance_valid(_player) and _player.is_riding_amber:
		return false
	if active and (not can_assign() or (_terminal != null and _terminal.is_open())):
		return false
	if assignment_active == active:
		return true
	assignment_active = active
	if active and _master_view != null:
		_master_view.enter_assignment()
	if active:
		for id: String in _f_walks.keys():
			_cancel_f_stage_walk(id)
	if not logic_only:
		if active:
			_prior_mouse_mode = Input.mouse_mode
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = _prior_mouse_mode
			if is_instance_valid(_player):
				_player.dragging_camera = false
	if not active:
		close_selector()
		_preview_hover = ""
		_set_hover("")
		_pending_hover = ""
		_hover_time = 0.0
	_sync_marker_visibility()
	assignment_changed.emit(active)
	return true


func open_selector(anchor_id: String) -> bool:
	if not assignment_active or not _anchor_available(anchor_id):
		return false
	selected_anchor = anchor_id
	_active_tab = "all"
	var group: Dictionary = _groups.get(anchor_id, {})
	var choices := catalog.list_compatible_animations_for_anchor(anchor_id)
	var default_id := String(group.get("animation", choices[0].id if not choices.is_empty() else ""))
	select_animation(default_id)
	if not group.is_empty():
		_slots.assign(group.slots)
	if _panel != null:
		_panel.show()
		_bubble.hide()
	_refresh_selector()
	return true


func close_selector() -> void:
	selected_anchor = ""
	selected_animation = ""
	_slots.clear()
	for option in _role_options:
		option.get_popup().hide()
	if _panel != null:
		_panel.hide()


func get_selector_popups() -> Array[PopupMenu]:
	var popups: Array[PopupMenu] = []
	for option in _role_options:
		popups.append(option.get_popup())
	return popups


func select_animation(anim_id: String) -> bool:
	if selected_anchor.is_empty() or catalog.compute_group_transform(selected_anchor, anim_id).is_empty():
		return false
	var count := int(catalog.get_animation_profile(anim_id).actor_count)
	var changed := selected_animation != anim_id
	var previous := _slots.duplicate()
	selected_animation = anim_id
	_slots.clear()
	_slots.resize(count)
	_slots.fill(0)
	if changed:
		_fill_default_cast()
	else:
		for i in mini(count, previous.size()):
			_slots[i] = int(previous[i])
	if _list != null:
		for i in _list.item_count:
			if _list.get_item_metadata(i) == anim_id:
				_list.select(i)
				break
	_refresh_selection()
	return true


func _fill_default_cast() -> void:
	var profile := catalog.get_animation_profile(selected_animation)
	var master_slot := int(profile.get("default_master_slot", -1))
	if master_slot >= 0 and _can_use_master(profile):
		_slots[master_slot] = MASTER_ID
	_slots = _choose_cast(profile, false)


func _choose_cast(profile: Dictionary, randomize: bool) -> Array[int]:
	var cast := _slots.duplicate()
	var candidates := get_cast_options(selected_anchor).filter(func(row): return row.available)
	var open_slots: Array[int] = []
	for index in cast.size():
		if cast[index] != MASTER_ID:
			open_slots.append(index)
	open_slots.sort_custom(func(a: int, b: int) -> bool:
		return int(_guest_role(profile, a)) < int(_guest_role(profile, b)))
	for index in open_slots:
		var available := candidates.filter(func(row): return _fits_cast_role(row, profile, index))
		if available.is_empty():
			cast[index] = 0
			continue
		var candidate: Dictionary = available[_rng.randi_range(0, available.size() - 1)] if randomize else available[0]
		cast[index] = candidate.instance_id
		candidates.erase(candidate)
	return cast


func _guest_role(profile: Dictionary, index: int) -> bool:
	var labels: Array = profile.get("slot_role_label", [])
	return index >= 0 and index < labels.size() and String(labels[index]).begins_with("受方")


func _fits_cast_role(row: Dictionary, profile: Dictionary, index: int) -> bool:
	return not row.get("enemy_guest", false) or profile.get("category", "") == "yuri" or _guest_role(profile, index)


func _can_use_master(profile: Dictionary) -> bool:
	return is_instance_valid(_player) and int(profile.get("actor_count", 0)) > 1


func get_master_anchor() -> String:
	return _master_anchor


func get_selected_slots() -> Array[int]:
	return _slots.duplicate()


func get_cast_options(anchor_id: String) -> Array[Dictionary]:
	if _state == null:
		return []
	var result := _state.get_purchased_operators()
	if _phase.get_phase() in [PHASE.Phase.ENEMY_ARRIVAL, PHASE.Phase.NOON_ACTIVITY, PHASE.Phase.POST_BATTLE_REST]:
		result.append_array(_residents.get_enemy_visitors(true))
	for row in result:
		row.busy_at = String(_busy.get(row.instance_id, ""))
		row.available = _can_cast(row, anchor_id)
	return result


func set_slot_operator(slot_index: int, instance_id: int) -> bool:
	if slot_index < 0 or slot_index >= _slots.size():
		return false
	if instance_id != 0:
		var eligible := _can_use_master(catalog.get_animation_profile(selected_animation)) if instance_id == MASTER_ID \
			else get_cast_options(selected_anchor).any(func(row):
				return row.instance_id == instance_id and row.available and _fits_cast_role(row, catalog.get_animation_profile(selected_animation), slot_index))
		if not eligible:
			return false
		var old_index := _slots.find(instance_id)
		if old_index >= 0 and old_index != slot_index:
			_slots[old_index] = _slots[slot_index]
	_slots[slot_index] = instance_id
	_refresh_selection()
	return true


func randomize_cast() -> bool:
	var cast := _choose_cast(catalog.get_animation_profile(selected_animation), true)
	if cast.is_empty() or 0 in cast:
		return false
	_slots = cast
	_refresh_selection()
	return true


func swap_slots(first := 0, second := 1) -> bool:
	if first < 0 or second < 0 or first == second or maxi(first, second) >= _slots.size():
		return false
	var current := _slots[first]
	_slots[first] = _slots[second]
	_slots[second] = current
	_refresh_selection()
	return true


var _f_walks: Dictionary = {}


func start_performance(anchor_id: String, anim_id: String, operator_ids: Array) -> Dictionary:
	var prepared := _prepare_performance(anchor_id, anim_id, operator_ids)
	if not prepared.ok:
		return prepared
	_commit_performance(anchor_id, anim_id, operator_ids, prepared)
	return {"ok": true, "origin": prepared.fit.origin}


func _has_manual_capacity(anchor_id: String, replacing_master: bool) -> bool:
	var manual_count := get_manual_group_count() + _f_walks.size() - int(_f_walks.has(anchor_id))
	return (_groups.has(anchor_id) and not is_autonomous_group(anchor_id)) or replacing_master or manual_count < MAX_ACTIVE_GROUPS


func _prepare_performance(anchor_id: String, anim_id: String, operator_ids: Array, synthetic_fit: Dictionary = {}) -> Dictionary:
	if not can_assign() or (synthetic_fit.is_empty() and not _anchor_available(anchor_id)):
		return {"ok": false, "reason": "phase_or_anchor"}
	var fit := catalog.compute_group_transform(anchor_id, anim_id) if synthetic_fit.is_empty() else synthetic_fit
	if fit.is_empty():
		return {"ok": false, "reason": "incompatible"}
	var wants_master := MASTER_ID in operator_ids
	if wants_master and is_instance_valid(_player) and _player.is_riding_amber:
		return {"ok":false,"reason":"master_busy"}
	var replacing_master := wants_master and not _master_anchor.is_empty() and _master_anchor != anchor_id
	if not _has_manual_capacity(anchor_id, replacing_master):
		return {"ok": false, "reason": "capacity"}
	var profile := catalog.get_animation_profile(anim_id)
	if operator_ids.size() != int(profile.actor_count):
		return {"ok": false, "reason": "cast_size"}
	var options := {}
	for row in get_cast_options(anchor_id):
		options[row.instance_id] = row
	var members := {}
	var includes_master := false
	var cast: Array[Dictionary] = []
	for value: Variant in operator_ids:
		if not value is int:
			return {"ok": false, "reason": "invalid_cast"}
		var id := int(value)
		if id == MASTER_ID:
			if includes_master or not _can_use_master(profile):
				return {"ok": false, "reason": "invalid_master"}
			includes_master = true
			var model_path := _player.get_h_performance_model_path()
			cast.append({"char_id": model_path.get_file().get_basename(), "vrm_path": model_path})
			continue
		if members.has(id) or not options.has(id):
			return {"ok": false, "reason": "invalid_cast"}
		if not options[id].available and not (replacing_master and options[id].busy_at == _master_anchor):
			return {"ok": false, "reason": "invalid_cast"}
		var row: Dictionary = options[id]
		if not _fits_cast_role(row, profile, cast.size()):
			return {"ok": false, "reason": "guest_role"}
		members[id] = row.char_id
		cast.append(row)
	var pack: Dictionary = _packs.get(profile.pack_id, {})
	var staged := _stage_group(pack, profile, cast, fit)
	if staged.is_empty():
		return {"ok": false, "reason": "asset"}
	return {"ok": true, "staged": staged, "profile": profile, "fit": fit, "members": members,
		"includes_master": includes_master, "replacing_master": replacing_master}


func _commit_performance(anchor_id: String, anim_id: String, operator_ids: Array, prepared: Dictionary) -> void:
	_cancel_f_stage_walk(anchor_id)
	manual_performance_starting.emit(anchor_id, operator_ids)
	stop_performance(anchor_id)
	if prepared.replacing_master and not _master_anchor.is_empty():
		stop_performance(_master_anchor)
	if _groups.size() >= MAX_ACTIVE_GROUPS:
		for active: String in _groups.keys():
			if is_autonomous_group(active):
				stop_performance(active)
				break
	if prepared.has("signal_surface"):
		_anchor_rows[anchor_id] = prepared.signal_surface
	_install_performance(anchor_id, anim_id, operator_ids, prepared.members, prepared.includes_master,
		prepared.staged, prepared.fit, prepared.profile)
	set_assignment_mode(false)


func _install_performance(anchor_id: String, anim_id: String, operator_ids: Array, members: Dictionary,
		includes_master: bool, staged: Dictionary, fit: Dictionary, profile: Dictionary, autonomous := false) -> void:
	if daily_slots != null:
		daily_slots.begin_h(anchor_id, not staged.get("signal_service", false))
		for mutex: String in staged.get("signal_mutexes", []):
			daily_slots.begin_h(mutex, false)
		if includes_master and not staged.get("preserve_seat", false):
			daily_slots.vacate_owner(DAILY.PLAYER_ID)
	for id in members:
		_busy[id] = anchor_id
		_residents.set_h_performance_borrowed(id, true, autonomous)
	staged.autonomous = autonomous
	staged.members = members
	staged.slots = operator_ids.duplicate()
	staged.animation = anim_id
	var surface: Dictionary = _anchor_rows[anchor_id]
	staged.anchor_type = str(surface.anchor_type)
	staged.zone_id = str(surface.zone_id)
	staged.support_mode = str(profile.get("support_mode", ""))
	staged.surface_y = float(surface.floor_world_y) + float(surface.surface_rel_y)
	staged.hand_slot = int(profile.get("hand_contact_slot", -1))
	staged.hand_depth = float(profile.get("hand_contact_depth_m", 0.0))
	staged.hand_point = Vector3(surface.world_origin[0], surface.floor_world_y + surface.surface_rel_y + 0.024, surface.world_origin[2])
	staged.hand_normal = fit.standing_normal
	_groups[anchor_id] = staged
	if includes_master:
		_master_anchor = anchor_id
		var contact: Array = _anchor_rows[anchor_id].world_origin
		var target := Vector3(contact[0], contact[1] + 0.95, contact[2])
		_player.begin_h_performance_view(target)
		if _master_view != null:
			_master_view.begin(_player)


func get_autonomous_pair_anchors() -> Dictionary:
	var available := {}
	for id: String in _pair_profiles:
		if not _anchor_available(id) or _groups.has(id) or _autonomous_reservations.has(id) or _f_walks.has(id):
			continue
		if daily_slots != null and daily_slots.h_furniture_occupied(id):
			continue
		available[id] = autonomous_anchor_point(id)
	return available


func autonomous_anchor_point(id: String) -> Vector3:
	var anchor: Dictionary = _anchor_rows.get(id, {})
	if anchor.is_empty():
		return Vector3.INF
	var point: Array = anchor.interact_pos
	return Vector3(float(point[0]), float(point[1]), float(point[2]))


func reserve_autonomous_anchor(id: String, members: Array) -> bool:
	if members.size() != 2 or members[0] == members[1] or not get_autonomous_pair_anchors().has(id):
		return false
	_autonomous_reservations[id] = members.duplicate()
	if daily_slots != null:
		daily_slots.begin_h(id, false)
	return true


func release_autonomous_anchor(id: String) -> void:
	if not _autonomous_reservations.erase(id):
		return
	if daily_slots != null and not _groups.has(id):
		daily_slots.end_h(id)


func start_autonomous_paired_h(anchor_id: String, first: Dictionary, second: Dictionary) -> bool:
	var ids := [int(first.instance_id), int(second.instance_id)]
	if not _anchor_available(anchor_id) or _groups.has(anchor_id) or _groups.size() >= MAX_ACTIVE_GROUPS \
			or _autonomous_reservations.get(anchor_id, []) != ids:
		return false
	for id: int in ids:
		if _busy.has(id) or _residents.is_spa_recovery_borrowed(id):
			return false
	var profiles: Array = _pair_profiles[anchor_id].duplicate()
	var cast: Array[Dictionary] = [first, second]
	var members := {ids[0]: first.char_id, ids[1]: second.char_id}
	while not profiles.is_empty():
		var profile: Dictionary = profiles.pop_at(_rng.randi_range(0, profiles.size() - 1))
		var fit := catalog.compute_group_transform(anchor_id, profile.id)
		var stage := _stage_group(_packs.get(profile.pack_id, {}), profile, cast, fit)
		if stage.is_empty():
			continue
		_install_performance(anchor_id, profile.id, ids, members, false, stage, fit, profile, true)
		return true
	return false


func is_autonomous_group(anchor_id: String) -> bool:
	return _groups.get(anchor_id, {}).get("autonomous", false)


func is_autonomous_group_ready(anchor_id: String) -> bool:
	return is_autonomous_group(anchor_id) and bool(_groups[anchor_id].ready)


func stop_autonomous_group(anchor_id: String) -> void:
	if is_autonomous_group(anchor_id):
		stop_performance(anchor_id)
	release_autonomous_anchor(anchor_id)


func is_autonomous_performer(avatar: MOTION, owner: int) -> bool:
	var anchor: String = _busy.get(owner, "")
	return is_autonomous_group(anchor) and avatar in _groups[anchor].actors


func get_manual_group_count() -> int:
	var count := 0
	for row: Dictionary in _groups.values():
		if not row.get("autonomous", false):
			count += 1
	return count


func stop_performance(anchor_id: String) -> bool:
	if not _groups.has(anchor_id):
		return false
	var row: Dictionary = _groups[anchor_id]
	_groups.erase(anchor_id)
	speech_performance_ended.emit(_speech_uid(row.group))
	if daily_slots != null:
		daily_slots.end_h(anchor_id)
		for mutex: String in row.get("signal_mutexes", []):
			daily_slots.end_h(mutex)
	if anchor_id == SIGNAL_ANCHOR:
		_anchor_rows.erase(anchor_id)
	if _master_anchor == anchor_id:
		_master_anchor = ""
		if _master_view != null:
			_master_view.finish()
		if is_instance_valid(_player):
			_player.end_h_performance_view()
	var group: Node3D = row.group
	group.hide()
	group.process_mode = Node.PROCESS_MODE_DISABLED
	group.queue_free()
	for id in row.members:
		_busy.erase(id)
		if is_instance_valid(_residents):
			_residents.set_h_performance_borrowed(id, false)
	if row.get("autonomous", false):
		release_autonomous_anchor(anchor_id)
		autonomous_group_stopped.emit(anchor_id)
	return true


func stop_all_performances() -> void:
	for anchor_id: String in _f_walks.keys():
		_cancel_f_stage_walk(anchor_id)
	for anchor_id: String in _groups.keys():
		stop_performance(anchor_id)


func stop_priority_performance() -> bool:
	for anchor_id: String in _f_walks.keys():
		if _f_walks[anchor_id].prepared.includes_master:
			_cancel_f_stage_walk(anchor_id)
			return true
	if not _master_anchor.is_empty():
		return stop_performance(_master_anchor)
	if _groups.is_empty():
		if _f_walks.is_empty():
			return false
		_cancel_f_stage_walk(_f_walks.keys()[0])
		return true
	var player_position := _player.global_position if is_instance_valid(_player) else global_position
	var nearest := ""
	var nearest_distance := INF
	for anchor_id: String in _groups:
		var stage: Node3D = _groups[anchor_id].group
		var distance := player_position.distance_squared_to(stage.global_position)
		if distance < nearest_distance:
			nearest = anchor_id
			nearest_distance = distance
	return stop_performance(nearest)


func get_performance_root(anchor_id: String) -> Node3D:
	return _groups.get(anchor_id, {}).get("group") as Node3D


func get_active_group_count() -> int:
	return _groups.size()


func signal_cast_available(anim_id: String, id: int, anchor_id := SIGNAL_ANCHOR) -> bool:
	var profile := catalog.get_animation_profile(anim_id)
	if not _valid_signal_profile(anim_id, profile):
		return false
	var master_slot := int(profile.default_master_slot)
	for row: Dictionary in get_cast_options(anchor_id):
		if int(row.instance_id) != id or not row.available:
			continue
		for index in int(profile.actor_count):
			if index != master_slot and _fits_cast_role(row, profile, index):
				return true
	return false


func master_service_committed() -> bool:
	return not _master_anchor.is_empty() or _f_walks.values().any(func(walk: Dictionary) -> bool:
		return bool(walk.prepared.includes_master))


func can_reserve_signal_stage(anchor_id := SIGNAL_ANCHOR) -> bool:
	return (can_assign() and not master_service_committed() and _has_manual_capacity(anchor_id, false)
		and not _groups.has(anchor_id) and not _autonomous_reservations.has(anchor_id) and not _f_walks.has(anchor_id))


func _signal_stage_space_free(center: Vector3) -> bool:
	for group: Dictionary in _groups.values():
		if is_instance_valid(group.group):
			var offset: Vector3 = group.group.global_position - center
			if absf(offset.y) < 0.75 and offset.slide(Vector3.UP).length() < 1.55:
				return false
	return true


func signal_seat_fits(anim_id: String, seat: Dictionary) -> bool:
	var profile := catalog.get_animation_profile(anim_id)
	return (_valid_signal_profile(anim_id, profile) and not seat.is_empty() and profile.support_mode == "fixed_height"
		and ("chair_seat" in profile.allowed_anchor_types or "sofa_seat" in profile.allowed_anchor_types)
		and absf(float(seat.height) - float(profile.reference_surface_y)) <= float(profile.height_tolerance_m) + OCCUPIED_SEAT_FIT_ALLOWANCE)


func nearest_signal_floor(anim_id: String, from: Vector3, validate := Callable()) -> Dictionary:
	var best := {}
	var distance := INF
	for id: String in _anchor_rows:
		var anchor: Dictionary = _anchor_rows[id]
		if anchor.anchor_type != "floor_open" or not _anchor_available(id) or not can_reserve_signal_stage(id):
			continue
		if daily_slots != null and daily_slots.h_furniture_occupied(id):
			continue
		var fit := catalog.compute_group_transform(id, anim_id)
		if fit.is_empty():
			continue
		var point := autonomous_anchor_point(id)
		if absf(point.y - from.y) > 0.72:
			continue
		var score := from.distance_to(point)
		if score < distance and score <= SIGNALS.NEAR_RADIUS and _signal_stage_space_free(fit.origin):
			if validate.is_valid() and not bool(validate.call(fit.origin, fit.standing_normal)):
				continue
			distance = score
			best = {"id": id, "point": point, "origin": fit.origin, "forward": fit.standing_normal}
	return best


func _valid_signal_profile(anim_id: String, profile: Dictionary) -> bool:
	return (anim_id in SIGNALS.all_signal_animation_ids() and not profile.is_empty()
		and profile.category in ["oral", "intimate_daily", "threesome"] and int(profile.actor_count) in [2, 3]
		and int(profile.default_master_slot) >= 0 and int(profile.default_master_slot) < int(profile.actor_count))


func start_adhoc_master_service(anim_id: String, partner_ids: Array, origin: Vector3, yaw: float,
		seat: Dictionary = {}, authored_anchor := "") -> Dictionary:
	var profile := catalog.get_animation_profile(anim_id)
	if not _valid_signal_profile(anim_id, profile) or partner_ids.size() != int(profile.actor_count) - 1:
		return {"ok": false, "reason": "invalid_signal_cast"}
	var anchor_id := SIGNAL_ANCHOR if authored_anchor.is_empty() else authored_anchor
	if not is_instance_valid(_player) or not can_reserve_signal_stage(anchor_id):
		return {"ok": false, "reason": "stage_busy"}
	if not seat.is_empty() and (not signal_seat_fits(anim_id, seat) or daily_slots == null
			or not daily_slots.has_claim(DAILY.PLAYER_ID, int(seat.token))
			or daily_slots.claim_slot(DAILY.PLAYER_ID) != seat.slot_id
			or daily_slots.get_status(seat.slot_id) != DAILY.Status.OCCUPIED):
		return {"ok": false, "reason": "seat_changed"}
	if seat.is_empty() and profile.support_mode == "fixed_height":
		return {"ok": false, "reason": "seat_required"}

	var slots := partner_ids.duplicate()
	slots.insert(int(profile.default_master_slot), MASTER_ID)
	var surface := {}
	var fit := {}
	var mutexes: Array = seat.get("mutex", [])
	if authored_anchor.is_empty():
		if not _signal_stage_space_free(origin):
			return {"ok": false, "reason": "occupied_space"}
		var forward := Vector3(sin(yaw), 0.0, cos(yaw))
		var floor_id := "B1" if origin.y < 2.2 else ("L2" if origin.y >= 6.5 else "L1")
		var zone := str(seat.get("zone_id", _residents.follower_location_zone_at(origin)))
		var height := float(seat.get("height", 0.0))
		if daily_slots != null and not daily_slots.signal_furniture_available(origin, mutexes, str(seat.get("slot_id", ""))):
			return {"ok": false, "reason": "occupied_space"}
		var reference: Array = profile.reference_facing_xz
		var turn := yaw - atan2(float(reference[0]), float(reference[1])) + deg_to_rad(float(profile.get("yaw_offset_deg", 0.0)))
		var basis := Basis(Vector3.UP, turn)
		var contact: Array = profile.reference_contact_xz
		var delta_y := height - float(profile.reference_surface_y) if not seat.is_empty() and not profile.get("keep_ground_height", false) else 0.0
		var root := origin + Vector3.UP * (float(profile.root_y_offset) + delta_y)
		root += forward * float(profile.get("anchor_inset_m", 0.0)) - basis * Vector3(float(contact[0]), 0.0, float(contact[1]))
		fit = {"transform": Transform3D(basis, root), "origin": root, "standing_normal": forward,
			"disable_furniture_collision": not seat.is_empty()}
		surface = {"id": anchor_id, "name": "即时信号", "zone_id": zone if not zone.is_empty() else "l1_lounge",
			"floor_id": floor_id, "anchor_type": "floor_open" if seat.is_empty() else "chair_seat",
			"world_origin": [origin.x, origin.y, origin.z], "interact_pos": [origin.x, origin.y, origin.z],
			"floor_world_y": origin.y, "surface_rel_y": height, "collision_rel_y": height,
			"facing_normal": [forward.x, forward.z], "max_actors": int(profile.actor_count),
			"allowed_phases": [_phase.get_clock_text()]}
	elif (not seat.is_empty() or _anchor_rows.get(anchor_id, {}).get("anchor_type") != "floor_open"
			or (daily_slots != null and daily_slots.h_furniture_occupied(anchor_id))):
		return {"ok": false, "reason": "incompatible"}

	var prepared := _prepare_performance(anchor_id, anim_id, slots, fit)
	if not prepared.ok:
		return prepared
	prepared.staged.signal_service = true
	prepared.staged.preserve_seat = not seat.is_empty()
	prepared.staged.signal_mutexes = mutexes
	if not surface.is_empty():
		prepared.signal_surface = surface
	_commit_performance(anchor_id, anim_id, slots, prepared)
	return {"ok": true, "anchor_id": anchor_id, "anim_id": anim_id, "origin": prepared.fit.origin}


func is_signal_performance(anchor_id: String) -> bool:
	return bool(_groups.get(anchor_id, {}).get("signal_service", false))


func find_actor_group(instance_id: int) -> Dictionary:
	for anchor_id: String in _groups:
		var group: Dictionary = _groups[anchor_id]
		var slots: Array = group.get("slots", [])
		if instance_id in slots:
			var actor_index := slots.find(instance_id)
			var root: Node3D = group.group
			var position := root.global_position
			if actor_index < group.actors.size():
				var avatar: MOTION = group.actors[actor_index]
				if is_instance_valid(avatar):
					position = avatar.global_position
			var profile := catalog.get_animation_profile(str(group.get("animation", "")))
			var top := int(profile.get("default_master_slot", -1))
			return {
				"anchor_id": anchor_id, "stage_id": root.get_instance_id(), "position": position,
				"ready": bool(group.ready), "can_replace_top": slots.size() == 2 and top >= 0 and top < 2,
				"animation": str(group.get("animation", "")),
				"slots": slots.duplicate(),
				"autonomous": bool(group.get("autonomous", false)),
				"includes_master": MASTER_ID in slots,
			}
	return {}


func replace_top_with_master(anchor_id: String, expected_stage := 0) -> Dictionary:
	if not _groups.has(anchor_id):
		return {"ok": false, "reason": "no_active_group"}
	var group: Dictionary = _groups[anchor_id]
	if (expected_stage != 0 and group.group.get_instance_id() != expected_stage) or not group.ready:
		return {"ok": false, "reason": "stage_changed"}
	var anim_id := str(group.get("animation", ""))
	var slots: Array = group.get("slots", []).duplicate()
	var profile := catalog.get_animation_profile(anim_id)
	var top_slot := int(profile.get("default_master_slot", -1))
	if slots.size() != 2 or MASTER_ID in slots or top_slot < 0 or top_slot >= slots.size():
		return {"ok": false, "reason": "invalid_slots"}
	var replaced_id := int(slots[top_slot])
	slots[top_slot] = MASTER_ID
	var prepared := _prepare_performance(anchor_id, anim_id, slots)
	if not prepared.ok:
		return prepared
	prepared.staged.elapsed = group.elapsed
	for actor: MOTION in prepared.staged.actors:
		actor.sample_time(float(group.elapsed))
	_commit_performance(anchor_id, anim_id, slots, prepared)
	return {"ok": true, "replaced_id": replaced_id, "anchor_id": anchor_id, "anim_id": anim_id}


func find_nearest_anchor_for_categories(from_pos: Vector3, categories: Array, actor_count := 2,
		require_master_support := true, participants: Array[int] = []) -> Dictionary:
	var best_anchor := ""
	var best_animations: Array[Dictionary] = []
	var best_score := INF
	for anchor_id: String in _anchor_rows:
		if not _anchor_available(anchor_id) or _groups.has(anchor_id) or _autonomous_reservations.has(anchor_id) or _f_walks.has(anchor_id):
			continue
		if daily_slots != null and daily_slots.h_furniture_occupied(anchor_id):
			continue
		var actions := catalog.list_compatible_animations_for_anchor(anchor_id)
		var matched: Array[Dictionary] = []
		var options := {}
		for row: Dictionary in get_cast_options(anchor_id):
			if row.available:
				options[int(row.instance_id)] = row
		if not participants.all(func(id: int) -> bool: return options.has(id)):
			continue
		for act: Dictionary in actions:
			if int(act.get("actor_count", 0)) != actor_count:
				continue
			if str(act.get("category", "")) not in categories:
				continue
			var profile := catalog.get_animation_profile(str(act.id))
			var top := int(profile.get("default_master_slot", -1))
			if top < 0 and str(profile.category) == "yuri":
				top = 1
			if require_master_support and (not _can_use_master(profile) or top < 0 or top >= actor_count):
				continue
			var slots: Array = participants.duplicate()
			if require_master_support and participants.size() == actor_count - 1:
				slots.insert(top, MASTER_ID)
			if slots.size() == 2 and not require_master_support and not _cast_roles_match(slots, options, profile):
				slots.reverse()
			if slots.size() == actor_count and not _cast_roles_match(slots, options, profile):
				continue
			matched.append({"anim_id": str(act.id), "slots": slots})
		if matched.is_empty():
			continue
		var pt := autonomous_anchor_point(anchor_id)
		var floor_penalty := 0.0 if absf(pt.y - from_pos.y) < 1.8 else 18.0
		var score := Vector2(pt.x - from_pos.x, pt.z - from_pos.z).length() + floor_penalty
		if not participants.is_empty() and absf(pt.y - from_pos.y) >= 1.8:
			for id: int in participants:
				score += _residents.spa_route(_residents.get_resident_position(id), pt).size() * 0.15
		if score < best_score:
			best_score = score
			best_anchor = anchor_id
			best_animations = matched
	if best_anchor.is_empty():
		return {}
	best_animations.shuffle()
	if not require_master_support:
		best_animations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return catalog.get_animation_profile(a.anim_id).category == "yuri" 				and catalog.get_animation_profile(b.anim_id).category != "yuri")
	return {
		"anchor_id": best_anchor, "anim_id": best_animations[0].anim_id,
		"point": autonomous_anchor_point(best_anchor), "choices": best_animations,
	}


func _cast_roles_match(slots: Array, options: Dictionary, profile: Dictionary) -> bool:
	for index in slots.size():
		var id: int = slots[index]
		if id != MASTER_ID and (not options.has(id) or not _fits_cast_role(options[id], profile, index)):
			return false
	return true


func start_master_f_h(resident_id: int, categories: Array, from_pos: Vector3) -> Dictionary:
	return _start_f_performance(find_nearest_anchor_for_categories(from_pos, categories, 2, true, [resident_id]))


func start_yuri_pair_h(first_id: int, second_id: int, from_pos: Vector3) -> Dictionary:
	if first_id == second_id:
		return {"ok": false, "reason": "invalid_cast"}
	var pick := find_nearest_anchor_for_categories(from_pos, ["yuri", "oral", "foreplay", "intimate_daily"], 2, false, [first_id, second_id])
	return _start_f_performance(pick)


func _start_f_performance(pick: Dictionary) -> Dictionary:
	if pick.is_empty():
		return {"ok": false, "reason": "no_compatible_anchor"}
	var result := {"ok": false, "reason": "no_compatible_animation"}
	var anchor_id: String = pick.anchor_id
	for choice: Dictionary in pick.choices:
		var anim_id: String = choice.anim_id
		var slots: Array = choice.slots
		var ids := slots.filter(func(id: int) -> bool: return id != MASTER_ID)
		if not ids.all(_residents.can_walk_to_f_stage):
			return {"ok": false, "reason": "cast_unavailable"}
		result = _prepare_performance(anchor_id, anim_id, slots)
		if not result.ok:
			continue
		if _queue_f_stage_walk(anchor_id, anim_id, slots, result):
			return {"ok": true, "anchor_id": anchor_id, "anim_id": anim_id}
		return {"ok": false, "reason": "cast_unavailable"}
	return result


func _queue_f_stage_walk(id: String, anim: String, slots: Array, prepared: Dictionary) -> bool:
	var master_busy := _f_walks.values().any(func(walk: Dictionary) -> bool: return walk.prepared.includes_master)
	if prepared.includes_master and (master_busy or _player.daily_walk_target.is_finite() or _player.corpse_dragging):
		prepared.staged.group.queue_free()
		return false
	manual_performance_starting.emit(id, slots)
	var acquired: Array[int] = []
	for member: int in prepared.members:
		if not _residents.begin_f_stage_walk(member):
			for owner: int in acquired:
				_residents.end_autonomous_control(owner, RESIDENTS.CONTROL_F_STAGE)
			prepared.staged.group.queue_free()
			return false
		acquired.append(member)

	var point := autonomous_anchor_point(id)
	var water := _residents.autonomous_water_access(_anchor_rows[id])
	var side := Vector3.RIGHT
	var slot_index := 0
	for member: int in acquired:
		var goal := point + side * (-0.34 if slot_index == 0 else 0.34)
		_residents.set_autonomous_destination(member, goal, water, RESIDENTS.CONTROL_F_STAGE)
		slot_index += 1
	var master_route := PackedVector3Array()
	if prepared.includes_master:
		if daily_slots != null:
			daily_slots.vacate_owner(DAILY.PLAYER_ID)
		var dry_point := water[0] if not water.is_empty() else point + side * 0.42
		master_route = _residents.spa_route(_player.global_position, dry_point)
		_player.daily_walk_target = master_route[0]

	if daily_slots != null:
		daily_slots.begin_h(id, false)
	_f_walks[id] = {"anim": anim, "slots": slots, "prepared": prepared, "members": acquired,
		"master_route": master_route, "master_goal": master_route[-1] if not master_route.is_empty() else Vector3.INF,
		"remaining": 25.0}
	return true


func _step_f_stage_walks(delta: float) -> void:
	for id: String in _f_walks.keys():
		var walk: Dictionary = _f_walks[id]
		walk.remaining -= delta
		if walk.remaining <= 0.0 or not _anchor_available(id) or not walk.members.all(func(actor: int) -> bool:
			return _residents.owns_resident_control(actor, RESIDENTS.CONTROL_F_STAGE) and _residents.tactile_resident_id != actor):
			_cancel_f_stage_walk(id)
			continue
		var arrived := true
		for member: int in walk.members:
			arrived = _residents.step_autonomous_walk(member, delta, RESIDENTS.CONTROL_F_STAGE) and arrived
		var route: PackedVector3Array = walk.master_route
		if walk.prepared.includes_master:
			while not route.is_empty() and _player.global_position.distance_to(route[0]) < 0.30:
				route.remove_at(0)
			walk.master_route = route
			_player.daily_walk_target = route[0] if not route.is_empty() else Vector3.INF
			if route.is_empty() and _player.global_position.distance_to(walk.master_goal) > 1.3:
				_cancel_f_stage_walk(id)
				continue
		if not arrived or not route.is_empty():
			continue
		_f_walks.erase(id)
		_commit_performance(id, str(walk.anim), walk.slots, walk.prepared)


func _cancel_f_stage_walk(id: String) -> void:
	if not _f_walks.has(id):
		return
	var walk: Dictionary = _f_walks[id]
	_f_walks.erase(id)
	if walk.prepared.includes_master and is_instance_valid(_player):
		_player.daily_walk_target = Vector3.INF
	if is_instance_valid(_residents):
		for actor: int in walk.members:
			_residents.end_autonomous_control(actor, RESIDENTS.CONTROL_F_STAGE)
	if is_instance_valid(walk.prepared.staged.group):
		walk.prepared.staged.group.queue_free()
	if daily_slots != null:
		daily_slots.end_h(id)


func get_marker_position(anchor_id: String) -> Vector3:
	return _markers[anchor_id].crystal.global_position if _markers.has(anchor_id) else Vector3.INF


func preview_highlight(anchor_id: String) -> void:
	_preview_hover = anchor_id if _anchor_available(anchor_id) else ""
	_set_hover(_preview_hover)


func _anchor_available(anchor_id: String) -> bool:
	return can_assign() and _anchor_rows.has(anchor_id) and _phase.get_clock_text() in _anchor_rows[anchor_id].allowed_phases


func _can_cast(row: Dictionary, anchor_id: String) -> bool:
	if _residents.is_spa_recovery_borrowed(int(row.instance_id)):
		return false
	if not row.busy_at.is_empty() and row.busy_at != anchor_id and not is_autonomous_group(row.busy_at):
		return false
	return not (_phase.get_phase() in [PHASE.Phase.BATTLE_PREP, PHASE.Phase.BATTLE] and row.deployed)


func _stage_group(pack: Dictionary, profile: Dictionary, cast: Array[Dictionary], fit: Dictionary) -> Dictionary:
	if pack.is_empty():
		return {}
	var roles := {}
	for role: Dictionary in pack.roles:
		roles[role.id] = role
	var sources: Array[Dictionary] = []
	for i in cast.size():
		var role: Dictionary = roles.get(profile.roles[i], {})
		if role.is_empty() or not role.get("shared", false) or not ResourceLoader.exists(role.motion, "Animation") \
			or not ResourceLoader.exists(cast[i].vrm_path, "PackedScene"):
			return {}
		sources.append(role)
	var group := Node3D.new()
	group.name = "HPerformance"
	group.hide()
	add_child(group, true)
	group.global_transform = fit.transform
	var lock_pelvis_ref: bool = cast.size() >= 2 and (str(profile.get("contact_type", "")) != "floor_standing" or str(profile.get("id", "")) in SUSPENDED_STANDING_H_IDS)
	var actors: Array[MOTION] = []
	if not logic_only:
		for i in cast.size():
			var role: Dictionary = sources[i]
			var clip := load(role.motion) as Animation
			var model := load(cast[i].vrm_path) as PackedScene
			if model == null or clip == null or clip.get_meta("shared_humanoid_schema", 0) != 1:
				group.queue_free()
				return {}
			var avatar := MOTION.new()
			avatar.name = "Role_" + str(role.id)
			avatar.preview_model = model
			avatar.motion_resource = role.motion
			avatar.translation_policy = "shared_world"
			avatar.align_pelvis_to_reference_height = lock_pelvis_ref
			avatar.environment_collision_enabled = not fit.disable_furniture_collision
			var offset: Array = role.get("presentation_offset", [0, 0, 0])
			avatar.position = Vector3(offset[0], offset[1], offset[2])
			group.add_child(avatar)
			if avatar.character == null or avatar.skeleton == null:
				group.queue_free()
				return {}
			MTOON.apply(avatar.character, cast[i].char_id, true)
			if LUMINE_STRAPON.is_lumine_profile(cast[i].char_id, cast[i].vrm_path):
				LUMINE_STRAPON.attach(avatar, true)
			actors.append(avatar)
	return {"group": group, "actors": actors, "speech_cast": cast, "duration": float(pack.duration),
		"category": str(profile.get("category", "")),
		"elapsed": 0.0, "loading_time": 0.0, "ready": false, "seamless": bool(pack.get("seamless_loop", false))}


func collect_tactile_targets(into: Dictionary) -> void:
	for row: Dictionary in _groups.values():
		if not row.ready:
			continue
		for index in row.actors.size():
			var avatar: MOTION = row.actors[index]
			if row.slots[index] != MASTER_ID and is_tactile_target(avatar, 0):
				into[avatar] = [self, int(row.slots[index])]


func is_tactile_target(avatar: MOTION, _id: int) -> bool:
	return avatar.ready_for_review and avatar.is_visible_in_tree() and not avatar.get_parent().is_queued_for_deletion()


func _fit_plane_surface(row: Dictionary) -> void:
	if row.actors.is_empty() or not (str(row.get("anchor_type", "")) in PLANE_ANCHOR_TYPES):
		return
	if not (str(row.get("support_mode", "")) in ["floor_plane", "transferable_plane"]):
		return
	var skins: Array[GROUND_CONTACT] = []
	for actor: MOTION in row.actors:
		if is_instance_valid(actor) and actor.skeleton != null:
			skins.append(GROUND_CONTACT.new(actor))
	if skins.is_empty():
		return
	var dur: float = maxf(0.0, float(row.get("duration", 0.0)))
	var samples := 5 if dur > 0.01 else 1
	var min_y := INF
	for k in samples:
		var t := dur * float(k) / float(samples)
		for i in row.actors.size():
			var actor: MOTION = row.actors[i]
			if not is_instance_valid(actor) or actor.skeleton == null:
				continue
			actor.sample_time(t)
			actor.skeleton.force_update_all_bone_transforms()
			min_y = minf(min_y, skins[i].lowest_y())
	if is_finite(min_y):
		var target_y := float(row.get("surface_y", 0.0)) + SURFACE_CLEARANCE
		row.group.global_position.y += target_y - min_y
	for actor: MOTION in row.actors:
		if is_instance_valid(actor):
			actor.sample_time(0.0)


func _speech_uid(group: Node3D) -> String:
	return "stage:%d" % group.get_instance_id()


func _publish_speech_performance(_id: String, row: Dictionary) -> void:
	var speakers: Array[Dictionary] = []
	var zone: String = row.zone_id
	for i in row.actors.size():
		var cast: Dictionary = row.speech_cast[i]
		var owner := int(row.slots[i])
		var config := _state.shop.get_unit_config(cast.char_id) if owner != MASTER_ID else {}
		speakers.append({"actor_id": str(owner), "char_id": String(cast.char_id), "avatar": row.actors[i],
			"name": "主人" if owner == MASTER_ID else config.get("display_name", cast.char_id),
			"faction": "enemy" if owner > RESIDENTS.ENEMY_VISITOR_BASE and owner != MASTER_ID else "ally",
			"zone_id": zone})
	if not speakers.is_empty():
		speech_performance_started.emit(_speech_uid(row.group), speakers, row.category, zone)


func _step_performances(delta: float) -> void:
	for id: String in _groups.keys():
		var row: Dictionary = _groups[id]
		if not row.ready:
			if not row.actors.all(func(actor): return actor.ready_for_review):
				row.loading_time += delta
				if row.loading_time > 12.0:
					stop_performance(id)
					push_warning("H performance actor initialization timed out: " + id)
				continue
			row.ready = true
			_fit_plane_surface(row)
			row.group.show()
			_publish_speech_performance(id, row)
		var next: float = row.elapsed + delta
		row.elapsed = fmod(next, row.duration)
		for actor: MOTION in row.actors:
			if next >= row.duration and not row.seamless:
				actor.seek(row.elapsed)
			else:
				actor.sample_time(row.elapsed)
		if row.hand_slot >= 0 and row.hand_slot < row.actors.size():
			var support_actor: MOTION = row.actors[row.hand_slot]
			for side in ["Left", "Right"]:
				support_actor.fit_palm_to_surface(side, row.hand_point, row.hand_normal, row.hand_depth)
			support_actor.skeleton.force_update_all_bone_transforms()
		var h_cat: String = str(row.get("category", ""))
		if row.get("signal_service", false) and row.animation == "kk_munemomare_tekoki_all":
			continue
		if row.get("signal_service", false) and row.animation == "kk_fera_and_tekoki_all":
			h_cat = "oral"
		for actor: MOTION in row.actors:
			if LUMINE_STRAPON.is_visible_on(actor):
				LUMINE_STRAPON.update_soft_aim(actor, row.actors, delta, h_cat)


func _stop_battle_conflicting_performances() -> bool:
	var owned := {}
	for row in get_cast_options(""):
		owned[row.instance_id] = row
	var stopped_any := false
	for anchor_id: String in _groups.keys():
		if is_autonomous_group(anchor_id):
			continue
		var members: Dictionary = _groups[anchor_id].members
		for id in members:
			if not owned.has(id) or owned[id].char_id != members[id] or owned[id].deployed:
				if stop_performance(anchor_id):
					stopped_any = true
				break
	return stopped_any


func _on_phase_changed(_old: int, next: int, _day_index: int) -> void:
	for id: String in _f_walks.keys():
		_cancel_f_stage_walk(id)
	if next in [PHASE.Phase.BATTLE_PREP, PHASE.Phase.BATTLE]:
		var stopped_deployed := _stop_battle_conflicting_performances()
		if stopped_deployed and next == PHASE.Phase.BATTLE and is_instance_valid(_residents):
			_residents.complete_board_arrivals_immediately()
	elif next not in [PHASE.Phase.ENEMY_ARRIVAL, PHASE.Phase.NOON_ACTIVITY, PHASE.Phase.POST_BATTLE_REST]:
		for anchor_id: String in _groups.keys():
			if is_autonomous_group(anchor_id):
				continue
			var members: Dictionary = _groups[anchor_id].members
			if members.keys().any(func(id: int) -> bool: return id > RESIDENTS.ENEMY_VISITOR_BASE):
				stop_performance(anchor_id)
	if not can_assign():
		set_assignment_mode(false)
	elif not selected_anchor.is_empty() and not _anchor_available(selected_anchor):
		close_selector()
	_sync_marker_visibility()
	if not selected_anchor.is_empty():
		_refresh_selector()


func _on_roster_changed() -> void:
	if _day != _state.shop.day:
		_day = _state.shop.day
		stop_all_performances()
		set_assignment_mode(false)
	var owned := {}
	for row in get_cast_options(""):
		owned[row.instance_id] = row
	var need_board_units := _phase.get_phase() in [PHASE.Phase.BATTLE_PREP, PHASE.Phase.BATTLE]
	for anchor_id: String in _groups.keys():
		if is_autonomous_group(anchor_id):
			continue
		var members: Dictionary = _groups[anchor_id].members
		for id in members:
			if not owned.has(id) or owned[id].char_id != members[id] \
				or (need_board_units and owned[id].deployed):
				stop_performance(anchor_id)
				break
	_refresh_selection()


func _on_transaction(operation: StringName, result: Dictionary) -> void:
	if operation == &"start_new_run" and result.ok:
		stop_all_performances()
		set_assignment_mode(false)


func _on_terminal_changed(open: bool) -> void:
	if open:
		for id: String in _f_walks.keys():
			if _f_walks[id].prepared.includes_master:
				_cancel_f_stage_walk(id)
	if open and assignment_active:
		set_assignment_mode(false)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _exit_tree() -> void:
	stop_all_performances()
	if assignment_active and not logic_only:
		Input.mouse_mode = _prior_mouse_mode


func _input(event: InputEvent) -> void:
	if _state == null or logic_only or (_terminal != null and _terminal.is_open()):
		return
	if (not assignment_active and _master_anchor.is_empty()) or not is_instance_valid(_player):
		return
	if not assignment_active and _master_view != null and _master_view.input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_player.camera.make_current()
		_player.handle_camera_input(event)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _player.dragging_camera:
		_player.handle_camera_input(event)
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not assignment_active or not event is InputEventMouseButton:
		return
	if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if selected_anchor.is_empty() and not _hover.is_empty() \
			and (not is_instance_valid(_player) or not _player.dragging_camera):
			open_selector(_hover)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _f_walks.is_empty():
		_step_f_stage_walks(delta)
	if not _groups.is_empty():
		_step_performances(delta)
		# Arrival has committed and all ready actors have sampled their final poses.
		if _master_view != null and _groups.has(_master_anchor):
			_master_view.update(_groups[_master_anchor], MASTER_ID,
				assignment_active or (_terminal != null and _terminal.is_open()), delta)
	if assignment_active and not logic_only:
		_step_markers(delta)


func _build_markers() -> void:
	var crystals := SphereMesh.new()
	crystals.radius = 0.115
	crystals.height = 0.32
	crystals.radial_segments = 4
	crystals.rings = 1
	var ground := PlaneMesh.new()
	ground.size = Vector2(1.36, 1.36)
	var crystal_material := ShaderMaterial.new()
	crystal_material.shader = MARKER
	var ground_material := ShaderMaterial.new()
	ground_material.shader = MARKER
	ground_material.set_shader_parameter("surface_marker", true)
	for anchor: Dictionary in _anchor_rows.values():
		var root_node := Node3D.new()
		root_node.name = "HMarker_" + str(anchor.id)
		add_child(root_node)
		var height := 0.0 if anchor.anchor_type == "wall_vertical" else float(anchor.surface_rel_y)
		root_node.global_position = Vector3(anchor.world_origin[0], anchor.floor_world_y + height + 0.018, anchor.world_origin[2])
		root_node.rotation.y = atan2(anchor.facing_normal[0], anchor.facing_normal[1])
		var disk := _marker_mesh(root_node, ground, ground_material)
		var crystal := _marker_mesh(root_node, crystals, crystal_material)
		crystal.position.y = 0.40
		crystal.rotation.y = float(_markers.size()) * 0.45
		crystal.set_instance_shader_parameter("seed", float(_markers.size()) * 0.51)
		root_node.hide()
		_markers[anchor.id] = {"root": root_node, "crystal": crystal, "disk": disk, "emphasis": 0.0, "playing": 0.0}


func _marker_mesh(parent: Node3D, mesh: Mesh, material: ShaderMaterial) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.extra_cull_margin = 0.2
	parent.add_child(instance)
	return instance


func _sync_marker_visibility() -> void:
	for id: String in _markers:
		_markers[id].root.visible = assignment_active and _anchor_available(id)
	if _hint != null:
		_hint.visible = assignment_active
	if not _hover.is_empty() and not _anchor_available(_hover):
		_set_hover("")


func _step_markers(delta: float) -> void:
	if selected_anchor.is_empty() and (not is_instance_valid(_player) or not _player.dragging_camera):
		var pick := _preview_hover if not _preview_hover.is_empty() else _pick_marker()
		if pick != _pending_hover:
			_pending_hover = pick
			_hover_time = 0.0
		else:
			_hover_time += delta
			if _hover_time >= HOVER_SETTLE:
				_set_hover(pick)
	else:
		_bubble.hide()
	if _bubble.visible:
		_place_bubble()
	var weight := 1.0 - exp(-14.0 * delta)
	for id: String in _markers:
		var marker: Dictionary = _markers[id]
		if not marker.root.visible:
			continue
		marker.emphasis = lerpf(marker.emphasis, 1.0 if id == _hover or id == selected_anchor else 0.0, weight)
		marker.playing = lerpf(marker.playing, 1.0 if _groups.has(id) else 0.0, weight)
		for mesh: MeshInstance3D in [marker.crystal, marker.disk]:
			mesh.set_instance_shader_parameter("emphasis", marker.emphasis)
			mesh.set_instance_shader_parameter("playing", marker.playing)


func _pick_marker() -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return ""
	var pointer := get_viewport().get_mouse_position()
	var origin := camera.project_ray_origin(pointer)
	var direction := camera.project_ray_normal(pointer)
	var best := ""
	var nearest := PICK_RANGE
	for id: String in _markers:
		var marker: Dictionary = _markers[id]
		if not marker.root.visible:
			continue
		var to_marker: Vector3 = marker.crystal.global_position - origin
		var distance := to_marker.dot(direction)
		var radius := 0.24 if id == _hover else 0.18
		if distance > 0.0 and distance < nearest and (to_marker - direction * distance).length_squared() <= radius * radius:
			best = id
			nearest = distance
	if not best.is_empty():
		var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * (nearest - 0.10), 1)
		if is_instance_valid(_player):
			ray.exclude = [_player.get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			return ""
	return best


func _set_hover(id: String) -> void:
	_hover = id
	if _bubble == null:
		return
	_bubble.visible = assignment_active and selected_anchor.is_empty() and not id.is_empty() \
		and (not is_instance_valid(_player) or not _player.dragging_camera)
	if _bubble.visible:
		_bubble_label.text = "%s · %d 个动作" % [_anchor_rows[id].name, _anchor_counts[id]]
		_place_bubble()


func _place_bubble() -> void:
	var pointer := get_viewport().get_mouse_position()
	var camera := get_viewport().get_camera_3d()
	if not _preview_hover.is_empty() and camera != null:
		pointer = camera.unproject_position(get_marker_position(_preview_hover))
	var available := get_viewport().get_visible_rect().size - _bubble.size - Vector2(12, 12)
	_bubble.position = (pointer + Vector2(18, 16)).clamp(Vector2(12, 12), available.max(Vector2(12, 12)))


func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 24
	add_child(canvas)
	_hint = Label.new()
	_hint.text = "H 互动指派 · 左键选择家具 · 右键拖动镜头 · Esc 退出"
	_hint.position = Vector2(24, 62)
	_hint.add_theme_color_override("font_color", Color("#e3f9fa"))
	_hint.add_theme_color_override("font_outline_color", Color("#102632"))
	_hint.add_theme_constant_override("outline_size", 5)
	_hint.hide()
	canvas.add_child(_hint)
	_master_notice = Label.new()
	_master_notice.add_theme_color_override("font_color", Color("#e3f9fa"))
	_master_notice.add_theme_color_override("font_outline_color", Color("#102632"))
	_master_notice.add_theme_constant_override("outline_size", 5)
	canvas.add_child(_master_notice)
	_master_notice.hide()
	_master_view = MASTER_VIEW.new(canvas, _master_notice)

	_bubble = PanelContainer.new()
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_theme_stylebox_override("panel", _panel_style())
	canvas.add_child(_bubble)
	_bubble_label = Label.new()
	_bubble_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_child(_bubble_label)
	_bubble.hide()

	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(screen)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_panel.offset_left = -775
	_panel.offset_right = -25
	_panel.offset_top = -305
	_panel.offset_bottom = 305
	_panel.add_theme_stylebox_override("panel", _panel_style())
	screen.add_child(_panel)
	_panel.hide()

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_panel.add_child(column)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 23)
	column.add_child(_title)

	var tabs := HBoxContainer.new()
	column.add_child(tabs)
	for key: String in TAB_LABELS:
		_tab_buttons[key] = _button(tabs, "", _choose_tab.bind(key))

	_list = ItemList.new()
	_list.custom_minimum_size.y = 210
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_choose_action)
	column.add_child(_list)

	var cast_heading := Label.new()
	cast_heading.text = "已购干员 · 按角色槽位指派"
	cast_heading.add_theme_color_override("font_color", Color("#93e3e4"))
	column.add_child(cast_heading)
	for i in 3:
		var line := HBoxContainer.new()
		column.add_child(line)
		var label := Label.new()
		label.custom_minimum_size.x = 130
		line.add_child(label)
		_role_labels.append(label)
		var options := OptionButton.new()
		options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options.item_selected.connect(_choose_operator.bind(i))
		_role_options.append(options)
		line.add_child(options)

	var selection_buttons := HBoxContainer.new()
	column.add_child(selection_buttons)
	_random = _button(selection_buttons, "随机填满", randomize_cast)
	_swap = _button(selection_buttons, "互换槽位", _cycle_cast)
	_status = Label.new()
	_status.add_theme_color_override("font_color", Color("#ffd59d"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)

	var footer := HBoxContainer.new()
	column.add_child(footer)
	_start = _button(footer, "开始演出", _start_selected)
	_stop = _button(footer, "停止当前锚点演出", _stop_selected)
	_button(footer, "关闭 (Esc)", close_selector)


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.052, 0.095, 0.15, 0.94)
	style.border_color = Color(0.47, 0.89, 0.92, 0.83)
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


func _button(parent: Container, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _choose_tab(key: String) -> void:
	_active_tab = key
	_refresh_selector()


func _choose_action(index: int) -> void:
	select_animation(str(_list.get_item_metadata(index)))


func _choose_operator(index: int, slot_index: int) -> void:
	set_slot_operator(slot_index, _role_options[slot_index].get_item_id(index))


func _cycle_cast() -> void:
	if _slots.size() == 2:
		swap_slots()
	elif _slots.size() == 3:
		_slots.append(_slots.pop_front())
		_refresh_selection()


func _start_selected() -> void:
	var result := start_performance(selected_anchor, selected_animation, _slots)
	if not result.ok:
		_status.text = "同时最多安排 %d 组演出" % MAX_ACTIVE_GROUPS if result.reason == "capacity" else "演出未启动，请检查动作与参演干员"


func _stop_selected() -> void:
	stop_performance(selected_anchor)
	_refresh_selection()


func _refresh_selector() -> void:
	if _panel == null or selected_anchor.is_empty():
		return
	_title.text = "H 互动 · " + str(_anchor_rows[selected_anchor].name)
	var groups := group_actions(catalog.list_compatible_animations_for_anchor(selected_anchor))
	for key: String in _tab_buttons:
		var button: Button = _tab_buttons[key]
		button.visible = not groups[key].is_empty()
		button.text = "%s  %d" % [TAB_LABELS[key], groups[key].size()]
		button.disabled = key == _active_tab
	_list.clear()
	for profile: Dictionary in groups[_active_tab]:
		var index := _list.add_item(clean_action_name(profile))
		_list.set_item_metadata(index, profile.id)
		if profile.id == selected_animation:
			_list.select(index)
	_refresh_selection()


func _refresh_selection() -> void:
	if _panel == null or selected_anchor.is_empty():
		return
	var options := get_cast_options(selected_anchor)
	var available := {}
	for row in options:
		if row.available:
			available[row.instance_id] = true
	var profile := catalog.get_animation_profile(selected_animation)
	var pack: Dictionary = _packs.get(profile.get("pack_id", ""), {})
	var descriptions: Dictionary = pack.get("roles_desc", {})
	var master_allowed := _can_use_master(profile)
	if master_allowed:
		available[MASTER_ID] = true
	var filled := 0
	for i in _role_options.size():
		var button := _role_options[i]
		button.get_parent().visible = i < _slots.size()
		if i >= _slots.size():
			continue
		var role := String(profile.roles[i])
		_role_labels[i].text = String(profile.slot_role_label[i])
		_role_labels[i].tooltip_text = String(descriptions.get(role, ""))
		if not available.has(_slots[i]):
			_slots[i] = 0
		var current := 0
		button.clear()
		button.add_item("选择演出干员", 0)
		if master_allowed:
			button.add_item(MASTER_NAME, MASTER_ID)
			if _slots[i] == MASTER_ID:
				current = button.item_count - 1
				filled += 1
		for row: Dictionary in options:
			if not _fits_cast_role(row, profile, i):
				continue
			var placement := "[客座敌方]" if row.get("enemy_guest", false) else ("已部署" if row.deployed else "备战席")
			var busy := " · 忙碌" if not row.busy_at.is_empty() else (" · 战前走位" if not row.available else "")
			button.add_item("%s %s · %s%s" % [row.display_name, "★".repeat(row.star), placement, busy], row.instance_id)
			var index := button.item_count - 1
			button.set_item_disabled(index, not row.available)
			if row.instance_id == _slots[i]:
				current = index
				filled += 1
		if current == 0:
			_slots[i] = 0
		button.select(current)
	var purchase_needed := _slots.size() - int(MASTER_ID in _slots)
	var purchased_available := available.size() - int(master_allowed)
	_random.disabled = _slots.is_empty() or 0 in _choose_cast(profile, false)
	_swap.disabled = _slots.size() < 2
	_start.disabled = _slots.is_empty() or filled < _slots.size()
	_stop.visible = _groups.has(selected_anchor)
	_status.text = "可用干员不足（当前 %d / 需要 %d）" % [purchased_available, purchase_needed] if _random.disabled \
		else ("已指派 %d / %d" % [filled, _slots.size()] if filled < _slots.size() else "角色已就绪")

