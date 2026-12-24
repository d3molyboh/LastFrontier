# Способности, предметы и цель миссии.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const H = preload("res://tests/chapter_helpers.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

var balance: Dictionary = Balance.load_balance()


func _sim(items: Array = [], mission: String = "siege") -> BattleSim:
	return H.sim(balance, mission, items)


# Урон по стражу после одного удара в 10.
func _taken(sim: BattleSim) -> float:
	var before: float = sim.hero.hp
	sim.apply_queue([Helpers.hit("hero", 0, 10.0)])
	return before - sim.hero.hp


func test_taunt_pulls_beyond_hold_limit_and_releases() -> void:
	var sim := _sim()
	sim.hero.pos = Vector2(8, 1)
	var held: Array = []
	# Линия 0 идёт по y = 1 от x = 12 к x = 7.
	for dist: float in [4.0, 3.9]:
		held.append(sim.spawn_enemy("infantry", dist))
	var far: Array = []
	for dist: float in [1.5, 1.4]:
		far.append(sim.spawn_enemy("infantry", dist))
	sim.step()
	assert_eq(sim.hero.held_ids.size(), 2)
	for enemy: BattleSim.Enemy in held:
		enemy.hp = 100000.0
	assert_true(sim.use_ability("taunt")["ok"])
	assert_eq(H.events(sim, "ability")[0]["name"], "taunt")
	for enemy: BattleSim.Enemy in far:
		assert_eq(enemy.mode, "taunt")
	H.steps(sim, 90)
	for enemy: BattleSim.Enemy in far:
		assert_false(enemy.held)
		assert_true(enemy.pos.distance_to(sim.hero.pos) <= 1.001)
		assert_true(enemy.attack_cd > 0.0, "бьёт стража")
	sim.drain_events()
	H.steps(sim, 30)
	assert_eq(H.events(sim, "hero_hit").size(), 4)
	H.steps(sim, 2)
	for enemy: BattleSim.Enemy in far:
		assert_true(enemy.mode != "taunt")
	H.steps(sim, 90)
	for enemy: BattleSim.Enemy in far:
		assert_eq(enemy.mode, "road")


func test_ability_cooldown_pause_and_refusals() -> void:
	var sim := _sim()
	assert_eq(sim.use_ability("smoke")["reason"], "not_available")
	assert_true(sim.use_ability("shield")["ok"])
	assert_eq(sim.use_ability("shield")["reason"], "cooldown")
	sim.set_paused(true)
	H.steps(sim, 600)
	assert_near(sim.abilities["shield"]["cooldown"], 16.0)
	sim.set_paused(false)
	H.steps(sim, 479)
	assert_eq(sim.use_ability("shield")["reason"], "cooldown")
	sim.step()
	assert_true(sim.use_ability("shield")["ok"])
	sim.apply_queue([Helpers.hit("hero", 0, 100000.0)])
	assert_eq(sim.use_ability("taunt")["reason"], "hero_dead")
	sim.phase = "finished"
	assert_eq(sim.use_ability("taunt")["reason"], "finished")


func test_shield_reduces_damage_for_its_duration() -> void:
	var sim := _sim()
	sim.use_ability("shield")
	H.steps(sim, 119)
	assert_near(_taken(sim), 4.0)
	sim.step()
	assert_near(_taken(sim), 10.0)


# И дымовой плащ: кнопка есть в любой миссии, но в дыму нет удержания и связи.
func test_smoke_cloak() -> void:
	var sim := _sim(["smoke_cloak"], "gates")
	assert_eq(sim.abilities.keys(), ["smoke"])
	var tower := H.tower(sim, Vector2i(5, 3), "crossbow")
	tower.cooldown = 1000.0
	assert_true(H.link(sim, tower, Vector2i(5, 2)))
	var enemy := sim.spawn_enemy("infantry", 5.0)
	sim.step()
	assert_true(enemy.held)
	assert_true(sim.use_ability("smoke")["ok"])
	assert_false(enemy.held)
	assert_false(sim.link_active)
	assert_eq(sim.link_target_id, tower.id, "приказ сохраняется")
	assert_near(_taken(sim), 0.0)
	H.steps(sim, 89)
	assert_false(enemy.held)
	assert_false(sim.link_active)
	H.steps(sim, 2)
	assert_true(sim.link_active)


