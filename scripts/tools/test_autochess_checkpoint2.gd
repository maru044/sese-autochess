extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")
const COURTYARD_SCENE := preload("res://scenes/island/l1_central_courtyard.tscn")

var _catalog := CATALOG.new()
var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if _check(_catalog.load_data(), "load roster"):
		_test_deploy_and_move()
		_test_full_bench_merge()
		_test_cascading_board_merge()
		_test_synergies_and_range()
		_test_courtyard_grid()
	print("Autochess checkpoint 02: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)


func _test_deploy_and_move() -> void:
	var shop := _new_shop(21)
	var ids := {}
	for char_id in ["noelle", "barbara", "fischl", "ningguang"]:
		var bought := _buy(shop, char_id)
		if not _check(bought.get("ok", false), "buy deployment fixture " + char_id):
			return
		ids[char_id] = bought.instance_id
	var id_count := {}
	for unit in shop.bench:
		id_count[unit.instance_id] = true
	_check(id_count.size() == 4 and not id_count.has(0), "owned copies have unique positive instance IDs")

	var invalid := shop.deploy_from_bench(0, 4, 5)
	_check(invalid.reason == &"invalid_cell" and shop.bench.size() == 4 and shop.board.is_empty(), "enemy half rejects deployment without mutation")
	_check(shop.deploy_from_bench(0, -1, 0).reason == &"invalid_cell" and shop.deploy_from_bench(0, 10, 0).reason == &"invalid_cell", "horizontal board bounds")
	_check(shop.deploy_from_bench(99, 0, 0).reason == &"unit_unavailable", "invalid bench index rejected")
	_check(shop.deploy_from_bench(0, 0, 0).ok and shop.deploy_from_bench(0, 1, 1).ok and shop.deploy_from_bench(0, 2, 4).ok, "deploy three pieces in the player half")
	_check(shop.get_board_unit(0, 0).get("instance_id") == ids.noelle and shop.bench.size() == 1, "deploy preserves identity and clears its bench slot")
	_check(shop.deploy_from_bench(0, 3, 3).reason == &"board_full" and shop.board.size() == shop.level, "deployment cap rejects empty cell")
	_check(shop.deploy_from_bench(0, 1, 1).ok and shop.board.size() == 3, "bench-board swap works at population cap")
	_check(shop.get_board_unit(1, 1).get("instance_id") == ids.ningguang and shop.bench[0].instance_id == ids.barbara and not shop.bench[0].has("x"), "swap preserves both IDs and clears outgoing coordinates")

	var board_before := shop.board.duplicate(true)
	_check(shop.move_board_unit(0, 0, 0, 5).reason == &"invalid_cell" and shop.board == board_before, "enemy destination rejected without mutation")
	_check(shop.move_board_unit(5, 2, 7, 2).reason == &"unit_unavailable", "cannot move an empty square")
	_check(shop.move_board_unit(0, 0, 9, 4).ok and shop.get_board_unit(9, 4).get("instance_id") == ids.noelle and shop.get_board_unit(0, 0).is_empty(), "move to an empty border cell")
	_check(shop.move_board_unit(9, 4, 2, 4).ok, "move onto occupied board cell")
	_check(shop.get_board_unit(2, 4).get("instance_id") == ids.noelle and shop.get_board_unit(9, 4).get("instance_id") == ids.fischl, "board swap preserves both identities")
	_check(shop.recall_to_bench(1, 1).ok and shop.bench[1].instance_id == ids.ningguang and not shop.bench[1].has("y"), "recall clears board coordinates and appends to bench")
	_check(shop.recall_to_bench(1, 1).reason == &"unit_unavailable", "cannot recall the same piece twice")
	var stock := int(shop.pool_counts.noelle)
	var gold := shop.gold
	var sold := shop.sell_board_unit(2, 4)
	_check(sold.ok and sold.gold_refunded == 1 and sold.copies_returned == 1 and shop.gold == gold + 1, "board sale pays correct one-star refund")
	_check(shop.pool_counts.noelle == stock + 1 and shop.get_board_unit(2, 4).is_empty() and _stock_conserved(shop), "board sale clears cell and restores stock")


func _test_full_bench_merge() -> void:
	var shop := _new_shop(44)
	if not _check(_buy(shop, "huahuo").get("ok", false) and shop.deploy_from_bench(0, 5, 2).ok, "deploy the merge anchor"):
		return
	var anchor_id: int = shop.board[0].instance_id
	for id in ["huahuo", "barbara", "noelle", "fischl", "ningguang", "kirara", "yukong", "ellen"]:
		if not _check(_buy(shop, id).get("ok", false), "fill bench with " + id):
			return
	_check(shop.bench.size() == 8 and _stock_conserved(shop), "bench full at eight legal occupied slots")
	var board_before := shop.board.duplicate(true)
	var bench_before := shop.bench.duplicate(true)
	_check(shop.recall_to_bench(5, 2).reason == &"bench_full" and shop.board == board_before and shop.bench == bench_before, "full bench rejects recall without mutation")
	var index := _find_offer(shop, "mona")
	_check(index == -1, "current shop cannot produce locked three-cost")
	index = _find_offer(shop, "yoimiya")
	if not _check(index >= 0, "find a non-merge two-cost at level three"):
		return
	var old_gold := shop.gold
	_check(shop.buy_offer(index).reason == &"bench_full" and shop.gold == old_gold, "full bench still rejects unrelated purchase")

	var changes: Array[int] = []
	shop.board_changed.connect(func() -> void: changes.append(1))
	var gained := _buy(shop, "huahuo")
	var anchored := shop.get_board_unit(5, 2)
	_check(gained.get("ok", false) and gained.get("stars") == 2 and shop.bench.size() == 7, "full bench allows cross-area merge")
	_check(anchored.get("instance_id") == anchor_id and anchored.get("star") == 2 and anchored.get("stars") == 2, "promoted piece keeps its deployed instance and exact cell")
	_check(changes.size() == 1 and _stock_conserved(shop), "cross-zone purchase publishes one board update and conserves stock")
	var sale := shop.sell_board_unit(5, 2)
	_check(sale.ok and sale.gold_refunded == 5 and sale.copies_returned == 3 and _stock_conserved(shop), "two-cost two-star sale refunds 5G and returns three copies")


func _test_cascading_board_merge() -> void:
	var shop := _new_shop(105)
	for x in [0, 1]:
		for copy in 3:
			if not _check(_buy(shop, "noelle").get("ok", false), "purchase bench two-star material"):
				return
		_check(shop.deploy_from_bench(0, x, 0).ok and shop.get_board_unit(x, 0).get("star") == 2, "deploy completed two-star")
	if not _check(_buy(shop, "noelle").get("ok", false) and shop.deploy_from_bench(0, 6, 4).ok, "deploy new one-star anchor"):
		return
	var anchor_id: int = shop.get_board_unit(6, 4).instance_id
	_check(_buy(shop, "noelle").get("ok", false), "keep second one-star on bench")
	var cascade := _buy(shop, "noelle")
	_check(cascade.get("ok", false) and cascade.get("stars") == 3 and shop.board.size() == 1 and shop.bench.is_empty(), "cross-area one-star merge consumes two other deployed two-stars")
	_check(shop.get_board_unit(6, 4).get("instance_id") == anchor_id and shop.get_board_unit(6, 4).get("star") == 3, "cascade preserves original board anchor")
	_check(shop.get_board_unit(0, 0).is_empty() and shop.get_board_unit(1, 0).is_empty() and _stock_conserved(shop), "consumed board tiles clear and all nine copies remain owned")
	var sold := shop.sell_board_unit(6, 4)
	_check(sold.ok and sold.gold_refunded == 9 and sold.copies_returned == 9 and _stock_conserved(shop), "board three-star sale returns nine copies")


func _test_synergies_and_range() -> void:
	var shop := _new_shop(200)
	for i in 2:
		_check(_buy(shop, "noelle").get("ok", false), "buy one of two same-name starters")
		_check(shop.deploy_from_bench(0, i, 0).ok, "deploy same-name starters separately")
	_check(_buy(shop, "barbara").get("ok", false) and shop.deploy_from_bench(0, 2, 0).ok, "third Mondstadt piece deploys")
	var active := shop.get_board_synergies()
	_check(active.faction_counts.get("mondstadt") == 3 and active.class_counts.get("defender") == 2, "board traits count deployed duplicates")
	_check(active.factions.get("mondstadt", {}).get("count") == 3 and active.classes.is_empty(), "only eligible board trait activates")
	var at_corner := shop.get_board_range_cells(0, 0)
	_check(at_corner.size() == 3 and Vector2i(1, 1) in at_corner and Vector2i.ZERO not in at_corner, "Chebyshev range clips at corner and omits source cell")
	_check(shop.recall_to_bench(2, 0).ok and shop.get_board_synergies().factions.is_empty(), "recall immediately removes trait activation")

	shop = _new_shop(312)
	_check(shop.buy_exp().ok and shop.level == 4, "unlock four board slots")
	for char_id in ["noelle", "fischl", "yukong", "yoimiya"]:
		var y := 4 if shop.board.is_empty() else 3
		_check(_buy(shop, char_id).get("ok", false) and shop.deploy_from_bench(0, shop.board.size(), y).ok, "deploy sniper aura fixture " + char_id)
	var cells := shop.get_board_range_cells(0, 4)
	_check(Vector2i(2, 6) in cells and Vector2i(3, 7) not in cells, "Sniper 3 adds one cell to ally range across the center line")
	_check(_stock_conserved(shop), "deployment, recall and synergy checks preserve card inventory")


func _test_courtyard_grid() -> void:
	var courtyard := COURTYARD_SCENE.instantiate()
	root.add_child(courtyard)
	var player_back: Vector3 = (courtyard.grid_to_world(0, 0) + courtyard.grid_to_world(9, 0)) * 0.5
	var enemy_back: Vector3 = (courtyard.grid_to_world(0, 9) + courtyard.grid_to_world(9, 9)) * 0.5
	_check(player_back.x > enemy_back.x and player_back.z > enemy_back.z, "player back row is southeast of enemy back row")
	var stand_right := Vector3.UP.cross(player_back - enemy_back).normalized()
	var columns: Vector3 = courtyard.grid_to_world(9, 0) - courtyard.grid_to_world(0, 0)
	_check(columns.normalized().dot(stand_right) > 0.99, "columns run left to right from the southeast stand")
	courtyard.global_position = Vector3(4.0, 0.2, -3.0)
	courtyard.rotation.y = 0.35
	var mesh := courtyard.find_child("*Courtyard_Board_Tiles*", true, false) as MeshInstance3D
	var arrays := mesh.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var top := mesh.get_aabb().end.y
	var matches := 0
	for i in vertices.size():
		if not is_equal_approx(vertices[i].y, top):
			continue
		var from_uv := uvs[i] * 10.0 - Vector2(0.5, 0.5)
		var uv_cell := Vector2i(from_uv.round())
		if from_uv.distance_squared_to(Vector2(uv_cell)) < 0.000001:
			var cell := Vector2i(uv_cell.x, 9 - uv_cell.y)
			var center: Vector3 = courtyard.grid_to_world(cell.x, cell.y)
			if center.distance_to(mesh.to_global(vertices[i])) < 0.001:
				matches += 1
	_check(matches == 100, "all 100 transformed grid centers align to authored glass tile tops")

	var occupied: Array[Vector2i] = [Vector2i(4, 2)]
	var ranges: Array[Vector2i] = [Vector2i(4, 2), Vector2i(5, 5)]
	courtyard.set_board_highlights(occupied, Vector2i(4, 2), ranges, true)
	var state: Image = courtyard._tile_state_image
	var selected := state.get_pixel(4, 7)
	var range_pixel := state.get_pixel(5, 4)
	_check(selected.r > 0.95 and selected.g < 0.75 and selected.a > 0.8, "selected cell takes highlight priority")
	_check(range_pixel.r > 0.95 and range_pixel.b > 0.65 and range_pixel.a > 0.2, "range may highlight enemy half without allowing deployment")
	_check(state.get_pixel(3, 6).a > 0.0 and state.get_pixel(0, 0).a == 0.0, "deployment tint is confined to the southeast half")
	var no_cells: Array[Vector2i] = []
	courtyard.set_board_highlights(occupied, Vector2i(-1, -1), no_cells, false)
	_check(state.get_pixel(4, 7).b > 0.8 and state.get_pixel(4, 7).a > 0.4, "occupied square stays blue with terminal closed")
	courtyard.set_board_highlights(no_cells, Vector2i(-1, -1), no_cells, false)
	_check(state.get_pixel(4, 7).a == 0.0 and courtyard._board_material.get_shader_parameter("board_fx_strength") == 0.0, "empty uninspected board clears glow")
	courtyard.set_tile_state(2, 1, Color.RED)
	_check(state.get_pixel(2, 8).is_equal_approx(Color.RED) and state.get_pixel(2, 1).a == 0.0, "direct tile effect uses the same board mapping")
	courtyard.free()


func _new_shop(seed: int) -> SHOP:
	var shop := SHOP.new(_catalog)
	_check(shop.start_new_run(seed).ok, "start seeded run %d" % seed)
	shop.gold = 100
	return shop


func _buy(shop: SHOP, id: String) -> Dictionary:
	var index := _find_offer(shop, id)
	return shop.buy_offer(index) if index >= 0 else {}


func _find_offer(shop: SHOP, id: String) -> int:
	for refresh in 220:
		for index in shop.offers.size():
			if shop.offers[index].get("char_id") == id:
				return index
		if not shop.refresh_shop(true).ok:
			return -1
	return -1


func _stock_conserved(shop: SHOP) -> bool:
	var counts := shop.pool_counts.duplicate()
	for offer in shop.offers:
		if not offer.is_empty():
			counts[offer.char_id] += 1
	var rules := _catalog.get_economy_rules()
	for unit in shop.bench + shop.board:
		counts[String(unit.char_id)] += int(rules.sell.copies_by_star[int(unit.star) - 1])
	for config in _catalog.get_units():
		if counts[config.char_id] != int(rules.pool_copies_by_cost[int(config.cost) - 1]):
			return false
	return true


func _check(condition: bool, label: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: ", label)
	return condition
