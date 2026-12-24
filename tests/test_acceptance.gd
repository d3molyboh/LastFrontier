# Приёмка LF-01: A1–A9 из раздела 3 плана.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const ProfileStore = preload("res://save/profile_store.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

# A2: прохождение, где страж гибнет в третьей волне, а башни всё равно побеждают.
# Первые две волны — у верхней дороги: (9, 3), со второй — (6, 3).
const A2_GUARD_CELLS: Array[Vector2i] = [Vector2i(9, 3), Vector2i(6, 3)]
# Покупки по порядку, как только хватает золота: клетка — постройка,
# число — улучшение башни с этим номером по порядку постройки.
const A2_PURCHASES: Array = [Vector2i(11, 3), Vector2i(8, 4), 1, Vector2i(9, 5), 2, Vector2i(12, 6)]

var _balance: Dictionary = Balance.load_balance()
var _dirs: Array[String] = []


func _temp_path() -> String:
	var dir: String = OS.get_temp_dir().path_join(
		"lf_accept_%d_%s" % [Time.get_ticks_usec(), Crypto.new().generate_random_bytes(6).hex_encode()])
	DirAccess.make_dir_recursive_absolute(dir)
	_dirs.append(dir)
	return dir.path_join("profile.json")


func _cleanup() -> void:
	for dir in _dirs:
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
	_dirs.clear()


func _store(path: String) -> ProfileStore:
	var store := ProfileStore.new(path, _balance)
	store.load_profile()
	return store


# Настоящий файл профиля: уровень 2 и 80 XP из 100.
func _level2_profile() -> String:
	var path: String = _temp_path()
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"version": 1, "level": 2, "xp": 80, "mission_1_completed": false,
		"last_result": {}, "applied_attempts": [],
	}))
	file.close()
	var store: ProfileStore = _store(path)
	assert_eq(store.level, 2, "профиль загружен")
	assert_eq(store.xp, 80, "профиль загружен")
	return path


# Последняя волна с одним пехотинцем. Вместе с его 2 XP награда ровно 30.
func _final_sim(level: int, attempt_id: String) -> BattleSim:
	var sim := BattleSim.new(_balance, level, attempt_id)
	sim.wave_index = _balance["missions"]["gates"]["waves"].size() - 1
	sim.phase = "wave"
	sim.spawn_enemy("infantry", 5.0)
	sim.mission_xp = 28
	return sim


# Применяет очередь к финальному бою и записывает итог в профиль уровня 2.
func _finish(events: Array, order: Array) -> Dictionary:
	var path: String = _level2_profile()
	var store: ProfileStore = _store(path)
	var sim := _final_sim(store.level, "final")
	var all: Dictionary = {
		"enemy": Helpers.hit("enemy", sim.enemies[0].id, 1000.0),
		"hero": Helpers.hit("hero", 0, 1000.0),
		"gate": Helpers.hit("gate", 0, 10.0),
	}
	assert_eq(events.size(), order.size())
	sim.apply_queue(order.map(func(name: String) -> Dictionary: return all[name]))
	assert_eq(sim.phase, "finished")
	var record: Dictionary = store.commit(sim.outcome)
	assert_true(record["saved"])
	var loaded: ProfileStore = _store(path)
	return {
		"outcome": sim.outcome,
		"record": record,
		"profile": [loaded.level, loaded.xp, loaded.mission_1_completed, loaded.last_result],
		"bytes": FileAccess.get_file_as_bytes(path),
	}


func test_a1_victory_with_living_guard() -> void:
	var done: Dictionary = _finish(["enemy"], ["enemy"])
	assert_eq(done["outcome"]["result"], "victory")
	assert_true(done["outcome"]["hero_alive"])
	assert_eq(done["outcome"]["mission_xp"], 30)
	assert_eq(done["outcome"]["awarded_xp"], 30)
	assert_eq(done["record"]["level_after"], 3)
	assert_eq(done["record"]["xp_after"], 10)
	assert_eq(done["profile"].slice(0, 3), [3, 10, true])
	_cleanup()


