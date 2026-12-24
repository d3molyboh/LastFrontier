# Ввод на настоящей сцене: касание и мышь через Input.parse_input_event.
extends "res://tests/test_case.gd"

const Helpers = preload("res://tests/battle_helpers.gd")
const Strategies = preload("res://tools/strategies.gd")
const Hud = preload("res://game/hud.gd")

const WINDOW := Vector2i(1280, 720)
const BUILD := Vector2i(8, 4)
const BUILD_2 := Vector2i(9, 5)
const ROAD := Vector2i(7, 6)
const WALL := Vector2i(2, 4)
const GROUND := Vector2i(5, 4)
const GROUND_2 := Vector2i(6, 3)
const ROAD_2 := Vector2i(7, 2)
const ROAD_3 := Vector2i(10, 4)
# Края дороги: здесь застава недопустима, тап сразу ведёт героя.
const EDGE := Vector2i(3, 6)
const EDGE_2 := Vector2i(1, 2)
# Свободная земля в стороне от меню паузы.
const SIDE := Vector2i(1, 6)

var tree: SceneTree
var root: Window
var main: Node
var _old_size: Vector2i
var _path: String


func _start() -> void:
	tree = Engine.get_main_loop() as SceneTree
	root = tree.root
	_old_size = root.size
	root.size = WINDOW
	_path = OS.get_temp_dir().path_join("lf_input_%d.json" % Time.get_ticks_usec())
	Hud.move_hint_done = false
	Hud.build_hint_done = false
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	main.profile_path = _path
	root.add_child(main)
	await _frames(2)


func _stop() -> void:
	main.queue_free()
	await _frames(1)
	root.size = _old_size
	DirAccess.remove_absolute(_path)


