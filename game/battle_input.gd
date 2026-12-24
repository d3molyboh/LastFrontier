# Касания и мышь: приказы героям (перетаскивание, «герой, затем точка», тап по дороге),
# меню стройки и башни на поле, Esc и «Назад».
# Касание обрабатывается как ScreenTouch, эмулированная из него мышь пропускается:
# так действие срабатывает ровно один раз. Кнопки интерфейса получают эту мышь сами.
# Начало нажатия приходит в _unhandled_input (кнопки и панели его забирают раньше),
# а движение и отпускание — в _input, чтобы перетаскивание проходило поверх интерфейса.
extends Node

const BattleMap = preload("res://sim/battle_map.gd")
const EnemyAi = preload("res://sim/enemy_ai.gd")
const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")
const HeroBar = preload("res://game/hero_bar.gd")

# Сдвиг, после которого нажатие считается перетаскиванием.
const DRAG_LIMIT: float = 14.0
# Запас вокруг фигуры героя и его высота над ногами (пиксели при zoom 1).
const HERO_REACH: float = 48.0
const CHEST_LIFT: float = 26.0
# Ближе этого к груди героя палец «вернулся на героя»; соседние клетки остаются дальше.
const CANCEL_REACH: float = 22.0
const ENEMY_REACH: float = 36.0
# Наименьшая сторона цели нажатия по башне.
const TOWER_TARGET: float = 72.0
const MARKER_TIME: float = 0.9
const TEXT_SIZE: int = 22
# Метка перетаскивания над пальцем.
const PIN_LIFT: float = 82.0
const INTERCEPT_STEP: float = 0.25
const REASONS: Dictionary = {
	"road": "здесь дорога", "not_road": "застава ставится на дорогу",
	"road_edge": "слишком близко к краю дороги", "max_count": "уже две заставы",
	"no_link": "с заставой не связаться", "wall": "стена", "gate": "ворота",
	"shortcut": "короткий проход",
	"occupied": "клетка занята", "out_of_bounds": "вне поля", "hero_dead": "Страж пал",
	"unreachable": "туда не пройти", "water": "На воде строить нельзя",
	"no_type": "эту башню здесь не построить", "choose_branch": "выберите ветку",
	"max_level": "предел уровня", "no_tower": "башни нет", "already_linked": "уже связана",
	"finished": "бой окончен", "not_ready": "ещё рано", "not_available": "недоступно",
	"cooldown": "ещё не готово", "no_target": "Рядом нет врагов",
}

var main: Node
# Только для показа: {} или {pos, at, ok, text, left}. pos — клетка на экране, at — палец.
var marker: Dictionary = {}

var _press: String = ""  # "", "touch" или "mouse"
var _press_pos := Vector2.ZERO
var _dragged: bool = false
# Герой под пальцем в момент нажатия (-1 — нажато не на героя).
var _grab: int = -1
var _finger := Vector2.ZERO
var _marker_layer: Node2D


func setup(p_main: Node) -> void:
	main = p_main
	_marker_layer = Node2D.new()
	_marker_layer.draw.connect(_draw_overlay)
	add_child(_marker_layer)
	main.battle_restarted.connect(reset)
	main.sim_event.connect(func(event: Dictionary) -> void:
		if event["type"] == "finished":
			reset()
		elif event["type"] == "hero_died":
			if event["hero_id"] == main.ui_state["selected_hero_id"]:
				main.ui_state["armed"] = false
			if event["hero_id"] == _grab:
				drop_press()
			_reselect()
		elif event["type"] == "tower_destroyed" \
				and event["tower_id"] == main.ui_state["selected_tower_id"]:
			close_card())


func reset() -> void:
	cancel_build()
	close_card()
	drop_press()
	main.ui_state["armed"] = false
	marker = {}


func drop_press() -> void:
	_press = ""
	_dragged = false
	_grab = -1
	if main != null:
		main.ui_state["drag"] = {}


# Выбор активного героя; павшего выбрать нельзя.
func select_hero(id: int) -> void:
	if main.sim.heroes[id].alive:
		main.ui_state["selected_hero_id"] = id


# Тап по герою или портрету: выбрать и ждать точку; повторный тап — передумать.
func arm_hero(id: int) -> void:
	if not main.sim.heroes[id].alive:
		return
	var again: bool = main.ui_state["armed"] and main.ui_state["selected_hero_id"] == id
	cancel_build()
	close_card()
	select_hero(id)
	main.ui_state["armed"] = not again