# Золото только естественное: тестовых добавок нет, враги гибнут лишь от стража и башен.
func test_a2_guard_dies_on_third_wave_towers_win() -> void:
	var path: String = _level2_profile()
	var store: ProfileStore = _store(path)
	var sim := BattleSim.new(_balance, store.level, "a2")
	assert_true(sim.move_hero(A2_GUARD_CELLS[0])["ok"])
	assert_true(sim.start_wave()["ok"])
	var death_wave: int = -1
	var hero_hits: int = 0
	var waves_after_death: Array = []
	var builds_after_death: int = 0
	var upgrades_after_death: int = 0
	var next_purchase: int = 0
	var ticks: int = 0
	while sim.phase != "finished" and ticks < 30000:
		while next_purchase < A2_PURCHASES.size():
			var action: Variant = A2_PURCHASES[next_purchase]
			var bought: Dictionary = sim.build(action) if action is Vector2i \
				else sim.upgrade(sim.towers[action].id)
			if not bought["ok"]:
				break
			next_purchase += 1
			if death_wave >= 0:
				if action is Vector2i:
					builds_after_death += 1
				else:
					upgrades_after_death += 1
		sim.step()
		ticks += 1
		for event in sim.drain_events():
			if event["type"] == "hero_hit":
				hero_hits += 1
			elif event["type"] == "hero_died":
				death_wave = sim.wave_index
			elif event["type"] == "wave_started" and death_wave >= 0:
				waves_after_death.append(event["wave_index"])
			elif event["type"] == "wave_started" and event["wave_index"] == 1:
				assert_true(sim.move_hero(A2_GUARD_CELLS[1])["ok"])
	assert_eq(death_wave, 2, "страж гибнет в третьей волне")
	assert_true(hero_hits > 1, "урон нанесён ударами врагов")
	assert_eq(waves_after_death, [3, 4])
	assert_true(builds_after_death > 0, "постройка после гибели")
	assert_true(upgrades_after_death > 0, "улучшение после гибели")
	assert_eq(sim.outcome.get("result", ""), "victory")
	assert_false(sim.outcome.get("hero_alive", true))
	assert_eq(sim.outcome.get("awarded_xp"), 0)
	assert_eq(sim.outcome.get("zero_reason"), "hero_dead")
	if sim.phase == "finished":
		var record: Dictionary = store.commit(sim.outcome)
		assert_true(record["saved"])
		assert_eq(record["awarded_xp"], 0)
		var loaded: ProfileStore = _store(path)
		assert_eq([loaded.level, loaded.xp, loaded.mission_1_completed], [2, 80, true])
	_cleanup()


func test_a3_last_enemy_and_guard_die_together() -> void:
	var results: Array = []
	for order: Array in Helpers.permutations(["enemy", "hero"]):
		var done: Dictionary = _finish(["enemy", "hero"], order)
		assert_eq(done["outcome"]["result"], "victory", str(order))
		assert_false(done["outcome"]["hero_alive"], str(order))
		assert_eq(done["outcome"]["mission_xp"], 30, str(order))
		assert_eq(done["outcome"]["awarded_xp"], 0, str(order))
		assert_eq(done["outcome"]["zero_reason"], "hero_dead", str(order))
		assert_eq(done["profile"].slice(0, 3), [2, 80, true], str(order))
		results.append(done)
	assert_eq(results.size(), 2)
	assert_eq(results[1], results[0], "итог, профиль и файл не зависят от порядка")
	_cleanup()


func test_a4_gate_falls_with_last_enemy() -> void:
	var results: Array = []
	for order: Array in Helpers.permutations(["enemy", "gate"]):
		var done: Dictionary = _finish(["enemy", "gate"], order)
		_check_defeat(done, order)
		assert_true(done["outcome"]["hero_alive"], str(order))
		results.append(done)
	assert_eq(results.size(), 2)
	assert_eq(results[1], results[0], "итог, профиль и файл не зависят от порядка")
	_cleanup()


