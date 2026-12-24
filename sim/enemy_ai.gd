# Движение и удары врагов.
# sim — battle_sim.gd (без preload, чтобы не было цикла).
extends RefCounted

const Units = preload("res://sim/units.gd")
const BattleMap = preload("res://sim/battle_map.gd")

const EPS: float = 0.000001
# Сапёр встаёт в этом расстоянии от башни.
const SIEGE_REACH: float = 1.0
# Оглушённый встаёт на столько не доходя клетки заставы.
const STUN_GAP: float = 0.4


static func unstoppable(sim: RefCounted, enemy: Units.Enemy) -> bool:
	return sim.balance["enemies"][enemy.type].get("unstoppable", false)


static func speed(sim: RefCounted, enemy: Units.Enemy) -> float:
	var data: Dictionary = sim.balance["enemies"][enemy.type]
	var result: float = data["phase2"]["speed"] if enemy.phase == 2 else data["speed"]
	return result * enemy.slow_factor if enemy.slow_left > EPS else result


static func armor(sim: RefCounted, enemy: Units.Enemy) -> float:
	var data: Dictionary = sim.balance["enemies"][enemy.type]
	return data["phase2"]["armor"] if enemy.phase == 2 else data["armor"]


static func remaining(sim: RefCounted, enemy: Units.Enemy) -> float:
	return sim.map.lane_length(enemy.lane) - enemy.dist


