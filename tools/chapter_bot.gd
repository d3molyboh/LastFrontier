# Бот миссий главы: план покупок и поведение героев. Без SceneTree: действует только
# командами sim (build, upgrade, link, move_hero, use_ability, start_wave).
# Тактика (--hero) задаёт стража; стрелок и инженер играют одинаково при любой.
# Заставы (--barriers): первая после двух башен, вторая после четырёх, сразу до II.
# Случайности нет: одинаковые входы дают одинаковый бой.
extends RefCounted

const BattleSim = preload("res://sim/battle_sim.gd")

const PLANS: Array[String] = ["crossbow", "ballista", "catapult", "mixed", "wide", "tall"]
const GUARDS: Array[String] = ["idle", "hold", "mobile", "guard", "link"]
# Шагов между решениями: 0.5 с.
const DECISION_STEPS: int = 15
const MAX_STEPS: int = 30 * 60 * 30
const EPS: float = 0.000001
const RETREAT_HP: float = 0.35
const REJOIN_HP: float = 0.65
# Ниже этого из отхода не выходят даже ради прорыва.
const LAST_HP: float = 0.2
# Враг, которому до ворот меньше стольких секунд, — срочная угроза.
const URGENT_TIME: float = 6.0
const WIDE_LIMIT: int = 16
# Враг вне дороги ближе этого — стрелок и инженер отходят.
const SHY_RADIUS: float = 2.0

var plan: String
var guard: String
var barriers: bool = false
# Семейство башни: выбранная ветка V.
var branches: Dictionary = {}

var spent: int = 0
var earned: int = 0
var max_level: int = 0
# Волна первой покупки V; 0 — не куплен.
var v_wave: int = 0

var _steps: int = 0
var _goal := Vector2i(-1, -1)
var _retreating: bool = false
var _target_id: int = -1
# id героя → клетка последнего приказа (стрелок и инженер).
var _orders: Dictionary = {}
var _archer_post := Vector2i(-1, -1)
var _post_towers: int = -1


func _init(balance: Dictionary, p_plan: String, p_guard: String,
		p_branches: Array = []) -> void:
	plan = p_plan
	guard = p_guard
	for family: String in balance["towers"]:
		var names: Array = balance["towers"][family]["branches"].keys()
		# У заставы веток нет.
		if names.is_empty():
			continue
		branches[family] = names[0]
		for name: String in p_branches:
			if name in names:
				branches[family] = name


# Бой целиком; пустой словарь — не закончился.
static func run(balance: Dictionary, config: Dictionary) -> Dictionary:
	var sim := BattleSim.new(balance, int(config.get("level", 1)), "chapter_runs",
			config["mission"], config.get("items", []))
	var bot: RefCounted = new(balance, config["plan"], config["hero"], config.get("branches", []))
	bot.barriers = config.get("barriers", false)
	for i in range(MAX_STEPS):
		bot.tick(sim)
		sim.step()
		for event: Dictionary in sim.drain_events():
			if event["type"] == "enemy_killed":
				bot.earned += int(event["gold"])
		if sim.phase == "finished":
			var towers: Array = sim.towers.map(func(t: RefCounted) -> Array:
				return [t.cell.x, t.cell.y, t.type, t.level, t.branch])
			return {
				"result": sim.outcome["result"], "gate_hp": sim.gate_hp,
				"hero_alive": sim.hero.alive, "hero_hp": ceili(sim.hero.hp),
				"towers_lost": sim.towers_lost, "gold_left": sim.gold, "spent": bot.spent,
				"earned": bot.earned, "start_gold": int(sim.mission["start_gold"]),
				"max_level": bot.max_level, "v_wave": bot.v_wave,
				"duration": snappedf(sim.time, 0.001), "wave": sim.wave_index + 1,
				"kills": sim.kills, "towers": towers,
			}
	return {}


# Вызывать перед каждым sim.step().
func tick(sim: BattleSim) -> void:
	if sim.phase == "finished":
		return
	# Перед первой волной время стоит: покупаем всё доступное и начинаем.
	if sim.phase == "ready":
		while _shop(sim):
			pass
		_command_hero(sim)
		_command_others(sim)
		sim.start_wave()
		return
	_steps += 1
	if _steps % DECISION_STEPS != 0:
		return
	_shop(sim)
	_command_hero(sim)
	_command_others(sim)


# --- Покупки ---