func test_a4_gate_guard_and_last_enemy_in_all_orders() -> void:
	var results: Array = []
	for order: Array in Helpers.permutations(["enemy", "hero", "gate"]):
		var done: Dictionary = _finish(["enemy", "hero", "gate"], order)
		_check_defeat(done, order)
		assert_false(done["outcome"]["hero_alive"], str(order))
		results.append(done)
	assert_eq(results.size(), 6)
	for result: Dictionary in results:
		assert_eq(result, results[0], "итог, профиль и файл не зависят от порядка")
	_cleanup()


func _check_defeat(done: Dictionary, order: Array) -> void:
	assert_eq(done["outcome"]["result"], "defeat", str(order))
	assert_eq(done["outcome"]["gate_hp"], 0, str(order))
	assert_eq(done["outcome"]["awarded_xp"], 0, str(order))
	assert_eq(done["outcome"]["zero_reason"], "defeat", str(order))
	assert_eq(done["profile"].slice(0, 3), [2, 80, false], str(order))


func test_a5_no_double_reward_and_clean_new_battle() -> void:
	var path: String = _level2_profile()
	var store: ProfileStore = _store(path)
	var sim := _final_sim(store.level, store.new_attempt_id())
	# Бой оставляет следы: раненый страж, башня, связь, потраченное золото.
	assert_true(sim.build(Vector2i(5, 4))["ok"])
	assert_true(sim.link(sim.towers[0].id)["ok"])
	sim.apply_queue([Helpers.hit("hero", 0, 50.0), Helpers.hit("gate", 0, 3.0)])
	sim.apply_queue([Helpers.hit("enemy", sim.enemies[0].id, 1000.0)])
	var first: Dictionary = store.commit(sim.outcome)
	assert_true(first["saved"])
	assert_eq([first["level_after"], first["xp_after"]], [3, 10])
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)

	assert_eq(store.commit(sim.outcome), first)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes, "повторный commit")
	var restarted: ProfileStore = _store(path)
	assert_eq(restarted.last_result["attempt_id"], sim.attempt_id, "результат можно переоткрыть")
	assert_eq(restarted.commit(sim.outcome), first)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes, "commit после перезапуска")
	assert_eq([restarted.level, restarted.xp], [3, 10])

	var next := BattleSim.new(_balance, restarted.level, restarted.new_attempt_id())
	assert_true(next.attempt_id != sim.attempt_id)
	assert_near(next.hero.max_hp, 240.0)
	assert_near(next.hero.hp, next.hero.max_hp)
	assert_true(next.hero.alive)
	assert_eq(next.gold, 100)
	assert_eq(next.gate_hp, next.gate_max_hp)
	assert_eq(next.mission_xp, 0)
	assert_eq(next.phase, "ready")
	assert_true(next.towers.is_empty())
	assert_true(next.enemies.is_empty())
	assert_eq(next.link_target_id, -1)
	assert_false(next.link_active)
	assert_true(next.outcome.is_empty())
	_cleanup()


# Связанная башня (5, 3), страж у (5, 2) держит двух врагов на одной линии выстрела.
func _linked_sim() -> BattleSim:
	var sim := BattleSim.new(_balance, 1, "a6")
	sim.hero.pos = Vector2(5, 2)
	assert_true(sim.build(Vector2i(5, 3))["ok"])
	for dist: float in [5.0, 4.9]:
		var enemy := sim.spawn_enemy("infantry", dist)
		enemy.hp = 100000.0
	assert_true(sim.link(sim.towers[0].id)["ok"])
	sim.drain_events()
	return sim


func _next_shot(sim: BattleSim) -> Dictionary:
	sim.towers[0].cooldown = 0.0
	sim.step()
	for event in sim.drain_events():
		if event["type"] == "shot":
			return event
	fail("башня не выстрелила")
	return {"target_ids": [], "pierce": false}


