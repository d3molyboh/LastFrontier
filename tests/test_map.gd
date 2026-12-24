extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleMap = preload("res://sim/battle_map.gd")

var map: BattleMap = BattleMap.new(Balance.load_balance()["missions"]["gates"]["map"])


func test_road_length() -> void:
	assert_near(map.road_length, 22.0)
	assert_eq(map.pos_at(4.0), Vector2(4, 2))
	assert_eq(map.pos_at(20.0), Vector2(4, 6))
	assert_eq(map.pos_at(22.0), Vector2(2, 6))


func test_cell_classes() -> void:
	assert_eq(map.cell_class(Vector2i(0, 2)), "road")
	assert_eq(map.cell_class(Vector2i(10, 4)), "road")
	assert_eq(map.cell_class(Vector2i(2, 6)), "gate")
	assert_eq(map.cell_class(Vector2i(2, 5)), "wall")
	assert_eq(map.cell_class(Vector2i(4, 4)), "shortcut")
	assert_eq(map.cell_class(Vector2i(5, 4)), "free")
	assert_eq(map.cell_class(Vector2i(13, 0)), "out_of_bounds")


func test_shortcut_path() -> void:
	var path: Array[Vector2] = map.hero_path(Vector2(4, 2), Vector2i(4, 6))
	assert_eq(path.back(), Vector2(4, 6))
	assert_near(_length(Vector2(4, 2), path), 4.0)


func test_yard_entered_through_gate() -> void:
	var path: Array[Vector2] = map.hero_path(Vector2(4, 4), Vector2i(0, 7))
	assert_true(path.has(Vector2(2, 6)), str(path))
	assert_true(map.hero_path(Vector2(4, 4), Vector2i(2, 5)).is_empty())


func _length(from: Vector2, path: Array[Vector2]) -> float:
	var total: float = 0.0
	for point in path:
		total += from.distance_to(point)
		from = point
	return total
