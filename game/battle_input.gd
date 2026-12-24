# Касания и мышь: приказы, выбор героя и башни, режим постройки, Esc и «Назад».
# Касание обрабатывается как ScreenTouch, эмулированная из него мышь пропускается:
# так действие срабатывает ровно один раз. Кнопки интерфейса получают эту мышь сами.
extends Node

const UiTheme = preload("res://game/ui_theme.gd")

# Сдвиг, после которого нажатие считается перетаскиванием.
const DRAG_LIMIT: float = 24.0
# Наименьшая сторона цели нажатия по башне.
const TOWER_TARGET: float = 48.0
const MARKER_TIME: float = 0.9
const REASONS: Dictionary = {
	"road": "здесь дорога", "wall": "стена", "gate": "ворота", "shortcut": "короткий проход",
	"occupied": "клетка занята", "out_of_bounds": "вне поля", "hero_dead": "Страж пал",
	"unreachable": "туда не пройти", "water": "На воде строить нельзя",
	"no_type": "эту башню здесь не построить", "choose_branch": "выберите ветку",
	"max_level": "предел уровня", "no_tower": "башни нет", "already_linked": "уже связана",
	"finished": "бой окончен", "not_ready": "ещё рано", "not_available": "недоступно",
	"cooldown": "ещё не готово", "no_target": "Рядом нет врагов",
}

var main: Node
var build_mode: bool = false
# Какую башню ставим.
var build_type: String = "crossbow"
# Предпросмотр поставлен касанием: для постройки нужно подтверждение.
var preview_from_touch: bool = false
# Только для показа: {} или {pos, ok, text, left}.
var marker: Dictionary = {}

var _press: String = ""  # "", "touch" или "mouse"
var _press_pos := Vector2.ZERO
var _dragged: bool = false
var _cells_layer: Node2D
var _marker_layer: Node2D


func setup(p_main: Node) -> void:
	main = p_main
	# Допустимые клетки — под фигурами, маркер приказа — над ними.
	_cells_layer = Node2D.new()
	_cells_layer.draw.connect(_draw_cells)
	main.add_child(_cells_layer)
	main.move_child(_cells_layer, main.units_view.get_index())
	_marker_layer = Node2D.new()
	_marker_layer.draw.connect(_draw_marker)
	add_child(_marker_layer)
	main.battle_restarted.connect(reset)
	main.sim_event.connect(func(event: Dictionary) -> void:
		if event["type"] == "finished":
			reset()
		elif event["type"] == "hero_died":
			_reselect()
		elif event["type"] == "tower_destroyed" \
				and event["tower_id"] == main.ui_state["selected_tower_id"]:
			close_card())


func reset() -> void:
	cancel_build()
	close_card()
	drop_press()
	marker = {}


func drop_press() -> void:
	_press = ""
	_dragged = false


# Выбор героя портретом или тапом; павшего выбрать нельзя.
func select_hero(id: int) -> void:
	if main.sim.heroes[id].alive:
		main.ui_state["selected_hero_id"] = id


# После гибели выбранного приказы получает первый живой.
func _reselect() -> void:
	if main.sim.heroes[main.ui_state["selected_hero_id"]].alive:
		return
	for hero: RefCounted in main.sim.heroes:
		if hero.alive:
			main.ui_state["selected_hero_id"] = hero.id
			return


# Открывает режим постройки; уже открытый — переключает тип башни.
func enter_build_mode(type: String = "crossbow") -> void:
	if main.sim.phase == "finished":
		return
	if build_mode:
		build_type = type
		var preview: Dictionary = main.ui_state["build_preview"]
		if not preview.is_empty():
			preview["range"] = _build_range()
			_refresh_preview()
		return
	if main.sim.gold < build_cost(type):
		return
	build_type = type
	close_card()
	drop_press()
	marker = {}
	build_mode = true


func cancel_build() -> void:
	if not build_mode:
		return
	build_mode = false
	preview_from_touch = false
	main.ui_state["build_preview"] = {}


func close_card() -> void:
	main.ui_state["selected_tower_id"] = -1


# Постройка на клетке предпросмотра (второй тап, кнопка «Построить», клик мышью).
func confirm_build() -> void:
	var preview: Dictionary = main.ui_state["build_preview"]
	if not build_mode or preview.is_empty():
		return
	var result: Dictionary = main.sim.build(preview["cell"], build_type)
	if not result["ok"]:
		_refresh_preview()
		return
	cancel_build()
	main.ui_state["selected_tower_id"] = result["tower_id"]


# Текст причины отказа команды sim/; hero_id — чья команда.
func reason_text(result: Dictionary, hero_id: int = 0) -> String:
	if result["reason"] == "hero_dead" and hero_id != 0:
		return "%s пал" % main.balance["heroes"][main.sim.heroes[hero_id].type]["name"]
	if result["reason"] == "no_gold":
		return "не хватает %d" % result["missing"]
	return REASONS.get(result["reason"], "")


