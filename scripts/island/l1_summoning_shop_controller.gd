extends Node3D

signal slot_clicked(index: int)
signal slot_interact(index: int)
signal purchase_requested(index: int, character_id: StringName, cost: int)

const MOTION := preload("res://scripts/characters/shared_humanoid_motion.gd")
const MTOON := preload("res://scripts/characters/mtoon_materials.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const INSPECTION_CARD := preload("res://scripts/island/l1_shop_inspection_card.gd")
const ARCHETYPES := {
	"aoe_blast": "AOE 轰炸", "line_cleave": "横扫", "group_heal": "群体治疗", "team_shield": "护盾分摊",
	"buff_tempo": "战术增益", "burst_execute": "爆发连击", "summon_turret": "召唤图腾", "dot_debuff": "持续异常",
}
const BONUS_LABELS := {
	"opening_shield": ["开局护盾 +%d", 1], "attack_flat": ["全队攻击 +%d", 1],
	"dodge_add": ["闪避 +%d%%", 100], "range_add": ["狙击射程 +%d 格", 1],
	"ap_add": ["全队法强 +%d%%", 100], "skill_cd_reduction": ["技能 CD -%d", 1],
	"skill_damage_add": ["技能伤害 +%d%%", 100], "max_hp_add": ["生命上限 +%d%%", 100],
	"damage_add": ["全队伤害 +%d%%", 100], "skill_and_dot_damage_add": ["技能与持续伤害 +%d%%", 100],
}
const IDLE := preload("res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres")
const RING_SHADER := preload("res://shaders/render/shop_summon_ring.gdshader")
const PARTICLE_SHADER := preload("res://shaders/render/shop_summon_particle.gdshader")
const CLOUD_SHADER := preload("res://shaders/render/shop_summon_cloud.gdshader")
const VOLUME_SHADER := preload("res://shaders/render/shop_summon_volume.gdshader")

const ACTOR_CACHE_LIMIT := 14
const PARKED_ACTOR_LIMIT := 2
const SALE_TIME := 0.28


const PINK := [Color("#dce8f5"), Color("#2994ff"), Color("#b35cff"), Color("#ff47ac"), Color("#ffd257")]
const GOLD := [Color("#ff8fd0"), Color("#ffcf54")]
const DISPLAY_COLORS := CATALOG.RARITY_COLORS
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const SLOT_COUNT := 5
const SLOT_STAGGER := 0.04
const SWAP_TIME := 0.14
const SLOT_TIME := 0.42
const CLOUD_LIFETIME := 0.58
const CLOUD_PUFFS := 17
const LIGHT_SWEEP_TIME := 0.50
const LIGHT_HEIGHT := 2.30
const LANDING_TIME := SLOT_TIME - SWAP_TIME
const TERMINAL_RADIUS := 2.2
const WARM_RADIUS := 32.0
const IDLE_STEP := 1.0 / 30.0
const SLOT_HIT_LAYER := 1 << 24
const PICK_RADIUS := 2.15

class CachedActor:
	var node: MOTION
	var char_id: String
	var sole_offset: float
	var reserved := true
	var meshes: Array[MeshInstance3D] = []


const EXHIBIT := preload("res://scripts/autochess/autochess_actor_exhibit.gd")


class Slot:
	var exhibit := EXHIBIT.new()
	var anchor: Marker3D
	var walkoff := PackedVector3Array()
	var glance_yaw := 0.0
	var light_volume: MeshInstance3D
	var light_material: ShaderMaterial
	var cloud: MultiMeshInstance3D
	var cloud_material: ShaderMaterial
	var ring: MeshInstance3D
	var ring_material: ShaderMaterial
	var particles: GPUParticles3D
	var particle_process: ParticleProcessMaterial
	var hit_area: Area3D
	var actor: CachedActor
	var incoming_actor: CachedActor
	var incoming_id := ""
	var cost := 0
	var incoming_cost := 0
	var sale_elapsed := -1.0
	var idle_phase := 0.0
	var started := false
	var swapped := false
	var cloud_elapsed := CLOUD_LIFETIME
	var light_elapsed := LIGHT_SWEEP_TIME
	var light_tint := Color.WHITE
	var light_from := Color.WHITE
	var light_to := Color.WHITE
	var landing_elapsed := LANDING_TIME
	var pulse_elapsed := 1.0
	var idle_elapsed := 0.0

var _slots: Array[Slot] = []
var _cache: Array[CachedActor] = []
var _catalog := CATALOG.new()
var _shop := SHOP.new(_catalog)
var _cloud_geometry: MultiMesh
var _terminal: Marker3D
var _player: CharacterBody3D
var _home: HOME
var _parking: Node3D
var _prompt: PanelContainer
var _prompt_text: Label
var _inspection: INSPECTION_CARD
var _inspected_slot := -1
var _inspection_dirty := true
var _inspection_suppressed := false
var _inspection_preview_slot := -1
var _prompt_kind: StringName = &""
var _day_phase: DAY_PHASE
var _top_right_hud: PanelContainer
var _phase_button: Button
var _hud_stats: Label
var _hud_bench: HFlowContainer
var _bench_labels: Array[Label] = []
var _hud_font: SystemFont
var _income_notice: PanelContainer
var _income_heading: Label
var _income_detail: Label
var _income_timer: Timer
var _load_failed := false
var _initial_lineup := true
var _loading_cursor := SLOT_COUNT
var _loading_path := ""
var _main_thread_load_pending := false
var _queued_preview_refresh := false
var f_ui_blocked: Callable
var _daily_lineup_pending := false
var _preview := false
var _notice := ""
var _notice_elapsed := 0.0
var _round_elapsed := -1.0
var _refresh_order: Array[int] = []
var _idle_clock := 0.0


var shop_system: SHOP:
	get:
		return _shop


func sync_restored_offers() -> void:
	# Called before the first scene frame, before threaded actors start loading.
	if not _load_failed and _loading_path.is_empty():
		_begin_lineup()
	_update_hud()


func sync_initial_offers() -> void:
	if _initial_lineup and _loading_cursor == 0 and _loading_path.is_empty():
		_begin_lineup()


func _ready() -> void:
	if not _build_anchors():
		set_process(false)
		set_process_unhandled_input(false)
		return
	_preview = "--shop-preview" in OS.get_cmdline_user_args()
	_parking = Node3D.new()
	_parking.name = "CachedOfferActors"
	_parking.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(_parking)
	_parking.hide()
	_build_prompt()
	_shop.state_changed.connect(_update_hud)
	_shop.transaction_finished.connect(_on_shop_transaction)
	var result := _shop.start_new_run()
	if not result.ok:
		_load_failed = true
		push_error("召唤商店配置载入失败：" + str(result.detail))
		return
	_begin_lineup()


func bind_player(player: CharacterBody3D) -> void:
	_player = player


func bind_home_residents(home: HOME) -> void:
	_home = home


func bind_day_phase(day_phase: DAY_PHASE) -> void:
	_day_phase = day_phase
	_day_phase.phase_changed.connect(_on_phase_changed)
	_day_phase.advance_availability_changed.connect(_refresh_phase_control)
	_update_hud()


func request_next_phase() -> bool:
	if f_ui_blocked.is_valid() and f_ui_blocked.call():
		return false
	if _day_phase == null:
		return false
	if not _day_phase.can_advance_phase():
		_show_notice("请先完成当前战斗")
		return false
	var previous := _day_phase.get_phase()
	return _day_phase.advance_phase(_shop) != previous


func _on_phase_changed(_old: int, _new: int, _day: int) -> void:
	_update_hud()


func _refresh_phase_control() -> void:
	if _phase_button == null:
		return
	_phase_button.visible = _day_phase != null
	if _day_phase != null:
		_phase_button.disabled = not _day_phase.can_advance_phase()


func is_ready_to_refresh() -> bool:
	return not _load_failed and not _initial_lineup and _loading_cursor == SLOT_COUNT and _round_elapsed < 0.0


func request_refresh(free := false) -> bool:
	var preview_refresh := free or _preview
	if _load_failed:
		return false
	if not is_ready_to_refresh() or _daily_lineup_pending:
		if preview_refresh:
			_queued_preview_refresh = true
		else:
			_show_notice("正在准备召唤，请稍候")
		return false
	var result := _shop.refresh_shop(preview_refresh)
	if not result.ok:
		_show_result(result)
		return false
	_begin_lineup()
	return true


func get_pedestal_world_position(index: int) -> Vector3:
	if get_slot_offer(index).is_empty() or (_day_phase != null and _day_phase.get_phase() != DAY_PHASE.Phase.MORNING_SHOP):
		return Vector3.INF
	return _slots[index].anchor.global_position


func start_pedestal_exhibit(index: int, duration: float) -> bool:
	if not get_pedestal_world_position(index).is_finite():
		return false
	var slot := _slots[index]
	return slot.actor != null and slot.exhibit.start(slot.actor.node, duration)


func get_slot_offer(index: int) -> Dictionary:
	if _load_failed or _daily_lineup_pending or index < 0 or index >= mini(_slots.size(), _shop.offers.size()):
		return {}
	var offer := _shop.offers[index]
	var slot := _slots[index]
	if offer.is_empty():
		return {}
	# During a reroll, the visible operator must match the live offer.
	if slot.actor != null and (slot.actor.char_id != offer.char_id or slot.sale_elapsed >= 0.0):
		return {}
	var unit := _catalog.get_unit(offer.char_id)
	return {
		"character_id": StringName(offer.char_id), "cost": int(offer.cost),
		"offer_identity": offer,
		"display_name": unit.display_name, "faction_name": unit.faction_name, "class_name": unit["class_name"],
	}


func collect_tactile_targets(into: Dictionary) -> void:
	for index in _slots.size():
		var slot := _slots[index]
		if slot.actor != null and is_tactile_target(slot.actor.node, index):
			into[slot.actor.node] = [self, index]


func is_tactile_target(avatar: MOTION, index: int) -> bool:
	var slot := _slots[index]
	return (slot.actor != null and slot.actor.node == avatar and not get_slot_offer(index).is_empty()
		and not avatar.get_meta("f_exhibit_active", false) and avatar.is_visible_in_tree())


func purchase_slot(index: int, expected_offer: Dictionary = {}) -> bool:
	var offer := get_slot_offer(index)
	if offer.is_empty() or (not expected_offer.is_empty() and not is_same(offer.offer_identity, expected_offer)):
		return false
	var result := _shop.buy_offer(index)
	if not result.ok:
		_show_result(result)
		return false
	var slot := _slots[index]
	slot.exhibit.stop()
	slot.cost = int(result.cost)
	slot.sale_elapsed = 0.0
	slot.hit_area.collision_layer = 0
	# An in-flight offer load may complete after this purchase. Drain its request
	# without creating a replacement for the sold slot.
	slot.incoming_id = ""
	if slot.incoming_actor != null and slot.incoming_actor != slot.actor:
		_park_actor(slot.incoming_actor)
	slot.incoming_actor = null
	if int(result.stars) == 1 and is_instance_valid(_home):
		var avatar: MOTION = slot.actor.node if slot.actor != null else null
		if _home.adopt_purchased_shop_actor(int(result.instance_id), avatar, slot.anchor.global_transform, slot.walkoff):
			_cache.erase(slot.actor)
			slot.actor = null
	else:
		_start_cloud(slot, slot.cost)
		_burst(slot)
	if result.stars > 1:
		_show_notice("%s 升至 %d★" % [_catalog.get_unit(result.char_id).display_name, result.stars])
	purchase_requested.emit(index, StringName(result.char_id), result.cost)
	_update_prompt()
	return true


func interact_slot(index: int) -> bool:
	if get_slot_offer(index).is_empty():
		return false
	slot_interact.emit(index)
	return purchase_slot(index)


func _process(delta: float) -> void:
	_notice_elapsed = maxf(0.0, _notice_elapsed - delta)
	if _loading_cursor < SLOT_COUNT and (_loading_path != "" or _preview or _queued_preview_refresh or _near_shop()):
		_prepare_next_actor()
	_idle_clock = fmod(_idle_clock + delta, IDLE.length)
	if _round_elapsed >= 0.0:
		_step_refresh(delta)
	var camera := get_viewport().get_camera_3d()
	for slot in _slots:
		_update_idle(slot, delta, camera)
		_update_presentation(slot, delta)
	if is_ready_to_refresh():
		if _daily_lineup_pending:
			_daily_lineup_pending = false
			_begin_lineup()
		elif _queued_preview_refresh:
			_queued_preview_refresh = false
			request_refresh(true)
	_update_prompt()


func _on_shop_transaction(operation: StringName, result: Dictionary) -> void:
	if operation != &"advance_to_next_day" or not result.ok or _load_failed:
		return
	_show_daily_income(result)
	if _initial_lineup and _loading_cursor == 0 and _loading_path.is_empty():
		_begin_lineup()
	else:
		_daily_lineup_pending = true


func _near_shop() -> bool:
	return is_instance_valid(_player) and _terminal.global_position.distance_squared_to(_player.global_position) <= WARM_RADIUS * WARM_RADIUS


func _update_presentation(slot: Slot, delta: float) -> void:
	if slot.light_elapsed < LIGHT_SWEEP_TIME:
		slot.light_elapsed = minf(slot.light_elapsed + delta, LIGHT_SWEEP_TIME)
		var t := slot.light_elapsed / LIGHT_SWEEP_TIME
		var strength := smoothstep(0.0, 0.16, t) * (1.0 - smoothstep(0.54, 1.0, t))
		slot.light_material.set_shader_parameter("sweep_progress", t)
		slot.light_material.set_shader_parameter("sweep_strength", strength)
		_set_display_tint(slot, slot.light_from.lerp(slot.light_to, smoothstep(0.16, 0.75, t)))
	if slot.cloud_elapsed < CLOUD_LIFETIME:
		slot.cloud_elapsed = minf(slot.cloud_elapsed + delta, CLOUD_LIFETIME)
		slot.cloud_material.set_shader_parameter("cloud_age", slot.cloud_elapsed / CLOUD_LIFETIME)
		slot.cloud.visible = slot.cloud_elapsed < CLOUD_LIFETIME
	if slot.actor != null and slot.sale_elapsed < 0.0 and slot.landing_elapsed < LANDING_TIME:
		slot.landing_elapsed = minf(slot.landing_elapsed + delta, LANDING_TIME)
		var t := slot.landing_elapsed / LANDING_TIME
		var grow := lerpf(0.94, 1.015, smoothstep(0.0, 0.48, t))
		grow = lerpf(grow, 1.0, smoothstep(0.48, 1.0, t))
		_set_actor_transform(slot, grow, sin(PI * t) * 0.041)
	if slot.pulse_elapsed < SLOT_TIME:
		slot.pulse_elapsed = minf(slot.pulse_elapsed + delta, SLOT_TIME)
		slot.ring_material.set_shader_parameter("pulse_age", slot.pulse_elapsed / SLOT_TIME)
	if slot.sale_elapsed >= 0.0:
		slot.sale_elapsed += delta
		var fade := smoothstep(0.0, SALE_TIME, slot.sale_elapsed)
		if slot.actor != null:
			_set_actor_transform(slot, lerpf(1.0, 0.93, fade), fade * 0.045)
			for mesh: MeshInstance3D in slot.actor.meshes:
				mesh.transparency = fade
		slot.light_material.set_shader_parameter("sweep_strength", 0.0)
		slot.light_volume.transparency = fade
		slot.ring.transparency = fade
		if slot.sale_elapsed >= SALE_TIME:
			_clear_slot(slot)


func _exit_tree() -> void:
	if not _loading_path.is_empty():
		if not _main_thread_load_pending:
			ResourceLoader.load_threaded_get(_loading_path)
		_loading_path = ""
		_main_thread_load_pending = false


func _unhandled_input(event: InputEvent) -> void:
	if f_ui_blocked.is_valid() and f_ui_blocked.call():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code == KEY_T and _day_phase != null:
			request_next_phase()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F and _near_terminal():
			var result := _shop.buy_exp()
			if not result.ok:
				_show_result(result)
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_E:
			var index := _nearest_offer_slot()
			if _use_terminal(index):
				request_refresh()
			elif index >= 0:
				interact_slot(index)
			else:
				return
			get_viewport().set_input_as_handled()
	elif not _inspection_suppressed and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := _clicked_slot(event.position)
		if index >= 0 and not get_slot_offer(index).is_empty():
			slot_clicked.emit(index)
			purchase_slot(index)
			get_viewport().set_input_as_handled()


func _begin_lineup() -> void:
	for i in SLOT_COUNT:
		var slot := _slots[i]
		var offer := _shop.offers[i]
		slot.incoming_id = str(offer.get("char_id", ""))
		slot.incoming_cost = int(offer.get("cost", 0))
		slot.hit_area.collision_layer = SLOT_HIT_LAYER if not offer.is_empty() else 0
		slot.incoming_actor = null
		slot.started = false
		slot.swapped = false
	_loading_cursor = 0


func _prepare_next_actor() -> void:
	var slot := _slots[_loading_cursor]
	if _loading_path.is_empty():
		if slot.incoming_id.is_empty():
			_finish_loading_slot()
			return
		if slot.actor != null and slot.actor.char_id == slot.incoming_id and slot.sale_elapsed < 0.0:
			slot.incoming_actor = slot.actor
			_touch_actor(slot.actor)
		else:
			slot.incoming_actor = _reserve_cached_actor(slot.incoming_id)
		if slot.incoming_actor != null:
			_finish_loading_slot()
			return
		var unit := _catalog.get_unit(slot.incoming_id)
		var path: String = unit.vrm_path
		if DisplayServer.get_name() == "headless":
			_loading_path = path
			_main_thread_load_pending = true
			return
		if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
			_actor_load_failed(path)
			return
		_loading_path = path
		return
	if _main_thread_load_pending:
		var path := _loading_path
		_main_thread_load_pending = false
		_loading_path = ""
		_install_loaded_slot(slot, path, load(path) as PackedScene)
		return
	var status := ResourceLoader.load_threaded_get_status(_loading_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	var path := _loading_path
	_loading_path = ""
	_install_loaded_slot(slot, path, ResourceLoader.load_threaded_get(path) as PackedScene)


func _install_loaded_slot(slot: Slot, path: String, model: PackedScene) -> void:
	if slot.incoming_id.is_empty():
		_finish_loading_slot()
		return
	slot.incoming_actor = _create_actor(slot.incoming_id, model)
	if slot.incoming_actor == null:
		_actor_load_failed(path)
		return
	_finish_loading_slot()


func _finish_loading_slot() -> void:
	_loading_cursor += 1
	if _loading_cursor < SLOT_COUNT:
		return
	if _initial_lineup:
		for slot in _slots:
			_install_actor(slot)
		_initial_lineup = false
		return
	var order: Array[int] = []
	order.assign(range(SLOT_COUNT))
	order.shuffle()
	if order == _refresh_order:
		order.push_back(order.pop_front())
	_refresh_order = order
	_round_elapsed = 0.0


func _actor_load_failed(path: String) -> void:
	push_error("Could not prepare summoning shop actor: " + path)
	_show_notice("有角色暂时无法显示，请刷新召唤商店")
	_finish_loading_slot()


func _touch_actor(actor: CachedActor) -> void:
	_cache.erase(actor)
	_cache.append(actor)


func _reserve_cached_actor(char_id: String) -> CachedActor:
	for index in range(_cache.size() - 1, -1, -1):
		var actor := _cache[index]
		if not actor.reserved and actor.char_id == char_id:
			actor.reserved = true
			_touch_actor(actor)
			return actor
	return null


func _create_actor(char_id: String, model: PackedScene) -> CachedActor:
	if model == null:
		return null
	if _cache.size() >= ACTOR_CACHE_LIMIT:
		var victim: CachedActor
		for entry in _cache:
			if not entry.reserved:
				victim = entry
				break
		if victim == null:
			return null
		_cache.erase(victim)
		victim.node.free()
	var avatar := MOTION.new()
	avatar.name = "Offer_" + char_id
	avatar.preview_model = model
	avatar.motion_resource = IDLE.resource_path
	avatar.preview_pose_only = true
	avatar.horizontal_motion_enabled = false
	avatar.hide()
	_parking.add_child(avatar, true)
	if not avatar.ready_for_review:
		avatar.free()
		return null
	MTOON.apply(avatar.character, char_id, true)
	var actor := CachedActor.new()
	actor.node = avatar
	actor.char_id = char_id
	actor.sole_offset = float(_catalog.get_unit(char_id).sole_offset)
	for mesh: MeshInstance3D in avatar.character.find_children("*", "MeshInstance3D", true, false):
		mesh.set_layer_mask_value(get_parent().daylight_receiver_layer, true)
		actor.meshes.append(mesh)
	_cache.append(actor)
	return actor


func _build_anchors() -> bool:
	var joinery := get_node("../Joinery")
	for index in SLOT_COUNT:
		var slot_number := "%02d" % (index + 1)
		var authored := joinery.find_child("SummonSlot_" + slot_number, true, false)
		if authored == null:
			push_error("Missing summoning shop platform " + slot_number)
			return false
		var stone := authored.get_node_or_null("Slot%s_Stone_Body" % slot_number) as MeshInstance3D
		var inlay := authored.get_node_or_null("Slot%s_Brass_Compass_Center" % slot_number) as MeshInstance3D
		if stone == null or inlay == null:
			push_error("Missing top surface for summoning shop platform " + slot_number)
			return false
		var surface := stone.global_transform * stone.get_aabb()
		var top := (inlay.global_transform * inlay.get_aabb()).end.y
		var slot := Slot.new()
		slot.anchor = Marker3D.new()
		slot.anchor.name = "PedestalSlot_%d" % (index + 1)
		add_child(slot.anchor)
		slot.anchor.global_position = Vector3(surface.get_center().x, maxf(top, surface.end.y), surface.get_center().z)
		var courtyard := to_global(Vector3(15.0, 0.0, 15.0))
		courtyard.y = slot.anchor.global_position.y
		slot.anchor.look_at(courtyard, Vector3.UP, true)
		var marker := authored.get_node_or_null("PurchasePoint_" + slot_number) as Node3D
		if marker == null:
			push_error("Missing summoning shop PurchasePoint " + slot_number)
			return false
		# The imported marker is at interaction height. Use its XZ at the
		# pedestal lip, then step down beyond the stone onto the teak deck.
		var edge := marker.global_position
		edge.y = slot.anchor.global_position.y
		var forward := (edge - slot.anchor.global_position).normalized()
		var deck := edge + forward * 0.22
		deck.y = (authored as Node3D).global_position.y
		slot.walkoff = PackedVector3Array([edge, deck])
		slot.idle_elapsed = index * IDLE_STEP / SLOT_COUNT
		slot.idle_phase = index * 0.19
		_create_slot_effects(slot, minf(surface.size.x, surface.size.z) * 0.47)
		_create_pick_area(slot, index)
		_slots.append(slot)

	var terminal := joinery.find_child("Refresh_Terminal_Glass", true, false) as MeshInstance3D
	if terminal == null:
		push_error("Missing summoning shop refresh terminal screen")
		return false
	var face := terminal.get_aabb()
	_terminal = Marker3D.new()
	_terminal.name = "RefreshTerminalAnchor"
	add_child(_terminal)
	_terminal.global_position = terminal.to_global(Vector3(face.get_center().x, face.end.y, face.get_center().z))
	return true


func _create_slot_effects(slot: Slot, radius: float) -> void:
	_create_light_volume(slot, radius)
	_create_cloud(slot)
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.66, 1.66)
	slot.ring_material = ShaderMaterial.new()
	slot.ring_material.shader = RING_SHADER
	slot.ring = MeshInstance3D.new()
	slot.ring.name = "SummonPedestalRing"
	slot.ring.mesh = plane
	slot.ring.material_override = slot.ring_material
	slot.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slot.anchor.add_child(slot.ring)
	slot.ring.position.y = 0.006
	slot.ring.hide()

	var mote := QuadMesh.new()
	mote.size = Vector2(0.057, 0.057)
	var mote_material := ShaderMaterial.new()
	mote_material.shader = PARTICLE_SHADER
	mote.material = mote_material
	var settings := ParticleProcessMaterial.new()
	settings.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	settings.emission_sphere_radius = 0.37
	settings.direction = Vector3.UP
	settings.spread = 66.0
	settings.initial_velocity_min = 0.48
	settings.initial_velocity_max = 1.50
	settings.gravity = Vector3(0.0, -0.18, 0.0)
	settings.scale_min = 0.54
	settings.scale_max = 1.10
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.12, 0.65, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.94), Color(1, 1, 1, 0.84), Color(1, 1, 1, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	settings.color_ramp = ramp
	slot.particle_process = settings
	slot.particles = GPUParticles3D.new()
	slot.particles.name = "SummonMotes"
	slot.particles.emitting = false
	slot.particles.one_shot = true
	slot.particles.amount = 12
	slot.particles.lifetime = 0.65
	slot.particles.explosiveness = 0.88
	slot.particles.fixed_fps = 30
	slot.particles.local_coords = true
	slot.particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slot.particles.visibility_aabb = AABB(Vector3(-2.0, -0.4, -2.0), Vector3(4.0, 3.0, 4.0))
	slot.particles.process_material = settings
	slot.particles.draw_pass_1 = mote
	slot.anchor.add_child(slot.particles)
	slot.particles.position.y = 0.25


func _create_light_volume(slot: Slot, radius: float) -> void:
	var bounds := BoxMesh.new()
	bounds.size = Vector3(radius * 2.0, LIGHT_HEIGHT, radius * 2.0)
	slot.light_material = ShaderMaterial.new()
	slot.light_material.shader = VOLUME_SHADER
	slot.light_material.set_shader_parameter("radius", radius)
	slot.light_material.set_shader_parameter("height", LIGHT_HEIGHT)
	slot.light_volume = MeshInstance3D.new()
	slot.light_volume.name = "SummonDisplayLight"
	slot.light_volume.mesh = bounds
	slot.light_volume.material_override = slot.light_material
	slot.light_volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slot.anchor.add_child(slot.light_volume)
	slot.light_volume.position.y = LIGHT_HEIGHT * 0.5
	slot.light_volume.hide()


func _create_cloud(slot: Slot) -> void:
	if _cloud_geometry == null:
		var random := RandomNumberGenerator.new()
		random.seed = 35346
		_cloud_geometry = MultiMesh.new()
		_cloud_geometry.transform_format = MultiMesh.TRANSFORM_3D
		_cloud_geometry.use_custom_data = true
		_cloud_geometry.mesh = QuadMesh.new()
		_cloud_geometry.instance_count = CLOUD_PUFFS
		_cloud_geometry.custom_aabb = AABB(Vector3(-1.7, -0.2, -1.7), Vector3(3.4, 1.2, 3.4))
		for i in CLOUD_PUFFS:
			var angle := (float(i) + random.randf_range(-0.36, 0.36)) / CLOUD_PUFFS
			_cloud_geometry.set_instance_transform(i, Transform3D.IDENTITY)
			_cloud_geometry.set_instance_custom_data(i, Color(angle, random.randf(), random.randf(), random.randf()))
	slot.cloud = MultiMeshInstance3D.new()
	slot.cloud.name = "SummonCloudPuffs"
	slot.cloud.multimesh = _cloud_geometry
	slot.cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slot.cloud_material = ShaderMaterial.new()
	slot.cloud_material.shader = CLOUD_SHADER
	slot.cloud_material.render_priority = 1
	slot.cloud.material_override = slot.cloud_material
	slot.anchor.add_child(slot.cloud)
	slot.cloud.hide()


func _create_pick_area(slot: Slot, index: int) -> void:
	slot.hit_area = Area3D.new()
	slot.hit_area.name = "SlotPickArea"
	slot.hit_area.collision_layer = SLOT_HIT_LAYER
	slot.hit_area.collision_mask = 0
	slot.hit_area.monitoring = false
	slot.hit_area.monitorable = false
	slot.hit_area.set_meta("shop_slot", index)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.64
	cylinder.height = 1.9
	shape.shape = cylinder
	slot.hit_area.add_child(shape)
	slot.anchor.add_child(slot.hit_area)
	slot.hit_area.position.y = 0.95


func _clicked_slot(screen_position: Vector2) -> int:
	if not is_instance_valid(_player):
		return -1
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return -1
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		screen_position = get_viewport().get_visible_rect().get_center()
	var start := camera.project_ray_origin(screen_position)
	var end := start + camera.project_ray_normal(screen_position) * 18.0
	var ray := PhysicsRayQueryParameters3D.create(start, end, SLOT_HIT_LAYER | 1, [_player.get_rid()])
	ray.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var area := hit.get("collider") as Area3D
	if not is_instance_valid(area) or not area.has_meta("shop_slot"):
		return -1
	var index: int = area.get_meta("shop_slot")
	var base := _slots[index].anchor.global_position
	return index if _player.global_position.distance_squared_to(base) <= PICK_RADIUS * PICK_RADIUS else -1


func has_world_interact_target() -> bool:
	return _near_terminal() or _nearest_offer_slot() >= 0


func _near_terminal() -> bool:
	if not is_instance_valid(_player):
		return false
	var height := _player.global_position + Vector3.UP * 0.85
	return height.distance_squared_to(_terminal.global_position) <= TERMINAL_RADIUS * TERMINAL_RADIUS


func _nearest_offer_slot() -> int:
	if not is_instance_valid(_player):
		return -1
	var best := PICK_RADIUS * PICK_RADIUS
	var closest := -1
	for index in _slots.size():
		if get_slot_offer(index).is_empty():
			continue
		var distance := _player.global_position.distance_squared_to(_slots[index].anchor.global_position)
		if distance < best:
			closest = index
			best = distance
	return closest


func _use_terminal(slot_index: int) -> bool:
	if not _near_terminal():
		return false
	if slot_index < 0:
		return true
	var height := _player.global_position + Vector3.UP * 0.85
	return height.distance_squared_to(_terminal.global_position) <= _player.global_position.distance_squared_to(_slots[slot_index].anchor.global_position)


func _build_prompt() -> void:
	_hud_font = SystemFont.new()
	_hud_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC"])
	var layer := CanvasLayer.new()
	add_child(layer)
	var screen := Control.new()
	layer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bottom := CenterContainer.new()
	screen.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -76
	bottom.offset_bottom = -16
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt = PanelContainer.new()
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(_prompt)
	_prompt.add_theme_stylebox_override("panel", _panel_style(Color("#1a2435e8")))
	_prompt_text = _make_label(23, Color("#fff1fa"))
	_prompt.add_child(_prompt_text)
	_prompt.hide()
	_inspection = INSPECTION_CARD.new()
	screen.add_child(_inspection)
	_inspection.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var persistent := CanvasLayer.new()
	persistent.layer = 11
	add_child(persistent)
	var hud := PanelContainer.new()
	_top_right_hud = hud
	persistent.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	hud.offset_left = -364
	hud.offset_right = -24
	hud.offset_top = 24
	hud.offset_bottom = 24
	hud.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.add_theme_stylebox_override("panel", _panel_style(Color("#172032d9")))
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 7)
	hud.add_child(body)
	_hud_stats = _make_label(18, Color("#fff1fa"))
	body.add_child(_hud_stats)
	_hud_bench = HFlowContainer.new()
	_hud_bench.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_bench.add_theme_constant_override("h_separation", 5)
	_hud_bench.add_theme_constant_override("v_separation", 5)
	body.add_child(_hud_bench)
	_phase_button = Button.new()
	_phase_button.text = "下一时段 -> (T)"
	_phase_button.focus_mode = Control.FOCUS_NONE
	_phase_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_phase_button.add_theme_font_override("font", _hud_font)
	_phase_button.add_theme_font_size_override("font_size", 17)
	_phase_button.custom_minimum_size.y = 31
	_phase_button.pressed.connect(request_next_phase)
	body.add_child(_phase_button)
	_build_income_notice(persistent)
	_refresh_phase_control()