static func move_all(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	for enemy: Units.Enemy in sim.enemies.duplicate():
		# Оглушённый не идёт и не ищет башню; замедление и «Вызов» отсчитываются.
		if enemy.stun_left > EPS:
			enemy.slow_left = maxf(0.0, enemy.slow_left - dt)
			if enemy.mode == "taunt":
				enemy.taunt_left -= dt
			continue
		if enemy.mode == "taunt" and enemy.taunt_left <= EPS:
			resume(sim, enemy)
		var step: float = speed(sim, enemy) * dt
		enemy.slow_left = maxf(0.0, enemy.slow_left - dt)
		if enemy.mode == "taunt":
			enemy.taunt_left -= dt
		if unstoppable(sim, enemy):
			_move_ram(sim, enemy, step, dt, queue)
			continue
		if enemy.held:
			continue
		if sim.balance["enemies"][enemy.type].has("hunt_range"):
			_think_sapper(sim, enemy)
		match enemy.mode:
			"road":
				_move_road(sim, enemy, step, queue)
			"hunt":
				_move_hunt(sim, enemy, step)
			"taunt":
				_move_taunt(sim, enemy, step)
			"return":
				_move_return(sim, enemy, step)


# Конец шага: время оглушения идёт и при удержании.
static func tick_stun(sim: RefCounted, dt: float) -> void:
	for enemy: Units.Enemy in sim.enemies:
		if enemy.stun_left > 0.0:
			enemy.stun_left = enemy.stun_left - dt if enemy.stun_left - dt > EPS else 0.0


# Первая по пути застава, до точки которой доходит шаг, останавливает и оглушает.
# Остаток шага теряется. false — застав на отрезке нет.
static func _stop_at_barrier(sim: RefCounted, enemy: Units.Enemy, step: float) -> bool:
	var best: RefCounted = null
	var best_point: float = INF
	for tower: RefCounted in sim.towers:
		if not sim.tower_system.on_road(sim, tower.type) or tower.id in enemy.stunned_by:
			continue
		var at: float = sim.map.cell_dist(tower.cell, enemy.lane)
		var point: float = at - STUN_GAP
		# Уже прошедший точку (например, до постройки) не оглушается.
		if at >= 0.0 and point >= enemy.dist - EPS and point <= enemy.dist + step + EPS \
				and point < best_point:
			best = tower
			best_point = point
	if best == null:
		return false
	var time: float = sim.tower_stats(best)["stun"]
	enemy.dist = best_point
	enemy.pos = sim.map.pos_at(enemy.dist, enemy.lane)
	enemy.stunned_by.append(best.id)
	# Лишний шаг снимет tick_stun в конце этого же шага: стоять ровно time секунд.
	enemy.stun_left = time + sim.DT
	sim.emit_event("stunned", {"id": enemy.id, "tower_id": best.id, "time": time})
	return true


static func _move_road(sim: RefCounted, enemy: Units.Enemy, step: float,
		queue: Array[Dictionary]) -> void:
	if _stop_at_barrier(sim, enemy, step):
		return
	enemy.dist += step
	enemy.pos = sim.map.pos_at(enemy.dist, enemy.lane)
	if enemy.dist >= sim.map.lane_length(enemy.lane) - EPS:
		var data: Dictionary = sim.balance["enemies"][enemy.type]
		sim.enemies.erase(enemy)
		queue.append({"target": "gate", "id": 0, "amount": float(data["gate_damage"]), "physical": false})
		sim.emit_event("breach", {"id": enemy.id, "enemy_type": enemy.type, "pos": enemy.pos})


static func _move_ram(sim: RefCounted, enemy: Units.Enemy, step: float, dt: float,
		queue: Array[Dictionary]) -> void:
	var length: float = sim.map.lane_length(enemy.lane)
	enemy.gate_cd = maxf(0.0, enemy.gate_cd - dt)
	if enemy.dist < length - EPS:
		_smash_barriers(sim, enemy, step, queue)
		enemy.dist = minf(length, enemy.dist + step)
		enemy.pos = sim.map.pos_at(enemy.dist, enemy.lane)
	if enemy.dist >= length - EPS and enemy.gate_cd <= EPS:
		var data: Dictionary = sim.balance["enemies"][enemy.type]
		queue.append({"target": "gate", "id": 0, "amount": float(data["gate_damage"]), "physical": false})
		enemy.gate_cd = data["gate_interval"]


# Таран сносит заставу, до клетки которой доходит; оставшуюся позади не трогает.
static func _smash_barriers(sim: RefCounted, enemy: Units.Enemy, step: float,
		queue: Array[Dictionary]) -> void:
	for tower: RefCounted in sim.towers:
		if not sim.tower_system.on_road(sim, tower.type):
			continue
		var at: float = sim.map.cell_dist(tower.cell, enemy.lane)
		if at >= enemy.dist - EPS and at <= enemy.dist + step + EPS:
			queue.append({"target": "tower", "id": tower.id, "amount": tower.max_hp,
				"physical": false})


static func _think_sapper(sim: RefCounted, enemy: Units.Enemy) -> void:
	if enemy.mode == "road":
		_hunt(sim, enemy)
	elif enemy.mode == "hunt" or enemy.mode == "attack_tower":
		if sim.find_tower(enemy.target_tower_id) == null:
			resume(sim, enemy)


# Берёт ближайшую по длине пути башню не дальше hunt_range; false, если такой нет.
static func _hunt(sim: RefCounted, enemy: Units.Enemy) -> bool:
	var best: RefCounted = null
	var best_path: Array[Vector2] = []
	var best_length: float = float(sim.balance["enemies"][enemy.type]["hunt_range"]) + EPS
	for tower: RefCounted in sim.towers:
		var path: Array[Vector2] = sim.map.hero_path(enemy.pos, tower.cell)
		if path.is_empty():
			continue
		var length: float = BattleMap.path_length(enemy.pos, path)
		# Башни идут по возрастанию id: при равенстве остаётся ранняя.
		if length < best_length:
			best = tower
			best_path = path
			best_length = length - EPS
	if best == null:
		return false
	enemy.mode = "hunt"
	enemy.target_tower_id = best.id
	enemy.path = best_path
	return true


# Враг сошёл с прежнего занятия: сапёр ищет башню, остальные возвращаются на линию.
static func resume(sim: RefCounted, enemy: Units.Enemy) -> void:
	enemy.target_tower_id = -1
	enemy.taunt_left = 0.0
	if sim.balance["enemies"][enemy.type].has("hunt_range") and _hunt(sim, enemy):
		return
	var point: Dictionary = sim.map.nearest_on_lane(enemy.pos, enemy.lane)
	var goal: Vector2 = point["pos"]
	enemy.mode = "return"
	enemy.return_dist = point["dist"]
	enemy.path = sim.map.hero_path(enemy.pos, Vector2i(goal.round()))
	# Точка может лежать между центрами клеток: последний отрезок идёт по дороге.
	if not enemy.path.is_empty() and enemy.path.back().distance_to(goal) > EPS:
		var last: Vector2 = enemy.path.back()
		var before: Vector2 = enemy.path[-2] if enemy.path.size() > 1 else enemy.pos
		# Не проходим мимо точки, чтобы потом вернуться.
		if Geometry2D.get_closest_point_to_segment(goal, before, last).distance_to(goal) < 0.001:
			enemy.path.remove_at(enemy.path.size() - 1)
		enemy.path.append(goal)


static func _move_hunt(sim: RefCounted, enemy: Units.Enemy, step: float) -> void:
	var tower: RefCounted = sim.find_tower(enemy.target_tower_id)
	var center := Vector2(tower.cell)
	while step > EPS and enemy.pos.distance_to(center) > SIEGE_REACH + EPS \
			and not enemy.path.is_empty():
		var from: Vector2 = enemy.pos
		step = _walk(enemy, step)
		# Останавливаемся ровно на расстоянии удара.
		var cut: float = Geometry2D.segment_intersects_circle(from, enemy.pos, center, SIEGE_REACH)
		if cut >= 0.0:
			enemy.pos = from.lerp(enemy.pos, cut)
			break
	_track(sim, enemy)
	if enemy.pos.distance_to(center) <= SIEGE_REACH + EPS:
		enemy.mode = "attack_tower"
		enemy.path.clear()
		enemy.attack_cd = sim.balance["hold_windup"]


static func _move_taunt(sim: RefCounted, enemy: Units.Enemy, step: float) -> void:
	var reach: float = sim.stats["melee_radius"]
	if enemy.pos.distance_to(sim.hero.pos) > reach + EPS:
		enemy.path = sim.map.hero_path(enemy.pos, Vector2i(sim.hero.pos.round()))
		while step > EPS and enemy.pos.distance_to(sim.hero.pos) > reach + EPS \
				and not enemy.path.is_empty():
			step = _walk(enemy, step)
		_track(sim, enemy)
	if not enemy.was_held and enemy.pos.distance_to(sim.hero.pos) <= reach + EPS:
		enemy.was_held = true
		enemy.attack_cd = sim.balance["hold_windup"]


static func _move_return(sim: RefCounted, enemy: Units.Enemy, step: float) -> void:
	while step > EPS and not enemy.path.is_empty():
		step = _walk(enemy, step)
	if enemy.path.is_empty():
		enemy.mode = "road"
		enemy.dist = enemy.return_dist
		enemy.pos = sim.map.pos_at(enemy.dist, enemy.lane)
	else:
		_track(sim, enemy)


# Шаг до очередной точки пути; возвращает остаток.
static func _walk(enemy: Units.Enemy, step: float) -> float:
	var target: Vector2 = enemy.path[0]
	var distance: float = enemy.pos.distance_to(target)
	if distance <= step + EPS:
		enemy.pos = target
		enemy.path.remove_at(0)
		return step - distance
	enemy.pos = enemy.pos.move_toward(target, step)
	return 0.0


# Вне дороги dist берётся у ближайшей точки линии: по нему выбирают цели.
static func _track(sim: RefCounted, enemy: Units.Enemy) -> void:
	enemy.dist = sim.map.nearest_on_lane(enemy.pos, enemy.lane)["dist"]


static func queue_attacks(sim: RefCounted, dt: float, queue: Array[Dictionary]) -> void:
	for enemy: Units.Enemy in sim.enemies:
		enemy.attack_cd = maxf(0.0, enemy.attack_cd - dt)
		if unstoppable(sim, enemy) or enemy.attack_cd > EPS or enemy.stun_left > EPS:
			continue
		var data: Dictionary = sim.balance["enemies"][enemy.type]
		var taunting: bool = enemy.mode == "taunt" and sim.hero.alive \
			and enemy.pos.distance_to(sim.hero.pos) <= float(sim.stats["melee_radius"]) + EPS
		# Удержанный бьёт того, кто держит; вызванный — стража.
		if enemy.held or taunting:
			var amount: float = data["dps"] * data["attack_interval"]
			queue.append({"target": "hero", "id": maxi(0, enemy.held_by), "amount": amount,
				"physical": true})
		elif enemy.mode == "attack_tower" and sim.find_tower(enemy.target_tower_id) != null:
			var amount: float = data["tower_dps"] * data["attack_interval"]
			queue.append({
				"target": "tower", "id": enemy.target_tower_id, "amount": amount, "physical": true,
			})
		else:
			continue
		enemy.attack_cd = data["attack_interval"]
