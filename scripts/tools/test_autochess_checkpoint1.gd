extends SceneTree

const CATALOG := preload("res://scripts/autochess/autochess_catalog.gd")
const SHOP := preload("res://scripts/autochess/autochess_shop_system.gd")

var _catalog := CATALOG.new()
var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not _check(_catalog.load_data(), "catalog loads: " + _catalog.last_error):
		_finish()
		return
	_test_catalog()
	_test_buy_and_sell()
	_test_merges()
	_test_exp()
	_test_refresh()
	_test_synergies()
	_finish()


func _test_catalog() -> void:
	var units := _catalog.get_units()
	var rules := _catalog.get_economy_rules()
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG.MANIFEST_PATH))
	var by_id := {}
	for asset in manifest.characters:
		by_id[asset.char_id] = asset
	var pairs := {}
	var assets_match := true
	for unit in units:
		pairs[unit.faction_id + "/" + unit.class_id] = true
		var asset: Dictionary = by_id.get(unit.char_id, {})
		assets_match = assets_match and asset.get("vrm_path") == unit.vrm_path and FileAccess.file_exists(unit.vrm_path)
	_check(units.size() == 48 and pairs.size() == 48, "roster has 48 distinct faction/class pairs")
	_check(assets_match and _catalog.get_unit("lumine").is_empty(), "roster assets match the VRM manifest")
	var class_counts := true
	for role in CATALOG.CLASS_IDS:
		class_counts = class_counts and _catalog.get_units_by_class(role).size() == 8
	var faction_counts := true
	for faction in CATALOG.FACTION_IDS:
		var group := _catalog.get_units_by_faction(faction)
		var fives := group.filter(func(unit: Dictionary) -> bool: return unit.cost == 5)
		faction_counts = faction_counts and group.size() == 6 and fives.size() == 1
	_check(class_counts and faction_counts, "each class has 8 units and each faction has 6 with one five-cost")
	var costs: Array[int] = []
	for cost in range(1, 6):
		costs.append(_catalog.get_units_by_cost(cost).size())
	_check(costs == [10, 10, 10, 10, 8], "cost distribution is 10/10/10/10/8")
	var odds := [
		[75, 25, 0, 0, 0], [55, 30, 15, 0, 0], [38, 35, 22, 5, 0], [25, 32, 28, 15, 0],
		[18, 25, 29, 22, 6], [12, 18, 26, 30, 14], [8, 12, 22, 36, 22],
	]
	var odds_match := true
	var odds_sum := true
	for i in odds.size():
		var actual: Array = rules.odds_by_level[str(i + 3)]
		odds_match = odds_match and actual.map(func(value: float) -> int: return int(value)) == odds[i]
		odds_sum = odds_sum and _sum(actual) == 100
	_check(odds_match and odds_sum, "all seven shops match v1.4 odds and sum to 100")
	var shop := _new_shop(111)
	_check(shop.day == 1 and shop.level == 3 and shop.exp == 0 and shop.gold == 10 and shop.free_refreshes == 1, "starting state")
	_check(shop.offers.size() == 5 and shop.bench.is_empty() and shop.board.is_empty(), "first shop and empty bench/board")
	_check(_sum(shop.pool_counts.values()) == 617 and _stock_conserved(shop), "622 copies including five reserved offers")
	_check(shop.offers == _new_shop(111).offers, "reproducible seeded offers")
	_check(shop.offers.all(func(offer: Dictionary) -> bool: return offer.cost <= 2), "level 3 offers only one- and two-cost")


func _test_buy_and_sell() -> void:
	var shop := _new_shop(451)
	var offer := shop.offers[0].duplicate()
	var previous_stock := int(shop.pool_counts[offer.char_id])
	var buy := shop.buy_offer(0)
	_check(buy.ok and shop.gold == 10 - int(offer.cost), "purchase debits the actual price")
	_check(shop.offers[0].is_empty() and shop.bench[0].stars == 1, "purchase clears offer and creates one-star")
	_check(shop.pool_counts[offer.char_id] == previous_stock and _stock_conserved(shop), "purchase transfers already reserved stock")
	var sold := shop.sell_bench_unit(0)
	_check(sold.ok and sold.gold_refunded == int(offer.cost) and shop.gold == 10, "one-star refunds original price")
	_check(shop.pool_counts[offer.char_id] == previous_stock + 1 and _stock_conserved(shop), "sale restores one copy")
	_check(not shop.buy_offer(0).ok and not shop.sell_bench_unit(0).ok, "sold offer and empty bench reject repeated transaction")


