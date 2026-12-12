extends "res://scripts/tools/test_autochess_vfx_readability_e.gd"
## Wave F: exercise the real queues and packet filters, then deny all decorative leases.
const SIX := [["rosaria","xianyun","noelle"],["keqing","jingliu","bronya"]]
const CROWDED := [["miyabi","black_swan","mona","rosaria","jingliu","xianyun","noelle","tingyun"],
	["bronya","fu_xuan","keqing","barbara","silver_wolf","kafka","ruan_mei","caesar"]]

func _run() -> void:
	_check(_catalog.load_data(),"catalog")
	_arena=BOARD.instantiate()
	root.add_child(_arena)
	root.add_child(_director)
	_director.set_process(false)
	_director._courtyard=_arena
	_fx=WRAPPER.new()
	_director.add_child(_fx)
	_director._effects=_fx
	_fx.showcase.free()
	_fx.showcase=_watch
	_fx.add_child(_watch)
	_watch.set_process(false)
	for n in [3,8]:
		for s in [419,420,421]:
			_matchup(n,s)
	var natural:=_watch.rejected
	_watch.force_denial=true
	for n in [3,8]:
		_matchup(n,419)
	_aura_edges()
	_sacrifice_edges()
	_charge_edges()
	_ward_and_modifiers()
	_cleanse_edges()
	_check(_watch.rejected>natural,"forced refusal reached")
	print("VFX-F %d/%d | ticks=%d peak=%d denied=%d forced=%d"%[_checks-_fails,_checks,_ticks,_peak,natural,_watch.rejected-natural])
	_director.free()
	_arena.free()
	quit(0 if _fails==0 else 1)


func _matchup(n: int, s: int) -> void:
	var teams:=SIX if n==3 else CROWDED
	var a: Array[Dictionary]=[]
	var b: Array[Dictionary]=[]
	for i in n:
		var x:int=[3,4,6][i] if n==3 else i+1
		var y:int=[3,4,3][i] if n==3 else 4
		a.append(_unit(teams[0][i],i+1,x,y))
		b.append(_unit(teams[1][i],-i-1,x,9-y))
		if n==8:
			a.back().star=2
			b.back().star=2
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle(a,b,s),"battle")
	_mount(e)
	while not e.finished:
		_cue(e.step_tick(),n,s)
	_fx.clear()
	_check(_watch.reading._active.is_empty() and _watch.reading._badges.is_empty(),"clear for next fight")