func get_top_right_hud() -> PanelContainer:
	return _top_right_hud


func _build_income_notice(layer: CanvasLayer) -> void:
	var positioner := CenterContainer.new()
	positioner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(positioner)
	positioner.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	positioner.offset_top = 24
	positioner.offset_bottom = 106
	_income_notice = PanelContainer.new()
	_income_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_income_notice.add_theme_stylebox_override("panel", _panel_style(Color("#122033ee"), 20, 10))
	positioner.add_child(_income_notice)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 4)
	_income_notice.add_child(body)
	_income_heading = _make_label(21, Color("#ffd58d"))
	_income_detail = _make_label(17, Color("#fff1fa"))
	for label in [_income_heading, _income_detail]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(label)
	_income_notice.hide()
	_income_timer = Timer.new()
	_income_timer.one_shot = true
	_income_timer.wait_time = 5.0
	_income_timer.timeout.connect(_income_notice.hide)
	_income_notice.add_child(_income_timer)


func _show_daily_income(result: Dictionary) -> void:
	_income_heading.text = "Day %d  ·  跨日收入 +%dG" % [result.day, result.income]
	var streak := "连胜 / 连败奖励"
	if result.win_streak > 0:
		streak = "连胜奖励"
	elif result.loss_streak > 0:
		streak = "连败补贴"
	_income_detail.text = "基础收入 +%dG   ·   利息 +%dG   ·   %s +%dG" % [
		result.base_gold, result.interest, streak, result.streak_gold,
	]
	_income_notice.show()
	_income_timer.start()


