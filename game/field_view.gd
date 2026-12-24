# Земля, дорога, стены, ворота и подсветка клеток.
extends Node2D

const GRASS_A := Color("3d4a34")
const GRASS_B := Color("394531")
const YARD_A := Color("55525a")
const YARD_B := Color("4d4a53")
const ROAD := Color("c6a675")
const ROAD_EDGE := Color("3a2a1c")
const ARROW := Color("7a5a34")
const STONE_TOP := Color("8d93a3")
const STONE_LEFT := Color("565c6e")
const STONE_RIGHT := Color("6b7184")
const STONE_LINE := Color("2b2f3c")
const WALL_HEIGHT: float = 22.0
const GATE_HEIGHT: float = 62.0

var main: Node
var _state: String = ""


func setup(p_main: Node) -> void:
	main = p_main
	main.battle_restarted.connect(queue_redraw)


# Земля статична: перерисовка только при смене подсветки.
func _process(_delta: float) -> void:
	var state: String = str(main.ui_state)
	if state != _state:
		_state = state
		queue_redraw()


func _draw() -> void:
	if main == null or main.sim == null:
		return
	var map: RefCounted = main.sim.map
	var iso: RefCounted = main.iso
	draw_rect(get_viewport_rect(), Color("1d1b29"))
	_draw_soil(map, iso)
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			var kind: String = map.cell_class(cell)
			var even: bool = (x + y) % 2 == 0
			var color: Color = GRASS_A if even else GRASS_B
			if x <= 1 and y >= 5:
				color = YARD_A if even else YARD_B
			if kind == "road" or kind == "gate":
				color = ROAD
			draw_colored_polygon(iso.diamond(Vector2(cell)), color)
			if kind == "free" and not (x <= 1 and y >= 5) and (x * 7 + y * 13) % 5 == 0:
				var tuft: Vector2 = iso.to_screen(Vector2(x + 0.15, y - 0.1))
				for dx: float in [-4.0, 0.0, 4.0]:
					draw_line(tuft, tuft + Vector2(dx, -6.0) * iso.zoom, Color("56663f"), 1.5)
	_draw_road(map, iso)
	_draw_shortcut(map, iso)
	_draw_entrance(map, iso)
	_draw_highlights(map, iso)


func _draw_soil(map: RefCounted, iso: RefCounted) -> void:
	var w: float = map.width - 0.5
	var h: float = map.height - 0.5
	var drop := Vector2(0.0, 10.0 * iso.zoom)
	var left: Vector2 = iso.to_screen(Vector2(-0.5, h))
	var bottom: Vector2 = iso.to_screen(Vector2(w, h))
	var right: Vector2 = iso.to_screen(Vector2(w, -0.5))
	draw_colored_polygon(PackedVector2Array([left, bottom, bottom + drop, left + drop]), Color("2a2620"))
	draw_colored_polygon(PackedVector2Array([bottom, right, right + drop, bottom + drop]), Color("332d25"))


func _draw_road(map: RefCounted, iso: RefCounted) -> void:
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			if not _is_road(map, cell):
				continue
			var d: PackedVector2Array = iso.diamond(Vector2(cell))
			var sides: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
			for i in range(4):
				if not _is_road(map, cell + sides[i]):
					draw_line(d[i], d[(i + 1) % 4], ROAD_EDGE, 3.0 * iso.zoom, true)
	# Стрелки направления движения врагов.
	var dist: float = 1.5
	while dist < map.road_length - 1.0:
		var at: Vector2 = map.pos_at(dist)
		var dir: Vector2 = map.pos_at(dist - 0.2).direction_to(map.pos_at(dist + 0.2))
		var side := Vector2(-dir.y, dir.x)
		draw_polyline(PackedVector2Array([
			iso.to_screen(at - dir * 0.14 + side * 0.18),
			iso.to_screen(at + dir * 0.12),
			iso.to_screen(at - dir * 0.14 - side * 0.18),
		]), ARROW, 3.0 * iso.zoom, true)
		dist += 2.0


func _is_road(map: RefCounted, cell: Vector2i) -> bool:
	var kind: String = map.cell_class(cell)
	return kind == "road" or kind == "gate"


func _shortcut_cells(map: RefCounted) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(map.height):
		for x in range(map.width):
			if map.cell_class(Vector2i(x, y)) == "shortcut":
				cells.append(Vector2i(x, y))
	return cells


func _draw_shortcut(map: RefCounted, iso: RefCounted) -> void:
	var cells: Array[Vector2i] = _shortcut_cells(map)
	for cell: Vector2i in cells:
		draw_colored_polygon(iso.diamond(Vector2(cell), 0.42), Color(0.85, 0.82, 0.62, 0.16))
		var d: PackedVector2Array = iso.diamond(Vector2(cell), 0.42)
		for i in range(4):
			draw_dashed_line(d[i], d[(i + 1) % 4], Color("e6dcb0"), 2.0, 7.0 * iso.zoom)
	if cells.is_empty():
		return
	# Подпись под нижним концом прохода: там её не накрывают башни и стены.
	var anchor: Vector2 = iso.to_screen(Vector2(cells[cells.size() - 1])) + Vector2(16.0, 34.0) * iso.zoom
	_text(anchor, "Короткий проход", Color("e6dcb0"))


