extends RefCounted

const BattleMap = preload("res://sim/battle_map.gd")
const TowerSystem = preload("res://sim/tower_system.gd")
const Outcome = preload("res://sim/outcome.gd")
const Progression = preload("res://sim/progression.gd")
const Units = preload("res://sim/units.gd")
const EnemyAi = preload("res://sim/enemy_ai.gd")
const Abilities = preload("res://sim/abilities.gd")

const DT: float = 1.0 / 30.0
const EPS: float = 0.000001


const Hero = Units.Hero  # gdlint: ignore=constant-name
const Enemy = Units.Enemy  # gdlint: ignore=constant-name


var balance: Dictionary
var attempt_id: String
var mission_id: String
# Словарь миссии из баланса.
var mission: Dictionary
var items: Array[String] = []
# Параметры стража с учётом предметов (тот же словарь, что hero.stats).
var stats: Dictionary
# Горящие зоны катапульт.
var zones: Array[Dictionary] = []
# Имя способности: {"left", "cooldown"} в секундах и "hero" — id владельца.
var abilities: Dictionary = {}
var towers_lost: int = 0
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
# Герои миссии; первый — всегда страж, он же hero.
var heroes: Array[Hero] = []
var hero: Hero
var enemies: Array[Enemy] = []
var towers: Array = []
var link_target_id: int = -1
var link_active: bool = false
var outcome: Dictionary = {}
# Оставшиеся появления текущей волны: {"time": float, "type": String, "lane": int}.
var spawn_queue: Array[Dictionary] = []
# Урон от команд (залп), ждущий очереди ближайшего шага.
var pending: Array[Dictionary] = []

var _events: Array[Dictionary] = []
var _next_enemy_id: int = 1
var _wave_ticks: int = 0
var _battle_ticks: int = 0


func _init(p_balance: Dictionary, hero_level: int, p_attempt_id: String,
		p_mission_id: String = "gates", p_items: Array = []) -> void:
	balance = p_balance
	attempt_id = p_attempt_id
	mission_id = p_mission_id
	mission = balance["missions"][mission_id]
	items.assign(p_items)
	stats = Abilities.build_stats(balance, items)
	abilities = Abilities.available(balance, mission, items)
	map = BattleMap.new(mission["map"])
	tower_system = TowerSystem.new()
	gold = mission["start_gold"]
	gate_max_hp = mission["gate_hp"]
	gate_hp = gate_max_hp
	for type: String in mission.get("heroes", ["guardian"]):
		var added := Hero.new()
		added.id = heroes.size()
		added.type = type
		added.stats = stats if added.id == 0 else Abilities.hero_stats(balance, type)
		added.max_hp = Progression.hero_max_hp(balance, hero_level, type)
		added.hp = added.max_hp
		added.regen = Progression.hero_regen(balance, hero_level, type)
		added.pos = Vector2(map.hero_starts[mini(heroes.size(), map.hero_starts.size() - 1)])
		heroes.append(added)
	hero = heroes[0]


# Появления волны по времени; при равенстве — в порядке групп.
static func build_schedule(wave: Dictionary) -> Array[Dictionary]:
	var groups: Array = wave.get("groups", [wave])
	var found: Array[Dictionary] = []
	for group_data: Dictionary in groups:
		var pattern: Array = group_data["pattern"]
		var interval: float = group_data["interval"]
		var group_interval: Variant = group_data["group_interval"]
		var start: float = group_data.get("at", 0.0)
		var lane: int = group_data.get("lane", 0)
		for group in range(group_data["repeats"]):
			for i in range(pattern.size()):
				var at: float
				if group_interval == null:
					at = (group * pattern.size() + i) * interval
				else:
					at = group * float(group_interval) + i * interval
				found.append({"time": start + at, "type": pattern[i], "lane": lane, "order": found.size()})
	if groups.size() > 1:
		found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a["time"] < b["time"] if a["time"] != b["time"] else a["order"] < b["order"])
	for spawn in found:
		spawn.erase("order")
	return found