func _panel_style(background: Color, horizontal := 14, vertical := 8) -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.bg_color = background
	panel.set_corner_radius_all(9)
	panel.content_margin_left = horizontal
	panel.content_margin_right = horizontal
	panel.content_margin_top = vertical
	panel.content_margin_bottom = vertical
	return panel


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", _hud_font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _update_hud() -> void:
	_inspection_dirty = true
	var next_exp := _shop.get_exp_to_next()
	var xp := "%d/%d EXP" % [_shop.exp, next_exp] if next_exp > 0 else "已满级"
	var phase := ""
	if _day_phase != null:
		phase = " · %s %s\n" % [_day_phase.get_clock_text(), _day_phase.get_phase_label()]
	else:
		phase = "  |  "
	_hud_stats.text = "Day %d%sLv.%d (%s)\n金币 %dG  |  免费刷新 %d\n备战席 %d/%d" % [
		_shop.day, phase, _shop.level, xp, _shop.gold, _shop.free_refreshes, _shop.bench.size(), _shop.get_bench_capacity(),
	]
	_refresh_phase_control()
	if _bench_labels.is_empty():
		var style := _panel_style(Color("#ffffff18"), 7, 3)
		for index in _shop.get_bench_capacity():
			var tag := PanelContainer.new()
			tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tag.add_theme_stylebox_override("panel", style)
			var label := _make_label(15, Color.WHITE)
			tag.add_child(label)
			_hud_bench.add_child(tag)
			_bench_labels.append(label)
	for index in _bench_labels.size():
		var label := _bench_labels[index]
		label.get_parent().visible = index < _shop.bench.size()
		if index >= _shop.bench.size():
			continue
		var unit: Dictionary = _shop.bench[index]
		var data := _catalog.get_unit(unit.char_id)
		label.add_theme_color_override("font_color", DISPLAY_COLORS[int(data.cost) - 1])
		label.text = "%s %d★" % [data.display_name, unit.stars]


