extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const Progression = preload("res://sim/progression.gd")

var balance: Dictionary = Balance.load_balance()


func _sim() -> BattleSim:
	return BattleSim.new(balance, 1, "test")


func _steps(sim: BattleSim, count: int) -> void:
	for i in range(count):
		sim.step()


func _hit(target: String, id: int, amount: float, physical: bool = false) -> Dictionary:
	return {"target": target, "id": id, "amount": amount, "physical": physical}


# Расстояние по дороге до клетки (4, 2); страж ставится рядом, на (4, 3).
func _sim_with_guard() -> BattleSim:
	var sim := _sim()
	sim.hero.pos = Vector2(4, 3)
	return sim


func test_spawn_times_of_all_waves() -> void:
	var expected: Array = []
	var w1: Array = []
	for i in range(10):
		w1.append([i * 2.8, "infantry"])
	expected.append(w1)
	var w2: Array = []
	for i in range(12):
		w2.append([i * 2.1, "infantry" if i % 3 == 0 else "runner"])
	expected.append(w2)
	var w3: Array = []
	for start: float in [0.0, 10.0, 20.0]:
		for i in range(5):
			w3.append([start + i * 0.65, "infantry"])
	expected.append(w3)
	var w4: Array = []
	for i in range(12):
		w4.append([i * 1.2, "knight" if i % 4 == 0 else "infantry"])
	expected.append(w4)
	var w5: Array = []
	var group: Array = ["knight", "infantry", "infantry", "infantry", "runner", "runner"]
	for i in range(18):
		w5.append([i * 0.9, group[i % 6]])
	expected.append(w5)

	# Фактические появления в пошаговой симуляции.
	var sim := _sim()
	for wave in range(5):
		assert_true(sim.start_wave()["ok"])
		var seen: Array = []
		var tick: int = 0
		while sim.phase == "wave" and tick < 3000:
			sim.step()
			var kill: Array = []
			for event in sim.drain_events():
				if event["type"] == "spawn":
					seen.append([tick * BattleSim.DT, event["enemy_type"]])
					kill.append(_hit("enemy", event["id"], 1000.0))
			sim.apply_queue(kill)
			tick += 1
		assert_eq(seen.size(), expected[wave].size(), "волна %d" % (wave + 1))
		for i in range(mini(seen.size(), expected[wave].size())):
			assert_near(seen[i][0], expected[wave][i][0], BattleSim.DT + 0.001, "волна %d, враг %d" % [wave + 1, i])
			assert_eq(seen[i][1], expected[wave][i][1])
	assert_eq(sim.outcome.get("result", ""), "victory")
	assert_eq(sim.kills, 67)
	assert_eq(sim.gold, 510)
	assert_eq(sim.mission_xp, 146)
	assert_eq(sim.outcome.get("awarded_xp"), 146)


func test_full_battle_without_interference_ends() -> void:
	var sim := _sim()
	sim.start_wave()
	var finished_events: int = 0
	var ticks: int = 0
	while sim.phase != "finished" and ticks < 30000:
		sim.step()
		for event in sim.drain_events():
			if event["type"] == "finished":
				finished_events += 1
		ticks += 1
	assert_eq(sim.phase, "finished")
	assert_eq(sim.outcome.get("result", ""), "defeat")
	assert_eq(sim.gate_hp, 0)
	assert_eq(finished_events, 1)
	var copy: Dictionary = sim.outcome.duplicate()
	sim.step()
	sim.apply_queue([_hit("gate", 0, 1.0)])
	assert_eq(sim.outcome, copy)
	assert_eq(sim.start_wave()["reason"], "finished")
	assert_eq(sim.move_hero(Vector2i(4, 4))["reason"], "finished")


func test_hold_limit_two_third_passes() -> void:
	var sim := _sim()
	sim.hero.pos = Vector2(4, 2)
	var first := sim.spawn_enemy("infantry", 4.2)
	var second := sim.spawn_enemy("infantry", 4.0)
	var third := sim.spawn_enemy("infantry", 3.8)
	sim.step()
	assert_eq(sim.hero.held_ids, [first.id, second.id] as Array[int])
	assert_false(third.held)
	_steps(sim, 60)
	assert_near(first.dist, 4.2)
	assert_true(third.dist > 5.0)