# Откуда ждать врагов: {"lane", "in", "types"}.
func lane_warnings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var schedule: Array[Dictionary] = spawn_queue
	# Время до появления = time + shift.
	var shift: float = -_wave_ticks * DT
	var limit: float = balance["warn_time"]
	if phase == "ready" or phase == "prep":
		if wave_index + 1 >= mission["waves"].size():
			return result
		schedule = build_schedule(mission["waves"][wave_index + 1])
		shift = prep_left if phase == "prep" else 0.0
		limit = INF
	elif phase != "wave":
		return result
	for lane in range(map.lane_count()):
		if phase == "wave" and enemies.any(func(e: Enemy) -> bool: return e.lane == lane):
			continue
		var first: float = INF
		var types: Array[String] = []
		for spawn in schedule:
			if spawn["lane"] != lane:
				continue
			first = minf(first, maxf(0.0, spawn["time"] + shift))
			if not spawn["type"] in types:
				types.append(spawn["type"])
		if not types.is_empty() and first <= limit + EPS:
			result.append({"lane": lane, "in": first, "types": types})
	return result


func step() -> void:
	if paused or phase == "finished":
		return
	_update_wave_timers()
	_move_heroes_step()
	_update_holding()
	tower_system.update_link(self)
	_regen_hero()
	Abilities.repair_step(self, DT)
	var queue: Array[Dictionary] = []
	queue.append_array(pending)
	pending.clear()
	EnemyAi.move_all(self, DT, queue)
	_queue_melee(queue)
	Abilities.queue_hero_shot(self, DT, queue)
	Abilities.queue_bow_shots(self, DT, queue)
	tower_system.queue_zones(self, DT, queue)
	tower_system.queue_shots(self, DT, queue)
	if phase != "ready":
		_battle_ticks += 1
		time = _battle_ticks * DT
	apply_queue(queue)
	# После урона: щит и дым действуют ровно свою длительность.
	Abilities.tick(self, DT)
	EnemyAi.tick_stun(self, DT)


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
	if phase == "wave" or wave_index + 1 >= mission["waves"].size():
		return _fail("not_ready")
	wave_index += 1
	spawn_queue = build_schedule(mission["waves"][wave_index])
	_wave_ticks = 0
	prep_left = 0.0
	phase = "wave"
	emit_event("wave_started", {"wave_index": wave_index})
	return _ok()


func set_paused(value: bool) -> Dictionary:
	paused = value
	return _ok()


func move_hero(cell: Vector2i, hero_id: int = 0) -> Dictionary:
	if phase == "finished":
		return _fail("finished")
	if not heroes[hero_id].alive:
		return _fail("hero_dead")
	if not map.in_bounds(cell):
		return _fail("out_of_bounds")
	if not map.is_walkable(cell):
		return _fail("wall")
	if not set_hero_path(cell, hero_id):
		return _fail("unreachable")
	# Связь — только у стража.
	if hero_id == 0:
		tower_system.on_hero_order(self, cell)
	return _ok()


# Движение без сброса связи: нужно и самой связи.
func set_hero_path(cell: Vector2i, hero_id: int = 0) -> bool:
	var mover: Hero = heroes[hero_id]
	var path: Array[Vector2] = map.hero_path(mover.pos, cell)
	if path.is_empty():
		return false
	mover.path = path
	mover.moving = true
	release_all(hero_id)
	return true


func can_build(cell: Vector2i, type: String = "crossbow") -> Dictionary:
	return tower_system.can_build(self, cell, type)


func build(cell: Vector2i, type: String = "crossbow") -> Dictionary:
	return tower_system.build(self, cell, type)


func can_upgrade(tower_id: int, branch: String = "") -> Dictionary:
	return tower_system.can_upgrade(self, tower_id, branch)


func upgrade(tower_id: int, branch: String = "") -> Dictionary:
	return tower_system.upgrade(self, tower_id, branch)


func tower_stats(tower: TowerSystem.Tower) -> Dictionary:
	return tower_system.tower_stats(self, tower)


func next_cost(tower: TowerSystem.Tower) -> int:
	return tower_system.next_cost(self, tower)


func use_ability(name: String) -> Dictionary:
	return Abilities.use(self, name)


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


func find_tower(id: int) -> TowerSystem.Tower:
	return tower_system.find(self, id)


func spawn_enemy(type: String, dist: float = 0.0, lane: int = 0) -> Enemy:
	var enemy := Enemy.new()
	enemy.id = _next_enemy_id
	_next_enemy_id += 1
	enemy.type = type
	enemy.max_hp = balance["enemies"][type]["hp"]
	enemy.hp = enemy.max_hp
	enemy.lane = lane
	enemy.dist = dist
	enemy.pos = map.pos_at(dist, lane)
	enemies.append(enemy)
	emit_event("spawn", {"id": enemy.id, "enemy_type": type, "lane": lane})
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
		var spawn: Dictionary = spawn_queue.pop_front()
		spawn_enemy(spawn["type"], 0.0, spawn["lane"])
	_wave_ticks += 1


