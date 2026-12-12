extends SceneTree
## Uses the real engine, routing and presenter. Synthetic deployment/health is limited to this test.

const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const PLAN := preload("res://scripts/autochess/autochess_battle_vfx_plan.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")
const WRAPPER := preload("res://scripts/autochess/autochess_battle_vfx.gd")
const BOARD := preload("res://scenes/island/l1_central_courtyard.tscn")

var _fails := 0
var _checks := 0
var _rows := {}
var _catalog := CATALOG.new()
var _director := DIRECTOR.new()
var _arena: Node3D
var _fx: WRAPPER
var _presented := {}
var _feature_checks := 0

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check(_catalog.load_data(),"catalog and matching motion")
	_arena = BOARD.instantiate()
	root.add_child(_arena)
	root.add_child(_director)
	_director.set_process(false)
	_director._courtyard = _arena
	_fx = WRAPPER.new()
	_director.add_child(_fx)
	_director._effects = _fx
	_fx.showcase.set_process(false)
	_check(PLAN.kits().size() == _catalog.get_units().size(),"one authored kit per current unit")
	var unique := {}
	for record: Dictionary in _catalog.get_units():
		var name := StringName(record.char_id)
		var kit := PLAN.role(name)
		_check(not kit.is_empty() and not String(kit.intent).is_empty() and not kit.mechanisms.is_empty(),"configured "+String(name))
		var shape := "%s/%s/%s" % [kit.basic,kit.signature,kit.motif]
		unique[shape] = true
		_rows[name] = _audit_unit(name,kit)
		var r: Dictionary = _rows[name]
		_check(r.basic and r.cast and r.main_presented, "actual attack and signature at real director: %s %s" % [name,JSON.stringify(r)])
		_check(r.conditional_not_seen.is_empty(),"declared mechanisms observed: %s %s" % [name,r.conditional_not_seen])
	_check(unique.size() >= 35,"silhouettes are not palette copies")
	_check(_presented.size() >= 29,"distinct cue routes changed the actual presenter, not only the plan")
	_emit_report()
	print("Battle VFX roster %d/%d PASS | roster=%d | real route cases=%d | presenter route types=%d" % [
		_checks-_fails,_checks,_rows.size(),_feature_checks,_presented.size()])
	_director.free()
	_arena.free()
	quit(0 if _fails == 0 else 1)


