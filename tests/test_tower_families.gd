# Три семейства башен, ветки V уровня и пределы миссий.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const H = preload("res://tests/chapter_helpers.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

const CELL := Vector2i(10, 3)
const BESIDE := Vector2i(11, 3)

var balance: Dictionary = Balance.load_balance()


func _sim() -> BattleSim:
	return H.sim(balance, "bridges_north")


# Неподвижная мишень в заданной точке.
func _dummy(sim: BattleSim, pos: Vector2, type: String = "infantry",
		dist: float = 1.0) -> BattleSim.Enemy:
	var enemy := sim.spawn_enemy(type, dist)
	enemy.pos = pos
	enemy.hp = 100000.0
	enemy.max_hp = 100000.0
	return enemy


# Номера шагов и цели выстрелов.
func _volleys(sim: BattleSim, count: int) -> Array:
	var result: Array = []
	for i in range(count):
		H.fire(sim)
		for event: Dictionary in H.events(sim, "shot"):
			result.append([i, event["target_ids"]])
	return result


func test_gates_mission_limits() -> void:
	var sim := H.sim(balance, "gates")
	for type: String in ["ballista", "catapult", "mortar"]:
		assert_eq(sim.build(Vector2i(5, 4), type)["reason"], "no_type", type)
	var tower := H.tower(sim, Vector2i(5, 4), "crossbow", 2)
	assert_eq(tower.level, 2)
	assert_eq(sim.upgrade(tower.id)["reason"], "max_level")
	assert_eq(sim.next_cost(tower), -1)
	assert_true(sim.abilities.is_empty())
	assert_eq(sim.use_ability("taunt")["reason"], "not_available")


func test_levels_up_to_five_and_branch_choice() -> void:
	for type: String in ["crossbow", "ballista", "catapult"]:
		var sim := _sim()
		var tower := H.tower(sim, CELL, type)
		var family: Dictionary = balance["towers"][type]
		for level in range(1, 4):
			tower.hp -= 10.0
			var before: float = tower.hp
			var max_before: float = tower.max_hp
			assert_eq(sim.next_cost(tower), family["levels"][level]["cost"])
			assert_true(sim.upgrade(tower.id)["ok"])
			assert_near(tower.hp, before + tower.max_hp - max_before)
		assert_eq(sim.upgrade(tower.id)["reason"], "choose_branch")
		assert_eq(sim.upgrade(tower.id, "нет")["reason"], "choose_branch")
		var branch: String = family["branches"].keys()[0]
		var gold: int = sim.gold
		assert_true(sim.upgrade(tower.id, branch)["ok"])
		assert_eq(sim.gold, gold - family["branches"][branch]["cost"])
		assert_eq([tower.level, tower.branch], [5, branch])
		assert_eq(sim.tower_stats(tower), family["branches"][branch])
		assert_eq(sim.upgrade(tower.id, branch)["reason"], "max_level")


func test_burst_three_bolts_then_reload_and_retarget() -> void:
	var sim := _sim()
	H.tower(sim, CELL, "crossbow", 5, "burst")
	var first := _dummy(sim, Vector2(10, 2), "infantry", 3.0)
	var second := _dummy(sim, Vector2(10, 4), "infantry", 2.0)
	var shots: Array = _volleys(sim, 40)
	assert_eq(shots.map(func(s: Array) -> int: return s[0]), [0, 5, 9, 30, 35, 39])
	for shot: Array in shots:
		assert_eq(shot[1], [first.id] as Array[int])
	sim.towers[0].cooldown = 0.0
	H.fire(sim)
	sim.enemies.erase(first)
	sim.drain_events()
	shots = _volleys(sim, 10)
	assert_eq(shots.size(), 2)
	assert_eq(shots[0][1], [second.id] as Array[int], "новая цель")


func test_split_two_targets_one_bolt_each() -> void:
	var sim := _sim()
	var tower := H.tower(sim, CELL, "crossbow", 5, "split")
	var first := _dummy(sim, Vector2(10, 2), "infantry", 3.0)
	assert_eq(H.fire(sim).size(), 1, "одна цель — один болт")
	var second := _dummy(sim, Vector2(10, 1), "infantry", 2.0)
	var third := _dummy(sim, Vector2(10, 0), "infantry", 1.0)
	tower.cooldown = 0.0
	var queue := H.fire(sim)
	assert_eq(queue.map(func(q: Dictionary) -> int: return q["id"]), [first.id, second.id])
	assert_true(H.link(sim, tower, BESIDE))
	tower.cooldown = 0.0
	queue = H.fire(sim)
	# Первый болт прошивает дальше второй цели, второму прошивать некого.
	assert_eq(queue.map(func(q: Dictionary) -> int: return q["id"]), [first.id, second.id, third.id])


