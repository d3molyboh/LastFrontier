# Трое героев: удержание, стрелок и инженер, гибель, способности и предметы.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const H = preload("res://tests/chapter_helpers.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

var balance: Dictionary = Balance.load_balance()


func _sim(items: Array = [], level: int = 1) -> BattleSim:
	var sim := BattleSim.new(balance, level, "heroes", "siege", items)
	sim.gold = 10000
	return sim


# Линия 0 идёт по y = 1 от x = 12 к x = 7: dist 4 — клетка (8, 1).
func _place(sim: BattleSim, id: int, at: Vector2) -> void:
	sim.heroes[id].pos = at
	sim.heroes[id].path.clear()
	sim.heroes[id].moving = false


func _far_away(sim: BattleSim, ids: Array) -> void:
	for id: int in ids:
		_place(sim, id, Vector2(2, 8))


func test_mission_heroes_and_shared_level() -> void:
	assert_eq(H.sim(balance, "gates").heroes.size(), 1)
	assert_eq(H.sim(balance, "bridges_north").heroes.size(), 2)
	var sim := _sim([], 3)
	assert_eq(sim.heroes.map(func(h: RefCounted) -> String: return h.type),
		["guardian", "archer", "engineer"])
	assert_true(sim.hero == sim.heroes[0])
	for id: int in [1, 2]:
		var data: Dictionary = balance["heroes"][sim.heroes[id].type]
		assert_near(sim.heroes[id].max_hp, data["hp"] + 20.0)
		assert_near(sim.heroes[id].regen, data["regen"] + 0.2)


func test_move_orders_are_separate() -> void:
	var sim := _sim()
	var start: Vector2 = sim.hero.pos
	assert_true(sim.move_hero(Vector2i(4, 2), 1)["ok"])
	assert_true(sim.move_hero(Vector2i(4, 6), 2)["ok"], "герои друг другу не мешают")
	H.steps(sim, 60)
	assert_eq(sim.heroes[0].pos, start)
	assert_eq(sim.heroes[1].pos, Vector2(4, 2))
	assert_eq(sim.heroes[2].pos, Vector2(4, 6))


func test_holding_by_several_heroes() -> void:
	var sim := _sim()
	_place(sim, 0, Vector2(8, 1))
	_place(sim, 1, Vector2(8, 1))
	_place(sim, 2, Vector2(8, 1))
	var enemies: Array = []
	for i in range(5):
		enemies.append(sim.spawn_enemy("knight", 4.0 - i * 0.1))
	sim.step()
	# Страж берёт двоих ближних к воротам, остальные — по одному.
	assert_eq(enemies.map(func(e: BattleSim.Enemy) -> int: return e.held_by), [0, 0, 1, 2, -1])
	assert_eq(sim.heroes[1].held_ids, [enemies[2].id] as Array[int])
	var hp: Array = sim.heroes.map(func(h: RefCounted) -> float: return h.hp)
	sim.drain_events()
	H.steps(sim, 16)
	var hits: Dictionary = {}
	for event: Dictionary in H.events(sim, "hero_hit"):
		hits[event["hero_id"]] = hits.get(event["hero_id"], 0) + 1
	assert_eq(hits, {0: 2, 1: 1, 2: 1}, "удержанный бьёт того, кто держит")
	for id in range(3):
		assert_true(sim.heroes[id].hp < hp[id])
	# Идущий отпускает своих, но не чужих.
	sim.move_hero(Vector2i(4, 4), 1)
	assert_eq(enemies[2].held_by, -1)
	assert_eq(enemies[0].held_by, 0)


func test_two_heroes_hit_one_enemy_in_one_step() -> void:
	var sim := _sim()
	_place(sim, 0, Vector2(8, 1))
	_place(sim, 1, Vector2(9, 1))
	_far_away(sim, [2])
	var enemy := sim.spawn_enemy("infantry", 4.0)
	enemy.hp = 12.0
	sim.step()
	# Удар стража (11) и стрела (10) из одной очереди.
	assert_eq(sim.enemies.size(), 0)
	assert_eq(sim.kills, 1)


