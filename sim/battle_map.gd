extends RefCounted

var width: int
var height: int
var gate: Vector2i
var hero_start: Vector2i
var road_points: Array[Vector2i] = []
var road_length: float = 0.0

var _road: Dictionary = {}
var _walls: Dictionary = {}
var _shortcut: Dictionary = {}
var _astar := AStarGrid2D.new()


func _init(data: Dictionary) -> void:
	width = data["width"]
	height = data["height"]
	gate = _cell(data["gate"])
	hero_start = _cell(data["hero_start"])
	for point: Array in data["road"]:
		road_points.append(_cell(point))
	for i in range(road_points.size() - 1):
		var from: Vector2i = road_points[i]
		var delta: Vector2i = road_points[i + 1] - from
		var steps: int = maxi(absi(delta.x), absi(delta.y))
		road_length += Vector2(delta).length()
		for s in range(steps + 1):
			_road[from + delta.sign() * s] = true
	for cell: Array in data["walls"]:
		_walls[_cell(cell)] = true
	for cell: Array in data["shortcut"]:
		_shortcut[_cell(cell)] = true
	_astar.region = Rect2i(0, 0, width, height)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for cell: Vector2i in _walls:
		_astar.set_point_solid(cell)


static func _cell(pair: Array) -> Vector2i:
	return Vector2i(pair[0], pair[1])


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


# "out_of_bounds", "gate", "wall", "road", "shortcut" или "free".
func cell_class(cell: Vector2i) -> String:
	if not in_bounds(cell):
		return "out_of_bounds"
	if cell == gate:
		return "gate"
	if _walls.has(cell):
		return "wall"
	if _road.has(cell):
		return "road"
	if _shortcut.has(cell):
		return "shortcut"
	return "free"


func is_walkable(cell: Vector2i) -> bool:
	return in_bounds(cell) and not _walls.has(cell)


func pos_at(dist: float) -> Vector2:
	var left: float = clampf(dist, 0.0, road_length)
	for i in range(road_points.size() - 1):
		var from := Vector2(road_points[i])
		var to := Vector2(road_points[i + 1])
		var length: float = from.distance_to(to)
		if left <= length:
			return from.move_toward(to, left)
		left -= length
	return Vector2(road_points[road_points.size() - 1])


# Точки пути стража от произвольной позиции до клетки; пусто, если дойти нельзя.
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
