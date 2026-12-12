extends "res://scripts/tools/test_autochess_vfx_readability_d.gd"
## Fifth batch. Sheltered telemetry must still follow the actual packet stream
## when all unprotected fragment leases have been refused.
const RITUAL := [[&"shenhe",&"tingyun",&"feixiao",&"zhu_yuan",&"seele"],[&"layla",&"kokomi",&"firefly",&"fu_xuan",&"barbara"]]
const DENSE := [[&"acheron",&"feixiao",&"huahuo",&"shenhe",&"tingyun",&"black_swan",&"kafka",&"yanagi"],[&"layla",&"fu_xuan",&"seele",&"kokomi",&"firefly",&"raiden_shogun",&"caesar",&"barbara"]]
var _totals := {}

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
	for n in [5,8]:
		for s in [419,420,421]:
			_matchup(n,s)
	var natural:=_watch.rejected
	_watch.force_denial=true
	for n in [5,8]:
		_matchup(n,419)
	_thresholds()
	_ward()
	_consumption()
	_refresh()
	_check(_watch.rejected>natural,"pressure applied")
	print("VFX-E %d/%d | ticks=%d peak=%d denied=%d forced=%d %s"%[_checks-_fails,_checks,_ticks,_peak,natural,_watch.rejected-natural,_totals])
	_director.free()
	_arena.free()
	quit(0 if _fails==0 else 1)


func _matchup(n: int, s: int) -> void:
	var teams := RITUAL if n==5 else DENSE
	var a: Array[Dictionary]=[]
	var b: Array[Dictionary]=[]
	for i in n:
		var x:=i+2 if n==5 else i+1
		a.append(_unit(teams[0][i],i+1,x,[3,3,4,3,4][i] if n==5 else 4))
		b.append(_unit(teams[1][i],-i-1,x,[5,6,5,6,5][i] if n==5 else 5))
		a.back().star=2
		b.back().star=2
	var e:=ENGINE.new(_catalog)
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
	var r:=_watch.reading
	r.sync(_director._fighters,t,true)
	for cd in t.get("vfx_cooldowns",[]):
		_check(cd.before>cd.after and r._active.has("clock:%d"%cd.target_id),"actual CD drop")
	for fact in t.vfx_opening:
		if fact.has("vfx_meter"):
			var meter: Dictionary=r._badges["badge:%d:%d"%[fact.target_id,READ.FAMILIES[fact.character]]]
			_check(meter.stacks==fact.vfx_meter and meter.ready==fact.vfx_ready,"held charge at opening")
	_director._queue_roster()
	_director._queue_showcase()
	_check(not _director._roster_timeline.any(func(x):return x.route==&"retaliation"),"no star before impact")
	for frame in 236:
		_director._age=frame/60.0
		_director._advance_roster()
		_director._advance_showcase()
		if frame==148:
			for a in t.actions:
				var ch: StringName=_director._fighters[a.unit_id].character
				if a.kind==&"skill" and ch in [&"acheron",&"feixiao",&"shenhe"]:
					_check(r._active.has("seal:%d:%d"%[a.unit_id,READ.FAMILIES[ch]]),"caster seal "+str(ch))
			_check(not r._active.keys().any(func(k):return k.begins_with("return:")),"before retaliation")
		if frame==159:
			_director._showcase_tags()
			_director._roster_healed.clear()
			_director._roster_ward_contacts=_director._showcase_ward_impact()
			_director._roster_impact()
			r.sync(_director._fighters,t,false)
			_verify_impact(t,n,-1)
			_facts(t,n,s)
		if frame==180:
			for key: String in r._active:
				if key.begins_with("return:") and key.ends_with(":hit"):
					_check(r._active[key].age>0.0,"arrived after shield")
		_peak=maxi(_peak,r._active.size())
		_watch._process(1.0/60.0)
		r._process(1.0/60.0)
	for key: String in r._active:
		_check(key.begins_with("badge:") or key.begins_with("ice:"),"expired "+key)


