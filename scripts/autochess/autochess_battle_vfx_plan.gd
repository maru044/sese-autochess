extends RefCounted
## Converts immutable battle output into time-ordered visual-only cues.
## This module never changes counters, damage, targeting or RNG.

const PATH := "res://data/autochess/battle_vfx_kits.json"
const RANGED := [&"arrow",&"orb",&"sigil",&"gem",&"disc",&"tracer",&"cannon"]
const INSTANTS := [&"tempo",&"shield_tempo",&"heal_ready",&"heal_ready_used",&"retaliate",&"cd",&"cd_reset",
	&"taunt",&"debuff",&"dot",&"cleanse",&"next_hit",&"damage_share",&"knockback"]
static var _kits: Dictionary


static func kits() -> Dictionary:
	if _kits.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary and parsed.get("schema", 0) == 1:
			_kits = parsed.get("roles", {})
	return _kits


static func role(ch: StringName) -> Dictionary:
	return kits().get(String(ch), {})


static func compose(script: Dictionary) -> Dictionary:
	var pre: Array[Dictionary] = []
	var end: Array[Dictionary] = []
	var units := {}
	for row: Dictionary in script.get("units", []):
		units[int(row.id)] = row
	var zone_sources := {}
	var index := int(script.get("tick", 0)) * 128
	for event: Dictionary in script.get("buffs", []):
		var ch := _char_id(units,event.get("source_id",event.get("vfx_source_id",0)))
		match event.kind:
			&"aoe":
				if ch == &"nicole" or event.get("vfx_cells",[]).is_empty() or role(ch).is_empty():
					continue
				var cue := _row(&"area",ch,event)
				cue["id"] = index
				index += 1
				zone_sources[event.source_id] = true
				_at(pre, cue, 2.06)
				end.append(cue)
			&"charge":
				if not role(ch).is_empty() and not event.get("vfx_cells",[]).is_empty():
					zone_sources[event.source_id] = true
					end.append(_row(&"charge",ch,event))
			&"charge_end":
				end.append(_row(&"charge_end",ch,event))
			&"blink":
				if not role(ch).is_empty():
					_at(pre,_row(&"blink",ch,event),0.00)
			_:
				if not role(ch).is_empty() and event.kind in INSTANTS:
					var visual_char := _char_id(units,event.get("vfx_origin",event.get("source_id",0)))
					end.append(_row(event.kind,visual_char,event))
	for shape: Dictionary in script.get("vfx_shapes", []):
		var ch := _char_id(units,shape.source_id)
		if role(ch).is_empty():
			continue
		var cue := _row(&"cleave",ch,shape)
		cue["id"] = index
		index += 1
		zone_sources[shape.source_id] = true
		_at(pre,cue,2.11)
		end.append(cue)
	for s: Dictionary in script.get("summons", []):
		var ch := _char_id(units,s.get("source_id",s.get("vfx_source_id",0)))
		if role(ch).is_empty():
			continue
		var cue := _row(s.kind,ch,s)
		if s.kind == &"spawn":
			zone_sources[s.source_id] = true
		if s.kind == &"fire":
			_at(pre,cue,2.23)
		end.append(cue)

	var damage: Array = script.get("damages", [])
	for action: Dictionary in script.get("actions", []):
		var id := int(action.unit_id)
		var ch := _char_id(units,id)
		var kit := role(ch)
		if kit.is_empty() or (ch == &"yoimiya" and action.kind == &"basic"):
			continue
		var wanted := &"basic" if action.kind == &"basic" else &"skill"
		var direct: Array[Dictionary] = []
		for hit: Dictionary in damage:
			if int(hit.source_id) == id and hit.kind == wanted and not hit.get("vfx_bypass",false) and not hit.get("vfx_redirected",false):
				direct.append(hit)
		var direct_cast := not zone_sources.has(id) or ch == &"ningguang"
		var flight: bool = StringName(kit.basic) in RANGED and not (ch == &"kirara" and action.kind == &"skill")
		if action.kind == &"skill" and (not flight or direct.is_empty() or not direct_cast):
			if ch not in [&"barbara", &"nicole", &"noelle"]:
				var windup := _row(&"cast",ch,action)
				_at(pre,windup,1.84)
		if direct.is_empty() or not direct_cast:
			continue
		for i in mini(direct.size(), 5):
			var packet: Dictionary = direct[i]
			var cue := _row(&"projectile" if flight else &"strike",ch,packet)
			cue["count"] = direct.size()
			cue["step"] = i
			cue["active"] = action.kind == &"skill"
			var time := _release(StringName(kit.basic), i) if flight else 2.54
			_at(pre,cue,time)
			end.append(cue)

	for hit: Dictionary in damage:
		var ch := _char_id(units,hit.source_id)
		if role(ch).is_empty():
			continue
		var detail := StringName(hit.kind)
		if hit.get("vfx_bypass",false) and detail in [&"basic",&"skill",&"follow_up"]:
			detail = &"true_damage"
		if detail not in [&"follow_up",&"hp_cost",&"splash",&"true_damage",&"execute",&"retaliation",&"enchanted_hit",&"dot",&"detonate",&"death_splash"]:
			continue
		var cue := _row(detail,ch,hit)
		if detail == &"retaliation":
			_at(pre,cue,2.32)
		end.append(cue)
	for heal: Dictionary in script.get("heals", []):
		var ch := _char_id(units,heal.source_id)
		if role(ch).is_empty() or ch == &"barbara" or float(heal.amount) <= 0.0:
			continue
		var cue := _row(&"heal",ch,heal)
		end.append(cue)
		if heal.source_id != heal.target_id and heal.get("vfx_kind") == &"cast":
			_at(pre,cue,2.14)
	for grant: Dictionary in script.get("shields", []):
		var ch := _char_id(units,grant.source_id)
		if not role(ch).is_empty() and float(grant.amount) > 0.0:
			end.append(_row(&"ward",ch,grant))
	for meter: Dictionary in script.get("vfx_meters", []):
		var ch := _char_id(units,meter.source_id)
		if not role(ch).is_empty():
			end.append(_row(meter.kind,ch,meter))
	pre.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return float(a.at) < float(b.at))
	return {"pre":pre,"impact":end}


static func _char_id(units: Dictionary, id: int) -> StringName:
	return StringName(units.get(id,{}).get("char_id",""))


static func _row(route: StringName, ch: StringName, payload: Dictionary) -> Dictionary:
	return {"route":route,"character":ch,"event":payload}


static func _at(queue: Array[Dictionary], entry: Dictionary, seconds: float) -> void:
	var cue := entry.duplicate(false)
	cue["at"] = seconds
	queue.append(cue)


static func _release(style: StringName, index: int) -> float:
	match style:
		&"tracer": return minf(2.47 + index*0.042,2.60)
		&"cannon": return minf(2.31 + index*0.061,2.59)
		&"arrow": return minf(2.14 + index*0.082,2.52)
		&"gem": return minf(2.06 + index*0.090,2.48)
		_: return minf(2.10 + index*0.080,2.51)

