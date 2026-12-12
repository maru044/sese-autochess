extends SceneTree
## Godot --headless --path <project> -s res://scripts/tools/test_autochess_checkpoint20.gd
const AI := preload("res://scripts/autochess/autochess_ai_opponent.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const TACTICS := preload("res://scripts/autochess/autochess_ai_tactics.gd")
const CHECKPOINT := preload("res://scripts/autochess/autochess_run_checkpoint.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const PHASE := preload("res://scripts/autochess/autochess_day_phase.gd")
const BOARD := preload("res://scripts/autochess/autochess_board_3d_view.gd")
const HOME := preload("res://scripts/autochess/autochess_home_residents.gd")
const SLOTS := preload("res://scripts/autochess/autochess_daily_slot_coordinator.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const TERM := preload("res://scripts/autochess/autochess_tactical_terminal.gd")
const COURT := preload("res://scenes/island/l1_central_courtyard.tscn")
const PRESETS := "res://data/autochess/ai_opponent_presets.json"
const DIFFICULTIES := ["casual","standard","hard","nightmare"]
const CUSTOM_MULTIPLIERS := [0.88, 1.0, 1.10, 1.22]
const REPORT_DAYS := [3, 5, 8]
const CAMPAIGNS := ["casual", "standard", "hard", "hard", "nightmare"]
const RIVALS := [1, 2, 1, 4, 3]
const MATCHES := [Vector2i(0, 1), Vector2i(1, 2), Vector2i(3, 4)]
const PAIRED_SEEDS := 48
var passed := 0
var _benchmark_ms: Array[float] = []
var _samples := PAIRED_SEEDS
var _seed_start := 7200
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok:bool, label:String) -> bool:
	if ok:passed+=1
	else:
		failed+=1
		push_error("CP20: "+label)
	return ok

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for argument: String in args:
		if argument.begins_with("--seeds="):
			_samples = maxi(1, int(argument.get_slice("=", 1)))
		if argument.begins_with("--seed-start="):
			_seed_start = int(argument.get_slice("=", 1))
	if "--bench-only" not in args:
		test_config_seed_save()
		test_scouting_and_checkpoint()
		test_stat_multipliers()
		test_prediction_and_economy()
		await test_real_board()
	if "--fixtures-only" not in args:
		test_economy_and_growth("--bench-only" not in args)
	for i in 4:await process_frame
	var n:=int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	check(n==0,"zero orphan nodes after fixture teardown, got %d" % n)
	print("Autochess checkpoint 20: %d/%d PASS, orphans=%d" % [passed,passed+failed,n])
	quit(int(failed>0))

func test_config_seed_save() -> void:
	var cfg:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(PRESETS))
	check(cfg.get("schema")==1 and cfg.get("default_difficulty")=="standard","configuration version and default")
	check(cfg.difficulties.size()==4 and cfg.archetypes.size()==5,"four difficulties, five archetypes")
	var ai:=AI.new()
	var twin:=AI.new()
	var choices:={}
	for seed_value in range(15,41):
		check(ai.start_new_run(seed_value).ok and twin.start_new_run(seed_value).ok,"seed starts %d" % seed_value)
		var info:=ai.get_archetype_info()
		choices[info.id]=true
		check(info==twin.get_archetype_info() and ai.get_difficulty_id()=="standard","repeatable draft %d" % seed_value)
		for class_id in info.preferred_classes:
			check(class_id in CATALOG.CLASS_IDS,"valid class id: "+str(class_id))
	check(choices.size()>=3,"different seeds naturally draw multiple archetypes")
	check(ai.list_difficulties().size()==4 and not ai.set_difficulty("invalid"),"difficulty listing and validation")
	for item:Dictionary in ai.list_difficulties():
		check(str(item.id) in DIFFICULTIES and not str(item.name).is_empty(),"named difficulty "+str(item.id))
	var forced:=str(choices.keys()[0])
	ai.start_new_run(307,"hard",forced)
	check(ai.get_archetype_info().id==forced and ai.get_locked_wave_for_day(1).is_empty(),"forced archetype does not reveal a morning wave")
	var locked:=ai.decide_day(1)
	if not check(not locked.is_empty(),"day one drafted"):return
	var stable:=locked.duplicate(true)
	locked[0].x=-77
	var copy:=ai.get_locked_wave_for_day(1)
	copy[0].char_id="unowned_unit"
	check(ai.decide_day(1)==stable and ai.get_locked_wave_for_day(1)==stable,"decision and nested read copies cannot mutate lock")
	var save:Dictionary=JSON.parse_string(JSON.stringify(ai.snapshot()))
	check(twin.restore_snapshot(save) and twin.get_locked_wave_for_day(1)==stable and twin.get_archetype_info().id==forced,"JSON round-trip restores locked day and archetype")
	for day in range(1,5):
		ai.record_battle_result(day,day%2==0,3)
		twin.record_battle_result(day,day%2==0,3)
		check(ai.decide_day(day+1)==twin.decide_day(day+1) and ai.shop.offers==twin.shop.offers and ai.shop.gold==twin.shop.gold,"JSON restored opponent retains future RNG and economy day %d" % (day+1))
	ai.start_new_run(307)
	check(ai.get_locked_wave_for_day(1).is_empty() and ai.decided_day<1 and ai.shop.day==1,"new run clears old roster, economy, and decisions")

func test_stat_multipliers() -> void:
	var engine:=ENGINE.new()
	var enemies:Array[Dictionary]=[{"char_id":"noelle","star":2,"instance_id":-1,"x":4,"y":5}]
	var allies:Array[Dictionary]=[{"char_id":"noelle","star":2,"instance_id":1,"x":4,"y":4}]
	var initial:Dictionary=engine.preview_enemy_stats(enemies)[-1]
	for factor:float in CUSTOM_MULTIPLIERS:
		engine.enemy_stat_multiplier=factor
		var preview:Dictionary=engine.preview_enemy_stats(enemies)[-1]
		check(engine.start_battle(allies,enemies,13),"starts battle at multiplier %.2f" % factor)
		for u in engine.get_units():
			var target:float=factor if u.side==&"enemy" else 1.
			check(is_equal_approx(float(u.max_hp),initial.max_hp*target) and is_equal_approx(float(u.atk),initial.atk*target),"base HP and ATK multiplied exactly once; ally unchanged")
			if u.side==&"enemy":
				check(u.max_hp==preview.max_hp and u.hp==preview.hp and u.atk==preview.atk and u.ap==initial.ap,"preview and real battle agree at %.2f" % factor)
	engine.enemy_stat_multiplier=0.
	var floor_stats:Dictionary=engine.preview_enemy_stats(enemies)[-1]
	check(floor_stats.max_hp==1. and floor_stats.hp==1. and floor_stats.atk==1.,"HP/ATK minimum one")

func test_prediction_and_economy() -> void:
	var ai := AI.new()
	var plain := AI.new()
	ai.start_new_run(72, "nightmare", "bastion")
	plain.start_new_run(72, "nightmare", "bastion")
	plain._difficulties.nightmare.lookahead_trials = 0
	var scene := ENGINE.new()
	var forecast := ENGINE.new()
	var wake := ai.decide_day(1)
	plain.decide_day(1)
	check(ai.get_decision_report().lookahead_trials > 0 and ai.shop._rng.state == plain.shop._rng.state,
		"nightmare trials leave the shop random stream unchanged")
	if not ai.get_decision_report().get("forecast_purchase", false):
		check(ai.shop.gold == plain.shop.gold and ai.shop.offers == plain.shop.offers and ai.shop.pool_counts == plain.shop.pool_counts,
			"predictions without a committed purchase leave the market unchanged")
	var chance_low := ai._roll_chance("noelle", 4)
	var chance_high := ai._roll_chance("noelle", 6)
	check(chance_low > chance_high and is_zero_approx(ai._roll_chance("raiden_shogun", 6)),
		"roll valuation obeys shop tier odds and locked rarity")
	ai.shop.pool_counts["noelle"] = 0
	for i in ai.shop.offers.size():
		if str(ai.shop.offers[i].get("char_id", "")) == "noelle":
			ai.shop.offers[i] = {}
	check(is_zero_approx(ai._roll_chance("noelle", 4)), "a depleted shop target has zero hit chance")
	check(ai._top_tier("defender", 6).opening_shield == 520 and ai._top_tier("defender", 3).opening_shield == 240,
		"higher tier replaces the lower tier rather than accumulating it")
	var reference := TACTICS.as_side(scene.get_wave(4), false)
	for seed_value in range(211, 219):
		check(scene.start_battle(reference, wake, seed_value) and forecast.start_battle(reference, wake, seed_value),
			"presentation and prediction can start the same seeded fight")
		var score := forecast.resolve_prediction()
		var last := scene.get_battle_status()
		while not scene.finished:
			last = scene.step_tick()
		var health := scene._team_health(&"player") - scene._team_health(&"enemy")
		check((score.x > 0.0) == (scene.winner == &"player") and score.y == int(last.player_alive) - int(last.enemy_alive)
			and is_equal_approx(score.z, health) and forecast.get_units() == scene.get_units()
			and forecast._rng.state == scene._rng.state, "prediction and live battle resolve identical actions and RNG")


func _legal(ai:AI,wave:Array[Dictionary]) -> bool:
	if wave.is_empty() or wave.size()!=ai.shop.board.size() or wave.size()>ai.shop.level:return false
	var coords:={};var ids:={};var expected:={};var got:={}
	for u in ai.shop.board:
		var ident:="%s:%d" % [u.char_id,int(u.get("star",1))]
		expected[ident]=int(expected.get(ident,0))+1
	for u in wave:
		var cell:=Vector2i(u.x,u.y)
		if int(u.instance_id)>=0 or ids.has(u.instance_id) or coords.has(cell) or cell.x<0 or cell.x>9 or cell.y<5 or cell.y>8:return false
		if int(u.star) not in [1,2,3] or ai.shop.get_unit_config(u.char_id).is_empty():return false
		if ai.get_difficulty_id() == "casual":
			var role := str(ai.shop.get_unit_config(u.char_id).class_id)
			if role in ["defender", "warrior"] and cell.y != 5:return false
			if role in ["sniper", "caster", "support"] and cell.y < 7:return false
			if role == "striker" and cell.y != 6:return false
		ids[u.instance_id]=true;coords[cell]=true
		var ident:="%s:%d" % [u.char_id,int(u.star)]
		got[ident]=int(got.get(ident,0))+1
	return expected==got


func test_scouting_and_checkpoint() -> void:
	var ai := AI.new()
	var clone := AI.new()
	ai.start_new_run(127, "hard", "bastion")
	ai.decide_day(1)
	var player := SHOP.new()
	player.start_new_run(69)
	player.buy_offer(0)
	player.deploy_from_bench(0, 3, 4)
	var board := player.board.duplicate(true)
	check(ai.record_player_opening(1, board), "records a legal player's battle opening")
	board[0].x = 8
	check(ai.record_player_opening(1, board) and ai.get_scout_snapshot().rows[0].x == 3,
		"same-day replay cannot overwrite the locked opening")
	check(not ai.record_player_opening(2, board) and not ai.record_player_opening(0, board),
		"rejects out-of-order openings")
	var snapshot := ai.snapshot()
	check(clone.restore_snapshot(JSON.parse_string(JSON.stringify(snapshot))) and clone.get_scout_snapshot() == ai.get_scout_snapshot(),
		"JSON round-trip preserves day and cells")
	var malformed := snapshot.duplicate(true)
	malformed.scouting.rows[0].y = 6
	check(not clone.restore_snapshot(malformed), "rejects cells on the enemy half")
	malformed = snapshot.duplicate(true)
	malformed.scouting.day = 2
	check(not clone.restore_snapshot(malformed), "rejects a snapshot from a future day")
	malformed = snapshot.duplicate(true)
	malformed.scouting.rows.append(malformed.scouting.rows[0].duplicate())
	check(not clone.restore_snapshot(malformed), "rejects duplicate scouting cells and identities")
	var legacy := snapshot.duplicate(true)
	legacy.schema = 1
	legacy.erase("strategy_id")
	legacy.erase("scouting")
	check(clone.restore_snapshot(legacy) and clone.get_scout_snapshot().day == 0, "legacy checkpoint has no scouting history")
	var phase := PHASE.new()
	var payload := CHECKPOINT.capture(player, phase, ai)
	var saved := CHECKPOINT.restore_startup(payload, player, phase)
	check(saved != null and saved.get_scout_snapshot() == ai.get_scout_snapshot(), "run checkpoint restores scouting")
	check(ai.get_decision_report().intel_day == 0 and ai.decide_day(2).size() > 0 and ai.get_decision_report().intel_day == 1,
		"day one uses generic templates and day two sees only yesterday")
	ai.decide_day(3)
	check(ai.get_decision_report().intel_day == 0, "skipped battle history expires")
	ai.start_new_run(127)
	check(ai.get_scout_snapshot().day == 0, "new run resets scouting")


func test_economy_and_growth(assert_gradient: bool) -> void:
	var shop := SHOP.new()
	shop.start_new_run(914)
	var saved_gold := shop.gold
	var saved_pool := shop.pool_counts.duplicate(true)
	var saved_offers := shop.offers.duplicate(true)
	var catalog := CATALOG.new()
	var engine := ENGINE.new(catalog)
	var totals := {}
	var markets := {}
	var duel_totals := {}
	var aggregate_wins := Vector3.ZERO
	var pivot_total := 0
	var turns := 0
	var market_ms := 0.0
	var trials_ms := 0.0
	for day: int in REPORT_DAYS:
		totals[day] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		markets[day] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		duel_totals[day] = Vector3.ZERO
	for run in _samples:
		var opponents: Array[AI] = []
		var seed_value := _seed_start + run
		for label: String in CAMPAIGNS:
			var bot := AI.new()
			var config: Dictionary = bot._difficulties[label]
			check(bot.start_new_run(seed_value, label).ok and bot.shop != shop and bot.get_stat_multiplier() == 1.0,
				"independent shop and neutral combat: " + label)
			check(int(config.lookahead_trials) == 0 if label != "nightmare" else int(config.lookahead_trials) in range(12, 25),
				"only nightmare has bounded lookahead")
			opponents.append(bot)
		for day in range(1, 9):
			var waves: Array[Array] = []
			for i in opponents.size():
				var bot := opponents[i]
				var label: String = CAMPAIGNS[i]
				var report_index := DIFFICULTIES.find(label)
				var started := Time.get_ticks_usec()
				var wave := bot.decide_day(day)
				if label == "nightmare":
					_benchmark_ms.append(float(Time.get_ticks_usec() - started) / 1000.0)
					market_ms += bot._market_usec / 1000.0
					trials_ms += bot._lookahead_usec / 1000.0
				check(_legal(bot, wave), "legal owned formation day %d, %s, seed %d" % [day, label, seed_value])
				var report := bot.get_decision_report()
				pivot_total += int(report.get("pivoted", false))
				check(report.bonus_daily_gold == 0 and report.bonus_daily_exp == 0 and report.bonus_free_refreshes == 0,
					"daily parity for %s" % label)
				check(int(report.get("lookahead_trials", 0)) == 0 if label != "nightmare" else int(report.lookahead_trials) in range(2, 25, 2),
					"each trial uses paired sides")
				waves.append(wave)
				if day in REPORT_DAYS:
					var panel := 0.0
					for unit: Dictionary in engine.preview_enemy_stats(wave).values():
						panel += float(unit.max_hp) + 6.0 * float(unit.atk)
					var upgraded := wave.filter(func(unit: Dictionary) -> bool: return int(unit.star) >= 2).size()
					var weight := 0.5 if label == "hard" else 1.0
					totals[day][report_index] += weight * Vector3(bot.shop.level, upgraded, panel)
					markets[day][report_index] += weight * Vector3(bot.shop.gold, report.paid_refreshes, bot.shop.bench.size())
			if day in REPORT_DAYS:
				var wins := Vector3.ZERO
				for i in MATCHES.size():
					var seed := hash([seed_value, day, &"policy_comparison"])
					var match_up: Vector2i = MATCHES[i]
					var stronger := waves[match_up.y]
					var weaker := waves[match_up.x]
					var first := TACTICS.play(engine, TACTICS.as_side(stronger, false), TACTICS.as_side(weaker, true), seed)
					var second := TACTICS.play(engine, TACTICS.as_side(weaker, false, true), TACTICS.as_side(stronger, true, true), seed)
					wins[i] = float(first.x > 0.0) + float(second.x < 0.0)
				duel_totals[day] += wins
				aggregate_wins += wins
				turns += 2
			for i in opponents.size():
				var bot := opponents[i]
				check(bot.record_player_opening(day, TACTICS.as_side(waves[RIVALS[i]], false)), "records opening for the next day")
				var before := bot.shop.gold
				# Hold settlement income constant to isolate decision quality from reward snowballing.
				bot.record_battle_result(day, (seed_value + 2 * day) % 5 < 2, 2 + (seed_value + day) % 4)
				var settled := bot.shop.gold
				var outcome := bot.shop.get_battle_outcome(day)
				bot.record_battle_result(day, false, 9)
				check(settled == before + int(outcome.bounty_gold) and bot.shop.gold == settled, "mirrored normal income settles once")
	for day: int in REPORT_DAYS:
		for i in DIFFICULTIES.size():
			var mean: Vector3 = totals[day][i] / _samples
			var market: Vector3 = markets[day][i] / _samples
			print("CP20 D%d %s Level=%.2f 2star+=%.2f Panel=%.2f Gold=%.2f Paid=%.2f Bench=%.2f" %
				[day, DIFFICULTIES[i], mean.x, mean.y, mean.z, market.x, market.y, market.z])
		var rates: Vector3 = duel_totals[day] * 100.0 / (2 * _samples)
		print("CP20 D%d mirror wins standard/casual=%.2f%% hard/standard=%.2f%% nightmare/hard=%.2f%%" %
			[day, rates.x, rates.y, rates.z])
		if assert_gradient:
			check(rates.x > 50.0 and rates.y > 50.0 and rates.z > 50.0,
				"each higher policy wins most mirror games on Day %d" % day)
	var averages := aggregate_wins * 100.0 / turns
	print("CP20 %d seeds, %d results per pairing: standard/casual=%.2f%% hard/standard=%.2f%% nightmare/hard=%.2f%%" %
		[_samples, turns, averages.x, averages.y, averages.z])
	_benchmark_ms.sort()
	var mean_ms := 0.0
	for elapsed: float in _benchmark_ms:
		mean_ms += elapsed / _benchmark_ms.size()
	var p95_ms := _benchmark_ms[ceili(0.95 * _benchmark_ms.size()) - 1]
	print("CP20 nightmare decision mean=%.2fms P95=%.2fms (n=%d), pivots=%d" % [mean_ms, p95_ms, _benchmark_ms.size(), pivot_total])
	print("CP20 mean market=%.2fms trials=%.2fms" % [market_ms / _benchmark_ms.size(), trials_ms / _benchmark_ms.size()])
	if assert_gradient:
		check(averages.x >= 55.0 and averages.y >= 55.0 and averages.z >= 55.0,
			"every higher strategy wins at least 55 percent of the aggregate mirror games")
	check(shop.gold == saved_gold and shop.pool_counts == saved_pool and shop.offers == saved_offers,
		"AI scouting and simulations leave the player economy unchanged")


func test_real_board() -> void:
	var world:=Node3D.new();root.add_child(world)
	var shop:=SHOP.new();shop.start_new_run(148)
	shop.gold=50
	shop.buy_offer(0);shop.deploy_from_bench(0,4,4)
	var day:=PHASE.new()
	var slots:=SLOTS.new();slots.load_data()
	var court:BOARD.COURTYARD=COURT.instantiate()
	court.position=HOME.L1_ORIGIN;world.add_child(court)
	var board:=BOARD.new();court.add_child(board)
	var ai:=AI.new();ai.start_new_run(148,"standard","bastion")
	board.set_ai_opponent(ai);board.bind(shop,court,day)
	var home:=HOME.new();home.headless_logic_only=true;world.add_child(home);home.bind(shop,court,board,day,slots)
	var terminal:=TERM.new();world.add_child(terminal);terminal.bind(shop,board,null,day,home)
	var director:=DIRECTOR.new();world.add_child(director);director.bind(shop,day,home,board,court)
	terminal.set_open(true)
	var morning_label:=terminal._enemy_traits.text
	for i in 10:board.get_enemy_wave();board.get_enemy_stats(-1)
	check(board.is_enemy_intel_hidden() and board.get_enemy_wave().is_empty() and home.get_enemy_visitors().is_empty(),"10:00 has no simulated wave or live guest")
	check(board._wanted.keys().all(func(id):return id>0) and board._active.keys().all(func(id):return id>0) and ai.decided_day<1,"10:00 repeated reads never decide or create a crimson hologram")
	check(terminal._difficulty_row.visible and terminal._difficulty.item_count==4 and morning_label=="11:00 敌方降临后揭晓","real TAB terminal gives four configured settings and hides morning intel")
	if terminal._difficulty.item_count!=4:
		world.queue_free()
		return
	terminal._difficulty.item_selected.emit(2)
	check(ai.get_difficulty_id()=="hard" and ai.decided_day<1,"morning selector does not operate the shop")
	day.advance_phase(shop)
	var wave:=board.get_enemy_wave()
	if not check(day.get_clock_text()=="11:00" and _legal(ai,wave) and not board.is_enemy_intel_hidden(),"first crossing of 11 locks player's actual opponent"):
		world.queue_free();return
	var expected:=wave.duplicate(true);var guests:=home.get_enemy_visitors()
	check(guests.size()==wave.size(),"actual villa has as many live guests as the locked roster")
	for u in wave:
		check(guests.any(func(g:Dictionary):return g.enemy_id==u.instance_id and g.char_id==u.char_id and g.star==u.star and g.instance_id==HOME.enemy_visitor_id(u.instance_id)),"visitor identity agrees with lock: "+str(u.char_id))
	var deadline:=Time.get_ticks_msec()+18000
	while board._active.size()<wave.size()+shop.board.size() and Time.get_ticks_msec()<deadline:await process_frame
	check(wave.all(func(u:Dictionary):return board.is_plan_visible_for(u.instance_id) and board._active.has(u.instance_id)),"11:00 crimson projections physically load and are visible")
	check(terminal._enemy_traits.text.contains("今日敌方羁绊"),"TAB reveals intel after arrival")
	var first_id:=int(wave[0].instance_id)
	var prev:=board.get_enemy_stats(first_id);var treasury:=ai.shop.gold
	terminal._difficulty.item_selected.emit(3)
	var peak:=board.get_enemy_stats(first_id)
	check(board.get_enemy_wave()==expected and ai.shop.gold==treasury and peak.max_hp==prev.max_hp and peak.atk==prev.atk and ai.get_difficulty_id()=="nightmare","change after lock preserves scouting attributes, economy and placement")
	day.advance_phase(shop);day.advance_phase(shop)
	check(day.get_clock_text()=="13:00" and board.get_enemy_wave()==expected and home.get_enemy_visitors().map(func(g:Dictionary):return g.enemy_id)==guests.map(func(g:Dictionary):return g.enemy_id),"noon and prep preserve arrivals, unit IDs and cells")
	day.advance_phase(shop)
	check(director.state!=DIRECTOR.State.INACTIVE,"14:00 actual 3D battle starts")
	check(ai.get_scout_snapshot().day == 1 and ai.get_scout_snapshot().rows[0].instance_id == shop.board[0].instance_id,
		"the real director records the player's opening after the board lock")
	var actual:={}
	for u:Dictionary in director._initial:
		if u.side==&"enemy":actual[u.id]=u
	for u in expected:
		var id:=int(u.instance_id);var preview:=board.get_enemy_stats(id)
		check(actual.has(id) and actual[id].char_id==u.char_id and actual[id].star==u.star and actual[id].max_hp==preview.max_hp and actual[id].hp==preview.hp and actual[id].atk==preview.atk,"actual 14:00 HP, max HP and ATK match scouting: "+str(u.char_id))
	terminal._difficulty.item_selected.emit(0)
	check(director._engine.get_units().any(func(u:Dictionary):return u.id==first_id and u.max_hp==peak.max_hp and u.atk==peak.atk),"changing difficulty cannot mutate fighters already in combat")
	director.resolve_remaining();director.enter_rest()
	var player_result:=shop.get_battle_outcome(1);var opponent_result:=ai.shop.get_battle_outcome(1)
	check(day.get_phase()==PHASE.Phase.POST_BATTLE_REST and not player_result.is_empty() and not opponent_result.is_empty(),"both independent shops settle in the real director")
	if not player_result.is_empty() and not opponent_result.is_empty():
		check(opponent_result.won!=player_result.won and opponent_result.enemies_defeated==director.post_battle_roster.fallen_allies.size(),"AI gets opposing winner and actual defeated player pieces")
	var settled:=ai.shop.gold;director.enter_rest()
	check(ai.shop.gold==settled,"director cannot settle the opponent twice")
	day.advance_phase(shop)
	check(shop.day==2 and board.get_enemy_wave().is_empty() and home.get_enemy_visitors().is_empty() and ai.decided_day==1,"day two morning hides yesterday's wave without deciding")
	terminal._difficulty.item_selected.emit(3)
	var expected_ai := AI.new()
	check(expected_ai.restore_snapshot(ai.snapshot()), "independent arrival oracle restores the same opponent")
	var expected_wave := expected_ai.decide_day(2)
	check(board._morning_draft != null and board.get_enemy_wave().is_empty() and ai.decided_day == 1,
		"nightmare's background work keeps the enemy hidden until arrival")
	var warm_deadline := Time.get_ticks_msec() + 5000
	while board._morning_draft != null and board._morning_draft.is_alive() and Time.get_ticks_msec() < warm_deadline:
		await process_frame
	var arrival_started := Time.get_ticks_usec()
	day.advance_phase(shop)
	var publish_ms := float(Time.get_ticks_usec() - arrival_started) / 1000.0
	print("CP20 warmed live 11:00 publication %.2fms" % publish_ms)
	check(ai.decided_day == 2 and ai.shop.day == 2 and board.get_enemy_wave() == expected_wave
		and board._morning_draft == null, "warmed 11:00 publishes the same seeded result and joins the worker")
	terminal.set_open(false)
	world.queue_free()

