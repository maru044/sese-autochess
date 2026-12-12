extends "res://scripts/tools/test_autochess_vfx_roster.gd"
## Real engine + production queues. Replace avatars with anchors and drive the clock at 60 Hz.
const READ := preload("res://scripts/autochess/autochess_battle_readability.gd")
const SMALL := [[&"ganyu",&"fu_xuan",&"nicole"],[&"mona",&"noelle",&"miyabi"]]
const LARGE := [
	[&"fu_xuan",&"miyabi",&"ningguang",&"ganyu",&"kafka",&"faruzan",&"ruan_mei",&"eula"],
	[&"caesar",&"ayaka",&"silver_wolf",&"kokomi",&"mona",&"himeko",&"yanagi",&"barbara"]]

class Watch extends WRAPPER.SHOWCASE:
	var force_denial := false
	var rejected := 0

	func _lease(mesh:Mesh,shader:Shader,point:Vector3,ink:Color,bright:Color,protected:=false) -> MeshInstance3D:
		if force_denial and not protected:
			rejected += 1
			return null
		var item := super._lease(mesh,shader,point,ink,bright,protected)
		if item == null:
			rejected += 1
		return item

var _watch := Watch.new()
var _hits := 0
var _links := 0
var _ticks := 0
var _peak := 0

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
	for n in [3,8]:
		for battle_seed in [419,420,421]:
			_play(n,battle_seed)
	var natural := _watch.rejected
	_watch.force_denial = true
	for n in [3,8]:
		_play(n,419)
	_check(_watch.rejected > natural,"stress fixture exercised denied decoration leases")
	print("VFX readability %d/%d | ticks=%d hits=%d transfers=%d peak=%d denied=%d forced=%d" % [
		_checks-_fails,_checks,_ticks,_hits,_links,_peak,natural,_watch.rejected-natural])
	_director.free()
	_arena.free()
	quit(0 if _fails==0 else 1)


func _play(n: int, battle_seed: int) -> void:
	var teams := SMALL if n==3 else LARGE
	var engine := ENGINE.new(_catalog)
	var a: Array[Dictionary] = []
	var b: Array[Dictionary] = []
	for i in n:
		var x: int = [3,4,6][i] if n==3 else i+1
		var y: int = [3,4,3][i] if n==3 else 4
		a.append(_unit(teams[0][i],i+1,x,y))
		b.append(_unit(teams[1][i],-i-1,x,9-y))
	_check(engine.start_battle(a,b,battle_seed),"start")
	for f: DIRECTOR.Fighter in _director._fighters.values():
		f.status.free()
	_rebuild_actors(engine.get_units())
	for f: DIRECTOR.Fighter in _director._fighters.values():
		f.status = Node3D.new()
		_director.add_child(f.status)
	var r := _watch.reading
	for t in 14:
		if engine.finished:
			break
		_ticks += 1
		var script := engine.step_tick()
		_director._tick_script = script
		for u: Dictionary in script.units:
			_director._fighters[u.id].anchor.global_position = _director._world(u.cell)
		r.sync(_director._fighters,script,true)
		if battle_seed == 419:
			var who := 1 if n==3 else -6
			var freeze := "badge:%d:3:ice"%who
			if script.tick in [2,3,4]:
				_check(r._active.has(freeze)==(script.tick==3),"frozen only T3 %s %s"%[freeze,r._badges])
			if n==3 and script.tick==4:
				_check(r._badges.has("badge:3:4") and not r._badges.has("badge:1:1"),"share outlasts vulnerability")
			if n==8 and script.tick==4:
				_check(r._zones.size()==1,"ice held between impacts")
		_director._queue_roster()
		_director._queue_showcase()
		for frame in 236:
			_director._age = frame/60.0
			_director._advance_roster()
			_director._advance_showcase()
			if frame==148:
				_verify_aim(script)
			if frame==159:
				_director._showcase_tags()
				_director._roster_healed.clear()
				_director._roster_ward_contacts = _director._showcase_ward_impact()
				_director._roster_impact()
				r.sync(_director._fighters,script,false)
				_verify_impact(script,n,battle_seed)
			_peak = maxi(_peak,r._active.size())
			_watch._process(1.0/60.0)
			r._process(1.0/60.0)
		for key: String in r._active:
			_check(key.begins_with("badge:") or key.begins_with("ice:"),"transient expired "+key)
	_fx.clear()
	_check(r._active.is_empty() and r._badges.is_empty() and r._zones.is_empty(),"teardown")


func _verify_aim(script: Dictionary) -> void:
	var r := _watch.reading
	for row: Dictionary in script.buffs:
		if row.kind != &"aoe":
			continue
		var ch: StringName = _director._fighters[row.source_id].character
		if ch not in [&"mona",&"nicole",&"ganyu"]:
			continue
		var key := "field:%d:%s"%[row.source_id,row.cell]
		_check(r._active.has(key),"area "+key)
		var repeat: bool = row.vfx_zone>0 and row.vfx_zone_end==script.tick
		_check(r._active.has(key+":guide")!=repeat,"caster arc only on first pulse "+key)


func _verify_impact(script: Dictionary, n: int, battle_seed: int) -> void:
	var r := _watch.reading
	var expected := {}
	var transfers := {}
	for hit: Dictionary in script.damages:
		if hit.kind != &"skill" or hit.get("vfx_redirected",false) or hit.get("vfx_bypass",false):
			continue
		if hit.get("decoy",false) or hit.get("dodged",false) or hit.amount+hit.absorbed<=0.0:
			continue
		if READ.FAMILIES.has(_director._fighters[hit.source_id].character):
			expected[Vector2i(hit.source_id,hit.target_id)] = true
	for ev: Dictionary in script.buffs:
		if ev.kind==&"damage_share" and ev.amount>0.0 and _director._fighters[ev.target_id].character==&"fu_xuan":
			transfers[Vector2i(ev.source_id,ev.target_id)] = true
	_check(expected==r._contacts,"T%d contact pairs %s vs %s"%[script.tick,expected,r._contacts])
	_check(transfers==r._crossings,"actual transfers, not grants")
	for pair: Vector2i in expected:
		_check(r._active.has("contact:%d:%d"%[pair.x,pair.y]),"contact survives budget pressure")
	for pair: Vector2i in transfers:
		_check(r._active.has("share:%d:%d"%[pair.x,pair.y]),"transfer survives budget pressure")
	_hits += expected.size()
	_links += transfers.size()
	if battle_seed!=419:
		return
	if script.tick==2:
		var marked := "badge:%d:3"%(1 if n==3 else -6)
		_check(r._badges.get(marked,{}).get("queued",false) and not r._active.has(marked+":ice"),"queue is not active control %s %s"%[marked,r._badges])
		if n==8:
			var fallen: bool = script.units.any(func(u: Dictionary) -> bool: return u.id==-8 and not u.alive)
			_check(fallen and not r._badges.has("badge:-8:3"),"Barbara died on the freeze application tick")
	if n==3 and script.tick==3:
		for key in ["badge:1:1","badge:2:1","badge:-1:2","badge:-2:2","badge:1:4","badge:3:4","badge:2:5"]:
			_check(r._active.has(key),"active status "+key)
		_check(r._crossings.size()==1 and r._crossings.has(Vector2i(1,2)),"only Ganyu transferred, Nicole still protected")
	if n==8 and script.tick in [3,4]:
		_check(r._zones.size()==4-script.tick,"ice releases after second pulse")
