# Постройка, улучшение, стрельба и связь башен.
# sim — battle_sim.gd (без preload, чтобы не было цикла).
extends RefCounted

const Abilities = preload("res://sim/abilities.gd")
const EnemyAi = preload("res://sim/enemy_ai.gd")

const EPS: float = 0.000001


class Tower extends RefCounted:
	var id: int
	var cell: Vector2i
	var type: String = "crossbow"
	var level: int = 1
	# Ветка последнего уровня (у башен — V).
	var branch: String = ""
	var hp: float = 0.0
	var max_hp: float = 0.0
	var cooldown: float = 0.0
	# Оставшиеся болты очереди, пауза до следующего и прежняя цель.
	var burst_left: int = 0
	var burst_cd: float = 0.0
	var burst_target: int = -1
	# Инженер чинит прямо сейчас (для показа).
	var repairing: bool = false


var _next_id: int = 1
var _next_zone_id: int = 1


func can_build(sim: RefCounted, cell: Vector2i, type: String = "crossbow") -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	var allowed: bool = type in sim.mission["towers"] or type in sim.mission.get("road_towers", [])
	if not allowed or not sim.balance["towers"].has(type):
		return _fail("no_type")
	if on_road(sim, type):
		return _can_build_on_road(sim, cell, type)
	var cell_class: String = sim.map.cell_class(cell)
	if cell_class != "free":
		return _fail(cell_class)
	for tower: Tower in sim.towers:
		if tower.cell == cell:
			return _fail("occupied")
	return _check_gold(sim, int(sim.balance["towers"][type]["levels"][0]["cost"]))


# Дорожная постройка (застава): место, затем лимит и золото.
func _can_build_on_road(sim: RefCounted, cell: Vector2i, type: String) -> Dictionary:
	var reason: String = place_reason(sim, cell, type)
	if reason != "":
		return _fail(reason)
	var family: Dictionary = sim.balance["towers"][type]
	if count(sim, type) >= int(family["max_count"]):
		return _fail("max_count")
	return _check_gold(sim, int(family["levels"][0]["cost"]))


# Годится ли клетка дороге-постройке по месту: "", "not_road", "road_edge" или "occupied".
func place_reason(sim: RefCounted, cell: Vector2i, type: String) -> String:
	if sim.map.cell_class(cell) != "road":
		return "not_road"
	var edge: float = sim.balance["towers"][type]["edge"]
	for lane in range(sim.map.lane_count()):
		var at: float = sim.map.cell_dist(cell, lane)
		if at >= 0.0 and (at < edge - EPS or sim.map.lane_length(lane) - at < edge - EPS):
			return "road_edge"
	for tower: Tower in sim.towers:
		if tower.cell == cell:
			return "occupied"
	return ""


func on_road(sim: RefCounted, type: String) -> bool:
	return sim.balance["towers"][type].get("on_road", false)


func count(sim: RefCounted, type: String) -> int:
	var result: int = 0
	for tower: Tower in sim.towers:
		if tower.type == type:
			result += 1
	return result


# Предел уровня: уровни семейства, плюс ветка, если есть, и не выше предела миссии.
func level_cap(sim: RefCounted, type: String) -> int:
	var family: Dictionary = sim.balance["towers"][type]
	var levels: int = (family["levels"] as Array).size()
	if not (family["branches"] as Dictionary).is_empty():
		levels += 1
	return mini(levels, int(sim.mission["max_level"]))


func build(sim: RefCounted, cell: Vector2i, type: String = "crossbow") -> Dictionary:
	var result: Dictionary = can_build(sim, cell, type)
	if not result["ok"]:
		return result
	var row: Dictionary = sim.balance["towers"][type]["levels"][0]
	var tower := Tower.new()
	tower.id = _next_id
	_next_id += 1
	tower.cell = cell
	tower.type = type
	tower.max_hp = row["hp"]
	tower.hp = tower.max_hp
	sim.gold -= int(row["cost"])
	sim.towers.append(tower)
	result["tower_id"] = tower.id
	return result


# Строка баланса текущего уровня.
func tower_stats(sim: RefCounted, tower: Tower) -> Dictionary:
	var family: Dictionary = sim.balance["towers"][tower.type]
	if tower.level > (family["levels"] as Array).size():
		return family["branches"][tower.branch]
	return family["levels"][tower.level - 1]


