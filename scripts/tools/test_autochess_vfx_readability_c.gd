extends "res://scripts/tools/test_autochess_vfx_readability.gd"
## Third pass: playback from engine events, including the previous 98-slot stress case.
const RITUAL := [[&"yae_miko",&"black_swan",&"stelle",&"kafka",&"eula"],[&"noelle",&"kokomi",&"caesar",&"yanagi",&"firefly"]]
var _shots := 0
var _same_target := 0
var _layer_checks := 0


func _run() -> void:
	_check(_catalog.load_data(),"catalog")
	_arena = BOARD.instantiate()
	root.add_child(_arena)
	root.add_child(_director)
	_director.set_process(false)
	_director._courtyard = _arena
	_fx = WRAPPER.new()
	_director.add_child(_fx)
	_director._effects = _fx
	_fx.showcase.free()
	_fx.showcase = _watch
	_fx.add_child(_watch)
	_watch.set_process(false)
	for s in [419,420,421]:
		_ritual(s)
	var natural := _watch.rejected
	_watch.force_denial = true
	_ritual(419)
	_layer_fixture()
	_twins()
	_check(_same_target>0 and _watch.rejected>natural,"sakura and stress fixtures reached")
	print("VFX-C %d/%d | ticks=%d turret_hits=%d pairs_same_target=%d layers=%d peak=%d denied=%d forced=%d"%[
		_checks-_fails,_checks,_ticks,_shots,_same_target,_layer_checks,_peak,natural,_watch.rejected-natural])
	_director.free()
	_arena.free()
	quit(0 if _fails==0 else 1)


func _mount(e: ENGINE) -> void:
	_fx.clear()
	for f: DIRECTOR.Fighter in _director._fighters.values():
		f.status.free()
	_rebuild_actors(e.get_units())
	for f: DIRECTOR.Fighter in _director._fighters.values():
		f.status = Node3D.new()
		_director.add_child(f.status)


func _ritual(s: int) -> void:
	var a: Array[Dictionary]=[]
	var b: Array[Dictionary]=[]
	for i in 5:
		a.append(_unit(RITUAL[0][i],i+1,i+2,[3,3,4,3,4][i]))
		b.append(_unit(RITUAL[1][i],-i-1,i+2,[5,6,5,6,5][i]))
		a.back().star=2
		b.back().star=2
	var e := ENGINE.new(_catalog)
	_check(e.start_battle(a,b,s),"5v5")
	_mount(e)
	while not e.finished:
		_cue(e.step_tick(),s)
	_fx.clear()
	_check(_watch.reading._active.is_empty() and _watch.reading._swords.is_empty() and _watch.reading._layers.is_empty(),"teardown")


