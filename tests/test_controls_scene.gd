# Управление одним пальцем на настоящей сцене: события идут через Viewport.push_input.
# Перетаскивание героя, «герой, затем точка», меню на поле, панели, подсказки.
extends "res://tests/test_case.gd"

const Helpers = preload("res://tests/battle_helpers.gd")
const Hud = preload("res://game/hud.gd")

const WIDE := Vector2i(1600, 720)
const HD := Vector2i(1280, 720)
const MISSIONS: Array[String] = ["gates", "bridges_north", "bridges_south", "siege"]

var tree: SceneTree
var root: Window
var main: Node
var _old_size: Vector2i
var _path: String


func _start(mission: String = "siege", window: Vector2i = HD) -> void:
	tree = Engine.get_main_loop() as SceneTree
	root = tree.root
	_old_size = root.size
	root.size = window
	_path = OS.get_temp_dir().path_join("lf_controls_%d.json" % Time.get_ticks_usec())
	Hud.move_hint_done = false
	Hud.build_hint_done = false
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	main.profile_path = _path
	main.mission_id = mission
	root.add_child(main)
	main.hold = true
	await _frames(2)


func _stop() -> void:
	main.queue_free()
	await _frames(1)
	root.size = _old_size
	DirAccess.remove_absolute(_path)


func _frames(count: int) -> void:
	for i in range(count):
		await tree.process_frame


func _touch(pos: Vector2, pressed: bool, index: int = 0, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * pos
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event)


func _move_finger(pos: Vector2, index: int = 0) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = root.get_final_transform() * pos
	root.push_input(event)