# Одна покупка по плану; false — копим или покупать нечего.
func _shop(sim: BattleSim) -> bool:
	var next: Dictionary = _barrier_purchase(sim) if barriers else {}
	if next.is_empty():
		next = _next_purchase(sim)
	if next.is_empty():
		return false
	var gold: int = sim.gold
	if next.has("type"):
		var road: bool = sim.tower_system.on_road(sim, next["type"])
		var cell: Vector2i = _barrier_cell(sim, next["type"]) if road \
				else _best_cell(sim, next["type"])
		if cell.x < 0 or not sim.build(cell, next["type"])["ok"]:
			return false
		if not road:
			max_level = maxi(max_level, 1)
	else:
		var tower: RefCounted = sim.find_tower(next["up"])
		var branch: String = branches[tower.type] if tower.level == 4 else ""
		if not sim.upgrade(tower.id, branch)["ok"]:
			return false
		if not sim.tower_system.on_road(sim, tower.type):
			max_level = maxi(max_level, tower.level)
		if tower.level == 5 and v_wave == 0:
			v_wave = sim.wave_index + 1
	spent += gold - sim.gold
	return true


# Застава вне плана: {} — очередь плана башен.
func _barrier_purchase(sim: BattleSim) -> Dictionary:
	var towers: int = _towers(sim).size()
	for type: String in sim.mission.get("road_towers", []):
		for tower: RefCounted in sim.towers:
			if tower.type == type and tower.level < 2 and sim.next_cost(tower) >= 0:
				return {"up": tower.id}
		var built: int = sim.tower_system.count(sim, type)
		if built < int(sim.balance["towers"][type]["max_count"]) and towers >= 2 * built + 2 \
				and _barrier_cell(sim, type).x >= 0:
			return {"type": type}
	return {}


# Клетка дороги под наибольшим числом башен; дальше от другой заставы и ближе к воротам.
func _barrier_cell(sim: BattleSim, type: String) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score: float = -INF
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			if sim.tower_system.place_reason(sim, cell, type) != "":
				continue
			var from := Vector2(cell)
			var score: float = float(_cover(sim, cell))
			for lane in range(sim.map.lane_count()):
				var at: float = sim.map.cell_dist(cell, lane)
				if at >= 0.0:
					score += 0.5 + 0.3 * at / sim.map.lane_length(lane)
			for tower: RefCounted in sim.towers:
				if tower.type == type and from.distance_to(Vector2(tower.cell)) < 3.0:
					score -= 2.0
			if score > best_score + EPS:
				best = cell
				best_score = score
	return best


# Башни без дорожных построек.
func _towers(sim: BattleSim) -> Array:
	return sim.towers.filter(func(t: RefCounted) -> bool:
		return not sim.tower_system.on_road(sim, t.type))


# {"type": семейство} — постройка, {"up": id} — улучшение, {} — нечего.
func _next_purchase(sim: BattleSim) -> Dictionary:
	match plan:
		"wide":
			return _plan_wide(sim)
		"tall":
			return _plan_tall(sim)
		"mixed":
			return _plan_grow(sim, ["crossbow", "ballista", "catapult"], 3)
	return _plan_grow(sim, [plan], 2)


# base башен до III, ещё одна до III, затем по одной до V; после всех V — снова.
func _plan_grow(sim: BattleSim, types: Array, base: int) -> Dictionary:
	var towers: Array = _towers(sim)
	var count: int = towers.size()
	if count < base:
		return _build(sim, types, count)
	var low: RefCounted = _lowest(sim, 3)
	if low != null:
		return {"up": low.id}
	if count < base + 1:
		return _build(sim, types, count)
	for tower: RefCounted in towers:
		if sim.next_cost(tower) >= 0:
			return {"up": tower.id}
	return _build(sim, types, count)


# Много башен: пока есть две первого уровня, одна улучшается до II.
func _plan_wide(sim: BattleSim) -> Dictionary:
	var types: Array = ["crossbow", "ballista", "crossbow", "catapult"]
	var towers: Array = _towers(sim)
	var count: int = towers.size()
	var fresh: Array = towers.filter(func(t: RefCounted) -> bool: return t.level == 1)
	if count < WIDE_LIMIT and (count < 3 or fresh.size() < 2):
		return _build(sim, types, count)
	var low: RefCounted = _lowest(sim, 2)
	if low == null:
		low = _lowest(sim, 4)
	return {} if low == null else {"up": low.id}