func test_smoke_sends_taunted_back() -> void:
	var sim := _sim(["smoke_cloak"])
	sim.hero.pos = Vector2(8, 3)
	var enemy := sim.spawn_enemy("infantry", 4.0)
	assert_true(sim.use_ability("taunt")["ok"])
	H.steps(sim, 10)
	assert_eq(enemy.mode, "taunt")
	sim.use_ability("smoke")
	assert_eq(enemy.mode, "return")


func test_spare_crossbow() -> void:
	var sim := _sim(["spare_crossbow"])
	assert_near(sim.stats["speed"], 3.0 * 0.85)
	sim.hero.pos = Vector2(8, 3)
	var enemy := sim.spawn_enemy("infantry", 3.0)
	sim.move_hero(Vector2i(8, 5))
	sim.step()
	assert_true(sim.hero.moving)
	assert_near(enemy.hp, 40.0, 0.001, "выстрел на ходу")
	assert_eq(H.events(sim, "hero_shot")[0]["target_id"], enemy.id)
	assert_near(sim.hero.pos.y, 3.0 + 3.0 * 0.85 * BattleSim.DT)


func test_heavy_shield() -> void:
	var sim := _sim(["heavy_shield"])
	assert_near(_taken(sim), 7.0)
	assert_near(sim.stats["attack_interval"], 1.5)
	sim.hero.pos = Vector2(8, 1)
	var enemy := sim.spawn_enemy("infantry", 4.0)
	enemy.hp = 100000.0
	var hits: int = 0
	for i in range(90):
		sim.step()
		hits += H.events(sim, "hero_attack").size()
	assert_eq(hits, 2, "вместо трёх")


func test_scout_boots() -> void:
	var sim := _sim(["scout_boots"])
	assert_near(sim.stats["speed"], 4.2)
	assert_near(_taken(sim), 12.0)


func test_banner_and_siege_horn() -> void:
	var expected: Dictionary = {"banner": [2.5, 0.85], "siege_horn": [1.0, 1.3], "": [1.5, 1.0]}
	for item: String in expected:
		var sim := _sim([] if item == "" else [item])
		var tower := H.tower(sim, Vector2i(10, 3), "crossbow")
		sim.hero.pos = Vector2(10, 5)
		var far: bool = sim.hero.pos.distance_to(Vector2(tower.cell)) <= float(sim.stats["link_radius"])
		assert_eq(far, item == "banner", "связь с двух клеток: %s" % item)
		assert_near(sim.stats["link_radius"], expected[item][0])
		assert_true(H.link(sim, tower, Vector2i(10, 4)))
		sim.spawn_enemy("infantry", 2.0)
		H.fire(sim)
		assert_near(tower.cooldown, 1.0 / (1.25 * expected[item][1]), 0.001, item)


func test_two_items_combine() -> void:
	var sim := _sim(["heavy_shield", "scout_boots"])
	assert_near(sim.stats["damage_taken"], 0.84)
	assert_near(sim.stats["speed"], 4.2)


func _finish(mission: String, gate_hp: int, towers_lost: int, lose: bool = false) -> Dictionary:
	var sim := _sim([], mission)
	sim.wave_index = sim.mission["waves"].size() - 1
	sim.phase = "wave"
	sim.gate_hp = gate_hp
	sim.towers_lost = towers_lost
	sim.apply_queue([Helpers.hit("gate", 0, 100.0)] if lose else [])
	return sim.outcome


func test_goal_met() -> void:
	assert_true(_finish("gates", 8, 1)["goal_met"])
	assert_false(_finish("gates", 7, 0)["goal_met"])
	assert_true(_finish("bridges_north", 1, 0)["goal_met"])
	assert_false(_finish("bridges_south", 10, 1)["goal_met"])
	assert_false(_finish("siege", 10, 0)["goal_met"])
	assert_false(_finish("bridges_north", 10, 0, true)["goal_met"])
	var outcome: Dictionary = _finish("gates", 9, 2)
	assert_eq([outcome["mission_id"], outcome["node"], outcome["items"], outcome["towers_lost"],
		outcome["gate_max_hp"]], ["gates", "gates", [] as Array[String], 2, 10])
