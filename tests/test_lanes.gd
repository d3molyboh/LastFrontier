# Линии, предупреждения, вода и полные прогоны миссий.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const H = preload("res://tests/chapter_helpers.gd")

const MAX_STEPS: int = 30 * 60 * 20
const MISSIONS: Array[String] = ["gates", "bridges_north", "bridges_south", "siege"]

var balance: Dictionary = Balance.load_balance()


func test_lanes_meet_and_target_by_remaining_path() -> void:
	var sim := H.sim(balance, "bridges_south")
	assert_eq(sim.map.lane_count(), 2)
	assert_near(sim.map.lane_length(0), 14.0)
	assert_near(sim.map.lane_length(1), 18.0)
	for lane in range(2):
		assert_eq(sim.map.pos_at(sim.map.lane_length(lane), lane), Vector2(sim.map.gate))
	H.tower(sim, Vector2i(2, 3), "crossbow")
	var long := sim.spawn_enemy("infantry", 15.0, 1)
	var short := sim.spawn_enemy("infantry", 12.0, 0)
	var shot: Array[Dictionary] = H.fire(sim)
	assert_eq(shot[0]["id"], short.id, "ближе по остатку пути (%d не дальше)" % long.id)


func test_both_lanes_reach_the_gate() -> void:
	var sim := H.sim(balance, "bridges_north")
	sim.spawn_enemy("infantry", 13.99, 0)
	sim.spawn_enemy("infantry", 13.99, 1)
	sim.step()
	assert_eq(sim.gate_hp, 8)
	assert_true(sim.enemies.is_empty())


func test_warnings_before_battle_and_in_prep() -> void:
	var sim := H.sim(balance, "bridges_north")
	assert_eq(sim.lane_warnings(), [{"lane": 0, "in": 0.0,
		"types": ["infantry", "sapper", "runner"] as Array[String]}] as Array[Dictionary])
	sim.wave_index = 2
	sim.phase = "prep"
	sim.prep_left = 4.0
	var warnings: Array[Dictionary] = sim.lane_warnings()
	assert_eq(warnings.size(), 2)
	assert_near(warnings[0]["in"], 4.0)
	var second_lane_at: float = balance["missions"]["bridges_north"]["waves"][3]["groups"][1]["at"]
	assert_near(warnings[1]["in"], 4.0 + second_lane_at)


func test_warnings_during_wave() -> void:
	var sim := H.sim(balance, "bridges_north")
	sim.wave_index = 2
	sim.start_wave()
	assert_eq(sim.lane_warnings().map(func(w: Dictionary) -> int: return w["lane"]), [0, 1])
	sim.step()
	var warnings: Array[Dictionary] = sim.lane_warnings()
	assert_eq(warnings.size(), 1, "на линии 0 уже есть враг")
	assert_eq(warnings[0]["lane"], 1)
	var second_lane_at: float = balance["missions"]["bridges_north"]["waves"][3]["groups"][1]["at"]
	assert_near(warnings[0]["in"], second_lane_at - BattleSim.DT)
	# Линия, где ждать дольше warn_time, не показывается.
	sim = H.sim(balance, "siege")
	sim.wave_index = 0
	sim.start_wave()
	warnings = sim.lane_warnings()
	assert_eq(warnings.size(), 1)
	assert_eq(warnings[0]["lane"], 0, "линия 1 появится позже warn_time")


func test_water_blocks_walking_and_building() -> void:
	var sim := H.sim(balance, "bridges_north")
	assert_eq(sim.map.cell_class(Vector2i(8, 3)), "water")
	assert_eq(sim.map.cell_class(Vector2i(8, 1)), "road", "мост")
	assert_eq(sim.can_build(Vector2i(8, 3))["reason"], "water")
	assert_false(sim.move_hero(Vector2i(8, 3))["ok"])
	var path: Array[Vector2] = sim.map.hero_path(Vector2(7, 3), Vector2i(9, 3))
	assert_false(path.has(Vector2(8, 3)))
	assert_true(path.has(Vector2(8, 1)), "обход по мосту: %s" % str(path))


func test_bridges_gold_of_first_four_waves() -> void:
	for mission: String in ["bridges_north", "bridges_south"]:
		var gold: int = 0
		for i in range(4):
			for spawn in BattleSim.build_schedule(balance["missions"][mission]["waves"][i]):
				gold += balance["enemies"][spawn["type"]]["gold"]
		assert_eq(gold, 540, mission)


func test_every_mission_finishes_without_orders() -> void:
	for mission: String in MISSIONS:
		var sim := BattleSim.new(balance, 1, "idle", mission)
		sim.start_wave()
		var ticks: int = 0
		while sim.phase != "finished" and ticks < MAX_STEPS:
			sim.step()
			sim.drain_events()
			ticks += 1
		assert_eq(sim.phase, "finished", mission)
		assert_eq(sim.outcome.get("mission_id"), mission)
		assert_eq(sim.outcome.get("node"), balance["missions"][mission]["node"])


func test_every_mission_finishes_with_simple_towers() -> void:
	for mission: String in MISSIONS:
		var sim := BattleSim.new(balance, 1, "simple", mission)
		sim.start_wave()
		var ticks: int = 0
		while sim.phase != "finished" and ticks < MAX_STEPS:
			if ticks % 30 == 0:
				_build_along_road(sim)
			sim.step()
			sim.drain_events()
			ticks += 1
		assert_eq(sim.phase, "finished", mission)


# Первая подходящая свободная клетка рядом с дорогой, от ворот.
func _build_along_road(sim: BattleSim) -> void:
	for lane in range(sim.map.lane_count()):
		for back in range(2, int(sim.map.lane_length(lane))):
			var road := Vector2i(sim.map.pos_at(sim.map.lane_length(lane) - back, lane).round())
			for side: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
				if sim.build(road + side)["ok"]:
					return
