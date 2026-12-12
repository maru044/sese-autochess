class_name AutochessBoardCarryLogic
extends RefCounted

const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const NO_CELL := Vector2i(-1, -1)
const FLOOR_TOLERANCE := 0.58

enum State { IDLE, CARRYING, BENCH_PICKER }

var state := State.IDLE
var source := NO_CELL
var picker_cell := NO_CELL
var carried_id := 0
var _shop: SHOP


func _init(shop: SHOP = null) -> void:
	_shop = shop


static func is_board_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < SHOP.BOARD_SIZE and cell.y >= 0 and cell.y < SHOP.BOARD_SIZE


static func is_friendly_cell(cell: Vector2i) -> bool:
	return is_board_cell(cell) and cell.y < SHOP.DEPLOY_ROWS


static func cell_to_world(cell: Vector2i, origin: Vector3, column: Vector3, row: Vector3) -> Vector3:
	return origin + column * cell.x + row * cell.y if is_board_cell(cell) else Vector3.INF


static func world_to_cell(point: Vector3, origin: Vector3, column: Vector3, row: Vector3) -> Vector2i:
	if not point.is_finite() or not origin.is_finite() or not column.is_finite() or not row.is_finite():
		return NO_CELL
	var normal := row.cross(column).normalized()
	var lattice := Basis(column, normal, row)
	if absf(lattice.determinant()) < 0.00001:
		return NO_CELL
	var relative := lattice.inverse() * (point - origin)
	if absf(relative.y) > FLOOR_TOLERANCE:
		return NO_CELL
	var cell := Vector2i(floori(relative.x + 0.5), floori(relative.z + 0.5))
	return cell if is_board_cell(cell) else NO_CELL


func begin(cell: Vector2i) -> bool:
	if state != State.IDLE or not is_friendly_cell(cell) or _shop == null or _shop.battle_roster_locked:
		return false
	var unit := _shop.get_board_unit(cell.x, cell.y)
	if unit.is_empty():
		state = State.BENCH_PICKER
		picker_cell = cell
	else:
		state = State.CARRYING
		source = cell
		carried_id = int(unit.instance_id)
	return true


func cancel() -> void:
	state = State.IDLE
	source = NO_CELL
	picker_cell = NO_CELL
	carried_id = 0


func carried_unit() -> Dictionary:
	if state != State.CARRYING or _shop == null:
		return {}
	var unit := _shop.get_board_unit(source.x, source.y)
	return unit if int(unit.get("instance_id", 0)) == carried_id else {}


func drop_range(cell: Vector2i) -> Array[Vector2i]:
	if not is_friendly_cell(cell) or carried_unit().is_empty():
		return []
	return SHOP.range_cells(cell.x, cell.y, _shop.get_board_unit_attack_range(source.x, source.y))


func deploy_blocker() -> StringName:
	if state != State.BENCH_PICKER or _shop == null:
		return &"invalid_cell"
	if _shop.battle_roster_locked:
		return &"battle_roster_locked"
	if not _shop.get_board_unit(picker_cell.x, picker_cell.y).is_empty():
		return &"tile_occupied"
	if _shop.bench.is_empty():
		return &"bench_empty"
	if _shop.board.size() >= _shop.level:
		return &"board_full"
	return &""


func deploy(instance_id: int) -> Dictionary:
	var blocker := deploy_blocker()
	if not blocker.is_empty():
		return _reject(blocker)
	for index in _shop.bench.size():
		if int(_shop.bench[index].instance_id) == instance_id:
			var result := _shop.deploy_from_bench(index, picker_cell.x, picker_cell.y)
			if result.ok:
				cancel()
			return result
	return _reject(&"unit_unavailable")


func put_down(cell: Vector2i, restore_actor: Callable = Callable()) -> Dictionary:
	if carried_unit().is_empty():
		return _reject(&"unit_unavailable")
	if _shop.battle_roster_locked:
		return _reject(&"battle_roster_locked")
	var recalling := cell == NO_CELL
	if recalling:
		if _shop.bench.size() >= _shop.get_bench_capacity():
			return _reject(&"bench_full")
	elif not is_friendly_cell(cell):
		return _reject(&"enemy_half")
	if restore_actor.is_valid():
		restore_actor.call()
	var result: Dictionary
	if recalling:
		result = _shop.recall_to_bench(source.x, source.y)
	else:
		result = _shop.move_board_unit(source.x, source.y, cell.x, cell.y)
	cancel()
	return result


static func _reject(reason: StringName) -> Dictionary:
	return {"ok": false, "reason": reason}