func _move_heroes_step() -> void:
	for mover in heroes:
		if not mover.alive or not mover.moving:
			continue
		var budget: float = mover.stats["speed"] * DT
		while budget > EPS and not mover.path.is_empty():
			var target: Vector2 = mover.path[0]
			var distance: float = mover.pos.distance_to(target)
			if distance <= budget + EPS:
				mover.pos = target
				mover.path.remove_at(0)
				budget -= distance
			else:
				mover.pos = mover.pos.move_toward(target, budget)
				budget = 0.0
		mover.moving = not mover.path.is_empty()


# Идущие и павшие (страж — и в дыму) отпускают всех, затем по порядку id берут свободных.
func _update_holding() -> void:
	var holding: Array[Hero] = []
	for holder in heroes:
		if not holder.alive or holder.moving \
				or (holder.id == 0 and Abilities.active(self, "smoke")):
			release_all(holder.id)
		else:
			holding.append(holder)
	for holder in holding:
		_hold(holder)


func _hold(holder: Hero) -> void:
	var radius: float = holder.stats["melee_radius"]
	var candidates: Array[Enemy] = []
	for enemy in enemies:
		if not enemy.held and not EnemyAi.unstoppable(self, enemy) \
				and enemy.pos.distance_to(holder.pos) <= radius + EPS:
			candidates.append(enemy)
	candidates.sort_custom(func(a: Enemy, b: Enemy) -> bool:
		var left_a: float = EnemyAi.remaining(self, a)
		var left_b: float = EnemyAi.remaining(self, b)
		return left_a < left_b if left_a != left_b else a.id < b.id)
	for enemy in candidates:
		if holder.held_ids.size() >= holder.stats["max_held"]:
			break
		enemy.held_by = holder.id
		# Замах только при первом захвате: иначе частыми приказами можно не получать урон.
		if not enemy.was_held:
			enemy.was_held = true
			enemy.attack_cd = balance["hold_windup"]
		holder.held_ids.append(enemy.id)


func release_all(hero_id: int = 0) -> void:
	for id in heroes[hero_id].held_ids:
		var enemy: Enemy = find_enemy(id)
		if enemy != null:
			enemy.held_by = -1
	heroes[hero_id].held_ids.clear()


# До очереди урона: гибель по-прежнему решает весь урон шага.
func _regen_hero() -> void:
	for healed in heroes:
		healed.quiet_ticks += 1
		healed.regen_active = false
		if not healed.alive or not healed.held_ids.is_empty():
			continue
		if healed.quiet_ticks * DT < float(balance["hero"]["regen_delay"]) - EPS:
			continue
		if healed.hp >= healed.max_hp:
			continue
		healed.hp = minf(healed.max_hp, healed.hp + healed.regen * DT)
		# Накопленная погрешность не должна оставлять «почти полный» запас.
		if healed.max_hp - healed.hp <= EPS:
			healed.hp = healed.max_hp
		healed.regen_active = healed.hp < healed.max_hp


func _queue_melee(queue: Array[Dictionary]) -> void:
	for fighter in heroes:
		fighter.attack_cd = maxf(0.0, fighter.attack_cd - DT)
		if fighter.alive and not fighter.moving and not fighter.held_ids.is_empty() \
				and fighter.attack_cd <= EPS:
			var target: int = fighter.held_ids[0]
			var damage: float = fighter.stats["damage"]
			queue.append({"target": "enemy", "id": target, "amount": damage, "physical": true})
			fighter.attack_cd = fighter.stats["attack_interval"]
			emit_event("hero_attack", {"hero_id": fighter.id, "target_id": target})
	EnemyAi.queue_attacks(self, DT, queue)