# После гибели выбранного приказы получает первый живой.
func _reselect() -> void:
	if main.sim.heroes[main.ui_state["selected_hero_id"]].alive:
		return
	for hero: RefCounted in main.sim.heroes:
		if hero.alive:
			main.ui_state["selected_hero_id"] = hero.id
			return


# Меню стройки вокруг свободной клетки.
func open_build(cell: Vector2i) -> void:
	if main.sim.phase == "finished":
		return
	close_card()
	main.ui_state["armed"] = false
	main.ui_state["menu_cell"] = cell
	main.ui_state["build_preview"] = {}


func cancel_build() -> void:
	main.ui_state["menu_cell"] = null
	main.ui_state["build_preview"] = {}


func _build_open() -> bool:
	return main.ui_state["menu_cell"] != null


func open_card(tower_id: int) -> void:
	cancel_build()
	main.ui_state["armed"] = false
	main.ui_state["selected_tower_id"] = tower_id


func close_card() -> void:
	main.ui_state["selected_tower_id"] = -1


# Кнопка башни в меню: первый тап показывает дальность, второй по той же кнопке строит.
func choose_type(type: String) -> void:
	if not _build_open():
		return
	var cell: Vector2i = main.ui_state["menu_cell"]
	var preview: Dictionary = main.ui_state["build_preview"]
	if preview.get("type", "") != type:
		# У заставы I уровня дальности нет: круг не рисуется.
		main.ui_state["build_preview"] = {"cell": cell, "type": type, "ok": false,
			"range": main.balance["towers"][type]["levels"][0].get("range", 0.0)}
		_refresh_preview()
		return
	var result: Dictionary = main.sim.build(cell, type)
	if not result["ok"]:
		var at: Vector2 = main.iso.to_screen(Vector2(cell))
		var text: String = reason_text(result)
		_refuse(at, at, text.left(1).to_upper() + text.substr(1))
		return
	cancel_build()
	main.hud.built()


# Кнопка «сюда» в меню стройки.
func move_here() -> void:
	if not _build_open():
		return
	var at: Vector2 = main.iso.to_screen(Vector2(main.ui_state["menu_cell"] as Vector2i))
	var cell: Vector2i = main.ui_state["menu_cell"]
	cancel_build()
	var id: int = main.ui_state["selected_hero_id"]
	_finish_move(main.sim.move_hero(cell, id), id, cell, at)


# Золото меняется во время боя: «можно/нельзя» пересчитывается.
func _refresh_preview() -> void:
	var preview: Dictionary = main.ui_state["build_preview"]
	if not preview.is_empty():
		preview["ok"] = main.sim.can_build(preview["cell"], preview["type"])["ok"]


func build_cost(type: String) -> int:
	return int(main.balance["towers"][type]["levels"][0]["cost"])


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
	elif not (main.ui_state["drag"] as Dictionary).is_empty():
		drop_press()
	elif _build_open():
		cancel_build()
	elif main.ui_state["selected_tower_id"] != -1:
		close_card()
	elif main.ui_state["armed"]:
		main.ui_state["armed"] = false
	else:
		main.pause_menu.open()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and main != null:
		back()


func _blocked() -> bool:
	return main.sim.paused or main.sim.phase == "finished"