func _cue(t: Dictionary, s: int) -> void:
	_ticks+=1
	_director._tick_script=t
	for u: Dictionary in t.units:
		_director._fighters[u.id].anchor.global_position=_director._world(u.cell)
	var r := _watch.reading
	r.sync(_director._fighters,t,true)
	_director._queue_roster()
	_director._queue_showcase()
	var fire := {}
	for event in t.summons:
		if event.kind==&"fire":
			fire[event.id]=event.target_id
	if fire.size()==2 and fire.values()[0]==fire.values()[1]:
		_same_target+=1
	if s==419 and t.tick==5:
		_check(_director._roster_timeline.any(func(c):return c.route==&"strike" and c.character==&"eula" and not c.active),"ordinary strike survives old sword")
		_check(_director._roster_timeline.any(func(c):return c.route==&"area" and c.character==&"eula"),"same-tick sword")
	if s==419 and t.tick==4:
		_check(not r._badges["badge:-3:18"].queued,"taunt active")
	if s==419 and t.tick==8:
		_check(fire.size()==2,"two distinct live totems")
	for frame in 240:
		_director._age=frame/60.0
		_director._advance_roster()
		_director._advance_showcase()
		if frame==148:
			for id in fire:
				_check(r._active.has("sakura:%d:ray"%id),"real totem projectile")
			if s==419:
				if t.tick==3:
					_check(r._active.has("field:2:(2, 4):guide"),"Swan to clipped area")
					_check(r._active.has("infuse:-4") and r._active.has("release:4"),"granter and detonator")
					_check(not r._active.has("focus:-3:3"),"no early redirect")
				if t.tick==4:
					_check(r._active.has("focus:-3:3"),"redirect to actual defender")
				if t.tick==5:
					_check(r._active.has("field:5:(6, 5):cut") and not r._active.has("field:5:(6, 5):guide"),"burst originates from old seal")
		if frame==159:
			_director._showcase_tags()
			_director._roster_healed.clear()
			_director._roster_ward_contacts=_director._showcase_ward_impact()
			_director._roster_impact()
			r.sync(_director._fighters,t,false)
			_verify_impact(t,5,-1)
			for hit in t.damages:
				if hit.kind==&"turret" and not hit.vfx_redirected:
					_shots+=1
					_check(fire.get(hit.vfx_summon,0)==hit.target_id,"summon ID matches the actual packet")
					_check(r._active.has("blossom:%d"%hit.vfx_summon),"separate impact")
				if hit.kind==&"detonate" and not hit.vfx_redirected:
					_check(r._active.has("release:%d:%d"%[hit.source_id,hit.target_id]),"true detonation only")
					_check(t.dots.any(func(d):return d.kind==&"detonate" and d.layer_id==hit.vfx_id and d.target_id==hit.target_id),"detonation id")
			for layer in t.vfx_active:
				if layer.get("vfx_effect",&"")==&"shock":
					_check(layer.vfx_originator.has(-4),"preserve the infusion provider")
					_check(r._layers[layer.vfx_id].source_id==layer.source_id,"preserve actual attacker")
					_layer_checks+=1
			if s==419 and t.tick==3:
				_check(r._badges["badge:-3:18"].queued,"only queued on cast")
				_check(r._badges["badge:-1:15"].queued and not r._contacts.has(Vector2i(2,-1)),"no fake arcana hit")
				_check(r._swords.size()==1 and r._badges["badge:-3:13"].queued,"charge marker and immediate detonation without early pulse")
			if s==419 and t.tick==4:
				_check(t.vfx_active.any(func(q):return q.get("vfx_charge",0)==1),"sword gain before burst")
			if s==419 and t.tick==5:
				_check(r._swords.is_empty() and not r._badges.has("badge:-3:18"),"sword and taunt gone")
		_peak=maxi(_peak,r._active.size())
		_watch._process(1.0/60.0)
		r._process(1.0/60.0)


func _layer_fixture() -> void:
	# CP5B: two arcana layers, two new Kafka threads; one detonation per layer.
	var e := ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"black_swan",1,4,4),_unit(&"kafka",2,3,4),_unit(&"kafka",3,5,4)],
		[_unit(&"firefly",-1,4,5),_unit(&"caesar",-2,5,5)],991),"layers")
	for u in e._units:
		u.move=0
		u.cd=1 if u.id==1 else (2 if u.id>1 else 90)
		if u.id<0:
			u.max_hp=50000.0
			u.hp=50000.0
			u.shield=0.0
			u.atk=0.0
	_mount(e)
	_cue(e.step_tick(),0)
	var t:=e.step_tick()
	_cue(t,0)
	var summary:=DIRECTOR._dot_summary(t.dots)
	var ids:={}
	for row in t.dots:
		if row.kind==&"detonate":
			ids[row.layer_id]=true
	_check(ids.size()==4,"four independent detonations")
	for row in summary.values():
		_check(row.has(&"dot") and row.has(&"detonate"),"a pulse is not a detonation")
	var next:=e.step_tick()
	_cue(next,0)
	_check(next.dots.size()==4 and _watch.reading._layers.size()==4,"detonation did not consume layers")


func _twins() -> void:
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"yae_miko",1,4,4)],[_unit(&"noelle",-1,4,5)],991),"same target")
	for u in e._units:
		u.move=0
		u.max_hp=50000.0
		u.hp=50000.0
	for i in 4:
		if i==0:
			_mount(e)
		for u in e._units:
			u.cd=1 if u.id==1 else 90
		var t:=e.step_tick()
		_cue(t,0)
		_check(t.turrets.size()==[1,2,2,2][i] and t.summons.filter(func(z):return z.kind==&"fire").size()==[0,1,2,2][i],"real fire schedule")
