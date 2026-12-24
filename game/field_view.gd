# Карта миссии, стены, ворота, мосты и подсветка клеток.
extends Node2D

const Sprites = preload("res://game/sprites.gd")

var main: Node
var sprites: Sprites
var _state: String = ""


func setup(p_main: Node) -> void:
	main = p_main
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprites = Sprites.new()
	main.battle_restarted.connect(_on_restart)


func _on_restart() -> void:
	sprites.load_mission(main.balance, main.sim.mission_id)
	queue_redraw()


# Земля статична: перерисовка только при смене подсветки.
func _process(_delta: float) -> void:
	var drag: Dictionary = main.ui_state["drag"]
	var state: String = str([main.ui_state["menu_cell"], main.ui_state["build_preview"],
		main.ui_state["selected_tower_id"], drag.get("cell"), drag.get("kind"), drag.get("hero"),
		drag.get("ok")])
	# Дальность выбранной башни растёт с улучшением.
	var tower: RefCounted = main.sim.find_tower(main.ui_state["selected_tower_id"])
	if tower != null:
		state += "%d%s" % [tower.level, tower.branch]
	if state != _state:
		_state = state
		queue_redraw()


func _draw() -> void:
	if main == null or main.sim == null:
		return
	var map: RefCounted = main.sim.map
	var iso: RefCounted = main.iso
	draw_rect(get_viewport_rect(), Color("1d2a1c"))
	sprites.draw(self, "maps/" + main.sim.mission_id, iso.to_screen(Vector2.ZERO), iso.zoom)
	_draw_shortcut(map, iso)
	_draw_entrance(map, iso)
	_draw_highlights(iso)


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
		var d: PackedVector2Array = iso.diamond(Vector2(cell), 0.42)
		for i in range(4):
			draw_dashed_line(d[i], d[(i + 1) % 4], Color(0.95, 0.9, 0.7, 0.45), 1.5,
				7.0 * iso.zoom)
	if cells.is_empty():
		return
	# Подпись под нижним концом прохода: там её не накрывают башни и стены.
	var anchor: Vector2 = iso.to_screen(Vector2(cells[cells.size() - 1])) \
		+ Vector2(16.0, 34.0) * iso.zoom
	_text(self, anchor, "Короткий проход", Color("e6dcb0"))


func _draw_entrance(map: RefCounted, iso: RefCounted) -> void:
	if map.lane_count() != 1:
		return
	var start: Vector2 = map.pos_at(0.0, 0)
	var dir: Vector2 = start.direction_to(map.pos_at(0.5, 0))
	var at: Vector2 = iso.to_screen(start - dir * 0.45 + Vector2(-dir.y, dir.x) * 0.55)
	_text(self, at + Vector2(72.0, -60.0) * iso.zoom, "Вход врагов", Color("f0a08f"))


