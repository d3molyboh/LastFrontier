extends RefCounted

const BattleMap = preload("res://sim/battle_map.gd")
const TowerSystem = preload("res://sim/tower_system.gd")
const Outcome = preload("res://sim/outcome.gd")
const Progression = preload("res://sim/progression.gd")

const DT: float = 1.0 / 30.0
const EPS: float = 0.000001


class Hero extends RefCounted:
	var pos: Vector2
	var hp: float
	var max_hp: float
	var alive: bool = true
	var path: Array[Vector2] = []
	var moving: bool = false
	var held_ids: Array[int] = []
	var attack_cd: float = 0.0
	# HP в секунду вне боя.
	var regen: float = 0.0
	# Идёт ли восстановление (для показа).
	var regen_active: bool = false
	# Шагов с последнего полученного удара или начала боя.
	var quiet_ticks: int = 0


class Enemy extends RefCounted:
	var id: int
	var type: String
	var hp: float
	var max_hp: float
	var dist: float = 0.0
	var pos: Vector2
	var held: bool = false
	var was_held: bool = false
	var attack_cd: float = 0.0


var balance: Dictionary
var attempt_id: String
var map: BattleMap
var tower_system: TowerSystem

var phase: String = "ready"
var paused: bool = false
var time: float = 0.0
var gold: int
var gate_hp: int
var gate_max_hp: int
var wave_index: int = -1
var prep_left: float = 0.0
var mission_xp: int = 0
var kills: int = 0
var hero := Hero.new()
var enemies: Array[Enemy] = []
var towers: Array = []
var link_target_id: int = -1
var link_active: bool = false
var outcome: Dictionary = {}
# Оставшиеся появления текущей волны: {"time": float, "type": String}.
var spawn_queue: Array[Dictionary] = []

var _events: Array[Dictionary] = []
var _next_enemy_id: int = 1
var _wave_ticks: int = 0
var _battle_ticks: int = 0


func _init(p_balance: Dictionary, hero_level: int, p_attempt_id: String) -> void:
	balance = p_balance
	attempt_id = p_attempt_id
	map = BattleMap.new(balance["map"])
	tower_system = TowerSystem.new()
	gold = balance["start_gold"]
	gate_max_hp = balance["gate_hp"]
	gate_hp = gate_max_hp
	hero.max_hp = Progression.hero_max_hp(balance, hero_level)
	hero.hp = hero.max_hp
	hero.regen = Progression.hero_regen(balance, hero_level)
	hero.pos = Vector2(map.hero_start)