# Баллиста до III, катапульта, затем обе по очереди до V; после — следующая.
func _plan_tall(sim: BattleSim) -> Dictionary:
	var types: Array = ["ballista", "catapult"]
	var towers: Array = _towers(sim)
	var count: int = towers.size()
	if count == 0:
		return _build(sim, types, 0)
	if count == 1 and towers[0].level < 3 and sim.next_cost(towers[0]) >= 0:
		return {"up": towers[0].id}
	if count < 2:
		return _build(sim, types, count)
	for tower: RefCounted in towers:
		if sim.next_cost(tower) >= 0:
			return {"up": tower.id}
	return _build(sim, types, count)


func _build(sim: BattleSim, types: Array, count: int) -> Dictionary:
	var type: String = types[count % types.size()]
	if not type in sim.mission["towers"]:
		type = sim.mission["towers"][0]
	return {"type": type}


# Самая низкая (затем ранняя) башня ниже уровня limit.
func _lowest(sim: BattleSim, limit: int) -> RefCounted:
	var best: RefCounted = null
	for tower: RefCounted in _towers(sim):
		if tower.level < limit and sim.next_cost(tower) >= 0 \
				and (best == null or tower.level < best.level):
			best = tower
	return best


# Свободная клетка с наибольшей длиной дорог в радиусе: общий участок считается по обеим
# линиям, линии ближайшей волны весят вдвое больше, слияние и повороты дают прибавку.
func _best_cell(sim: BattleSim, type: String) -> Vector2i:
	var reach: float = sim.balance["towers"][type]["levels"][0]["range"]
	var coming: Array = sim.lane_warnings().map(func(w: Dictionary) -> int: return w["lane"])
	for enemy: RefCounted in sim.enemies:
		coming.append(enemy.lane)
	var samples: Array = []
	for lane in range(sim.map.lane_count()):
		var weight: float = 0.5 if lane in coming else 0.25
		var dist: float = 0.25
		while dist < sim.map.lane_length(lane):
			samples.append([sim.map.pos_at(dist, lane), weight])
			dist += 0.5
	var marks: Array = [[Vector2(_merge_cell(sim)), 1.5]]
	for road: Array in sim.map.roads:
		for i in range(1, road.size() - 1):
			marks.append([Vector2(road[i]), 0.4])
	var best := Vector2i(-1, -1)
	var best_score: float = 0.0
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			if sim.map.cell_class(cell) != "free" or _tower_at(sim, cell) != null:
				continue
			var from := Vector2(cell)
			var score: float = 0.0
			for sample: Array in samples + marks:
				if from.distance_to(sample[0]) <= reach:
					score += sample[1]
			if score > best_score + EPS:
				best = cell
				best_score = score
	return best


func _tower_at(sim: BattleSim, cell: Vector2i) -> RefCounted:
	for tower: RefCounted in sim.towers:
		if tower.cell == cell:
			return tower
	return null


# --- Страж ---


func _command_hero(sim: BattleSim) -> void:
	if not sim.hero.alive:
		return
	var hp: float = sim.hero.hp / sim.hero.max_hp
	if _retreating and hp >= REJOIN_HP:
		_retreating = false
	elif not _retreating and hp < RETREAT_HP:
		_retreating = true
	_use_abilities(sim, hp)
	var urgent: RefCounted = _nearest_threat(sim, URGENT_TIME)
	if _retreating:
		if urgent != null and hp > LAST_HP:
			_intercept(sim, urgent)
		else:
			_go(sim, _retreat_cell(sim))
		_link_here(sim)
		return
	match guard:
		"idle":
			_go(sim, _merge_cell(sim))
		"hold":
			_go(sim, _gate_post(sim))
		"mobile":
			_mobile(sim)
		"guard":
			_guard_sappers(sim)
		"link":
			_link_strongest(sim, urgent)
			return
	_link_here(sim)


func _mobile(sim: BattleSim) -> void:
	# Приказ отпускает удерживаемых: занятый страж не уходит.
	if not sim.hero.held_ids.is_empty():
		return
	var threat: RefCounted = _nearest_threat(sim, INF)
	var previous: RefCounted = sim.find_enemy(_target_id)
	# Цель меняется, только если новая заметно срочнее.
	if previous != null and threat != null and not previous.held and _on_road(previous) \
			and _threat_time(sim, threat) > _threat_time(sim, previous) * 0.6:
		threat = previous
	if threat == null:
		_target_id = -1
		_go(sim, _forward_post(sim))
		return
	_target_id = threat.id
	_intercept(sim, threat)


