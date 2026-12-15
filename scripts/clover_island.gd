extends "res://scripts/cove.gd"
## Clover Island Pavilion with gentle expanded sandy beach, base limestone reefs,
## Clearwater Cove ocean/sand/grass simulation, and Lumine player controller.

const AUTOCHESS_BATTLE := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const AUTOCHESS_DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const AUTOCHESS_RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const AUTOCHESS_BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const AUTOCHESS_TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const AUTOCHESS_SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const SUMMONING_SHOP := preload("res://scripts/island/l1_summoning_shop_controller.gd")
const AUTOCHESS_RUN_STATE := preload("res://scripts/autochess/autochess_run_state.gd")
const AUTOCHESS_AI := preload("res://scripts/autochess/autochess_ai_opponent.gd")
const AUTOCHESS_CHECKPOINT := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const H_INTERACTION := preload("res://scripts/island/island_h_interaction_controller.gd")
const DAILY_SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const DAILY_INTERACTION := preload("res://scripts/island/island_daily_interaction_controller.gd")
const SPA_RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const TACTILE_INTERACTION := preload("res://scripts/island/island_tactile_interaction_controller.gd")
const AUTONOMOUS_H := preload("res://scripts/island/island_autonomous_h_controller.gd")
const SPEECH_BUBBLES := preload("res://scripts/island/island_speech_bubble_controller.gd")
const F_INTERACTION := preload("res://scripts/island/island_f_interaction_controller.gd")
const ASSISTANT_TOOLS := preload("res://scripts/ai/island_assistant_tools.gd")
const BOARD_CARRY := preload("res://scripts/island/island_board_carry_controller.gd")
const SIGNAL_MAGAZINE := preload("res://scripts/island/island_signal_magazine_controller.gd")
const SPA_CAPTURE_DIR := "D:/角色卡/自走棋/效果图/godot_preview/spa_drag"
const ENEMY_CAPTURE_DIR := "D:/角色卡/自走棋/效果图/godot_preview/enemy_arrival"
const DAILY_CAPTURE_DIR := "D:/角色卡/自走棋/效果图/godot_preview/daily_life"
const DAILY_7B_CAPTURE_DIR := "D:/角色卡/自走棋/效果图/godot_preview/daily_life_7b"
const H_CAPTURE_DIR := "D:/角色卡/自走棋/效果图/godot_preview/h_interaction"

const ISLAND_BED := "res://assets/clover_island/clover_island_bed.f32"
const ISLAND_CELLS := 512
const ISLAND_CELL := 0.20
const ISLAND_SIZE := ISLAND_CELLS * ISLAND_CELL
const ISLAND_CENTER := ISLAND_SIZE * 0.5
const GROUND_SAMPLES := ISLAND_CELLS * 2
const TERRAIN_GRID_CELLS := 256
const TERRAIN_GRID_STEP := ISLAND_SIZE / TERRAIN_GRID_CELLS
const FOOTPRINT_SURFACE_CELLS := 20
const FOOTPRINT_SURFACE_SIZE := FOOTPRINT_SURFACE_CELLS * TERRAIN_GRID_STEP
const OFFSHORE_DEPTH := 1.75
const OFFSHORE_RETURN_DEPTH := 1.55
const OFFSHORE_RETURN_DELAY := 0.65
const TREE_SHADOW_RECEIVER_LAYER := 19
const CEILING_WASH_RECEIVER_LAYER := 13
const INTERIOR_WALL_WASH_RECEIVER_LAYER := 12
const NORTHWEST_CONNECTOR_LIGHT_LAYER := 10
const REEF_SHADER := preload("res://shaders/render/limestone.gdshader")
const CEDAR_SHADER := preload("res://shaders/render/cedar_planks.gdshader")
const FURNISHING_FINISH := preload("res://shaders/render/lounge_furnishing.gdshader")
const CLEAR_GLASS := preload("res://assets/island/sunroom_glass.tres")
const ISLAND_VEGETATION := preload("res://scripts/island_vegetation.gd")
const TREE_SHADOW_CASTER := preload("res://scripts/tree_shadow_caster.gd")
const SAND_GRAINS := preload("res://scripts/characters/sand_grains.gd")
const B1_SPA := preload("res://scripts/b1_spa.gd")

var _battle_director: AUTOCHESS_BATTLE
var _checkpoint_shop: AUTOCHESS_SHOP
var _checkpoint_phase: AUTOCHESS_DAY_PHASE
var _checkpoint_board: AUTOCHESS_BOARD_VIEW
var _checkpoint_save_pending := false
var _last_auto_notice := ""
var _last_auto_notice_at := 0
var _h_interaction: H_INTERACTION
var _daily_interaction: DAILY_INTERACTION
var _spa_recovery: SPA_RECOVERY
var ground_samples: PackedFloat32Array
var footprint_surface: MeshInstance3D
var island_sand_material: ShaderMaterial
var coast_paint: Image
var pavilion_colliders: Array[Node] = []
var b1_pool_water: MeshInstance3D
var b1_spa := B1_SPA.new()
var _time_in_deep_water := 0.0

@onready var island_model: Node3D = $Landscape/IslandGeometry
@onready var vegetation: ISLAND_VEGETATION = $Landscape/Vegetation
@onready var pavilion: Node3D = $Landscape/Structures/Pavilion
@onready var hillside_token_shop = $Landscape/Structures/HillsideTokenShop
@onready var shore_spawn: Marker3D = $Landscape/Structures/ShoreSpawn
@onready var central_courtyard: Node3D = get_node_or_null("Landscape/Structures/CentralCourtyard")
@onready var sand_grains: SAND_GRAINS = $Gameplay/SandGrains


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		ground_samples = FileAccess.get_file_as_bytes(ISLAND_BED).to_float32_array()
		set_process(false)
		set_physics_process(false)
		player = PLAYER_SCENE.instantiate()
		add_child(player)
		player.set_physics_process(false)
		_escape_menu = ESCAPE_MENU.new()
		_escape_menu.name = "IslandEscapeMenu"
		add_child(_escape_menu)
		_attach_autochess()
		return
	ground_samples = FileAccess.get_file_as_bytes(ISLAND_BED).to_float32_array()
	if ground_samples.size() != GROUND_SAMPLES * GROUND_SAMPLES or island_model == null:
		push_error("Missing Blender island geometry or baked seabed.")
		get_tree().quit(1)
		return
	super._ready()
	if player != null:
		vegetation.set_grass_actor(player)
		$Landscape/Structures/SouthRainforestGarden.bind_player(player)
		_attach_autochess()
		player.respawned.connect(vegetation.reset_grass_interaction)
		player.braked.connect(_on_player_braked)
		player.water_surface = _mean_water_level
		player.actor.enable_sand_foot_contact(player)
		player.respawned.connect(player.actor.sand_foot_contact.clear_footprints)
	_update_footprint_surface()
	_build_tree_shadows()
	var lounge := preload("res://scripts/island/l1_lounge_lighting.gd").new()
	lounge.name = "LoungeLighting"
	add_child(lounge)
	lounge.install(self)


static func release_pending_springs(host: Node) -> void:
	# The VRM adapter defers parenting until idle. A scene switch can win that race.
	for controller in host.find_children("VRMSpringBoneController*", "Node", true, false):
		if controller is VRMSpringBoneController:
			var adapter = controller.spring_bone_adapter
			if adapter != null and is_instance_valid(adapter.simulation) and adapter.simulation.get_parent() == null:
				adapter.cleanup()


func _exit_tree() -> void:
	release_pending_springs(self)
	super._exit_tree()


func _on_token_transaction(operation: StringName, result: Dictionary, controller: SUMMONING_SHOP, phase: AUTOCHESS_DAY_PHASE) -> void:
	if not result.ok:
		return
	if operation == &"start_new_run" and _escape_menu.token_shop_open():
		_escape_menu.token_shop_keeper.dismiss()
	if operation == &"record_battle_outcome" and result.applied and result.won:
		var shop := controller.shop_system
		if phase.get_phase() == AUTOCHESS_DAY_PHASE.Phase.BATTLE or shop.battle_roster_locked:
			shop.token_store.award_battle_victory(shop.day)


func _sync_aroma(autonomous: AUTONOMOUS_H, controller: SUMMONING_SHOP) -> void:
	autonomous.desire.aroma_active = controller.shop_system.token_store.aroma_enabled


func _show_token_reward(_day: int, _total: int) -> void:
	_escape_menu.show_checkpoint_notice("战斗胜利 · 获得 1 枚四叶草令牌")