func test_archer_shoots_nearest_to_gate() -> void:
	var sim := _sim()
	_far_away(sim, [0, 2])
	_place(sim, 1, Vector2(8, 3))
	var back := sim.spawn_enemy("infantry", 3.0)
	var front := sim.spawn_enemy("infantry", 5.0)
	sim.step()
	var shot: Dictionary = H.events(sim, "hero_shot")[0]
	assert_eq([shot["hero_id"], shot["target_id"]], [1, front.id])
	assert_near(front.hp, 38.0)
	assert_near(back.hp, 48.0)
	# Раз в секунду.
	var count: int = 0
	for i in range(30):
		sim.step()
		count += H.events(sim, "hero_shot").size()
	assert_eq(count, 1)
	# На ходу и в рукопашной не стреляет.
	sim.move_hero(Vector2i(2, 3), 1)
	H.steps(sim, 2)
	sim.drain_events()
	for i in range(40):
		sim.step()
		assert_eq(H.events(sim, "hero_shot").size(), 0)
		if not sim.heroes[1].moving:
			break
	_place(sim, 1, Vector2(sim.map.pos_at(front.dist, 0)))
	sim.heroes[1].shot_cd = 0.0
	sim.drain_events()
	sim.step()
	assert_false(sim.heroes[1].held_ids.is_empty())
	assert_eq(H.events(sim, "hero_shot").size(), 0)


func test_volley() -> void:
	var sim := _sim()
	_far_away(sim, [0, 2])
	_place(sim, 1, Vector2(8, 4))
	assert_eq(sim.use_ability("volley")["reason"], "no_target")
	assert_eq(sim.abilities["volley"]["cooldown"], 0.0)
	sim.heroes[1].shot_cd = 100.0
	var alone := sim.spawn_enemy("infantry", 6.0)
	var crowd: Array = []
	for dist: float in [3.0, 3.3, 3.6]:
		crowd.append(sim.spawn_enemy("infantry", dist))
	var knight := sim.spawn_enemy("knight", 2.6)
	assert_true(sim.use_ability("volley")["ok"])
	assert_near(crowd[0].hp, 48.0, 0.001, "урон — в очереди следующего шага")
	sim.step()
	for enemy: BattleSim.Enemy in crowd:
		assert_near(enemy.hp, 22.0)
	assert_near(knight.hp, 98.0, 0.001, "броня действует")
	assert_near(alone.hp, 48.0)
	assert_eq(sim.use_ability("volley")["reason"], "cooldown")


func test_engineer_repairs_most_damaged() -> void:
	var sim := _sim()
	_far_away(sim, [0, 1])
	var light := H.tower(sim, Vector2i(5, 5), "crossbow")
	var heavy := H.tower(sim, Vector2i(5, 3), "crossbow")
	var far := H.tower(sim, Vector2i(10, 3), "crossbow")
	_place(sim, 2, Vector2(5, 4))
	light.hp = 90.0
	heavy.hp = 40.0
	far.hp = 10.0
	H.steps(sim, 30)
	assert_near(heavy.hp, 46.0, 0.01)
	assert_near(light.hp, 90.0)
	assert_near(far.hp, 10.0)
	assert_true(heavy.repairing and not light.repairing)
	heavy.hp = 99.9
	light.hp = 100.0
	sim.step()
	assert_near(heavy.hp, 100.0, 0.001, "не выше максимума")
	sim.step()
	assert_false(heavy.repairing)


func test_repair_ability() -> void:
	var sim := _sim()
	_far_away(sim, [0, 1])
	_place(sim, 2, Vector2(5, 4))
	var first := H.tower(sim, Vector2i(5, 5), "crossbow")
	var second := H.tower(sim, Vector2i(5, 3), "crossbow")
	var third := H.tower(sim, Vector2i(3, 3), "crossbow")
	assert_eq(sim.use_ability("repair")["reason"], "no_target")
	first.hp = 10.0
	second.hp = 80.0
	third.hp = 10.0
	sim.apply_queue([Helpers.hit("tower", third.id, 100.0)])
	assert_true(sim.use_ability("repair")["ok"])
	assert_near(first.hp, 80.0)
	assert_near(second.hp, 100.0, 0.001, "не выше максимума")
	assert_eq(sim.find_tower(third.id), null, "разрушенную не воскрешает")
	var events: Array = H.events(sim, "tower_repaired")
	assert_eq(events.map(func(e: Dictionary) -> float: return e["amount"]), [70.0, 20.0])