# Esc и системная «Назад».
func back() -> void:
	if main.sim.phase == "finished":
		return
	if main.pause_menu.visible:
		main.pause_menu.back()
	elif build_mode:
		cancel_build()
	elif main.ui_state["selected_tower_id"] != -1:
		close_card()
	else:
		main.pause_menu.open()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and main != null:
		back()


func _unhandled_input(event: InputEvent) -> void:
	if main == null or main.sim == null:
		return
	if event is InputEventKey:
		if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			back()
		return
	if main.sim.paused or main.sim.phase == "finished":
		drop_press()
		return
	if event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		if event.index == 0 and _press == "touch":
			_on_drag(_canvas_pos(event), true)
	elif event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
		_on_mouse(event)


func _on_touch(event: InputEventScreenTouch) -> void:
	# Второй и следующие пальцы не участвуют.
	if event.index != 0:
		return
	if event.canceled:
		drop_press()
	elif event.pressed:
		_start_press("touch", _canvas_pos(event))
	elif _press == "touch":
		_release(_canvas_pos(event), true)


func _on_mouse(event: InputEventMouse) -> void:
	if event is InputEventMouseMotion:
		if _press == "mouse":
			_on_drag(_canvas_pos(event), false)
		if build_mode and _press != "touch":
			_set_preview(_canvas_pos(event), false)
		return
	var button := event as InputEventMouseButton
	if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		cancel_build()
	elif button.button_index != MOUSE_BUTTON_LEFT:
		return
	elif button.pressed:
		_start_press("mouse", _canvas_pos(button))
	elif _press == "mouse":
		_release(_canvas_pos(button), false)


# Событие в _unhandled_input приходит в координатах вьюпорта; поле рисуется в них же.
func _canvas_pos(event: InputEvent) -> Vector2:
	return event.position


func _start_press(source: String, pos: Vector2) -> void:
	if _press != "":
		return
	_press = source
	_press_pos = pos
	_dragged = false


func _on_drag(pos: Vector2, touch: bool) -> void:
	if pos.distance_to(_press_pos) > DRAG_LIMIT:
		_dragged = true
	if _dragged and build_mode:
		_set_preview(pos, touch)


func _release(pos: Vector2, touch: bool) -> void:
	var dragged: bool = _dragged or pos.distance_to(_press_pos) > DRAG_LIMIT
	drop_press()
	if build_mode:
		_release_build(pos, touch, dragged)
	elif not dragged:
		_tap(pos)


func _release_build(pos: Vector2, touch: bool, dragged: bool) -> void:
	var cell: Vector2i = main.iso.cell_at(pos)
	var preview: Dictionary = main.ui_state["build_preview"]
	var repeated: bool = preview_from_touch and not preview.is_empty() and preview["cell"] == cell
	_set_preview(pos, touch)
	if not dragged and (not touch or repeated):
		confirm_build()


func _tap(pos: Vector2) -> void:
	var hero_id: int = hero_at(pos)
	if hero_id != -1:
		marker = {}
		close_card()
		select_hero(hero_id)
		return
	var tower_id: int = tower_at(pos)
	if tower_id != -1:
		marker = {}
		main.ui_state["selected_tower_id"] = tower_id
		return
	close_card()
	var cell: Vector2i = main.iso.cell_at(pos)
	var selected: int = main.ui_state["selected_hero_id"]
	var result: Dictionary = main.sim.move_hero(cell, selected)
	if result["ok"]:
		marker = {"pos": main.iso.to_screen(Vector2(cell)), "ok": true, "text": "", "left": MARKER_TIME}
	elif result["reason"] != "out_of_bounds":
		var text: String = reason_text(result, selected)
		if result["reason"] == "wall":
			# Река для стража — тоже преграда.
			text = "Здесь вода" if main.sim.map.cell_class(cell) == "water" else text.capitalize()
		marker = {"pos": main.iso.to_screen(Vector2(cell)), "ok": false, "text": text,
			"left": MARKER_TIME}


# id невыбранного живого героя, в чью фигуру попали, или -1. Тап по выбранному — обычный
# тап по клетке, поэтому с одним стражем всё по-прежнему.
func hero_at(pos: Vector2) -> int:
	var best: int = -1
	var best_depth: float = -INF
	for hero: RefCounted in main.sim.heroes:
		if not hero.alive or hero.id == main.ui_state["selected_hero_id"]:
			continue
		var anchor: Vector2 = main.units_view.hero_anchor(hero)
		if hero_rect(anchor).has_point(pos) and anchor.x + anchor.y > best_depth:
			best = hero.id
			best_depth = anchor.x + anchor.y
	return best