# Движение и отпускание начатого нажатия — раньше интерфейса.
func _input(event: InputEvent) -> void:
	if main == null or main.sim == null or _press == "":
		return
	if _blocked():
		drop_press()
		return
	var dragging: bool = not (main.ui_state["drag"] as Dictionary).is_empty()
	if event is InputEventScreenDrag:
		if event.index == 0 and _press == "touch":
			_on_drag(event.position)
			_consume(dragging)
	elif event is InputEventScreenTouch:
		if event.index != 0 or _press != "touch":
			return
		if event.canceled:
			drop_press()
		elif not event.pressed:
			_consume(dragging)
			_release(event.position)
	elif event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION \
			and _press == "mouse":
		if event is InputEventMouseMotion:
			_on_drag(event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_consume(dragging)
			_release(event.position)


func _consume(dragging: bool) -> void:
	if dragging:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if main == null or main.sim == null:
		return
	if event is InputEventKey:
		if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			back()
		return
	if _blocked():
		drop_press()
		return
	if event is InputEventScreenTouch:
		# Второй и следующие пальцы не участвуют.
		if event.index == 0 and event.pressed and not event.canceled:
			_start_press("touch", event.position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION \
			and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			cancel_build()
			close_card()
			main.ui_state["armed"] = false
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_start_press("mouse", event.position)


func _start_press(source: String, pos: Vector2) -> void:
	if _press != "":
		return
	_press = source
	_press_pos = pos
	_finger = pos
	_dragged = false
	_grab = main.hero_bar.portrait_at(pos)
	if _grab == -1:
		_grab = hero_at(pos)
	elif not main.sim.heroes[_grab].alive:
		_press = ""
		_grab = -1


func _on_drag(pos: Vector2) -> void:
	_finger = pos
	if pos.distance_to(_press_pos) > DRAG_LIMIT:
		_dragged = true
	if _dragged and _grab != -1:
		if (main.ui_state["drag"] as Dictionary).is_empty():
			cancel_build()
			close_card()
			main.ui_state["armed"] = false
			select_hero(_grab)
		main.ui_state["drag"] = _plan(pos, _grab)


func _release(pos: Vector2) -> void:
	if pos.distance_to(_press_pos) > DRAG_LIMIT and not _dragged:
		_on_drag(pos)
	var dragged: bool = _dragged
	var grab: int = _grab
	drop_press()
	if not dragged:
		_tap(pos)
	elif grab != -1:
		var plan: Dictionary = _plan(pos, grab)
		if plan["kind"] != "cancel":
			_order(pos, grab)


func _tap(pos: Vector2) -> void:
	var portrait: int = main.hero_bar.portrait_at(pos)
	if portrait != -1:
		arm_hero(portrait)
		return
	var armed: bool = main.ui_state["armed"]
	var selected: int = main.ui_state["selected_hero_id"]
	var hero_id: int = hero_at(pos)
	# Выбранный и ждущий точку герой ловится без запаса: соседние клетки доступны.
	if armed and hero_id == selected and pos.distance_to(chest(main.sim.heroes[hero_id])) \
			> CANCEL_REACH:
		hero_id = -1
	if hero_id != -1:
		arm_hero(hero_id)
		return
	if armed:
		if _order(pos, selected) or not main.sim.map.in_bounds(main.iso.cell_at(pos)):
			main.ui_state["armed"] = false
		return
	var tower_id: int = tower_at(pos)
	if tower_id != -1:
		open_card(tower_id)
		return
	var menu_was_open: bool = _build_open() or main.ui_state["selected_tower_id"] != -1
	cancel_build()
	close_card()
	if not menu_was_open and enemy_at(pos) != null:
		_order(pos, selected)
		return
	var cell: Vector2i = main.iso.cell_at(pos)
	if main.sim.map.cell_class(cell) == "free" or _road_spot(cell):
		open_build(cell)
	elif not menu_was_open:
		# Тап мимо открытого меню только закрывает его.
		_order(pos, selected)


# Клетка дороги, где по месту можно поставить заставу: тап по ней открывает меню.
func _road_spot(cell: Vector2i) -> bool:
	for type: String in main.sim.mission.get("road_towers", []):
		if main.sim.tower_system.place_reason(main.sim, cell, type) == "":
			return true
	return false


# Что произойдёт, если отпустить героя в точке pos.
func _plan(pos: Vector2, hero_id: int) -> Dictionary:
	var hero: RefCounted = main.sim.heroes[hero_id]
	var plan: Dictionary = {"hero": hero_id, "pos": pos, "kind": "move", "ok": false,
		"cell": main.iso.cell_at(pos), "path": [], "range": _reach(hero)}
	if main.hero_bar.portrait_at(pos) != -1 or pos.distance_to(chest(hero)) <= CANCEL_REACH:
		plan["kind"] = "cancel"
		return plan
	var enemy: RefCounted = enemy_at(pos)
	var tower: RefCounted = main.sim.find_tower(tower_at(pos))
	if enemy != null:
		plan["kind"] = "intercept"
		plan["cell"] = intercept_cell(hero, enemy)
	elif tower != null:
		plan["cell"] = tower.cell
		# С заставой не связываются: страж просто идёт на её клетку.
		if hero_id == 0 and not main.sim.tower_system.on_road(main.sim, tower.type):
			plan["kind"] = "link"
	plan["path"] = main.sim.map.hero_path(hero.pos, plan["cell"])
	plan["ok"] = not (plan["path"] as Array).is_empty()
	return plan


# Радиус, который показывается под целью: стрельбы, ремонта или удержания.
func _reach(hero: RefCounted) -> float:
	var data: Dictionary = main.balance["heroes"][hero.type]
	if data.has("shot"):
		return data["shot"]["range"]
	if data.has("repair"):
		return data["repair"]["radius"]
	return hero.stats["melee_radius"]


# Приказ по точке экрана: враг — перехват, башня — связь стража, иначе клетка.
func _order(pos: Vector2, hero_id: int) -> bool:
	var sim: RefCounted = main.sim
	var cell: Vector2i = main.iso.cell_at(pos)
	var enemy: RefCounted = enemy_at(pos)
	var tower: RefCounted = sim.find_tower(tower_at(pos))
	if enemy != null:
		cell = intercept_cell(sim.heroes[hero_id], enemy)
	elif tower != null:
		cell = tower.cell
		if hero_id == 0 and not sim.tower_system.on_road(sim, tower.type):
			var linked: Dictionary = sim.link(tower.id)
			# Уже связана: страж и так там или идёт туда.
			if linked["reason"] == "already_linked":
				linked = {"ok": true, "reason": ""}
			var path: Array = sim.hero.path
			if linked["ok"]:
				cell = Vector2i(((path.back() if not path.is_empty() else sim.hero.pos) as Vector2) \
					.round())
			return _finish_move(linked, 0, cell, pos)
	return _finish_move(sim.move_hero(cell, hero_id), hero_id, cell, pos)


func _finish_move(result: Dictionary, hero_id: int, cell: Vector2i, finger: Vector2) -> bool:
	var at: Vector2 = main.iso.to_screen(Vector2(cell))
	if result["ok"]:
		marker = {"pos": at, "at": finger, "ok": true, "text": "", "left": MARKER_TIME}
		main.hero_bar.flash_order(hero_id)
		main.hud.order_given()
		return true
	if result["reason"] != "out_of_bounds":
		var text: String = reason_text(result, hero_id)
		if result["reason"] == "wall" and main.sim.map.cell_class(cell) == "water":
			# Река для героя — тоже преграда.
			text = "Здесь вода"
		_refuse(at, finger, text.left(1).to_upper() + text.substr(1))
	return false


func _refuse(cell_pos: Vector2, finger: Vector2, text: String) -> void:
	marker = {"pos": cell_pos, "at": finger, "ok": false, "text": text, "left": MARKER_TIME * 1.6}


# Клетка на дороге врага, куда герой успеет раньше него; нет такой — клетка врага.
func intercept_cell(hero: RefCounted, enemy: RefCounted) -> Vector2i:
	var sim: RefCounted = main.sim
	var map: RefCounted = sim.map
	var here := Vector2i(enemy.pos.round())
	if enemy.mode != "road" or enemy.held:
		return here
	var speed: float = EnemyAi.speed(sim, enemy)
	var dist: float = enemy.dist
	while dist <= map.lane_length(enemy.lane) + 0.001:
		var cell := Vector2i(map.pos_at(dist, enemy.lane).round())
		var path: Array[Vector2] = map.hero_path(hero.pos, cell)
		if not path.is_empty() and BattleMap.path_length(hero.pos, path) / hero.stats["speed"] \
				<= (dist - enemy.dist) / speed:
			return cell
		dist += INTERCEPT_STEP
	return here


# Точка на груди нарисованной фигуры героя.
func chest(hero: RefCounted) -> Vector2:
	return main.iso.to_screen(main.units_view.hero_anchor(hero), CHEST_LIFT)


# Ближайший к пальцу живой герой в пределах запаса или -1.
func hero_at(pos: Vector2) -> int:
	var best: int = -1
	var best_gap: float = HERO_REACH
	for hero: RefCounted in main.sim.heroes:
		if not hero.alive:
			continue
		var gap: float = pos.distance_to(chest(hero))
		if gap <= best_gap:
			best = hero.id
			best_gap = gap
	return best


func enemy_at(pos: Vector2) -> RefCounted:
	var best: RefCounted = null
	var best_gap: float = ENEMY_REACH
	for enemy: RefCounted in main.sim.enemies:
		var gap: float = pos.distance_to(
			main.iso.to_screen(main.units_view.enemy_anchor(enemy), 20.0))
		if gap <= best_gap:
			best = enemy
			best_gap = gap
	return best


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
	return Rect2(main.iso.to_screen(Vector2(cell), 24.0) - size * 0.5, size)


func _process(delta: float) -> void:
	if main == null or main.sim == null:
		return
	_refresh_preview()
	# Враги и герои движутся: путь под пальцем пересчитывается.
	if not (main.ui_state["drag"] as Dictionary).is_empty():
		if _blocked():
			drop_press()
		else:
			main.ui_state["drag"] = _plan(_finger, _grab)
	if not marker.is_empty() and not main.sim.paused:
		marker["left"] -= delta
		if marker["left"] <= 0.0:
			marker = {}
	_marker_layer.queue_redraw()


func _draw_overlay() -> void:
	if main == null or main.sim == null:
		return
	_draw_drag()
	_draw_marker()


func _draw_drag() -> void:
	var drag: Dictionary = main.ui_state["drag"]
	if drag.is_empty():
		return
	var iso: RefCounted = main.iso
	var hero: RefCounted = main.sim.heroes[drag["hero"]]
	var color: Color = UnitsView.hero_color(hero.type)
	var caption: String = {"move": "Идти", "intercept": "Перехват", "link": "Связать",
		"cancel": "Отмена"}[drag["kind"]]
	if drag["kind"] != "cancel":
		if drag["ok"]:
			var points := PackedVector2Array([iso.to_screen(main.units_view.hero_anchor(hero))])
			for point: Vector2 in drag["path"]:
				points.append(iso.to_screen(point))
			for i in range(1, points.size()):
				_marker_layer.draw_line(points[i - 1], points[i], Color(0.05, 0.04, 0.02, 0.75), 9.0,
					true)
			for i in range(1, points.size()):
				_marker_layer.draw_dashed_line(points[i - 1], points[i], color, 5.0, 14.0)
			UnitsView.draw_flag(_marker_layer, iso.to_screen(Vector2(drag["cell"] as Vector2i)), color)
		else:
			caption = "Не пройти"
			_cross(iso.to_screen(Vector2(drag["cell"] as Vector2i)), 1.0)
	var finger: Vector2 = drag["pos"]
	var view: Vector2 = _marker_layer.get_viewport_rect().size
	var at: Vector2 = finger + Vector2(0.0, -PIN_LIFT)
	if at.y < 40.0:
		at = finger + Vector2(PIN_LIFT, 0.0)
	at = at.clamp(Vector2(40, 36), view - Vector2(40, 60))
	_marker_layer.draw_line(at, at.lerp(finger, 0.6), color, 3.0, true)
	_marker_layer.draw_circle(at, 32.0, Color("17181d"), true, -1.0, true)
	HeroBar.portrait(_marker_layer, hero.type, Rect2(at - Vector2(28, 28), Vector2(56, 56)))
	_marker_layer.draw_arc(at, 31.0, 0.0, TAU, 40, color, 4.0, true)
	_caption(at + Vector2(0.0, 54.0), caption, UiTheme.TEXT)


func _draw_marker() -> void:
	if marker.is_empty():
		return
	var at: Vector2 = marker["pos"]
	var alpha: float = clampf(marker["left"] / (MARKER_TIME * 0.5), 0.0, 1.0)
	if marker["ok"]:
		# Расходящееся кольцо: приказ принят. Флажок до прибытия рисует units_view.
		var grow: float = 1.0 - clampf(marker["left"] / MARKER_TIME, 0.0, 1.0)
		var ring: PackedVector2Array = main.iso.ring(main.iso.to_cell(at), 0.25 + grow * 0.5, 24)
		_marker_layer.draw_polyline(ring, Color(0.05, 0.04, 0.03, 0.8 * alpha), 6.0, true)
		_marker_layer.draw_polyline(ring, Color(1.0, 0.95, 0.8, alpha), 3.0, true)
		return
	_cross(at, alpha)
	var view: Vector2 = _marker_layer.get_viewport_rect().size
	var text_at: Vector2 = (marker["at"] as Vector2) + Vector2(0.0, -48.0)
	_caption(text_at.clamp(Vector2(100, 34), view - Vector2(100, 16)), marker["text"],
		Color(UiTheme.TEXT, alpha))


func _cross(at: Vector2, alpha: float) -> void:
	var dark := Color(0.04, 0.04, 0.06, 0.9 * alpha)
	for dir: Vector2 in [Vector2(16, 12), Vector2(16, -12)]:
		_marker_layer.draw_line(at - dir, at + dir, dark, 11.0, true)
	for dir: Vector2 in [Vector2(16, 12), Vector2(16, -12)]:
		_marker_layer.draw_line(at - dir, at + dir, Color("ff5a47", alpha), 6.0, true)


func _caption(center: Vector2, text: String, color: Color) -> void:
	if text == "":
		return
	var font: Font = UiTheme.FONT_BOLD
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x
	var at: Vector2 = center + Vector2(-width * 0.5, 0.0)
	_marker_layer.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, 8,
		Color(0.05, 0.04, 0.03, 0.95 * color.a))
	_marker_layer.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, color)