func _guard_sappers(sim: BattleSim) -> void:
	for id in sim.hero.held_ids:
		var held: RefCounted = sim.find_enemy(id)
		if held != null and _is_sapper(sim, held):
			return
	var best: RefCounted = null
	var best_score: float = INF
	for enemy: RefCounted in sim.enemies:
		if not _is_sapper(sim, enemy) or enemy.held:
			continue
		# Сначала те, кто уже ломает башню или идёт к ней.
		var score: float = _path_length(sim, Vector2i(enemy.pos.round()))
		if enemy.mode == "road" or enemy.mode == "return":
			score += 100.0
		if score < best_score:
			best = enemy
			best_score = score
	if best != null:
		_intercept(sim, best)
	else:
		_mobile(sim)


func _link_strongest(sim: BattleSim, urgent: RefCounted) -> void:
	if not sim.hero.held_ids.is_empty():
		_link_here(sim)
		return
	if urgent != null:
		_intercept(sim, urgent)
		_link_here(sim)
		return
	var tower: RefCounted = _strongest(sim, _towers(sim))
	var ram: RefCounted = _ram(sim)
	if ram != null:
		var reaching: Array = _towers(sim).filter(func(t: RefCounted) -> bool:
			return ram.pos.distance_to(Vector2(t.cell)) <= float(sim.tower_stats(t)["range"]))
		var ballistas: Array = reaching.filter(func(t: RefCounted) -> bool:
			return t.type == "ballista")
		if not reaching.is_empty():
			tower = _strongest(sim, reaching if ballistas.is_empty() else ballistas)
	if tower == null:
		_go(sim, _merge_cell(sim))
		return
	# Клетка дороги в радиусе связи: страж заодно держит врагов.
	var cell: Vector2i = _road_cell_near(sim, tower)
	if cell.x >= 0:
		_go(sim, cell)
		if not sim.hero.moving and sim.link_target_id != tower.id:
			sim.link(tower.id)
	elif sim.link_target_id != tower.id:
		if sim.link(tower.id)["ok"]:
			_goal = Vector2i(-1, -1)


# Ближе всего к воротам из клеток дороги в радиусе связи; (-1, -1), если нет.
func _road_cell_near(sim: BattleSim, tower: RefCounted) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_left: float = INF
	for lane in range(sim.map.lane_count()):
		for dist in range(int(sim.map.lane_length(lane))):
			var cell := Vector2i(sim.map.pos_at(dist, lane).round())
			var left: float = sim.map.lane_length(lane) - dist
			if left >= 1.0 and left < best_left \
					and Vector2(cell).distance_to(Vector2(tower.cell)) <= float(sim.stats["link_radius"]):
				best = cell
				best_left = left
	return best


# Выше уровень, затем дороже семейство, затем раньше построена.
func _strongest(sim: BattleSim, towers: Array) -> RefCounted:
	var best: RefCounted = null
	var best_score: int = -1
	for tower: RefCounted in towers:
		var score: int = tower.level * 1000 \
				+ int(sim.balance["towers"][tower.type]["levels"][0]["cost"])
		if score > best_score:
			best = tower
			best_score = score
	return best


# Связь без движения: только если страж уже стоит в радиусе.
func _link_here(sim: BattleSim) -> void:
	if sim.hero.moving or sim.link_active:
		return
	var near: Array = _towers(sim).filter(func(t: RefCounted) -> bool:
		return sim.hero.pos.distance_to(Vector2(t.cell)) <= float(sim.stats["link_radius"]) + EPS)
	var tower: RefCounted = _strongest(sim, near)
	if tower != null:
		sim.link(tower.id)