func _check_linked(sim: BattleSim) -> void:
	var shot: Dictionary = _next_shot(sim)
	assert_true(sim.link_active)
	assert_true(shot["pierce"])
	assert_eq(shot["target_ids"], [sim.enemies[0].id, sim.enemies[1].id] as Array[int])
	for enemy in sim.enemies:
		assert_true(enemy.held)


func _check_broken(sim: BattleSim, before: Array) -> void:
	assert_false(sim.link_active)
	for i in range(sim.enemies.size()):
		assert_false(sim.enemies[i].held)
	var shot: Dictionary = _next_shot(sim)
	assert_false(sim.link_active)
	assert_false(shot["pierce"])
	assert_eq(shot["target_ids"].size(), 1)
	for i in range(sim.enemies.size()):
		assert_near(sim.enemies[i].dist, before[i] + BattleSim.DT, 0.000001, "с прежнего dist")


func test_a6_link_breaks_on_retreat() -> void:
	var sim := _linked_sim()
	_check_linked(sim)
	var before: Array = sim.enemies.map(func(e: BattleSim.Enemy) -> float: return e.dist)
	assert_eq(before, [5.0, 4.9])
	assert_true(sim.move_hero(Vector2i(5, 5))["ok"])
	_check_broken(sim, before)


func test_a6_link_breaks_on_death() -> void:
	var sim := _linked_sim()
	_check_linked(sim)
	var before: Array = sim.enemies.map(func(e: BattleSim.Enemy) -> float: return e.dist)
	sim.apply_queue([Helpers.hit("hero", 0, 1000.0)])
	assert_false(sim.hero.alive)
	_check_broken(sim, before)


func _build_state(sim: BattleSim) -> Array:
	return [sim.gold, sim.hero.pos, sim.hero.path.duplicate(), sim.hero.moving,
		Helpers.snapshot(sim.towers), sim.link_target_id, sim.link_active]


# Запрещённые клетки по плану, независимо от классификации в BattleMap.
func _forbidden_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for x in range(11):
		cells.append(Vector2i(x, 2))
	for y in range(3, 7):
		cells.append(Vector2i(10, y))
	for x in range(2, 10):
		cells.append(Vector2i(x, 6))
	for cell: Vector2i in [Vector2i(0, 4), Vector2i(1, 4), Vector2i(2, 4), Vector2i(2, 5),
			Vector2i(2, 7), Vector2i(2, 8), Vector2i(4, 3), Vector2i(4, 4), Vector2i(4, 5)]:
		cells.append(cell)
	for x in range(-1, 14):
		cells.append_array([Vector2i(x, -1), Vector2i(x, 9)])
	for y in range(9):
		cells.append_array([Vector2i(-1, y), Vector2i(13, y)])
	return cells


func _refused_build(sim: BattleSim, cell: Vector2i) -> Dictionary:
	var before: Array = _build_state(sim)
	var result: Dictionary = sim.build(cell)
	assert_false(result["ok"], "клетка %s" % cell)
	assert_eq(_build_state(sim), before, "отказ в клетке %s изменил состояние" % cell)
	return result


func test_a7_refused_build_changes_nothing() -> void:
	var sim := BattleSim.new(_balance, 1, "a7")
	assert_true(sim.build(Vector2i(5, 4))["ok"])
	assert_true(sim.move_hero(Vector2i(9, 4))["ok"])
	sim.step()
	assert_true(sim.hero.moving, "путь стража непуст")

	sim.gold = 1000
	assert_eq(_refused_build(sim, Vector2i(5, 2))["reason"], "road")
	for cell in _forbidden_cells():
		assert_true(_refused_build(sim, cell)["reason"] != "no_gold")
	assert_eq(_refused_build(sim, Vector2i(5, 4))["reason"], "occupied")
	# Всё остальное поле свободно: список запрещённых полон.
	var forbidden: Array[Vector2i] = _forbidden_cells()
	for y in range(9):
		for x in range(13):
			var cell := Vector2i(x, y)
			if not cell in forbidden and cell != Vector2i(5, 4):
				assert_true(sim.can_build(cell)["ok"], "свободная клетка %s" % cell)

	for gold: int in [0, 79]:
		sim.gold = gold
		assert_eq(_refused_build(sim, Vector2i(6, 4))["reason"], "no_gold")
	sim.gold = 59
	var before: Array = _build_state(sim)
	assert_eq(sim.upgrade(sim.towers[0].id)["reason"], "no_gold")
	assert_eq(_build_state(sim), before)


