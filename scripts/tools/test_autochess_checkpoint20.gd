extends SceneTree
## Godot --headless --path <project> -s res://scripts/tools/test_autochess_checkpoint20.gd
const AI := preload("res://scripts/autochess/autochess_ai_opponent.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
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
const MULTIPLIERS := [.88,1.,1.10,1.22]
const BONUS_GOLD := [0,0,2,4]
const FREE_ROLLS := [0,0,1,2]
const BONUS_XP := [0,0,0,2]
const PAIRED_SEEDS := 48
var passed := 0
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
	test_config_seed_save()
	test_stat_multipliers()
	test_economy_and_growth()
	await test_real_board()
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
	for factor:float in MULTIPLIERS:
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
		var role:=str(ai.shop.get_unit_config(u.char_id).class_id)
		if role in ["defender","warrior"] and cell.y!=5:return false
		if role in ["sniper","caster","support"] and cell.y<7:return false
		if role=="striker" and (cell.y!=6 or (wave.size()==1 and cell.x in [4,5])):return false
		ids[u.instance_id]=true;coords[cell]=true
		var ident:="%s:%d" % [u.char_id,int(u.star)]
		got[ident]=int(got.get(ident,0))+1
	return expected==got

func test_economy_and_growth() -> void:
	var shop:=SHOP.new();shop.start_new_run(914)
	var saved_gold:=shop.gold;var saved_pool:=shop.pool_counts.duplicate(true);var saved_offers:=shop.offers.duplicate(true)
	var bench_n:=shop.bench.size()
	var engine:=ENGINE.new();var sums:={};var matured:={};var counts:={};var upgraded:=0;var max_size:=0
	for idx in DIFFICULTIES.size():
		var label:String=DIFFICULTIES[idx];sums[label]=0.;matured[label]=0.;counts[label]=0
		var bought:=0;var raised:=0;var two_star:=0;var neutral:=0.0
		for seed_value in range(PAIRED_SEEDS):
			var ai:=AI.new();ai.start_new_run(7200+seed_value,label)
			check(ai.shop!=shop and is_equal_approx(ai.get_stat_multiplier(),MULTIPLIERS[idx]),"separate shop, selected multiplier")
			var first_size:=0;var first_level:=ai.shop.level
			for day in range(1,6):
				var w:=ai.decide_day(day)
				if not check(_legal(ai,w),"identity, owned roster and legal distinct cells (seed %d %s day %d)" % [seed_value,label,day]):continue
				if day==1:first_size=w.size()
				var data:=ai.get_decision_report()
				if day==1:
					check(data.bonus_daily_gold==0 and data.bonus_daily_exp==0 and data.bonus_free_refreshes==0,"day one has no daily allowances")
				else:
					check(data.bonus_daily_gold==BONUS_GOLD[idx] and data.bonus_daily_exp==BONUS_XP[idx] and data.bonus_free_refreshes==FREE_ROLLS[idx],"actual daily grants")
				bought+=data.purchases
				var before:=ai.shop.gold
				ai.record_battle_result(day,day%3!=0,3)
				var outcome:=ai.shop.get_battle_outcome(day)
				check(not outcome.is_empty() and outcome.won==(day%3==0) and outcome.enemies_defeated==3 and ai.shop.gold==before+int(outcome.bounty_gold)+int(outcome.get("faction_gold",0)),"AI-side outcome and bounty")
				var settled:=ai.shop.gold
				ai.record_battle_result(day,day%3==0,9)
				check(ai.shop.gold==settled and ai.shop.get_battle_outcome(day)==outcome,"repeat settlement cannot pay or replace decision")
				if day==5:
					if ai.shop.level>first_level:raised+=1
					if w.size()>first_size:upgraded+=1
					var stars:=w.filter(func(u:Dictionary):return u.star>=2).size()
					two_star+=stars
					engine.enemy_stat_multiplier=ai.get_stat_multiplier()
					var scored:=0.;var raw:=0.
					for u:Dictionary in engine.preview_enemy_stats(w).values():scored+=u.max_hp+6.*u.atk
					engine.enemy_stat_multiplier=1.
					for u:Dictionary in engine.preview_enemy_stats(w).values():raw+=u.max_hp+6.*u.atk
					sums[label]+=scored;neutral+=raw
					print("CP20 pair ", JSON.stringify([7200+seed_value,label,w.size(),stars,raw,scored]))
					matured[label]+=ai.shop.level;counts[label]+=w.size();max_size=maxi(max_size,w.size())
		print("CP20 day5 ",label," avg roster=",float(counts[label])/float(PAIRED_SEEDS)," level=",float(matured[label])/float(PAIRED_SEEDS)," strength(sum HP+6*ATK)=",float(sums[label])/float(PAIRED_SEEDS)," neutral=",neutral/float(PAIRED_SEEDS)," two-star+ avg=",float(two_star)/PAIRED_SEEDS)
		check(bought>0 and raised>0 and two_star>0,"normal shopping, leveling and real merges: "+label)
	check(sums.nightmare>sums.casual*1.15 and sums.hard>sums.casual and upgraded>0 and max_size>=4,"paired-seed high-difficulty strength and deployment growth")
	check(shop.gold==saved_gold and shop.pool_counts==saved_pool and shop.offers==saved_offers and shop.bench.size()==bench_n,"AI actions do not alter player pool, offers, bench or gold")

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
	check(board.get_enemy_wave()==expected and ai.shop.gold==treasury and peak.max_hp>prev.max_hp and peak.atk>prev.atk and ai.get_difficulty_id()=="nightmare","change after lock updates both preview attributes without buying or redeploying")
	day.advance_phase(shop);day.advance_phase(shop)
	check(day.get_clock_text()=="13:00" and board.get_enemy_wave()==expected and home.get_enemy_visitors().map(func(g:Dictionary):return g.enemy_id)==guests.map(func(g:Dictionary):return g.enemy_id),"noon and prep preserve arrivals, unit IDs and cells")
	day.advance_phase(shop)
	check(director.state!=DIRECTOR.State.INACTIVE,"14:00 actual 3D battle starts")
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
	day.advance_phase(shop)
	check(ai.decided_day==2 and ai.shop.day==2 and not board.get_enemy_wave().is_empty(),"day two arrival reuses same economy and archetype")
	terminal.set_open(false)
	world.queue_free()

