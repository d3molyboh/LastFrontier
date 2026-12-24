extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const TowerSystem = preload("res://sim/tower_system.gd")

var balance: Dictionary = Balance.load_balance()


func _sim(gold: int = 1000) -> BattleSim:
	var sim := BattleSim.new(balance, 1, "test")
	sim.gold = gold
	return sim


func _build(sim: BattleSim, cell: Vector2i, level: int = 1) -> TowerSystem.Tower:
	var id: int = sim.build(cell)["tower_id"]
	if level == 2:
		sim.upgrade(id)
	return sim.towers[sim.towers.size() - 1]


# Один вызов стрельбы без движения врагов.
func _fire(sim: BattleSim) -> Array[Dictionary]:
	var queue: Array[Dictionary] = []
	sim.tower_system.queue_shots(sim, BattleSim.DT, queue)
	return queue


func _events(sim: BattleSim, type: String) -> Array:
	return sim.drain_events().filter(func(e: Dictionary) -> bool: return e["type"] == type)


func _state(sim: BattleSim) -> Array:
	var result: Array = [sim.gold, sim.hero.pos, sim.hero.path.duplicate(), sim.hero.moving,
		sim.link_target_id, sim.link_active]
	for tower: TowerSystem.Tower in sim.towers:
		result.append([tower.id, tower.cell, tower.level, tower.cooldown])
	return result


func _refused(sim: BattleSim, call: Callable, expected: Dictionary) -> void:
	var before: Array = _state(sim)
	assert_eq(call.call(), expected)
	assert_eq(_state(sim), before, "отказ %s изменил состояние" % expected["reason"])