func _draw_entrance(map: RefCounted, iso: RefCounted) -> void:
	var start := Vector2(map.road_points[0])
	var dir: Vector2 = start.direction_to(Vector2(map.road_points[1]))
	var side := Vector2(-dir.y, dir.x)
	for offset: float in [-0.55, 0.55]:
		var foot: Vector2 = iso.to_screen(start - dir * 0.45 + side * offset)
		var top: Vector2 = foot + Vector2(0.0, -40.0) * iso.zoom
		draw_line(foot, top, Color("2a1d14"), 4.0 * iso.zoom)
		draw_colored_polygon(PackedVector2Array([
			top, top + Vector2(18.0, 6.0) * iso.zoom, top + Vector2(0.0, 14.0) * iso.zoom]),
			Color("b23a30"))
	# Левее флагов, выше стен.
	var flag: Vector2 = iso.to_screen(start - dir * 0.45 + side * 0.55)
	_text(flag + Vector2(-128.0 * iso.zoom, -22.0 * iso.zoom), "Вход врагов", Color("f0a08f"))


func _draw_highlights(map: RefCounted, iso: RefCounted) -> void:
	var selected: int = main.ui_state.get("selected_tower_id", -1)
	for tower: RefCounted in main.sim.towers:
		if tower.id != selected:
			continue
		var reach: float = main.balance["towers"]["crossbow"]["levels"][tower.level - 1]["range"]
		_draw_range(iso, Vector2(tower.cell), reach, Color("f2e9d8"))
		var d: PackedVector2Array = iso.diamond(Vector2(tower.cell), 0.48)
		d.append(d[0])
		draw_polyline(d, Color.WHITE, 3.0, true)
	var preview: Dictionary = main.ui_state.get("build_preview", {})
	if preview.is_empty():
		return
	var cell := Vector2(preview["cell"] as Vector2i)
	var ok: bool = preview["ok"]
	var color: Color = Color("8fe07a") if ok else Color("ff6a55")
	_draw_range(iso, cell, preview["range"], color)
	var outline: PackedVector2Array = iso.diamond(cell, 0.48)
	draw_colored_polygon(outline, Color(color, 0.3))
	outline.append(outline[0])
	if ok:
		draw_polyline(outline, color, 3.0, true)
	else:
		for i in range(4):
			draw_dashed_line(outline[i], outline[i + 1], color, 3.0, 8.0)


func _draw_range(iso: RefCounted, center: Vector2, radius: float, color: Color) -> void:
	var ring: PackedVector2Array = iso.ring(center, radius)
	draw_colored_polygon(ring.slice(0, ring.size() - 1), Color(color, 0.09))
	draw_polyline(ring, Color(0.0, 0.0, 0.0, 0.5), 5.0, true)
	draw_polyline(ring, color, 2.0, true)


func _text(at: Vector2, text: String, color: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 6, Color(0.05, 0.05, 0.08, 0.9))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, color)


# Высокие объекты рисуются вместе с фигурами по глубине x + y.
func depth_props() -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var map: RefCounted = main.sim.map
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			if map.cell_class(cell) == "wall":
				props.append({"depth": float(x + y), "draw": _draw_wall.bind(cell)})
	var gate := Vector2(map.gate)
	props.append({"depth": gate.x + gate.y - 0.45, "draw": _draw_post.bind(gate + Vector2(0.0, -0.5))})
	props.append({"depth": gate.x + gate.y + 0.1, "draw": _draw_gate_span.bind(gate)})
	props.append({"depth": gate.x + gate.y + 0.55, "draw": _draw_post.bind(gate + Vector2(0.0, 0.5))})
	return props


func _block(canvas: CanvasItem, center: Vector2, half: Vector2, height: float, base: float = 0.0) -> void:
	var iso: RefCounted = main.iso
	var a := center + Vector2(-half.x, half.y)
	var b := center + half
	var c := center + Vector2(half.x, -half.y)
	var d := center - half
	var top: float = base + height
	canvas.draw_colored_polygon(PackedVector2Array([iso.to_screen(a, base), iso.to_screen(b, base),
		iso.to_screen(b, top), iso.to_screen(a, top)]), STONE_LEFT)
	canvas.draw_colored_polygon(PackedVector2Array([iso.to_screen(b, base), iso.to_screen(c, base),
		iso.to_screen(c, top), iso.to_screen(b, top)]), STONE_RIGHT)
	var lid := PackedVector2Array([iso.to_screen(d, top), iso.to_screen(c, top),
		iso.to_screen(b, top), iso.to_screen(a, top)])
	canvas.draw_colored_polygon(lid, STONE_TOP)
	lid.append(lid[0])
	canvas.draw_polyline(lid, STONE_LINE, 1.5, true)
	canvas.draw_line(iso.to_screen(b, base), iso.to_screen(b, top), STONE_LINE, 1.5)
	canvas.draw_line(iso.to_screen(a, base), iso.to_screen(a, top), STONE_LINE, 1.5)
	canvas.draw_line(iso.to_screen(c, base), iso.to_screen(c, top), STONE_LINE, 1.5)