func _test_merges() -> void:
	var shop := _new_shop(51)
	shop.gold = 100
	var two_star := _buy_copies(shop, "noelle", 3)
	_check(two_star and shop.bench.size() == 1 and shop.bench[0].stars == 2, "three one-stars merge to two-star")
	var sell_two := shop.sell_bench_unit(0)
	_check(sell_two.ok and sell_two.gold_refunded == 3 and sell_two.copies_returned == 3, "one-cost two-star sale pays 3G and restores three copies")
	var three_star := _buy_copies(shop, "noelle", 9)
	_check(three_star and shop.bench.size() == 1 and shop.bench[0].stars == 3, "nine one-stars chain to three-star")
	var sell_three := shop.sell_bench_unit(0)
	_check(sell_three.ok and sell_three.gold_refunded == 9 and sell_three.copies_returned == 9 and _stock_conserved(shop), "one-cost three-star sale pays 9G and restores nine copies")

	shop = _new_shop(88)
	shop.gold = 100
	var filler_ok := _fill_with_distinct(shop, "huahuo", 4)
	var copies_ok := _buy_copies(shop, "huahuo", 8)
	_check(filler_ok and copies_ok and shop.bench.size() == 8 and _stock_conserved(shop), "eight-slot setup: four fillers plus two two-stars and two one-stars")
	var other := _find_offer(shop, "", "huahuo")
	var before_gold := shop.gold
	var before_offers := shop.offers.duplicate(true)
	var before_bench := shop.bench.duplicate(true)
	var denied := shop.buy_offer(other)
	_check(other >= 0 and denied.reason == &"bench_full" and shop.gold == before_gold and shop.offers == before_offers and shop.bench == before_bench, "full bench rejects non-merge without mutation")
	var index := _find_offer(shop, "huahuo")
	var merged := shop.buy_offer(index)
	_check(index >= 0 and merged.ok and merged.stars == 3 and shop.bench.size() == 5 and shop.gold == before_gold - 2 and _stock_conserved(shop), "full-bench purchase chains to three-star with no extra slot")
	for i in shop.bench.size():
		if shop.bench[i].char_id == "huahuo":
			var paid := shop.sell_bench_unit(i)
			_check(paid.ok and paid.gold_refunded == 16 and paid.copies_returned == 9 and _stock_conserved(shop), "two-cost three-star refund is total minus 2G")
			break

	shop = _new_shop(47)
	shop.gold = 100
	_check(_buy_copies(shop, "huahuo", 3), "two-cost two-star setup")
	var paid := shop.sell_bench_unit(0)
	_check(paid.ok and paid.gold_refunded == 5 and paid.copies_returned == 3 and _stock_conserved(shop), "two-cost two-star refund is total minus 1G")


func _test_exp() -> void:
	var shop := _new_shop(444)
	_check(_sum(_catalog.get_economy_rules().exp_to_next) == 66, "level 3 to 9 requires 66 EXP")
	shop.gold = 100
	var all_paid := true
	for i in 16:
		all_paid = all_paid and shop.buy_exp().ok
	_check(all_paid and shop.level == 8 and shop.exp == 18 and shop.get_exp_to_next() == 20, "64 purchased EXP before the final purchase")
	_check(shop.buy_exp().ok and shop.level == 9 and shop.exp == 0 and shop.gold == 32, "17 fixed purchases reach level 9 with 2 excess XP discarded")
	_check(shop.buy_exp().reason == &"max_level" and shop.gold == 32, "experience denied at max level")
	var found := {}
	for i in 24:
		shop.refresh_shop(true)
		for offer in shop.offers:
			found[offer.cost] = true
	_check(found.has(4) and found.has(5) and _stock_conserved(shop), "level 9 can draw both high tiers without stock drift")
	shop = _new_shop(5)
	shop.gold = 3
	_check(shop.buy_exp().reason == &"not_enough_gold" and shop.exp == 0 and shop.gold == 3, "cannot buy XP without 4G")