func _no(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


func test_prices_and_missing() -> void:
	var sim := _sim(79)
	var poor: Dictionary = {"ok": false, "reason": "no_gold", "missing": 1}
	_refused(sim, sim.can_build.bind(Vector2i(5, 4)), poor)
	_refused(sim, sim.build.bind(Vector2i(5, 4)), poor)
	sim.gold = 139
	assert_eq(sim.build(Vector2i(5, 4)), {"ok": true, "reason": "", "tower_id": 1})
	assert_eq(sim.gold, 59)
	_refused(sim, sim.can_upgrade.bind(1), poor)
	_refused(sim, sim.upgrade.bind(1), poor)
	sim.gold = 200
	assert_eq(sim.build(Vector2i(6, 4))["tower_id"], 2)
	sim.towers[0].cooldown = 0.5
	assert_true(sim.upgrade(1)["ok"])
	assert_eq(sim.gold, 60)
	assert_eq(sim.towers[0].level, 2)
	assert_near(sim.towers[0].cooldown, 0.5)
	_refused(sim, sim.can_upgrade.bind(1), _no("max_level"))
	_refused(sim, sim.upgrade.bind(1), _no("max_level"))
	_refused(sim, sim.upgrade.bind(99), _no("no_tower"))


func test_forbidden_cells() -> void:
	var sim := _sim(0)
	var cases: Dictionary = {
		Vector2i(-1, 0): "out_of_bounds", Vector2i(13, 0): "out_of_bounds",
		Vector2i(0, 9): "out_of_bounds", Vector2i(5, 2): "road", Vector2i(10, 4): "road",
		Vector2i(0, 4): "wall", Vector2i(2, 8): "wall", Vector2i(2, 6): "gate",
		Vector2i(4, 3): "shortcut", Vector2i(4, 5): "shortcut",
	}
	for cell: Vector2i in cases:
		_refused(sim, sim.build.bind(cell), _no(cases[cell]))
	sim.gold = 80
	_build(sim, Vector2i(5, 4))
	_refused(sim, sim.build.bind(Vector2i(5, 4)), _no("occupied"))


func test_finished_refuses() -> void:
	var sim := _sim()
	_build(sim, Vector2i(5, 4))
	sim.phase = "finished"
	_refused(sim, sim.build.bind(Vector2i(-1, 0)), _no("finished"))
	_refused(sim, sim.upgrade.bind(1), _no("finished"))
	_refused(sim, sim.link.bind(1), _no("finished"))


func test_target_is_furthest_then_lowest_id() -> void:
	var sim := _sim()
	_build(sim, Vector2i(6, 4))
	_build(sim, Vector2i(6, 3))
	sim.spawn_enemy("infantry", 5.0)
	var first := sim.spawn_enemy("infantry", 7.0)
	sim.spawn_enemy("infantry", 7.0)
	var queue := _fire(sim)
	assert_eq(queue.size(), 2, "обе башни стреляют")
	for item in queue:
		assert_eq(item["id"], first.id)
		assert_true(item["physical"])
	assert_near(first.hp, 48.0, 0.001, "урон только в очереди")


func test_range_border() -> void:
	for level: int in [1, 2]:
		var reach: float = balance["towers"]["crossbow"]["levels"][level - 1]["range"]
		for extra: float in [0.0, 0.01]:
			var sim := _sim()
			var tower := _build(sim, Vector2i(6, 4), level)
			var enemy := sim.spawn_enemy("infantry", 6.0)
			enemy.pos = Vector2(tower.cell) + Vector2(0, -(reach + extra))
			assert_eq(_fire(sim).size(), 1 if extra == 0.0 else 0, "уровень %d +%f" % [level, extra])


func test_rate_over_minute() -> void:
	for level: int in [1, 2]:
		var sim := _sim()
		_build(sim, Vector2i(5, 3), level)
		var enemy := sim.spawn_enemy("infantry", 5.0)
		enemy.hp = 100000.0
		var shots: int = 0
		for i in range(1800):
			enemy.dist = 5.0
			sim.step()
			shots += _events(sim, "shot").size()
		assert_eq(shots, 75 if level == 1 else 84, "уровень %d" % level)


func test_idle_does_not_store_shots() -> void:
	var sim := _sim()
	_build(sim, Vector2i(5, 3))
	for i in range(300):
		assert_true(_fire(sim).is_empty())
	sim.spawn_enemy("infantry", 5.0)
	var ticks: Array = []
	for i in range(49):
		if not _fire(sim).is_empty():
			ticks.append(i)
	assert_eq(ticks, [0, 24, 48])


func test_knight_armor() -> void:
	for level: int in [1, 2]:
		var sim := _sim()
		_build(sim, Vector2i(5, 3), level)
		var knight := sim.spawn_enemy("knight", 5.0)
		sim.step()
		assert_near(knight.hp, 115.0 if level == 1 else 111.0)


func test_pierce() -> void:
	var sim := _sim()
	var tower := _build(sim, Vector2i(6, 4))
	sim.hero.pos = Vector2(6, 3)
	var main := sim.spawn_enemy("infantry", 9.0)
	var near := sim.spawn_enemy("infantry", 1.0)
	var far := sim.spawn_enemy("infantry", 2.0)
	var aside := sim.spawn_enemy("infantry", 3.0)
	main.pos = Vector2(6, 2)
	near.pos = Vector2(6.3, 3)
	far.pos = Vector2(6, 2.5)
	aside.pos = Vector2(6.4, 3.5)
	_fire(sim)
	assert_eq(_events(sim, "shot")[0]["target_ids"], [main.id] as Array[int], "без связи одна цель")
	assert_true(sim.link(tower.id)["ok"])
	tower.cooldown = 0.0
	var queue := _fire(sim)
	var shot: Dictionary = _events(sim, "shot")[0]
	assert_eq(shot["target_ids"], [main.id, near.id] as Array[int])
	assert_true(shot["pierce"])
	assert_true(shot["linked"])
	assert_eq(shot["from"], Vector2(6, 4))
	assert_eq(shot["to"], Vector2(6, 2))
	assert_eq(queue.size(), 2)
	for item in queue:
		assert_near(item["amount"], 9.0)
	near.pos = Vector2(6.36, 3)
	far.pos = Vector2(6, 5)
	tower.cooldown = 0.0
	_fire(sim)
	shot = _events(sim, "shot")[0]
	assert_eq(shot["target_ids"], [main.id] as Array[int], "вне линии и позади башни")
	assert_false(shot["pierce"])


func test_link_after_approach() -> void:
	var sim := _sim()
	var tower := _build(sim, Vector2i(8, 4))
	assert_true(sim.link(tower.id)["ok"])
	assert_eq(sim.link_target_id, tower.id)
	assert_false(sim.link_active)
	assert_true(sim.hero.moving)
	assert_true(sim.hero.path[-1] != Vector2(8, 4), "не клетка башни")
	_refused(sim, sim.link.bind(tower.id), _no("already_linked"))
	var on: Array = []
	for i in range(150):
		sim.step()
		on.append_array(_events(sim, "link_on"))
	assert_true(sim.link_active)
	assert_false(sim.hero.moving)
	assert_eq(on.size(), 1)
	assert_eq(on[0]["tower_id"], tower.id)


func test_link_inside_radius() -> void:
	var sim := _sim()
	var tower := _build(sim, Vector2i(5, 4))
	assert_true(sim.link(tower.id)["ok"])
	assert_true(sim.link_active)
	assert_false(sim.hero.moving)
	assert_eq(sim.hero.pos, Vector2(4, 4))
	sim.unlink()
	sim.move_hero(Vector2i(9, 4))
	sim.step()
	sim.hero.pos = Vector2(4.2, 4)
	assert_true(sim.link(tower.id)["ok"])
	for i in range(30):
		sim.step()
		assert_true(sim.link_active)
	assert_eq(sim.hero.pos, Vector2(4, 4), "остановка в ближайшей клетке")


func test_link_breaks() -> void:
	var sim := _sim()
	var first := _build(sim, Vector2i(5, 4))
	var second := _build(sim, Vector2i(3, 4))
	_refused(sim, sim.unlink, _no("no_tower"))
	_refused(sim, sim.link.bind(99), _no("no_tower"))
	sim.link(first.id)
	sim.drain_events()
	assert_true(sim.move_hero(Vector2i(5, 5))["ok"])
	assert_eq(sim.link_target_id, first.id, "клетка в радиусе сохраняет связь")
	assert_true(sim.link_active)
	assert_true(sim.link(second.id)["ok"])
	var events: Array = sim.drain_events()
	assert_eq(events[0], {"type": "link_off", "tower_id": first.id})
	assert_eq(sim.link_target_id, second.id)
	for i in range(60):
		sim.step()
	assert_true(sim.link_active)
	sim.drain_events()
	sim.move_hero(Vector2i(9, 4))
	assert_eq(sim.link_target_id, -1, "сброс сразу")
	assert_false(sim.link_active)
	assert_eq(_events(sim, "link_off"), [{"type": "link_off", "tower_id": second.id}])
	sim.hero.pos = Vector2(4, 4)
	sim.hero.path.clear()
	sim.hero.moving = false
	sim.link(first.id)
	assert_true(sim.unlink()["ok"])
	assert_false(sim.link_active)
	sim.link(first.id)
	sim.drain_events()
	sim.apply_queue([{"target": "hero", "id": 0, "amount": 1000.0, "physical": false}])
	assert_eq(sim.link_target_id, -1)
	assert_false(sim.link_active)
	assert_eq(_events(sim, "link_off").size(), 1)
	_refused(sim, sim.link.bind(first.id), _no("hero_dead"))
	assert_true(sim.build(Vector2i(6, 4))["ok"], "стройка после гибели")
	assert_true(sim.upgrade(first.id)["ok"], "улучшение после гибели")


# Настоящая первая волна: одна башня, страж держит дорогу рядом с ней.
func _first_wave() -> BattleSim:
	var sim := BattleSim.new(balance, 1, "a8")
	assert_true(sim.build(Vector2i(5, 3))["ok"])
	assert_true(sim.move_hero(Vector2i(5, 2))["ok"])
	assert_true(sim.start_wave()["ok"])
	var ticks: int = 0
	while sim.phase == "wave" and ticks < 3000:
		sim.step()
		ticks += 1
	return sim


func test_a8_choice_after_first_wave() -> void:
	for build_new: bool in [true, false]:
		var sim := _first_wave()
		assert_eq(sim.phase, "prep")
		assert_eq(sim.kills, 10)
		assert_eq(sim.gate_hp, 10)
		assert_eq(sim.gold, 80)
		assert_true(sim.can_build(Vector2i(6, 3))["ok"])
		assert_true(sim.can_upgrade(1)["ok"])
		if build_new:
			assert_true(sim.build(Vector2i(6, 3))["ok"])
			assert_eq(sim.can_upgrade(1)["reason"], "no_gold")
		else:
			assert_true(sim.upgrade(1)["ok"])
			assert_eq(sim.can_build(Vector2i(6, 3))["reason"], "no_gold")