func set_inspection_suppressed(suppressed: bool) -> void:
	_inspection_suppressed = suppressed
	_inspection_dirty = true
	if _inspection != null:
		_update_prompt()


func set_preview_inspection(index: int) -> void:
	_inspection_preview_slot = index
	_inspection_dirty = true


func is_inspection_visible() -> bool:
	return _inspection != null and _inspection.visible


func format_inspection_card(char_id: String) -> Dictionary:
	var unit := _catalog.get_unit(char_id)
	if unit.is_empty():
		return {}
	var merge := _shop.preview_purchase_merge(char_id)
	var faction := _preview_synergy(unit.faction_id, "faction_id", int(merge.roster_delta))
	var role := _preview_synergy(unit.class_id, "class_id", int(merge.roster_delta))
	var ownership := "未拥有"
	if merge.result_star > 1:
		ownership = "已拥有 %d 张 · 买入即升 %d★！" % [merge.owned_copies, merge.result_star]
	elif merge.owned_copies > 0:
		ownership = "已拥有 %d 张 · 再买 %d 张升 2★" % [merge.owned_copies, merge.remaining_to_two]
	var skill := _catalog.get_skill(char_id)
	var paragraphs: PackedStringArray = unit.skill_summary.split("，", false, 1)
	if paragraphs.size() == 2 and skill.get("parameters", {}).has("skill_crit"):
		paragraphs[1] = paragraphs[1].replace("有概率", "%d%% 概率" % roundi(float(skill.parameters.skill_crit) * 100.0))
	var break_lines := paragraphs.size() == 2 and paragraphs[0].length() <= 24 and paragraphs[1].length() <= 25
	return {
		"name": unit.display_name, "faction": unit.faction_name, "class_label": unit["class_name"], "cost": int(unit.cost),
		"rarity": DISPLAY_COLORS[int(unit.cost) - 1], "stats": ENGINE.scaled_stats(unit, 1),
		"skill": unit.skill_name, "summary": ("\n" if break_lines else "，").join(paragraphs), "archetype": ARCHETYPES[skill.get("archetype", unit.skill_archetype)],
		"ownership": ownership, "merge": merge, "gold": _shop.gold, "affordable": _shop.gold >= int(unit.cost),
		"faction_preview": faction, "class_preview": role,
	}


