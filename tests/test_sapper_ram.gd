# Сапёр и таран.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const H = preload("res://tests/chapter_helpers.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

var balance: Dictionary = Balance.load_balance()


func _tough(sim: BattleSim, type: String, dist: float, lane: int = 0) -> BattleSim.Enemy:
	var enemy := sim.spawn_enemy(type, dist, lane)
	enemy.hp = 100000.0
	enemy.max_hp = 100000.0
	return enemy


func test_sapper_destroys_linked_tower_and_returns_to_gate() -> void:
	var sim := H.sim(balance, "bridges_north")
	var tower := H.tower(sim, Vector2i(10, 3), "crossbow")
	assert_true(H.link(sim, tower, Vector2i(11, 4)))
	var sapper := _tough(sim, "sapper", 2.0)
	sim.step()
	assert_eq(sapper.mode, "hunt")
	var seen: Dictionary = {}
	for i in range(600):
		sim.step()
		for event: Dictionary in sim.drain_events():
			seen[event["type"]] = seen.get(event["type"], 0) + 1
		if sim.towers.is_empty():
			break
		if sapper.mode == "attack_tower":
			assert_near(sapper.pos.distance_to(Vector2(10, 3)), 1.0, 0.001)
			assert_near(sapper.dist, 2.0, 0.001, "ближайшая точка линии")
	assert_true(sim.towers.is_empty())
	assert_eq(seen.get("tower_destroyed"), 1)
	assert_eq(seen.get("tower_hit"), 8, "100 HP по 14")
	assert_eq(seen.get("link_off"), 1)
	assert_eq([sim.link_target_id, sim.link_active, sim.towers_lost], [-1, false, 1])
	assert_true(sim.can_build(Vector2i(10, 3))["ok"], "клетка свободна")
	sim.step()
	assert_eq(sapper.mode, "return")
	for i in range(60):
		sim.step()
	assert_eq(sapper.mode, "road")
	assert_near(sapper.pos.y, 1.0)
	for i in range(600):
		sim.step()
	assert_true(sim.enemies.is_empty())
	assert_eq(sim.gate_hp, 9)


func test_sapper_ignores_far_tower() -> void:
	var sim := H.sim(balance, "bridges_north")
	H.tower(sim, Vector2i(2, 7), "crossbow")
	var sapper := _tough(sim, "sapper", 1.0)
	H.steps(sim, 10)
	assert_eq(sapper.mode, "road")


func test_guard_intercepts_sapper() -> void:
	var sim := H.sim(balance, "bridges_north")
	var tower := H.tower(sim, Vector2i(10, 3), "catapult")
	tower.cooldown = 1000.0
	var sapper := _tough(sim, "sapper", 2.0)
	sim.hero.pos = Vector2(10, 2)
	H.steps(sim, 300)
	assert_true(sapper.held)
	assert_near(tower.hp, tower.max_hp)
	assert_true(sim.hero.hp < sim.hero.max_hp)
	# После отхода стража сапёр продолжает к башне.
	sim.move_hero(Vector2i(12, 5))
	H.steps(sim, 120)
	assert_eq(sapper.mode, "attack_tower")
	assert_true(tower.hp < tower.max_hp)


func test_ram_is_not_held_and_not_taunted() -> void:
	var sim := H.sim(balance, "siege")
	var ram := sim.spawn_enemy("ram", 1.0)
	sim.hero.pos = Vector2(11, 1)
	assert_eq(sim.use_ability("taunt")["reason"], "no_target")
	assert_near(sim.abilities["taunt"]["cooldown"], 0.0, 0.001, "восстановление не тратится")
	sim.step()
	assert_false(ram.held)
	assert_near(ram.dist, 1.0 + 0.35 * BattleSim.DT)
	H.steps(sim, 60)
	assert_near(sim.hero.hp, sim.hero.max_hp)


func test_ram_second_phase_once() -> void:
	var sim := H.sim(balance, "siege")
	var ram := sim.spawn_enemy("ram", 1.0)
	sim.apply_queue([Helpers.hit("enemy", ram.id, ram.max_hp * 0.5 - 1.0)])
	assert_eq(ram.phase, 1)
	sim.apply_queue([Helpers.hit("enemy", ram.id, 1.0)])
	assert_eq(ram.phase, 2)
	sim.apply_queue([Helpers.hit("enemy", ram.id, 5.0, true)])
	assert_near(ram.hp, ram.max_hp * 0.5 - 5.0, 0.001, "броня сброшена")
	assert_eq(H.events(sim, "ram_phase").size(), 1)
	sim.step()
	assert_near(ram.dist, 1.0 + 0.8 * BattleSim.DT)


func test_ram_stays_and_beats_the_gate() -> void:
	var sim := H.sim(balance, "siege")
	var ram := sim.spawn_enemy("ram", sim.map.lane_length(0) - 0.001)
	sim.step()
	assert_eq(sim.gate_hp, 8, "первый удар сразу")
	H.steps(sim, 74)
	assert_eq(sim.gate_hp, 8)
	sim.step()
	assert_eq(sim.gate_hp, 6)
	assert_eq(sim.enemies.size(), 1)
	assert_near(ram.dist, sim.map.lane_length(0))
	sim.apply_queue([Helpers.hit("enemy", ram.id, 10000.0)])
	H.steps(sim, 90)
	assert_eq(sim.gate_hp, 6)