func _use_abilities(sim: BattleSim, hp: float) -> void:
	var incoming: float = 0.0
	var reach: float = float(sim.stats["melee_radius"]) + 0.05
	for enemy: RefCounted in sim.enemies:
		if enemy.held_by == 0 or (enemy.mode == "taunt" and enemy.pos.distance_to(sim.hero.pos) <= reach):
			incoming += float(sim.balance["enemies"][enemy.type]["dps"])
	if sim.abilities.has("smoke") and hp < 0.25 and incoming > 0.0:
		if sim.use_ability("smoke")["ok"]:
			return
	if sim.abilities.has("shield") and (incoming >= 12.0 or (incoming > 0.0 and hp < 0.6)):
		sim.use_ability("shield")
	if not sim.abilities.has("taunt") or _retreating or hp < 0.45:
		return
	var radius: float = sim.balance["abilities"]["taunt"]["radius"]
	var passing: int = 0
	var needed: bool = false
	for enemy: RefCounted in sim.enemies:
		if enemy.held or _is_ram(sim, enemy) or enemy.pos.distance_to(sim.hero.pos) > radius:
			continue
		if enemy.mode == "attack_tower" or enemy.mode == "hunt":
			needed = true
		elif _threat_time(sim, enemy) <= 4.0:
			needed = true
		passing += 1
	if needed or (passing >= 3 and sim.hero.held_ids.size() >= int(sim.stats["max_held"])):
		sim.use_ability("taunt")


# Из клеток впереди врага, куда страж успевает, — где больше башен, затем раньше по пути.
func _intercept(sim: BattleSim, enemy: RefCounted) -> void:
	if enemy.mode != "road":
		_go(sim, Vector2i(enemy.pos.round()))
		return
	# Уже в ближнем бою с клетки, где стоит или куда идёт: не дёргаться.
	if _goal.x >= 0 and Vector2(_goal).distance_to(enemy.pos) <= float(sim.stats["melee_radius"]):
		return
	var speed: float = sim.balance["enemies"][enemy.type]["speed"]
	var hero_speed: float = sim.stats["speed"]
	var best := Vector2i(-1, -1)
	var best_cover: int = -1
	var dist: float = enemy.dist
	while dist < sim.map.lane_length(enemy.lane) - 0.5:
		var cell := Vector2i(sim.map.pos_at(dist, enemy.lane).round())
		var cover: int = _cover(sim, cell)
		if cover > best_cover \
				and _path_length(sim, cell) / hero_speed <= (dist - enemy.dist) / speed + 0.3:
			best = cell
			best_cover = cover
		dist += 1.0
	_go(sim, best if best.x >= 0 else _gate_post(sim))


func _cover(sim: BattleSim, cell: Vector2i) -> int:
	var count: int = 0
	for tower: RefCounted in _towers(sim):
		if Vector2(cell).distance_to(Vector2(tower.cell)) <= float(sim.tower_stats(tower)["range"]):
			count += 1
	return count


func _is_sapper(sim: BattleSim, enemy: RefCounted) -> bool:
	return sim.balance["enemies"][enemy.type].has("hunt_range")


func _is_ram(sim: BattleSim, enemy: RefCounted) -> bool:
	return sim.balance["enemies"][enemy.type].get("unstoppable", false)


func _ram(sim: BattleSim) -> RefCounted:
	for enemy: RefCounted in sim.enemies:
		if _is_ram(sim, enemy):
			return enemy
	return null


func _on_road(enemy: RefCounted) -> bool:
	return enemy.mode == "road" or enemy.mode == "return"


# Секунды до ворот; бегун считается срочнее.
func _threat_time(sim: BattleSim, enemy: RefCounted) -> float:
	var left: float = sim.map.lane_length(enemy.lane) - enemy.dist
	var result: float = left / float(sim.balance["enemies"][enemy.type]["speed"])
	return result * 0.7 if enemy.type == "runner" else result


func _nearest_threat(sim: BattleSim, limit: float) -> RefCounted:
	var best: RefCounted = null
	var best_time: float = limit
	for enemy: RefCounted in sim.enemies:
		if enemy.held or _is_ram(sim, enemy) or not _on_road(enemy):
			continue
		var time: float = _threat_time(sim, enemy)
		if time < best_time:
			best = enemy
			best_time = time
	return best


# Первая по пути линии 0 точка, общая со всеми остальными линиями.
func _merge_cell(sim: BattleSim) -> Vector2i:
	var length: float = sim.map.lane_length(0)
	var dist: float = 0.0
	while dist < length:
		var pos: Vector2 = sim.map.pos_at(dist, 0)
		var shared: bool = sim.map.lane_count() > 1
		for lane in range(1, sim.map.lane_count()):
			var other: Vector2 = sim.map.nearest_on_lane(pos, lane)["pos"]
			shared = shared and other.distance_to(pos) < 0.01
		if shared:
			return Vector2i(pos.round())
		dist += 0.5
	return Vector2i(sim.map.pos_at(length * 0.5, 0).round())


