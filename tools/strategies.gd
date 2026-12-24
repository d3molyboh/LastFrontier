# Тактики и расстановки для прогонов. Без SceneTree: действует только командами sim.
# Использование: вызывать tick(sim) перед каждым sim.step().
extends RefCounted

const DECISION_INTERVAL: float = 0.3
const EPS: float = 0.000001
const RETREAT_HP: float = 0.35
const RETURN_HP: float = 0.15
# После отхода восстановившийся страж снова встаёт на пост.
const REJOIN_HP: float = 0.7
const HOLD_CELL := Vector2i(3, 6)
const IDLE_CELL := Vector2i(0, 6)
const YARD_CELL := Vector2i(0, 6)

const STRATEGIES: Array[String] = ["stand", "mobile", "hold", "idle"]

# Vector2i — постройка, int — улучшение башни с этим номером (по порядку постройки).
const LAYOUTS: Dictionary = {
	"corner": [Vector2i(9, 3), 1, Vector2i(9, 5), 2, Vector2i(8, 4), 3],
	"middle": [Vector2i(5, 3), 1, Vector2i(5, 5), 2, Vector2i(6, 4), 3],
	"gate": [Vector2i(3, 5), 1, Vector2i(3, 7), 2, Vector2i(4, 7), 3],
	"split": [Vector2i(9, 4), Vector2i(5, 5), 1, 2, Vector2i(3, 5), 3],
}
# Общие запасные клетки: каждая строится и сразу улучшается; занятые пропускаются.
const RESERVE: Array[Vector2i] = [
	Vector2i(9, 3), Vector2i(5, 5), Vector2i(3, 5), Vector2i(9, 5), Vector2i(5, 3),
	Vector2i(8, 4), Vector2i(6, 4), Vector2i(3, 7),
]

var strategy: String
var layout: String

var _next_decision: float = 0.0
var _goal := Vector2i(-1, -1)
var _state: String = "up"


func _init(p_strategy: String, p_layout: String) -> void:
	strategy = p_strategy
	layout = p_layout


func tick(sim: RefCounted) -> void:
	if sim.phase == "finished" or sim.time + EPS < _next_decision:
		return
	_next_decision = sim.time + DECISION_INTERVAL
	_shop(sim)
	if not sim.hero.alive:
		return
	match strategy:
		"stand":
			_stand(sim)
		"mobile":
			_mobile(sim)
		"hold":
			_go(sim, HOLD_CELL)
		"idle":
			_go(sim, IDLE_CELL)


# Покупает по порядку всё, на что хватает золота.
# Расстановки составлены для gates: на других картах негодные клетки пропускаются.
func _shop(sim: RefCounted) -> void:
	for item: Variant in LAYOUTS[layout]:
		if item is Vector2i:
			if not _try_build(sim, item):
				return
		elif int(item) <= sim.towers.size():
			var tower: RefCounted = sim.towers[int(item) - 1]
			if tower.level < 2 and not sim.upgrade(tower.id)["ok"]:
				return
	for cell in RESERVE:
		if not _try_build(sim, cell):
			return
		var tower: RefCounted = _tower_at(sim, cell)
		if tower != null and tower.level < 2 and not sim.upgrade(tower.id)["ok"]:
			return


# false — не хватает золота: дальше по списку не идём.
func _try_build(sim: RefCounted, cell: Vector2i) -> bool:
	return _tower_at(sim, cell) != null or sim.build(cell)["reason"] != "no_gold"


func _stand(sim: RefCounted) -> void:
	if sim.towers.is_empty():
		return
	var tower: RefCounted = sim.towers[0]
	var cell: Vector2i = _nearest_road_cell(sim, tower.cell)
	_go(sim, cell)
	if not sim.hero.moving and sim.link_target_id != tower.id:
		sim.link(tower.id)


