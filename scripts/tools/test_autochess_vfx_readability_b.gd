extends "res://scripts/tools/test_autochess_vfx_readability.gd"
## Same pressure harness as wave A. Swap the 3v3 for two simultaneous boxes and four gem candidates.
const BOX_TEAM := [&"lynette",&"ningguang",&"lynette",&"noelle"]
const GEM_TARGETS := [&"kokomi",&"barbara",&"faruzan",&"noelle"]

func _play(n: int, battle_seed: int) -> void:
	if n==8:
		super._play(n,battle_seed)
	else:
		_boxes_and_gems(battle_seed)
	if n==3 and battle_seed==419:
		_lifetime_edges()


func _boxes_and_gems(battle_seed: int) -> void:
	var engine := ENGINE.new(_catalog)
	var a: Array[Dictionary] = []
	var b: Array[Dictionary] = []
	for i in 4:
		a.append(_unit(BOX_TEAM[i],i+1,i+3,3 if i==1 else 4))
		b.append(_unit(GEM_TARGETS[i],-i-1,i+3,5))
	_check(engine.start_battle(a,b,battle_seed),"double box fixture")
	for f: DIRECTOR.Fighter in _director._fighters.values():
		f.status.free()
	_rebuild_actors(engine.get_units())
	for f: DIRECTOR.Fighter in _director._fighters.values():
		f.status = Node3D.new()
		_director.add_child(f.status)
	var r := _watch.reading
	for t in 5:
		_ticks += 1
		var tick := engine.step_tick()
		_director._tick_script = tick
		for unit: Dictionary in tick.units:
			_director._fighters[unit.id].anchor.global_position = _director._world(unit.cell)
		r.sync(_director._fighters,tick,true)
		_director._queue_roster()
		_director._queue_showcase()
		for frame in 236:
			_director._age = frame/60.0
			_director._advance_roster()
			_director._advance_showcase()
			if frame==145 and battle_seed==419:
				if tick.tick==2:
					_check(r._active.has("box:1000000000") and r._active.has("box:1000000001"),"both boxes announced")
				if tick.tick==3:
					var area: Dictionary = tick.buffs.filter(func(e):return e.kind==&"aoe" and e.source_id==2)[0]
					var eligible: Array = tick.units.filter(func(u):return u.side==&"enemy" and area.vfx_cells.has(u.cell))
					_check(area.vfx_cells.size()==25 and eligible.size()==4 and area.vfx_target_ids.size()==3,"window versus selection")
					for u in eligible:
						_check(r._active.has("gem:2:%d"%u.id)==area.vfx_target_ids.has(u.id),"only selected foe marked")
			if frame==159:
				_director._showcase_tags()
				_director._roster_healed.clear()
				_director._roster_ward_contacts = _director._showcase_ward_impact()
				_director._roster_impact()
				r.sync(_director._fighters,tick,false)
				_verify_impact(tick,4,battle_seed)
				var catches := 0
				for hit in tick.damages:
					if not hit.decoy:
						_check(not hit.has("vfx_decoy_id"),"ordinary hits and evasion never take box cues")
						continue
					catches += 1
					var match_id: Array = tick.summons.filter(func(e):return e.kind==&"expire" and e.id==hit.vfx_decoy_id)
					_check(match_id.size()==1 and match_id[0].cell==hit.vfx_decoy_cell and match_id[0].vfx_reason==&"consumed","intercept identifies the exact box")
					_check(r._active.has("catch:%d"%hit.vfx_decoy_id) and not hit.skill and hit.amount==0,"intercept not a player hit")
				_check(_watch._roster_totems.size()==engine._skills.turrets.size(),"no orphaned box")
				if tick.tick==2 and battle_seed==419:
					_check(catches==2 and _watch._roster_totems.is_empty(),"both same-tick boxes consumed")
			_peak = maxi(_peak,r._active.size())
			_watch._process(1.0/60.0)
			r._process(1.0/60.0)
	_fx.clear()


func _verify_aim(tick: Dictionary) -> void:
	super._verify_aim(tick)
	if tick.tick==2:
		for caster in [-5,-6]:
			var key := "field:%d:(6, 4)"%caster
			_check(_watch.reading._active.has(key),"same cell distinct source: "+key)
		_check(_watch.reading._active.has("field:-6:(6, 4):drop"),"orbital beam survives decoration limit")