func _draw_wall(canvas: CanvasItem, cell: Vector2i) -> void:
	var center := Vector2(cell)
	# Стена идёт вдоль x (ряд y = 4) или вдоль y (колонна у ворот).
	var along_y: bool = cell.x == main.sim.map.gate.x and cell.y > 4
	var half: Vector2 = Vector2(0.3, 0.5) if along_y else Vector2(0.5, 0.3)
	_block(canvas, center, half, WALL_HEIGHT)
	_block(canvas, center, Vector2(0.14, 0.14), 8.0, WALL_HEIGHT)


func _draw_post(canvas: CanvasItem, at: Vector2) -> void:
	var iso: RefCounted = main.iso
	_block(canvas, at, Vector2(0.2, 0.14), GATE_HEIGHT + 8.0)
	var torch: Vector2 = iso.to_screen(at + Vector2(0.28, 0.0), 48.0)
	var flicker: float = 1.0 + 0.18 * sin(Time.get_ticks_msec() * 0.011 + at.y * 5.0)
	canvas.draw_circle(torch, 17.0 * iso.zoom * flicker, Color(1.0, 0.6, 0.2, 0.16))
	canvas.draw_line(torch + Vector2(0.0, 12.0) * iso.zoom, torch, Color("33210f"), 4.0 * iso.zoom)
	canvas.draw_colored_polygon(PackedVector2Array([
		torch + Vector2(-5.0, 1.0) * iso.zoom, torch + Vector2(0.0, -13.0 * flicker) * iso.zoom,
		torch + Vector2(5.0, 1.0) * iso.zoom]), Color("ff9a2e"))
	canvas.draw_circle(torch + Vector2(0.0, -2.0) * iso.zoom, 3.0 * iso.zoom, Color("ffe08a"))


# Арка с решёткой в плоскости x = gate.x; урон — трещины и провалы.
func _draw_gate_span(canvas: CanvasItem, gate: Vector2) -> void:
	var iso: RefCounted = main.iso
	var damage: float = 1.0 - float(main.sim.gate_hp) / float(main.sim.gate_max_hp)
	var point := func(t: float, lift: float) -> Vector2:
		return iso.to_screen(gate + Vector2(0.0, -0.4 + 0.8 * t), lift)
	for i in range(6):
		# Выбитые прутья: снизу обломки и сверху короткий обрубок.
		var broken: bool = (i == 2 and damage >= 0.3) or (i == 4 and damage >= 0.55) \
			or (i == 1 and damage >= 0.75) or (i == 3 and damage >= 0.95)
		var t: float = (i + 0.5) / 6.0
		var bottom: float = 30.0 + (i % 2) * 6.0 if broken else 0.0
		canvas.draw_line(point.call(t, bottom), point.call(t, GATE_HEIGHT - 8.0), Color("1c1a1f"), 4.0 * iso.zoom)
		if broken:
			canvas.draw_line(point.call(t, 0.0), point.call(t + 0.06, 9.0), Color("1c1a1f"), 4.0 * iso.zoom)
	for lift: float in [18.0, 36.0]:
		if damage >= 0.55 and lift < 30.0:
			canvas.draw_line(point.call(0.0, lift), point.call(0.3, lift - 6.0), Color("55463a"), 4.0 * iso.zoom)
			continue
		canvas.draw_line(point.call(0.0, lift), point.call(1.0, lift), Color("55463a"), 4.0 * iso.zoom)
	_block(canvas, gate, Vector2(0.16, 0.5), 14.0, GATE_HEIGHT - 8.0)
	if damage > 0.0:
		var cracks: Array = [
			[[0.3, 68.0], [0.38, 60.0], [0.32, 55.0]],
			[[0.72, 68.0], [0.64, 62.0], [0.7, 54.0]],
			[[0.5, 68.0], [0.54, 61.0], [0.46, 54.0]],
		]
		for i in range(clampi(ceili(damage * cracks.size()), 0, cracks.size())):
			var line := PackedVector2Array()
			for pair: Array in cracks[i]:
				line.append(point.call(pair[0], pair[1]) + Vector2(3.0, 0.0) * iso.zoom)
			canvas.draw_polyline(line, Color("0d0c10"), 2.5 * iso.zoom)