func _apply_damage(item: Dictionary) -> void:
	var amount: float = item["amount"]
	match item["target"]:
		"enemy":
			var enemy: Enemy = find_enemy(item["id"])
			if enemy == null:
				return
			var armor: float = EnemyAi.armor(self, enemy) * float(item.get("armor_factor", 1.0))
			if item["physical"] and armor > 0:
				amount = maxf(1.0, amount - armor)
			enemy.hp -= amount
			if item.has("slow"):
				_slow(enemy, item["slow"])
			emit_event("enemy_hit", {"id": enemy.id, "amount": amount})
		"hero":
			var victim: Hero = heroes[item["id"]]
			# Дым и щит прикрывают только стража.
			if not victim.alive or (victim.id == 0 and Abilities.active(self, "smoke")):
				return
			amount *= float(victim.stats["damage_taken"])
			if victim.id == 0 and Abilities.active(self, "shield"):
				amount *= float(balance["abilities"]["shield"]["damage_factor"])
			victim.hp = maxf(0.0, victim.hp - amount)
			victim.quiet_ticks = 0
			victim.regen_active = false
			emit_event("hero_hit", {"hero_id": victim.id, "amount": amount, "hp": victim.hp})
		"tower":
			var tower: TowerSystem.Tower = find_tower(item["id"])
			if tower == null:
				return
			tower.hp = maxf(0.0, tower.hp - amount)
			emit_event("tower_hit", {"tower_id": tower.id, "amount": amount, "hp": tower.hp})
		"gate":
			gate_hp = maxi(0, gate_hp - roundi(amount))
			emit_event("gate_hit", {"amount": amount, "gate_hp": gate_hp})


# Сильнейшее замедление и самый долгий срок: порядок очереди не важен.
func _slow(enemy: Enemy, slow: Dictionary) -> void:
	var factor: float = slow["factor"]
	enemy.slow_factor = minf(enemy.slow_factor, factor) if enemy.slow_left > EPS else factor
	enemy.slow_left = maxf(enemy.slow_left, slow["time"])


func _settle_deaths() -> void:
	for enemy: Enemy in enemies.duplicate():
		if enemy.hp > EPS:
			continue
		var data: Dictionary = balance["enemies"][enemy.type]
		enemies.erase(enemy)
		for holder in heroes:
			holder.held_ids.erase(enemy.id)
		gold += data["gold"]
		mission_xp += data["xp"]
		kills += 1
		emit_event("enemy_killed", {
			"id": enemy.id, "enemy_type": enemy.type, "pos": enemy.pos,
			"gold": data["gold"], "xp": data["xp"],
		})
	# Вторая фаза — тоже после всей очереди: броня не меняется посреди шага.
	for enemy: Enemy in enemies:
		var data: Dictionary = balance["enemies"][enemy.type]
		if enemy.phase == 1 and data.has("phase2") \
				and enemy.hp <= float(data["phase2"]["at"]) * enemy.max_hp + EPS:
			enemy.phase = 2
			emit_event("ram_phase", {"id": enemy.id})
	tower_system.settle(self)
	for fallen in heroes:
		if fallen.alive and fallen.hp <= EPS:
			_fall(fallen)


func _fall(fallen: Hero) -> void:
	fallen.alive = false
	fallen.regen_active = false
	fallen.moving = false
	fallen.path.clear()
	release_all(fallen.id)
	emit_event("hero_died", {"hero_id": fallen.id, "pos": fallen.pos})
	for state: Dictionary in abilities.values():
		if state["hero"] == fallen.id:
			state["left"] = 0.0
	if fallen.id == 0:
		tower_system.on_hero_died(self)
		Abilities.end_taunts(self)


func fallen_heroes() -> Array[String]:
	var result: Array[String] = []
	for each in heroes:
		if not each.alive:
			result.append(each.type)
	return result


func _spawns_left() -> int:
	var count: int = spawn_queue.size()
	for i in range(wave_index + 1, mission["waves"].size()):
		# Без расписания: счёт нужен на каждом шаге.
		var wave: Dictionary = mission["waves"][i]
		for group: Dictionary in wave.get("groups", [wave]):
			count += group["pattern"].size() * group["repeats"]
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
		"mission_id": mission_id,
		"node": mission["node"],
		"items": items.duplicate(),
		"towers_lost": towers_lost,
		"goal_met": Outcome.goal_met(mission["goal"], result, gate_hp, towers_lost),
		"gate_max_hp": gate_max_hp,
		"fallen": fallen_heroes(),
	}
	emit_event("finished", {"result": result})


func _check_wave_end() -> void:
	if phase != "wave" or not spawn_queue.is_empty() or not enemies.is_empty():
		return
	emit_event("wave_cleared", {"wave_index": wave_index})
	phase = "prep"
	prep_left = mission["prep_time"]