func _preview_synergy(id: String, field: String, delta: int) -> Dictionary:
	var synergy := _catalog.get_synergy(id)
	var current := 0
	var members: Array[String] = []
	for roster in [_shop.board, _shop.bench]:
		for owned in roster:
			var row := _catalog.get_unit(owned.char_id)
			if row[field] == id:
				current += 1
				if members.size() < 4:
					members.append(row.display_name)
	var after := current + delta
	var old_tier := 0
	var active_after := 0
	var next_tier := 0
	var bonus := ""
	for tier in synergy.tiers:
		var threshold := int(tier.count)
		if current >= threshold:
			old_tier = threshold
		elif next_tier == 0:
			next_tier = threshold
		if after >= threshold:
			active_after = threshold
			bonus = _synergy_bonus(tier.combat)
	return {
		"name": synergy.name, "current": current, "after": after, "next_tier": next_tier, "delta": delta,
		"activation": active_after if active_after > old_tier else 0, "bonus": bonus,
		"lost_tier": old_tier if active_after < old_tier else 0, "active_after": active_after, "members": members,
	}


func _synergy_bonus(combat: Dictionary) -> String:
	for key in combat:
		if BONUS_LABELS.has(key):
			var rule: Array = BONUS_LABELS[key]
			return str(rule[0]) % roundi(float(combat[key]) * float(rule[1]))
	return ""