func _mobile(sim: RefCounted) -> void:
	var hp: float = sim.hero.hp / sim.hero.max_hp
	var busy: bool = not sim.hero.held_ids.is_empty()
	if _state == "return":
		if hp <= RETURN_HP or _leaker(sim) == null:
			_state = "retreat"
		else:
			if not busy:
				_go(sim, _intercept_cell(sim, _leaker(sim)))
			_link_here(sim)
			return
	if _state == "retreat" and hp >= REJOIN_HP:
		_state = "up"
	if _state != "retreat" and hp < RETREAT_HP:
		_state = "retreat"
	if _state == "retreat":
		var leaker: RefCounted = _leaker(sim)
		if leaker != null and hp > RETURN_HP:
			_state = "return"
			_go(sim, _intercept_cell(sim, leaker))
		else:
			_go(sim, _retreat_cell(sim))
		_link_here(sim)
		return
	# Если верх не простреливается, страж сразу встречает врагов внизу.
	var lower: Vector2i = _post(sim, 6, HOLD_CELL)
	var upper: Vector2i = _post(sim, 2, lower)
	if not busy:
		var upper_dist: float = _road_dist(sim, upper)
		var lower_dist: float = _road_dist(sim, lower)
		var coming: bool = false
		var passed: bool = false
		for enemy: RefCounted in sim.enemies:
			if enemy.dist <= upper_dist + 0.5:
				coming = true
			elif enemy.dist <= lower_dist + 0.5:
				passed = true
		if _state == "up" and passed and not coming:
			_state = "down"
		elif _state == "down" and not passed:
			_state = "up"
		_go(sim, upper if _state == "up" else lower)
	_link_here(sim)


# Приказ отдаётся только при смене цели: каждый приказ отпускает удерживаемых.
func _go(sim: RefCounted, cell: Vector2i) -> void:
	var there: bool = not sim.hero.moving and sim.hero.pos.distance_to(Vector2(cell)) < 0.001
	var heading: bool = sim.hero.moving and _goal == cell
	if there or heading:
		return
	if sim.move_hero(cell)["ok"]:
		_goal = cell


# Связь без движения: только если страж уже стоит в радиусе башни.
func _link_here(sim: RefCounted) -> void:
	if sim.hero.moving or sim.link_active:
		return
	var radius: float = sim.stats["link_radius"]
	for tower: RefCounted in sim.towers:
		if sim.hero.pos.distance_to(Vector2(tower.cell)) <= radius + EPS:
			sim.link(tower.id)
			return


func _tower_at(sim: RefCounted, cell: Vector2i) -> RefCounted:
	for tower: RefCounted in sim.towers:
		if tower.cell == cell:
			return tower
	return null