func _facts(t: Dictionary,n: int,s: int) -> void:
	var r:=_watch.reading
	var stars:={}
	var heals:={}
	for u in t.units:
		if not u.alive:
			_check(not r._badges.values().any(func(b): return b.unit==u.id),"no KO badge")
	for h in t.heals:
		if h.vfx_kind==&"lifesteal" and _director._fighters[h.source_id].character==&"firefly":
			_check(h.has("vfx_drain")==(h.amount>0.0),"no overheal return")
			if h.amount>0:
				_totals["actual_drain"]=_totals.get("actual_drain",0)+1
				heals["drain:%d:%d"%[h.vfx_drain,h.target_id]]=true
				_check(r._active.has("renew:%d"%h.target_id),"healing at recipient")
	for h in t.damages:
		if h.kind==&"execute" and h.amount<=0.0:
			_check(not r._active.has("sever:%d:%d"%[h.source_id,h.target_id]),"zero execution is not another hit")
		if h.vfx_redirected or h.amount+h.absorbed<=0.0:
			continue
		var pair:="%d:%d"%[h.source_id,h.target_id]
		var ch: StringName=_director._fighters[h.source_id].character
		_totals[h.kind]=_totals.get(h.kind,0)+1
		match h.kind:
			&"skill":
				if ch in [&"feixiao",&"acheron"] and not h.vfx_bypass:
					var fx: Dictionary = r._active["contact:"+pair]
					_check(roundi(fx.node.get_instance_shader_parameter(&"stack_count"))==(5 if ch==&"feixiao" else 2),"true cuts, not redirected/bypass")
			&"execute":
				_check(r._active.has("sever:"+pair) and not r._active.has("contact:"+pair),"execution only")
			&"retaliation":
				stars["return:"+pair]=stars.get("return:"+pair,0)+1
				_check(r._active.has("moon:%d"%h.source_id) and r._active["return:"+pair+":hit"].age<0.0,"absorption first")
			&"follow_up":
				if not h.vfx_bypass:
					_check(r._active.has("butterfly:"+pair+":hook"),"follow-up destination")
			&"splash":
				var center: int=t.actions.filter(func(a):return a.unit_id==h.source_id)[0].target_id
				_check(r._active["spray:"+pair+":hit"].primary==center and center!=h.target_id,"real primary")
	for key: String in r._active:
		if key.begins_with("return:") and not key.ends_with(":hit"):
			_check(stars.get(key,0)==r._active[key].stars,"no reflected share")
		if key.begins_with("drain:"):
			_check(heals.has(key),"return from true drained unit")
	for key: String in heals:
		_check(r._active.has(key),"effective lifesteal")
	if n==5 and s==419:
		if t.tick==3:
			_check(r._badges["badge:-3:31"].queued and r._badges["badge:3:30"].queued and r._badges["badge:3:22"].queued,"charges reserved")
		if t.tick==4:
			var mixed: Dictionary=r._active["echo:22:to:-2:3"]
			_check(mixed.providers.size()==2 and 1 in mixed.providers and 2 in mixed.providers and mixed.node.get_instance_shader_parameter(&"stack_count")==2.0,"one accent, two providers")
			_check(t.damages.filter(func(d):return d.kind==&"enchanted_hit" and not d.vfx_redirected).size()==1 and not r._badges.has("badge:3:30"),"quill spent once over five cuts")
			_check(r._badges["badge:-3:31"].left==2 and heals.is_empty() and t.heals.filter(func(h):return h.vfx_kind==&"lifesteal" and h.amount==0).size()==2,"both entirely overheal")
		if t.tick==6:
			_check(not r._badges.has("badge:-3:31") and r._badges["badge:5:25"].queued,"expired transformation and next tick refresh")
		if t.tick==7:
			_check(r._active.has("butterfly:5:-3:hook") and r._active.has("contact:5:-3"),"standalone follow-up and skill")
	if n==8 and s==419 and t.tick==7:
		_check(heals.has("drain:1:-5") and not r._active.has("sever:1:-7"),"real drain, no phantom execution")
	if n==8 and s==419 and t.tick==4:
		_check(r._badges["badge:1:28"].stacks==3 and r._badges["badge:1:25"].queued,"kill doesn't refill Acheron")

