extends "res://scripts/tools/test_autochess_vfx_readability_e.gd"
## Wave G: compare skill recipients against engine facts with and without decorative FX.
const SIX := [["faruzan","herta","furina"],["yoimiya","noelle","yukong"]]
const CROWDED := [["yoimiya","yukong","faruzan","herta","xianyun","layla","furina","mona"],
	["kokomi","shenhe","ayaka","noelle","himeko","bronya","kafka","fu_xuan"]]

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
	_wind_edges()
	_encore_edges()
	_hammer_edges()
	_wing_edges()
	_bow_edges()
	_fx.clear()
	_check(_watch.rejected>natural,"forced refusal reached")
	print("VFX-G %d/%d | ticks=%d peak=%d denied=%d forced=%d"%[_checks-_fails,_checks,_ticks,_peak,natural,_watch.rejected-natural])
	_director.free()
	_arena.free()
	quit(0 if _fails==0 else 1)


func _matchup(n: int, s: int) -> void:
	var teams:=SIX if n==3 else CROWDED
	var a: Array[Dictionary]=[]
	var b: Array[Dictionary]=[]
	for i in n:
		var x:int=i+3 if n==3 else i+1
		var y:int=[4,4,3][i] if n==3 else [3,3,3,4,3,4,3,3][i]
		a.append(_unit(teams[0][i],i+1,x,y))
		b.append(_unit(teams[1][i],-i-1,x,5 if n==3 else [6,6,5,5,6,6,6,5][i]))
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
	_director._queue_roster()
	_director._queue_showcase()
	for frame in 230:
		_director._age=frame/60.0
		_director._advance_roster()
		_director._advance_showcase()
		if frame==148:
			for ev in t.buffs:
				var ch: StringName=_director._fighters[ev.source_id].character
				if ev.kind==&"aoe" and ch==&"faruzan":
					var key:="wind:%d"%ev.source_id
					_check(r._active.has(key) and r._active.has(key+":path") and r._active.has(key+":lock"),"one wind footprint, origin and destination")
				if ev.kind==&"aoe" and ch==&"herta":
					var key:="hammer:%d"%ev.source_id
					_check(r._active.has(key) and r._active.has(key+":spin"),"hammer footprint and spin")
					_check(r._active.has(key+":star")==ev.get("vfx_low_hp",false),"whole cast enhanced once")
				if ev.kind==&"tempo" and ch==&"yukong":
					var key:="wing:%d:%d"%[ev.source_id,ev.target_id]
					_check(r._active.has(key+":crest") and r._active.has(key)==(ev.source_id!=ev.target_id),"actual wing flight or self")
				if ev.has("vfx_encore"):
					_check(r._active.get("grant:%d"%ev.source_id,{}).get("cast",{})==ev.vfx_encore,"grant uses cast snapshot")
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
		for family in [42,43,44,45,47,48]:
			var active: bool=t.vfx_active.any(func(f):return f.target_id==u.id and _family_g(f)==family)
			var key:="badge:%d:%d"%[u.id,family]
			var badge:Dictionary=r._badges.get(key,{})
			_check((not badge.is_empty() and not badge.queued)==active,"status %d/%d T%d"%[u.id,family,t.tick])
			if family==48:
				_check(r._active.has(key+":bow")==active,"no premature or stale fire")
	for h in t.heals:
		if _director._fighters[h.source_id].character==&"furina":
			_check(r._active.has("recovery:%d:%d"%[h.source_id,h.target_id])==(h.amount>0.0),"no overheal")


func _family_g(f:Dictionary)->int:
	match f.get("vfx_effect",&""):
		&"wind_ap":return 43
		&"fanfare":return 45
	return READ.FAMILIES.get(f.character,-1)


func _wind_edges()->void:
	var e:=prep([["faruzan",4,3],["ganyu",0,0],["noelle",4,4],["barbara",8,3]],
		[["noelle",4,5],["fischl",5,5],["barbara",7,8]])
	_by_id(e,1).cd=1
	for i in 3:
		var t:=e.step_tick()
		_cue(t,4,419)
		if i==0:
			var area:Dictionary=t.buffs.filter(func(v):return v.kind==&"aoe").front()
			_check(area.cell==Vector2i(4,5) and area.vfx_cells.size()==9,"locked enemy 3x3")
			_check(_watch.reading._contacts=={Vector2i(1,-1):true,Vector2i(1,-2):true},"only two enemies hit")
		for id in [1,2,3,4]:
			_check(_watch.reading._badges.has("badge:%d:43"%id)==(id!=3 and i<2),"eligible distant Ganyu, not nearby Noelle")
		for id in [-1,-2,-3]:
			_check(_watch.reading._badges.has("badge:%d:42"%id)==(id!=-3 and i<2),"real break only")