static func build_schedule(wave: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var pattern: Array = wave["pattern"]
	var interval: float = wave["interval"]
	var group_interval: Variant = wave["group_interval"]
	for group in range(wave["repeats"]):
		for i in range(pattern.size()):
			var at: float
			if group_interval == null:
				at = (group * pattern.size() + i) * interval
			else:
				at = group * float(group_interval) + i * interval
			result.append({"time": at, "type": pattern[i]})
	return result


func step() -> void:
	if paused or phase == "finished":
		return
	_update_wave_timers()
	_move_hero_step()
	_update_holding()
	tower_system.update_link(self)
	_regen_hero()
	var queue: Array[Dictionary] = []
	_move_enemies(queue)
	_queue_melee(queue)
	tower_system.queue_shots(self, DT, queue)
	if phase != "ready":
		_battle_ticks += 1
		time = _battle_ticks * DT
	apply_queue(queue)


# Шаги 6–8: урон и гибели, исход, конец волны.
func apply_queue(queue: Array) -> void:
	if phase == "finished":
		return
	resolve_damage(queue)
	_check_outcome()
	_check_wave_end()


func resolve_damage(queue: Array) -> void:
	if phase == "finished":
		return
	for item: Dictionary in queue:
		_apply_damage(item)
	_settle_deaths()


func start_wave() -> Dictionary:
	if phase == "finished":
		return _fail("finished")
	if phase == "wave" or wave_index + 1 >= balance["waves"].size():
		return _fail("not_ready")
	wave_index += 1
	spawn_queue = build_schedule(balance["waves"][wave_index])
	_wave_ticks = 0
	prep_left = 0.0
	phase = "wave"
	emit_event("wave_started", {"wave_index": wave_index})
	return _ok()


func set_paused(value: bool) -> Dictionary:
	paused = value
	return _ok()


func move_hero(cell: Vector2i) -> Dictionary:
	if phase == "finished":
		return _fail("finished")
	if not hero.alive:
		return _fail("hero_dead")
	if not map.in_bounds(cell):
		return _fail("out_of_bounds")
	if not map.is_walkable(cell):
		return _fail("wall")
	if not set_hero_path(cell):
		return _fail("unreachable")
	tower_system.on_hero_order(self, cell)
	return _ok()


# Движение без сброса связи: нужно и самой связи.
func set_hero_path(cell: Vector2i) -> bool:
	var path: Array[Vector2] = map.hero_path(hero.pos, cell)
	if path.is_empty():
		return false
	hero.path = path
	hero.moving = true
	_release_all()
	return true


func can_build(cell: Vector2i) -> Dictionary:
	return tower_system.can_build(self, cell)


func build(cell: Vector2i) -> Dictionary:
	return tower_system.build(self, cell)


func can_upgrade(tower_id: int) -> Dictionary:
	return tower_system.can_upgrade(self, tower_id)


func upgrade(tower_id: int) -> Dictionary:
	return tower_system.upgrade(self, tower_id)


func link(tower_id: int) -> Dictionary:
	return tower_system.link(self, tower_id)


func unlink() -> Dictionary:
	return tower_system.unlink(self)


func emit_event(type: String, data: Dictionary = {}) -> void:
	var event: Dictionary = data.duplicate()
	event["type"] = type
	_events.append(event)


func drain_events() -> Array[Dictionary]:
	var result: Array[Dictionary] = _events
	_events = []
	return result


func find_enemy(id: int) -> Enemy:
	for enemy in enemies:
		if enemy.id == id:
			return enemy
	return null


func spawn_enemy(type: String, dist: float = 0.0) -> Enemy:
	var enemy := Enemy.new()
	enemy.id = _next_enemy_id
	_next_enemy_id += 1
	enemy.type = type
	enemy.max_hp = balance["enemies"][type]["hp"]
	enemy.hp = enemy.max_hp
	enemy.dist = dist
	enemy.pos = map.pos_at(dist)
	enemies.append(enemy)
	emit_event("spawn", {"id": enemy.id, "enemy_type": type})
	return enemy


func _ok() -> Dictionary:
	return {"ok": true, "reason": ""}


func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


func _update_wave_timers() -> void:
	if phase == "prep":
		prep_left -= DT
		if prep_left <= EPS:
			start_wave()
	if phase != "wave":
		return
	var wave_time: float = _wave_ticks * DT
	while not spawn_queue.is_empty() and spawn_queue[0]["time"] <= wave_time + EPS:
		spawn_enemy(spawn_queue.pop_front()["type"])
	_wave_ticks += 1


func _move_hero_step() -> void:
	if not hero.alive or not hero.moving:
		return
	var budget: float = balance["hero"]["speed"] * DT
	while budget > EPS and not hero.path.is_empty():
		var target: Vector2 = hero.path[0]
		var distance: float = hero.pos.distance_to(target)
		if distance <= budget + EPS:
			hero.pos = target
			hero.path.remove_at(0)
			budget -= distance
		else:
			hero.pos = hero.pos.move_toward(target, budget)
			budget = 0.0
	hero.moving = not hero.path.is_empty()


func _update_holding() -> void:
	if not hero.alive or hero.moving:
		_release_all()
		return
	var radius: float = balance["hero"]["melee_radius"]
	var candidates: Array[Enemy] = []
	for enemy in enemies:
		if not enemy.held and enemy.pos.distance_to(hero.pos) <= radius + EPS:
			candidates.append(enemy)
	candidates.sort_custom(func(a: Enemy, b: Enemy) -> bool:
		return a.dist > b.dist if a.dist != b.dist else a.id < b.id)
	for enemy in candidates:
		if hero.held_ids.size() >= balance["hero"]["max_held"]:
			break
		enemy.held = true
		# Замах только при первом захвате: иначе частыми приказами можно не получать урон.
		if not enemy.was_held:
			enemy.was_held = true
			enemy.attack_cd = balance["hold_windup"]
		hero.held_ids.append(enemy.id)


func _release_all() -> void:
	for id in hero.held_ids:
		var enemy: Enemy = find_enemy(id)
		if enemy != null:
			enemy.held = false
	hero.held_ids.clear()


# До очереди урона: гибель по-прежнему решает весь урон шага.
func _regen_hero() -> void:
	hero.quiet_ticks += 1
	hero.regen_active = false
	if not hero.alive or not hero.held_ids.is_empty():
		return
	if hero.quiet_ticks * DT < float(balance["hero"]["regen_delay"]) - EPS:
		return
	if hero.hp >= hero.max_hp:
		return
	hero.hp = minf(hero.max_hp, hero.hp + hero.regen * DT)
	# Накопленная погрешность не должна оставлять «почти полный» запас.
	if hero.max_hp - hero.hp <= EPS:
		hero.hp = hero.max_hp
	hero.regen_active = hero.hp < hero.max_hp


func _move_enemies(queue: Array[Dictionary]) -> void:
	for enemy: Enemy in enemies.duplicate():
		if enemy.held:
			continue
		var data: Dictionary = balance["enemies"][enemy.type]
		enemy.dist += data["speed"] * DT
		enemy.pos = map.pos_at(enemy.dist)
		if enemy.dist >= map.road_length - EPS:
			enemies.erase(enemy)
			queue.append({"target": "gate", "id": 0, "amount": float(data["gate_damage"]), "physical": false})
			emit_event("breach", {"id": enemy.id, "enemy_type": enemy.type, "pos": enemy.pos})


func _queue_melee(queue: Array[Dictionary]) -> void:
	var hero_data: Dictionary = balance["hero"]
	hero.attack_cd = maxf(0.0, hero.attack_cd - DT)
	if hero.alive and not hero.moving and not hero.held_ids.is_empty() and hero.attack_cd <= EPS:
		var target: int = hero.held_ids[0]
		queue.append({"target": "enemy", "id": target, "amount": float(hero_data["damage"]), "physical": true})
		hero.attack_cd = hero_data["attack_interval"]
		emit_event("hero_attack", {"target_id": target})
	for enemy in enemies:
		enemy.attack_cd = maxf(0.0, enemy.attack_cd - DT)
		if enemy.held and enemy.attack_cd <= EPS:
			var data: Dictionary = balance["enemies"][enemy.type]
			var amount: float = data["dps"] * data["attack_interval"]
			queue.append({"target": "hero", "id": 0, "amount": amount, "physical": true})
			enemy.attack_cd = data["attack_interval"]


func _apply_damage(item: Dictionary) -> void:
	var amount: float = item["amount"]
	match item["target"]:
		"enemy":
			var enemy: Enemy = find_enemy(item["id"])
			if enemy == null:
				return
			var armor: int = balance["enemies"][enemy.type]["armor"]
			if item["physical"] and armor > 0:
				amount = maxf(1.0, amount - armor)
			enemy.hp -= amount
			emit_event("enemy_hit", {"id": enemy.id, "amount": amount})
		"hero":
			if not hero.alive:
				return
			hero.hp = maxf(0.0, hero.hp - amount)
			hero.quiet_ticks = 0
			hero.regen_active = false
			emit_event("hero_hit", {"amount": amount, "hp": hero.hp})
		"gate":
			gate_hp = maxi(0, gate_hp - roundi(amount))
			emit_event("gate_hit", {"amount": amount, "gate_hp": gate_hp})


func _settle_deaths() -> void:
	for enemy: Enemy in enemies.duplicate():
		if enemy.hp > EPS:
			continue
		var data: Dictionary = balance["enemies"][enemy.type]
		enemies.erase(enemy)
		hero.held_ids.erase(enemy.id)
		gold += data["gold"]
		mission_xp += data["xp"]
		kills += 1
		emit_event("enemy_killed", {
			"id": enemy.id, "enemy_type": enemy.type, "pos": enemy.pos,
			"gold": data["gold"], "xp": data["xp"],
		})
	if hero.alive and hero.hp <= EPS:
		hero.alive = false
		hero.regen_active = false
		hero.moving = false
		hero.path.clear()
		_release_all()
		emit_event("hero_died", {"pos": hero.pos})
		tower_system.on_hero_died(self)


func _spawns_left() -> int:
	var count: int = spawn_queue.size()
	for i in range(wave_index + 1, balance["waves"].size()):
		var wave: Dictionary = balance["waves"][i]
		count += wave["pattern"].size() * wave["repeats"]
	return count


func _check_outcome() -> void:
	var result: String = Outcome.evaluate(gate_hp, hero.alive, _spawns_left(), enemies.size())
	if result == "":
		return
	phase = "finished"
	prep_left = 0.0
	outcome = {
		"attempt_id": attempt_id,
		"result": result,
		"hero_alive": hero.alive,
		"mission_xp": mission_xp,
		"awarded_xp": Outcome.awarded_xp(result, hero.alive, mission_xp),
		"zero_reason": Outcome.zero_reason(result, hero.alive),
		"gate_hp": gate_hp,
		"duration": time,
		"kills": kills,
	}
	emit_event("finished", {"result": result})


func _check_wave_end() -> void:
	if phase != "wave" or not spawn_queue.is_empty() or not enemies.is_empty():
		return
	emit_event("wave_cleared", {"wave_index": wave_index})
	phase = "prep"
	prep_left = balance["prep_time"]