func _mouse(pos: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = root.get_final_transform() * pos
	event.pressed = pressed
	root.push_input(event)


func _mouse_move(pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * pos
	root.push_input(event)


func _tap(pos: Vector2) -> void:
	_touch(pos, true)
	_touch(pos, false)
	await _frames(2)


# Палец ставится в from, ведётся в to и остаётся на экране.
func _pull(from: Vector2, to: Vector2) -> void:
	_touch(from, true)
	_move_finger(from.lerp(to, 0.5))
	_move_finger(to)
	await _frames(1)


func _drag_and_drop(from: Vector2, to: Vector2) -> void:
	await _pull(from, to)
	_touch(to, false)
	await _frames(1)


func _at(cell: Vector2i) -> Vector2:
	return main.iso.to_screen(Vector2(cell))


func _hero(id: int = 0) -> Vector2:
	return main.battle_input.chest(main.sim.heroes[id])


func _portrait(id: int) -> Vector2:
	return main.hero_bar.portraits[id].get_global_rect().get_center()


func _target(id: int = 0) -> Vector2:
	var path: Array = main.sim.heroes[id].path
	return path.back() if not path.is_empty() else main.sim.heroes[id].pos


func _drag() -> Dictionary:
	return main.ui_state["drag"]


func _view() -> Rect2:
	return Rect2(Vector2.ZERO, main.get_viewport_rect().size)


func test_hero_is_caught_with_margin() -> void:
	await _start("gates")
	var input: Node = main.battle_input
	var chest: Vector2 = _hero()
	for offset: Vector2 in [Vector2(46, 0), Vector2(-46, 0), Vector2(0, -46), Vector2(0, 46)]:
		assert_eq(input.hero_at(chest + offset), 0, "запас %s" % offset)
	assert_eq(input.hero_at(chest + Vector2(60, 0)), -1)
	# Герой берётся раньше башни и клетки.
	main.sim.gold = 500
	var cell := Vector2i((main.sim.hero.pos).round()) + Vector2i(1, 0)
	main.sim.build(cell, "crossbow")
	await _tap(chest + Vector2(20, 10))
	assert_true(main.ui_state["armed"], "герой раньше клетки и башни")
	assert_eq(main.ui_state["selected_tower_id"], -1)
	await _tap(chest)
	assert_false(main.ui_state["armed"], "повторный тап снимает выбор")
	await _stop()


func test_drag_from_field_shows_path_and_orders() -> void:
	await _start()
	var cell := Vector2i(10, 4)
	await _pull(_hero(0), _at(cell))
	var drag: Dictionary = _drag()
	assert_eq(drag["kind"], "move")
	assert_eq(drag["cell"], cell)
	assert_eq(drag["path"], main.sim.map.hero_path(main.sim.hero.pos, cell), "настоящий путь")
	assert_eq(drag["range"], main.sim.hero.stats["melee_radius"])
	assert_false(main.sim.hero.moving, "пока палец на экране, приказа нет")
	_touch(_at(cell), false)
	await _frames(1)
	assert_true(_drag().is_empty())
	assert_eq(_target(0), Vector2(cell))
	assert_true(main.battle_input.marker["ok"])
	assert_eq(main.ui_state["selected_hero_id"], 0)
	assert_false(main.ui_state["armed"])
	assert_eq(main.ui_state["menu_cell"], null)
	await _stop()


func test_drag_from_portrait() -> void:
	await _start()
	for id: int in [1, 2]:
		var cell := Vector2i(9, 2 + id)
		await _pull(_portrait(id), _at(cell))
		assert_eq(_drag()["hero"], id)
		assert_eq(main.ui_state["selected_hero_id"], id, "тянущийся становится активным")
		var reach: float = main.balance["heroes"]["archer"]["shot"]["range"] if id == 1 \
			else main.balance["heroes"]["engineer"]["repair"]["radius"]
		assert_eq(_drag()["range"], reach, "радиус под целью")
		_touch(_at(cell), false)
		await _frames(1)
		assert_eq(_target(id), Vector2(cell))
	assert_false(main.sim.hero.moving, "страж не трогался")
	await _stop()


func test_drag_cancel() -> void:
	await _start()
	var far: Vector2 = _at(Vector2i(10, 4))
	# Вернулся на героя.
	await _pull(_hero(1), far)
	_move_finger(_hero(1))
	await _frames(1)
	assert_eq(_drag()["kind"], "cancel")
	_touch(_hero(1), false)
	await _frames(1)
	assert_false(main.sim.heroes[1].moving, "отмена на герое")
	assert_false(main.ui_state["armed"])
	# Вернулся на портрет.
	await _pull(_portrait(1), far)
	await _drag_to_end(_portrait(1))
	assert_false(main.sim.heroes[1].moving, "отмена на портрете")
	await _stop()


func test_neighbour_cells_are_not_cancel() -> void:
	await _start("gates")
	var here := Vector2i(main.sim.hero.pos)
	for step: Vector2i in [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		await _drag_and_drop(_hero(0), _at(here + step))
		assert_eq(_target(0), Vector2(here + step), "сосед %s" % step)
		main.sim.hero.path.clear()
		main.sim.hero.moving = false
		await _frames(1)
	await _stop()


func test_threshold_and_second_finger() -> void:
	await _start()
	var far: Vector2 = _at(Vector2i(10, 4))
	# Меньше 14 px — тап, не перетаскивание.
	_touch(_hero(2), true)
	_move_finger(_hero(2) + Vector2(12, 0))
	assert_true(_drag().is_empty(), "порог")
	_touch(_hero(2) + Vector2(12, 0), false)
	await _frames(1)
	assert_true(main.ui_state["armed"])
	assert_eq(main.ui_state["selected_hero_id"], 2)
	main.ui_state["armed"] = false
	# Второй палец не мешает первому.
	await _pull(_hero(0), far)
	_touch(_at(Vector2i(3, 2)), true, 1)
	_move_finger(_at(Vector2i(3, 6)), 1)
	_touch(_at(Vector2i(3, 6)), false, 1)
	await _frames(1)
	assert_eq(_drag()["cell"], Vector2i(10, 4))
	# Отменённое касание приказом не становится.
	_touch(far, false, 0, true)
	await _frames(1)
	assert_true(_drag().is_empty())
	assert_false(main.sim.hero.moving)
	await _stop()


func _drag_to_end(pos: Vector2) -> void:
	_move_finger(pos)
	_touch(pos, false)
	await _frames(1)


func test_drag_over_interface_and_refusal() -> void:
	await _start()
	# Палец проходит над кнопками паузы и старта волны и возвращается на поле.
	await _pull(_hero(0), main.hud.pause_button.get_global_rect().get_center())
	_move_finger(main.hud.start_button.get_global_rect().get_center())
	await _frames(1)
	assert_false(_drag().is_empty())
	_move_finger(_at(Vector2i(10, 4)))
	_touch(_at(Vector2i(10, 4)), false)
	await _frames(1)
	assert_eq(_target(0), Vector2(10, 4))
	assert_false(main.pause_menu.visible)
	# Отпустил над кнопкой: она не нажимается.
	await _drag_and_drop(_hero(0), main.hud.pause_button.get_global_rect().get_center())
	assert_false(main.pause_menu.visible, "перетаскивание не жмёт паузу")
	assert_eq(main.sim.wave_index, -1)
	# Стена: крест и причина у пальца, прежний приказ в силе.
	var before: Vector2 = _target(0)
	var wall := Vector2i(1, 2)
	await _pull(_hero(0), _at(wall))
	assert_false(_drag()["ok"])
	_touch(_at(wall), false)
	await _frames(1)
	assert_eq(_target(0), before)
	assert_false(main.battle_input.marker["ok"])
	assert_eq(main.battle_input.marker["text"], "Стена")
	assert_eq(main.battle_input.marker["at"], _at(wall))
	await _stop()


func test_drag_with_mouse() -> void:
	await _start()
	var cell := Vector2i(10, 4)
	_mouse(_hero(0), true)
	_mouse_move(_at(cell))
	await _frames(1)
	assert_eq(_drag()["cell"], cell)
	_mouse(_at(cell), false)
	await _frames(1)
	assert_eq(_target(0), Vector2(cell))
	await _stop()


func test_intercept_enemy_and_link_tower() -> void:
	await _start("gates")
	var input: Node = main.battle_input
	main.sim.start_wave()
	main.sim.spawn_enemy("infantry", 3.0)
	main.sim.drain_events()
	await _frames(2)
	var enemy: RefCounted = main.sim.enemies[0]
	var spot: Vector2 = main.iso.to_screen(main.units_view.enemy_anchor(enemy), 20.0)
	await _pull(_hero(0), spot)
	assert_eq(_drag()["kind"], "intercept")
	_touch(spot, false)
	await _frames(1)
	var cell := Vector2i(_target(0))
	assert_eq(main.sim.map.cell_class(cell), "road", "точка на дороге врага")
	var map: RefCounted = main.sim.map
	var dist: float = map.nearest_on_lane(Vector2(cell), 0)["dist"]
	var hero: RefCounted = main.sim.hero
	var walk: float = map.path_length(hero.pos, map.hero_path(hero.pos, cell)) / hero.stats["speed"]
	assert_true(dist >= enemy.dist, "впереди врага")
	assert_true(walk <= (dist - enemy.dist) / main.balance["enemies"]["infantry"]["speed"] + 0.001,
		"герой успевает раньше")
	# Догнать нельзя — идёт к самому врагу.
	enemy.dist = map.lane_length(0) - 0.5
	enemy.pos = map.pos_at(enemy.dist)
	hero.pos = Vector2(12, 0)
	assert_eq(input.intercept_cell(hero, enemy), Vector2i(enemy.pos.round()))
	# Сошедший с дороги враг — его клетка.
	enemy.mode = "attack_tower"
	assert_eq(input.intercept_cell(hero, enemy), Vector2i(enemy.pos.round()))
	main.sim.enemies.clear()

	# Страж, отпущенный на башне, связывается с ней.
	main.sim.gold = 500
	var id: int = main.sim.build(Vector2i(8, 4), "crossbow")["tower_id"]
	hero.pos = Vector2(4, 4)
	hero.path.clear()
	hero.moving = false
	await _frames(1)
	await _pull(_hero(0), _at(Vector2i(8, 4)))
	assert_eq(_drag()["kind"], "link")
	_touch(_at(Vector2i(8, 4)), false)
	await _frames(1)
	assert_eq(main.sim.link_target_id, id)
	assert_eq(main.ui_state["selected_tower_id"], -1, "карточка не открывается")
	assert_true(hero.moving)
	await _stop()


func test_hero_then_point_reaches_tower_and_grass() -> void:
	await _start()
	main.sim.gold = 500
	var id: int = main.sim.build(Vector2i(9, 3), "crossbow")["tower_id"]
	await _tap(_portrait(0))
	assert_true(main.ui_state["armed"] and main.hero_bar.portraits[0].armed > 0.0)
	await _tap(_at(Vector2i(9, 3)))
	assert_eq(main.sim.link_target_id, id)
	assert_false(main.ui_state["armed"])
	await _tap(_portrait(1))
	await _tap(_at(Vector2i(10, 5)))
	assert_eq(_target(1), Vector2(10, 5))
	assert_eq(main.ui_state["selected_hero_id"], 1, "остаётся активным")
	assert_false(main.ui_state["armed"])
	await _stop()


func test_three_heroes_together_are_picked_by_drawn_position() -> void:
	await _start()
	var chests: Array[Vector2] = [_hero(0), _hero(1), _hero(2)]
	for i in range(3):
		for k in range(i + 1, 3):
			assert_true(chests[i].distance_to(chests[k]) >= 40.0, "разнесены: %s" % [chests])
	for id: int in [2, 0, 1]:
		assert_eq(main.battle_input.hero_at(chests[id]), id)
		await _drag_and_drop(chests[id], _at(Vector2i(9, 2 + id)))
		assert_eq(_target(id), Vector2(9, 2 + id))
		main.sim.heroes[id].path.clear()
		main.sim.heroes[id].moving = false
		await _frames(1)
	await _stop()


func test_drag_dropped_by_pause_and_death() -> void:
	await _start()
	var far: Vector2 = _at(Vector2i(10, 4))
	await _pull(_hero(1), far)
	main.sim.resolve_damage([Helpers.hit("hero", 1, 9999.0)])
	main._dispatch_events()
	await _frames(1)
	assert_true(_drag().is_empty(), "павший не тащится")
	_touch(far, false)
	await _frames(1)
	assert_eq(main.ui_state["menu_cell"], null)
	await _pull(_hero(0), far)
	main.pause_menu.open()
	await _frames(1)
	assert_true(_drag().is_empty())
	_touch(far, false)
	main.pause_menu.close()
	await _frames(1)
	assert_false(main.sim.hero.moving, "на паузе приказа нет")
	await _stop()


# Клетки в центре и у каждого края поля.
func _menu_cells() -> Array[Vector2i]:
	var free: Array[Vector2i] = []
	for y in range(main.sim.map.height):
		for x in range(main.sim.map.width):
			if main.sim.map.cell_class(Vector2i(x, y)) == "free":
				free.append(Vector2i(x, y))
	var picks: Array[Vector2i] = []
	for score: Callable in [
			func(c: Vector2i) -> float: return -_at(c).distance_to(_view().get_center()),
			func(c: Vector2i) -> float: return -_at(c).x,
			func(c: Vector2i) -> float: return _at(c).x,
			func(c: Vector2i) -> float: return -_at(c).y,
			func(c: Vector2i) -> float: return _at(c).y]:
		var best: Vector2i = free[0]
		for cell: Vector2i in free:
			if score.call(cell) > score.call(best):
				best = cell
		picks.append(best)
	return picks


func _check_buttons(buttons: Array, cell: Vector2i, where: String) -> void:
	for i in range(buttons.size()):
		var rect: Rect2 = buttons[i].get_global_rect()
		assert_true(rect.size.x >= 72.0 and rect.size.y >= 72.0, "%s: мелкая %s" % [where, rect])
		assert_true(_view().encloses(rect), "%s: за экраном %s" % [where, rect])
		assert_false(rect.has_point(_at(cell)), "%s: накрыта своя клетка" % where)
		for k in range(i + 1, buttons.size()):
			var other: Rect2 = buttons[k].get_global_rect()
			# Круглые — по расстоянию между центрами, прямоугольные — по краям.
			var tight: bool = rect.get_center().distance_to(other.get_center()) \
				< rect.size.x + 10.0 if buttons[i] is BaseButton and is_equal_approx(rect.size.x, rect.size.y) \
				else rect.grow(4.9).intersects(other.grow(4.9))
			assert_false(tight, "%s: кнопки тесно %s %s" % [where, rect, other])


func test_menus_stay_on_screen() -> void:
	for window: Vector2i in [HD, WIDE]:
		await _start("siege", window)
		var menu: Control = main.field_menu
		main.sim.gold = 100000
		for cell: Vector2i in _menu_cells():
			var where: String = "%s %s" % [window, cell]
			main.battle_input.open_build(cell)
			await _frames(2)
			var buttons: Array = menu.build_buttons.values() + [menu.here_button]
			_check_buttons(buttons, cell, where)
			# Постоянные панели кнопками стройки не накрываются.
			for button: Control in buttons:
				for panel: Control in [main.hud.wave_panel, main.hud.controls, main.hud.top_panel,
						main.hero_bar.column]:
					var hidden: Rect2 = button.get_global_rect().intersection(panel.get_global_rect())
					assert_true(hidden.get_area() < 600.0, "%s: кнопка на панели %s" % [where,
						button.get_global_rect()])
			for type: String in menu.build_buttons:
				main.battle_input.choose_type(type)
				await _frames(2)
				var info: Rect2 = menu.info.get_global_rect()
				assert_true(_view().encloses(info), "%s: сведения за экраном %s" % [where, info])
				assert_false(info.has_point(_at(cell)), "%s: сведения на клетке" % where)
				for button: Control in buttons:
					assert_false(info.intersects(button.get_global_rect()),
						"%s: сведения на кнопке" % where)
			main.battle_input.cancel_build()
			var id: int = main.sim.build(cell, "ballista")["tower_id"]
			main.battle_input.open_card(id)
			for level in [1, 4, 5]:
				while main.sim.towers.back().level < level:
					main.sim.upgrade(id, "siege" if main.sim.towers.back().level == 4 else "")
				await _frames(3)
				var card: Rect2 = menu.card.get_global_rect()
				assert_true(_view().encloses(card), "%s ур.%d: карточка %s" % [where, level, card])
				assert_false(card.intersects(menu.cell_rect(cell)),
					"%s ур.%d: карточка на башне %s" % [where, level, card])
				var shown: Array = menu.branch_buttons.values() if level == 4 \
					else [menu.upgrade_button, menu.link_button]
				_check_buttons(shown, cell, "%s ур.%d" % [where, level])
			main.battle_input.close_card()
		await _stop()


# Постоянные панели не лежат на клетках поля; карта закрывает весь экран.
func test_field_is_large_and_clear_of_panels() -> void:
	for window: Vector2i in [HD, WIDE]:
		for mission: String in MISSIONS:
			await _start(mission, window)
			await _frames(2)
			var map: RefCounted = main.sim.map
			var panels: Array = [main.hud.top_panel, main.hud.controls, main.hud.wave_panel,
				main.hero_bar.column]
			if main.hud.goal_panel.visible:
				panels.append(main.hud.goal_panel)
			var top: float = INF
			var bottom: float = -INF
			for y in range(map.height):
				for x in range(map.width):
					var cell := Vector2i(x, y)
					for point: Vector2 in main.iso.diamond(Vector2(cell)):
						top = minf(top, point.y)
						bottom = maxf(bottom, point.y)
					if map.cell_class(cell) in ["wall", "water"]:
						continue
					for panel: Control in panels:
						assert_false(panel.get_global_rect().has_point(_at(cell)),
							"%s %s: клетка %s под панелью %s" % [mission, window, cell,
								panel.get_global_rect()])
			assert_true(bottom - top >= _view().size.y * 0.82,
				"%s: поле низкое %f" % [mission, bottom - top])
			for lane in range(map.lane_count()):
				var sign_rect: Rect2 = main.units_view.warning_rect(lane, 3)
				assert_true(_view().encloses(sign_rect), "%s: знак %s" % [mission, sign_rect])
				for panel: Control in panels:
					assert_false(sign_rect.intersects(panel.get_global_rect()),
						"%s %s: знак под панелью %s" % [mission, window, sign_rect])
			var picture: Rect2 = main.field_view.sprites.dest_rect("maps/" + mission,
				main.iso.to_screen(Vector2.ZERO), main.iso.zoom)
			assert_true(picture.encloses(_view()), "%s %s: карта %s" % [mission, window, picture])
			await _stop()


func test_first_battle_hints() -> void:
	await _start("gates")
	var hints: Control = main.hud.hints
	var texts: Callable = func() -> Array:
		return hints.items.map(func(item: Dictionary) -> String: return item["text"])
	await _frames(2)
	assert_eq(texts.call(), [Hud.MOVE_HINT, Hud.BUILD_HINT])
	await _drag_and_drop(_hero(0), _at(Vector2i(7, 6)))
	await _frames(2)
	assert_eq(texts.call(), [Hud.BUILD_HINT], "после первого приказа")
	main.battle_input.open_build(Vector2i(8, 4))
	main.battle_input.choose_type("crossbow")
	main.battle_input.choose_type("crossbow")
	await _frames(2)
	assert_eq(texts.call(), [], "после первой постройки")
	main.restart()
	await _frames(2)
	assert_eq(texts.call(), [], "в этой сессии больше не показываются")
	await _stop()