func _by_id(e: ENGINE,id: int) -> Dictionary:
	return e._units.filter(func(u):return u.id==id)[0]


func _duel(ch: StringName, rival: StringName) -> ENGINE:
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(ch,1,4,4)],[_unit(rival,-1,4,5)],419),"duel")
	for u in e._units:
		u.move=0
		u.dodge=0.0
		u.cd=90
		u.max_hp=10000.0
		u.hp=10000.0
	_mount(e)
	return e


func _thresholds() -> void:
	for spec in [[5,1,0.18,false],[6,2,0.18,false],[6,1,0.18,true],[6,1,0.1801,true]]:
		var e:=_duel(&"acheron",&"noelle")
		_by_id(e,1).skill_charge=spec[0]
		_by_id(e,1).cd=spec[1]
		_by_id(e,-1).hp=10000.0*spec[2]
		var t:=e.step_tick()
		_cue(t,0,0)
		_check(t.actions.any(func(a):return a.unit_id==1 and a.kind==&"skill")==spec[3],"Acheron requires both")
		_check(t.damages.any(func(h):return h.kind==&"execute")==(spec[3] and spec[2]<=0.18),"exact threshold")
	for count in [3,4]:
		var e:=ENGINE.new(_catalog)
		var a: Array[Dictionary]=[_unit(&"feixiao",1,4,4)]
		for i in count:
			a.append(_unit([&"ganyu",&"barbara",&"himeko",&"mona"][i],2+i,2+i,3))
		_check(e.start_battle(a,[_unit(&"noelle",-1,4,5)],419),"charge")
		for u in e._units:
			u.cd=90
			u.hp=50000.0
			u.max_hp=50000.0
		_mount(e)
		var first:=e.step_tick()
		_cue(first,0,0)
		_check(_by_id(e,1).skill_charge==count,"real teammate count")
		if count==4:
			e._skills._status(e._units.back(),_by_id(e,1),{"frozen":1.0},1,e._new_script(),&"debuff")
			var wait:=e.step_tick()
			_cue(wait,0,0)
			_check(not wait.actions.any(func(a):return a.unit_id==1) and _by_id(e,1).skill_charge==4,"frozen holds full")
		var t:=e.step_tick()
		_cue(t,0,0)
		_check(t.actions.any(func(a):return a.unit_id==1 and a.kind==&"skill")== (count==4),"Feixiao does not wait for CD")


func _ward() -> void:
	for power in [75,6200]:
		var e:=_duel(&"layla",&"noelle")
		_by_id(e,1).cd=1
		_by_id(e,-1).atk=power
		var t:=e.step_tick()
		_cue(t,0,0)
		_check(t.damages.filter(func(h):return h.kind==&"retaliation").size()==1 and _watch.reading._badges.has("badge:1:26")== (power==75),"last absorbed hit and unbroken shield")
		if power==6200:
			var next:=e.step_tick()
			_cue(next,0,0)
			_check(not next.damages.any(func(h):return h.kind==&"retaliation"),"no shield, no return")
	var e:=ENGINE.new(_catalog)
	_check(e.start_battle([_unit(&"layla",1,4,4)],[_unit(&"feixiao",-1,4,5),_unit(&"fu_xuan",-2,5,5)],419),"transfer test")
	for u in e._units:
		u.cd=1
		u.move=0
		u.atk=40.0
		u.max_hp=50000.0
		u.hp=50000.0
		if u.id==-1:
			u.skill_charge=4
	_mount(e)
	var t:=e.step_tick()
	_cue(t,0,0)
	_check(t.damages.filter(func(h):return h.kind==&"retaliation" and h.vfx_redirected).size()==5,"redirected reflection is not a second attacker")