func _gate_post(sim: BattleSim) -> Vector2i:
	return Vector2i(sim.map.pos_at(sim.map.lane_length(0) - 1.0, 0).round())


# Пост без угроз: на линии ближайшей волны под огнём башен, недалеко от слияния.
func _forward_post(sim: BattleSim) -> Vector2i:
	var warnings: Array[Dictionary] = sim.lane_warnings()
	if warnings.is_empty():
		return _merge_cell(sim)
	var lane: int = warnings[0]["lane"]
	var soonest: float = warnings[0]["in"]
	for warning in warnings:
		if warning["in"] < soonest:
			lane = warning["lane"]
			soonest = warning["in"]
	var best: Vector2i = _merge_cell(sim)
	var best_cover: int = 0
	var length: float = sim.map.lane_length(lane)
	for left in range(2, 9):
		var cell := Vector2i(sim.map.pos_at(length - left, lane).round())
		var cover: int = _cover(sim, cell)
		if cover > best_cover:
			best = cell
			best_cover = cover
	return best


# Приказ только при смене цели: каждый приказ отпускает удерживаемых.
func _go(sim: BattleSim, cell: Vector2i) -> void:
	var there: bool = not sim.hero.moving and sim.hero.pos.distance_to(Vector2(cell)) < 0.001
	var heading: bool = sim.hero.moving and _goal == cell
	if there:
		_goal = cell
	elif not heading and sim.move_hero(cell)["ok"]:
		_goal = cell


func _path_length(sim: BattleSim, cell: Vector2i) -> float:
	var path: Array[Vector2] = sim.map.hero_path(sim.hero.pos, cell)
	return INF if path.is_empty() else sim.map.path_length(sim.hero.pos, path)


# Ближайшая клетка вне досягаемости с дороги, по возможности со связью.
func _retreat_cell(sim: BattleSim) -> Vector2i:
	if _goal.x >= 0 and _is_safe(sim, _goal):
		return _goal
	var best: Vector2i = sim.map.hero_start
	var best_score: float = INF
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			if not _is_safe(sim, cell):
				continue
			var score: float = _path_length(sim, cell) + 100.0
			for tower: RefCounted in sim.towers:
				if Vector2(cell).distance_to(Vector2(tower.cell)) <= float(sim.stats["link_radius"]):
					score -= 100.0
					break
			if score < best_score - EPS:
				best = cell
				best_score = score
	return best


func _is_safe(sim: BattleSim, cell: Vector2i) -> bool:
	if not sim.map.is_walkable(cell):
		return false
	for lane in range(sim.map.lane_count()):
		var closest: Vector2 = sim.map.nearest_on_lane(Vector2(cell), lane)["pos"]
		if closest.distance_to(Vector2(cell)) <= float(sim.stats["melee_radius"]) + EPS:
			return false
	return true


# --- Стрелок и инженер ---


func _command_others(sim: BattleSim) -> void:
	for hero: RefCounted in sim.heroes:
		if hero.id == 0 or not hero.alive:
			continue
		if hero.type == "archer":
			_use_volley(sim, hero)
		else:
			_use_repair(sim, hero)
		var threats: Array = _close_threats(sim, hero)
		if not threats.is_empty():
			_order(sim, hero, _escape_cell(sim, hero, threats))
		elif hero.type == "archer":
			_order(sim, hero, _post_of_archer(sim))
		else:
			_order(sim, hero, _workplace(sim, hero))


# Приказ только при смене цели.
func _order(sim: BattleSim, hero: RefCounted, cell: Vector2i) -> void:
	if not hero.moving and hero.pos.distance_to(Vector2(cell)) < 0.001:
		return
	if hero.moving and _orders.get(hero.id) == cell:
		return
	if sim.move_hero(cell, hero.id)["ok"]:
		_orders[hero.id] = cell


# Удерживаемые и сошедшие с дороги поблизости.
func _close_threats(sim: BattleSim, hero: RefCounted) -> Array:
	return sim.enemies.filter(func(e: RefCounted) -> bool:
		if _is_ram(sim, e):
			return false
		if e.held_by == hero.id:
			return true
		return e.mode != "road" and e.pos.distance_to(hero.pos) <= SHY_RADIUS)