# Цена следующего уровня; -1, если это предел.
func next_cost(sim: RefCounted, tower: Tower) -> int:
	if tower.level >= level_cap(sim, tower.type):
		return -1
	var family: Dictionary = sim.balance["towers"][tower.type]
	if tower.level < (family["levels"] as Array).size():
		return int(family["levels"][tower.level]["cost"])
	var cheapest: int = -1
	for row: Dictionary in family["branches"].values():
		if cheapest < 0 or int(row["cost"]) < cheapest:
			cheapest = row["cost"]
	return cheapest


func can_upgrade(sim: RefCounted, tower_id: int, branch: String = "") -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	var tower: Tower = find(sim, tower_id)
	if tower == null:
		return _fail("no_tower")
	var cost: int = next_cost(sim, tower)
	if cost < 0:
		return _fail("max_level")
	var family: Dictionary = sim.balance["towers"][tower.type]
	if tower.level == (family["levels"] as Array).size():
		var branches: Dictionary = family["branches"]
		if not branches.has(branch):
			return _fail("choose_branch")
		cost = branches[branch]["cost"]
	return _check_gold(sim, cost)


func upgrade(sim: RefCounted, tower_id: int, branch: String = "") -> Dictionary:
	var result: Dictionary = can_upgrade(sim, tower_id, branch)
	if not result["ok"]:
		return result
	var tower: Tower = find(sim, tower_id)
	var cost: int = next_cost(sim, tower)
	tower.level += 1
	if tower.level > (sim.balance["towers"][tower.type]["levels"] as Array).size():
		tower.branch = branch
		cost = tower_stats(sim, tower)["cost"]
	sim.gold -= cost
	var max_hp: float = tower_stats(sim, tower)["hp"]
	tower.hp += max_hp - tower.max_hp
	tower.max_hp = max_hp
	return result


# Гибели башен: часть общей фиксации после всей очереди урона.
func settle(sim: RefCounted) -> void:
	for tower: Tower in sim.towers.duplicate():
		if tower.hp > EPS:
			continue
		sim.towers.erase(tower)
		# Потеря заставы цель «не потерять ни одной башни» не срывает.
		if not on_road(sim, tower.type):
			sim.towers_lost += 1
		if sim.link_target_id == tower.id:
			_drop_link(sim)
		sim.emit_event("tower_destroyed", {
			"tower_id": tower.id, "cell": tower.cell, "tower_type": tower.type,
		})


func link(sim: RefCounted, tower_id: int) -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	if not sim.hero.alive:
		return _fail("hero_dead")
	var tower: Tower = find(sim, tower_id)
	if tower == null:
		return _fail("no_tower")
	# С заставой не связываются.
	if on_road(sim, tower.type) or sim.link_target_id == tower_id:
		return _fail("no_link" if on_road(sim, tower.type) else "already_linked")
	# Стоящий в радиусе страж остаётся на месте.
	if sim.hero.moving or not _in_link_radius(sim, sim.hero.pos, tower):
		var cell: Vector2i = _link_cell(sim, tower)
		if cell.x < 0 or not sim.set_hero_path(cell):
			return _fail("unreachable")
	_drop_link(sim)
	sim.link_target_id = tower_id
	update_link(sim)
	return _ok()


func unlink(sim: RefCounted) -> Dictionary:
	if sim.link_target_id == -1:
		return _fail("no_tower")
	_drop_link(sim)
	return _ok()


func update_link(sim: RefCounted) -> void:
	var tower: Tower = find(sim, sim.link_target_id)
	var active: bool = tower != null and sim.hero.alive and _in_link_radius(sim, sim.hero.pos, tower) \
		and not Abilities.active(sim, "smoke")
	if active == sim.link_active:
		return
	sim.link_active = active
	sim.emit_event("link_on" if active else "link_off", {"tower_id": sim.link_target_id})


func on_hero_order(sim: RefCounted, cell: Vector2i) -> void:
	var tower: Tower = find(sim, sim.link_target_id)
	if tower != null and not _in_link_radius(sim, Vector2(cell), tower):
		_drop_link(sim)


func on_hero_died(sim: RefCounted) -> void:
	_drop_link(sim)


