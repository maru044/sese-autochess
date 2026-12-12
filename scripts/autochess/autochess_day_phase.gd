class_name AutochessDayPhase
extends RefCounted

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")

enum Phase { MORNING_SHOP, ENEMY_ARRIVAL, NOON_ACTIVITY, BATTLE_PREP, BATTLE, POST_BATTLE_REST }

signal phase_changing(next: int)
signal phase_changed(old_phase: int, new_phase: int, day_index: int)
signal advance_availability_changed

var battle_exit_guard: Callable

const CLOCK_TEXT := ["10:00", "11:00", "12:00", "13:00", "14:00", "15:00+"]
const PHASE_LABELS := [
	"上午·商店购买与敌情侦察", "上午·敌方降临与赛前热身", "中午·战术午餐", "午后·战前准备",
	"下午·自走棋战斗", "战后·结算、复活与休息",
]

var _phase: int = Phase.MORNING_SHOP
var _day_index := 1


func get_phase() -> int:
	return _phase


func get_phase_label() -> String:
	return PHASE_LABELS[_phase]


func get_clock_text() -> String:
	return CLOCK_TEXT[_phase]


func is_plan_projection_phase() -> bool:
	return not is_board_live_phase()


func is_board_live_phase() -> bool:
	return _phase == Phase.BATTLE_PREP or _phase == Phase.BATTLE


func set_phase(phase: int) -> int:
	if phase < Phase.MORNING_SHOP or phase > Phase.POST_BATTLE_REST or phase == _phase:
		return _phase
	var old := _phase
	phase_changing.emit(phase)
	_phase = phase
	phase_changed.emit(old, _phase, _day_index)
	return _phase


func reset_to_morning(day_index: int) -> void:
	_day_index = day_index
	set_phase(Phase.MORNING_SHOP)


func can_advance_phase() -> bool:
	return _phase != Phase.BATTLE or not battle_exit_guard.is_valid() or bool(battle_exit_guard.call())


func advance_phase(shop: SHOP = null) -> int:
	if not can_advance_phase():
		return _phase
	if _phase != Phase.POST_BATTLE_REST:
		if shop != null and shop.day > 0:
			_day_index = shop.day
		return set_phase(_phase + 1)
	if shop == null:
		_day_index += 1
	else:
		var result := shop.advance_to_next_day()
		if not result.ok:
			return _phase
		_day_index = shop.day
	return set_phase(Phase.MORNING_SHOP)