func test_release_on_retreat() -> void:
	var sim := _sim_with_guard()
	var enemy := sim.spawn_enemy("infantry", 4.0)
	_steps(sim, 30)
	assert_true(enemy.held)
	assert_true(sim.move_hero(Vector2i(4, 5))["ok"])
	assert_false(enemy.held)
	assert_true(sim.hero.held_ids.is_empty())
	sim.step()
	assert_near(enemy.dist, 4.0 + BattleSim.DT)


func test_release_on_death() -> void:
	var sim := _sim_with_guard()
	var enemy := sim.spawn_enemy("infantry", 4.0)
	sim.step()
	sim.apply_queue([_hit("hero", 0, 1000.0)])
	assert_false(sim.hero.alive)
	assert_false(enemy.held)
	sim.step()
	assert_near(enemy.dist, 4.0 + BattleSim.DT)
	assert_eq(sim.move_hero(Vector2i(4, 4))["reason"], "hero_dead")


func test_move_commands() -> void:
	var sim := _sim()
	assert_true(sim.move_hero(Vector2i(4, 4))["ok"], "текущая клетка")
	assert_eq(sim.move_hero(Vector2i(2, 5))["reason"], "wall")
	assert_eq(sim.move_hero(Vector2i(-1, 0))["reason"], "out_of_bounds")
	assert_true(sim.move_hero(Vector2i(2, 6))["ok"])
	_steps(sim, 90)
	assert_eq(sim.hero.pos, Vector2(2, 6))
	assert_false(sim.hero.moving)


func test_hold_windup_and_hits() -> void:
	var sim := _sim_with_guard()
	var enemy := sim.spawn_enemy("infantry", 4.0)
	_steps(sim, 14)
	assert_near(sim.hero.hp, 220.0)
	assert_near(enemy.hp, 37.0)
	sim.step()
	assert_near(sim.hero.hp, 216.0)


func test_armor() -> void:
	var sim := _sim_with_guard()
	var knight := sim.spawn_enemy("knight", 4.0)
	sim.step()
	assert_near(knight.hp, 113.0)
	sim.apply_queue([_hit("enemy", knight.id, 2.0, true)])
	assert_near(knight.hp, 112.0, 0.001, "минимум 1")
	sim.apply_queue([_hit("enemy", knight.id, 2.0, false)])
	assert_near(knight.hp, 110.0)


func test_breach_no_reward_single_damage() -> void:
	var sim := _sim()
	sim.spawn_enemy("knight", 21.99)
	_steps(sim, 30)
	assert_eq(sim.gate_hp, 7)
	assert_true(sim.enemies.is_empty())
	assert_eq(sim.gold, 100)
	assert_eq(sim.mission_xp, 0)
	assert_eq(sim.kills, 0)
	var breaches: int = 0
	for event in sim.drain_events():
		if event["type"] == "breach":
			breaches += 1
	assert_eq(breaches, 1)


func test_death_rewarded_once() -> void:
	var sim := _sim()
	var enemy := sim.spawn_enemy("infantry", 1.0)
	sim.apply_queue([_hit("enemy", enemy.id, 48.0), _hit("enemy", enemy.id, 48.0)])
	sim.apply_queue([_hit("enemy", enemy.id, 48.0)])
	assert_eq(sim.gold, 106)
	assert_eq(sim.mission_xp, 2)
	assert_eq(sim.kills, 1)


func test_pause() -> void:
	var sim := _sim_with_guard()
	sim.start_wave()
	_steps(sim, 40)
	sim.move_hero(Vector2i(6, 4))
	sim.step()
	var before: Array = _snapshot(sim)
	sim.set_paused(true)
	_steps(sim, 300)
	assert_eq(_snapshot(sim), before)
	sim.set_paused(false)
	# Второй враг выходит на 2,8 с = шаг 85; пауза не в счёт.
	_steps(sim, 84 - 41)
	assert_eq(sim.enemies.size(), 1)
	sim.step()
	assert_eq(sim.enemies.size(), 2)