func test_ballista_armor_with_and_without_link() -> void:
	for type: String in ["knight", "ram"]:
		var sim := _sim()
		var tower := H.tower(sim, CELL, "ballista")
		var enemy := _dummy(sim, Vector2(10, 1), type)
		var armor: float = balance["enemies"][type]["armor"]
		sim.apply_queue(H.fire(sim))
		assert_near(enemy.hp, 100000.0 - (40.0 - armor * 0.5))
		assert_true(H.link(sim, tower, BESIDE))
		enemy.hp = 100000.0
		tower.cooldown = 0.0
		var queue := H.fire(sim)
		assert_eq(queue.size(), 1, "баллиста не прошивает")
		sim.apply_queue(queue)
		assert_near(enemy.hp, 99960.0, 0.001, type)


func test_siege_reaches_farther_rapid_shoots_more_often() -> void:
	var damage: Dictionary = {}
	var shots: Dictionary = {}
	var far: Dictionary = {}
	for branch: String in ["siege", "rapid"]:
		var sim := _sim()
		var tower := H.tower(sim, CELL, "ballista", 5, branch)
		var enemy := _dummy(sim, Vector2(CELL) + Vector2(-5.5, 0))
		far[branch] = H.fire(sim).size()
		enemy.pos = Vector2(10, 1)
		tower.cooldown = 0.0
		damage[branch] = H.fire(sim)[0]["amount"]
		shots[branch] = _volleys(sim, 600).size()
	assert_eq([far["siege"], far["rapid"]], [1, 0])
	assert_true(damage["siege"] > damage["rapid"])
	assert_true(shots["rapid"] > shots["siege"] * 2)


func test_catapult_splash_and_slow_only_with_link() -> void:
	var sim := _sim()
	var tower := H.tower(sim, CELL, "catapult")
	var main := _dummy(sim, Vector2(10, 1), "infantry", 3.0)
	var near := _dummy(sim, Vector2(10.9, 1), "infantry", 2.0)
	var far := _dummy(sim, Vector2(8.8, 1), "infantry", 1.0)
	sim.apply_queue(H.fire(sim))
	assert_near(main.hp, 100000.0 - 24.0)
	assert_near(near.hp, 100000.0 - 24.0)
	assert_near(far.hp, 100000.0)
	assert_near(main.slow_left, 0.0)
	assert_true(H.link(sim, tower, BESIDE))
	tower.cooldown = 0.0
	sim.apply_queue(H.fire(sim))
	assert_near(main.slow_left, 1.5)
	assert_near(main.slow_factor, 0.6)
	sim.towers.clear()
	var dist: float = 3.0
	sim.step()
	assert_near(main.dist, dist + 0.6 * BattleSim.DT)
	H.steps(sim, 45)
	var later: float = main.dist
	sim.step()
	assert_near(main.dist, later + BattleSim.DT, 0.001, "замедление прошло")


func test_tar_zone_burns_ignoring_armor_and_outlives_tower() -> void:
	var sim := _sim()
	var tower := H.tower(sim, CELL, "catapult", 5, "tar")
	var knight := _dummy(sim, Vector2(10, 1), "knight")
	sim.apply_queue(H.fire(sim))
	assert_near(knight.hp, 100000.0 - 26.0)
	assert_eq(sim.zones.size(), 1)
	assert_eq(H.events(sim, "zone_added").size(), 1)
	sim.apply_queue([Helpers.hit("tower", tower.id, 10000.0)])
	assert_true(sim.towers.is_empty())
	var hp: float = knight.hp
	for i in range(150):
		var queue: Array[Dictionary] = []
		sim.tower_system.queue_zones(sim, BattleSim.DT, queue)
		sim.apply_queue(queue)
		knight.pos = Vector2(10, 1)
	assert_near(hp - knight.hp, 80.0, 0.001, "20/с 4 секунды")
	assert_true(sim.zones.is_empty())


func test_blast_hits_wide_without_zone() -> void:
	var sim := _sim()
	H.tower(sim, CELL, "catapult", 5, "blast")
	_dummy(sim, Vector2(10, 1), "infantry", 3.0)
	_dummy(sim, Vector2(11.5, 1), "infantry", 2.0)
	var queue := H.fire(sim)
	assert_eq(queue.size(), 2)
	assert_near(queue[0]["amount"], 70.0)
	assert_true(sim.zones.is_empty())


func test_step_result_does_not_depend_on_queue_order() -> void:
	var results: Array = []
	for order: Array in Helpers.permutations([0, 1, 2, 3]):
		var sim := _sim()
		var tower := H.tower(sim, CELL, "crossbow")
		var ram := sim.spawn_enemy("ram", 1.0)
		var items: Array = [
			Helpers.hit("tower", tower.id, 1000.0),
			Helpers.hit("enemy", ram.id, 800.0, true),
			{"target": "enemy", "id": ram.id, "amount": 1.0, "physical": true,
				"slow": {"factor": 0.6, "time": 1.5}},
			{"target": "enemy", "id": ram.id, "amount": 1.0, "physical": true,
				"slow": {"factor": 0.8, "time": 3.0}},
		]
		sim.apply_queue(order.map(func(i: int) -> Dictionary: return items[i]))
		results.append([ram.hp, ram.phase, ram.slow_factor, ram.slow_left,
			sim.towers.size(), sim.towers_lost])
	for result: Array in results:
		assert_eq(result, results[0])