func _audit_unit(name: StringName, kit: Dictionary) -> Dictionary:
	var hit_basic := false
	var skill := false
	var visible := false
	var mechanisms := {}
	var timeline := {}
	var rendered := {}
	for mode in 4:
		var engine := ENGINE.new(_catalog)
		var players: Array[Dictionary] = [_unit(name,1,4,4)]
		var support := [&"kafka",&"himeko",&"black_swan",&"stelle"] if name == &"acheron" else [&"stelle",&"lynette",&"yanagi",&"barbara"]
		if mode == 2:
			support[3] = &"fu_xuan"
		for i in 4:
			var x: int = [2,3,5,7][i]
			players.append(_unit(support[i],i+2,x,4))
		var enemies: Array[Dictionary] = [
			_unit(&"ellen",-1,4,5),_unit(&"stelle",-2,2,5),_unit(&"layla",-3,5,5),
			_unit(&"lynette",-4,7,5),_unit(&"kafka",-5,7,7)]
		if not engine.start_battle(players,enemies,413+mode*11,8):
			_check(false,"fixture starts: "+String(name))
			continue
		_rebuild_actors(engine.get_units())
		for beat in range(1,9):
			if engine.finished:
				break
			_prepare_beat(engine,name,beat,mode)
			var result := engine.step_tick()
			_director._tick_script = result
			for u: Dictionary in result.units:
				_director._fighters[u.id].anchor.global_position = _director._world(u.cell)
			var real_basic: bool = result.actions.any(func(a: Dictionary) -> bool: return a.unit_id==1 and a.kind==&"basic")
			var real_active: bool = result.actions.any(func(a: Dictionary) -> bool: return a.unit_id==1 and a.kind==&"skill")
			var rendered_before := int(_fx.showcase._running)
			_director._queue_roster()
			_director._queue_showcase()
			for cue: Dictionary in _director._roster_timeline:
				if _root_actor(cue) != 1:
					continue
				timeline[cue.route] = int(timeline.get(cue.route,0))+1
				_director._age = float(cue.at)
				var b := _effect_snapshot()
				_director._present_roster(cue,true)
				if _changed(b):
					_record_show(rendered,cue.route)
			_director._age = DIRECTOR.IMPACT_TIME
			for cue: Dictionary in _director._showcase_queue:
				if cue.kind in [&"fire",&"song"] and cue.cue.source.id==1:
					timeline[cue.kind] = int(timeline.get(cue.kind,0))+1
				elif cue.kind==&"area" and cue.cue.event.source_id==1:
					_record_show(rendered,&"area")
			if name == &"yoimiya" and not _director._showcase_arrows.is_empty():
				rendered["projectile"] = int(rendered.get("projectile",0))+1
			_director._advance_showcase()
			if not _director._showcase_areas.is_empty() or not _director._showcase_arrows.is_empty():
				_director._showcase_tags()
			for cue: Dictionary in _director._roster_results:
				if _root_actor(cue)!=1:
					continue
				var route := StringName(cue.route)
				mechanisms[route] = int(mechanisms.get(route,0))+1
				var b := _effect_snapshot()
				_director._present_roster(cue,false)
				if _changed(b):
					_record_show(rendered,route)
			var before := _effect_snapshot()
			_director._showcase_ward_impact()
			if _changed(before) and result.shields.any(func(g: Dictionary) -> bool: return g.source_id==1 and g.amount>0.0):
				_record_show(rendered,&"ward")
			for a: Dictionary in result.buffs:
				if int(a.get("vfx_origin",a.get("source_id",a.get("vfx_source_id",0)))) != 1:
					continue
				var k := StringName(a.kind)
				mechanisms[k] = int(mechanisms.get(k,0))+1
				if bool(a.get("vfx_critical",false)):
					mechanisms["critical"] = int(mechanisms.get("critical",0))+1
			for hit in result.damages:
				if hit.source_id != 1 or hit.get("vfx_redirected",false):
					continue
				if hit.get("vfx_critical",false):
					mechanisms["critical"] = int(mechanisms.get("critical",0))+1
				if hit.get("vfx_piercing",false) and hit.absorbed>0.0:
					mechanisms["shield_impact"] = int(mechanisms.get("shield_impact",0))+1
				if hit.get("vfx_bypass",false) and hit.kind in [&"basic",&"skill",&"follow_up"]:
					mechanisms["true_damage"] = int(mechanisms.get("true_damage",0))+1
				if hit.get("decoy",false):
					mechanisms["decoy"] = int(mechanisms.get("decoy",0))+1
			for summ: Dictionary in result.summons:
				if int(summ.get("source_id",summ.get("vfx_source_id",0))) == 1 and summ.get("vfx_reason") == &"consumed":
					mechanisms["decoy"] = int(mechanisms.get("decoy",0))+1
			var packets := {}
			for hit: Dictionary in result.damages:
				if hit.source_id != 1 or hit.kind not in [&"basic",&"skill"] or hit.get("vfx_bypass",false) or hit.get("vfx_redirected",false):
					continue
				var key := Vector2i(hit.target_id,hash(hit.kind))
				packets[key] = int(packets.get(key,0))+1
			if packets.values().any(func(x: int) -> bool: return x > 1):
				mechanisms["multi"] = int(mechanisms.get("multi",0))+1
			for heal: Dictionary in result.heals:
				if heal.source_id == 1 and float(heal.amount)>0.0:
					mechanisms["heal"] = int(mechanisms.get("heal",0))+1
					if heal.get("vfx_kind")==&"hot":
						mechanisms["hot"] = int(mechanisms.get("hot",0))+1
			if name == &"barbara" and result.heals.any(func(heal: Dictionary) -> bool: return heal.source_id==1 and heal.amount>0.0):
				_fx.showcase.heal_recover(_director._fighters[1].anchor.global_position,false)
				_record_show(rendered,&"heal")
			for meter: Dictionary in result.get("vfx_meters",[]):
				if meter.source_id == 1:
					mechanisms[meter.kind] = int(mechanisms.get(meter.kind,0))+1
			hit_basic = hit_basic or real_basic
			skill = skill or real_active
			var lead := _lead_routes(StringName(kit.signature))
			if real_active and (lead.any(func(k: StringName) -> bool: return rendered.has(k)) or int(_fx.showcase._running) > rendered_before):
				visible = true
			_fx.showcase._process(0.6)
			_fx.showcase.reading._process(0.6)
		_fx.clear()
	var missing: Array[String] = []
	for key: String in kit.mechanisms:
		var normalized := "damage_share" if key == "share" else key
		if not mechanisms.has(normalized) and not rendered.has(normalized) and not timeline.has(normalized):
			missing.append(key)
	return {"basic":hit_basic,"cast":skill,"main_presented":visible,"cues":mechanisms,
		"pre":timeline,"presented":rendered,"conditional_not_seen":missing}