func _cue(t: Dictionary, n: int, s: int) -> void:
	_ticks+=1
	_director._tick_script=t
	for u: Dictionary in t.units:
		_director._fighters[u.id].anchor.global_position=_director._world(u.cell)
	var r:=_watch.reading
	r.sync(_director._fighters,t,true)
	for fact in t.vfx_opening:
		if fact.get("vfx_effect","")==&"haste":
			_check(r._badges.has("badge:%d:35"%fact.target_id),"haste already active during movement")
	_director._queue_roster()
	_director._queue_showcase()
	for frame in 230:
		_director._age=frame/60.0
		_director._advance_roster()
		_director._advance_showcase()
		if frame==119:
			for hit in t.damages:
				if hit.kind==&"hp_cost" and _director._fighters[hit.source_id].character==&"jingliu":
					_check(r._active.has("offer:%d:%d"%[hit.source_id,hit.target_id])==(hit.amount>0.0),"only real HP loss feeds fan")
					_check(not r._active.has("slash:%d"%hit.source_id),"drain precedes blade")
		if frame==147:
			for ev in t.buffs:
				if ev.has("vfx_aura"):
					var k:="lance:%d"%ev.source_id
					_check(r._active.has(k+":allies") and r._active.has(k+":foes"),"separate fields")
					_check(r._active[k+":allies"].family!=r._active[k+":foes"].family,"different silhouettes")
					_check(r._active[k+":rose"].node.global_position.is_equal_approx(_director._world(ev.vfx_aura.origin)+Vector3.UP*0.10),"actual post-blink origin")
			for shape in t.vfx_shapes:
				if _director._fighters[shape.source_id].character==&"jingliu":
					_check(r._active.has("slash:%d"%shape.source_id),"fan uses engine footprint")
			for action in t.actions:
				if action.kind==&"skill" and _director._fighters[action.unit_id].character in [&"xianyun",&"bronya"]:
					_check(r._active.has("grant:%d:wave"%action.unit_id),"provider wave")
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
	var r:=_watch.reading
	for u in t.units:
		if not u.alive:
			_check(not r._badges.values().any(func(b):return b.unit==u.id),"KO cleared")
		for family in [32,34,35,39]:
			var active: bool=t.vfx_active.any(func(f):return f.target_id==u.id and (35 if f.get("vfx_effect","")==&"haste" else READ.FAMILIES.get(f.character,-1))==family)
			_check(r._badges.has("badge:%d:%d"%[u.id,family])==active,"authoritative buff %d/%d"%[u.id,family])
	for h in t.heals:
		if _director._fighters[h.source_id].character in [&"xianyun",&"noelle"]:
			_check(r._active.has("recovery:%d:%d"%[h.source_id,h.target_id])==(h.amount>0.0),"no overheal")
	for b in t.buffs:
		if b.kind==&"cleanse":
			var k:="cleanse:%d:%d"%[b.target_id,b.vfx_removed.id]
			_check(r._active.has(k) and r._active[k].removed==b.vfx_removed.id,"exact effect shattered")
		if b.kind==&"heal_ready_used":
			_check(r._active.has("spent:%d"%b.source_id) and not r._badges.has("badge:%d:37"%b.source_id),"charge spent")
	for a in t.actions:
		if a.kind==&"skill" and _director._fighters[a.unit_id].character==&"keqing":
			var k:="contact:%d:%d"%[a.unit_id,a.target_id]
			var cuts: Array=t.damages.filter(func(h):return h.source_id==a.unit_id and h.kind==&"skill" and not h.vfx_bypass and not h.vfx_redirected)
			_check(cuts.size()==3 and r._active[k].node.get_instance_shader_parameter(&"stack_count")==3.0,"three real cuts")
			_check(is_equal_approx(r._active[k].seconds,0.474),"three spaced beats")
	if n==3 and s==419:
		if t.tick==2:
			var aura: Dictionary=t.buffs.filter(func(b):return b.has("vfx_aura"))[0]
			_check(aura.cell==Vector2i(6,6) and aura.vfx_aura.origin==Vector2i(5,5),"different centres")
			_check(aura.vfx_cells.size()==9 and aura.vfx_aura.cells.size()==25,"two real ranges")
			_check(r._badges["badge:1:32"].left==2,"crit begins immediately")
		if t.tick==3:
			_check(r._badges["badge:3:32"].left==1 and r._badges["badge:3:37"].queued,"final crit beat and pending rose")
			var granted: Array=t.buffs.filter(func(b):return b.source_id==2 and "attack_add" in b.get("vfx_tags",[])).map(func(b):return b.target_id)
			_check(granted.size()==2 and 1 in granted and 3 in granted,"two melee granted, not caster")
			_check(t.units.any(func(u):return u.id==1 and not u.alive) and not r._badges.has("badge:1:34") and r._badges.has("badge:3:34") and not r._badges.has("badge:2:34"),"only surviving melee keeps badge")
			_check(not r._badges.has("badge:3:35") and t.heals.filter(func(h):return h.source_id==2 and h.amount>0).size()==3,"three heals, no instant speed")
		if t.tick==4:
			_check(not r._badges.has("badge:3:32") and r._badges.has("badge:3:35") and not r._badges.has("badge:2:35"),"crit expires and speed starts")
	if n==8 and s==419 and t.tick==3:
		_check(t.buffs.filter(func(b):return b.kind==&"cleanse" and "frozen" in b.vfx_removed.tags).size()==3,"three frozen units cleansed")


func _aura_edges() -> void:
	for blocked in [false,true]:
		var e:=_duel(&"rosaria",&"bronya")
		var u:=_by_id(e,1)
		u.cd=1
		u.cell=Vector2i(4,2)
		var foe:=_by_id(e,-1)
		if blocked:
			for v in e._skills.DIRECTIONS:
				e._skills.turrets[100+e._skills.turrets.size()]={"id":100+e._skills.turrets.size(),"owner":foe,"cell":foe.cell+v,"next":50,"end":99,"range":1,"decoy":true}
		var t:=e.step_tick()
		_cue(t,0,0)
		var area: Dictionary=t.buffs.filter(func(b):return b.has("vfx_aura"))[0]
		_check(t.buffs.any(func(b):return b.kind==&"blink")!=blocked,"blink availability")
		_check(area.vfx_aura.origin==u.cell and area.cell==foe.cell and (u.cell==Vector2i(4,2))==blocked,"blocked landing uses actual origin")