func _attach_autochess() -> void:
	var controller := $Landscape/Structures/SummoningShop/ShopController as SUMMONING_SHOP
	controller.bind_player(player)
	var shop := controller.shop_system
	var day_phase := AUTOCHESS_DAY_PHASE.new()
	shop.transaction_finished.connect(_on_token_transaction.bind(controller, day_phase))
	shop.token_store.token_awarded.connect(_show_token_reward)
	_escape_menu.bind_debug_console(shop.token_store)
	var flags := OS.get_cmdline_user_args()
	var fixed_waves := flags.has("--fixed-waves") or flags.has("--fixed-wave")
	for flag in flags:
		if "-preview" in flag:
			fixed_waves = true
			break
	var opponent: AUTOCHESS_AI
	var assistant_history := []
	var dialogue_history := []
	var startup := get_node_or_null("/root/DisplayStartup")
	var launch: Dictionary = startup.consume_launch() if startup != null else {"mode": ""}
	if not fixed_waves:
		opponent = AUTOCHESS_AI.new()
		if launch.mode == "new_game":
			opponent.set_difficulty(launch.difficulty)
		elif launch.mode == "load_slot" or "--autochess-continue" in flags:
			var slot: String = launch.slot if launch.mode == "load_slot" else "auto"
			var saved := AUTOCHESS_CHECKPOINT.read_slot(slot)
			var restored := AUTOCHESS_CHECKPOINT.restore_startup(saved, shop, day_phase)
			if restored != null:
				opponent = restored
				if saved.get("assistant_history") is Array:
					assistant_history = saved.assistant_history
				if saved.get("dialogue_history") is Array:
					dialogue_history = saved.dialogue_history
				if saved.get("history_trimmed", false) == true:
					_escape_menu.show_checkpoint_notice("此存档已达容量上限，部分对话记录未完整保留。")
				controller.sync_restored_offers()
			elif launch.mode == "load_slot":
				_return_to_title.call_deferred()
				return
			else:
				push_warning("Autochess continuation is unavailable; starting a fresh run.")
	controller.bind_day_phase(day_phase)
	var board_view := AUTOCHESS_BOARD_VIEW.new()
	board_view.name = "AutochessBoardView"
	central_courtyard.add_child(board_view)
	board_view.bind(shop, central_courtyard, day_phase, opponent)
	if opponent != null:
		_checkpoint_shop = shop
		_checkpoint_phase = day_phase
		_checkpoint_board = board_view
		if launch.mode != "" or DisplayServer.get_name() != "headless" or "--autochess-save" in flags or "--autochess-continue" in flags:
			shop.transaction_finished.connect(func(_operation, result):
				if result.ok:
					_queue_autochess_save())
			day_phase.phase_changed.connect(func(_previous, _next, _day): _queue_autochess_save())
			shop.token_store.changed.connect(_queue_autochess_save)
			shop.tutorial_seen.connect(func(_id): _queue_autochess_save())
			board_view.enemy_difficulty_changed.connect(_queue_autochess_save)
			if launch.mode == "new_game":
				_queue_autochess_save()
	var residents := AUTOCHESS_RESIDENTS.new()
	residents.name = "AutochessHomeResidents"
	add_child(residents)
	var daily_slots := DAILY_SLOTS.new()
	if not daily_slots.load_data():
		push_error("Could not load daily life slots")
		daily_slots = null
	residents.bind(shop, central_courtyard, board_view, day_phase, daily_slots, $Landscape/Structures/WestEntryGarden)
	controller.bind_home_residents(residents)
	if daily_slots != null:
		_daily_interaction = DAILY_INTERACTION.new()
		_daily_interaction.name = "IslandDailyInteraction"
		add_child(_daily_interaction)
		_daily_interaction.bind(player, daily_slots)
		_escape_menu.daily_interaction = _daily_interaction
		shop.transaction_finished.connect(func(operation, result):
			if result.ok and operation in [&"start_new_run", &"advance_to_next_day"]:
				_daily_interaction.interrupt())
		day_phase.phase_changed.connect(func(_previous, _next, _day_index): _daily_interaction.check_phase())
	var terminal := AUTOCHESS_TERMINAL.new()
	terminal.name = "AutochessTacticalTerminal"
	add_child(terminal)
	terminal.bind(shop, board_view, player, day_phase)
	_h_interaction = H_INTERACTION.new()
	_h_interaction.name = "IslandHInteraction"
	add_child(_h_interaction)
	_h_interaction.bind(AUTOCHESS_RUN_STATE.new(shop), day_phase, residents, player, terminal)
	_h_interaction.daily_slots = daily_slots
	var signal_mag := SIGNAL_MAGAZINE.new()
	signal_mag.name = "IslandSignalMagazine"
	add_child(signal_mag)
	terminal.open_changed.connect(func(open: bool):
		if open:
			signal_mag.cancel_all(true, true))
	_h_interaction.assignment_changed.connect(func(active: bool):
		if active:
			signal_mag.cancel_all(false, true))
	shop.transaction_finished.connect(func(operation, result):
		if result.ok and operation in [&"start_new_run", &"advance_to_next_day"]:
			signal_mag.cancel_all())
	if daily_slots != null:
		terminal.open_changed.connect(func(active):
			if active:
				_daily_interaction.interrupt())
		_h_interaction.assignment_changed.connect(func(active):
			if active:
				_daily_interaction.interrupt())
	_escape_menu.bind(player, terminal, _h_interaction)
	terminal.open_changed.connect(func(open): controller.set_inspection_suppressed(open or _h_interaction.assignment_active))
	_h_interaction.assignment_changed.connect(func(active): controller.set_inspection_suppressed(active or terminal.is_open()))

	var battle := "--battle-preview" in flags
	_battle_director = AUTOCHESS_BATTLE.new()
	_battle_director.name = "AutochessBattleDirector"
	_battle_director.preview = battle
	add_child(_battle_director)
	_battle_director.bind(shop, day_phase, residents, board_view, central_courtyard)
	terminal.bind_entry(controller.get_top_right_hud(), _escape_menu.toggle_tactics)
	_battle_director.set_top_right_hud(terminal.entry)
	_battle_director.post_battle_roster_ready.connect(func(_roster): terminal.set_open(false))
	if daily_slots != null and b1_pool_water != null:
		_spa_recovery = SPA_RECOVERY.new()
		_spa_recovery.name = "IslandPostbattleSpaRecovery"
		add_child(_spa_recovery)
		_spa_recovery.bind(shop, day_phase, residents, daily_slots, player, b1_pool_water, controller.has_world_interact_target)
		_battle_director.post_battle_roster_ready.connect(_spa_recovery.set_roster)
		_escape_menu.spa_recovery = _spa_recovery
		terminal.open_changed.connect(func(open):
			_spa_recovery.set_external_input_lock(open or _h_interaction.assignment_active))
		_h_interaction.assignment_changed.connect(func(active):
			_spa_recovery.set_external_input_lock(active or terminal.is_open()))
	var f_interact := F_INTERACTION.new()
	var mount := ESCAPE_MENU.MOUNT.new()
	mount.name = "IslandCentaurMount"
	add_child(mount)
	_escape_menu.mount = mount
	var board_carry := BOARD_CARRY.new()
	board_carry.name = "IslandBoardCarry"
	add_child(board_carry)
	board_carry.bind(shop, board_view, residents, day_phase, player, func() -> bool:
		return (mount.active() or terminal.is_open() or _h_interaction.assignment_active or _escape_menu.blocks_world_input()
			or f_interact.is_ui_open() or (is_instance_valid(_daily_interaction) and _daily_interaction.has_activity())))
	_escape_menu.board_carry = board_carry
	terminal.open_changed.connect(func(open: bool):
		if open:
			board_carry.interrupt(true, true))
	_h_interaction.assignment_changed.connect(func(active: bool):
		if active:
			board_carry.interrupt(true))

	var tactile := TACTILE_INTERACTION.new()
	tactile.name = "IslandTactileInteraction"
	add_child(tactile)
	tactile.bind(player, residents, day_phase, [residents, controller, _battle_director, _h_interaction],
		func() -> bool:
			return (mount.active() or terminal.is_open() or _h_interaction.assignment_active or _escape_menu.blocks_world_input()
				or f_interact.is_ui_open() or board_carry.is_busy() or signal_mag.is_open()))
	terminal.open_changed.connect(func(open: bool):
		if open:
			tactile.interrupt())
	_h_interaction.assignment_changed.connect(func(active: bool):
		if active:
			tactile.interrupt())

	var autonomous := AUTONOMOUS_H.new()
	autonomous.name = "IslandAutonomousH"
	add_child(autonomous)
	shop.token_store.changed.connect(_sync_aroma.bind(autonomous, controller))
	autonomous.desire.aroma_active = shop.token_store.aroma_enabled
	autonomous.bind(residents, _h_interaction, tactile, day_phase, shop, player,
		func() -> bool: return mount.active() or terminal.is_open() or _escape_menu.blocks_world_input() or f_interact.is_ui_open() or board_carry.is_busy() or signal_mag.is_open())

	var speech := SPEECH_BUBBLES.new()
	speech.name = "IslandSpeechBubbles"
	add_child(speech)

	f_interact.name = "IslandFInteraction"
	add_child(f_interact)
	f_interact.bind(player, residents, _h_interaction, autonomous, day_phase, shop,
		controller, _spa_recovery, tactile, speech,
		func() -> bool: return terminal.is_open() or _escape_menu.blocks_world_input() or board_carry.is_busy() or signal_mag.is_open(), _battle_director)
	_escape_menu.f_interaction = f_interact
	var tools := ASSISTANT_TOOLS.new()
	tools.name = "IslandAssistantTools"
	add_child(tools)
	tools.bind(f_interact, board_view)
	var restored_threads := {}
	if not assistant_history.is_empty():
		restored_threads["assistant/island_assistant"] = assistant_history
	if not dialogue_history.is_empty():
		restored_threads["dialogue/%s/cloud_api" % F_INTERACTION.DIALOGUE_SHARED_SCOPE] = dialogue_history
	if not restored_threads.is_empty():
		f_interact.llm_panel.client.restore_threads(restored_threads)
	if opponent != null and (launch.mode != "" or DisplayServer.get_name() != "headless"):
		f_interact.llm_panel.panel_closed.connect(func():
			if f_interact.llm_panel.client.route in [F_INTERACTION.LLM_CLIENT.ASSISTANT, F_INTERACTION.LLM_CLIENT.DIALOGUE]:
				_queue_autochess_save())
	controller.assistant_requested.connect(f_interact.open_assistant)
	_escape_menu.assistant_requested.connect(f_interact.open_assistant)
	_escape_menu.signal_magazine = signal_mag
	var audio := preload("res://scripts/audio/island_audio_manager.gd").new()
	audio.name = "IslandAudioManager"
	add_child(audio)
	audio.add_to_group(&"sea_glass_audio")
	audio.bind_island(player,residents,board_view,b1_pool_water,mount,shop,day_phase)
	audio.courtyard_sand = _in_courtyard_sand
	_battle_director.sound_cue.connect(audio.play_battle)
	_h_interaction.speech_performance_started.connect(audio.on_group)
	_h_interaction.speech_performance_ended.connect(audio.stop_voice)
	autonomous.speech_activity_started.connect(audio.on_solo)
	autonomous.pulse_started.connect(audio.on_solo)
	autonomous.speech_activity_ended.connect(audio.stop_voice)
	tactile.sound_contact.connect(audio.start_tactile_voice)
	tactile.sound_end.connect(audio.stop_tactile_voice)
	speech.bubble_spoken.connect(audio.play_bubble_voice)
	speech.bubbles_cleared.connect(audio.stop_bubble_voices)
	var keeper := ESCAPE_MENU.KEEPER.new()
	keeper.name = "TokenShopKeeper"
	hillside_token_shop.add_child(keeper)
	mount.bind(player, day_phase, shop.token_store, _mount_floor, func() -> bool:
		return terminal.is_open() or _escape_menu.blocks_world_input() or f_interact.is_ui_open() or _h_interaction.assignment_active \
			or board_carry.is_busy() or signal_mag.is_open() or signal_mag.has_active_task() or _h_interaction.master_service_committed() or tactile.has_contact_session() \
			or (is_instance_valid(_daily_interaction) and _daily_interaction.has_activity()))
	keeper.summon_amber = mount.recall
	keeper.bind(player, day_phase, func() -> bool:
		return (mount.active() or terminal.is_open() or _escape_menu.blocks_world_input() or _h_interaction.assignment_active
			or f_interact.is_ui_open() or board_carry.is_busy() or signal_mag.is_open()
			or (is_instance_valid(_daily_interaction) and _daily_interaction.has_activity())), shop.token_store)
	_escape_menu.token_shop_keeper = keeper
	signal_mag.bind(player, residents, _h_interaction, autonomous, day_phase, _daily_interaction, f_interact,
		func() -> bool:
			return (mount.active() or terminal.is_open() or _escape_menu.blocks_world_input() or _h_interaction.assignment_active
				or f_interact.is_ui_open() or board_carry.is_busy()),
		speech)
	tactile.resident_contact_requested.connect(signal_mag.on_tactile_requested)
	controller.f_ui_blocked = func() -> bool: return _escape_menu.token_shop_open() or f_interact.is_ui_open() or board_carry.is_busy() or signal_mag.is_open()
	_battle_director.f_ui_blocked = func() -> bool:
		return terminal.is_open() or _escape_menu.blocks_world_input() or _h_interaction.assignment_active or f_interact.is_ui_open() or signal_mag.is_open()
	signal_mag.open_changed.connect(func(open: bool):
		if open:
			tactile.interrupt()
			speech.clear_all())
	f_interact.world_modal_opening.connect(func(): signal_mag.cancel_all())
	_escape_menu.save_requested.connect(_save_from_pause)
	_escape_menu.title_requested.connect(_return_to_title)
	terminal.open_changed.connect(func(open: bool):
		if open:
			f_interact.close_interaction_ui())
	_h_interaction.assignment_changed.connect(func(active: bool):
		if active:
			f_interact.close_interaction_ui())
	f_interact.menu_open_changed.connect(func(open: bool):
		if open:
			board_carry.interrupt(true, true)
			tactile.interrupt())
	board_carry.busy_changed.connect(func(active: bool):
		controller.set_inspection_suppressed(active or terminal.is_open() or _h_interaction.assignment_active)
		if active:
			signal_mag.cancel_all(board_carry.is_picker_open(), board_carry.is_picker_open())
			tactile.interrupt()
			speech.clear_all())

	speech.bind(residents, autonomous, _h_interaction, tactile, _spa_recovery, player, day_phase, shop,
		func() -> bool:
			return (terminal.is_open() or _escape_menu.blocks_world_input() or _h_interaction.assignment_active
				or f_interact.is_ui_open() or board_carry.is_busy() or signal_mag.is_open()))
	var tips := preload("res://scripts/island/island_tutorial_tips_controller.gd").new()
	tips.name = "IslandTutorialTips"
	add_child(tips)
	tips.bind(player, shop, day_phase, residents, board_view, _daily_interaction, _h_interaction,
		_spa_recovery, keeper, func() -> bool:
			return (terminal.is_open() or _escape_menu.blocks_world_input() or _h_interaction.assignment_active
				or f_interact.is_ui_open() or board_carry.is_picker_open() or signal_mag.is_open()))
	tactile.sound_contact.connect(func(_avatar, _id): tips.complete("npc_interact_f"))
	terminal.open_changed.connect(func(open):
		if open:
			tips.complete("board_deploy"))
	f_interact.llm_panel.visibility_changed.connect(func():
		if f_interact.llm_panel.visible and f_interact.llm_panel.client.route == F_INTERACTION.LLM_CLIENT.ASSISTANT:
			tips.complete("assistant_m"))
	board_carry.unit_placed.connect(func(id: int): speech.request_interaction_line(id, "这格正合适。"))
	terminal.open_changed.connect(func(open: bool):
		if open:
			speech.clear_all())

	var daily := "--daily-preview" in flags
	var prep := "--prep-preview" in flags
	if "--enemy-arrival-preview" in flags:
		_run_enemy_arrival_preview.call_deferred(shop, day_phase, residents, board_view, terminal, controller)
	elif "--spa-drag-preview" in flags:
		_run_spa_drag_preview.call_deferred(shop, day_phase, residents, controller)
	elif "--daily-life-preview-7b" in flags:
		_run_daily_life_preview_7b.call_deferred(shop, day_phase, residents)
	elif "--daily-life-preview" in flags:
		_run_daily_life_preview.call_deferred(shop, day_phase, residents)
	elif "--h-preview" in flags:
		_run_h_preview.call_deferred(shop, controller)
	elif battle:
		if not capture_dir.is_empty():
			var target := ProjectSettings.globalize_path(capture_dir)
			if not target.is_absolute_path():
				target = ProjectSettings.globalize_path("res://").path_join(target)
			if DirAccess.make_dir_recursive_absolute(target) != OK:
				push_error("Could not create battle preview capture directory: " + target)
				get_tree().quit(1)
				return
			capture_dir = target
		_deploy_board_preview(shop, true)
		controller.sync_initial_offers()
		day_phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.BATTLE)
		if capture_dir.is_empty():
			_set_review_camera(0)
	elif "--terminal-preview" in flags:
		_deploy_daily_preview(shop)
		controller.sync_initial_offers()
		terminal.set_open(true)
		terminal.preview_hover_cell(Vector2i(5, 2))
		if capture_dir.is_empty():
			_set_review_camera(0)
	elif daily or prep:
		_deploy_daily_preview(shop)
		controller.sync_initial_offers()
		if prep:
			day_phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.BATTLE_PREP)
		if capture_dir.is_empty():
			_set_review_camera(0)
	elif "--board-preview" in flags:
		_deploy_board_preview(shop)
		controller.sync_initial_offers()
		board_view.set_inspection(Vector2i(4, 2), true)
		if capture_dir.is_empty():
			_set_review_camera(0)


