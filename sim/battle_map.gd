extends RefCounted

var width: int
var height: int
var gate: Vector2i
# Места героев по порядку выхода; hero_start — место стража.
var hero_starts: Array[Vector2i] = []
var hero_start: Vector2i
# Дороги (линии); каждая заканчивается в воротах.
var roads: Array[Array] = []
var lane_names: Array[String] = []
# Двор за воротами, только для показа.
var yard: Rect2i
# Данные линии 0.
var road_points: Array[Vector2i] = []
var road_length: float = 0.0

var _lengths: Array[float] = []
var _road: Dictionary = {}
var _walls: Dictionary = {}
var _water: Dictionary = {}
var _shortcut: Dictionary = {}
var _astar := AStarGrid2D.new()


func _init(data: Dictionary) -> void:
	width = data["width"]
	height = data["height"]
	gate = _cell(data["gate"])
	for cell: Array in data["hero_starts"]:
		hero_starts.append(_cell(cell))
	hero_start = hero_starts[0]
	for road: Array in data["roads"]:
		var points: Array[Vector2i] = []
		for point: Array in road:
			points.append(_cell(point))
		var length: float = 0.0
		for i in range(points.size() - 1):
			var from: Vector2i = points[i]
			var delta: Vector2i = points[i + 1] - from
			var steps: int = maxi(absi(delta.x), absi(delta.y))
			length += Vector2(delta).length()
			for s in range(steps + 1):
				_road[from + delta.sign() * s] = true
		roads.append(points)
		_lengths.append(length)
	road_points.assign(roads[0])
	road_length = _lengths[0]
	lane_names.assign(data["lane_names"])
	var rect: Array = data["yard"]
	yard = Rect2i(rect[0], rect[1], rect[2], rect[3])
	for cell: Array in data["walls"]:
		_walls[_cell(cell)] = true
	for cell: Array in data["water"]:
		_water[_cell(cell)] = true
	for cell: Array in data["shortcut"]:
		_shortcut[_cell(cell)] = true
	_astar.region = Rect2i(0, 0, width, height)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for y in range(height):
		for x in range(width):
			if not is_walkable(Vector2i(x, y)):
				_astar.set_point_solid(Vector2i(x, y))


static func _cell(pair: Array) -> Vector2i:
	return Vector2i(pair[0], pair[1])


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


# "out_of_bounds", "gate", "wall", "road", "water", "shortcut" или "free".
# Дорога поверх реки — мост.
func cell_class(cell: Vector2i) -> String:
	if not in_bounds(cell):
		return "out_of_bounds"
	if cell == gate:
		return "gate"
	if _walls.has(cell):
		return "wall"
	if _road.has(cell):
		return "road"
	if _water.has(cell):
		return "water"
	if _shortcut.has(cell):
		return "shortcut"
	return "free"


func is_walkable(cell: Vector2i) -> bool:
	return in_bounds(cell) and not _walls.has(cell) and (not _water.has(cell) or _road.has(cell))


func lane_count() -> int:
	return roads.size()


func lane_length(lane: int) -> float:
	return _lengths[lane]


func pos_at(dist: float, lane: int = 0) -> Vector2:
	var points: Array = roads[lane]
	var left: float = clampf(dist, 0.0, _lengths[lane])
	for i in range(points.size() - 1):
		var from := Vector2(points[i])
		var to := Vector2(points[i + 1])
		var length: float = from.distance_to(to)
		if left <= length:
			return from.move_toward(to, left)
		left -= length
	return Vector2(points[points.size() - 1])


# Ближайшая к позиции точка линии: {"pos", "dist"}; при равенстве — раньше по пути.
func nearest_on_lane(from: Vector2, lane: int) -> Dictionary:
	var points: Array = roads[lane]
	var best := Vector2(points[0])
	var best_dist: float = 0.0
	var best_gap: float = INF
	var passed: float = 0.0
	for i in range(points.size() - 1):
		var a := Vector2(points[i])
		var b := Vector2(points[i + 1])
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(from, a, b)
		var gap: float = from.distance_to(closest)
		if gap < best_gap - 0.000001:
			best = closest
			best_dist = passed + a.distance_to(closest)
			best_gap = gap
		passed += a.distance_to(b)
	return {"pos": best, "dist": best_dist}


# Сколько пройти по линии до клетки дороги; -1, если клетка не на этой линии.
func cell_dist(cell: Vector2i, lane: int) -> float:
	var point: Dictionary = nearest_on_lane(Vector2(cell), lane)
	return point["dist"] if (point["pos"] as Vector2).distance_to(Vector2(cell)) < 0.001 else -1.0


# Точки пути стража (и идущих по клеткам врагов) от произвольной позиции до клетки;
# пусто, если дойти нельзя.
func hero_path(from: Vector2, cell: Vector2i) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if not is_walkable(cell):
		return result
	var start := Vector2i(from.round())
	for id: Vector2i in _astar.get_id_path(start, cell):
		result.append(Vector2(id))
	# Если страж уже на первом отрезке, не возвращаемся к центру клетки.
	if result.size() > 1:
		var on_segment: Vector2 = Geometry2D.get_closest_point_to_segment(from, result[0], result[1])
		if on_segment.distance_to(from) < 0.001:
			result.remove_at(0)
	return result


static func path_length(from: Vector2, path: Array[Vector2]) -> float:
	var length: float = 0.0
	for point in path:
		length += from.distance_to(point)
		from = point
	return length