func _encore_edges()->void:
	var e:=prep([["furina",0,4],["ganyu",9,4]],[["noelle",0,5],["herta",9,5]])
	_by_id(e,1).cd=1
	_by_id(e,1).activity=4
	_by_id(e,2).hp=8100
	for i in 3:
		var t:=e.step_tick()
		_cue(t,2,419)
		var badges:=_watch.reading._badges
		if i==0:
			var ev:Dictionary=t.buffs.filter(func(v):return v.has("vfx_encore")).front()
			_check(ev.vfx_encore.level==4 and is_equal_approx(ev.vfx_encore.bonus,0.22),"4 stacks at cast")
		_check(badges["badge:1:44"].stacks==[8,12,12][i],"meter grows, not spent")
		var locked:=0.22 if i<2 else 0.0
		_check(is_equal_approx(e._skills.mod_value(_by_id(e,2),"damage_add"),locked),"actual locked modifier")
		_check(is_equal_approx(badges.get("badge:2:45",{}).get("grants",{}).get(1,0.0),locked),"badge uses actual grant, not live meter")
	var temp:=e._new_script()
	var rider:=_by_id(e,1)
	rider.activity=0
	temp.damages.assign([{"target_id":-1,"amount":1},{"target_id":-1,"amount":2},{"target_id":-2,"amount":0,"absorbed":84}])
	temp.heals.assign([{"target_id":-1,"amount":6},{"target_id":2,"amount":0,"overheal":150}])
	e._skills.finish_effects(e._units,temp,{})
	_check(rider.activity==1,"unique real HP changes only")
	for j in 6:
		temp.damages.append({"target_id":j+10,"amount":1.0})
	for m in 4:
		e._skills.finish_effects(e._units,temp,{})
		_check(rider.activity==[5,9,12,12][m],"per-tick and total caps")
	e=prep([["furina",4,4]],[["noelle",4,5]])
	_by_id(e,1).cd=1
	_by_id(e,-1).atk=0
	_cue(e.step_tick(),1,419)
	_check(not _watch.reading._active.has("recovery:1:1"),"full HP has no healing effect")


func _hammer_edges()->void:
	for hp in [5000,4999]:
		var e:=prep([["herta",4,4]],[["noelle",4,5],["fischl",5,5]])
		_by_id(e,1).cd=1
		_by_id(e,-1).hp=hp
		var t:=e.step_tick()
		_cue(t,2,419)
		var area:Dictionary=t.buffs.filter(func(v):return v.kind==&"aoe").front()
		_check(area.get("vfx_low_hp",false)==(hp<5000),"strictly under half at cast time")
		var hits:Array=t.damages.filter(func(h):return h.source_id==1)
		_check(hits.size()==2,"one ring, two targets")
		for h in hits:
			_check(is_equal_approx(h.amount,209.25 if hp<5000 else 155.0) and not h.get("vfx_critical",false),"both enhanced without crit")


func _wing_edges()->void:
	for own in [true,false]:
		var e:=prep([["yukong",4,4],["ganyu",0,0],["noelle",5,4]],[["noelle",4,5]])
		_by_id(e,1).cd=1
		for j in 3:
			_by_id(e,j+1).atk=[220,160,160][j] if own else [150,200,180][j]
		for i in 3:
			_cue(e.step_tick(),3,419)
			for id in [1,2,3]:
				var eligible:bool=id in ([1,2] if own else [2,3])
				_check(_watch.reading._badges.has("badge:%d:47"%id)==(i<2 and eligible),"tie, self, expiration")


func _bow_edges()->void:
	for frozen in [false,true]:
		var e:=prep([["yoimiya",4,4]],[["miyabi",4,5]])
		_by_id(e,1).cd=1
		for i in 4:
			if i==1:
				_by_id(e,1).cd=99
				if frozen:
					e._skills._status(_by_id(e,-1),_by_id(e,1),{"frozen":1.0},1,e._new_script(),&"debuff")
			_cue(e.step_tick(),1,419)
			var count:int=[0,0,2,1][i] if frozen else [0,2,2,1][i]
			_check(_director._showcase_arrows.size()==count,"normal, double or frozen")
			var badge:Dictionary=_watch.reading._badges.get("badge:1:48",{})
			_check((badge.is_empty() if i==3 else not badge.is_empty() and badge.queued==(i==0)),"two ticks including frozen, no postponement")


func prep(a0:Array,b0:Array)->ENGINE:
	var a:Array[Dictionary]=[]
	var b:Array[Dictionary]=[]
	for i in a0.size():
		a.append(_unit(a0[i][0],i+1,a0[i][1],a0[i][2]))
	for i in b0.size():
		b.append(_unit(b0[i][0],-i-1,b0[i][1],b0[i][2]))
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle(a,b,419),"start")
	for u in e._units:
		u.hp=10000.0
		u.max_hp=10000.0
		u.atk=100.0
		u.ap=1.0
		u.move=0
		u.reduction=0.0
		u.dodge=0.0
		u.cd=99
		u.shield=0.0
	_mount(e)
	return e