func save_autochess_run(path: String = AUTOCHESS_CHECKPOINT.RUN_PATH) -> bool:
	if not is_instance_valid(_checkpoint_board):
		return false
	if path == AUTOCHESS_CHECKPOINT.RUN_PATH:
		return _save_slot("auto")
	var state := AUTOCHESS_CHECKPOINT.capture(_checkpoint_shop, _checkpoint_phase, _checkpoint_board.get_ai_opponent())
	if not state.is_empty():
		state.assistant_history = _assistant_history()
		state.dialogue_history = _dialogue_history()
	return AUTOCHESS_CHECKPOINT.write_checkpoint(state, path)


func _assistant_history() -> Array:
	var interaction := get_node_or_null("IslandFInteraction") as F_INTERACTION
	if interaction == null:
		return []
	return interaction.llm_panel.client.save_threads().get("assistant/island_assistant", [])


func _dialogue_history() -> Array:
	var interaction := get_node_or_null("IslandFInteraction") as F_INTERACTION
	if interaction == null:
		return []
	return interaction.llm_panel.client.save_threads().get("dialogue/%s/cloud_api" % F_INTERACTION.DIALOGUE_SHARED_SCOPE, [])


func _save_slot(id: String, report: Dictionary = {}) -> bool:
	return is_instance_valid(_checkpoint_board) and AUTOCHESS_CHECKPOINT.save_slot(
		id, _checkpoint_shop, _checkpoint_phase, _checkpoint_board.get_ai_opponent(),
		_assistant_history(), _dialogue_history(), report)


func _save_from_pause(id: String) -> void:
	var report := {}
	if not _save_slot(id, report):
		_escape_menu.show_status("保存失败，请检查磁盘空间")
		return
	var message := "已保存至槽位 " + id.right(1)
	if report.trimmed:
		message += "，容量不足，部分对话已裁剪"
	_escape_menu.show_status(message)


func _return_to_title() -> void:
	var report := {}
	if is_instance_valid(_checkpoint_board) and not _save_slot("auto", report):
		_escape_menu.show_status("自动保存失败，请重试")
		return
	var startup := get_node_or_null("/root/DisplayStartup")
	_escape_menu.dismiss()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var changed := get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	if changed == OK and startup != null and report.get("trimmed", false):
		startup.set_meta(&"checkpoint_history_trimmed", true)


func _queue_autochess_save() -> void:
	if _checkpoint_save_pending:
		return
	_checkpoint_save_pending = true
	_write_deferred_autochess_save.call_deferred()


func _write_deferred_autochess_save() -> void:
	_checkpoint_save_pending = false
	if not is_inside_tree():
		return
	var report := {}
	var notice := ""
	if not _save_slot("auto", report):
		push_warning("Could not save the local autochess checkpoint.")
		notice = "自动保存失败，本局进度仍在。请按 Esc 手动保存。"
	elif report.trimmed:
		notice = "自动存档容量不足，部分对话已裁剪。本局记录不受影响。"
	# Phase changes and shop transactions can trigger consecutive autosaves.
	var now := Time.get_ticks_msec()
	if not notice.is_empty() and (notice != _last_auto_notice or now - _last_auto_notice_at >= 30000):
		_escape_menu.show_checkpoint_notice(notice)
		_last_auto_notice_at = now
	_last_auto_notice = notice


func _run_enemy_arrival_preview(shop: AUTOCHESS_SHOP, phase: AUTOCHESS_DAY_PHASE,
		residents: AUTOCHESS_RESIDENTS, board: AUTOCHESS_BOARD_VIEW, terminal: AUTOCHESS_TERMINAL,
		controller: SUMMONING_SHOP) -> void:
	capture_dir = ""
	if _daily_interaction == null or DirAccess.make_dir_recursive_absolute(ENEMY_CAPTURE_DIR) != OK:
		_h_preview_error("Could not initialize enemy arrival captures")
		return
	var window := get_window()
	window.mode = Window.MODE_WINDOWED
	window.borderless = true
	window.size = Vector2i(2560, 1440)
	_deploy_board_preview(shop, true)
	controller.sync_initial_offers()
	controller.set_inspection_suppressed(true)
	player.set_physics_process(false)
	_h_preview_camera(Vector3(60.5, 8.15, 69.7), Vector3(66.15, 4.22, 65.95), 57.0)
	var wave := board.get_enemy_wave()
	var projection_count := shop.board.size() + wave.size()
	var deadline := Time.get_ticks_msec() + 18000
	while board._active.size() < projection_count:
		if Time.get_ticks_msec() >= deadline:
			_h_preview_error("The red and blue projections did not finish loading")
			return
		await get_tree().process_frame
	if shop.board.is_empty() or wave.is_empty():
		_h_preview_error("The preview needs both teams on the plan")
		return
	var plans := await _enemy_preview_frame()
	terminal.set_open(true)
	var scout: Dictionary = wave[1]
	terminal.preview_hover_cell(Vector2i(scout.x, scout.y))
	var scouting := await _enemy_preview_frame()
	if not _save_enemy_preview_pair(plans, scouting, "01-10am-red-blue-projections.png",
			1080, Rect2i(320, 185, 1920, 1070)):
		return
	terminal.set_open(false)
	phase.advance_phase(shop)
	var staff_seats := ["west_garden_sofa_01", "west_garden_sofa_03", "connector_sofa_01", "connector_railing_02"]
	for i in shop.board.size():
		var id := int(shop.board[i].instance_id)
		residents.release_daily_slot(id)
	for i in shop.board.size():
		residents.assign_daily_slot(int(shop.board[i].instance_id), staff_seats[i], true)
	var guest_ids: Array[int] = []
	for visitor in residents.get_enemy_visitors():
		guest_ids.append(int(visitor.instance_id))
	await get_tree().create_timer(0.78).timeout
	if board._arrival_pulses.is_empty():
		_h_preview_error("No crimson arrival pulses were rendered")
		return
	var pulses := await _enemy_preview_frame()
	var arrival_deadline := Time.get_ticks_msec() + 18000
	while residents.get_enemy_visitors(true).size() < guest_ids.size():
		if Time.get_ticks_msec() >= arrival_deadline:
			_h_preview_error("The guests did not finish entering through the west garden")
			return
		await get_tree().process_frame
	for id in guest_ids:
		residents.release_daily_slot(id)
	var lounge_seats := ["lounge_sofa_02", "lounge_sofa_04", "lounge_sofa_05"]
	for i in guest_ids.size():
		if not residents.assign_daily_slot(guest_ids[i], lounge_seats[i], true):
			_h_preview_error("Could not assign the 11:00 guest lounge seat")
			return
	_h_preview_camera(Vector3(66.25, 5.9, 60.65), Vector3(66.25, 4.92, 56.75), 58.0)
	if not await _wait_for_daily_preview(residents, guest_ids, false):
		return
	var lounge := await _enemy_preview_frame()
	if not _save_enemy_preview_pair(pulses, lounge, "02-11am-enemy-arrival-lounge.png",
			1080, Rect2i(540, 0, 1480, 1440)):
		return
	phase.advance_phase(shop)
	var diners: Array[int] = []
	for unit: Dictionary in shop.board:
		diners.append(int(unit.instance_id))
	diners.append_array(guest_ids)
	var chairs := ["dining_table_03", "dining_table_05", "dining_table_09", "dining_table_11",
		"dining_table_02", "dining_table_06", "dining_table_10"]
	for i in diners.size():
		if not residents.assign_daily_slot(diners[i], chairs[i], true):
			_h_preview_error("Could not stage the mixed dining party")
			return
	if not _daily_interaction.request_slot("dining_table_01", true):
		_h_preview_error("Could not stage the reserved Master chair")
		return
	_h_preview_camera(Vector3(70.78, 5.99, 78.28), Vector3(66.42, 4.85, 77.4), 63.0)
	if not await _wait_for_daily_preview(residents, diners):
		return
	while _daily_interaction._elapsed < 0.94:
		await get_tree().process_frame
	if await _save_h_preview(ENEMY_CAPTURE_DIR, "03-12pm-mixed-dining.png", "Enemy arrival"):
		get_tree().quit(0)


func _enemy_preview_frame() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _save_enemy_preview_pair(left: Image, right: Image, filename: String, split: int, right_crop: Rect2i) -> bool:
	if left == null or right == null or left.get_size() != Vector2i(2560, 1440) or right.get_size() != left.get_size():
		_h_preview_error("The arrival preview requires two native 2560×1440 frames")
		return false
	left.convert(Image.FORMAT_RGBA8)
	right.convert(Image.FORMAT_RGBA8)
	var photo := Image.create_empty(2560, 1440, false, Image.FORMAT_RGBA8)
	photo.fill(Color("#111b29"))
	photo.blit_rect(left, Rect2i((2560 - split) / 2, 0, split, 1440), Vector2i.ZERO)
	var tile := right.get_region(right_crop)
	if tile.get_width() != 2560 - split:
		var height := roundi(float(tile.get_height()) * float(2560 - split) / tile.get_width())
		tile.resize(2560 - split, height, Image.INTERPOLATE_LANCZOS)
	photo.blit_rect(tile, Rect2i(Vector2i.ZERO, tile.get_size()), Vector2i(split, (1440 - tile.get_height()) / 2))
	var path := ENEMY_CAPTURE_DIR.path_join(filename)
	if photo.save_png(path) != OK:
		_h_preview_error("Could not write native arrival preview " + path)
		return false
	print("Enemy arrival capture ", path, " ", photo.get_size())
	return true