# Настоящая первая волна: одна башня, страж держит дорогу рядом с ней.
func _after_first_wave() -> BattleSim:
	var sim := BattleSim.new(_balance, 1, "a8")
	assert_true(sim.build(Vector2i(5, 3))["ok"])
	assert_true(sim.move_hero(Vector2i(5, 2))["ok"])
	assert_true(sim.start_wave()["ok"])
	var ticks: int = 0
	while sim.phase == "wave" and ticks < 3000:
		sim.step()
		ticks += 1
	return sim


func test_a8_one_purchase_after_first_wave() -> void:
	for build_first: bool in [true, false]:
		var sim := _after_first_wave()
		assert_eq(sim.kills, 10)
		assert_eq(sim.towers.size(), 1)
		assert_eq(sim.gold, 80)
		assert_eq(sim.phase, "prep")
		assert_eq(sim.wave_index, 0, "вторая волна не началась")
		assert_true(sim.spawn_queue.is_empty())
		assert_true(sim.enemies.is_empty())
		assert_true(sim.can_build(Vector2i(6, 3))["ok"])
		assert_true(sim.can_upgrade(1)["ok"])
		if build_first:
			assert_true(sim.build(Vector2i(6, 3))["ok"])
			assert_eq(sim.upgrade(1)["reason"], "no_gold")
		else:
			assert_true(sim.upgrade(1)["ok"])
			assert_eq(sim.build(Vector2i(6, 3))["reason"], "no_gold")
		assert_eq(sim.phase, "prep")
		assert_eq(sim.wave_index, 0)


# Середина боя: страж идёт, враг удержан, башня стреляет, в очереди есть враги.
func _mid_battle() -> BattleSim:
	var sim := BattleSim.new(_balance, 1, "a9")
	assert_true(sim.build(Vector2i(5, 3))["ok"])
	assert_true(sim.move_hero(Vector2i(5, 2))["ok"])
	assert_true(sim.start_wave()["ok"])
	var ticks: int = 0
	while sim.hero.held_ids.is_empty() and ticks < 3000:
		sim.step()
		ticks += 1
	for i in range(10):
		sim.step()
	return sim


func test_a9_pause_freezes_and_resumes_without_jump() -> void:
	var paused := _mid_battle()
	var control := _mid_battle()
	for sim: BattleSim in [paused, control]:
		assert_false(sim.hero.held_ids.is_empty(), "есть удержание")
		assert_false(sim.spawn_queue.is_empty(), "есть ожидающие появления")
		assert_true(sim.towers[0].cooldown > 0.0, "башня стреляет")
		# Короткий шаг в сторону: в момент паузы страж в движении.
		assert_true(sim.move_hero(Vector2i(6, 2))["ok"])
		sim.step()
		assert_true(sim.hero.moving, "есть движение")
		sim.drain_events()

	assert_true(paused.set_paused(true)["ok"])
	var before: PackedByteArray = var_to_bytes(Helpers.snapshot(paused))
	for i in range(300):
		paused.step()
	assert_eq(var_to_bytes(Helpers.snapshot(paused)), before, "на паузе ничего не меняется")
	assert_true(paused.set_paused(false)["ok"])

	var seen: Dictionary = {}
	for i in range(600):
		paused.step()
		control.step()
		if var_to_bytes(Helpers.snapshot(paused)) != var_to_bytes(Helpers.snapshot(control)):
			fail("расхождение с контрольным боем на шаге %d после паузы" % i)
			return
		for event in control.drain_events():
			seen[event["type"]] = true
		paused.drain_events()
	for type: String in ["spawn", "shot", "enemy_killed"]:
		assert_true(seen.has(type), "после паузы происходит %s" % type)