func _update_prompt() -> void:
	var index := _nearest_offer_slot()
	var use_terminal := _use_terminal(index)
	if _inspection_preview_slot >= 0 and is_ready_to_refresh() and not _daily_lineup_pending:
		index = _inspection_preview_slot
		if index >= _slots.size() or _slots[index].actor == null or _shop.offers[index].is_empty():
			index = _first_displayed_offer()
		use_terminal = false
	if _inspection_suppressed or use_terminal:
		index = -1
	if index != _inspected_slot or _inspection_dirty:
		_inspected_slot = index
		if index >= 0:
			_inspection.present(format_inspection_card(_shop.offers[index].char_id))
		else:
			_inspection.hide()

	var kind: StringName = &""
	if _notice_elapsed > 0.0:
		kind = &"notice"
	elif use_terminal and not _inspection_suppressed:
		kind = &"terminal" if is_ready_to_refresh() else &"loading"
	if kind != _prompt_kind or _inspection_dirty:
		_prompt_kind = kind
		_prompt.visible = kind != &""
		match kind:
			&"notice":
				_prompt_text.text = _notice
			&"loading":
				_prompt_text.text = "召唤商店载入失败" if _load_failed else "正在准备召唤，请稍候"
			&"terminal":
				var price := "%dG" % _shop.get_refresh_price()
				if _shop.free_refreshes > 0:
					price = "免费 %d 次" % _shop.free_refreshes
				var xp := "[F] 购买 %d EXP (%dG)" % [_shop.get_exp_purchase_amount(), _shop.get_exp_price()]
				if _shop.get_exp_to_next() == 0:
					xp = "人口已满级"
				_prompt_text.text = "[E] 刷新召唤商店 (%s)  |  %s  |  金币 %dG" % [price, xp, _shop.gold]
	_inspection_dirty = false