func _test_refresh() -> void:
	var shop := _new_shop(5)
	var free := shop.refresh_shop()
	_check(free.ok and free.used_free_refresh and shop.free_refreshes == 0 and shop.gold == 10 and _stock_conserved(shop), "refresh uses daily token and returns unbought stock")
	var paid := shop.refresh_shop()
	_check(paid.ok and paid.gold_paid == 2 and shop.gold == 8 and _stock_conserved(shop), "following refresh costs 2G")
	shop.gold = 1
	var before_stock := shop.pool_counts.duplicate()
	var before_offers := shop.offers.duplicate(true)
	_check(shop.refresh_shop().reason == &"not_enough_gold" and shop.gold == 1 and shop.offers == before_offers and shop.pool_counts == before_stock, "poor refresh leaves wallet, offers and pool unchanged")
	shop.gold = 0
	_check(shop.buy_offer(0).reason == &"not_enough_gold" and shop.gold == 0 and shop.offers == before_offers, "poor purchase leaves offer intact")
	shop = _new_shop(678)
	_check(shop.refresh_shop(true).ok and shop.free_refreshes == 1 and shop.gold == 10 and _stock_conserved(shop), "preview refresh spends neither gold nor token")

	shop = _new_shop(678)
	# Isolate an exhausted unlocked tier, with two copies left in the other tier.
	for char_id in shop.pool_counts:
		if _catalog.get_unit(char_id).cost <= 2:
			shop.pool_counts[char_id] = 0
	for i in shop.offers.size():
		shop.offers[i] = {}
	shop.pool_counts["huahuo"] = 2
	_check(shop.refresh_shop(true).ok, "refresh degrades when one unlocked tier is exhausted")
	var stock_count := shop.offers.filter(func(offer: Dictionary) -> bool: return not offer.is_empty()).size()
	_check(stock_count == 2 and shop.offers[0].char_id == "huahuo" and shop.offers[1].char_id == "huahuo" and shop.pool_counts.huahuo == 0, "shop shows two copies and leaves three empty without unlocking higher tiers")
	shop.gold = 10
	shop.buy_offer(0)
	shop.buy_offer(1)
	var no_stock := shop.refresh_shop()
	_check(no_stock.reason == &"out_of_stock" and shop.free_refreshes == 1 and shop.gold == 6, "fully exhausted refresh consumes no token or gold")


func _test_synergies() -> void:
	var shop := _new_shop(1)
	var active := shop.compute_active_synergies([
		{"char_id": "noelle", "stars": 2}, {"char_id": "noelle", "stars": 1}, "barbara", "fischl", "mona",
		"shenhe", "kirara", "layla", "caesar",
	])
	_check(active.factions.has("mondstadt") and active.factions.mondstadt.count == 5 and active.factions.mondstadt.economy.win_gold == 1, "faction includes same-name units and selects the highest eligible tier")
	_check(active.classes.has("defender") and active.classes.defender.count == 6 and active.classes.defender.unit_count == 6, "classes activate at 6 with duplicate units")
	_check(shop.compute_active_synergies(["noelle", "noelle"]).factions.is_empty(), "two units do not activate a faction")


func _new_shop(seed: int) -> SHOP:
	var shop := SHOP.new(_catalog)
	_check(shop.start_new_run(seed).ok, "start seeded run %d" % seed)
	return shop


func _stock_conserved(shop: SHOP) -> bool:
	var rules := _catalog.get_economy_rules()
	var tracked := shop.pool_counts.duplicate()
	for offer in shop.offers:
		if not offer.is_empty():
			tracked[offer.char_id] += 1
	for unit in shop.bench + shop.board:
		tracked[unit.char_id] += int(rules.sell.copies_by_star[int(unit.stars) - 1])
	for unit in _catalog.get_units():
		if tracked[unit.char_id] != int(rules.pool_copies_by_cost[int(unit.cost) - 1]):
			return false
	return _sum(tracked.values()) == 622


func _buy_copies(shop: SHOP, char_id: String, count: int) -> bool:
	for i in count:
		var index := _find_offer(shop, char_id)
		if index < 0 or not shop.buy_offer(index).ok:
			return false
	return true


func _fill_with_distinct(shop: SHOP, excluded_id: String, count: int) -> bool:
	var used := {excluded_id: true}
	for round_index in 100:
		for index in shop.offers.size():
			var offer := shop.offers[index]
			if offer.is_empty() or used.has(offer.char_id):
				continue
			used[offer.char_id] = true
			if not shop.buy_offer(index).ok:
				return false
			if shop.bench.size() == count:
				return true
		shop.refresh_shop(true)
	return false


func _find_offer(shop: SHOP, char_id: String, excluded_id := "") -> int:
	for round_index in 512:
		for index in shop.offers.size():
			var offer := shop.offers[index]
			if not offer.is_empty() and offer.char_id != excluded_id and (char_id.is_empty() or offer.char_id == char_id):
				return index
		if not shop.refresh_shop(true).ok:
			return -1
	return -1


func _sum(values: Array) -> int:
	var total := 0
	for value in values:
		total += int(value)
	return total


func _check(condition: bool, label: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)
	return condition


func _finish() -> void:
	print("Autochess checkpoint 01: %d/%d PASS" % [_passed, _passed + _failed])
	quit(0 if _failed == 0 else 1)