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
	var blessings := {}
	var primaries := {}
	var quills := {}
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
					if ch==&"eula":
						_at(pre,_row(&"charge",ch,event),2.00)
					end.append(_row(&"charge",ch,event))
			&"charge_end":
				end.append(_row(&"charge_end",ch,event))
			&"blink":
				if not role(ch).is_empty():
					_at(pre,_row(&"blink",ch,event),0.00)
			_:
				if event.kind==&"tempo" and ch==&"yukong":
					_at(pre,_row(&"wing",ch,event),1.94)
				if event.kind==&"tempo" and event.has("vfx_encore"):
					_at(pre,_row(&"fanfare",ch,event),1.83)
				if event.kind==&"tempo" and ch in [&"huahuo",&"tingyun"]:
					_at(pre,_row(&"relay",ch,event),1.91 if ch==&"huahuo" else 2.06)
				if event.kind==&"tempo" and ch==&"shenhe" and "next_hit" in event.get("vfx_tags",[]) and not quills.has(event.source_id):
					_at(pre,_row(&"quills",ch,event),1.97)
					quills[event.source_id]=true
				if event.kind==&"next_hit" and _char_id(units,event.get("vfx_origin",0)) in [&"tingyun",&"shenhe"]:
					blessings.get_or_add(Vector2i(event.source_id,event.target_id),[]).append(event.vfx_origin)
				if ch==&"ruan_mei" and event.kind==&"tempo" and event.source_id==event.target_id:
					_at(pre,_row(&"plum_wave",ch,event),1.87)
				if ch==&"yanagi" and event.kind==&"tempo" and event.source_id==event.target_id:
					_at(pre,_row(&"infuse",ch,event),1.91)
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
			if s.get("vfx_decoy",false) or ch==&"yae_miko":
				_at(pre,cue,1.88)
		if s.kind == &"fire":
			_at(pre,cue,2.23)
		end.append(cue)

	for fact: Dictionary in script.get("vfx_opening",[]):
		if fact.get("vfx_selected",false):
			_at(pre,_row(&"forced_target",&"stelle",fact),2.05)
	var damage: Array = script.get("damages", [])
	for action: Dictionary in script.get("actions", []):
		var id := int(action.unit_id)
		var ch := _char_id(units,id)
		var kit := role(ch)
		if ch==&"firefly" and action.kind==&"basic":
			primaries[id]=action.target_id
		if kit.is_empty() or (ch == &"yoimiya" and action.kind == &"basic"):
			continue
		if action.kind==&"skill" and ch in [&"xianyun",&"bronya"]:
			_at(pre,_row(&"grant_wave",ch,action),1.95 if ch==&"xianyun" else 2.12)
		var wanted := &"basic" if action.kind == &"basic" else &"skill"
		var direct: Array[Dictionary] = []
		for hit: Dictionary in damage:
			if int(hit.source_id) == id and hit.kind == wanted and not hit.get("vfx_bypass",false) and not hit.get("vfx_redirected",false):
				direct.append(hit)
		# An old sword explodes independently of the wielder's current basic strike.
		var direct_cast := not zone_sources.has(id) or ch == &"ningguang" or (ch==&"eula" and wanted==&"basic")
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
			# One windup; the keyed target plane sequences the actual cuts.
			if ch not in [&"feixiao",&"keqing"] or i==0:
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
		if detail==&"hp_cost" and ch==&"jingliu":
			# The real cost is clamped to leave one HP. Collect before the fan.
			if hit.amount>0.0 and not hit.get("vfx_redirected",false):
				_at(pre,cue,1.77)
			continue
		if detail==&"enchanted_hit" and not hit.get("vfx_redirected",false):
			var providers: Array = blessings.get(Vector2i(hit.source_id,hit.target_id),[])
			if not providers.is_empty():
				cue["providers"]=providers
		if detail==&"splash" and ch==&"firefly":
			cue["primary"]=primaries.get(hit.source_id,0)
		if detail==&"detonate" and ch in [&"yanagi",&"kafka"] and not hit.get("vfx_redirected",false):
			_at(pre,cue,2.24)
		if detail==&"retaliation" and ch!=&"layla":
			_at(pre,cue,2.32)
		if detail==&"follow_up" and ch==&"seele" and not hit.get("vfx_redirected",false):
			_at(pre,cue,2.21)
		end.append(cue)
	for heal: Dictionary in script.get("heals", []):
		var ch := _char_id(units,heal.source_id)
		if ch==&"barbara" and float(heal.amount)>0.0:
			end.append(_row(&"note",ch,heal))
		if role(ch).is_empty() or ch == &"barbara" or float(heal.amount) <= 0.0:
			continue
		var cue := _row(&"heal",ch,heal)
		end.append(cue)
		if ch not in [&"kokomi",&"xianyun"] and heal.source_id != heal.target_id and heal.get("vfx_kind") == &"cast":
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