# Имена линий над входами; рисует units_view поверх башен и фигур.
func draw_lane_names(canvas: CanvasItem) -> void:
	var map: RefCounted = main.sim.map
	if map.lane_count() < 2:
		return
	var font: Font = ThemeDB.fallback_font
	for lane in range(map.lane_count()):
		var start: Vector2 = map.pos_at(0.0, lane)
		var dir: Vector2 = start.direction_to(map.pos_at(0.5, lane))
		var width: float = font.get_string_size(map.lane_names[lane],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_text(canvas, main.iso.to_screen(start - dir * 0.45, 56.0) - Vector2(width * 0.5, 0.0),
			map.lane_names[lane], Color("f0a08f"))


func _draw_highlights(iso: RefCounted) -> void:
	var tower: RefCounted = main.sim.find_tower(main.ui_state.get("selected_tower_id", -1))
	if tower != null:
		# У заставы I уровня дальности нет.
		var reach: float = main.sim.tower_stats(tower).get("range", 0.0)
		if reach > 0.0:
			_draw_range(iso, Vector2(tower.cell), reach, Color("f2e9d8"))
		_draw_cell(iso, Vector2(tower.cell), Color("fff3d0"))
	var menu: Variant = main.ui_state.get("menu_cell")
	var preview: Dictionary = main.ui_state.get("build_preview", {})
	if not preview.is_empty():
		var cell := Vector2(preview["cell"] as Vector2i)
		var color: Color = Color("9df07f") if preview["ok"] else Color("ff6a55")
		if preview["range"] > 0.0:
			_draw_range(iso, cell, preview["range"], color)
		_draw_cell(iso, cell, color)
	elif menu != null:
		_draw_cell(iso, Vector2(menu as Vector2i), Color("fff3d0"))
	# Цель перетаскивания: клетка и радиус героя на ней.
	var drag: Dictionary = main.ui_state.get("drag", {})
	if not drag.is_empty() and drag["kind"] != "cancel":
		var target := Vector2(drag["cell"] as Vector2i)
		var tint: Color = main.units_view.hero_color(main.sim.heroes[drag["hero"]].type) \
			if drag["ok"] else Color("ff6a55")
		if drag["ok"]:
			_draw_range(iso, target, drag["range"], tint)
		_draw_cell(iso, target, tint)


func _draw_cell(iso: RefCounted, cell: Vector2, color: Color) -> void:
	var outline: PackedVector2Array = iso.diamond(cell, 0.46)
	draw_colored_polygon(outline, Color(color, 0.28))
	outline.append(outline[0])
	draw_polyline(outline, color, 2.5, true)


func _draw_range(iso: RefCounted, center: Vector2, radius: float, color: Color) -> void:
	var ring: PackedVector2Array = iso.ring(center, radius, 64)
	draw_colored_polygon(ring.slice(0, ring.size() - 1), Color(color, 0.1))
	draw_polyline(ring, Color(0.0, 0.0, 0.0, 0.25), 4.0, true)
	draw_polyline(ring, Color(color, 0.85), 1.8, true)


func _text(canvas: CanvasItem, at: Vector2, text: String, color: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	canvas.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6,
		Color(0.05, 0.05, 0.08, 0.9))
	canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, color)


# Высокие объекты рисуются вместе с фигурами по глубине x + y.
func depth_props() -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var map: RefCounted = main.sim.map
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			if map.cell_class(cell) == "wall":
				# Стена идёт вдоль x (ряд y = 4) или вдоль y (колонна у ворот).
				# На картах с несколькими линиями вся колонна ворот — стена вдоль y.
				var along_y: bool = cell.x == map.gate.x and (map.lane_count() > 1 or cell.y > 4)
				var key: String = "walls/wall_y" if along_y else "walls/wall_x"
				# Угол: соседи по -x и по +y.
				if map.cell_class(cell + Vector2i(-1, 0)) == "wall" \
						and map.cell_class(cell + Vector2i(0, 1)) == "wall":
					key = "walls/wall_corner"
				props.append(_prop(key, Vector2(cell), float(x + y)))
	var rails: String = "maps/%s_rail_" % main.sim.mission_id
	for key: String in sprites.atlas:
		if key.begins_with(rails):
			var cell: Array = sprites.atlas[key]["cell"]
			var at := Vector2(cell[0], cell[1])
			# Ближние перила: поверх идущих по мосту.
			props.append(_prop(key, at, sprites.atlas[key].get("depth", at.x + at.y + 0.5)))
	var gate := Vector2(map.gate)
	var depth: float = gate.x + gate.y
	var damage: float = 1.0 - float(main.sim.gate_hp) / float(main.sim.gate_max_hp)
	props.append(_prop("walls/gate_post", gate + Vector2(0.0, -0.5), depth - 0.45))
	props.append(_prop("walls/gate_%d" % gate_state(damage), gate, depth + 0.1))
	props.append(_prop("walls/gate_post", gate + Vector2(0.0, 0.5), depth + 0.55))
	return props


# Четыре вида ворот: целые, поцарапанные, побитые, разбитые.
static func gate_state(damage: float) -> int:
	if damage >= 0.8:
		return 3
	if damage >= 0.5:
		return 2
	return 1 if damage >= 0.2 else 0


func _prop(key: String, cell: Vector2, depth: float) -> Dictionary:
	return {"depth": depth, "draw": _draw_prop.bind(key, cell)}


func _draw_prop(canvas: CanvasItem, key: String, cell: Vector2) -> void:
	sprites.draw(canvas, key, main.iso.to_screen(cell), main.iso.zoom)