func _consumption() -> void:
	for mode in ["decoy","dodge","expiry"]:
		var e:=_duel(&"shenhe",&"lynette")
		_by_id(e,1).cd=1
		var first:=e.step_tick()
		_cue(first,0,0)
		_check(first.buffs.filter(func(b):return b.kind==&"tempo" and b.target_id==1).size()==1,"carry and frontline only once")
		var foe: Dictionary=_by_id(e,-1)
		if mode=="decoy":
			e._skills.turrets[16]={"id":16,"next":2,"end":2,"cell":Vector2i(5,5),"range":2,"owner":foe,"decoy":true}
		elif mode=="expiry":
			e._skills._status(foe,_by_id(e,1),{"frozen":1.0},6,e._new_script(),&"debuff")
		else:
			foe.dodge=1.0
			for attempt in 64:
				e._rng.seed=attempt+1
				if e._rng.randf()<ENGINE.DODGE_CAP:
					e._rng.seed=attempt+1
					break
		var t:=e.step_tick()
		_cue(t,0,0)
		_check(not t.damages.any(func(h):return h.kind==&"enchanted_hit") and _watch.reading._badges.has("badge:1:30"),"not consumed: "+mode)
		if mode=="expiry":
			for step in 4:
				_cue(e.step_tick(),0,0)
			_check(not _watch.reading._badges.has("badge:1:30"),"unused quill expires")
		else:
			_check(t.damages.any(func(h):return h.get("decoy" if mode=="decoy" else "dodged",false) and h.source_id==1),"verified "+mode)
	for power in [0,4000]:
		var e:=_duel(&"firefly",&"noelle")
		_by_id(e,-1).shield=0.0
		_by_id(e,1).cd=1
		_by_id(e,-1).atk=power
		_cue(e.step_tick(),0,0)
		var t:=e.step_tick()
		_cue(t,0,0)
		_check(_watch.reading._badges.has("badge:1:31") and not t.damages.any(func(h):return h.kind==&"splash"),"unrelated to shield and no neighbours")
		if power==0:
			_check(t.heals.any(func(h):return h.vfx_kind==&"lifesteal" and h.amount==0),"full health suppressed")
		else:
			_check(_by_id(e,1).shield<=0.0,"shield broke early")
			_check(t.heals.any(func(h):return h.has("vfx_drain") and h.amount>0),"effective drain once injured")


func _refresh() -> void:
	for mode in ["assist","dead","frozen"]:
		var e:=ENGINE.new(_catalog)
		_check(e.start_battle([_unit(&"seele",1,4,4),_unit(&"noelle",2,3,4)],[_unit(&"firefly",-1,4,5),_unit(&"firefly",-2,5,5)],419),"assist")
		for u in e._units:
			u.dodge=0.0
			if u.id==1:
				u.cd=1
				if mode=="dead":
					u.hp=1.0
			elif u.id==2:
				u.atk=4000.0
			elif u.id==-1:
				u.hp=550.0
			else:
				u.hp=10000.0
				u.max_hp=10000.0
		_mount(e)
		var t:=e.step_tick()
		_cue(t,0,0)
		_check(t.buffs.any(func(b):return b.kind==&"cd_reset" and b.source_id==1)==(mode!="dead"),"assist eligibility "+mode)
		if mode=="frozen":
			e._skills._status(e._units.back(),_by_id(e,1),{"frozen":1.0},1,e._new_script(),&"debuff")
		var later:=e.step_tick()
		_cue(later,0,0)
		_check(later.damages.filter(func(h):return h.kind==&"follow_up").size()==int(mode=="assist"),"follow only if acting "+mode)
		if not e.finished:
			var after:=e.step_tick()
			_cue(after,0,0)
			_check(not after.damages.any(func(h):return h.kind==&"follow_up"),"no latent repeat")