func _run_spa_drag_preview(shop: AUTOCHESS_SHOP, phase: AUTOCHESS_DAY_PHASE,
		residents: AUTOCHESS_RESIDENTS, controller: SUMMONING_SHOP) -> void:
	capture_dir = ""
	if _spa_recovery == null or DirAccess.make_dir_recursive_absolute(SPA_CAPTURE_DIR) != OK:
		_h_preview_error("Could not initialize SPA drag preview")
		return
	if not shop.start_new_run(140).ok or not shop.buy_offer(0).ok or not shop.buy_offer(1).ok:
		_h_preview_error("Could not stage owned preview operators")
		return
	controller.set_inspection_suppressed(true)
	controller.sync_initial_offers()
	var fallen: Dictionary = shop.bench[0]
	var survivor: Dictionary = shop.bench[1]
	var fallen_id := int(fallen.instance_id)
	var survivor_id := int(survivor.instance_id)
	var actors_ready_by := Time.get_ticks_msec() + 15000
	while residents.get_battle_actor(survivor_id).is_empty():
		if Time.get_ticks_msec() > actors_ready_by:
			_h_preview_error("Could not load the allied haul actor")
			return
		await get_tree().process_frame
	player.global_position = Vector3(57.9, 4.02, 62.5)
	player.velocity = Vector3.ZERO
	player.camera_pivot.rotation.y = PI
	player.visual.rotation.y = 0.0
	player.automation_enabled = true
	player.test_move = Vector2.ZERO
	residents.update_battle_position(survivor_id, Vector3(57.05, 4.0, 64.4))
	var roster := {
		"fallen_allies": [_spa_preview_operator(shop, fallen_id, fallen.char_id, Vector3(57.96, 4.0, 61.57))],
		"fallen_enemies": [
			_spa_preview_operator(shop, -1, "noelle", Vector3(57.05, 4.0, 63.35)),
			_spa_preview_operator(shop, -2, "layla", Vector3(56.55, 4.0, 66.15)),
		],
		"surviving_allies": [survivor_id],
		"surviving_enemies": [_spa_preview_operator(shop, -3, "barbara", Vector3(56.48, 4.0, 67.1))],
	}
	_spa_recovery.set_roster(roster)
	phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.POST_BATTLE_REST)
	_h_preview_camera(Vector3(58.1, 5.95, 60.3), Vector3(56.9, 4.47, 64.35), 57.0)
	await get_tree().create_timer(0.45).timeout
	if not _spa_recovery.bodies.has(fallen_id):
		_h_preview_error("The preview ally ragdoll could not be prepared")
		return
	var corpse := _spa_recovery.bodies[fallen_id].model
	var ankle := corpse.bone_world_position("LeftFoot")
	var ray_start := ankle + Vector3.UP * 1.05
	_spa_recovery.update_aim(player.global_position, ray_start, Vector3.DOWN)
	if not _spa_recovery.press_interact() or _spa_recovery.master_body != fallen_id:
		_h_preview_error("Master could not take hold of the preview ragdoll")
		return
	player.test_move = Vector2(0.0, -0.32)
	for i in 300:
		await get_tree().physics_frame
		if i >= 80:
			player.test_move = Vector2.ZERO
		if i >= 48 and _spa_recovery.haulers.values().all(
				func(hauler): return hauler.state == SPA_RECOVERY.HaulState.DRAG_TO_SPA):
			break
	if not _spa_recovery.haulers.values().all(
			func(hauler): return hauler.state == SPA_RECOVERY.HaulState.DRAG_TO_SPA):
		_h_preview_error("Both NPCs must be hauling for the corridor capture")
		return
	if not await _save_h_preview(SPA_CAPTURE_DIR, "01-postbattle-drag-corridor.png", "SPA"):
		return
	_spa_recovery.release_master()
	player.test_move = Vector2.ZERO
	player.visual.hide()
	_h_preview_camera(Vector3(62.35, 2.55, 79.6), Vector3(63.55, 0.23, 76.65), 60.0)
	var wait_until := Time.get_ticks_msec() + 110000
	while _spa_recovery._effects.get_child_count() == 0 and Time.get_ticks_msec() < wait_until:
		await get_tree().process_frame
	if _spa_recovery._effects.get_child_count() == 0:
		_h_preview_error("No physical pool delivery reached recovery")
		return
	await get_tree().create_timer(0.33).timeout
	if not await _save_h_preview(SPA_CAPTURE_DIR, "02-drop-into-b1-spa.png", "SPA"):
		return
	while (not _spa_recovery.bodies.is_empty() or not residents.get_daily_slot(fallen_id).begins_with("spa_submerged_seat_")
			or _spa_recovery.haulers.values().any(func(hauler): return hauler.seat_token == 0)):
		if Time.get_ticks_msec() >= wait_until:
			_h_preview_error("The preview party did not finish its SPA recovery")
			return
		await get_tree().process_frame
	if _spa_recovery.haulers.size() < 2:
		_h_preview_error("The preview requires two enemy aftercare actors")
		return
	_h_preview_camera(Vector3(65.5, 1.9, 80.12), Vector3(65.5, 0.44, 76.95), 51.0)
	await get_tree().create_timer(0.40).timeout
	if await _save_h_preview(SPA_CAPTURE_DIR, "03-b1-spa-aftercare.png", "SPA"):
		get_tree().quit(0)


func _spa_preview_operator(shop: AUTOCHESS_SHOP, id: int, char_id: String, point: Vector3) -> Dictionary:
	return {"instance_id" if id > 0 else "enemy_id": id, "char_id": char_id,
		"vrm_path": shop.get_unit_config(char_id).vrm_path, "position": point, "yaw": 0.0}


func _run_daily_life_preview(shop: AUTOCHESS_SHOP, phase: AUTOCHESS_DAY_PHASE, residents: AUTOCHESS_RESIDENTS) -> void:
	capture_dir = ""
	if _daily_interaction == null or DirAccess.make_dir_recursive_absolute(DAILY_CAPTURE_DIR) != OK:
		_h_preview_error("Could not initialize daily life preview")
		return
	var window := get_window()
	window.mode = Window.MODE_WINDOWED
	window.borderless = true
	window.size = Vector2i(2560, 1440)
	shop.start_new_run(140)
	shop.gold = 40
	for i in 4:
		if not shop.buy_offer(i).ok:
			_h_preview_error("Could not stage daily life actors")
			return
	phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.NOON_ACTIVITY)
	var ids: Array[int] = []
	for unit in shop.bench:
		ids.append(int(unit.instance_id))
	var chairs := ["dining_table_04", "dining_table_05", "dining_table_10", "dining_table_11"]
	for i in ids.size():
		if not residents.assign_daily_slot(ids[i], chairs[i], true):
			_h_preview_error("Could not assign dining chair " + chairs[i])
			return
	_daily_interaction.request_slot("dining_table_06", true)
	_h_preview_camera(Vector3(70.78, 5.99, 78.28), Vector3(66.88, 4.86, 77.46), 58.0)
	if not await _wait_for_daily_preview(residents, ids):
		return
	while _daily_interaction._elapsed < 0.94:
		await get_tree().process_frame
	if not await _save_h_preview(DAILY_CAPTURE_DIR, "01-noon-dining-party.png", "Daily life"):
		return
	phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.BATTLE_PREP)
	_daily_interaction.interrupt()
	for i in 25:
		await get_tree().process_frame
	var seated_ids: Array[int] = [ids[0], ids[1]]
	for i in seated_ids.size():
		var old_slot := residents.get_daily_slot(seated_ids[i])
		if not old_slot.is_empty():
			residents.release_daily_slot(seated_ids[i])
		if not residents.assign_daily_slot(seated_ids[i], "spectator_sofa_%02d" % (i + 1), true):
			_h_preview_error("Could not assign spectator sofa")
			return
	_daily_interaction.request_slot("spectator_sofa_03", true)
	_h_preview_camera(Vector3(73.47, 9.85, 69.47), Vector3(75.15, 8.83, 67.16), 56.0)
	if not await _wait_for_daily_preview(residents, seated_ids):
		return
	if await _save_h_preview(DAILY_CAPTURE_DIR, "02-lounge-and-spectator.png", "Daily life"):
		get_tree().quit(0)


func _run_daily_life_preview_7b(shop: AUTOCHESS_SHOP, phase: AUTOCHESS_DAY_PHASE, residents: AUTOCHESS_RESIDENTS) -> void:
	capture_dir = ""
	if _daily_interaction == null or DirAccess.make_dir_recursive_absolute(DAILY_7B_CAPTURE_DIR) != OK:
		_h_preview_error("Could not initialize daily life 07B preview")
		return
	var window := get_window()
	window.mode = Window.MODE_WINDOWED
	window.borderless = true
	window.size = Vector2i(2560, 1440)
	shop.start_new_run(140)
	shop.gold = 40
	var ids: Array[int] = []
	for i in 3:
		if not shop.buy_offer(i).ok:
			_h_preview_error("Could not buy daily life 07B preview residents")
			return
	for unit in shop.bench:
		ids.append(int(unit.instance_id))
	if ids.size() != 3:
		_h_preview_error("Daily life 07B needs three distinct residents")
		return
	phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.BATTLE_PREP)
	if not await _stage_daily_7b(residents, ids, "spectator_sofa_03", ["spectator_sofa_01", "spectator_sofa_02"],
			Vector3(73.47, 9.85, 69.47), Vector3(75.15, 8.83, 67.16), 56.0):
		return
	if not await _save_h_preview(DAILY_7B_CAPTURE_DIR, "01-l2-spectator-sofa-fixed.png", "Daily life 07B"):
		return
	phase.set_phase(AUTOCHESS_DAY_PHASE.Phase.POST_BATTLE_REST)
	if not await _stage_daily_7b(residents, ids, "l2_suite_03_bed_01",
			["l2_suite_03_bed_02", "l2_suite_03_sofa_01", "l2_suite_03_sofa_02"],
			Vector3(56.36, 9.98, 64.08), Vector3(54.7, 8.45, 63.14), 70.0):
		return
	if not await _save_h_preview(DAILY_7B_CAPTURE_DIR, "02-l2-suite-bed-and-sofa.png", "Daily life 07B"):
		return
	if not await _stage_daily_7b(residents, ids, "spa_submerged_seat_03",
			["spa_submerged_seat_02", "spa_submerged_seat_04", "spa_soak_03"],
			Vector3(66.2, 2.72, 80.05), Vector3(66.25, 0.27, 77.34), 61.0):
		return
	var spa := await _daily_7b_pool_frame()
	if spa == null:
		_h_preview_error("Could not capture the B1 SPA")
		return
	if not await _stage_daily_7b(residents, ids, "round_pool_soak_03",
			["round_pool_soak_01", "round_pool_soak_02"],
			Vector3(78.83, 10.05, 64.65), Vector3(76.93, 8.43, 61.43), 59.0):
		return
	var pool := await _daily_7b_pool_frame()
	if pool == null:
		_h_preview_error("Could not capture the L2 round pool")
		return
	var crop := Rect2i(640, 0, 1280, 1440)
	spa.convert(Image.FORMAT_RGBA8)
	pool.convert(Image.FORMAT_RGBA8)
	var photo := Image.create_empty(2560, 1440, false, Image.FORMAT_RGBA8)
	photo.blit_rect(spa, crop, Vector2i.ZERO)
	photo.blit_rect(pool, crop, Vector2i(1280, 0))
	var path := DAILY_7B_CAPTURE_DIR.path_join("03-pools-soak.png")
	if photo.save_png(path) != OK:
		_h_preview_error("Could not write " + path)
		return
	print("Daily life 07B capture ", path, " ", photo.get_size())
	get_tree().quit(0)


func _stage_daily_7b(residents: AUTOCHESS_RESIDENTS, ids: Array[int], player_slot: String,
		resident_slots: Array[String], camera_position: Vector3, target: Vector3, fov: float) -> bool:
	_daily_interaction.interrupt()
	for id in ids:
		residents.release_daily_slot(id)
	if not _daily_interaction.request_slot(player_slot, true):
		_h_preview_error("Could not stage Master in " + player_slot)
		return false
	var visible: Array[int] = []
	for i in resident_slots.size():
		if not residents.assign_daily_slot(ids[i], resident_slots[i], true):
			_h_preview_error("Could not stage resident in " + resident_slots[i])
			return false
		visible.append(ids[i])
	_h_preview_camera(camera_position, target, fov)
	return await _wait_for_daily_preview(residents, visible)


func _daily_7b_pool_frame() -> Image:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	return image if image != null and image.get_size() == Vector2i(2560, 1440) else null


func _wait_for_daily_preview(residents: AUTOCHESS_RESIDENTS, ids: Array[int], wait_for_master := true) -> bool:
	for frame in 480:
		await get_tree().process_frame
		var ready := ids.all(func(id): return (
			residents.get_resident_state(id) == AUTOCHESS_RESIDENTS.ResidentState.DAILY_OCCUPY
			and not residents.get_battle_actor(id).is_empty()
		))
		if ready and (not wait_for_master or _daily_interaction.state == DAILY_INTERACTION.State.OCCUPY):
			for extra in 18:
				await get_tree().process_frame
			return true
	_h_preview_error("Daily preview cast did not reach its slots")
	return false


