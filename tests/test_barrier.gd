# Застава: ворота на дороге — стройка, оглушение, удар, гибель.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const TowerSystem = preload("res://sim/tower_system.gd")
const H = preload("res://tests/chapter_helpers.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

# Клетки прямого участка дороги первой миссии: 6, 9 и 4 клетки от входа.
const CELL := Vector2i(6, 2)
const CELL_2 := Vector2i(9, 2)
const CELL_3 := Vector2i(4, 2)

var balance: Dictionary = Balance.load_balance()


func _sim(mission: String = "gates") -> BattleSim:
	var sim := H.sim(balance, mission)
	# Страж в стороне: сам никого не держит.
	sim.hero.pos = Vector2(5, 4) if mission == "gates" else Vector2(0, 0)
	return sim


func _row(level: int) -> Dictionary:
	return balance["towers"]["barrier"]["levels"][level - 1]


func _barrier(sim: BattleSim, cell: Vector2i, level: int = 1) -> TowerSystem.Tower:
	return H.tower(sim, cell, "barrier", level)


func _enemy(sim: BattleSim, type: String, dist: float, lane: int = 0) -> BattleSim.Enemy:
	var enemy := sim.spawn_enemy(type, dist, lane)
	enemy.hp = 100000.0
	enemy.max_hp = 100000.0
	return enemy


# Шаги до оглушения; false — не дождались.
func _until_stunned(sim: BattleSim, enemy: BattleSim.Enemy, limit: int = 600) -> bool:
	for i in range(limit):
		sim.step()
		if enemy.stun_left > 0.0:
			return true
	return false


# Сколько шагов подряд враг стоит после оглушения.
func _still_steps(sim: BattleSim, enemy: BattleSim.Enemy) -> int:
	var at: float = enemy.dist
	for i in range(600):
		sim.step()
		if enemy.dist != at:
			return i
	return -1


func test_built_only_on_road_away_from_ends() -> void:
	var sim := _sim()
	assert_eq(sim.can_build(Vector2i(5, 4), "barrier")["reason"], "not_road")
	assert_eq(sim.can_build(Vector2i(2, 6), "barrier")["reason"], "not_road", "ворота")
	# edge = 1,5 от обоих концов линии.
	for cell: Vector2i in [Vector2i(0, 2), Vector2i(1, 2), Vector2i(3, 6)]:
		assert_eq(sim.can_build(cell, "barrier")["reason"], "road_edge", str(cell))
	for cell: Vector2i in [Vector2i(2, 2), Vector2i(4, 6)]:
		assert_true(sim.can_build(cell, "barrier")["ok"], str(cell))
	assert_eq(sim.can_build(CELL, "crossbow")["reason"], "road", "башням дорога закрыта")
	sim.gold = int(_row(1)["cost"]) - 1
	assert_eq(sim.can_build(CELL, "barrier")["reason"], "no_gold")
	sim.gold = int(_row(1)["cost"])
	# Враг на клетке стройке не мешает.
	_enemy(sim, "infantry", 6.0)
	assert_true(sim.build(CELL, "barrier")["ok"])
	assert_eq(sim.gold, 0)
	assert_eq(sim.towers[0].max_hp, float(_row(1)["hp"]))
	assert_eq(sim.can_build(CELL, "barrier")["reason"], "occupied")


func test_limit_and_free_place_after_loss() -> void:
	var sim := _sim()
	assert_eq(balance["towers"]["barrier"]["max_count"], 2)
	var first := _barrier(sim, CELL)
	_barrier(sim, CELL_2)
	assert_eq(sim.can_build(CELL_3, "barrier")["reason"], "max_count")
	sim.resolve_damage([Helpers.hit("tower", first.id, first.max_hp)])
	assert_eq(sim.towers.size(), 1)
	assert_eq(sim.towers_lost, 0, "цель не срывается")
	assert_true(sim.can_build(CELL_3, "barrier")["ok"])


func test_stuns_once_for_exact_time_and_enemy_reaches_gate() -> void:
	for level in [1, 2]:
		var sim := _sim()
		var tower := _barrier(sim, CELL, level)
		var enemy := _enemy(sim, "infantry", 4.0)
		assert_true(_until_stunned(sim, enemy))
		assert_near(enemy.dist, 6.0 - 0.4)
		assert_eq(enemy.stunned_by, [tower.id] as Array[int])
		assert_near(enemy.stun_left, _row(level)["stun"])
		var events: Array = H.events(sim, "stunned")
		assert_eq(events.size(), 1)
		assert_eq([events[0]["id"], events[0]["tower_id"]], [enemy.id, tower.id])
		assert_eq(_still_steps(sim, enemy), roundi(float(_row(level)["stun"]) / BattleSim.DT))
		assert_eq(enemy.stun_left, 0.0)
		H.steps(sim, 900)
		assert_true(sim.enemies.is_empty(), "дошёл до ворот")
		assert_eq(sim.gate_hp, sim.gate_max_hp - 1)
		assert_eq(H.events(sim, "stunned").size(), 0, "второй раз не оглушает")


func test_big_step_does_not_skip_stop_point() -> void:
	var sim := _sim()
	_barrier(sim, CELL_2)
	_barrier(sim, CELL)
	var enemy := sim.spawn_enemy("infantry", 3.0)
	var queue: Array[Dictionary] = []
	sim.enemies[0].stunned_by.clear()
	BattleSim.EnemyAi.move_all(sim, 20.0, queue)
	assert_near(enemy.dist, 6.0 - 0.4, 0.001, "первая по пути, остаток шага теряется")


func test_two_barriers_give_two_stuns() -> void:
	var sim := _sim()
	_barrier(sim, CELL)
	_barrier(sim, CELL_2)
	var enemy := _enemy(sim, "runner", 3.0)
	H.steps(sim, 600)
	assert_eq(H.events(sim, "stunned").size(), 2)
	assert_eq(enemy.stunned_by.size(), 2)


func test_passed_or_returning_beyond_point_is_not_stunned() -> void:
	var sim := _sim()
	var passed := _enemy(sim, "infantry", 5.7)
	_barrier(sim, CELL)
	var returning := _enemy(sim, "infantry", 7.0)
	returning.mode = "return"
	returning.return_dist = 7.0
	H.steps(sim, 90)
	assert_true(passed.stunned_by.is_empty() and returning.stunned_by.is_empty())
	assert_eq(returning.mode, "road")


func test_stunned_does_not_hit_but_can_be_held_and_taunted() -> void:
	var sim := _sim("bridges_north")
	_barrier(sim, Vector2i(7, 1), 2)
	sim.towers[0].cooldown = 1000.0
	var enemy := _enemy(sim, "infantry", 4.0)
	assert_true(_until_stunned(sim, enemy))
	sim.hero.pos = enemy.pos
	var hp: float = sim.hero.hp
	sim.step()
	assert_true(enemy.held, "оглушённого можно удержать")
	assert_true(sim.use_ability("shield")["ok"])
	var stunned: int = 1
	while enemy.stun_left > 0.0:
		assert_eq(sim.hero.hp, hp, "оглушённый не бьёт")
		sim.step()
		stunned += 1
	assert_eq(stunned, roundi(float(_row(2)["stun"]) / BattleSim.DT), "время идёт и при удержании")
	H.steps(sim, 30)
	assert_true(sim.hero.hp < hp, "после оглушения бьёт")

	# «Вызов» не снимает оглушение: к стражу идёт после него.
	var other := _enemy(sim, "infantry", 4.0)
	sim.hero.pos = Vector2(9, 3)
	sim.release_all()
	sim.enemies.erase(enemy)
	assert_true(_until_stunned(sim, other))
	assert_true(sim.use_ability("taunt")["ok"])
	var at: Vector2 = other.pos
	while other.stun_left > 0.0:
		assert_eq(other.pos, at)
		sim.step()
	H.steps(sim, 15)
	assert_eq(other.mode, "taunt")
	assert_true(other.pos != at)


func test_shared_cell_works_on_both_lanes() -> void:
	# Общий участок: у двух мостов и в осаде.
	for case: Array in [["bridges_north", Vector2i(3, 4)], ["siege", Vector2i(3, 4)]]:
		var sim := _sim(case[0])
		_barrier(sim, case[1])
		for lane in range(sim.map.lane_count()):
			var at: float = sim.map.cell_dist(case[1], lane)
			assert_true(at >= 0.0, "%s: клетка на линии %d" % [case[0], lane])
			var enemy := _enemy(sim, "infantry", at - 1.0, lane)
			assert_true(_until_stunned(sim, enemy), "%s: линия %d" % [case[0], lane])
			assert_near(enemy.dist, at - 0.4)


func test_level_one_does_not_hit_level_two_does() -> void:
	for level in [1, 2, 3]:
		var sim := _sim("bridges_north")
		var tower := _barrier(sim, Vector2i(7, 1), level)
		var enemy := _enemy(sim, "knight", sim.map.cell_dist(Vector2i(7, 1), 0) - 0.4)
		var queue: Array[Dictionary] = H.fire(sim)
		var shots: Array = H.events(sim, "shot")
		if level == 1:
			assert_true(queue.is_empty() and shots.is_empty())
			continue
		assert_eq(shots.size(), 1)
		assert_eq(shots[0]["tower_type"], "barrier")
		assert_eq([queue[0]["id"], queue[0]["amount"], queue[0]["physical"], tower.level],
			[enemy.id, float(_row(level)["damage"]), true, level])
		sim.apply_queue(queue)
		assert_eq(enemy.max_hp - enemy.hp,
			float(_row(level)["damage"]) - balance["enemies"]["knight"]["armor"])


func test_one_strike_hits_several_enemies() -> void:
	var sim := _sim()
	var limit: int = _row(2)["targets"]
	_barrier(sim, CELL, 2)
	for i in range(limit + 1):
		_enemy(sim, "infantry", 6.1 + i * 0.1)
	sim.drain_events()
	sim.step()
	var shots: Array = sim.drain_events().filter(
		func(e: Dictionary) -> bool: return e["type"] == "shot")
	assert_eq(shots.size(), 1)
	assert_eq((shots[0]["target_ids"] as Array).size(), limit)
	# Не достаётся самому дальнему от ворот.
	assert_eq(sim.enemies[0].hp, sim.enemies[0].max_hp)
	for i in range(1, limit + 1):
		assert_near(sim.enemies[i].hp, sim.enemies[i].max_hp - float(_row(2)["damage"]))


func test_upgrade_up_to_three_and_mission_limit() -> void:
	var sim := _sim("bridges_north")
	var tower := _barrier(sim, Vector2i(7, 1))
	for level in [2, 3]:
		var gold: int = sim.gold
		assert_eq(sim.next_cost(tower), _row(level)["cost"])
		assert_true(sim.upgrade(tower.id)["ok"])
		assert_eq([tower.level, tower.branch, tower.max_hp, sim.gold],
			[level, "", float(_row(level)["hp"]), gold - int(_row(level)["cost"])])
	assert_eq(sim.next_cost(tower), -1)
	assert_eq(sim.upgrade(tower.id)["reason"], "max_level")
	var limited := _sim()
	var other := _barrier(limited, CELL, 2)
	assert_eq(limited.upgrade(other.id)["reason"], "max_level", "gates: предел II")


func test_ram_smashes_ahead_without_stopping() -> void:
	var sim := _sim("bridges_north")
	var behind := Vector2i(10, 1)
	var ram := _enemy(sim, "ram", sim.map.cell_dist(behind, 0) + 1.0)
	_barrier(sim, behind)
	_barrier(sim, Vector2i(7, 1), 3)
	var from: float = ram.dist
	var steps: int = 300
	H.steps(sim, steps)
	assert_eq(sim.towers.size(), 1, "снесена только передняя")
	assert_eq(sim.towers[0].cell, behind)
	assert_eq(sim.towers_lost, 0)
	assert_true(ram.stunned_by.is_empty())
	assert_near(ram.dist, from + steps * BattleSim.DT * float(balance["enemies"]["ram"]["speed"]),
		0.001, "не останавливается")


func test_sapper_breaks_barrier() -> void:
	var sim := _sim("bridges_north")
	var tower := _barrier(sim, Vector2i(7, 1))
	var sapper := _enemy(sim, "sapper", 2.0)
	sim.step()
	assert_eq([sapper.mode, sapper.target_tower_id], ["hunt", tower.id])
	H.steps(sim, 600)
	assert_true(sim.towers.is_empty())
	assert_eq(sim.towers_lost, 0)
	assert_true(H.events(sim, "tower_destroyed").size() == 1)


func test_engineer_repairs_barrier() -> void:
	var sim := _sim("siege")
	var tower := _barrier(sim, Vector2i(3, 4))
	sim.resolve_damage([Helpers.hit("tower", tower.id, 100.0)])
	for hero: RefCounted in sim.heroes:
		if hero.type == "engineer":
			hero.pos = Vector2(3, 3)
	var hp: float = tower.hp
	H.steps(sim, 30)
	assert_true(tower.hp > hp)


func test_link_forbidden() -> void:
	var sim := _sim()
	var tower := _barrier(sim, CELL)
	sim.hero.pos = Vector2(CELL)
	assert_eq(sim.link(tower.id)["reason"], "no_link")
	assert_eq([sim.link_target_id, sim.link_active], [-1, false])


func test_loss_does_not_break_goal() -> void:
	var sim := _sim("bridges_north")
	var tower := _barrier(sim, Vector2i(7, 1))
	sim.resolve_damage([Helpers.hit("tower", tower.id, 100000.0)])
	assert_true(BattleSim.Outcome.goal_met(sim.mission["goal"], "victory", sim.gate_hp,
		sim.towers_lost))
