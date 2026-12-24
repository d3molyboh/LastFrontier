extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const Progression = preload("res://sim/progression.gd")

var balance: Dictionary = Balance.load_balance()


func test_wave_totals() -> void:
	var count: int = 0
	var gold: int = 0
	var xp: int = 0
	for wave: Dictionary in balance["missions"]["gates"]["waves"]:
		for spawn in BattleSim.build_schedule(wave):
			count += 1
			gold += balance["enemies"][spawn["type"]]["gold"]
			xp += balance["enemies"][spawn["type"]]["xp"]
	assert_eq(count, 67)
	assert_eq(gold, 410)
	assert_eq(xp, 146)


func test_integer_fields() -> void:
	assert_eq(typeof(balance["missions"]["gates"]["start_gold"]), TYPE_INT)
	assert_eq(typeof(balance["enemies"]["knight"]["hp"]), TYPE_INT)
	assert_eq(typeof(balance["towers"]["crossbow"]["levels"][0]["cost"]), TYPE_INT)
	assert_eq(typeof(balance["missions"]["gates"]["map"]["roads"][0][0][0]), TYPE_INT)


func test_progression_base() -> void:
	assert_eq(Progression.xp_to_next(balance, 1), 80)
	assert_eq(Progression.xp_to_next(balance, 2), 100)
	assert_eq(Progression.apply_xp(balance, 2, 80, 30), {"level": 3, "xp": 10})
	assert_eq(Progression.hero_max_hp(balance, 2), 230)