func _first_displayed_offer() -> int:
	for index in _slots.size():
		if _slots[index].actor != null and not _shop.offers[index].is_empty():
			return index
	return -1


func _show_notice(text: String) -> void:
	_notice = text
	_notice_elapsed = 2.4
	_inspection_dirty = true


func _show_result(result: Dictionary) -> void:
	match result.reason:
		&"not_enough_gold": _show_notice("金币不足")
		&"battle_roster_locked": _show_notice("战斗期间暂不能购买棋子")
		&"bench_full": _show_notice("备战席已满，本次购买无法合星")
		&"max_level": _show_notice("人口已满级")
		&"out_of_stock": _show_notice("当前等级的卡池已售罄")
		_: _show_notice("当前无法操作")


func _park_actor(actor: CachedActor) -> void:
	for slot: Slot in _slots:
		if slot.actor == actor:
			slot.exhibit.stop()
			break
	actor.node.hide()
	actor.node.reparent(_parking, false)
	for mesh in actor.meshes:
		mesh.transparency = 0.0
	actor.reserved = false
	_touch_actor(actor)
	_trim_parked_actors()


func _trim_parked_actors() -> void:
	var parked := 0
	for index in range(_cache.size() - 1, -1, -1):
		var actor := _cache[index]
		if actor.reserved:
			continue
		parked += 1
		if parked > PARKED_ACTOR_LIMIT:
			_cache.remove_at(index)
			actor.node.queue_free()


