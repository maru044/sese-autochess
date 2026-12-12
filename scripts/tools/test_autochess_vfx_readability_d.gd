extends "res://scripts/tools/test_autochess_vfx_readability.gd"
## Fourth batch: real queues and providers; compare both ordinary and denied leases.
const SUPPORT := [[&"huahuo",&"tingyun",&"raiden_shogun",&"zhu_yuan",&"ruan_mei"],[&"noelle",&"kokomi",&"caesar",&"yanagi",&"firefly"]]
var _clocks := 0
var _plums := 0
var _bonuses := 0
var _notes := 0
var _strokes := 0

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
	for n in [5,8]:
		for s in [419,420,421]:
			_matchup(n,s)
	var natural := _watch.rejected
	_watch.force_denial = true
	for n in [5,8]:
		_matchup(n,419)
	_deferred()
	_edges()
	_check(_watch.rejected>natural and mini(mini(_notes,_bonuses),mini(_strokes,_plums))>0 and _clocks>0,"coverage")
	print("VFX-D %d/%d | ticks=%d cuts=%d cooldowns=%d plum=%d notes=%d bonus=%d peak=%d denied=%d forced=%d"%[
		_checks-_fails,_checks,_ticks,_strokes,_clocks,_plums,_notes,_bonuses,_peak,natural,_watch.rejected-natural])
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


func _matchup(n: int, s: int) -> void:
	var teams := SUPPORT if n==5 else LARGE
	var a: Array[Dictionary]=[]
	var b: Array[Dictionary]=[]
	for i in n:
		var x:=i+2 if n==5 else i+1
		a.append(_unit(teams[0][i],i+1,x,[3,3,4,3,4][i] if n==5 else 4))
		b.append(_unit(teams[1][i],-i-1,x,[5,6,5,6,5][i] if n==5 else 5))
		if n==5:
			a.back().star=2
			b.back().star=2
	var e := ENGINE.new(_catalog)
	_check(e.start_battle(a,b,s),"fixture")
	_mount(e)
	while not e.finished:
		_cue(e.step_tick(),n,s)
	_fx.clear()
	_check(_watch.reading._active.is_empty() and _watch.reading._flashes.is_empty(),"teardown")


func _cue(t: Dictionary, n: int, s: int) -> void:
	_ticks+=1
	_director._tick_script=t
	for u: Dictionary in t.units:
		_director._fighters[u.id].anchor.global_position=_director._world(u.cell)
	var r := _watch.reading
	r.sync(_director._fighters,t,true)
	var clocks: Dictionary={}
	for cd in t.get("vfx_cooldowns",[]):
		_check(cd.before>cd.after and cd.after>=0,"only effective changes")
		clocks[cd.target_id]=true
		_clocks+=1
	for u in t.units:
		_check(r._active.has("clock:%d"%u.id)==clocks.has(u.id),"no false refresh "+str(u.id))
	if n==5 and t.tick==3 and s==419:
		_check(r._active.get("clock:3",{}).get("family",-1)==21,"actual reset after partial cut")
		_check(not r._badges["badge:3:22"].queued,"blessing now active")
		var steps: Array = t.vfx_cooldowns.filter(func(cd):return cd.target_id==3)
		_check(steps.size()==2 and steps[0].source_id==3 and steps[0].before==2 and steps[0].after==1 and steps[1].source_id==1 and steps[1].after==0,"late Tingyun cut is a no-op after reset")
	_director._queue_roster()
	_director._queue_showcase()
	for frame in 236:
		_director._age=frame/60.0
		_director._advance_roster()
		_director._advance_showcase()
		if frame==148:
			for shape in t.vfx_shapes:
				if _director._fighters[shape.source_id].character not in [&"raiden_shogun",&"ayaka"]:
					continue
				var k := "slash:%d"%shape.source_id
				_check(r._active.has(k) and r._active.has(k+":edge"),"guidance and footprint")
				if n==8 and t.tick==2 and shape.source_id==-2:
					_check(shape.cells.size()==3 and READ.slash_end(shape)==Vector2i(5,2) and shape.target_ids.size()==1,"real diagonal with two empty cells")
			if n==5 and t.tick==2 and s==419:
				_check(r._active.has("relay:1:3") and r._active.has("relay:2:3") and r._active.has("plum:5:wave"),"distinct providers on the same carry")
			if n==8 and t.tick==3:
				_check(r._active.has("plum:7:wave"),"plum wave even with offensive cast")
		if frame==159:
			_director._showcase_tags()
			_director._roster_healed.clear()
			_director._roster_ward_contacts=_director._showcase_ward_impact()
			_director._roster_impact()
			r.sync(_director._fighters,t,false)
			_verify_impact(t,n,-1)
			_facts(t,n,s)
		_peak=maxi(_peak,r._active.size())
		_watch._process(1.0/60.0)
		r._process(1.0/60.0)
	for key: String in r._active:
		_check(key.begins_with("badge:") or key.begins_with("ice:"),"no transient leaked "+key)