func _snapshot(sim: BattleSim) -> Array:
	var result: Array = [sim.time, sim.hero.pos, sim.hero.hp, sim.gate_hp, sim.spawn_queue.size()]
	for enemy in sim.enemies:
		result.append_array([enemy.dist, enemy.hp, enemy.attack_cd])
	return result


func test_prep_and_early_start() -> void:
	var sim := _sim()
	sim.start_wave()
	assert_eq(sim.start_wave()["reason"], "not_ready")
	_clear_wave(sim)
	assert_eq(sim.phase, "prep")
	assert_near(sim.prep_left, 6.0)
	_steps(sim, 179)
	assert_eq(sim.phase, "prep")
	sim.step()
	assert_eq(sim.phase, "wave")
	assert_eq(sim.wave_index, 1)
	_clear_wave(sim)
	_steps(sim, 10)
	assert_true(sim.start_wave()["ok"])
	assert_eq(sim.wave_index, 2)
	assert_eq(sim.phase, "wave")


func _clear_wave(sim: BattleSim) -> void:
	sim.spawn_queue.clear()
	var kill: Array = []
	for enemy in sim.enemies:
		kill.append(_hit("enemy", enemy.id, 1000.0))
	sim.apply_queue(kill)


# Последняя волна, на поле один враг.
func _final_sim() -> BattleSim:
	var sim := _sim()
	sim.wave_index = balance["missions"]["gates"]["waves"].size() - 1
	sim.phase = "wave"
	sim.spawn_enemy("infantry", 5.0)
	return sim


func test_hero_and_last_enemy_die_in_any_order() -> void:
	var results: Array = []
	for reverse: bool in [false, true]:
		var sim := _final_sim()
		var queue: Array = [_hit("enemy", sim.enemies[0].id, 1000.0), _hit("hero", 0, 1000.0)]
		if reverse:
			queue.reverse()
		sim.apply_queue(queue)
		assert_eq(sim.outcome.get("result", ""), "victory")
		assert_eq(sim.outcome.get("awarded_xp"), 0)
		assert_eq(sim.outcome.get("zero_reason"), "hero_dead")
		assert_eq(sim.mission_xp, 2)
		results.append(sim.outcome)
	assert_eq(results[0], results[1])


func test_gate_zero_beats_victory() -> void:
	for reverse: bool in [false, true]:
		var sim := _final_sim()
		var queue: Array = [_hit("enemy", sim.enemies[0].id, 1000.0), _hit("gate", 0, 10.0)]
		if reverse:
			queue.reverse()
		sim.apply_queue(queue)
		assert_eq(sim.outcome.get("result", ""), "defeat")
		assert_eq(sim.outcome.get("awarded_xp"), 0)


func test_repeated_orders_do_not_cancel_enemy_hits() -> void:
	var sim := _sim()
	sim.spawn_enemy("knight", 5.0)
	sim.hero.pos = Vector2(5, 2)
	for i in range(90):
		if i % 10 == 0:
			sim.move_hero(Vector2i(5, 2))
		sim.step()
	assert_true(sim.hero.hp <= sim.hero.max_hp - 18.0, "рыцарь продолжает бить")


func _delay_steps() -> int:
	return ceili(float(balance["hero"]["regen_delay"]) / BattleSim.DT - 0.000001)


# Раненый страж в стороне от дороги, задержка уже прошла.
func _wounded(level: int = 1, missing: float = 100.0) -> BattleSim:
	var sim := BattleSim.new(balance, level, "test")
	sim.apply_queue([_hit("hero", 0, missing)])
	_steps(sim, _delay_steps() - 1)
	return sim