func _frames(count: int) -> void:
	for i in range(count):
		await tree.process_frame


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _touch(pos: Vector2, pressed: bool, index: int = 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * pos
	event.pressed = pressed
	_send(event)


func _drag(pos: Vector2, index: int = 0) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = root.get_final_transform() * pos
	_send(event)


func _mouse(pos: Vector2, pressed: bool, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = root.get_final_transform() * pos
	event.global_position = event.position
	event.pressed = pressed
	_send(event)


func _move(pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * pos
	event.global_position = event.position
	_send(event)


# Короткое нажатие: нажатие и отпускание в одном кадре.
func _tap(pos: Vector2, touch: bool) -> void:
	if touch:
		_touch(pos, true)
		_touch(pos, false)
	else:
		_move(pos)
		_mouse(pos, true)
		_mouse(pos, false)


func _at(cell: Vector2i) -> Vector2:
	return main.iso.to_screen(Vector2(cell))


func _press_button(button: Button, touch: bool) -> void:
	await _frames(2)
	assert_true(button.is_visible_in_tree(), "кнопка «%s» не видна" % button.text)
	var size: Vector2 = button.get_global_rect().size
	assert_true(size.x >= 64.0 and size.y >= 64.0, "мелкая кнопка «%s» %s" % [button.text, size])
	_tap(button.get_global_rect().get_center(), touch)
	await _frames(2)


func _hero_target() -> Vector2:
	var path: Array = main.sim.hero.path
	return path[path.size() - 1] if not path.is_empty() else main.sim.hero.pos


func _selected() -> int:
	return main.ui_state["selected_tower_id"]


func _preview_cell() -> Variant:
	return (main.ui_state["build_preview"] as Dictionary).get("cell")


func _menu_cell() -> Variant:
	return main.ui_state["menu_cell"]


func _build_button(type: String = "crossbow") -> Button:
	return main.field_menu.build_buttons[type]


func _hero_at_screen() -> Vector2:
	return main.battle_input.chest(main.sim.hero)


func test_orders_touch_and_mouse() -> void:
	await _start()
	main.hold = true
	for touch: bool in [true, false]:
		# Тап по краю дороги без выбора: идёт активный герой.
		_tap(_at(EDGE), touch)
		assert_eq(_hero_target(), Vector2(EDGE), "приказ, касание=%s" % touch)
		assert_true(main.battle_input.marker["ok"], "маркер приказа")
		_tap(_at(EDGE_2), touch)
		assert_eq(_hero_target(), Vector2(EDGE_2), "повторный приказ, касание=%s" % touch)
		_tap(_at(WALL), touch)
		assert_eq(_hero_target(), Vector2(EDGE_2), "стена не меняет приказ")
		assert_false(main.battle_input.marker["ok"], "крестик")
		assert_eq(main.battle_input.marker["text"], "Стена")
		# Трава без выбора героя — меню стройки, а не приказ.
		_tap(_at(GROUND), touch)
		assert_eq(_menu_cell(), GROUND)
		assert_eq(_hero_target(), Vector2(EDGE_2), "трава не двигает стража")
		main.battle_input.cancel_build()
		# Герой, затем точка: годится и трава.
		_tap(_hero_at_screen(), touch)
		assert_true(main.ui_state["armed"], "ждёт точку")
		_tap(_at(GROUND), touch)
		assert_eq(_hero_target(), Vector2(GROUND), "приказ на траву")
		assert_false(main.ui_state["armed"], "режим снят")
		assert_eq(_menu_cell(), null)

	# Действие по отпусканию; сдвиг дальше 14 px не с героя приказом не считается.
	_touch(_at(EDGE), true)
	assert_eq(_hero_target(), Vector2(GROUND), "по нажатию ничего")
	_drag(_at(EDGE) + Vector2(20, 0))
	_touch(_at(EDGE) + Vector2(20, 0), false)
	assert_eq(_hero_target(), Vector2(GROUND), "сдвиг пальца")
	_mouse(_at(EDGE), true)
	_move(_at(EDGE) + Vector2(20, 0))
	_mouse(_at(EDGE) + Vector2(20, 0), false)
	assert_eq(_hero_target(), Vector2(GROUND), "сдвиг мыши")
	# Меньше порога — обычный тап.
	_touch(_at(EDGE), true)
	_drag(_at(EDGE) + Vector2(10, 0))
	_touch(_at(EDGE) + Vector2(10, 0), false)
	assert_eq(_hero_target(), Vector2(EDGE), "дрожь пальца — всё ещё тап")

	# Второй палец игнорируется.
	_touch(_at(EDGE_2), true, 1)
	_touch(_at(EDGE_2), false, 1)
	assert_eq(_hero_target(), Vector2(EDGE), "второй палец")
	await _stop()


func test_one_action_per_press() -> void:
	await _start()
	main.hold = true
	assert_true(Input.is_emulating_mouse_from_touch(), "эмуляция мыши включена")
	var pressed: Array = [0]
	_build_button().pressed.connect(func() -> void: pressed[0] += 1)
	for touch: bool in [true, false]:
		var before: Vector2 = _hero_target()
		_tap(_at(BUILD), touch)
		await _press_button(_build_button(), touch)
		assert_eq(_preview_cell(), BUILD, "первый тап по кнопке — предпросмотр")
		assert_eq(main.sim.towers.size(), 0, "один тап не строит")
		assert_eq(_hero_target(), before, "кнопка не двигает стража")
		_tap(_at(EDGE), touch)
		assert_eq(_menu_cell(), null, "тап мимо закрывает меню")
		assert_eq(_hero_target(), before, "закрытие меню не двигает стража")
	assert_eq(pressed[0], 2, "по одному срабатыванию кнопки")
	await _stop()


func test_build_touch() -> void:
	await _start()
	main.hold = true
	var menu: Control = main.field_menu
	_tap(_at(BUILD), true)
	await _frames(2)
	assert_eq(_menu_cell(), BUILD)
	assert_true(_build_button().is_visible_in_tree() and menu.here_button.is_visible_in_tree())
	assert_eq(_build_button().price, 80)
	assert_false(menu.info.visible, "сведения — после выбора башни")
	await _press_button(_build_button(), true)
	assert_eq(_preview_cell(), BUILD)
	assert_eq(main.ui_state["build_preview"]["range"], 2.5)
	assert_true(main.ui_state["build_preview"]["ok"])
	assert_true(menu.info.visible)
	assert_eq(menu.info_title.text, "Арбалет · дальность 2,5")
	assert_eq(menu.info_stats.text, "Урон 9, выстр./с 1,25\nНажмите ещё раз: построить")
	assert_eq(main.sim.gold, 100)

	# Другая свободная клетка переносит меню, предпросмотр сбрасывается.
	_tap(_at(BUILD_2), true)
	assert_eq(_menu_cell(), BUILD_2)
	assert_eq(_preview_cell(), null)
	assert_eq(main.sim.towers.size(), 0)

	# Тап по дороге при открытом меню: только закрыть.
	var state: Variant = Helpers.snapshot(main.sim)
	_tap(_at(EDGE), true)
	await _frames(2)
	assert_eq(Helpers.snapshot(main.sim), state, "тап на дорогу")
	assert_eq(_menu_cell(), null)
	assert_false(_build_button().is_visible_in_tree())

	_tap(_at(BUILD), true)
	await _press_button(_build_button(), true)
	await _press_button(_build_button(), true)
	assert_eq(main.sim.towers.size(), 1, "второй тап по той же кнопке строит")
	assert_eq(main.sim.gold, 20)
	assert_eq(_menu_cell(), null, "меню закрылось")

	# Без денег: кнопка объясняет, но не строит.
	_tap(_at(BUILD_2), true)
	await _frames(2)
	assert_false(_build_button().affordable)
	await _press_button(_build_button(), true)
	assert_true(menu.info_stats.text.ends_with("Не хватает 60"), menu.info_stats.text)
	await _press_button(_build_button(), true)
	assert_eq(main.sim.towers.size(), 1)
	assert_eq(main.sim.gold, 20)
	assert_eq(main.battle_input.marker["text"], "Не хватает 60")

	# Золото кончилось между первым и вторым тапом.
	main.sim.gold = 80
	await _frames(2)
	assert_true(_build_button().affordable)
	main.battle_input.cancel_build()
	_tap(_at(BUILD_2), true)
	await _press_button(_build_button(), true)
	main.sim.gold = 50
	await _press_button(_build_button(), true)
	assert_eq(main.battle_input.marker["text"], "Не хватает 30")
	assert_eq(main.sim.towers.size(), 1)
	assert_eq(main.sim.gold, 50)
	main.sim.gold = 80
	await _press_button(_build_button(), true)
	assert_eq(main.sim.towers.size(), 2)
	assert_eq(main.sim.gold, 0)

	# «Сюда»: активный герой идёт на клетку меню.
	_tap(_at(GROUND), true)
	await _press_button(menu.here_button, true)
	assert_eq(_hero_target(), Vector2(GROUND))
	assert_eq(_menu_cell(), null)
	assert_eq(main.sim.towers.size(), 2)
	await _stop()


func test_build_mouse() -> void:
	await _start()
	main.hold = true
	_move(_at(BUILD))
	assert_eq(_menu_cell(), null, "наведение ничего не открывает")
	_tap(_at(BUILD), false)
	assert_eq(_menu_cell(), BUILD)
	_mouse(_at(ROAD), true, MOUSE_BUTTON_RIGHT)
	_mouse(_at(ROAD), false, MOUSE_BUTTON_RIGHT)
	assert_eq(_menu_cell(), null, "правая кнопка")

	_tap(_at(BUILD), false)
	_key(KEY_ESCAPE)
	assert_eq(_menu_cell(), null, "Esc")
	assert_false(main.pause_menu.visible, "Esc в меню стройки не ставит паузу")

	_tap(_at(BUILD), false)
	await _press_button(_build_button(), false)
	await _press_button(_build_button(), false)
	assert_eq(main.sim.towers.size(), 1, "два клика строят")
	assert_eq(_hero_target(), Vector2(main.sim.map.hero_start), "страж не двигался")
	await _stop()


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		_send(event)


func _go_back() -> void:
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)


func test_select_upgrade_link() -> void:
	for touch: bool in [true, false]:
		await _start()
		main.hold = true
		main.sim.gold = 200
		var id: int = main.sim.build(BUILD)["tower_id"]
		var rect: Rect2 = main.battle_input.tower_rect(BUILD)
		assert_true(rect.size.x >= 72.0 and rect.size.y >= 72.0, "цель не меньше 72 px")
		# Верх фигуры лежит над соседней клеткой земли: башня важнее.
		var top := Vector2(rect.get_center().x, rect.position.y + 4.0)
		assert_true(main.iso.cell_at(top) != BUILD)
		_tap(top, touch)
		assert_eq(_selected(), id, "выбор по фигуре, касание=%s" % touch)
		assert_eq(_hero_target(), Vector2(main.sim.map.hero_start), "выбор не двигает стража")
		await _frames(2)
		var panel: Control = main.field_menu
		assert_eq(panel.upgrade_button.text, "Улучшить · 60")
		assert_true(panel.card_stats.text.contains("Урон 9 → 13"), panel.card_stats.text)
		assert_eq(panel.card_health.text, "HP 100/100 → 120")
		var view := Rect2(Vector2.ZERO, main.get_viewport_rect().size)
		var card: Rect2 = panel.card.get_global_rect()
		assert_true(view.encloses(card), "карточка на экране: %s" % card)
		assert_false(card.intersects(panel.cell_rect(BUILD)), "не накрывает башню: %s" % card)
		assert_true(card.get_center().distance_to(_at(BUILD)) < 420.0, "рядом с башней")

		await _press_button(panel.upgrade_button, touch)
		assert_eq(main.sim.towers[0].level, 2, "улучшение")
		assert_eq(main.sim.gold, 60, "ровно одно списание")
		assert_eq(panel.upgrade_button.text, "Макс. уровень")
		assert_true(panel.upgrade_button.disabled)
		assert_eq(_selected(), id, "карточка осталась")

		await _press_button(panel.link_button, touch)
		assert_eq(main.sim.link_target_id, id, "связь")
		assert_eq(panel.link_button.text, "Разорвать")
		assert_eq(panel.card_status.text, "Страж идёт к башне")
		for i in range(150):
			main.sim.step()
		await _frames(1)
		assert_eq(panel.card_status.text, "Связь активна")
		await _press_button(panel.link_button, touch)
		assert_eq(main.sim.link_target_id, -1, "разрыв")

		# Тап по дороге при открытой карточке только закрывает её.
		var before: Vector2 = _hero_target()
		_tap(_at(ROAD), touch)
		assert_eq(_selected(), -1)
		assert_eq(_hero_target(), before)
		# Тап по траве — карточка сменяется меню стройки.
		_tap(_at(BUILD), touch)
		assert_eq(_selected(), id)
		# Клетка в стороне: страж после связи стоит у башни.
		_tap(_at(SIDE), touch)
		assert_eq(_selected(), -1)
		assert_eq(_menu_cell(), SIDE)
		await _stop()


func test_dead_hero() -> void:
	await _start()
	main.hold = true
	main.sim.resolve_damage([Helpers.hit("hero", 0, 9999.0)])
	_tap(_at(EDGE), true)
	assert_true(main.sim.hero.path.is_empty())
	assert_eq(main.battle_input.marker["text"], "Страж пал")
	_tap(_at(BUILD), true)
	await _press_button(_build_button(), true)
	await _press_button(_build_button(), true)
	assert_eq(main.sim.towers.size(), 1, "стройка работает")
	_tap(_at(BUILD), true)
	await _frames(2)
	assert_true(main.field_menu.link_button.disabled, "связь недоступна")
	assert_eq(main.field_menu.card_status.text, "Страж пал")
	await _press_button_disabled(main.field_menu.link_button)
	assert_eq(main.sim.link_target_id, -1)
	await _stop()


func _press_button_disabled(button: Button) -> void:
	_tap(button.get_global_rect().get_center(), true)
	await _frames(2)


func test_pause() -> void:
	var old_fps: int = Engine.max_fps
	Engine.max_fps = 60
	await _start()
	main.sim.start_wave()
	_tap(_at(ROAD), true)
	await _frames(20)
	_tap(_at(BUILD), true)
	await _press_button(main.hud.pause_button, true)
	assert_true(main.pause_menu.visible and main.sim.paused, "пауза")
	assert_eq(_menu_cell(), null, "пауза закрывает меню")
	assert_false(main.pause_menu.last_button.visible, "итогов ещё нет")
	var state: Variant = Helpers.snapshot(main.sim)
	var time: float = main.sim.time
	await _frames(60)
	_tap(_at(SIDE), true)
	_tap(_at(SIDE), false)
	await _frames(2)
	assert_eq(Helpers.snapshot(main.sim), state, "на паузе ничего не меняется")
	assert_eq(_selected(), -1)
	assert_eq(_menu_cell(), null)

	await _press_button(main.pause_menu.resume_button, true)
	assert_false(main.sim.paused)
	# После секунды паузы за пару кадров проходит лишь несколько шагов (A9).
	assert_true(main.sim.time > time and main.sim.time - time < 0.25, "скачок %f" % (main.sim.time - time))
	assert_eq(_menu_cell(), null, "нажатие по паузе не открыло меню")

	# Подтверждение перезапуска.
	await _press_button(main.hud.pause_button, false)
	await _press_button(main.pause_menu.restart_button, false)
	assert_true(main.pause_menu.confirm.visible)
	await _press_button(main.pause_menu.keep_button, false)
	assert_true(main.pause_menu.menu.visible and main.sim.wave_index == 0)
	main.battle_input.open_build(BUILD)
	main.ui_state["armed"] = true
	await _press_button(main.pause_menu.restart_button, false)
	await _press_button(main.pause_menu.confirm_button, false)
	assert_false(main.pause_menu.visible)
	assert_eq(main.sim.wave_index, -1, "новая попытка")
	assert_false(main.sim.paused)
	assert_eq(_menu_cell(), null, "перезапуск сбрасывает меню")
	assert_false(main.ui_state["armed"])
	await _stop()
	Engine.max_fps = old_fps


func test_back_and_finish() -> void:
	await _start()
	main.hold = true
	main.sim.gold = 200
	_tap(_at(BUILD_2), true)
	_go_back()
	assert_eq(_menu_cell(), null, "«Назад»: меню стройки")
	assert_false(main.pause_menu.visible)
	main.sim.build(BUILD)
	_tap(_at(BUILD), true)
	_go_back()
	assert_eq(_selected(), -1, "«Назад»: карточка")
	assert_false(main.pause_menu.visible)
	_tap(_hero_at_screen(), true)
	_go_back()
	assert_false(main.ui_state["armed"], "«Назад»: выбор точки")
	assert_false(main.pause_menu.visible)
	_go_back()
	assert_true(main.pause_menu.visible and main.sim.paused, "«Назад»: пауза")
	_go_back()
	assert_false(main.pause_menu.visible or main.sim.paused, "«Назад»: продолжить")
	_key(KEY_ESCAPE)
	assert_true(main.pause_menu.visible, "Esc: пауза")
	_key(KEY_ESCAPE)
	assert_false(main.pause_menu.visible)

	# Финал сбрасывает меню и карточку.
	_tap(_at(BUILD), true)
	assert_true(_selected() != -1)
	main.sim.apply_queue([Helpers.hit("gate", 0, 999.0)])
	main.hold = false
	await _frames(3)
	assert_eq(_selected(), -1)
	assert_eq(_menu_cell(), null)
	_go_back()
	assert_false(main.pause_menu.visible, "после финала паузы нет")

	# Restart сбрасывает, а в паузе появляется последний итог.
	main.restart()
	await _frames(2)
	main.pause_menu.open()
	await _press_button(main.pause_menu.last_button, true)
	assert_true(main.results_panel.visible, "последний итог")
	_go_back()
	assert_false(main.results_panel.visible)
	assert_true(main.pause_menu.visible and main.sim.paused)
	await _stop()


# Кадры боя подаются вручную с ровным delta.
func _run_frames(count: int) -> void:
	for i in range(count):
		main._process(1.0 / 60.0)


func test_speed_button() -> void:
	await _start()
	main.set_process(false)
	var button: Button = main.hud.speed_button
	assert_eq(button.text, "×1")
	assert_true(button.get_global_rect().end.x <= main.hud.pause_button.get_global_rect().position.x,
		"слева от паузы")
	main.sim.start_wave()
	for touch: bool in [true, false]:
		var before: Vector2 = _hero_target()
		await _press_button(button, touch)
		assert_eq(main.time_scale, 2.0, "касание=%s" % touch)
		assert_eq(button.text, "×2")
		assert_eq(button.arrows, 2, "отличается не только цветом")
		assert_eq(_hero_target(), before, "кнопка не двигает стража")
		await _press_button(button, touch)
		assert_eq(main.time_scale, 1.0)
		assert_eq(button.text, "×1")
		assert_eq(button.arrows, 1)
		assert_eq(_hero_target(), before)

	var start: float = main.sim.time
	_run_frames(120)
	var normal: float = main.sim.time - start
	await _press_button(button, true)
	start = main.sim.time
	_run_frames(120)
	assert_near(main.sim.time - start, normal * 2.0, 2.0 * main.sim.DT + 0.001, "вдвое быстрее")

	# Пауза и конец боя: кнопка не нажимается.
	main.pause_menu.open()
	await _frames(2)
	assert_true(button.disabled, "на паузе")
	main.pause_menu.close()
	await _frames(2)
	assert_false(button.disabled)
	main.sim.apply_queue([Helpers.hit("gate", 0, 999.0)])
	_run_frames(1)
	await _frames(2)
	assert_true(button.disabled, "после боя")

	# «Сыграть снова» скорость не сбрасывает.
	await _press_button(main.results_panel.action_button, true)
	assert_eq(main.sim.phase, "ready")
	assert_eq(main.time_scale, 2.0)
	assert_eq(button.text, "×2")
	assert_false(button.disabled)
	await _stop()


# Бой с командами по шагам sim; fast — с нажатой кнопкой ×2.
func _fight(fast: bool) -> Dictionary:
	await _start()
	main.set_process(false)
	if fast:
		await _press_button(main.hud.speed_button, true)
	var player := Strategies.new("mobile", "gate")
	main.sim_stepping.connect(func() -> void: player.tick(main.sim))
	player.tick(main.sim)
	main.sim.start_wave()
	var frames: int = 0
	while main.sim.phase != "finished" and frames < 40000:
		main._process(1.0 / 60.0)
		frames += 1
	var result: Dictionary = main.sim.outcome.duplicate()
	result.erase("attempt_id")
	result["hero_hp"] = main.sim.hero.hp
	result["frames"] = frames
	await _stop()
	return result


func test_speed_does_not_change_outcome() -> void:
	var normal: Dictionary = await _fight(false)
	var fast: Dictionary = await _fight(true)
	assert_true(normal.has("result"), "бой закончился")
	var ratio: float = float(normal["frames"]) / maxf(1.0, float(fast["frames"]))
	assert_near(ratio, 2.0, 0.01, "кадров вдвое меньше")
	normal.erase("frames")
	fast.erase("frames")
	assert_eq(fast, normal)


func test_road_menu_builds_barrier() -> void:
	for touch: bool in [true, false]:
		await _start()
		main.hold = true
		var menu: Control = main.field_menu
		var first: Dictionary = main.balance["towers"]["barrier"]["levels"][0]
		var second: Dictionary = main.balance["towers"]["barrier"]["levels"][1]
		var cost: int = first["cost"]
		var button: Button = menu.road_buttons["barrier"]
		main.sim.gold = 1000
		var start: Vector2 = _hero_target()
		_tap(_at(ROAD), touch)
		await _frames(2)
		assert_eq(_menu_cell(), ROAD)
		assert_eq(_hero_target(), start, "тап по дороге только открывает меню")
		assert_true(button.visible and menu.here_button.visible)
		assert_false(_build_button().visible, "на дороге башен нет")
		for each: Button in [button, menu.here_button]:
			var size: Vector2 = each.get_global_rect().size
			assert_true(size.x >= 72.0 and size.y >= 72.0, "кнопка %s" % size)
		assert_false(button.get_global_rect().intersects(menu.here_button.get_global_rect()))
		await _press_button(button, touch)
		assert_eq(main.sim.towers.size(), 0, "первый тап — предпросмотр")
		assert_eq(main.ui_state["build_preview"]["range"], 0.0, "у I уровня дальности нет")
		assert_eq(menu.info_title.text, "Застава")
		assert_eq(menu.info_stats.text, "Оглушает на %s с\nНажмите ещё раз: построить" % menu._number(first["stun"]))
		await _press_button(button, touch)
		assert_eq(main.sim.towers.size(), 1)
		assert_eq(main.sim.gold, 1000 - cost)

		# Карточка: «было → станет» и без «Связать».
		_tap(_at(ROAD), touch)
		await _frames(2)
		assert_eq(_selected(), main.sim.towers[0].id)
		assert_false(menu.link_button.visible)
		assert_eq(menu.card_stats.text,
			"Оглушение %s → %s с\nУрон нет → %s\nЦелей нет → %s\nДальность нет → %s\nУдаров/с нет → %s" % [
				first["stun"], second["stun"], second["damage"], second["targets"], second["range"],
				second["rate"]].map(menu._number))
		await _press_button(menu.upgrade_button, touch)
		await _press_button(menu.upgrade_button, touch)
		assert_eq(main.sim.towers[0].level, 2, "предел миссии")
		assert_eq(menu.upgrade_button.text, "Макс. уровень")

		# Вторая застава и «2 из 2».
		main.battle_input.close_card()
		main.sim.build(ROAD_2, "barrier")
		_tap(_at(ROAD_3), touch)
		await _frames(2)
		assert_eq(button.note, "2 из 2")
		await _press_button(button, touch)
		await _press_button(button, touch)
		assert_eq(main.sim.towers.size(), 2)
		assert_eq(main.battle_input.marker["text"], "Уже две заставы")
		# «Сюда» ведёт на клетку меню.
		await _press_button(menu.here_button, touch)
		assert_eq(_hero_target(), Vector2(ROAD_3))
		assert_eq(_menu_cell(), null)
		await _stop()


func test_road_tap_leads_when_armed_or_at_edge() -> void:
	await _start()
	main.hold = true
	_tap(_hero_at_screen(), true)
	_tap(_at(ROAD), true)
	assert_eq(_hero_target(), Vector2(ROAD), "ждал точку — идёт сразу")
	assert_eq(_menu_cell(), null)
	_tap(_at(EDGE), true)
	assert_eq(_hero_target(), Vector2(EDGE), "край дороги ведёт сразу")
	assert_eq(_menu_cell(), null)
	# Страж, посланный на заставу, просто идёт на её клетку.
	main.sim.gold = 1000
	main.sim.build(ROAD_2, "barrier")
	await _frames(2)
	_tap(_hero_at_screen(), true)
	_tap(_at(ROAD_2), true)
	assert_eq(_hero_target(), Vector2(ROAD_2))
	assert_eq(main.sim.link_target_id, -1, "с заставой не связываются")
	var plan: Dictionary = main.battle_input._plan(_at(ROAD_2), 0)
	assert_eq(plan["kind"], "move", "перетаскивание на заставу — просто идти")
	await _stop()