# Безопасная клетка в нескольких шагах, самая далёкая от угроз.
func _escape_cell(sim: BattleSim, hero: RefCounted, threats: Array) -> Vector2i:
	var best := Vector2i(hero.pos.round())
	var best_score: float = -INF
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			var away: float = Vector2(cell).distance_to(hero.pos)
			if away > 4.0 or not _is_safe(sim, cell):
				continue
			var near: float = INF
			for enemy: RefCounted in threats:
				near = minf(near, enemy.pos.distance_to(Vector2(cell)))
			var score: float = minf(near, 4.0) - away * 0.3
			if score > best_score + EPS:
				best = cell
				best_score = score
	return best


# Где в дальности лука больше дороги и слияние, а рядом башни. Меняется с новой башней.
func _post_of_archer(sim: BattleSim) -> Vector2i:
	if _post_towers == sim.towers.size():
		return _archer_post
	_post_towers = sim.towers.size()
	var reach: float = sim.balance["heroes"]["archer"]["shot"]["range"]
	var merge := Vector2(_merge_cell(sim))
	var samples: Array[Vector2] = []
	for lane in range(sim.map.lane_count()):
		var dist: float = 0.25
		while dist < sim.map.lane_length(lane):
			samples.append(sim.map.pos_at(dist, lane))
			dist += 0.5
	var best_score: float = -INF
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			var from := Vector2(cell)
			if not _is_safe(sim, cell) or _tower_at(sim, cell) != null:
				continue
			var score: float = 6.0 if from.distance_to(merge) <= reach else 0.0
			score -= from.distance_to(merge)
			for sample in samples:
				if from.distance_to(sample) <= reach:
					score += 0.5
			for tower: RefCounted in sim.towers:
				if from.distance_to(Vector2(tower.cell)) <= 2.0:
					score += 1.0
			if score > best_score + EPS:
				_archer_post = cell
				best_score = score
	return _archer_post


# Залп по толпе, по тем, кто у ворот, или по сапёру у башни.
func _use_volley(sim: BattleSim, hero: RefCounted) -> void:
	if not sim.abilities.has("volley") or sim.abilities["volley"]["cooldown"] > 0.0:
		return
	var data: Dictionary = sim.balance["abilities"]["volley"]
	for enemy: RefCounted in sim.enemies:
		if enemy.pos.distance_to(hero.pos) > float(data["range"]):
			continue
		var count: int = 0
		for other: RefCounted in sim.enemies:
			if other.pos.distance_to(enemy.pos) <= float(data["radius"]):
				count += 1
		if count >= 3 or enemy.mode == "attack_tower" or _threat_time(sim, enemy) <= 4.0:
			sim.use_ability("volley")
			return


# Клетка в радиусе ремонта самой битой башни; без повреждений — возле большинства башен.
func _workplace(sim: BattleSim, hero: RefCounted) -> Vector2i:
	var radius: float = sim.balance["heroes"]["engineer"]["repair"]["radius"]
	var worst: RefCounted = null
	for tower: RefCounted in sim.towers:
		if tower.hp < tower.max_hp \
				and (worst == null or tower.hp / tower.max_hp < worst.hp / worst.max_hp):
			worst = tower
	var best := Vector2i(hero.pos.round())
	var best_score: float = -INF
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			var from := Vector2(cell)
			if not _is_safe(sim, cell) \
					or (worst != null and from.distance_to(Vector2(worst.cell)) > radius):
				continue
			var score: float = -from.distance_to(hero.pos) * 0.1
			for tower: RefCounted in sim.towers:
				if from.distance_to(Vector2(tower.cell)) <= radius:
					score += 1.0 if tower.hp >= tower.max_hp else 3.0
			if score > best_score + EPS:
				best = cell
				best_score = score
	return best


# Разовый ремонт: когда заряд уходит почти целиком или башня вот-вот падёт.
func _use_repair(sim: BattleSim, hero: RefCounted) -> void:
	if not sim.abilities.has("repair") or sim.abilities["repair"]["cooldown"] > 0.0:
		return
	var data: Dictionary = sim.balance["abilities"]["repair"]
	var useful: float = 0.0
	var dying: bool = false
	for tower: RefCounted in sim.towers:
		if hero.pos.distance_to(Vector2(tower.cell)) > float(data["radius"]):
			continue
		useful += minf(float(data["amount"]), tower.max_hp - tower.hp)
		dying = dying or tower.hp < tower.max_hp * 0.35
	if dying or useful >= float(data["amount"]):
		sim.use_ability("repair")
