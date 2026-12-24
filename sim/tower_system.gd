# Постройка, улучшение, стрельба и связь башен.
# sim — battle_sim.gd (без preload, чтобы не было цикла).
extends RefCounted

const EPS: float = 0.000001


class Tower extends RefCounted:
	var id: int
	var cell: Vector2i
	var level: int = 1
	var cooldown: float = 0.0


var _next_id: int = 1


func can_build(sim: RefCounted, cell: Vector2i) -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	var cell_class: String = sim.map.cell_class(cell)
	if cell_class != "free":
		return _fail(cell_class)
	for tower: Tower in sim.towers:
		if tower.cell == cell:
			return _fail("occupied")
	return _check_gold(sim, 0)


func build(sim: RefCounted, cell: Vector2i) -> Dictionary:
	var result: Dictionary = can_build(sim, cell)
	if not result["ok"]:
		return result
	var tower := Tower.new()
	tower.id = _next_id
	_next_id += 1
	tower.cell = cell
	sim.gold -= _cost(sim, 0)
	sim.towers.append(tower)
	result["tower_id"] = tower.id
	return result


func can_upgrade(sim: RefCounted, tower_id: int) -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	var tower: Tower = _find(sim, tower_id)
	if tower == null:
		return _fail("no_tower")
	if tower.level >= sim.balance["crossbow"]["levels"].size():
		return _fail("max_level")
	return _check_gold(sim, tower.level)


func upgrade(sim: RefCounted, tower_id: int) -> Dictionary:
	var result: Dictionary = can_upgrade(sim, tower_id)
	if not result["ok"]:
		return result
	var tower: Tower = _find(sim, tower_id)
	sim.gold -= _cost(sim, tower.level)
	tower.level += 1
	return result


func link(sim: RefCounted, tower_id: int) -> Dictionary:
	if sim.phase == "finished":
		return _fail("finished")
	if not sim.hero.alive:
		return _fail("hero_dead")
	var tower: Tower = _find(sim, tower_id)
	if tower == null:
		return _fail("no_tower")
	if sim.link_target_id == tower_id:
		return _fail("already_linked")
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
	var tower: Tower = _find(sim, sim.link_target_id)
	var active: bool = tower != null and sim.hero.alive and _in_link_radius(sim, sim.hero.pos, tower)
	if active == sim.link_active:
		return
	sim.link_active = active
	sim.emit_event("link_on" if active else "link_off", {"tower_id": sim.link_target_id})


func on_hero_order(sim: RefCounted, cell: Vector2i) -> void:
	var tower: Tower = _find(sim, sim.link_target_id)
	if tower != null and not _in_link_radius(sim, Vector2(cell), tower):
		_drop_link(sim)


func on_hero_died(sim: RefCounted) -> void:
	_drop_link(sim)


func queue_shots(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	for tower: Tower in sim.towers:
		# Ноль — башня готова и ждёт цель: простой не копит выстрелы.
		var counting: bool = tower.cooldown > 0.0
		tower.cooldown -= dt
		if tower.cooldown > EPS:
			continue
		var data: Dictionary = sim.balance["crossbow"]["levels"][tower.level - 1]
		var target: RefCounted = _target(sim, tower, data["range"])
		if target == null:
			tower.cooldown = 0.0
			continue
		# Остаток шага переносится только при непрерывном отсчёте, чтобы не терять темп.
		var carry: float = tower.cooldown if counting else 0.0
		tower.cooldown = 1.0 / float(data["rate"]) + carry
		_shoot(sim, tower, target, data, queue)


func _shoot(sim: RefCounted, tower: Tower, target: RefCounted, data: Dictionary,
		queue: Array[Dictionary]) -> void:
	var linked: bool = sim.link_active and sim.link_target_id == tower.id
	var ids: Array[int] = [target.id]
	if linked:
		var second: RefCounted = _pierce_target(sim, tower, target, data["range"])
		if second != null:
			ids.append(second.id)
	for id in ids:
		queue.append({"target": "enemy", "id": id, "amount": float(data["damage"]), "physical": true})
	sim.emit_event("shot", {
		"tower_id": tower.id, "from": Vector2(tower.cell), "to": target.pos,
		"target_ids": ids, "pierce": ids.size() > 1, "linked": linked,
	})


# Враг в радиусе, прошедший по дороге дальше всех; при равенстве — с меньшим id.
func _target(sim: RefCounted, tower: Tower, reach: float) -> RefCounted:
	var from := Vector2(tower.cell)
	var best: RefCounted = null
	for enemy: RefCounted in sim.enemies:
		if from.distance_to(enemy.pos) > reach + EPS:
			continue
		if best == null or enemy.dist > best.dist or (enemy.dist == best.dist and enemy.id < best.id):
			best = enemy
	return best


# Ближайший к башне другой враг на луче «башня → цель».
func _pierce_target(sim: RefCounted, tower: Tower, target: RefCounted, reach: float) -> RefCounted:
	var from := Vector2(tower.cell)
	var direction: Vector2 = from.direction_to(target.pos)
	var half_width: float = sim.balance["crossbow"]["pierce_half_width"]
	var best: RefCounted = null
	var best_distance: float = INF
	for enemy: RefCounted in sim.enemies:
		if enemy.id == target.id:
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
	return pos.distance_to(Vector2(tower.cell)) <= float(sim.balance["hero"]["link_radius"]) + EPS


func _drop_link(sim: RefCounted) -> void:
	if sim.link_active:
		sim.emit_event("link_off", {"tower_id": sim.link_target_id})
	sim.link_active = false
	sim.link_target_id = -1


func _find(sim: RefCounted, tower_id: int) -> Tower:
	for tower: Tower in sim.towers:
		if tower.id == tower_id:
			return tower
	return null


# level_index — номер покупаемого уровня с 0.
func _cost(sim: RefCounted, level_index: int) -> int:
	return int(sim.balance["crossbow"]["levels"][level_index]["cost"])


func _check_gold(sim: RefCounted, level_index: int) -> Dictionary:
	var missing: int = _cost(sim, level_index) - int(sim.gold)
	if missing > 0:
		return {"ok": false, "reason": "no_gold", "missing": missing}
	return _ok()


func _ok() -> Dictionary:
	return {"ok": true, "reason": ""}


func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