# Горящие зоны: урон раз в burn_tick, без учёта брони. Живут и без своей башни.
func queue_zones(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	for zone: Dictionary in sim.zones.duplicate():
		zone["left"] -= dt
		zone["tick_left"] -= dt
		if zone["tick_left"] <= EPS:
			zone["tick_left"] += zone["tick"]
			for enemy: RefCounted in _in_area(sim, zone["pos"], zone["radius"]):
				queue.append({"target": "enemy", "id": enemy.id,
					"amount": float(zone["dps"]) * float(zone["tick"]), "physical": false})
		if zone["left"] <= EPS:
			sim.zones.erase(zone)


func queue_shots(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	for tower: Tower in sim.towers:
		var data: Dictionary = tower_stats(sim, tower)
		# Застава I уровня не бьёт.
		if not data.has("damage"):
			continue
		_continue_burst(sim, tower, data, dt, queue)
		# Ноль — башня готова и ждёт цель: простой не копит выстрелы.
		var counting: bool = tower.cooldown > 0.0
		tower.cooldown -= dt
		if tower.cooldown > EPS:
			continue
		var targets: Array[RefCounted] = _targets(sim, tower, data["range"], int(data.get("targets", 1)))
		if targets.is_empty():
			tower.cooldown = 0.0
			continue
		# Остаток шага переносится только при непрерывном отсчёте, чтобы не терять темп.
		var carry: float = tower.cooldown if counting else 0.0
		var rate: float = data["rate"]
		if _linked(sim, tower):
			rate *= float(sim.stats["linked_rate"])
		tower.cooldown = 1.0 / rate + carry
		if data.has("bolts"):
			tower.burst_left = int(data["bolts"]) - 1
			tower.burst_cd = data["bolt_gap"]
			tower.burst_target = targets[0].id
		_shoot(sim, tower, targets, data, queue)


func _continue_burst(sim: RefCounted, tower: Tower, data: Dictionary, dt: float,
		queue: Array[Dictionary]) -> void:
	if tower.burst_left <= 0:
		return
	tower.burst_cd -= dt
	if tower.burst_cd > EPS:
		return
	var target: RefCounted = sim.find_enemy(tower.burst_target)
	if target == null or Vector2(tower.cell).distance_to(target.pos) > float(data["range"]) + EPS:
		var found: Array[RefCounted] = _targets(sim, tower, data["range"], 1)
		if found.is_empty():
			tower.burst_left = 0
			return
		target = found[0]
	tower.burst_left -= 1
	tower.burst_cd += float(data["bolt_gap"])
	tower.burst_target = target.id
	_shoot(sim, tower, [target], data, queue)


func _linked(sim: RefCounted, tower: Tower) -> bool:
	return sim.link_active and sim.link_target_id == tower.id


func _shoot(sim: RefCounted, tower: Tower, targets: Array[RefCounted], data: Dictionary,
		queue: Array[Dictionary]) -> void:
	var family: Dictionary = sim.balance["towers"][tower.type]
	var linked: bool = _linked(sim, tower)
	var ids: Array[int] = []
	for target in targets:
		ids.append(target.id)
	var event: Dictionary = {
		"tower_id": tower.id, "tower_type": tower.type, "branch": tower.branch,
		"from": Vector2(tower.cell), "to": targets[0].pos, "pierce": false, "linked": linked,
	}
	var hit: Dictionary = {"target": "enemy", "amount": float(data["damage"]), "physical": true}
	match tower.type:
		"barrier":
			# Обычный физический удар по каждой из targets целей.
			pass
		"crossbow":
			if linked:
				# Один враг получает не больше одного болта залпа.
				for target in targets:
					var second: RefCounted = _pierce_target(sim, tower, target, data["range"], ids)
					if second != null:
						ids.append(second.id)
						event["pierce"] = true
		"ballista":
			hit["armor_factor"] = family["linked_armor_factor" if linked else "armor_factor"]
		"catapult":
			ids.clear()
			for enemy: RefCounted in _in_area(sim, targets[0].pos, data["radius"]):
				ids.append(enemy.id)
			if linked:
				hit["slow"] = {"factor": family["slow_factor"], "time": family["slow_time"]}
			event["radius"] = data["radius"]
	for id in ids:
		var item: Dictionary = hit.duplicate()
		item["id"] = id
		queue.append(item)
	event["target_ids"] = ids
	sim.emit_event("shot", event)
	if data.has("burn_dps"):
		var zone: Dictionary = {
			"id": _next_zone_id, "pos": targets[0].pos, "radius": data["radius"],
			"left": data["burn_time"], "tick_left": data["burn_tick"], "tick": data["burn_tick"],
			"dps": data["burn_dps"], "tower_id": tower.id,
		}
		_next_zone_id += 1
		sim.zones.append(zone)
		sim.emit_event("zone_added", zone)


func _in_area(sim: RefCounted, center: Vector2, radius: float) -> Array[RefCounted]:
	var result: Array[RefCounted] = []
	for enemy: RefCounted in sim.enemies:
		if center.distance_to(enemy.pos) <= radius + EPS:
			result.append(enemy)
	return result


# Враги в радиусе, которым ближе всего до ворот; при равенстве — с меньшим id.
func _targets(sim: RefCounted, tower: Tower, reach: float, count: int) -> Array[RefCounted]:
	var from := Vector2(tower.cell)
	var found: Array[RefCounted] = []
	for enemy: RefCounted in sim.enemies:
		if from.distance_to(enemy.pos) <= reach + EPS:
			found.append(enemy)
	found.sort_custom(func(a: RefCounted, b: RefCounted) -> bool:
		var left_a: float = EnemyAi.remaining(sim, a)
		var left_b: float = EnemyAi.remaining(sim, b)
		return left_a < left_b if left_a != left_b else a.id < b.id)
	return found.slice(0, count)


# Ближайший к башне другой враг на луче «башня → цель».
func _pierce_target(sim: RefCounted, tower: Tower, target: RefCounted, reach: float,
		taken: Array[int]) -> RefCounted:
	var from := Vector2(tower.cell)
	var direction: Vector2 = from.direction_to(target.pos)
	var half_width: float = sim.balance["towers"]["crossbow"]["pierce_half_width"]
	var best: RefCounted = null
	var best_distance: float = INF
	for enemy: RefCounted in sim.enemies:
		if enemy.id in taken:
			continue
		var offset: Vector2 = enemy.pos - from
		var along: float = offset.dot(direction)
		if along < -EPS or along > reach + EPS or absf(offset.cross(direction)) > half_width + EPS:
			continue
		var distance: float = offset.length()
		if best == null or distance < best_distance or (distance == best_distance and enemy.id < best.id):
			best = enemy
			best_distance = distance
	return best


# Ближайшая по длине пути клетка в радиусе связи; (-1, -1), если такой нет.
# Клетка самой башни выбирается, только если других нет.
func _link_cell(sim: RefCounted, tower: Tower) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_length: float = INF
	var own_reachable: bool = false
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			if not _in_link_radius(sim, Vector2(cell), tower):
				continue
			var path: Array[Vector2] = sim.map.hero_path(sim.hero.pos, cell)
			if path.is_empty():
				continue
			if cell == tower.cell:
				own_reachable = true
				continue
			var length: float = 0.0
			var previous: Vector2 = sim.hero.pos
			for point in path:
				length += previous.distance_to(point)
				previous = point
			if length < best_length - EPS:
				best = cell
				best_length = length
	if best.x < 0 and own_reachable:
		return tower.cell
	return best


func _in_link_radius(sim: RefCounted, pos: Vector2, tower: Tower) -> bool:
	return pos.distance_to(Vector2(tower.cell)) <= float(sim.stats["link_radius"]) + EPS


func _drop_link(sim: RefCounted) -> void:
	if sim.link_active:
		sim.emit_event("link_off", {"tower_id": sim.link_target_id})
	sim.link_active = false
	sim.link_target_id = -1


func find(sim: RefCounted, tower_id: int) -> Tower:
	for tower: Tower in sim.towers:
		if tower.id == tower_id:
			return tower
	return null


func _check_gold(sim: RefCounted, cost: int) -> Dictionary:
	var missing: int = cost - int(sim.gold)
	if missing > 0:
		return {"ok": false, "reason": "no_gold", "missing": missing}
	return _ok()


func _ok() -> Dictionary:
	return {"ok": true, "reason": ""}


func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