func test_regen_waits_after_hit() -> void:
	var sim := _wounded()
	var hp: float = sim.hero.max_hp - 100.0
	assert_near(sim.hero.hp, hp, 0.001, "до конца задержки")
	assert_false(sim.hero.regen_active)
	sim.step()
	assert_near(sim.hero.hp, hp + sim.hero.regen * BattleSim.DT)
	assert_true(sim.hero.regen_active)
	sim.apply_queue([_hit("hero", 0, 10.0)])
	assert_false(sim.hero.regen_active)
	var after: float = sim.hero.hp
	_steps(sim, _delay_steps() - 1)
	assert_near(sim.hero.hp, after, 0.001, "удар начинает задержку заново")


func test_regen_delay_counts_from_battle_start() -> void:
	var sim := _sim()
	sim.hero.hp = 100.0
	_steps(sim, _delay_steps() - 1)
	assert_near(sim.hero.hp, 100.0)
	sim.step()
	assert_true(sim.hero.hp > 100.0)


func test_no_regen_while_holding() -> void:
	var sim := _sim_with_guard()
	sim.hero.hp = 100.0
	sim.hero.quiet_ticks = _delay_steps()
	var enemy := sim.spawn_enemy("infantry", 4.0)
	sim.step()
	assert_true(enemy.held)
	# До первого удара врага (замах) восстановления тоже нет.
	assert_near(sim.hero.hp, 100.0)
	assert_false(sim.hero.regen_active)


func test_regen_rate_by_level() -> void:
	for level: int in [1, 3]:
		var sim := _wounded(level)
		var rate: float = balance["hero"]["regen"] + balance["progression"]["regen_per_level"] * (level - 1)
		assert_near(Progression.hero_regen(balance, level), rate)
		var before: float = sim.hero.hp
		_steps(sim, 90)
		assert_near(sim.hero.hp - before, rate * 90 * BattleSim.DT, 0.001, "уровень %d" % level)


func test_hero_hp_by_level() -> void:
	for level: int in [1, 2, 5]:
		var sim := BattleSim.new(balance, level, "test")
		var hp: int = balance["hero"]["hp"] + balance["progression"]["hp_per_level"] * (level - 1)
		assert_near(sim.hero.max_hp, hp)
		assert_near(sim.hero.hp, hp)


func test_regen_stops_at_max_and_works_on_the_move() -> void:
	var sim := _wounded(1, 0.5)
	sim.move_hero(Vector2i(6, 4))
	sim.step()
	assert_true(sim.hero.moving and sim.hero.regen_active, "на ходу")
	_steps(sim, 60)
	assert_eq(sim.hero.hp, sim.hero.max_hp)
	assert_false(sim.hero.regen_active)


func test_dead_hero_does_not_regen() -> void:
	var sim := _sim()
	sim.apply_queue([_hit("hero", 0, 1000.0)])
	_steps(sim, _delay_steps() + 60)
	assert_eq(sim.hero.hp, 0.0)
	assert_false(sim.hero.alive)
	assert_false(sim.hero.regen_active)


func test_pause_stops_regen_and_delay() -> void:
	var sim := _wounded()
	sim.set_paused(true)
	var before: float = sim.hero.hp
	_steps(sim, 300)
	assert_eq(sim.hero.hp, before)
	sim.set_paused(false)
	sim.step()
	assert_true(sim.hero.hp > before)


# Лечение идёт до урона того же шага: гибель решает весь урон шага.
func test_hit_in_the_same_step_as_regen() -> void:
	for spare: float in [0.5, 1.5]:
		var sim := _wounded()
		var heal: float = sim.hero.regen * BattleSim.DT
		sim.hero.hp = 10.0
		# Два врага добивают стража в тот же шаг, в который идёт лечение.
		var queue: Array = [_hit("hero", 0, 5.0), _hit("hero", 0, 5.0 + spare * heal)]
		sim._regen_hero()
		assert_near(sim.hero.hp, 10.0 + heal)
		sim.apply_queue(queue)
		assert_eq(sim.hero.alive, spare < 1.0, "урон сверх запаса — %f лечения" % spare)
		assert_eq(sim.hero.quiet_ticks, 0)
		assert_false(sim.hero.regen_active)