func _facts(t: Dictionary,n: int,s: int) -> void:
	var r := _watch.reading
	var notes := {}
	var plum_count := 0
	for hp in t.heals:
		if _director._fighters[hp.source_id].character==&"barbara" and hp.amount>0:
			notes[hp.target_id]=true
			_notes+=1
	for u in t.units:
		_check(notes.has(u.id)==r._active.has("note:%d"%u.id),"only actual Barbara healing")
		if not u.alive:
			_check(not r._badges.values().any(func(b):return b.unit==u.id),"no KO badge")
	for pkt in t.damages:
		if pkt.has("vfx_plum"):
			plum_count+=1
			_plums+=1
			_check(pkt.vfx_bypass and pkt.vfx_plum.all(func(id):return _director._fighters[id].character==&"ruan_mei"),"actual true damage and provider")
			_check(r._active.has("echo:23:from:%d"%pkt.source_id) and r._active.has("echo:23:to:%d"%pkt.target_id),"no extra projectile, paired plum")
		if pkt.kind==&"enchanted_hit" and not pkt.vfx_redirected:
			_bonuses+=1
			_check(r._active.has("echo:22:to:%d"%pkt.target_id) and r._active.has("echo:22:from:%d"%pkt.source_id),"actual thunder consumption")
			_check(not r._badges.has("badge:%d:22"%pkt.source_id) or r._badges["badge:%d:22"%pkt.source_id].queued,"no stale charged mark")
	for row in t.vfx_shapes:
		var ch: StringName = _director._fighters[row.source_id].character
		if ch not in [&"ayaka",&"raiden_shogun"]:
			continue
		for id in row.target_ids:
			var hit := _director._roster_damage(row.source_id,id)
			var contact: Dictionary = r._active["contact:%d:%d"%[row.source_id,id]]
			var count := roundi(contact.node.get_instance_shader_parameter(&"stack_count"))
			_check(count==hit.vfx_packets and count==(3 if ch==&"ayaka" else 1),"hit cadence excludes bypass packets")
			_strokes+=count
	if n==8 and t.tick==2 and s==419:
		_check(r._badges["badge:-2:24"].queued and r._badges["badge:-2:10"].queued and not notes.has(-2),"both queued on Ayaka, no overheal")
	if n==8 and t.tick==3 and s==419:
		_check(r._active.has("note:-2") and r._active.has("heal:-2") and plum_count==7,"two actual recovery sources, seven bypass packets")
		_check(r._badges.values().filter(func(b):return b.family==23).size()<=6,"no false team grants")
	if n==5 and t.tick==2 and s==419:
		_check(r._badges["badge:3:25"].queued and r._badges["badge:3:22"].queued and not r._badges["badge:3:21"].queued,"later CD and blessing, critical damage now")


func _deferred() -> void:
	var e := ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"huahuo",1,4,4),_unit(&"tingyun",2,3,4),_unit(&"zhu_yuan",3,5,4)],[_unit(&"firefly",-1,4,5)],419),"CP5B")
	for u in e._units:
		u.cd=8 if u.id==3 else 1
		if u.id==3:
			u.atk=260.0
		if u.id==-1:
			u.max_hp=50000.0
			u.hp=50000.0
			u.atk=0.0
	_mount(e)
	var one:=e.step_tick()
	_cue(one,0,0)
	_check(one.units.any(func(u):return u.id==3 and u.cd==7) and not one.has("vfx_cooldowns"),"no early CD change")
	var two:=e.step_tick()
	_cue(two,0,0)
	_check(two.actions.filter(func(ac):return ac.unit_id==3 and ac.kind==&"skill").size()==1 and two.damages.filter(func(h):return h.kind==&"enchanted_hit").size()==1,"exactly one bonus on burst")
	var cd: Array = two.vfx_cooldowns
	_check(cd.size()==2 and cd[0].source_id==2 and cd[0].before==6 and cd[0].after==4 and cd[1].source_id==1 and cd[1].before==4 and cd[1].after==0,"Tingyun applies first here, both are real")
	_check(_watch.reading._active.keys().all(func(k):return not k.begins_with("clock:")),"opening flash expired")


func _edges() -> void:
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"ayaka",1,0,4)],[_unit(&"firefly",-1,0,5),_unit(&"noelle",-2,0,6),_unit(&"kokomi",-3,0,7)],419),"multi")
	for u in e._units:
		u.move=0
		u.cd=1 if u.id==1 else 90
	_mount(e)
	var tick:=e.step_tick()
	_cue(tick,0,0)
	_check(tick.vfx_shapes[0].target_ids.size()==3,"three distinct enemies")
	e = ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"raiden_shogun",1,8,4)],[_unit(&"noelle",-1,9,5)],420),"corner")
	for u in e._units:
		u.move=0
		u.cd=1 if u.id==1 else 90
	_mount(e)
	var clip:=e.step_tick()
	_cue(clip,0,0)
	_check(clip.vfx_shapes[0].cells.size()==1 and READ.slash_end(clip.vfx_shapes[0])==Vector2i(9,5),"only one cell on board")
	var edge:={"origin":Vector2i(8,1),"cell":Vector2i(9,0),"cells":[Vector2i(9,0)]}
	_check(READ.slash_end(edge)==Vector2i(9,0),"clip at corner")
	edge.cell=Vector2i(9,1)
	edge.cells.append(Vector2i(7,3))
	edge.cells.append(edge.cell)
	_check(READ.slash_end(edge)==Vector2i(9,1),"outlying cells cannot extend a ray")
