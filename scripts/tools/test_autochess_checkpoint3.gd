extends SceneTree

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY_PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const COURTYARD := preload("res://scripts/l1_central_courtyard.gd")
const COURTYARD_SCENE := preload("res://scenes/island/l1_central_courtyard.tscn")
const BOARD_VIEW := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_day_flow()
	_test_home_and_preparation()
	_test_instant_arrival_during_asset_load()
	print("Autochess checkpoint 03: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_day_flow() -> void:
	var day := DAY_PHASE.new()
	var shop := SHOP.new()
	if not _check(shop.start_new_run(57).ok, "seed economy fixture"):
		return
	var events: Array[Vector3i] = []
	day.phase_changed.connect(func(old: int, next: int, index: int) -> void: events.append(Vector3i(old, next, index)))
	_check(day.get_phase() == DAY_PHASE.Phase.MORNING_SHOP, "morning is the initial phase")
	_check(day.get_phase_label() == "上午·商店购买与敌情侦察" and day.get_clock_text() == "10:00", "initial clock and phase text")
	_check(day.set_phase(-1) == DAY_PHASE.Phase.MORNING_SHOP and events.is_empty(), "invalid set_phase does not mutate or emit")
	_check(day.set_phase(DAY_PHASE.Phase.MORNING_SHOP) == DAY_PHASE.Phase.MORNING_SHOP and events.is_empty(), "setting the current phase does not emit")

	shop.gold = 19
	shop.exp = 2
	_check(shop.refresh_shop().ok and shop.free_refreshes == 0, "fixture consumes the daily free reroll")
	_check(shop.buy_offer(0).ok and shop.offers[0].is_empty(), "fixture leaves one sold stand for dawn refill")
	shop.gold = 19
	var clocks := ["11:00", "12:00", "13:00", "14:00", "15:00+"]
	for i in clocks.size():
		var next := i + 1
		_check(day.advance_phase(shop) == next and day.get_clock_text() == clocks[i], "manual advance to " + clocks[i])
		var live := next in [DAY_PHASE.Phase.BATTLE_PREP, DAY_PHASE.Phase.BATTLE]
		_check(day.is_board_live_phase() == live and day.is_plan_projection_phase() != live, "correct board presentation at " + clocks[i])
	_check(shop.day == 1 and shop.gold == 19 and shop.exp == 2 and shop.free_refreshes == 0, "no income, XP or new shop before dawn")
	_check(day.advance_phase(shop) == DAY_PHASE.Phase.MORNING_SHOP and shop.day == 2, "rest advances to next day once")
	_check(shop.gold == 25, "daily base 5G and pre-payment interest 1G")
	_check(shop.level == 4 and shop.exp == 0, "daily two XP can promote population")
	_check(shop.free_refreshes == 1 and shop.offers.all(func(offer: Dictionary) -> bool: return not offer.is_empty()), "dawn regenerates all offers and leaves free token unused")
	_check(_stock_total(shop) == 622, "dawn returns old reservations and conserves 622 copies")
	_check(events == [Vector3i(0, 1, 1), Vector3i(1, 2, 1), Vector3i(2, 3, 1), Vector3i(3, 4, 1), Vector3i(4, 5, 1), Vector3i(5, 0, 2)], "phase_changed records exact transitions and day")
	day.advance_phase(shop)
	_check(shop.day == 2 and shop.gold == 25, "following phase does not repeat dawn income")
	shop.gold = 67
	day.set_phase(DAY_PHASE.Phase.POST_BATTLE_REST)
	day.advance_phase(shop)
	_check(shop.day == 3 and shop.gold == 77 and shop.exp == 2, "interest is capped at 5G and auto XP continues")
	var empty_shop := SHOP.new()
	day.set_phase(DAY_PHASE.Phase.POST_BATTLE_REST)
	_check(day.advance_phase(empty_shop) == DAY_PHASE.Phase.POST_BATTLE_REST, "failed shop rollover leaves current phase intact")
	_check(day.advance_phase() == DAY_PHASE.Phase.MORNING_SHOP and events.back() == Vector3i(5, 0, 4), "phase state can advance independently of a shop")


func _test_home_and_preparation() -> void:
	var shop := SHOP.new()
	var day := DAY_PHASE.new()
	if not _check(shop.start_new_run(109).ok, "seed resident fixture"):
		return
	shop.gold = 100
	var courtyard := COURTYARD_SCENE.instantiate() as COURTYARD
	courtyard.position = Vector3(51.2, 0.0, 51.2)
	root.add_child(courtyard)
	var view := BOARD_VIEW.new()
	view.headless_logic_only = true
	courtyard.add_child(view)
	view.bind(shop, courtyard, day)
	var home := RESIDENTS.new()
	home.headless_logic_only = true
	root.add_child(home)
	home.bind(shop, courtyard, view, day)
	var terminal := TERMINAL.new()
	root.add_child(terminal)
	terminal.bind(shop, view, null, day)
	terminal.set_open(true)

	var cells := [Vector2i(2, 1), Vector2i(4, 2), Vector2i(6, 2)]
	var ids: Array[int] = []
	for char_id in ["noelle", "barbara", "fischl", "huahuo"]:
		var id := _buy(shop, char_id)
		if not _check(id > 0, "acquire " + char_id):
			break
		ids.append(id)
	if ids.size() == 4:
		for cell in cells:
			_check(shop.deploy_from_bench(0, cell.x, cell.y).ok, "record daily plan at " + str(cell))
		_assert_daily(shop, day, home, view, terminal, ids)
		_assert_preparation(shop, day, home, courtyard, view, terminal, ids, cells)
	terminal.free()
	home.free()
	courtyard.free()


func _assert_daily(shop: SHOP, day: DAY_PHASE, home: RESIDENTS, view: BOARD_VIEW, terminal: TERMINAL, ids: Array[int]) -> void:
	_check(home.get_resident_count() == 4, "bench and planned units all have residents")
	var starts := {}
	for id in ids:
		var position := home.get_resident_position(id)
		starts[id] = position
		_check(home.get_resident_state(id) == RESIDENTS.ResidentState.HOME_IDLE and is_equal_approx(position.y, 4.0), "each unit spawns idle on the measured L1 deck")
	_check(starts.values().all(func(value: Vector3) -> bool: return starts.values().count(value) == 1), "home residents reserve distinct spots")
	_check(view.is_plan_visible_for(ids[0]) and view.is_plan_visible_for(ids[1]) and view.is_plan_visible_for(ids[2]), "morning shows three planned projections")
	_check(not view.is_plan_visible_for(ids[3]), "bench unit has no board projection")
	_check(terminal._stats.text.contains("10:00") and terminal._board_buttons[Vector2i(2, 1)].tooltip_text == "计划投影中", "terminal displays current time and daily plan status")
	home.step_logic(3.9)
	_check(home.get_resident_position(ids[0]) == starts[ids[0]], "idle duration is at least four seconds")
	day.advance_phase(shop)
	day.advance_phase(shop)
	home.step_logic(6.6)
	var moved := false
	for id in ids:
		moved = moved or not home.get_resident_position(id).is_equal_approx(starts[id])
		_check(home.get_resident_state(id) in [RESIDENTS.ResidentState.HOME_IDLE, RESIDENTS.ResidentState.HOME_WALK], "noon residents remain in home states")
	_check(moved and view.is_plan_visible_for(ids[0]), "noon wandering begins independently of plan projections")


func _assert_preparation(shop: SHOP, day: DAY_PHASE, home: RESIDENTS, courtyard: COURTYARD, view: BOARD_VIEW, terminal: TERMINAL, ids: Array[int], cells: Array) -> void:
	var phase_button: Button
	for button: Button in terminal.find_children("*", "Button", true, false):
		if button.text == "下一时段 →":
			phase_button = button
			break
	if not _check(phase_button != null, "terminal exposes the next-phase button"):
		return
	phase_button.pressed.emit()
	_check(day.get_phase() == DAY_PHASE.Phase.BATTLE_PREP and terminal._stats.text.contains("13:00"), "terminal advances into preparation")
	for i in 3:
		_check(home.get_resident_state(ids[i]) == RESIDENTS.ResidentState.MARCH_TO_BOARD and view.is_plan_visible_for(ids[i]), "deployed resident marches while projection remains visible")
	_check(home.get_resident_state(ids[3]) in [RESIDENTS.ResidentState.HOME_IDLE, RESIDENTS.ResidentState.HOME_WALK], "bench resident keeps wandering in preparation")
	_check(terminal._board_buttons[cells[0]].tooltip_text == "棋子正在前往", "terminal reflects march state")
	var start := home.get_resident_position(ids[0])
	home.step_logic(0.3)
	var distance := start.distance_to(home.get_resident_position(ids[0]))
	_check(distance > 0.02 and distance <= RESIDENTS.WALK_SPEED * 0.3 + 0.01 and view.is_plan_visible_for(ids[0]), "march advances at walking speed over a small step")
	home.step_logic(45.0)
	for i in 3:
		var cell: Vector2i = cells[i]
		var position := home.get_resident_position(ids[i])
		_check(home.get_resident_state(ids[i]) == RESIDENTS.ResidentState.ON_BOARD_READY and position.is_equal_approx(courtyard.grid_to_world(cell.x, cell.y)), "arrival snaps to authored grid center")
		var uv_cell := Vector2i(cell.x, SHOP.BOARD_SIZE - 1 - cell.y)
		_check(not view.is_plan_visible_for(ids[i]) and courtyard._tile_state_image.get_pixelv(uv_cell).a > 0.4, "arrival hides only projection and keeps occupied tint")
	_check(terminal._board_buttons[cells[0]].tooltip_text == "棋子已就位", "arrival signal updates the open terminal")

	_check(shop.move_board_unit(cells[0].x, cells[0].y, cells[1].x, cells[1].y).ok, "swap two arrived units at 13:00")
	_check(home.get_resident_state(ids[0]) == RESIDENTS.ResidentState.MARCH_TO_BOARD and home.get_resident_state(ids[1]) == RESIDENTS.ResidentState.MARCH_TO_BOARD, "both swapped residents receive a new march")
	_check(view.is_plan_visible_for(ids[0]) and view.is_plan_visible_for(ids[1]), "old arrival marks do not hide new destinations")
	home.step_logic(8.0)
	_check(home.get_resident_position(ids[0]).is_equal_approx(courtyard.grid_to_world(cells[1].x, cells[1].y)), "swapped resident walks to new location")
	_check(shop.recall_to_bench(cells[2].x, cells[2].y).ok, "recall a ready resident")
	_check(home.get_resident_state(ids[2]) == RESIDENTS.ResidentState.HOME_WALK and not view.is_plan_visible_for(ids[2]), "recall clears projection and starts an escorted route home")
	_check(shop.sell_board_unit(cells[0].x, cells[0].y).ok and home.get_resident_state(ids[1]) == -1, "selling removes resident from board and run")

	var duplicate := _buy(shop, "noelle")
	if _check(duplicate > 0 and duplicate != ids[0] and shop.deploy_from_bench(shop.bench.size() - 1, 8, 1).ok, "deploy second same-name resident"):
		_check(home.get_resident_state(duplicate) == RESIDENTS.ResidentState.MARCH_TO_BOARD, "newly deployed duplicate starts marching")
		_check(_buy(shop, "noelle") == ids[0], "merge preserves existing deployed anchor identity")
		var anchor := shop.get_board_unit(cells[1].x, cells[1].y)
		_check(anchor.get("star", 0) == 2 and home.get_resident_state(duplicate) == -1 and home.get_resident_count() == 3, "merge removes consumed resident and keeps two-star owner")
		_check(home.get_resident_state(ids[0]) == RESIDENTS.ResidentState.ON_BOARD_READY and not view.is_plan_visible_for(ids[0]), "promotion in place keeps survivor ready and projection hidden")

	_check(shop.move_board_unit(cells[1].x, cells[1].y, 0, 0).ok and view.is_plan_visible_for(ids[0]), "last-minute move makes unfinished destination visible")
	day.advance_phase(shop)
	_check(day.get_phase() == DAY_PHASE.Phase.BATTLE and home.get_resident_state(ids[0]) == RESIDENTS.ResidentState.ON_BOARD_READY, "14:00 completes unfinished walk without simulation time")
	_check(home.get_resident_position(ids[0]).is_equal_approx(courtyard.grid_to_world(0, 0)) and not view.is_plan_visible_for(ids[0]), "instant battle snap uses current cell and hides projection")
	day.advance_phase(shop)
	_check(home.get_resident_state(ids[0]) == RESIDENTS.ResidentState.HOME_WALK and view.is_plan_visible_for(ids[0]), "rest sends deployed residents home and restores projection")
	home.step_logic(70.0)
	_check(home.get_resident_position(ids[0]).y >= 3.999 and home.get_resident_position(ids[2]).y >= 3.999, "returned and recalled residents reach the L1 floor")
	day.advance_phase(shop)
	_check(shop.day == 2 and view.is_plan_visible_for(ids[0]) and _stock_total(shop) == 622, "next morning preserves board plan and owned inventory")


func _test_instant_arrival_during_asset_load() -> void:
	var shop := SHOP.new()
	var day := DAY_PHASE.new()
	if not _check(shop.start_new_run(6).ok, "seed pre-load battle fixture"):
		return
	var courtyard := COURTYARD_SCENE.instantiate() as COURTYARD
	root.add_child(courtyard)
	var view := BOARD_VIEW.new()
	view.headless_logic_only = true
	courtyard.add_child(view)
	view.bind(shop, courtyard, day)
	var residents := RESIDENTS.new()
	root.add_child(residents)
	residents.bind(shop, courtyard, view, day)
	var bought := shop.buy_offer(0)
	if _check(bought.ok and shop.deploy_from_bench(0, 1, 0).ok, "plan a newly bought unit before any actor frame"):
		var id: int = bought.instance_id
		day.set_phase(DAY_PHASE.Phase.BATTLE_PREP)
		_check(residents._active.is_empty() and view.is_plan_visible_for(id), "preparation retains projection while the real VRM is pending")
		day.advance_phase(shop)
		_check(residents.get_resident_state(id) == RESIDENTS.ResidentState.ON_BOARD_READY and not view.is_plan_visible_for(id), "battle completes arrival even when the VRM is still pending")
	residents.free()
	courtyard.free()


func _stock_total(shop: SHOP) -> int:
	var total := 0
	for count in shop.pool_counts.values():
		total += int(count)
	for offer in shop.offers:
		if not offer.is_empty():
			total += 1
	for unit in shop.bench + shop.board:
		total += [1, 3, 9][int(unit.star) - 1]
	return total


func _buy(shop: SHOP, char_id: String) -> int:
	for attempt in 220:
		for i in shop.offers.size():
			if shop.offers[i].get("char_id") == char_id:
				var bought := shop.buy_offer(i)
				return int(bought.get("instance_id", 0))
		if not shop.refresh_shop(true).ok:
			return 0
	return 0


func _check(condition: bool, label: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)
	return condition