# Прямоугольник вокруг фигуры героя на экране. Верх ниже центра клетки позади,
# чтобы тап по башне за спиной героя оставался тапом по башне.
func hero_rect(anchor: Vector2) -> Rect2:
	var zoom: float = main.iso.zoom
	var feet: Vector2 = main.iso.to_screen(anchor)
	var half: float = maxf(22.0, 20.0 * zoom)
	return Rect2(feet + Vector2(-half, -44.0 * zoom), Vector2(half * 2.0, 54.0 * zoom))


# id башни под точкой экрана или -1: сначала клетка, затем видимая фигура.
func tower_at(pos: Vector2) -> int:
	var cell: Vector2i = main.iso.cell_at(pos)
	for tower: RefCounted in main.sim.towers:
		if tower.cell == cell:
			return tower.id
	var best: int = -1
	var best_depth: int = -1
	for tower: RefCounted in main.sim.towers:
		if tower_rect(tower.cell).has_point(pos) and tower.cell.x + tower.cell.y > best_depth:
			best = tower.id
			best_depth = tower.cell.x + tower.cell.y
	return best


# Прямоугольник вокруг фигуры башни на экране.
func tower_rect(cell: Vector2i) -> Rect2:
	var zoom: float = main.iso.zoom
	var size := Vector2(maxf(TOWER_TARGET, 56.0 * zoom), maxf(TOWER_TARGET, 64.0 * zoom))
	return Rect2(main.iso.to_screen(Vector2(cell), 20.0) - size * 0.5, size)


func _set_preview(pos: Vector2, touch: bool) -> void:
	preview_from_touch = touch
	main.ui_state["build_preview"] = {"cell": main.iso.cell_at(pos), "ok": false,
		"range": _build_range()}
	_refresh_preview()


# Золото меняется во время боя: «можно/нельзя» пересчитывается.
func _refresh_preview() -> void:
	var preview: Dictionary = main.ui_state["build_preview"]
	if not preview.is_empty():
		preview["ok"] = main.sim.can_build(preview["cell"], build_type)["ok"]


func build_cost(type: String) -> int:
	return int(main.balance["towers"][type]["levels"][0]["cost"])


func _build_range() -> float:
	return main.balance["towers"][build_type]["levels"][0]["range"]


func _process(delta: float) -> void:
	if main == null or main.sim == null:
		return
	if build_mode:
		_refresh_preview()
	if not marker.is_empty() and not main.sim.paused:
		marker["left"] -= delta
		if marker["left"] <= 0.0:
			marker = {}
	_cells_layer.queue_redraw()
	_marker_layer.queue_redraw()


func _draw_cells() -> void:
	if not build_mode:
		return
	var map: RefCounted = main.sim.map
	for y in range(map.height):
		for x in range(map.width):
			var reason: String = main.sim.can_build(Vector2i(x, y), build_type)["reason"]
			if reason != "" and reason != "no_gold":
				continue
			var outline: PackedVector2Array = main.iso.diamond(Vector2(x, y), 0.34)
			_cells_layer.draw_colored_polygon(outline, Color(0.75, 0.95, 0.65, 0.10))
			outline.append(outline[0])
			_cells_layer.draw_polyline(outline, Color(0.8, 0.95, 0.7, 0.45), 1.5, true)


func _draw_marker() -> void:
	if marker.is_empty():
		return
	var at: Vector2 = marker["pos"]
	var alpha: float = clampf(marker["left"] / (MARKER_TIME * 0.5), 0.0, 1.0)
	var dark := Color(0.04, 0.04, 0.06, 0.9 * alpha)
	if marker["ok"]:
		var ring: PackedVector2Array = main.iso.ring(main.iso.to_cell(at), 0.3, 24)
		_marker_layer.draw_polyline(ring, dark, 6.0, true)
		_marker_layer.draw_polyline(ring, Color(0.85, 0.96, 1.0, alpha), 2.5, true)
		_marker_layer.draw_circle(at, 4.0, Color(0.85, 0.96, 1.0, alpha))
		return
	for dir: Vector2 in [Vector2(10, 10), Vector2(10, -10)]:
		_marker_layer.draw_line(at - dir, at + dir, dark, 8.0, true)
		_marker_layer.draw_line(at - dir, at + dir, Color(UiTheme.DANGER, alpha), 4.0, true)
	var font: Font = ThemeDB.fallback_font
	var width: float = font.get_string_size(marker["text"], HORIZONTAL_ALIGNMENT_LEFT, -1,
		UiTheme.FONT_SMALL).x
	var text_at: Vector2 = at + Vector2(-width * 0.5, -20.0)
	_marker_layer.draw_string_outline(font, text_at, marker["text"], HORIZONTAL_ALIGNMENT_LEFT, -1,
		UiTheme.FONT_SMALL, 6, dark)
	_marker_layer.draw_string(font, text_at, marker["text"], HORIZONTAL_ALIGNMENT_LEFT, -1,
		UiTheme.FONT_SMALL, Color(UiTheme.TEXT, alpha))