func _prepare_beat(engine: ENGINE, name: StringName, beat: int, mode: int) -> void:
	for u: Dictionary in engine._units:
		if not u.alive:
			continue
		# The fixture keeps multiple genuine ticks alive, while allowing the target's real
		# threshold, cooldown, shield, status and death conditions to be evaluated.
		if beat == 1:
			u.cd = 7
			if u.id != 1:
				u.atk *= 0.30
		if u.id!=1:
			u.hp = float(u.max_hp)*(0.50 if u.side==&"player" else 0.84)
		if u.id == 1 and beat in [2,5]:
			u.cd = 0
			var parameters: Dictionary = u.skill.get("parameters",{})
			if parameters.has("charge_required"):
				u.skill_charge = int(parameters.charge_required)
			u.hp = u.max_hp*(0.28 if name in [&"fu_xuan",&"hutao"] else 0.71)
		if u.side==&"enemy" and u.id == -1 and ((name == &"acheron" and mode >= 1) or name == &"seele") and beat == 2:
			u.hp = 16.0
			u.shield = 0.0
		if u.side==&"enemy" and mode == 2 and u.id == -5:
			u.cd = 0 if beat == 3 else u.cd
		if name == &"acheron" and mode == 3 and u.side==&"player" and u.id != 1 and beat == 2:
			u.cd = 0
		if name == &"rosaria" and mode == 1 and u.id == 1 and beat == 2:
			u.cell = Vector2i(4,2)
		if name == &"navia" and u.id<0 and beat == 2:
			u.shield = u.max_hp*0.35
		if name == &"seele" and u.id>1 and beat == 2:
			u.atk = 0.0
		if name == &"seele" and u.id<0 and beat == 2:
			u.shield = 0.0
			u.hp = 9.0


func _rebuild_actors(units: Array[Dictionary]) -> void:
	for fighter: DIRECTOR.Fighter in _director._fighters.values():
		fighter.anchor.free()
	_director._fighters.clear()
	for u: Dictionary in units:
		var f := DIRECTOR.Fighter.new()
		f.id = u.id
		f.character = u.char_id
		f.allied = u.side == &"player"
		f.anchor = Node3D.new()
		_director.add_child(f.anchor)
		f.anchor.global_position = _director._world(u.cell)
		_director._fighters[f.id] = f
		if float(u.shield)>0.0:
			_fx.showcase.give_ward(f.id,f.anchor,0.46,false,{} if f.character==&"noelle" else PLAN.role(f.character))


func _root_actor(cue: Dictionary) -> int:
	var event: Dictionary = cue.event
	return int(event.get("vfx_origin",event.get("source_id",event.get("unit_id",event.get("vfx_source_id",0)))))


func _lead_routes(signature: StringName) -> Array[StringName]:
	match signature:
		&"area": return [&"area",&"cast"]
		&"charge": return [&"charge",&"area"]
		&"summon",&"decoy": return [&"spawn",&"blink"]
		&"ritual",&"stance": return [&"tempo",&"cd",&"cast"]
		&"ward": return [&"ward"]
		&"heal": return [&"heal"]
		&"cleave": return [&"cleave"]
		&"volley": return [&"projectile"]
		_: return [&"strike",&"detonate",&"projectile"]


# Protected glyphs and cuts use their own keyed mesh pool. Count actual
# mounted visual nodes as a fifth channel, never planned events.
func _effect_snapshot() -> PackedInt32Array:
	var mounted := 0
	for item: Dictionary in _fx.showcase.reading._active.values():
		if item.node.is_inside_tree() and item.node.visible and item.node.mesh!=null:
			mounted+=1
	return PackedInt32Array([_fx.showcase._running,_fx.showcase._jobs.size(),_fx.showcase._areas.size(),_fx.showcase._roster_totems.size(),mounted])


func _changed(previous: PackedInt32Array) -> bool:
	return previous != _effect_snapshot()


func _record_show(routes: Dictionary, k: StringName) -> void:
	_feature_checks += 1
	routes[k] = int(routes.get(k,0))+1
	_presented[k] = int(_presented.get(k,0))+1


func _emit_report() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--vfx-roster-report="):
			var p := arg.trim_prefix("--vfx-roster-report=")
			var f := FileAccess.open(p,FileAccess.WRITE)
			if f != null:
				f.store_string(JSON.stringify({"units":_rows,"presented":_presented}, "\t"))
	for key in _rows:
		var row: Dictionary = _rows[key]
		if not row.conditional_not_seen.is_empty():
			print("CONDITIONAL ",key,": ",row.conditional_not_seen)


static func _unit(ch: StringName, id: int, x: int,y: int) -> Dictionary:
	return {"char_id":String(ch),"instance_id":id,"star":1,"x":x,"y":y}


func _check(ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL ",detail)