func _run_h_preview(shop: AUTOCHESS_SHOP, controller: SUMMONING_SHOP) -> void:
	var output := ProjectSettings.globalize_path(capture_dir) if not capture_dir.is_empty() else H_CAPTURE_DIR
	capture_dir = ""
	if not output.is_absolute_path():
		output = ProjectSettings.globalize_path("res://").path_join(output)
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		_h_preview_error("Could not create capture directory " + output)
		return
	var window := get_window()
	if window.size != Vector2i(2560, 1440):
		window.mode = Window.MODE_WINDOWED
		window.borderless = true
		window.size = Vector2i(2560, 1440)

	_deploy_daily_preview(shop)
	controller.sync_initial_offers()
	if shop.bench.size() + shop.board.size() != 4:
		_h_preview_error("Could not purchase four representative operators")
		return
	var shots := [
		{"anchor": "l1_seaview_railing", "animation": "kk_fence_back_all", "file": "02-h-railing-live.png",
			"camera": Vector3(71.75, 5.56, 78.47), "target": Vector3(73.34, 4.84, 77.10), "fov": 49.0},
		{"anchor": "l2_terrace_sofa", "animation": "kk_isu_taimen_all", "file": "03-h-sofa-live.png",
			"camera": Vector3(74.28, 9.78, 69.82), "target": Vector3(75.15, 8.87, 67.42), "fov": 48.0},
		{"anchor": "l1_dining_table", "animation": "kk_tsukue_back_all", "file": "04-h-table-live.png",
			"camera": Vector3(70.48, 5.71, 78.30), "target": Vector3(69.15, 4.83, 77.34), "fov": 60.0},
	]
	for i in 16:
		await get_tree().process_frame
	for i in shots.size():
		var shot: Dictionary = shots[i]
		if not _h_interaction.set_assignment_mode(true) or not _h_interaction.open_selector(shot.anchor) \
			or not _h_interaction.select_animation(shot.animation):
			_h_preview_error("Could not open preview anchor " + str(shot.anchor))
			return
		_h_interaction.preview_highlight(shot.anchor)
		if i == 0:
			_h_preview_camera(Vector3(71.75, 5.62, 78.47), Vector3(73.53, 4.94, 77.42), 49.0)
			for j in 8:
				await get_tree().process_frame
			if not await _save_h_preview(output, "01-h-selector-master.png"):
				return
		var cast := _h_interaction.get_selected_slots()
		var master_slot := int(_h_interaction.catalog.get_animation_profile(shot.animation).default_master_slot)
		for option in _h_interaction.get_cast_options(shot.anchor):
			if option.available and option.char_id == "shenhe":
				cast[1 - master_slot] = option.instance_id
				break
		var result := _h_interaction.start_performance(shot.anchor, shot.animation, cast)
		if not result.ok:
			_h_preview_error("Could not play preview " + str(shot.anchor) + ": " + str(result.reason))
			return
		_h_preview_camera(shot.camera, shot.target, shot.fov)
		for j in 24:
			await get_tree().process_frame
		var group := _h_interaction.get_performance_root(shot.anchor)
		if group == null or not group.visible or player.visual.visible:
			_h_preview_error("The preview cast or Master visibility is incorrect")
			return
		if not await _save_h_preview(output, shot.file):
			return
		_h_interaction.stop_performance(shot.anchor)
		await get_tree().process_frame
		if not player.visual.visible:
			_h_preview_error("Master was not restored after playback")
			return
	get_tree().quit(0)


func _h_preview_camera(location: Vector3, target: Vector3, fov: float) -> void:
	if not is_instance_valid(review_camera):
		review_camera = Camera3D.new()
		add_child(review_camera)
	review_camera.global_position = location
	review_camera.look_at(target)
	review_camera.fov = fov
	review_camera.make_current()


func _save_h_preview(output: String, filename: String, label := "H") -> bool:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := output.path_join(filename)
	if image == null or image.get_size() != Vector2i(2560, 1440) or image.save_png(path) != OK:
		_h_preview_error("Could not write native 2560×1440 capture " + path)
		return false
	print(label, " capture ", path, " ", image.get_size())
	return true


func _h_preview_error(message: String) -> void:
	push_error(message)
	get_tree().quit(1)


func _deploy_daily_preview(shop: AUTOCHESS_SHOP) -> void:
	if not shop.start_new_run(140).ok:
		return
	for i in range(4):
		if not shop.buy_offer(i).ok:
			return
	for cell in [Vector2i(3, 1), Vector2i(5, 2), Vector2i(7, 1)]:
		if shop.bench.is_empty():
			return
		shop.deploy_from_bench(0, cell.x, cell.y)


func _deploy_board_preview(shop: AUTOCHESS_SHOP, forward := false) -> void:
	# This battle seed opens with a bow, cannon, shield and healer.
	var preview_seed := 148 if forward else 140
	if not shop.start_new_run(preview_seed).ok or not shop.buy_exp().ok:
		return
	var cells := [Vector2i(2, 1), Vector2i(4, 2), Vector2i(6, 2), Vector2i(7, 1)]
	if forward:
		cells = [Vector2i(2, 3), Vector2i(4, 4), Vector2i(6, 4), Vector2i(7, 3)]
	for i in shop.offers.size():
		if shop.board.size() == cells.size():
			break
		if not shop.buy_offer(i).ok or shop.bench.is_empty():
			continue
		var cell: Vector2i = cells[shop.board.size()]
		shop.deploy_from_bench(shop.bench.size() - 1, cell.x, cell.y)


func _build_lighting() -> void:
	super._build_lighting()
	for path in [^"Landscape/Structures/Pavilion/02_TeakDeck", ^"Landscape/Structures/PublicLounge/Joinery/Ceiling_Teak_Slats"]:
		var wood := get_node_or_null(path) as MeshInstance3D
		if wood != null:
			wood.set_layer_mask_value(CEILING_WASH_RECEIVER_LAYER, true)
	for path in [^"01_WhiteShell", ^"11_Partitions"]:
		var wall := pavilion.get_node_or_null(path) as MeshInstance3D
		if wall != null:
			wall.set_layer_mask_value(INTERIOR_WALL_WASH_RECEIVER_LAYER, true)
			wall.set_layer_mask_value(NORTHWEST_CONNECTOR_LIGHT_LAYER, true)
	for detail: MeshInstance3D in $Landscape/Structures/NorthwestViewingConnector/Details.find_children("*", "MeshInstance3D", true, false):
		detail.set_layer_mask_value(NORTHWEST_CONNECTOR_LIGHT_LAYER, true)
	var lighting := _scene_section("Lighting")
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	sun.light_energy = 0.85
	sun.shadow_opacity = 0.33
	sun.shadow_blur = 1.7
	sun.directional_shadow_max_distance = 78.0

	var world_light := lighting.get_node("WorldEnvironment") as WorldEnvironment
	var environment := world_light.environment
	var sky_material := environment.sky.sky_material as ShaderMaterial
	sky_material.set_shader_parameter("mirror_below_horizon", true)
	environment.ambient_light_color = Color("#e0ebfb")
	environment.ambient_light_energy = 0.66
	environment.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
	environment.tonemap_exposure = 1.10
	environment.tonemap_white = 1.16
	environment.adjustment_color_correction = _make_daylight_grade()
	environment.adjustment_enabled = environment.adjustment_color_correction != null
	environment.ssao_enabled = true
	environment.ssao_radius = 0.4
	environment.ssao_intensity = 0.55


func _make_daylight_grade() -> ImageTexture3D:
	const SIZE := 33
	const SRGB_LUMA := Vector3(0.2126, 0.7152, 0.0722)
	var slices: Array[Image] = []
	for b in SIZE:
		var slice := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for g in SIZE:
			for r in SIZE:
				var rgb := Vector3(r, g, b) / float(SIZE - 1)
				var luma := rgb.dot(SRGB_LUMA)
				var lift := 0.075 * smoothstep(0.0, 0.18, luma) * (1.0 - smoothstep(0.28, 0.84, luma))
				# Raise the channels together, with a ceiling at the brightest channel.
				var peak := maxf(rgb.x, maxf(rgb.y, rgb.z))
				var gain := minf(1.0 + lift / maxf(luma, 0.001), 1.0 / maxf(peak, 0.001))
				var graded := rgb * gain
				slice.set_pixel(r, g, Color(graded.x, graded.y, graded.z))
		slices.append(slice)
	var lut := ImageTexture3D.new()
	if lut.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, slices) != OK:
		return null
	return lut


func _build_tree_shadows() -> void:
	if footprint_surface == null:
		return
	for receiver: GeometryInstance3D in $Landscape.find_children("*", "GeometryInstance3D", true, false):
		receiver.set_layer_mask_value(TREE_SHADOW_RECEIVER_LAYER, true)

	var lighting := _scene_section("Lighting")
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	# The two contributions cancel except where a tree blocks the positive light.
	var tree_light := sun.duplicate() as DirectionalLight3D
	tree_light.name = "TreeShadowLight"
	tree_light.light_energy = sun.light_energy * (1.0 - sun.shadow_opacity)
	tree_light.light_cull_mask = 1 << (TREE_SHADOW_RECEIVER_LAYER - 1)
	tree_light.shadow_caster_mask = 1 << (TREE_SHADOW_CASTER.LAYER - 1)
	tree_light.shadow_opacity = 1.0
	tree_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	tree_light.light_bake_mode = Light3D.BAKE_DISABLED
	tree_light.light_volumetric_fog_energy = 0.0

	var tree_light_balance := tree_light.duplicate() as DirectionalLight3D
	tree_light_balance.name = "TreeShadowBalance"
	tree_light_balance.shadow_enabled = false
	tree_light_balance.light_negative = true
	lighting.add_child(tree_light)
	lighting.add_child(tree_light_balance)


func _setup_simulation() -> void:
	simulation = BeachSim.new()
	simulation.nw = ISLAND_CELLS
	simulation.dxw = ISLAND_CELL
	simulation.dt = 0.005
	simulation.max_substeps = 8
	simulation.offshore_depth = OFFSHORE_DEPTH
	simulation.relax_cells = 56
	simulation.flags = BeachSim.FLAG_SEA | BeachSim.FLAG_INFILTRATION | BeachSim.FLAG_OPEN_OCEAN
	simulation.thermal_iterations = 0
	simulation.swash_wetness_time = 2.8
	simulation.foam_particle_rate = 4.25
	simulation.footprint_subdivisions = 8
	simulation.waves = _incident_waves()

	var sand := PackedFloat32Array()
	sand.resize(ground_samples.size() * 4)
	for i in ground_samples.size():
		var height := ground_samples[i]
		var texel := i * 4
		sand[texel] = height
		sand[texel + 1] = 1.0 if height < 0.0 else clampf(1.0 - height / 0.45, 0.0, 1.0) * 0.9
		sand[texel + 2] = 0.9 if height < 0.1 else 0.6
	simulation.setup(sand, 0.0)


func _incident_waves() -> Array[Vector4]:
	var args := OS.get_cmdline_user_args()
	if "--island-still" in args:
		return []
	if "--island-single-wave" in args:
		return [Vector4(0.13, 4.6, 0.25, 0.64)]
	return [
		Vector4(0.13, 4.8, 0.25, 0.16),
		Vector4(0.083, 4.2, 2.05, PI + 0.29),
		Vector4(0.075, 3.6, 3.41, -1.44),
		Vector4(0.055, 5.7, 1.21, 1.24),
	]


func _configure_water_material() -> void:
	shore_water.render_priority = -1
	var shader_waves := PackedVector4Array(simulation.waves)
	shader_waves.resize(4)
	shore_water.set_shader_parameter("waves", shader_waves)
	shore_water.set_shader_parameter("use_common_bed", true)
	shore_water.set_shader_parameter("draw_waterline", false)
	shore_water.set_shader_parameter("ocean_blend_width", 4.4)
	shore_water.set_shader_parameter("offshore_shimmer", 0.28)
	shore_water.set_shader_parameter("water_contact_gain", 1.9)
	shore_water.set_shader_parameter("sky_panorama", SKY_PANORAMA)
	shore_water.set_shader_parameter("sky_yaw", SKY_YAW)
	shore_water.set_shader_parameter("sky_panorama_strength", 0.23)
	shore_water.set_shader_parameter("mirror_far_ocean", true)
	b1_pool_water = b1_spa.configure(pavilion, shore_water)