func _verify_impact(tick: Dictionary, n: int, battle_seed: int) -> void:
	var r := _watch.reading
	if n==8:
		super._verify_impact(tick,n,battle_seed)
	else:
		var expected := {}
		for hit in tick.damages:
			if hit.source_id==2 and hit.kind==&"skill" and not hit.vfx_bypass and not hit.vfx_redirected and hit.amount+hit.absorbed>0.0:
				expected[Vector2i(2,hit.target_id)] = true
		# Barbara (-2) now has her own protected contact. Keep checking the
		# complete original gem set and reject any other unaccounted cue.
		for hit in tick.damages:
			if hit.source_id==-2 and hit.kind==&"skill" and not hit.vfx_bypass and not hit.vfx_redirected and hit.amount+hit.absorbed>0.0:
				expected[Vector2i(-2,hit.target_id)] = true
		# Both Noelles now mark direct hits, not their ward or reaction heals.
		for hit in tick.damages:
			if hit.source_id in [4,-4] and hit.kind==&"skill" and not hit.vfx_bypass and not hit.vfx_redirected and hit.amount+hit.absorbed>0.0:
				expected[Vector2i(hit.source_id,hit.target_id)] = true
		# Wind hits use the enemy footprint, never the allied AP grants.
		for hit in tick.damages:
			if hit.source_id==-3 and hit.kind==&"skill" and not hit.vfx_bypass and not hit.vfx_redirected and hit.amount+hit.absorbed>0.0:
				expected[Vector2i(-3,hit.target_id)] = true
		_check(r._contacts==expected,"only actual gem, song, Noelle and wind skill contacts")
		_hits += expected.size()
	var restored := {}
	for heal in tick.heals:
		if _director._fighters[heal.source_id].character==&"kokomi" and heal.amount>0.0:
			restored[heal.target_id] = true
	for u in tick.units:
		_check(r._active.has("heal:%d"%u.id)==restored.has(u.id),"effective healing only, not overheal")
		if not u.alive:
			_check(not r._badges.values().any(func(b):return b.unit==u.id),"no retained badge on KO")
	if n!=8 or battle_seed!=419:
		return
	if tick.tick==2:
		_check(r._active.has("badge:1:6"),"implant")
		_check(r._active.has("badge:-1:9") and r._active.has("badge:-2:9"),"both shield buffs")
		_check(not r._active.has("badge:-8:10"),"no HoT retained for fallen ally")
		var tagged: Array = tick.buffs.filter(func(e):return e.source_id==-6 and e.get("target_id",0)==6 and e.has("vfx_effect"))
		_check(tagged.size()==2 and tagged[0].vfx_effect!=tagged[1].vfx_effect,"two layers on Faruzan, not two burns")
	if tick.tick==3:
		_check(r._badges.values().any(func(b):return b.family==10 and not b.queued),"periodic recovery active")
		for hit in tick.damages:
			if hit.source_id==-6 and hit.kind==&"dot" and hit.amount+hit.absorbed>0.0:
				var family := 7 if hit.vfx_effect==&"burn" else 12
				_check(r._active.has("periodic:%d:%d"%[hit.target_id,family]),"actual DoT attributed by layer")


func _lifetime_edges() -> void:
	var engine := ENGINE.new(_catalog)
	var a: Array[Dictionary] = [_unit(&"caesar",1,3,4),_unit(&"lynette",2,4,4)]
	var b: Array[Dictionary] = [_unit(&"silver_wolf",-1,4,5)]
	_check(engine.start_battle(a,b,419),"lifecycle fixture")
	var skills = engine._skills
	var caesar: Dictionary = engine._units[0]
	var cat: Dictionary = engine._units[1]
	var wolf: Dictionary = engine._units[2]
	var events := {"buffs":[],"summons":[]}
	skills.begin_tick(2,events)
	cat.shield = 100.0
	skills._status(caesar,cat,{"attack_add":0.2,"while_shield":true},15,events,&"shield_tempo",true)
	_check(skills.readable_statuses().size()==1,"attack buff present with shield")
	cat.shield = 0.0
	skills.break_shield(cat)
	cat.shield = 100.0
	_check(skills.readable_statuses().is_empty(),"unrelated shield cannot restore broken buff")
	skills._status(wolf,cat,{"reduction_subtract":0.35},15,events,&"debuff",true)
	_check(skills.readable_statuses()[0].end_tick==16,"implant not infinite")
	skills._cleanse(caesar,cat,events)
	_check(skills.readable_statuses().is_empty(),"cleanse immediately clears implant")
	skills._summon(cat,Vector2i(3,3),engine._units,0.0,{"duration":2,"range":1,"decoy":true},events)
	skills.begin_tick(3,events)
	_check(skills.turrets.size()==1,"idle decoy remains for second tick")
	skills.begin_tick(4,events)
	_check(skills.turrets.is_empty() and events.summons.back().vfx_reason==&"expired","natural expiry not interception")
