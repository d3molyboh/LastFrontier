# Параметры героев, предметы стража и способности.
# sim — battle_sim.gd (без preload, чтобы не было цикла).
extends RefCounted

const Units = preload("res://sim/units.gd")
const EnemyAi = preload("res://sim/enemy_ai.gd")

const EPS: float = 0.000001
const HERO_STATS: Array[String] = [
	"speed", "damage", "attack_interval", "melee_radius", "max_held", "link_radius",
]
# Ключи предметов, которые перемножаются.
const MULTIPLIERS: Array[String] = [
	"speed", "damage", "attack_interval", "melee_radius", "damage_taken", "linked_rate",
]


static func build_stats(balance: Dictionary, items: Array) -> Dictionary:
	var stats: Dictionary = {"damage_taken": 1.0, "linked_rate": 1.0}
	for key: String in HERO_STATS:
		stats[key] = balance["hero"][key]
	for id: String in items:
		var item: Dictionary = balance["items"][id]
		for key: String in MULTIPLIERS:
			if item.has(key):
				stats[key] = stats[key] * float(item[key])
		stats["link_radius"] += float(item.get("link_radius_add", 0.0))
	return stats


# Предметы на остальных героев не действуют.
static func hero_stats(balance: Dictionary, type: String) -> Dictionary:
	var stats: Dictionary = {"damage_taken": 1.0, "linked_rate": 1.0}
	for key: String in HERO_STATS:
		stats[key] = balance["heroes"][type][key]
	return stats


# Имя: {"left", "cooldown", "hero"}; hero — id героя-владельца.
static func available(balance: Dictionary, mission: Dictionary, items: Array) -> Dictionary:
	var names: Array[String] = []
	if mission["abilities"]:
		names.assign(["taunt", "shield"])
	for id: String in items:
		if balance["items"][id].get("ability", "") == "smoke":
			names.append("smoke")
	var result: Dictionary = {}
	for name in names:
		result[name] = {"left": 0.0, "cooldown": 0.0, "hero": 0}
	var types: Array = mission.get("heroes", ["guardian"])
	for id in range(1, types.size()):
		for name: String in balance["heroes"][types[id]].get("abilities", []):
			result[name] = {"left": 0.0, "cooldown": 0.0, "hero": id}
	return result


static func active(sim: RefCounted, name: String) -> bool:
	return sim.abilities.has(name) and sim.abilities[name]["left"] > EPS


static func use(sim: RefCounted, name: String) -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	if not sim.abilities.has(name):
		return _fail("not_available")
	var state: Dictionary = sim.abilities[name]
	var owner: Units.Hero = sim.heroes[state["hero"]]
	if not owner.alive:
		return _fail("hero_dead")
	if state["cooldown"] > EPS:
		return _fail("cooldown")
	var data: Dictionary = sim.balance["abilities"][name]
	# Кого заденет способность: враги вызова, цель залпа или башни ремонта.
	var targets: Array = _targets(sim, name, owner, data)
	if targets.is_empty() and name in ["taunt", "volley", "repair"]:
		return _fail("no_target")
	state["left"] = float(data["duration"])
	state["cooldown"] = float(data["cooldown"])
	var event: Dictionary = {"name": name, "hero_id": owner.id}
	if name == "volley":
		event["pos"] = targets[0].pos
		event["radius"] = data["radius"]
		_queue_volley(sim, targets[0].pos, data)
	sim.emit_event("ability", event)
	if name == "taunt":
		for enemy: Units.Enemy in targets:
			enemy.mode = "taunt"
			enemy.target_tower_id = -1
			enemy.path.clear()
			enemy.taunt_left = data["duration"]
	elif name == "repair":
		_repair_once(sim, targets, data["amount"])
	if name == "smoke":
		sim.release_all()
		end_taunts(sim)
		sim.tower_system.update_link(sim)
	return {"ok": true, "reason": ""}


static func _targets(sim: RefCounted, name: String, hero: Units.Hero, data: Dictionary) -> Array:
	match name:
		"taunt":
			return _taunt_targets(sim, data)
		"volley":
			var aim: Units.Enemy = _volley_target(sim, hero, data)
			return [] if aim == null else [aim]
		"repair":
			return damaged_towers(sim, hero.pos, data["radius"])
	return []


# Урон уйдёт в общую очередь ближайшего шага.
static func _queue_volley(sim: RefCounted, center: Vector2, data: Dictionary) -> void:
	for enemy: Units.Enemy in sim.enemies:
		if enemy.pos.distance_to(center) <= float(data["radius"]) + EPS:
			sim.pending.append({"target": "enemy", "id": enemy.id,
				"amount": float(data["damage"]), "physical": true})


static func _repair_once(sim: RefCounted, towers: Array, limit: float) -> void:
	for tower: RefCounted in towers:
		var amount: float = minf(limit, tower.max_hp - tower.hp)
		tower.hp += amount
		sim.emit_event("tower_repaired", {"tower_id": tower.id, "amount": amount})


# Враг в пределах range с наибольшим числом соседей в radius; при равенстве —
# ближе к воротам, затем с меньшим id.
static func _volley_target(sim: RefCounted, hero: Units.Hero, data: Dictionary) -> Units.Enemy:
	var best: Units.Enemy = null
	var best_count: int = 0
	var best_left: float = INF
	for enemy: Units.Enemy in sim.enemies:
		if enemy.pos.distance_to(hero.pos) > float(data["range"]) + EPS:
			continue
		var count: int = 0
		for other: Units.Enemy in sim.enemies:
			if other.pos.distance_to(enemy.pos) <= float(data["radius"]) + EPS:
				count += 1
		var left: float = EnemyAi.remaining(sim, enemy)
		if count > best_count or (count == best_count and (left < best_left
				or (left == best_left and enemy.id < best.id))):
			best = enemy
			best_count = count
			best_left = left
	return best