func _build_ground(sand: ShaderMaterial, _sand_palette: Dictionary) -> void:
	sand.set_shader_parameter("use_mesh_height", true)
	sand.set_shader_parameter("island_grass", true)
	sand.set_shader_parameter("sand_color_bands", false)
	sand.set_shader_parameter("sand_ripple_strength", 0.0)
	sand.set_shader_parameter("sand_wet_color_strength", 0.58)
	sand.set_shader_parameter("swash_wetness_tex", simulation.swash_wetness_tex)
	sand.set_shader_parameter("swash_wetness_strength", 0.20)
	sand.set_shader_parameter("ivory_sand_color", preload("res://assets/environment/beach_sand/ivory_shore/ivory_sand_col.png"))
	sand.set_shader_parameter("ivory_grain_normal", preload("res://assets/environment/beach_sand/ivory_shore/ivory_grain_nor.png"))
	sand.set_shader_parameter("shore_ripples_normal", preload("res://assets/environment/beach_sand/ivory_shore/shore_ripples_nor.png"))
	sand.set_shader_parameter("shore_relief_roughness", preload("res://assets/environment/beach_sand/ivory_shore/shore_relief_roughness.png"))
	sand.set_shader_parameter("ivory_sand_color_gain", Vector3(0.90, 1.105, 1.42))
	sand.set_shader_parameter("ivory_shore_warmth", 1.0)
	sand.set_shader_parameter("ivory_shore_region", Vector4(48.0, 56.0, 26.0, 26.0))
	sand.set_shader_parameter("ivory_shore_amount", 1.0)

	var reef_material := _material(REEF_SHADER, {
		"caustic_tex": simulation.caustic_tex,
		"water_tex": simulation.water_tex,
		"water_domain": ISLAND_SIZE,
		"dynamic_water": true,
	})
	for mesh: MeshInstance3D in island_model.find_children("*", "MeshInstance3D", true, false):
		if mesh.name == &"IslandTerrain":
			hillside_token_shop.cut_terrain_mesh(mesh)
		mesh.create_trimesh_collision()
		if mesh.name == &"IslandTerrain":
			mesh.material_override = sand
			_build_footprint_surface(mesh, sand)
		elif str(mesh.name).begins_with("Reef_"):
			mesh.material_override = reef_material

	_setup_pavilion_materials_and_collision(reef_material)


func _setup_pavilion_materials_and_collision(reef_material: ShaderMaterial) -> void:
	if pavilion == null:
		return
	var mat_shell := StandardMaterial3D.new()
	mat_shell.albedo_color = Color(0.95, 0.95, 0.94)
	mat_shell.roughness = 0.28

	var mat_cedar := _material(CEDAR_SHADER, {
		"plank_albedo": preload("res://assets/clover_island/cedar_planks_albedo.png"),
		"plank_normal": preload("res://assets/clover_island/cedar_planks_normal.png"),
		"plank_color_gain": Vector3(1.34, 1.13, 0.76),
	})
	var mat_bridge := mat_cedar.duplicate() as ShaderMaterial
	mat_bridge.set_shader_parameter("bridge_boards", true)

	var mat_plaster := StandardMaterial3D.new()
	mat_plaster.albedo_color = Color(0.86, 0.82, 0.77)
	mat_plaster.roughness = 0.55

	var mat_stone := StandardMaterial3D.new()
	mat_stone.albedo_color = Color(0.90, 0.86, 0.79)
	mat_stone.roughness = 0.56

	var mat_turf := StandardMaterial3D.new()
	mat_turf.albedo_color = Color(0.28, 0.48, 0.18)
	mat_turf.roughness = 0.85

	var mat_pool := StandardMaterial3D.new()
	mat_pool.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_pool.albedo_color = Color(0.08, 0.68, 0.76, 0.62)
	mat_pool.roughness = 0.06

	var mat_glass := CLEAR_GLASS.duplicate()
	mat_glass.set_shader_parameter("local_reflection_weight", 0.0)
	var mat_framed_glass := mat_glass.duplicate() as ShaderMaterial
	mat_framed_glass.set_shader_parameter("face_reflectance", 0.09)
	var mat_b1_reef := reef_material.duplicate() as ShaderMaterial
	mat_b1_reef.set_shader_parameter("natural_bedding", 0.74)
	var reef_center := pavilion.to_global(B1_SPA.CENTER)
	mat_b1_reef.set_shader_parameter("bedding_center", Vector2(reef_center.x, reef_center.z))

	var mat_arch_glass := mat_glass.duplicate() as ShaderMaterial
	mat_arch_glass.set_shader_parameter("face_reflectance", 0.14)

	var mat_spiral_brass := StandardMaterial3D.new()
	mat_spiral_brass.albedo_color = Color(0.76, 0.65, 0.44)
	mat_spiral_brass.metallic = 0.86
	mat_spiral_brass.roughness = 0.28

	var mat_spiral_railing := StandardMaterial3D.new()
	mat_spiral_railing.albedo_color = Color("#8EB4CF")
	mat_spiral_railing.metallic = 0.0
	mat_spiral_railing.roughness = 0.4

	var mat_spiral_led := StandardMaterial3D.new()
	mat_spiral_led.albedo_color = Color(1.0, 0.62, 0.18)
	mat_spiral_led.emission_enabled = true
	mat_spiral_led.emission = Color(1.0, 0.45, 0.08)
	mat_spiral_led.emission_energy_multiplier = 2.6

	var mat_sea_bar_led := mat_spiral_led.duplicate() as StandardMaterial3D
	mat_sea_bar_led.albedo_color = Color(1.0, 0.78, 0.52)
	mat_sea_bar_led.emission = Color(1.0, 0.64, 0.33)
	mat_sea_bar_led.emission_energy_multiplier = 1.15

	var furnishing_finishes: Dictionary[String, ShaderMaterial] = {}
	pavilion_colliders.clear()
	for mesh: MeshInstance3D in pavilion.find_children("*", "MeshInstance3D", true, false):
		var mname := str(mesh.name)
		if mname.contains("03_Glass") or mname.contains("Spiral_Bridge_GlassRailing"):
			mesh.material_override = mat_glass if mname.contains("Pods") else mat_framed_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname.contains("Spiral_GlassBridge_Deck"):
			mesh.material_override = mat_arch_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.contains("Spiral_Bridge_BrassStructure"):
			mesh.material_override = mat_spiral_railing
			continue
		elif mname.contains("Spiral_Column_Decor") or mname.contains("L2_East_Sofa_Trim") or mname.contains("L2_East_SeaBar_Brass"):
			mesh.material_override = mat_spiral_brass
			continue
		elif mname.contains("Spiral_Outer_Stringer") or mname.contains("L2_East_Grandstand_White"):
			mesh.material_override = mat_shell
			continue
		elif mname.contains("L2_East_Grandstand_Wood"):
			mesh.material_override = mat_cedar
			continue
		elif mname.contains("Spiral_Warm_LEDs") or mname.contains("L2_East_Grandstand_LED") or mname.contains("L2_East_Pool_LED") or mname == "L2_East_SeaBar_LED":
			mesh.material_override = mat_sea_bar_led if mname == "L2_East_SeaBar_LED" else mat_spiral_led
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.contains("L2_East_Pool_Water"):
			mesh.material_override = mat_pool
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.contains("L2_East_Pool_Shell") or mname.contains("L2_East_SeaBar_White"):
			mesh.material_override = mat_shell
		elif mname == "L2_East_Sofa_BackLED":
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname.begins_with("L2_East_Sofa_") or mname in ["L2_East_SeaBar_Wood", "L2_East_SeaBar_Cushion"]:
			_apply_east_furnishing_finishes(mesh, furnishing_finishes)
			# The imported collision proxies retain the established furniture footprint.
			continue
		elif mname.contains("L2_East_Planter_Pebbles"):
			mesh.material_override = mat_stone
			continue
		elif mname.contains("L2_East_Planter_Monstera") or mname.contains("L2_East_Planter_Fern"):
			continue
		elif mname.contains("02_TeakDeck"):
			mesh.material_override = mat_cedar
		elif mname.contains("05_Bridges"):
			mesh.material_override = mat_bridge
		elif mname.contains("01_WhiteShell") or mname.contains("09_Guardrails") or mname.contains("11_Partitions"):
			mesh.material_override = mat_shell
		elif mname.contains("04_InteriorStairs"):
			mesh.material_override = mat_plaster
		elif mname.contains("08_Courtyard"):
			mesh.material_override = mat_stone
		elif mname.contains("07_RoofLawn"):
			mesh.material_override = mat_turf
		elif mname.contains("06_PoolWater"):
			mesh.material_override = mat_pool
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		elif mname in ["B1_Spa_Stair_Glass", "B1_Spa_Landing_Glass"]:
			mesh.material_override = mat_framed_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mname in ["B1_Spa_Layered_Reef_Facing", "B1_Spa_Reef_Soffit_Closure"]:
			mesh.material_override = mat_b1_reef

		if B1_SPA.is_non_colliding_detail(mname):
			continue

		# The imported -colonly ramps supply continuous footing under the visible treads.
		if mname.contains("04_InteriorStairs") or mname.contains("08_Courtyard") or mname.contains("10_B1PoolSteps"):
			continue
		# The glazing already supplies collision along the mullions and handrails.
		if mname.contains("12_CurtainWallFrames") or mname.contains("13_GlassRailingFrames"):
			continue
		mesh.create_trimesh_collision()
		if mname == "11_Partitions":
			preload("res://scripts/island/l1_fluted_partition.gd").new().install(mesh)
		if mname.begins_with("03_Glass") or mname in ["B1_Spa_Stair_Glass", "B1_Spa_Landing_Glass", "B1_Spa_Layered_Reef_Facing"] or mname.contains("Spiral_Bridge_GlassRailing"):
			for shape_node: CollisionShape3D in mesh.find_children("*", "CollisionShape3D", true, false):
				var glazing_shape := shape_node.shape as ConcavePolygonShape3D
				if glazing_shape != null:
					glazing_shape.backface_collision = true

	for collider: StaticBody3D in pavilion.find_children("*", "StaticBody3D", true, false):
		pavilion_colliders.append(collider)

	_setup_spiral_stair_lights()


func _apply_east_furnishing_finishes(mesh: MeshInstance3D, finishes: Dictionary[String, ShaderMaterial]) -> void:
	for surface in mesh.mesh.get_surface_count():
		var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if source == null:
			continue
		var finish_name := source.resource_name
		if not finishes.has(finish_name):
			var finish_type := 0
			if finish_name.ends_with("_Teak"):
				finish_type = 1
			elif finish_name.ends_with("_Stone"):
				finish_type = 2
			finishes[finish_name] = _material(FURNISHING_FINISH, {
				"base_color": source.albedo_color,
				"surface_roughness": source.roughness,
				"finish_type": finish_type,
			})
		mesh.set_surface_override_material(surface, finishes[finish_name])


func _add_spiral_omni_light(parent: Node3D, light_name: String, pos: Vector3, color: Color, energy: float, range_m: float, attenuation: float, specular: float) -> void:
	var light := OmniLight3D.new()
	light.name = light_name
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_m
	light.omni_attenuation = attenuation
	light.light_specular = specular
	light.shadow_enabled = false
	parent.add_child(light)