func _sacrifice_edges() -> void:
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"jingliu",1,4,4),_unit(&"noelle",2,3,3),_unit(&"barbara",3,5,3)],[_unit(&"noelle",-1,4,5)],419),"donors")
	for u in e._units:
		u.move=0
		u.atk=0 if u.id==-1 else 30
		u.cd=1 if u.id==1 else 99
		if u.id==2: u.hp=1.0
		if u.id==3: u.hp=1.02
	_mount(e)
	var t:=e.step_tick()
	_cue(t,0,0)
	_check(t.damages.any(func(h):return h.kind==&"hp_cost" and h.target_id==2 and h.amount==0.0),"one HP no cost")
	_check(t.damages.any(func(h):return h.kind==&"hp_cost" and h.target_id==3 and absf(h.amount-0.02)<0.00001),"clamped positive cost")


func _charge_edges() -> void:
	var e:=_duel(&"noelle",&"miyabi")
	var u:=_by_id(e,1)
	var foe:=_by_id(e,-1)
	u.cd=1
	foe.atk=5000
	_cue(e.step_tick(),0,0)
	_check(u.shield<=0 and _watch.reading._badges.has("badge:1:37"),"ward broken, charge pending")
	u.cd=90
	foe.atk=0
	e._skills._status(foe,u,{"frozen":1.0},1,e._new_script(),&"debuff")
	_cue(e.step_tick(),0,0)
	_check(_watch.reading._badges.has("badge:1:37"),"frozen keeps charge")
	foe.cell=Vector2i(9,9)
	_cue(e.step_tick(),0,0)
	_check(_watch.reading._badges.has("badge:1:37"),"no target keeps charge")
	foe.cell=Vector2i(4,5)
	var t:=e.step_tick()
	_cue(t,0,0)
	_check(t.buffs.any(func(b):return b.kind==&"heal_ready_used") and not _watch.reading._badges.has("badge:1:37"),"actual basic releases charge")
	e=_duel(&"xianyun",&"noelle")
	_by_id(e,1).cd=1
	_by_id(e,-1).atk=0
	var full:=e.step_tick()
	_cue(full,0,0)
	_check(full.heals.any(func(h):return h.amount==0.0),"full HP heal fixture")


func _ward_and_modifiers() -> void:
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"keqing",1,4,4),_unit(&"ruan_mei",2,3,4)],[_unit(&"noelle",-1,4,5),_unit(&"fu_xuan",-2,5,5)],419),"slash modifiers")
	for u in e._units:
		u.move=0
		u.cd=1 if u.id!=-1 else 90
		u.hp=50000
		u.max_hp=50000
		u.atk=60
	_mount(e)
	var t:=e.step_tick()
	_cue(t,0,0)
	_check(t.damages.any(func(h):return h.source_id==1 and h.vfx_redirected),"shares present")
	_check(t.damages.any(func(h):return h.source_id==1 and h.vfx_bypass),"bonus present")


func _cleanse_edges() -> void:
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"bronya",1,4,4)],[_unit(&"black_swan",-1,4,5),_unit(&"mona",-2,5,5)],419),"cleanse")
	for u in e._units:
		u.cd=1 if u.id!=-1 else 90
		u.hp=50000
		u.max_hp=50000
	var ally:=_by_id(e,1)
	var foe:=_by_id(e,-1)
	var sample:=e._new_script()
	var ids:=[]
	for i in 2:
		var layer:=e._skills._status(foe,ally,{"dot":1.0},4,sample,&"dot",true)
		e._skills._mark_layer(layer,sample,&"arcana")
		ids.append(layer.id)
	_mount(e)
	var t:=e.step_tick()
	_cue(t,0,0)
	var purged: Dictionary=t.buffs.filter(func(b):return b.kind==&"cleanse")[0].vfx_removed
	var r:=_watch.reading
	_check(purged.id in ids and purged.effect==&"arcana","picked only an old layer")
	ids.erase(purged.id)
	_check(r._layers.has(ids[0]) and not r._layers.has(purged.id),"other layer retained")
	_check(r._badges.has("badge:1:1") and r._badges.has("badge:1:39"),"same-tick later vulnerability and team ATK both stay")