# Повреждённые башни в радиусе, по возрастанию id. Разрушенных уже нет в списке.
static func damaged_towers(sim: RefCounted, from: Vector2, radius: float) -> Array[RefCounted]:
	var result: Array[RefCounted] = []
	for tower: RefCounted in sim.towers:
		if tower.hp < tower.max_hp and from.distance_to(Vector2(tower.cell)) <= radius + EPS:
			result.append(tower)
	return result


# Постоянный ремонт: стоящий и никого не держащий герой с repair чинит самую битую башню.
static func repair_step(sim: RefCounted, dt: float) -> void:
	for tower: RefCounted in sim.towers:
		tower.repairing = false
	for hero: Units.Hero in sim.heroes:
		if hero.type == "guardian" or not hero.alive or hero.moving or not hero.held_ids.is_empty():
			continue
		var data: Dictionary = sim.balance["heroes"][hero.type]
		if not data.has("repair"):
			continue
		var best: RefCounted = null
		for tower in damaged_towers(sim, hero.pos, data["repair"]["radius"]):
			if best == null or tower.hp / tower.max_hp < best.hp / best.max_hp:
				best = tower
		if best == null:
			continue
		best.hp = minf(best.max_hp, best.hp + float(data["repair"]["rate"]) * dt)
		best.repairing = true


# Лук: стоя и не в рукопашной, по ближайшему к воротам врагу в дальности.
static func queue_bow_shots(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	for hero: Units.Hero in sim.heroes:
		if hero.type == "guardian" or not sim.balance["heroes"][hero.type].has("shot"):
			continue
		var shot: Dictionary = sim.balance["heroes"][hero.type]["shot"]
		var counting: bool = hero.shot_cd > 0.0
		hero.shot_cd -= dt
		if hero.shot_cd > EPS:
			continue
		var best: Units.Enemy = null
		var best_left: float = INF
		if hero.alive and not hero.moving and hero.held_ids.is_empty():
			for enemy: Units.Enemy in sim.enemies:
				var left: float = EnemyAi.remaining(sim, enemy)
				if enemy.pos.distance_to(hero.pos) <= float(shot["range"]) + EPS \
						and (left < best_left or (left == best_left and enemy.id < best.id)):
					best = enemy
					best_left = left
		if best == null:
			hero.shot_cd = 0.0
			continue
		hero.shot_cd = 1.0 / float(shot["rate"]) + (hero.shot_cd if counting else 0.0)
		queue.append({"target": "enemy", "id": best.id, "amount": float(shot["damage"]),
			"physical": true})
		sim.emit_event("hero_shot", {"hero_id": hero.id, "from": hero.pos, "to": best.pos,
			"target_id": best.id})


# В дыму стража не видно: вызывать некого.
static func _taunt_targets(sim: RefCounted, data: Dictionary) -> Array[Units.Enemy]:
	var found: Array[Units.Enemy] = []
	if active(sim, "smoke"):
		return found
	for enemy: Units.Enemy in sim.enemies:
		if enemy.held or EnemyAi.unstoppable(sim, enemy):
			continue
		if enemy.pos.distance_to(sim.hero.pos) <= float(data["radius"]) + EPS:
			found.append(enemy)
	found.sort_custom(func(a: Units.Enemy, b: Units.Enemy) -> bool:
		var near: float = a.pos.distance_to(sim.hero.pos)
		var far: float = b.pos.distance_to(sim.hero.pos)
		return near < far if near != far else a.id < b.id)
	return found.slice(0, int(data["targets"]))


static func end_taunts(sim: RefCounted) -> void:
	for enemy: Units.Enemy in sim.enemies:
		if enemy.mode == "taunt":
			EnemyAi.resume(sim, enemy)


static func tick(sim: RefCounted, dt: float) -> void:
	for state: Dictionary in sim.abilities.values():
		for key: String in ["left", "cooldown"]:
			var left: float = state[key] - dt
			state[key] = left if left > EPS else 0.0


# Выстрел стража от предмета: и на ходу, но не в дыму.
static func queue_hero_shot(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	var hero: Units.Hero = sim.hero
	for id: String in sim.items:
		var item: Dictionary = sim.balance["items"][id]
		if not item.has("shot"):
			continue
		var shot: Dictionary = item["shot"]
		var counting: bool = hero.shot_cd > 0.0
		hero.shot_cd -= dt
		if hero.shot_cd > EPS:
			return
		var best: Units.Enemy = null
		var best_distance: float = float(shot["range"]) + EPS
		if hero.alive and not active(sim, "smoke"):
			for enemy: Units.Enemy in sim.enemies:
				var distance: float = enemy.pos.distance_to(hero.pos)
				if distance < best_distance or (best == null and distance <= best_distance):
					best = enemy
					best_distance = distance
		if best == null:
			hero.shot_cd = 0.0
			return
		hero.shot_cd = 1.0 / float(shot["rate"]) + (hero.shot_cd if counting else 0.0)
		var damage: float = shot["damage"]
		queue.append({"target": "enemy", "id": best.id, "amount": damage, "physical": true})
		sim.emit_event("hero_shot", {"hero_id": hero.id, "from": hero.pos, "to": best.pos,
			"target_id": best.id})
		return


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