func _setup_spiral_stair_lights() -> void:
	var existing := pavilion.get_node_or_null("SpiralStairLights")
	if existing != null:
		existing.queue_free()
	var holder := Node3D.new()
	holder.name = "SpiralStairLights"
	pavilion.add_child(holder)

	var sp_center := Vector3(21.64, 0.0, 22.00)
	var tread_angles := [45.0, 135.0, 225.0, 315.0]
	var tread_heights := [4.65, 5.60, 6.55, 7.50]
	for i in tread_angles.size():
		var rad := deg_to_rad(tread_angles[i])
		var pos := Vector3(sp_center.x + 0.85 * cos(rad), tread_heights[i], sp_center.z - 0.85 * sin(rad))
		_add_spiral_omni_light(holder, "TreadLight_%d" % i, pos, Color(1.0, 0.72, 0.42), 0.32, 2.6, 1.8, 0.15)

	_add_spiral_omni_light(holder, "ColumnCapLight", Vector3(sp_center.x, 8.12, sp_center.z), Color(1.0, 0.74, 0.44), 0.45, 3.4, 1.7, 0.20)

	var bridge_angles := [85.0, 185.0]
	for i in bridge_angles.size():
		var rad := deg_to_rad(bridge_angles[i])
		var pos := Vector3(sp_center.x + 1.05 * cos(rad), 8.15, sp_center.z - 1.05 * sin(rad))
		_add_spiral_omni_light(holder, "BridgeLight_%d" % i, pos, Color(1.0, 0.70, 0.38), 0.38, 2.8, 1.8, 0.18)

	# Warm-amber accent lights for L2 East Grandstand & Open-Air Circular Pool
	var main_center := Vector3(15.0, 0.0, 15.0)
	for i in 2:
		var ang := deg_to_rad(-11.5 + i * 11.0)
		var gpos := Vector3(main_center.x + 9.57 * cos(ang), 9.13, main_center.z - 9.57 * sin(ang))
		_add_spiral_omni_light(holder, "GrandstandLight_%d" % i, gpos, Color(1.0, 0.85, 0.66), 0.24, 1.7, 1.45, 0.04)
	var pool_rad := deg_to_rad(24.0)
	var pool_pos := Vector3(main_center.x + 11.75 * cos(pool_rad), 8.45, main_center.z - 11.75 * sin(pool_rad))
	_add_spiral_omni_light(holder, "EastPoolLight", pool_pos, Color(1.0, 0.76, 0.46), 1.05, 4.5, 1.35, 0.35)
	for i in 2:
		var bang := deg_to_rad(-9.0 + i * 14.0)
		var bpos := Vector3(main_center.x + 12.78 * cos(bang), 8.25, main_center.z - 12.78 * sin(bang))
		_add_spiral_omni_light(holder, "SeaBarLight_%d" % i, bpos, Color(1.0, 0.83, 0.62), 0.16, 2.2, 1.5, 0.04)


func _build_footprint_surface(terrain: MeshInstance3D, sand: ShaderMaterial) -> void:
	var side := TERRAIN_GRID_CELLS + 1
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	for row in side:
		for column in side:
			var point := Vector2(column, row) * TERRAIN_GRID_STEP
			heights[row * side + column] = hillside_token_shop.fit_footprint_height(point, _ground_height(point))
	for surface in terrain.mesh.get_surface_count():
		var arrays := terrain.mesh.surface_get_arrays(surface)
		if arrays[Mesh.ARRAY_COLOR] == null:
			continue
		if coast_paint == null:
			coast_paint = Image.create_empty(side, side, false, Image.FORMAT_RGBAF)
		_rasterize_coast_paint(arrays, terrain.global_transform)
	var height_image := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	island_sand_material = sand
	sand.set_shader_parameter("island_vertex_heights", ImageTexture.create_from_image(height_image))
	if coast_paint != null:
		sand.set_shader_parameter("island_coast_paint", ImageTexture.create_from_image(coast_paint))
		sand.set_shader_parameter("use_island_coast_paint", true)

	var step_size := simulation.dxw / simulation.footprint_subdivisions
	var coordinates := PackedFloat32Array()
	coordinates.resize(roundi(FOOTPRINT_SURFACE_SIZE / step_size) + 1)
	for i in coordinates.size():
		coordinates[i] = i * step_size
	footprint_surface = MeshInstance3D.new()
	footprint_surface.name = "FootprintSurface"
	footprint_surface.mesh = _grid_surface(coordinates, coordinates, true)
	footprint_surface.material_override = sand
	footprint_surface.set_instance_shader_parameter("detailed_footprint_surface", true)
	var terrain_box := terrain.get_aabb()
	footprint_surface.custom_aabb = AABB(Vector3(0.0, terrain_box.position.y - 0.1, 0.0),
		Vector3(FOOTPRINT_SURFACE_SIZE, terrain_box.size.y + 0.2, FOOTPRINT_SURFACE_SIZE))
	footprint_surface.hide()
	$Landscape.add_child(footprint_surface)


func _rasterize_coast_paint(arrays: Array, placement: Transform3D) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var grid := PackedVector2Array()
	grid.resize(vertices.size())
	for i in vertices.size():
		var world := placement * vertices[i]
		grid[i] = Vector2(world.x, world.z) / TERRAIN_GRID_STEP
	for i in range(0, indices.size(), 3):
		var ca := colors[indices[i]]
		var cb := colors[indices[i + 1]]
		var cc := colors[indices[i + 2]]
		if maxf(ca.a, maxf(cb.a, cc.a)) < 0.001:
			continue
		var a := grid[indices[i]]
		var b := grid[indices[i + 1]]
		var c := grid[indices[i + 2]]
		var ab := b - a
		var ac := c - a
		var area := ab.cross(ac)
		if is_zero_approx(area):
			continue
		var first := Vector2i((a.min(b).min(c) - Vector2.ONE * 0.0001).ceil()).max(Vector2i.ZERO)
		var last := Vector2i((a.max(b).max(c) + Vector2.ONE * 0.0001).floor()).min(Vector2i.ONE * TERRAIN_GRID_CELLS)
		for row in range(first.y, last.y + 1):
			for column in range(first.x, last.x + 1):
				var delta := Vector2(column, row) - a
				var u := delta.cross(ac) / area
				var v := ab.cross(delta) / area
				if minf(u, v) >= -0.0001 and u + v <= 1.0001:
					coast_paint.set_pixel(column, row, ca + (cb - ca) * u + (cc - ca) * v)


func _update_footprint_surface() -> void:
	if footprint_surface == null or player == null:
		return
	var point := Vector2(player.global_position.x, player.global_position.z)
	var center := (point / TERRAIN_GRID_STEP).round() * TERRAIN_GRID_STEP
	var corner := (center - Vector2.ONE * FOOTPRINT_SURFACE_SIZE * 0.5).clamp(
		Vector2.ZERO, Vector2.ONE * (ISLAND_SIZE - FOOTPRINT_SURFACE_SIZE))
	var origin := Vector3(corner.x, 0.0, corner.y)
	if footprint_surface.visible and footprint_surface.position.is_equal_approx(origin):
		return
	footprint_surface.position = origin
	var end := corner + Vector2.ONE * FOOTPRINT_SURFACE_SIZE
	island_sand_material.set_shader_parameter("footprint_surface_bounds", Vector4(corner.x, corner.y, end.x, end.y))
	footprint_surface.show()


func _build_scenery() -> void:
	vegetation.build(_ground_height, ISLAND_SIZE, island_sand_material, pavilion, coast_paint)
	hillside_token_shop.reseat_planting(vegetation, _ground_height)
	hillside_token_shop.fit_existing_grass(vegetation.get_node("Grass"), _ground_height)


func _player_spawn() -> Vector2:
	if shore_spawn != null:
		return Vector2(shore_spawn.global_position.x, shore_spawn.global_position.z)
	return Vector2(53.94, 48.29)


func _mount_floor(point: Vector2) -> float:
	var y: float = hillside_token_shop.fit_footprint_height(point, _ground_height(point))
	if DisplayServer.get_name() != "headless" and y < simulation.tide + 0.05:
		return -INF
	return y


func _ground_height(point: Vector2) -> float:
	var texels := GROUND_SAMPLES - 1
	var uv := (point / ISLAND_SIZE * GROUND_SAMPLES - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2.ONE * texels)
	var cell := Vector2i(uv.floor()).min(Vector2i.ONE * (texels - 1))
	var fraction := uv - Vector2(cell)
	var top := cell.y * GROUND_SAMPLES + cell.x
	return lerpf(lerpf(ground_samples[top], ground_samples[top + 1], fraction.x),
		lerpf(ground_samples[top + GROUND_SAMPLES], ground_samples[top + GROUND_SAMPLES + 1], fraction.x), fraction.y)


func _in_courtyard_sand(point: Vector2) -> bool:
	var d := point - Vector2(66.2, 66.2)
	var r := d.length()
	const INV_SQ2 := 0.70710678
	var u := absf((d.x + d.y) * INV_SQ2)
	var v := absf((-d.x + d.y) * INV_SQ2)
	return r <= 7.18 and maxf(u, v) >= 5.10


func _allows_footprints(point: Vector2) -> bool:
	if _in_courtyard_sand(point) and player != null and absf(player.global_position.y - 3.40) <= 0.35:
		return true
	return _ground_height(point) < 0.90 and vegetation.coverage_at(point) < 0.40


func _footprint_depth(running: bool) -> float:
	return 0.036 if running else 0.030


func _stamp_footprint(point: Vector2, yaw: float, left: bool, depth: float) -> void:
	super._stamp_footprint(point, yaw, left, depth)
	player.actor.sand_foot_contact.mark_footprint(int(not left), point, depth)


func _mean_water_level(point: Vector3) -> float:
	if B1_SPA.contains_water_point(b1_pool_water, point):
		return b1_pool_water.global_position.y + b1_pool_water.get_aabb().position.y
	var depth := simulation.pick_depth(point.x, point.z)
	if is_nan(depth):
		return simulation.tide
	return _ground_height(Vector2(point.x, point.z)) + depth if depth > 0.002 else -10000.0


func _on_foot_planted(point: Vector2, yaw: float, left: bool, running: bool) -> void:
	if b1_spa.add_water_contact(b1_pool_water, Vector3(point.x, player.global_position.y, point.y),
			animation_time, 0.014 if running else 0.009):
		return
	if _in_courtyard_sand(point) and player != null and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, yaw, left, _footprint_depth(running))
		player.actor.sand_foot_contact.mark_footprint(int(not left), point, _footprint_depth(running))
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		sand_grains.kick(Vector3(point.x, 3.406, point.y), trailing, 0.65 if running else 0.22, 8 if running else 3)
	elif not _on_pavilion_surface():
		super._on_foot_planted(point, yaw, left, running)
		var trailing := -Vector2(player.velocity.x, player.velocity.z).normalized()
		_emit_sand_grains(point, trailing, 0.65 if running else 0.22, 8 if running else 3)


func _on_player_landed(impact_speed: float) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	var pool_strength := lerpf(0.014, 0.024, smoothstep(2.0, 7.0, impact_speed))
	if b1_spa.add_water_contact(b1_pool_water, player.global_position, animation_time, pool_strength):
		return
	if _in_courtyard_sand(point) and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, player.rotation.y, true, 0.036)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		var grains := roundi(lerpf(3.0, 12.0, strength))
		if grains > 0:
			sand_grains.kick(Vector3(point.x, 3.406, point.y), Vector2.ZERO, strength, grains)
	elif not _on_pavilion_surface():
		super._on_player_landed(impact_speed)
		var strength := smoothstep(2.0, 7.0, impact_speed)
		_emit_sand_grains(point, Vector2.ZERO, strength, roundi(lerpf(3.0, 12.0, strength)))


func _on_player_braked(travel: Vector2) -> void:
	var point := Vector2(player.global_position.x, player.global_position.z)
	if _in_courtyard_sand(point) and absf(player.global_position.y - 3.40) <= 0.35:
		if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
			central_courtyard.stamp_courtyard_footprint(point, player.rotation.y, true, 0.036)
		sand_grains.kick(Vector3(point.x, 3.406, point.y), travel.normalized(), 0.82, 9)
	elif not _on_pavilion_surface():
		_emit_sand_grains(point, travel.normalized(), 0.82, 9)


func _emit_sand_grains(point: Vector2, direction: Vector2, strength: float, count: int) -> void:
	if not _allows_footprints(point):
		return
	var wet := simulation.pick_wetness(point.x, point.y)
	if is_nan(wet):
		return
	var dry := (1.0 - smoothstep(0.24, 0.78, wet)) * (1.0 - smoothstep(0.001, 0.012, _contact_water_depth(point)))
	var grains := roundi(count * dry)
	if grains == 0:
		return
	var ground := _ground_height(point)
	if absf(player.global_position.y - ground) <= 0.22:
		sand_grains.kick(Vector3(point.x, ground, point.y), direction, strength * dry, grains)


