# Общие функции тестов главы.
extends RefCounted

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const TowerSystem = preload("res://sim/tower_system.gd")


static func sim(balance: Dictionary, mission: String, items: Array = []) -> BattleSim:
	var result := BattleSim.new(balance, 1, "chapter", mission, items)
	result.gold = 10000
	return result


# Башня нужного уровня (V — с веткой).
static func tower(battle: BattleSim, cell: Vector2i, type: String, level: int = 1,
		branch: String = "") -> TowerSystem.Tower:
	var id: int = battle.build(cell, type)["tower_id"]
	for i in range(level - 1):
		battle.upgrade(id, branch)
	return battle.find_tower(id)


# Связь без движения: страж ставится в соседнюю клетку.
static func link(battle: BattleSim, target: TowerSystem.Tower, from: Vector2i) -> bool:
	battle.hero.pos = Vector2(from)
	battle.hero.path.clear()
	battle.hero.moving = false
	return battle.link(target.id)["ok"] and battle.link_active


static func fire(battle: BattleSim) -> Array[Dictionary]:
	var queue: Array[Dictionary] = []
	battle.tower_system.queue_shots(battle, BattleSim.DT, queue)
	return queue


static func events(battle: BattleSim, type: String) -> Array:
	return battle.drain_events().filter(func(e: Dictionary) -> bool: return e["type"] == type)


static func steps(battle: BattleSim, count: int) -> void:
	for i in range(count):
		battle.step()
