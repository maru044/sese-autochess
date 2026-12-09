extends SceneTree

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const COURT_SCRIPT := preload("res://scripts/l1_central_courtyard.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const H_INTERACTION := preload("res://scripts/island/island_h_interaction_controller.gd")
const RUN_STATE := preload("res://scripts/autochess/autochess_run_state.gd")
const RECOVERY := preload("res://scripts/island/island_postbattle_spa_recovery.gd")
const ANCHORS := preload("res://scripts/autochess/autochess_h_anchor_catalog.gd")
const TABLE := "l1_dining_table"
const TABLE_MOTION := "kk_tsukue_back_all"

var _passed := 0
var _failed := 0
var _fixture := Node3D.new()
var _shop := SHOP.new()
var _phase := PHASE.new()
var _slots := SLOTS.new()
var _court: COURT_SCRIPT
var _board: BOARD
var _home: HOME
var _terminal: TERMINAL
var _h: H_INTERACTION
var _director: DIRECTOR
var _recovery: RECOVERY


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(_fixture)
	var orphan_floor := _orphans()
	if _setup():
		await _verify_morning()
		var guests := await _verify_arrival_and_lunch()
		if not guests.is_empty():
			await _verify_battle_and_rollover(guests)
	_fixture.queue_free()
	await process_frame
	await process_frame
	_check(_orphans() == orphan_floor, "scene exit restores the orphan floor")
	print("Autochess checkpoint 09: %d/%d PASS" % [_passed, _passed + _failed])
	quit(int(_failed > 0))


func _setup() -> bool:
	if not _check(_shop.start_new_run(148).ok and _slots.load_data(), "starts the real shop and daily slot registry"):
		return false
	_shop.gold = 100
	for i in 3:
		if not _check(_shop.buy_offer(i).ok and _shop.deploy_from_bench(0, i + 3, 4).ok, "deploys owned test operator %d" % i):
			return false
	_court = COURT.instantiate()
	_court.position = HOME.L1_ORIGIN
	_fixture.add_child(_court)
	_board = BOARD.new()
	_court.add_child(_board)
	_board.bind(_shop, _court, _phase)
	_home = HOME.new()
	_fixture.add_child(_home)
	_home.bind(_shop, _court, _board, _phase, _slots)
	_terminal = TERMINAL.new()
	_fixture.add_child(_terminal)
	_terminal.bind(_shop, _board, null, _phase, _home)
	_h = H_INTERACTION.new()
	_h.logic_only = true
	_fixture.add_child(_h)
	if not _check(_h.bind(RUN_STATE.new(_shop), _phase, _home, null, _terminal), "loads the existing H controller"):
		return false
	_h.daily_slots = _slots
	_director = DIRECTOR.new()
	_fixture.add_child(_director)
	_director.bind(_shop, _phase, _home, _board, _court)
	_recovery = RECOVERY.new()
	_recovery.headless_logic_only = true
	_fixture.add_child(_recovery)
	_recovery.bind(_shop, _phase, _home, _slots)
	_director.post_battle_roster_ready.connect(_recovery.set_roster)
	return true


func _verify_morning() -> void:
	var wave := _board.get_enemy_wave()
	_check(_phase.get_clock_text() == "10:00" and wave.size() == 3 and _home.get_enemy_visitors().is_empty(),
		"10:00 publishes day one without live guests")
	# Dedicated scenic-route contracts cover NPC-only slots, which can have narrower hours.
	var furniture := _slots.slots.values().filter(func(row: Dictionary) -> bool: return not row.get("npc_only", false))
	_check(furniture.size() == 75 and furniture.all(func(row: Dictionary) -> bool: return "11:00" in row.allowed_phases)
		and "11:00" in ANCHORS.PHASES and _h.catalog.list_anchors().all(func(row: Dictionary) -> bool: return "11:00" in row.allowed_phases),
		"all 75 furniture slots and every H anchor support 11:00")
	var deadline := Time.get_ticks_msec() + 12000
	while _board._active.size() < wave.size() + _shop.board.size() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not _check(_board._active.size() == 6, "loads all red and blue VRM projections immediately in the morning"):
		return
	for row in wave:
		_check(_board.is_plan_visible_for(row.instance_id) and _crystal_has_team_tint(row.instance_id, true),
			"crimson projection is visible for " + row.char_id)
	_check(_crystal_has_team_tint(_shop.board[0].instance_id, false), "the owned projection keeps the cyan preset")
	var scout: Dictionary = wave[0]
	var cell := Vector2i(scout.x, scout.y)
	_terminal.set_open(true)
	_terminal._select(int(_shop.board[0].instance_id))
	var selected := _terminal._selected_id
	var gold := _shop.gold
	var button: Button = _terminal._board_buttons[cell]
	button.mouse_entered.emit()
	var info := _terminal.format_unit_tooltip(scout)
	var stats := _board.get_enemy_stats(scout.instance_id)
	var border: StyleBoxFlat = button.get_theme_stylebox("disabled")
	_check(button.disabled and button.text.contains(info.name) and button.text.contains(info.stars)
		and border.border_color == TERMINAL.CATALOG.RARITY_COLORS[info.cost - 1], "read-only enemy tiles show names, stars and rarity borders")
	_check(_terminal._tooltip.visible and _terminal._tooltip_body.text.contains(info.skill_name)
		and _terminal._tooltip_body.text.contains("闪避") and not info.has("refund"), "hover shows enemy skill and combat stats without sale controls")
	_check(_board._selected == cell and _board.get_inspection_range(cell).size() == SHOP.range_cells(cell.x, cell.y, stats.range).size(),
		"hover highlights the enemy's combat range on the board")
	_check(_terminal._enemy_traits.visible and _terminal._enemy_traits.text.contains("今日敌方羁绊"), "terminal shows today's enemy traits")
	button.pressed.emit()
	_check(_terminal._selected_id == selected and _shop.gold == gold and _shop.board.size() == 3,
		"enemy click cannot replace the owned selection, deploy or sell")
	button.mouse_exited.emit()
	_check(not _terminal._tooltip.visible and _board._selected.y < 5, "leaving scout focus restores owned range")
	_terminal.set_open(false)


func _verify_arrival_and_lunch() -> Array[Dictionary]:
	_phase.advance_phase(_shop)
	var guests := _home.get_enemy_visitors()
	if not _check(_phase.get_clock_text() == "11:00" and guests.size() == 3 and _board._arrival_pulses.size() == 3,
			"11:00 creates real guests and a pulse for each plan tile"):
		return []
	_check(guests.all(func(row: Dictionary) -> bool: return row.instance_id == HOME.enemy_visitor_id(row.enemy_id) and row.instance_id != SLOTS.PLAYER_ID), "each visitor uses a distinct daily-slot owner namespace")
	if not _check(await _wait_for_guests(guests), "all guest VRMs load during their warmup"):
		return []
	for i in 180:
		_home.step_logic(0.1)
		if guests.all(func(row: Dictionary) -> bool: return not _slots.claim_slot(row.instance_id).is_empty()):
			break
	_check(guests.all(_has_warmup_slot), "guests autonomously reserve public L1 warmup slots")
	var guest := int(guests[0].instance_id)
	var ally := int(_shop.board[0].instance_id)
	var guest_actor: Node3D = _home.get_battle_actor(guest).anchor
	var options := _h.get_cast_options(TABLE)
	_check(options.size() == 6 and options[-1].enemy_guest and not options[0].get("enemy_guest", false),
		"H appends guests after the purchased roster")
	var receiver := Array(_h.catalog.get_animation_profile(TABLE_MOTION).slot_role_label).find("受方 / 侍奉")
	_check(receiver >= 0, "test motion has a receiver role")
	var cast := [ally, ally]
	cast[receiver] = guest
	var reversed := cast.duplicate()
	reversed.reverse()
	_check(_h.start_performance(TABLE, TABLE_MOTION, reversed).get("reason") == "guest_role", "a guest cannot be assigned to the other role")
	_check(_h.start_performance(TABLE, TABLE_MOTION, cast).ok and _home.is_h_performance_borrowed(guest)
		and not guest_actor.visible and _slots.claim_slot(guest).is_empty(), "11:00 receiver borrowing hides the real guest and releases its seat")
	_h.stop_performance(TABLE)
	_check(guest_actor.visible, "stopping the performance restores the same guest actor")
	_phase.advance_phase(_shop)
	_check(_phase.get_clock_text() == "12:00" and _board._arrival_pulses.is_empty(), "noon ends the arrival light pulses")
	var master_seat := _slots.reserve("dining_table_01", SLOTS.PLAYER_ID)
	_check(master_seat > 0 and _slots.occupy(SLOTS.PLAYER_ID, master_seat), "the Master can claim the soft-priority dining seat")
	var diners: Array[int] = []
	for unit in _shop.board:
		diners.append(int(unit.instance_id))
	for row in guests:
		diners.append(int(row.instance_id))
	for i in 390:
		_home.step_logic(0.1)
		if diners.all(func(id: int) -> bool: return _home.get_resident_state(id) == HOME.ResidentState.DAILY_OCCUPY and _home.get_daily_slot(id).begins_with("dining_table_")):
			break
	var occupied := {}
	for id in diners:
		var seat := _slots.claim_slot(id)
		if seat.begins_with("dining_table_") and _slots.get_status(seat) == SLOTS.Status.OCCUPIED:
			occupied[seat] = id
	_check(occupied.size() == diners.size() and not occupied.has("dining_table_01"), "purchased operators and guests share six distinct lunch chairs")
	_slots.release(SLOTS.PLAYER_ID, master_seat)
	_home.release_daily_slot(guest)
	_check(not _home.assign_daily_slot(guest, SLOTS.PLAYER_LUNCH_SEAT, true), "guests leave the Master chair free after its soft-priority window")
	_check(_h.start_performance(TABLE, TABLE_MOTION, cast).ok and not guest_actor.visible, "12:00 can borrow the visitor as receiver again")
	return guests


func _verify_battle_and_rollover(guests: Array[Dictionary]) -> void:
	var anchors := {}
	for row in guests:
		# A borrowed guest is deliberately hidden until preparation stops the H group.
		anchors[row.enemy_id] = _home._active[row.instance_id].anchor
	_phase.advance_phase(_shop)
	_check(_phase.get_clock_text() == "13:00" and _h.get_active_group_count() == 0
		and _h.get_cast_options(TABLE).size() == 3, "preparation ends guest H and removes guests from the selector")
	for row in guests:
		_check(_slots.claim_slot(row.instance_id).is_empty() and _board.is_plan_visible_for(row.enemy_id)
			and _home.get_resident_state(row.instance_id) == HOME.ResidentState.MARCH_TO_BOARD,
			"guest leaves the daily seat and marches while its red plan remains")
	for row in _shop.board:
		_check(_home.get_resident_state(row.instance_id) == HOME.ResidentState.MARCH_TO_BOARD
			and _board.is_plan_visible_for(row.instance_id), "owned operator simultaneously marches from the restaurant")
	for i in 480:
		_home.step_logic(0.1)
		if guests.all(func(row: Dictionary) -> bool: return not _board.is_plan_visible_for(row.enemy_id)):
			break
	for row in guests:
		var cell: Dictionary = _board.get_enemy_wave().filter(func(unit): return unit.instance_id == row.enemy_id)[0]
		_check(_home.get_resident_position(row.instance_id).is_equal_approx(_court.grid_to_world(cell.x, cell.y))
			and not _board.is_plan_visible_for(row.enemy_id), "each enemy arrival replaces its own plan at its authored cell")
	_phase.advance_phase(_shop)
	await process_frame
	await process_frame
	_check(_phase.get_clock_text() == "14:00" and _director.state == DIRECTOR.State.AWAITING_NEXT_TICK
		and anchors.keys().all(func(id: int) -> bool: return _director._fighters[id].anchor == anchors[id]),
		"battle takes ownership of the three existing enemy VRMs")
	_director.resolve_remaining()
	var roster := _director.post_battle_roster.duplicate(true)
	_director.enter_rest()
	_check(_home.get_enemy_visitors().is_empty() and _recovery.bodies.size() == roster.fallen_allies.size() + roster.fallen_enemies.size()
		and roster.fallen_enemies.size() + roster.surviving_enemies.size() == guests.size(),
		"15:00+ hands the complete enemy roster to recovery and removes the guest copies")
	await process_frame
	_check(anchors.values().all(func(actor): return not is_instance_valid(actor)), "the old guest scene nodes are freed")
	_phase.advance_phase(_shop)
	var next_wave := _board.get_enemy_wave()
	_check(_phase.get_clock_text() == "10:00" and _shop.day == 2 and next_wave.size() == 4 and next_wave[0].char_id == "noelle"
		and _board.is_plan_visible_for(next_wave[0].instance_id), "day two refreshes the crimson wave immediately")
	_check(_slots._claims.is_empty() and _recovery.bodies.is_empty() and _recovery.haulers.is_empty(), "dawn has no guest, pool or ragdoll claims")

	_phase.advance_phase(_shop)
	var new_guests := _home.get_enemy_visitors()
	if not _check(await _wait_for_guests(new_guests), "day two independently loads its four guests"):
		return
	var old_anchor: Node3D = _home.get_battle_actor(new_guests[0].instance_id).anchor
	_phase.set_phase(PHASE.Phase.BATTLE_PREP)
	_home.step_logic(0.1)
	_phase.advance_phase(_shop)
	_check(new_guests.all(func(row): return _home.get_resident_state(row.instance_id) == HOME.ResidentState.ON_BOARD_READY and not _board.is_plan_visible_for(row.enemy_id)), "14:00 snaps unfinished enemy walks to their cells")
	_check(_shop.start_new_run(140).ok and _phase.get_clock_text() == "10:00" and _home.get_enemy_visitors().is_empty()
		and _board.get_enemy_wave().size() == 3 and _shop.get_battle_outcome(1).is_empty(),
		"a fresh run during battle retires guests and uses day one's plan and economy")
	await process_frame
	await process_frame
	_check(not is_instance_valid(old_anchor) and _slots._claims.is_empty(), "new-run cleanup frees the previous party and all locks")


func _has_warmup_slot(row: Dictionary) -> bool:
	var slot: Dictionary = _slots.slots.get(_slots.claim_slot(row.instance_id), {})
	return slot.get("floor_id") == "L1" and slot.get("zone_id") in ["lounge", "west_garden", "connector", "seabar"]


func _wait_for_guests(guests: Array[Dictionary]) -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		if guests.all(func(row: Dictionary) -> bool: return not _home.get_battle_actor(row.instance_id).is_empty()):
			return true
		await process_frame
	return false


func _crystal_has_team_tint(id: int, enemy: bool) -> bool:
	var piece: BOARD.Piece = _board._active[id]
	for mesh: MeshInstance3D in piece.avatar.character.find_children("*", "MeshInstance3D", true, false):
		var shader := mesh.get_surface_override_material(0) as ShaderMaterial
		if shader != null and shader.shader == BOARD.PLAN_SHADER:
			return shader.get_shader_parameter("enemy_plan") == enemy
	return false


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _check(ok: bool, message: String) -> bool:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + message)
	return ok