func _clear_slot(slot: Slot) -> void:
	if slot.actor != null:
		_park_actor(slot.actor)
	slot.actor = null
	slot.glance_yaw = 0.0
	slot.sale_elapsed = -1.0
	slot.light_volume.hide()
	slot.ring.hide()


func _install_actor(slot: Slot) -> void:
	var incoming := slot.incoming_actor
	slot.incoming_actor = null
	if incoming == null:
		if slot.sale_elapsed < 0.0:
			_clear_slot(slot)
		return
	var first_offer := slot.actor == null
	if slot.actor != incoming:
		_clear_slot(slot)
		slot.actor = incoming
		incoming.node.reparent(slot.anchor, false)
		incoming.node.show()
	slot.cost = slot.incoming_cost
	slot.ring_material.set_shader_parameter("rarity", slot.cost)
	if slot.cost >= 4:
		slot.ring_material.set_shader_parameter("gold_color", GOLD[slot.cost - 4])
	if first_offer:
		_set_display_tint(slot, DISPLAY_COLORS[slot.cost - 1])
	slot.light_volume.transparency = 0.0
	slot.ring.transparency = 0.0
	slot.light_volume.show()
	slot.ring.show()
	_update_idle(slot, IDLE_STEP)
	_set_actor_transform(slot, 1.0, 0.0)


func _step_refresh(delta: float) -> void:
	_round_elapsed += delta
	for order_index in SLOT_COUNT:
		var age := _round_elapsed - order_index * SLOT_STAGGER
		if age < 0.0:
			continue
		var slot := _slots[_refresh_order[order_index]]
		if not slot.started:
			if slot.incoming_actor != null:
				_start_light_sweep(slot)
				_start_cloud(slot, slot.incoming_cost)
			slot.started = true
		if age >= SWAP_TIME and not slot.swapped:
			_install_actor(slot)
			slot.swapped = true
			if slot.actor != null:
				slot.landing_elapsed = 0.0
				_burst(slot)
	if _round_elapsed >= SLOT_TIME + SLOT_STAGGER * (SLOT_COUNT - 1):
		_round_elapsed = -1.0


func _set_actor_transform(slot: Slot, factor: float, lift: float) -> void:
	slot.actor.node.scale = Vector3.ONE * factor
	slot.actor.node.position = Vector3.UP * (slot.actor.sole_offset * factor + lift)


func _update_idle(slot: Slot, delta: float, camera: Camera3D = null) -> void:
	if slot.actor == null:
		slot.exhibit.stop()
		return
	var index := _slots.find(slot)
	if not get_pedestal_world_position(index).is_finite():
		slot.exhibit.stop()
	elif slot.exhibit.step(delta):
		return
	var wanted := 0.0
	if slot.sale_elapsed < 0.0 and _inspected_slot >= 0 and _slots[_inspected_slot] == slot and is_instance_valid(_player):
		var target := slot.anchor.to_local(_player.global_position)
		if Vector2(target.x, target.z).length_squared() > 0.01:
			wanted = clampf(atan2(target.x, target.z), -0.24, 0.24)
	slot.glance_yaw = lerpf(slot.glance_yaw, wanted, 1.0 - exp(-delta * 5.0))
	slot.idle_elapsed += delta
	if slot.idle_elapsed < IDLE_STEP:
		return
	slot.idle_elapsed = fmod(slot.idle_elapsed, IDLE_STEP)
	if not MOTION.pose_in_view(camera, slot.anchor.global_position):
		return
	var avatar := slot.actor.node
	if avatar.get_meta("tactile_active", false):
		return
	avatar.sample_time(fmod(_idle_clock + slot.idle_phase, IDLE.length))
	if not is_zero_approx(slot.glance_yaw):
		var head: int = avatar.semantic_bones.Head
		var pose := avatar.skeleton.get_bone_global_pose(head)
		var up := avatar.skeleton.global_basis.inverse() * Vector3.UP
		avatar._set_skeleton_rotation(head, Quaternion(up.normalized(), slot.glance_yaw) * pose.basis.get_rotation_quaternion())


func _start_cloud(slot: Slot, cost: int) -> void:
	# Let a fresh puff finish spreading before starting a new one.
	if slot.cloud_elapsed < 0.14:
		return
	var blush := Color("#ef9faf").lerp(PINK[cost - 1], 0.19)
	slot.cloud_elapsed = 0.0
	slot.cloud_material.set_shader_parameter("cloud_age", 0.0)
	slot.cloud_material.set_shader_parameter("angle_offset", randf_range(0.0, TAU))
	slot.cloud_material.set_shader_parameter("shade_color", blush)
	slot.cloud.show()


func _start_light_sweep(slot: Slot) -> void:
	slot.light_from = slot.light_tint
	slot.light_to = DISPLAY_COLORS[slot.incoming_cost - 1]
	slot.light_elapsed = 0.0


func _set_display_tint(slot: Slot, tint: Color) -> void:
	slot.light_tint = tint
	slot.light_material.set_shader_parameter("light_color", tint)
	slot.ring_material.set_shader_parameter("display_color", tint)


func _burst(slot: Slot) -> void:
	var color: Color = PINK[slot.cost - 1]
	slot.ring_material.set_shader_parameter("pulse_color", color)
	slot.pulse_elapsed = 0.0
	slot.ring_material.set_shader_parameter("pulse_age", 0.0)
	slot.particle_process.color = color.lerp(Color.WHITE, 0.24)
	slot.particles.restart()
	slot.particles.emitting = true
