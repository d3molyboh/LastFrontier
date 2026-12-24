# Изометрия 2:1: клетки sim/ ↔ экран. Центр клетки (x, y) — Vector2(x, y).
extends RefCounted

const TILE := Vector2(92.0, 46.0)

var zoom: float = 1.0
var origin := Vector2.ZERO


# Вписывает поле cols × rows в area; headroom — запас над верхним углом под фигуры.
func layout(area: Rect2, cols: int, rows: int, headroom: float = 34.0, footroom: float = 6.0) -> void:
	var half: Vector2 = TILE * 0.5
	var width: float = (cols + rows) * half.x
	var height: float = (cols + rows) * half.y + headroom + footroom
	zoom = minf(area.size.x / width, area.size.y / height)
	var top_left: Vector2 = area.position + (area.size - Vector2(width, height) * zoom) * 0.5
	# Левый угол поля — клетка (-0.5, rows - 0.5), верхний — (-0.5, -0.5).
	origin = top_left + Vector2(rows * half.x, half.y + headroom) * zoom


func to_screen(cell: Vector2, lift: float = 0.0) -> Vector2:
	return origin + Vector2((cell.x - cell.y) * TILE.x * 0.5,
		(cell.x + cell.y) * TILE.y * 0.5 - lift) * zoom


func to_cell(screen: Vector2) -> Vector2:
	var local: Vector2 = (screen - origin) / zoom
	var a: float = local.x / (TILE.x * 0.5)
	var b: float = local.y / (TILE.y * 0.5)
	return Vector2((a + b) * 0.5, (b - a) * 0.5)


func cell_at(screen: Vector2) -> Vector2i:
	return Vector2i(to_cell(screen).round())


# Ромб клетки; half — половина стороны в клетках.
func diamond(cell: Vector2, half: float = 0.5, lift: float = 0.0) -> PackedVector2Array:
	return PackedVector2Array([
		to_screen(cell + Vector2(-half, -half), lift),
		to_screen(cell + Vector2(half, -half), lift),
		to_screen(cell + Vector2(half, half), lift),
		to_screen(cell + Vector2(-half, half), lift),
	])


# Круг радиуса radius клеток на земле (на экране — эллипс).
func ring(center: Vector2, radius: float, segments: int = 48) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(segments + 1):
		points.append(to_screen(center + Vector2.from_angle(TAU * i / segments) * radius))
	return points
