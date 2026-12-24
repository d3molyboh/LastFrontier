# Предметы и способности стража.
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


static func available(balance: Dictionary, mission: Dictionary, items: Array) -> Dictionary:
	var names: Array[String] = []
	if mission["abilities"]:
		names.assign(["taunt", "shield"])
	for id: String in items:
		if balance["items"][id].get("ability", "") == "smoke":
			names.append("smoke")
	var result: Dictionary = {}
	for name in names:
		result[name] = {"left": 0.0, "cooldown": 0.0}
	return result


static func active(sim: RefCounted, name: String) -> bool:
	return sim.abilities.has(name) and sim.abilities[name]["left"] > EPS


static func use(sim: RefCounted, name: String) -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	if not sim.abilities.has(name):
		return _fail("not_available")
	if not sim.hero.alive:
		return _fail("hero_dead")
	var state: Dictionary = sim.abilities[name]
	if state["cooldown"] > EPS:
		return _fail("cooldown")
	var data: Dictionary = sim.balance["abilities"][name]
	var targets: Array[Units.Enemy] = []
	if name == "taunt":
		targets = _taunt_targets(sim, data)
		if targets.is_empty():
			return _fail("no_target")
	state["left"] = float(data["duration"])
	state["cooldown"] = float(data["cooldown"])
	sim.emit_event("ability", {"name": name})
	for enemy in targets:
		enemy.mode = "taunt"
		enemy.target_tower_id = -1
		enemy.path.clear()
		enemy.taunt_left = data["duration"]
	if name == "smoke":
		sim.release_all()
		end_taunts(sim)
		sim.tower_system.update_link(sim)
	return {"ok": true, "reason": ""}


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
		sim.emit_event("hero_shot", {"from": hero.pos, "to": best.pos, "target_id": best.id})
		return


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