func _finish(sim: BattleSim) -> Dictionary:
	sim.wave_index = sim.mission["waves"].size() - 1
	sim.phase = "wave"
	sim.mission_xp = 30
	sim.apply_queue([])
	return sim.outcome


func test_archer_death_keeps_xp() -> void:
	var sim := _sim()
	sim.apply_queue([Helpers.hit("hero", 1, 9999.0), Helpers.hit("hero", 2, 9999.0)])
	assert_eq(H.events(sim, "hero_died").map(func(e: Dictionary) -> int: return e["hero_id"]),
		[1, 2], "обе гибели одного шага")
	assert_true(sim.hero.alive)
	assert_eq(sim.use_ability("volley")["reason"], "hero_dead")
	assert_eq(sim.use_ability("repair")["reason"], "hero_dead")
	assert_true(sim.use_ability("shield")["ok"])
	assert_eq(sim.move_hero(Vector2i(4, 4), 1)["reason"], "hero_dead")
	var outcome: Dictionary = _finish(sim)
	assert_eq([outcome["hero_alive"], outcome["awarded_xp"]], [true, 30])
	assert_eq(outcome["fallen"], ["archer", "engineer"] as Array[String])


func test_guardian_death_cancels_xp() -> void:
	var sim := _sim()
	sim.apply_queue([Helpers.hit("hero", 0, 9999.0)])
	for name: String in ["taunt", "shield"]:
		assert_eq(sim.use_ability(name)["reason"], "hero_dead")
	assert_true(sim.move_hero(Vector2i(4, 3), 1)["ok"], "остальные воюют")
	var outcome: Dictionary = _finish(sim)
	assert_eq([outcome["result"], outcome["hero_alive"], outcome["awarded_xp"]],
		["victory", false, 0])
	assert_eq(outcome["fallen"], ["guardian"] as Array[String])


func test_items_and_shield_only_for_guardian() -> void:
	var sim := _sim(["scout_boots", "heavy_shield", "smoke_cloak"])
	assert_near(sim.stats["speed"], 4.2)
	for id: int in [1, 2]:
		var data: Dictionary = balance["heroes"][sim.heroes[id].type]
		assert_near(sim.heroes[id].stats["speed"], data["speed"])
		assert_near(sim.heroes[id].stats["attack_interval"], data["attack_interval"])
		assert_near(sim.heroes[id].stats["damage_taken"], 1.0)
	sim.use_ability("shield")
	sim.use_ability("smoke")
	var before: float = sim.heroes[1].hp
	sim.apply_queue([Helpers.hit("hero", 1, 10.0)])
	assert_near(before - sim.heroes[1].hp, 10.0)


func test_link_is_guardians_only() -> void:
	var sim := _sim()
	var tower := H.tower(sim, Vector2i(5, 3), "crossbow")
	assert_true(H.link(sim, tower, Vector2i(5, 2)))
	sim.move_hero(Vector2i(2, 8), 1)
	assert_eq(sim.link_target_id, tower.id, "приказ другому герою связь не трогает")
	sim.apply_queue([Helpers.hit("hero", 1, 9999.0)])
	assert_eq(sim.link_target_id, tower.id)
	assert_true(sim.link_active)


func test_pause_and_restart() -> void:
	var sim := _sim()
	sim.move_hero(Vector2i(4, 2), 1)
	sim.set_paused(true)
	var before: Variant = Helpers.snapshot(sim)
	H.steps(sim, 60)
	assert_eq(Helpers.snapshot(sim), before)
	var fresh := _sim()
	for hero: RefCounted in fresh.heroes:
		assert_true(hero.alive and hero.held_ids.is_empty() and not hero.moving)