# Ближайшая к клетке клетка дороги; при равенстве — та, что раньше по пути.
func _nearest_road_cell(sim: RefCounted, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance: float = INF
	for step in range(int(sim.map.road_length)):
		var cell := Vector2i(sim.map.pos_at(step).round())
		var distance: float = Vector2(cell).distance_to(Vector2(from))
		if distance < best_distance - EPS:
			best = cell
			best_distance = distance
	return best


# Пройденный по дороге путь до клетки дороги.
func _road_dist(sim: RefCounted, cell: Vector2i) -> float:
	for step in range(int(sim.map.road_length) + 1):
		if Vector2i(sim.map.pos_at(step).round()) == cell:
			return float(step)
	return 0.0


# Клетка дороги на горизонтальном участке row под огнём башен: сначала со связью,
# затем где больше башен, затем ближе к башне, затем раньше по пути.
func _post(sim: RefCounted, row: int, fallback: Vector2i) -> Vector2i:
	var link_radius: float = sim.stats["link_radius"]
	var best: Vector2i = fallback
	var best_score: float = 0.0
	for step in range(int(sim.map.road_length)):
		var cell := Vector2i(sim.map.pos_at(step).round())
		if cell.y != row:
			continue
		var linked: int = 0
		var cover: int = 0
		var nearest: float = INF
		for tower: RefCounted in sim.towers:
			var distance: float = Vector2(cell).distance_to(Vector2(tower.cell))
			if distance <= float(sim.tower_stats(tower)["range"]):
				cover += 1
				nearest = minf(nearest, distance)
				if distance <= link_radius + EPS:
					linked = 1
		if cover == 0:
			continue
		var score: float = linked * 1000.0 + cover * 100.0 - nearest
		if best == fallback or score > best_score + EPS:
			best = cell
			best_score = score
	return best


func _path_length(sim: RefCounted, cell: Vector2i) -> float:
	var path: Array[Vector2] = sim.map.hero_path(sim.hero.pos, cell)
	if path.is_empty():
		return INF
	var length: float = 0.0
	var previous: Vector2 = sim.hero.pos
	for point in path:
		length += previous.distance_to(point)
		previous = point
	return length


# Клетка, где стража никто не достанет и есть связь с башней; иначе двор.
func _retreat_cell(sim: RefCounted) -> Vector2i:
	if sim.hero.moving and _goal.x >= 0 and _is_safe(sim, _goal):
		return _goal
	var best: Vector2i = YARD_CELL
	var best_length: float = INF
	var radius: float = sim.stats["link_radius"]
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			if not _is_safe(sim, cell):
				continue
			for tower: RefCounted in sim.towers:
				if tower.cell != cell and Vector2(cell).distance_to(Vector2(tower.cell)) <= radius + EPS:
					var length: float = _path_length(sim, cell)
					if length < best_length - EPS:
						best = cell
						best_length = length
	return best


# Дальше радиуса ближнего боя от всей дороги.
func _is_safe(sim: RefCounted, cell: Vector2i) -> bool:
	if not sim.map.is_walkable(cell):
		return false
	for lane in range(sim.map.lane_count()):
		var closest: Vector2 = sim.map.nearest_on_lane(Vector2(cell), lane)["pos"]
		if closest.distance_to(Vector2(cell)) <= float(sim.stats["melee_radius"]) + EPS:
			return false
	return true


# Грубая оценка: первый враг, которого башни не добьют до ворот (без стража и связи).
# Башни обслуживают врагов по очереди, начиная с ближнего к воротам.
func _leaker(sim: RefCounted) -> RefCounted:
	var order: Array = sim.enemies.duplicate()
	order.sort_custom(func(a: RefCounted, b: RefCounted) -> bool:
		var left_a: float = sim.map.lane_length(a.lane) - a.dist
		var left_b: float = sim.map.lane_length(b.lane) - b.dist
		return left_a < left_b if left_a != left_b else a.id < b.id)
	var busy: Dictionary = {}
	for enemy: RefCounted in order:
		var data: Dictionary = sim.balance["enemies"][enemy.type]
		var speed: float = data["speed"]
		var left: float = enemy.hp
		var t: float = 0.0
		var dist: float = enemy.dist
		while left > EPS and dist < sim.map.lane_length(enemy.lane):
			var pos: Vector2 = sim.map.pos_at(dist, enemy.lane)
			for tower: RefCounted in sim.towers:
				var level: Dictionary = sim.tower_stats(tower)
				if busy.get(tower.id, 0.0) > t or pos.distance_to(Vector2(tower.cell)) > float(level["range"]):
					continue
				var dps: float = maxf(1.0, level["damage"] - data["armor"]) * level["rate"]
				left -= dps * 0.2
				busy[tower.id] = t + 0.2
			t += 0.2
			dist += speed * 0.2
		if left > EPS:
			return enemy
	return null


# Клетка дороги впереди врага, куда страж успеет: где больше башен, затем раньше по пути.
func _intercept_cell(sim: RefCounted, enemy: RefCounted) -> Vector2i:
	var speed: float = sim.balance["enemies"][enemy.type]["speed"]
	var hero_speed: float = sim.stats["speed"]
	var best: Vector2i = HOLD_CELL
	var best_cover: int = -1
	for step in range(ceili(enemy.dist), int(sim.map.lane_length(enemy.lane))):
		var cell := Vector2i(sim.map.pos_at(step, enemy.lane).round())
		if _path_length(sim, cell) / hero_speed > (step - enemy.dist) / speed:
			continue
		var cover: int = 0
		for tower: RefCounted in sim.towers:
			var reach: float = sim.tower_stats(tower)["range"]
			if Vector2(cell).distance_to(Vector2(tower.cell)) <= reach:
				cover += 1
		if cover > best_cover:
			best = cell
			best_cover = cover
	# Уже идущий к подходящей клетке не разворачивается на каждом решении.
	if sim.hero.moving and _goal.x >= 0 and sim.map.cell_class(_goal) == "road" \
			and _road_dist(sim, _goal) > enemy.dist:
		return _goal
	return best
