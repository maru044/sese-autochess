extends SceneTree
## Real-seed semantic and focused cue/cleanup regression. The level's normal renderer is tested separately.
const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const ENGINE := preload("res://scripts/autochess/autochess_battle_engine.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const ISLAND := preload("res://scripts/clover_island.gd")
const SKILL := preload("res://scripts/autochess/autochess_skill_runtime.gd")
const VFX := preload("res://scripts/autochess/autochess_battle_vfx.gd")
const DIRECTOR := preload("res://scripts/autochess/autochess_battle_3d_director.gd")

var _checks := 0
var _fails := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var catalog := CATALOG.new()
	_check(catalog.load_data(),"catalog")
	var shop := SHOP.new(catalog)
	var island := ISLAND.new()
	island._deploy_board_preview(shop,true)
	island.free()
	var engine := ENGINE.new(catalog)
	_check(engine.start_battle(shop.board,engine.get_wave(1),140,shop.gold),"same formal preview deployment and engine seed")
	var start := engine.get_battle_status()
	var ids := {}
	for u: Dictionary in start.units:
		ids[u.char_id] = u.id
	_check(ids.has("yoimiya") and ids.has("nicole") and ids.has("barbara") and ids.has("noelle"),"four actual showcase actors")
	var tick_one := engine.step_tick()
	var tick_two := engine.step_tick()
	var tick_three := engine.step_tick()
	var tick_four := engine.step_tick()
	var hit_one: Dictionary = _select(tick_one.damages,func(row: Dictionary) -> bool: return row.source_id == ids.yoimiya and row.kind == &"basic")
	var hit_two: Dictionary = _select(tick_two.damages,func(row: Dictionary) -> bool: return row.source_id == ids.yoimiya and row.kind == &"basic")
	_check(float(hit_one.absorbed) > 0.0 and is_zero_approx(hit_one.amount),"first fire arrow must block, not hit body")
	_check(float(hit_two.amount) > 0.0 and is_zero_approx(hit_two.absorbed),"second fire arrow must hit body only")
	var shield_end: Dictionary = _select(tick_two.damages,func(row: Dictionary) -> bool: return row.target_id == ids.noelle and row.absorbed > 0.0)
	_check(shield_end.vfx_shield_before > 0.0 and shield_end.vfx_shield_after == 0.0,"true Noelle break crossing recorded")
	var real_area: Dictionary = _select(tick_three.buffs,func(row: Dictionary) -> bool: return row.kind == &"aoe" and row.source_id == ids.nicole)
	_check(real_area.vfx_cells.size() == 9 and Vector2i(3,4) in real_area.vfx_cells and Vector2i(5,6) in real_area.vfx_cells,"real cast covers all nine cells")
	_check(real_area.vfx_target_ids == PackedInt32Array([ids.kirara]),"area coverage and affected actors are independent")
	_check(SKILL.area_footprint(Vector2i(0,0),1).size() == 4 and SKILL.area_footprint(Vector2i(0,5),1).size() == 6,
		"corner and edge never paint off the board")
	_check(SKILL.area_footprint(Vector2i(9,9),1).all(func(c: Vector2i) -> bool: return c.x in [8,9] and c.y in [8,9]),"far corner clipped")
	var zero := _select(tick_three.heals,func(row: Dictionary) -> bool: return row.source_id == ids.barbara and row.target_id == ids.nicole)
	_check(zero.amount == 0.0 and zero.overheal > 0.0 and zero.vfx_kind == &"cast","overheal is real but not a recover cue")
	_check(tick_four.heals.any(func(row: Dictionary) -> bool: return row.source_id == ids.barbara and row.vfx_kind == &"hot" and row.amount > 0.0),
		"subsequent HOT is distinct")
	_check(tick_four.damages.filter(func(row: Dictionary) -> bool: return row.source_id == ids.yoimiya and row.kind == &"basic" and not row.vfx_bypass).size() == 2,
		"two real shot packets")
	_render_cues(ids,tick_one,tick_two,tick_three,tick_four)
	while not engine.finished:
		engine.step_tick()
	_check(engine.tick == 10,"gameplay reference matches before")
	print("Autobattle four showcase VFX: %d/%d PASS" % [_checks - _fails, _checks])
	quit(0 if _fails == 0 else 1)

func _render_cues(ids: Dictionary, tick_one: Dictionary, tick_two: Dictionary, tick_three: Dictionary, tick_four: Dictionary) -> void:
	var director := DIRECTOR.new()
	root.add_child(director)
	director.set_process(false)
	var courtyard: Node3D = load("res://scenes/island/l1_central_courtyard.tscn").instantiate()
	root.add_child(courtyard)
	director._courtyard = courtyard
	var wrapper := VFX.new()
	director.add_child(wrapper)
	director._effects = wrapper
	var fx := wrapper.showcase
	fx.set_process(false)
	var state := tick_one
	for u: Dictionary in state.units:
		var fighter := DIRECTOR.Fighter.new()
		fighter.id = u.id
		fighter.character = u.char_id
		fighter.allied = u.side == &"player"
		fighter.anchor = Node3D.new()
		director.add_child(fighter.anchor)
		fighter.anchor.global_position = director._world(u.cell)
		director._fighters[fighter.id] = fighter
	fx.give_ward(ids.noelle,director._fighters[ids.noelle].anchor,0.59,false)
	director._tick_script = tick_one
	director._queue_showcase()
	var flight := _select(director._showcase_queue, func(row: Dictionary) -> bool: return row.kind == &"fire")
	director._age = flight.at+0.09
	director._advance_showcase()
	_check(fx._running >= 4 and director._showcase_arrows.size() == 1,"flight leases real ribbons, arrow and accents")
	director._showcase_tags()
	var after_block: int = fx._running
	_check(after_block > 4,"blocked arrow gives local shield cue and deflected accents")
	director._showcase_ward_impact()
	_check(fx.has_ward(ids.noelle) and fx._wards[ids.noelle].flash > 0.0,"shield stays when absorbing without break")
	fx._process(1.0)
	_check(fx.has_ward(ids.noelle),"no artificial time-to-live")
	director._tick_script = tick_two
	director._showcase_ward_impact()
	_check(not fx.has_ward(ids.noelle) and fx._running > 0,"zero shield shatters instead of staying")
	director._tick_script = tick_three
	director._queue_showcase()
	var song := _select(director._showcase_queue, func(row: Dictionary) -> bool: return row.kind == &"song")
	_check(song.cue.receivers.size() == 2 and song.cue.receivers.all(func(row: Dictionary) -> bool: return row.target.id != ids.nicole),
		"No transfer ribbon for a target with only overheal")
	director._age = 2.34
	director._advance_showcase()
	_check(fx._areas.size() == 1,"footprint is drawn before resolve")
	director._showcase_tags()
	fx._process(0.49)
	_check(fx._areas.is_empty(),"footprint releases after impact")
	director._tick_script = tick_four
	director._queue_showcase()
	_check(director._showcase_arrows.size() == 2,"paired arrows survive routing as two effects")
	_check(not director._showcase_queue.any(func(row: Dictionary) -> bool: return row.kind == &"song"),"HOT does not replay cast origin")
	director._age = 2.45
	director._advance_showcase()
	wrapper.clear()
	_check(fx._areas.is_empty() and fx._wards.is_empty() and fx._jobs.is_empty() and fx._running == 0,
		"clear or skip releases every transient and persistent lease")
	fx._process(2.0)
	_check(fx._running == 0,"deferred particles cannot reappear after clear")
	for i in 8:
		fx.fire_arrow(Vector3(i,1,0),Vector3(i,1,-2),0.4,0.08,0)
		fx.heal_recover(Vector3(i,0,0),false)
		fx.clear()
	_check(fx._running == 0 and fx._pool.size() < VFX.SHOWCASE.MAX_TRANSIENT,
		"repeat cleanup reuses the pool without creating growing retained effects")
	director.free()
	courtyard.free()

func _select(rows: Array, predicate: Callable) -> Dictionary:
	for row: Dictionary in rows:
		if predicate.call(row):
			return row
	return {}

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_fails += 1
		print("FAIL: ",message)

