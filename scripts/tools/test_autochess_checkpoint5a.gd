extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const DAY := preload("res://scripts/autochess/autochess_day_phase.gd")
const TERMINAL := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const RESIDENTS := preload("res://scripts/autochess/autochess_home_residents.gd")
const STORE := preload("res://scenes/island/l1_summoning_shop.tscn")
const COURTYARD := preload("res://scenes/island/l1_central_courtyard.tscn")

var _catalog := CATALOG.new()
var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "catalog and skill schema load"):
		_test_skill_roster()
		_test_factions()
		_test_death_splash()
		_test_aoe_and_line()
		_test_healing_and_sharing()
		_test_cooldown_and_execute()
		_test_turrets_and_dots()
		_test_qol()
		_test_bench_sell_recommendations()
	print("Autochess checkpoint 05A: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_skill_roster() -> void:
	var core_count := 0
	var archetypes := {}
	for unit in _catalog.get_units():
		var skill := _catalog.get_skill(unit.char_id)
		_check(not skill.is_empty() and skill.archetype == unit.skill_archetype, "custom skill " + str(unit.char_id))
		archetypes[skill.archetype] = true
		if int(unit.cost) in [1, 5] or unit.char_id in ["fu_xuan", "kafka"]:
			core_count += 1
	_check(core_count == 20 and archetypes.size() == 8, "original cohort persists and the roster spans all eight archetypes")
	var e := _engine([_row("himeko", 1, 3, 4)], [_row("layla", -1, 3, 5)])
	_unit(e, 1).cd = 1
	_check(e.step_tick().actions[0].skill_name == _catalog.get_unit("himeko").skill_name, "second batch supersedes the class template")


func _test_factions() -> void:
	# Compare against class-only baselines so a faction never inherits credit for a class tier.
	var fixtures := {
		"mondstadt": ["noelle", {"dodge": 0.08, "atk": 12.0}, {"dodge": 0.18, "atk": 28.0}, 2, 4],
		"liyue": ["shenhe", {"ap": 0.15}, {"ap": 0.35}, 2, 4],
		"inazuma": ["kirara", {"atk": 18.0, "cd": -1.0}, {"atk": 40.0}, 2, 4],
		"sumeru_fontaine": ["layla", {"ap": 0.20}, {"ap": 0.45}, 2, 3],
		"xianzhou": ["fu_xuan", {"reduction": 0.06}, {"reduction": 0.14}, 2, 4],
		"express_belobog": ["stelle", {}, {}, 0, 0],
		"stellaron_penacony": ["firefly", {}, {}, 2, 4],
		"zzz": ["caesar", {"atk": 15.0, "dodge": 0.06}, {"atk": 35.0, "dodge": 0.14, "cd": -1.0}, 2, 4],
	}
	for faction in fixtures:
		var spec: Array = fixtures[faction]
		for tier in [3, 5]:
			var many: Array = []
			for i in tier:
				many.append(_row(spec[0], i + 1, i, 4))
			var opposing := [_row("ellen", -1, 4, 5)]
			var ordinary := ENGINE.new(_catalog, false)
			ordinary.start_battle(many, opposing, 12)
			var enhanced := _engine(many, opposing)
			var base := _unit(ordinary, 1)
			var actual := _unit(enhanced, 1)
			var expected: Dictionary = spec[1 if tier == 3 else 2]
			var matched := true
			for key in expected:
				matched = matched and is_equal_approx(float(actual[key]) - float(base[key]), float(expected[key]))
			var faction_tier: Dictionary = enhanced._player_factions[faction]
			var combat: Dictionary = faction_tier.combat
			for key in combat:
				if key in ["opening_shield", "max_hp_add", "enemy_damage_reduction_subtract"]:
					continue
				matched = matched and is_equal_approx(float(actual.bonuses[key]), float(combat[key]))
			if combat.has("opening_shield"):
				var opening: float = ENGINE.scaled_stats(_catalog.get_unit(actual.char_id), 1).shield + actual.bonuses.opening_shield
				matched = matched and is_equal_approx(actual.shield, minf(actual.max_hp * 0.35, opening))
			if combat.has("max_hp_add"):
				matched = matched and is_equal_approx(actual.max_hp, base.max_hp * (1.0 + combat.max_hp_add))
			if combat.has("enemy_damage_reduction_subtract"):
				matched = matched and is_equal_approx(_unit(enhanced, -1).reduction, _unit(ordinary, -1).reduction - 0.10)
			_check(matched and faction_tier.count == tier, "%s %d combat modifiers" % [faction, tier])
			var reward := ENGINE.faction_rewards(enhanced._player_factions, true, 60, 6, 5, true)
			var refresh := 0 if faction != "express_belobog" else (1 if tier == 3 else 2)
			_check(reward.gold == spec[3 if tier == 3 else 4] and reward.free_refreshes == refresh, "%s %d economy modifiers" % [faction, tier])
			var shop := SHOP.new(_catalog)
			shop.start_new_run(3)
			var initial := shop.gold
			var applied := shop.record_battle_outcome(1, true, 6, 3, reward)
			var duplicate := shop.record_battle_outcome(1, false, 0, 0, {"gold": 500, "free_refreshes": 500})
			_check(applied.ok and not duplicate.applied and shop.gold == initial + 3 + reward.gold, "%s %d pays once" % [faction, tier])
			shop.advance_to_next_day()
			_check(shop.free_refreshes == 1 + refresh, "%s %d refresh credit at dawn" % [faction, tier])
	var enemies: Array = []
	for i in 5:
		enemies.append(_row("stelle", -1 - i, i, 5))
	var loss := _engine([], enemies).get_battle_status()
	_check(loss.finished and not loss.won and loss.faction_gold == 0 and loss.faction_free_refreshes == 0 and loss.enemy_faction_rewards.is_empty(), "enemy faction economy disabled by catalog")
	var savings: Dictionary = _catalog.get_synergy("liyue").tiers[1]
	_check(ENGINE.faction_rewards({"liyue": savings}, false, 29, 0, 0, false).gold == 2 and ENGINE.faction_rewards({"liyue": savings}, false, 30, 0, 0, false).gold == 3, "Liyue thresholds use entry savings")
	var deaths: Dictionary = _catalog.get_synergy("stellaron_penacony").tiers[0]
	_check(ENGINE.faction_rewards({"stellaron_penacony": deaths}, false, 0, 0, 1, false).gold == 1, "first death floor grants one gold")
	var boots := _engine([_row("ayaka", 1, 0, 4), _row("kirara", 2, 1, 4), _row("yoimiya", 3, 2, 4)], [_row("caesar", -1, 2, 5)])
	_check(_unit(boots, 1).cd == 1, "Inazuma initial cooldown never drops below one")


func _test_death_splash() -> void:
	var p := [_row("firefly", 1, 4, 4), _row("kafka", 2, 0, 0), _row("huahuo", 3, 1, 0), _row("black_swan", 4, 2, 0), _row("silver_wolf", 5, 3, 0)]
	var e := _engine(p, [_row("ellen", -1, 4, 5)])
	_unit(e, 1).hp = 1.0
	_unit(e, 1).shield = 0.0
	for ally in p:
		_unit(e, ally.instance_id).atk = 0.0
	_unit(e, -1).hp = 50.0
	_unit(e, -1).cd = 1
	var result := e.step_tick()
	var splash := _events(result.damages, "kind", &"death_splash")
	_check(result.deaths.size() == 2 and result.deaths[0].unit_id == 1 and result.deaths[1].unit_id == -1 and splash.size() == 1, "unified death wave precedes adjacent faction splash")
	if not splash.is_empty():
		_check(is_equal_approx(splash[0].amount, _unit(e, 1).max_hp * 0.12 * (1.0 - _unit(e, -1).reduction)), "splash uses dead unit max HP and target mitigation")
	_check(result.player_deaths == 1 and result.enemies_defeated == 1 and not result.first_kill_by_player and result.faction_gold == 1, "contested first kill and faction death payout recorded")


func _test_aoe_and_line() -> void:
	var e := _engine([_row("eula", 1, 4, 4)], [_row("layla", -1, 4, 5), _row("caesar", -2, 5, 6)])
	_unit(e, 1).cd = 1
	var cast := e.step_tick()
	_check(_events(cast.buffs, "kind", &"charge").size() == 1 and _events(cast.damages, "source_id", 1).is_empty(), "Eula schedules rather than resolving her blast at cast")
	var second := e.step_tick()
	var third := e.step_tick()
	_check(_events(second.buffs, "kind", &"aoe").is_empty() and _events(third.buffs, "kind", &"aoe").size() == 1 and _events(third.damages, "source_id", 1).size() >= 2, "Eula delayed 3x3 blast resolves two Ticks later")
	e = _engine([_row("raiden_shogun", 1, 4, 4)], [_row("layla", -1, 4, 5), _row("layla", -2, 4, 6), _row("layla", -3, 5, 6)])
	_unit(e, 1).cd = 1
	var line := _events(e.step_tick().damages, "source_id", 1)
	_check(line.size() == 2 and _events(line, "target_id", -2).size() == 1 and _events(line, "target_id", -3).is_empty(), "line cleave hits intervening tiles and excludes off-axis units")
	e = _engine([_row("kirara", 1, 4, 4)], [_row("layla", -1, 4, 5)])
	_unit(e, 1).cd = 1
	var push := e.step_tick()
	_check(_unit(e, -1).cell == Vector2i(4, 6) and _events(push.buffs, "kind", &"knockback").size() == 1, "knockback reserves an empty cell and emits displacement")


func _test_healing_and_sharing() -> void:
	var e := _engine([_row("barbara", 1, 4, 4), _row("layla", 2, 3, 4), _row("caesar", 3, 5, 4)], [_row("layla", -1, 4, 5)])
	_unit(e, 1).cd = 1
	for id in [1, 2, 3]:
		_unit(e, id).hp *= 0.6
	var cast := e.step_tick()
	_check(cast.heals.size() == 3 and _events(cast.buffs, "kind", &"hot").size() == 3, "group heal and deferred HOT apply to three allies")
	_check(e.step_tick().heals.size() == 3 and e.step_tick().heals.size() == 3, "HOT ticks twice, once per ally per Tick")

	e = _engine([_row("fu_xuan", 1, 3, 4), _row("layla", 2, 4, 4)], [_row("ellen", -1, 4, 5)])
	_unit(e, 1).cd = 1
	_unit(e, -1).cd = 1
	_unit(e, 2).shield = _unit(e, 2).max_hp * 0.35 - 5
	var shared := e.step_tick()
	var shares := _events(shared.buffs, "kind", &"damage_share")
	var shield := _events(shared.shields, "target_id", 2)
	_check(shares.size() == 1 and shares[0].target_id == 1 and is_equal_approx(shares[0].amount, _unit(e, -1).atk * 1.85 * 0.88 * 0.37), "Fu Xuan transfers 37 percent after mitigation and before shields")
	_check(shield.size() == 1 and is_equal_approx(shield[0].amount, 5.0), "custom shield respects 35 percent maximum")


func _test_cooldown_and_execute() -> void:
	var e := _engine([_row("raiden_shogun", 1, 4, 4), _row("layla", 2, 3, 4)], [_row("fu_xuan", -1, 4, 5)])
	_unit(e, 1).cd = 1
	_unit(e, 2).cd = 3
	var first := e.step_tick()
	_check(_unit(e, 2).cd == 2 and _events(first.actions, "unit_id", 2)[0].kind == &"basic", "team CD change does not affect the casting Tick")
	var later := e.step_tick()
	var actions := _events(later.actions, "unit_id", 2)
	_check(actions.size() == 1 and actions[0].kind == &"skill", "next Tick CD can yield one cast, with no reentrant action")
	e = _engine([_row("acheron", 1, 4, 4)], [_row("layla", -1, 4, 5), _row("fu_xuan", -2, 8, 8)])
	_unit(e, 1).cd = 1
	_unit(e, 1).skill_charge = 6
	_unit(e, -1).hp = 20.0
	_unit(e, -1).shield = 300.0
	var burst := e.step_tick()
	_check(_events(burst.damages, "kind", &"execute").size() == 1 and not _unit(e, -1).alive and _events(burst.damages, "target_id", -2).size() == 2, "charged burst executes low HP and hits surviving units twice")
	_check(_unit(e, 1).cd == _unit(e, 1).loop_cd and _events(burst.buffs, "kind", &"cd_reset").size() == 1, "kill refresh is queued with original current-Tick cooldown")
	e.step_tick()
	_check(_unit(e, 1).cd == 0, "queued kill refresh applies next Tick without bypassing charge")


func _test_turrets_and_dots() -> void:
	var e := _engine([_row("fischl", 1, 4, 4)], [_row("layla", -1, 4, 5)])
	_unit(e, 1).cd = 1
	_unit(e, 1).atk = 1.0
	var cast := e.step_tick()
	var spawned := _events(cast.summons, "kind", &"spawn")
	_check(spawned.size() == 1 and spawned[0].cell != Vector2i(4, 4) and spawned[0].cell != Vector2i(4, 5) and cast.player_alive == 1, "turret uses a free cell and does not count as population")
	for i in 3:
		var shoot := e.step_tick()
		_check(_events(shoot.summons, "kind", &"fire").size() == 1, "turret fires on active Tick %d" % (i + 1))
	_check(_events(e.step_tick().summons, "kind", &"expire").size() == 1, "turret expires and releases reservation")

	e = _engine([_row("kafka", 1, 4, 4)], [_row("fu_xuan", -1, 4, 5), _row("layla", -2, 6, 5)])
	_unit(e, 1).cd = 1
	_unit(e, 1).atk = 20.0
	var shock := e.step_tick()
	_check(_events(shock.dots, "kind", &"detonate").size() == 1 and _events(shock.buffs, "kind", &"dot").size() == 1, "Kafka applies and detonates new DOT")
	_unit(e, 1).cd = 1
	var detonation := e.step_tick()
	_check(_events(detonation.dots, "kind", &"dot").size() == 1 and _events(detonation.dots, "kind", &"detonate").size() == 2, "Kafka detonates each active layer once in addition to the regular pulse")
	_check(_events(e.step_tick().dots, "kind", &"dot").size() == 2, "detonation preserves the original DOT durations")


func _test_qol() -> void:
	var store := STORE.instantiate()
	root.add_child(store)
	var controller = store.get_node("ShopController")
	var shop: SHOP = controller.shop_system
	var day := DAY.new()
	controller.bind_day_phase(day)
	_check(controller._phase_button.mouse_filter == Control.MOUSE_FILTER_STOP and controller._hud_stats.text.contains("10:00"), "persistent HUD exposes clickable phase control")
	controller._phase_button.pressed.emit()
	_check(day.get_clock_text() == "11:00" and controller._hud_stats.text.contains("11:00"), "HUD click advances and updates phase")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_T
	controller._unhandled_input(key)
	_check(day.get_clock_text() == "12:00", "free-roam T advances to lunch")
	var courtyard := COURTYARD.instantiate()
	root.add_child(courtyard)
	var board := BOARD.new()
	board.headless_logic_only = true
	courtyard.add_child(board)
	board.bind(shop, courtyard, day)
	var terminal := TERMINAL.new()
	root.add_child(terminal)
	terminal.bind(shop, board, null, day)
	shop.gold = 100
	var bought: Dictionary = shop.buy_offer(0)
	_check(bought.ok and shop.deploy_from_bench(0, 2, 2).ok and shop.buy_offer(1).ok, "both tooltip surfaces have owned units")
	terminal.set_open(true)
	terminal.preview_hover_cell(Vector2i(2, 2))
	_check(terminal._tooltip.visible and terminal._tooltip.mouse_filter == Control.MOUSE_FILTER_IGNORE and terminal._tooltip_body.text.contains("攻击"), "board hover card displays stats and ignores input")
	var slot: Button = terminal._board_buttons[Vector2i(2, 2)]
	_check(not slot.tooltip_text.is_empty() and not terminal._tooltip_body.text.contains("计划投影中") and terminal._tooltip_body.text.contains("闪避") and terminal._tooltip_body.text.contains("减伤") and slot.get_tooltip(Vector2.ZERO).is_empty(), "one hover card shows unified dodge and mitigation stats without projection text")
	terminal.preview_hover_cell(TERMINAL.NO_CELL)
	terminal._bench_buttons[0].mouse_entered.emit()
	_check(terminal._tooltip.visible, "bench mouse-enter displays same hover card")
	terminal._bench_buttons[0].mouse_exited.emit()
	_check(not terminal._tooltip.visible, "mouse exit closes hover card")
	var data := terminal.format_unit_tooltip({"char_id": "fu_xuan", "star": 2})
	_check(data.name == "符玄" and data.stars == "★★" and data.cost == 4 and data.refund == 11 and data.synergies.contains("仙舟罗浮") and data.description.contains("37%") and is_equal_approx(data.stats.max_hp, 1060.0 * 1.52 * 1.68), "tooltip includes authoritative refund, traits and scaled stats")
	var waiting_id := str(shop.bench[0].char_id)
	var bench_cost := int(shop.get_unit_config(waiting_id).cost)
	var board_cost := int(shop.get_unit_config(shop.board[0].char_id).cost)
	_check(terminal._bench_buttons[0].rarity == bench_cost and terminal._board_buttons[Vector2i(2, 2)].rarity == board_cost, "board and bench share exact shop rarity palette")
	var gate := {"finished": false}
	day.battle_exit_guard = func() -> bool: return gate.finished
	terminal._on_advance_phase()
	_check(day.get_clock_text() == "13:00" and terminal.is_open(), "terminal advances into preparation")
	terminal._on_advance_phase()
	_check(day.get_clock_text() == "14:00" and not terminal.is_open() and not terminal._tooltip.visible, "terminal advance and top-right clock stay synchronized")
	terminal.set_open(true)
	_check(controller._phase_button.disabled and terminal._locked() and not controller.request_next_phase(), "both phase controls block a live fight")
	gate.finished = true
	day.advance_availability_changed.emit()
	_check(not controller._phase_button.disabled and day.can_advance_phase() and controller.request_next_phase(), "report unlocks both phase controls")
	_check(controller.request_next_phase() and day.get_clock_text() == "10:00" and shop.day == 2, "rest advances to next morning")
	terminal.free()
	courtyard.free()
	store.free()


func _test_bench_sell_recommendations() -> void:
	var shop := SHOP.new(_catalog)
	shop.start_new_run(81)
	var day := DAY.new()
	var host := Node3D.new()
	root.add_child(host)
	var courtyard := COURTYARD.instantiate()
	host.add_child(courtyard)
	var board := BOARD.new()
	board.headless_logic_only = true
	courtyard.add_child(board)
	board.bind(shop, courtyard, day)
	var residents := RESIDENTS.new()
	residents.name = "AutochessHomeResidents"
	residents.headless_logic_only = true
	host.add_child(residents)
	residents.bind(shop, courtyard, board, day)
	var terminal := TERMINAL.new()
	host.add_child(terminal)
	terminal.bind(shop, board, null, day)
	shop.gold = 100
	_buy_sell_fixture(shop, "noelle")
	_check(terminal.get_bench_sell_recommendations().is_empty(), "empty board never recommends selling")
	_check(shop.deploy_from_bench(0, 0, 0).ok, "deploy the reference defender")
	for id in ["miyabi", "lynette", "ningguang", "ningguang", "ningguang", "ellen", "ellen", "nicole", "noelle", "barbara"]:
		_buy_sell_fixture(shop, id)
	if not _check(shop.bench.size() == 8 and shop.bench[2].star == 2, "fixture fills the bench with a merged two-star unit"):
		host.free()
		return
	var borrowed_id := int(shop.bench[5].instance_id)
	residents.set_h_performance_borrowed(borrowed_id, true)
	terminal.set_open(true)
	var ranked := terminal.get_bench_sell_recommendations()
	if _check(ranked.map(func(row): return row.bench_index) == [1, 0],
		"unrelated 1G ranks before 5G, while high star, both pair types, borrowed and related units are protected"):
		_check(ranked[0].reason.contains("与场上羁绊无关") and ranked[0].refund == 1
			and ranked[1].refund == 5, "recommendations expose the reason and authoritative refund")
	var first: Button = terminal._bench_buttons[1]
	var second: Button = terminal._bench_buttons[0]
	var quick: Button = terminal._sell_recommended
	_check(first.badge.contains("可售") and second.badge.contains("可售")
		and not terminal._bench_buttons[2].badge.contains("可售")
		and first.get_theme_stylebox("normal") == terminal._styles.sale_full
		and not quick.disabled, "full bench highlights the top two and the quick sale")
	first.mouse_entered.emit()
	_check(terminal._tooltip_body.text.contains("与场上羁绊无关") and terminal._tooltip_body.text.contains("返还 1G"),
		"recommended bench hover displays reason and refund")
	first.mouse_exited.emit()
	terminal.preview_hover_cell(Vector2i(0, 0))
	_check(not terminal._tooltip_body.text.contains("推荐出售"), "board hover never recommends sale")
	terminal.preview_hover_cell(TERMINAL.NO_CELL)
	residents.set_h_performance_borrowed(borrowed_id, false)
	_check(terminal.get_bench_sell_recommendations().map(func(row): return row.bench_index) == [1, 5, 0]
		and terminal._bench_buttons[5].badge.contains("可售") and not second.badge.contains("可售"),
		"a released unit is ranked immediately with a stable tie-break and only two badges")
	residents.set_h_performance_borrowed(borrowed_id, true)
	var cash := shop.gold
	var stock := int(shop.pool_counts.lynette)
	var board_id := int(shop.board[0].instance_id)
	_check(quick.text.contains("琳妮特 +1G") and not quick.disabled, "quick button names the top unit and refund")
	quick.pressed.emit()
	_check(shop.gold == cash and terminal._selected_id != 0,"suggestion only selects a piece")
	terminal._sell.pressed.emit()
	_check(shop.gold == cash and terminal._sell.text.contains("确认"),"first sale click only arms confirmation")
	terminal._sell.pressed.emit()
	_check(shop.gold == cash + 1 and shop.pool_counts.lynette == stock + 1 and shop.bench.size() == 7
		and shop.board[0].instance_id == board_id and residents.is_h_performance_borrowed(borrowed_id),
		"click refunds gold, returns one copy, frees one slot and preserves board and borrowed units")
	_check(quick.text.contains("%s +5G" % shop.get_unit_config("miyabi").display_name)
		and not quick.disabled
		and terminal._bench_buttons[7].disabled and terminal._notice.text.contains("返还 1G"),
		"quick sale refreshes the ranking, notice and full-bench emphasis")
	shop.battle_roster_locked = true
	shop.state_changed.emit()
	quick.pressed.emit()
	_check(quick.disabled and shop.bench.size() == 7 and shop.gold == cash + 1, "quick sale respects the battle roster lock")
	shop.battle_roster_locked = false
	shop.start_new_run(81)
	shop.gold = 100
	_buy_sell_fixture(shop, "noelle")
	shop.deploy_from_bench(0, 0, 0)
	for id in ["barbara", "shenhe", "eula"]:
		_buy_sell_fixture(shop, id)
	_check(terminal.get_bench_sell_recommendations().is_empty() and quick.disabled
		and quick.text == "选中我方棋子后可出售", "faction-only or class-only links under the final tier are all protected")

	shop.start_new_run(81)
	shop.gold = 100
	shop.level = 6
	var mondstadt := ["noelle", "eula", "rosaria", "fischl", "mona"]
	for i in mondstadt.size():
		_buy_sell_fixture(shop, mondstadt[i])
		shop.deploy_from_bench(0, i, 0)
	for id in ["barbara", "furina", "tingyun"]:
		_buy_sell_fixture(shop, id)
	ranked = terminal.get_bench_sell_recommendations()
	_check(ranked.map(func(row): return row.bench_index) == [2, 1, 0]
		and ranked.back().reason.contains("已满档"), "unrelated units outrank a cheap unit linked only to a capped faction")
	shop.deploy_from_bench(2, 5, 0)
	_check(terminal.get_bench_sell_recommendations().is_empty(), "a capped faction cannot override progress in the other trait")

	shop.start_new_run(81)
	shop.gold = 100
	shop.level = 6
	var defenders := ["noelle", "shenhe", "kirara", "layla", "fu_xuan", "stelle"]
	for i in 5:
		_buy_sell_fixture(shop, defenders[i])
		shop.deploy_from_bench(0, i, 0)
	_buy_sell_fixture(shop, "caesar")
	_check(terminal.get_bench_sell_recommendations().is_empty(), "a 5/6 class still has useful progress")
	_buy_sell_fixture(shop, defenders[5])
	shop.deploy_from_bench(1, 5, 0)
	ranked = terminal.get_bench_sell_recommendations()
	_check(ranked.size() == 1 and ranked[0].priority == 1, "fully capped class becomes a secondary recommendation")
	host.free()


func _buy_sell_fixture(shop: SHOP, id: String) -> void:
	var offer := shop.offers[0]
	shop.offers[0] = {"char_id": id, "cost": shop.get_unit_config(id).cost}
	shop.pool_counts[id] -= 1
	_check(shop.buy_offer(0).ok, "recommendation fixture buys " + id)
	shop.offers[0] = offer


func _engine(allies: Array, foes: Array) -> ENGINE:
	var engine := ENGINE.new(_catalog)
	engine.start_battle(allies, foes, 17, 60)
	for unit in engine._units:
		unit.move = 0
	return engine


func _unit(engine: ENGINE, id: int) -> Dictionary:
	for unit in engine._units:
		if unit.id == id:
			return unit
	return {}


func _events(events: Array, key: String, value: Variant) -> Array:
	return events.filter(func(event: Dictionary) -> bool: return event.get(key) == value)


func _row(id: String, instance: int, x: int, y: int) -> Dictionary:
	return {"char_id": id, "instance_id": instance, "x": x, "y": y, "star": 1}


func _check(condition: bool, text: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: ", text)
	return condition