func _on_pavilion_surface() -> bool:
	var feet := player.global_position
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.08,
		feet - Vector3.UP * 0.14, player.collision_mask, [player.get_rid()])
	var support := get_world_3d().direct_space_state.intersect_ray(query)
	return support.get("collider") in pavilion_colliders


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_4:
			review_camera.position = Vector3(95.0, 22.0, 95.0)
			review_camera.look_at(Vector3(64.0, 5.0, 64.0))
			review_camera.fov = 48.0
			review_camera.make_current()
		elif event.keycode == KEY_5:
			review_camera.position = Vector3(24.0, 19.0, 24.0)
			review_camera.look_at(Vector3(58.0, 4.5, 58.0))
			review_camera.fov = 52.0
			review_camera.make_current()
		elif event.keycode == KEY_6:
			review_camera.position = Vector3(45.0, 4.5, 94.0)
			review_camera.look_at(Vector3(66.2, 4.2, 66.2))
			review_camera.fov = 50.0
			review_camera.make_current()
		elif event.keycode == KEY_7:
			var amount: float = island_sand_material.get_shader_parameter("ivory_shore_amount")
			island_sand_material.set_shader_parameter("ivory_shore_amount", 1.0 - amount)
	super._unhandled_input(event)


func _run_east_walkability_test() -> void:
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.60
	var c_world := Vector2(66.2, 66.2)
	var waypoints: Array[Array] = [
		# Route A: Direct L2 East main walkway (Spiral stair -> outside platform -> inside pool -> North suites)
		[-28.0, 11.2, 7.80, "A_spiral_exit"],
		[-22.0, 11.2, 7.80, "A_south_clear"],
		[-16.0, 11.0, 7.80, "A_behind_plat_1"],
		[-10.0, 11.0, 7.80, "A_behind_plat_2"],
		[-4.0, 11.0, 7.80, "A_behind_plat_3"],
		[2.0, 10.8, 7.80, "A_behind_plat_4"],
		[8.0, 10.2, 7.80, "A_transition_1"],
		[13.0, 9.8, 7.80, "A_transition_2"],
		[18.0, 9.65, 7.80, "A_past_pool_1"],
		[24.0, 9.65, 7.80, "A_past_pool_2"],
		[30.0, 9.90, 7.80, "A_past_pool_3"],
		[36.0, 10.50, 7.80, "A_north_entry"],
		[42.0, 10.70, 7.80, "A_north_suite"],
		# Route B: Stepping up onto the 1-tier sofa viewing platform & back down
		[-21.0, 8.45, 7.80, "B_south_approach"],
		[-17.5, 8.45, 8.03, "B_south_ramp"],
		[-12.0, 8.45, 8.25, "B_plat_south"],
		[-6.0, 8.45, 8.25, "B_plat_mid"],
		[0.0, 8.45, 8.25, "B_plat_north"],
		[5.5, 8.45, 8.03, "B_north_ramp"],
		[9.0, 8.45, 7.80, "B_north_exit"],
	]
	var passed := 0
	var failed_msgs: Array[String] = []
	for wp in waypoints:
		var ang := deg_to_rad(wp[0])
		var r: float = wp[1]
		var exp_y: float = wp[2]
		var label: String = wp[3]
		var wx := c_world.x + r * cos(ang)
		var wz := c_world.y - r * sin(ang)
		var ray := PhysicsRayQueryParameters3D.create(Vector3(wx, exp_y + 0.9, wz), Vector3(wx, exp_y - 0.6, wz))
		if player != null:
			ray.exclude = [player.get_rid()]
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			failed_msgs.append("%s: NO_FLOOR" % label)
			continue
		var fy: float = hit.position.y
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, Vector3(wx, fy + 0.98, wz))
		if player != null:
			q.exclude = [player.get_rid()]
		var cols := space.intersect_shape(q, 4)
		if cols.size() > 0:
			var names: Array[String] = []
			for c in cols:
				var col_node := c.collider as Node
				names.append(col_node.get_parent().name if col_node != null and col_node.get_parent() != null else str(col_node))
			failed_msgs.append("%s: BLOCKED(fy=%.2f, hits=%s)" % [label, fy, str(names)])
		else:
			passed += 1
	print("L2_EAST_WALKABILITY_TEST: %d/%d PASS | failures=%s" % [passed, waypoints.size(), str(failed_msgs)])


func _set_review_camera(index: int) -> void:
	if "--shop-preview" in OS.get_cmdline_user_args():
		var shop := get_node_or_null("Landscape/Structures/SummoningShop/ShopController") as SUMMONING_SHOP
		if shop != null:
			shop.set_preview_inspection(2)
		if index == 0:
			if player != null:
				player.global_position = Vector3(75.5, 4.05, 69.0)
			if shop != null and shop.has_method("request_refresh"):
				shop.request_refresh()
			review_camera.position = Vector3(72.6, 5.55, 67.0)
			review_camera.look_at(Vector3(77.2, 5.0, 66.1))
			review_camera.fov = 58.0
		else:
			if shop != null and shop.has_method("request_refresh"):
				shop.request_refresh()
			review_camera.position = Vector3(73.8, 5.3, 68.5)
			review_camera.look_at(Vector3(77.1, 4.95, 65.8))
			review_camera.fov = 56.0
		review_camera.make_current()
		return
	if "--l2-lighting-check" in OS.get_cmdline_user_args():
		if index == 0:
			# Inside L2 Guest Suite 01 clearly viewing bed, headboard, bedside lamps, reading nook & ceiling
			review_camera.position = Vector3(67.5, 9.35, 54.8)
			review_camera.look_at(Vector3(70.2, 8.75, 55.2))
			review_camera.fov = 66.0
		else:
			# Inside L2 Guest Suite 01 looking toward reading lamp & sea-view curtain wall
			review_camera.position = Vector3(68.8, 9.35, 55.6)
			review_camera.look_at(Vector3(68.2, 8.95, 52.6))
			review_camera.fov = 66.0
		review_camera.make_current()
		return
	if "--grandstand-preview" in OS.get_cmdline_user_args():
		if index == 0:
			_run_east_walkability_test()
			# Exact Master arrival angle from SE spiral stair looking across sofa back, sea bar & pool
			review_camera.position = Vector3(74.8, 10.1, 74.6)
			review_camera.look_at(Vector3(77.2, 8.6, 65.2))
			review_camera.fov = 58.0
		else:
			# Elevated overview of compact 1-tier sofa platform, wide walkway, sea bar & slim circular pool
			review_camera.position = Vector3(81.5, 12.6, 72.5)
			review_camera.look_at(Vector3(73.8, 8.2, 64.8))
			review_camera.fov = 56.0
		review_camera.make_current()
		return
	if "--spiral-preview" in OS.get_cmdline_user_args():
		if index == 0:
			review_camera.position = Vector3(73.8, 9.8, 70.6)
			review_camera.look_at(Vector3(72.0, 7.6, 74.2))
			review_camera.fov = 56.0
		else:
			review_camera.position = Vector3(69.2, 5.4, 71.2)
			review_camera.look_at(Vector3(72.8, 6.4, 73.2))
			review_camera.fov = 56.0
		review_camera.make_current()
		return
	if "--battle-preview" in OS.get_cmdline_user_args():
		var mid: Vector3 = central_courtyard.grid_to_world(5, 5)
		var right: Vector3 = (central_courtyard.grid_to_world(9, 5) - central_courtyard.grid_to_world(0, 5)).normalized()
		var enemy: Vector3 = (central_courtyard.grid_to_world(5, 9) - central_courtyard.grid_to_world(5, 0)).normalized()
		if index == 0:
			review_camera.global_position = mid - right * 6.3 + enemy * 2.8 + Vector3.UP * 4.8
			review_camera.fov = 56.0
		else:
			review_camera.global_position = mid + right * 5.3 - enemy * 3.4 + Vector3.UP * 3.2
			review_camera.fov = 57.0
		review_camera.look_at(mid + Vector3.UP * 0.95)
		review_camera.make_current()
		return
	if "--prep-preview" in OS.get_cmdline_user_args():
		if index == 0:
			review_camera.global_position = Vector3(62.2, 8.45, 68.9)
			review_camera.look_at(Vector3(65.8, 3.55, 61.0))
			review_camera.fov = 56.0
		else:
			review_camera.global_position = Vector3(70.5, 6.7, 64.3)
			review_camera.look_at(Vector3(65.3, 3.9, 60.9))
			review_camera.fov = 57.0
		review_camera.make_current()
		return
	if "--daily-preview" in OS.get_cmdline_user_args():
		if index == 0:
			review_camera.global_position = Vector3(68.8, 9.1, 71.0)
			review_camera.look_at(Vector3(66.1, 3.55, 62.9))
			review_camera.fov = 56.0
		else:
			review_camera.global_position = Vector3(66.9, 5.55, 62.9)
			review_camera.look_at(Vector3(66.25, 4.85, 57.5))
			review_camera.fov = 65.0
		review_camera.make_current()
		return
	if "--board-preview" in OS.get_cmdline_user_args() or "--terminal-preview" in OS.get_cmdline_user_args():
		var center: Vector3 = central_courtyard.grid_to_world(4, 3)
		var toward_enemies: Vector3 = (central_courtyard.grid_to_world(4, 9) - central_courtyard.grid_to_world(4, 0)).normalized()
		var across: Vector3 = (central_courtyard.grid_to_world(9, 3) - central_courtyard.grid_to_world(0, 3)).normalized()
		if index == 0:
			review_camera.global_position = center + toward_enemies * 7.9 + across * 2.7 + Vector3.UP * 5.7
			review_camera.look_at(center + Vector3.UP * 0.25)
			review_camera.fov = 54.0
		else:
			review_camera.global_position = center + toward_enemies * 6.2 - across * 4.8 + Vector3.UP * 3.9
			review_camera.look_at(center + Vector3.UP * 0.4)
			review_camera.fov = 58.0
		review_camera.make_current()
		return
	if "--courtyard-preview" in OS.get_cmdline_user_args():
		if index == 0:
			if central_courtyard != null and central_courtyard.has_method("stamp_courtyard_footprint"):
				var preview_steps := [
					Vector2(61.4, 70.2),
					Vector2(61.9, 70.6),
					Vector2(62.2, 71.1),
					Vector2(62.7, 71.4),
					Vector2(63.1, 71.8),
					Vector2(63.6, 72.1),
				]
				for s_i in preview_steps.size():
					central_courtyard.stamp_courtyard_footprint(preview_steps[s_i], 0.95, s_i % 2 == 0, 0.036)
			review_camera.position = Vector3(61.5, 10.6, 71.8)
			review_camera.look_at(Vector3(66.2, 3.45, 66.2))
			review_camera.fov = 58.0
		else:
			review_camera.position = Vector3(59.8, 4.45, 70.2)
			review_camera.look_at(Vector3(64.8, 3.42, 68.5))
			review_camera.fov = 52.0
		review_camera.make_current()
		return
	if index == 0:
		review_camera.position = Vector3(94.0, 23.0, 92.0)
		review_camera.look_at(Vector3(58.0, 4.5, 58.0))
		review_camera.fov = 52.0
	else:
		var spawn := _player_spawn()
		var cam_x := spawn.x + 3.8
		var cam_z := spawn.y + 4.8
		var cam_y := maxf(2.3, _ground_height(Vector2(cam_x, cam_z)) + 1.8)
		review_camera.position = Vector3(cam_x, cam_y, cam_z)
		review_camera.look_at(Vector3(spawn.x, 1.0, spawn.y))
		review_camera.fov = 54.0
	review_camera.make_current()


func _capture() -> void:
	if "--shop-preview" in OS.get_cmdline_user_args():
		var shop := get_node_or_null("Landscape/Structures/SummoningShop/ShopController") as SUMMONING_SHOP
		if shop != null and not shop.is_inspection_visible():
			return
	if _battle_director != null and _battle_director.preview and not _battle_director.is_capture_ready(capture_stage):
		return
	super._capture()


func _place_review_player() -> void:
	_place_player(_player_spawn())


func _process(delta: float) -> void:
	super._process(delta)
	b1_spa.update_water_motion(animation_time)
	_update_offshore_return(delta)
	_update_footprint_surface()
	if not capture_dir.is_empty() and not capture_busy and _battle_director != null and _battle_director.preview:
		_capture()


func _update_offshore_return(delta: float) -> void:
	if player == null or player.is_h_performance_view_active():
		return
	var feet_y := player.global_position.y
	if simulation.tide - feet_y <= OFFSHORE_RETURN_DEPTH:
		_time_in_deep_water = 0.0
		return
	_time_in_deep_water += delta
	if _time_in_deep_water >= OFFSHORE_RETURN_DELAY or feet_y < -OFFSHORE_DEPTH - 0.45:
		_time_in_deep_water = 0.0
		player.reset_to_respawn()
