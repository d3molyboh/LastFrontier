# Ввод на настоящей сцене: касание и мышь через Input.parse_input_event.
extends "res://tests/test_case.gd"

const Helpers = preload("res://tests/battle_helpers.gd")
const Strategies = preload("res://tools/strategies.gd")

const WINDOW := Vector2i(1280, 720)
const BUILD := Vector2i(8, 4)
const BUILD_2 := Vector2i(9, 5)
const ROAD := Vector2i(7, 6)
const WALL := Vector2i(2, 4)
const GROUND := Vector2i(5, 4)
const GROUND_2 := Vector2i(6, 3)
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
	assert_true(size.x >= 56.0 and size.y >= 56.0, "мелкая кнопка «%s» %s" % [button.text, size])
	_tap(button.get_global_rect().get_center(), touch)
	await _frames(2)


func _hero_target() -> Vector2:
	var path: Array = main.sim.hero.path
	return path[path.size() - 1] if not path.is_empty() else main.sim.hero.pos


func _selected() -> int:
	return main.ui_state["selected_tower_id"]


func _preview_cell() -> Variant:
	return (main.ui_state["build_preview"] as Dictionary).get("cell")


func test_orders_touch_and_mouse() -> void:
	await _start()
	main.hold = true
	for touch: bool in [true, false]:
		_tap(_at(GROUND), touch)
		assert_eq(_hero_target(), Vector2(GROUND), "приказ, касание=%s" % touch)
		assert_true(main.battle_input.marker["ok"], "маркер приказа")
		_tap(_at(GROUND_2), touch)
		assert_eq(_hero_target(), Vector2(GROUND_2), "повторный приказ, касание=%s" % touch)
		_tap(_at(WALL), touch)
		assert_eq(_hero_target(), Vector2(GROUND_2), "стена не меняет приказ")
		assert_false(main.battle_input.marker["ok"], "крестик")
		assert_eq(main.battle_input.marker["text"], "Стена")

	# Действие по отпусканию; перетаскивание дальше 24 px приказом не считается.
	_touch(_at(GROUND), true)
	assert_eq(_hero_target(), Vector2(GROUND_2), "по нажатию ничего")
	_drag(_at(GROUND) + Vector2(40, 0))
	_touch(_at(GROUND) + Vector2(40, 0), false)
	assert_eq(_hero_target(), Vector2(GROUND_2), "сдвиг пальца")
	_mouse(_at(GROUND), true)
	_move(_at(GROUND) + Vector2(40, 0))
	_mouse(_at(GROUND), false)
	assert_eq(_hero_target(), Vector2(GROUND_2), "сдвиг мыши")

	# Второй палец игнорируется.
	_touch(_at(GROUND), true, 1)
	_touch(_at(GROUND), false, 1)
	assert_eq(_hero_target(), Vector2(GROUND_2), "второй палец")
	await _stop()


func test_one_action_per_press() -> void:
	await _start()
	main.hold = true
	assert_true(Input.is_emulating_mouse_from_touch(), "эмуляция мыши включена")
	var pressed: Array = [0]
	main.tower_panel.build_button.pressed.connect(func() -> void: pressed[0] += 1)
	for touch: bool in [true, false]:
		var before: Vector2 = _hero_target()
		await _press_button(main.tower_panel.build_button, touch)
		assert_true(main.battle_input.build_mode, "режим открыт")
		assert_eq(_hero_target(), before, "кнопка не двигает стража")
		await _press_button(main.tower_panel.cancel_button, touch)
		assert_false(main.battle_input.build_mode, "режим отменён")
		assert_eq(_hero_target(), before, "«Отмена» не двигает стража")
	assert_eq(pressed[0], 2, "по одному срабатыванию кнопки")
	# Касание поля: эмулированная мышь не добавляет второе действие.
	var builds: Array = [0]
	await _press_button(main.tower_panel.build_button, true)
	_tap(_at(BUILD), true)
	builds[0] = main.sim.towers.size()
	assert_eq(builds[0], 0, "первый тап — только предпросмотр")
	await _stop()


func test_build_touch() -> void:
	await _start()
	main.hold = true
	await _press_button(main.tower_panel.build_button, true)
	_tap(_at(BUILD), true)
	await _frames(1)
	assert_eq(_preview_cell(), BUILD)
	assert_eq(main.sim.gold, 100)
	assert_true(main.tower_panel.confirm_button.visible, "кнопка «Построить»")
	_tap(_at(BUILD_2), true)
	assert_eq(_preview_cell(), BUILD_2, "другая клетка переносит предпросмотр")
	assert_eq(main.sim.towers.size(), 0)

	# Дорога: ничего не меняется, режим остаётся.
	var state: Variant = Helpers.snapshot(main.sim)
	_tap(_at(ROAD), true)
	_tap(_at(ROAD), true)
	await _frames(2)
	assert_eq(Helpers.snapshot(main.sim), state, "тап на дорогу")
	assert_true(main.battle_input.build_mode)
	assert_eq(main.tower_panel.mode_label.text, "Нельзя: здесь дорога · цена 80")
	assert_true(main.tower_panel.confirm_button.disabled)

	# Перетаскивание двигает предпросмотр и не строит.
	_touch(_at(ROAD), true)
	_drag(_at(BUILD))
	assert_eq(_preview_cell(), BUILD, "предпросмотр за пальцем")
	_touch(_at(BUILD), false)
	assert_eq(main.sim.towers.size(), 0, "после перетаскивания не строим")

	_tap(_at(BUILD), true)
	assert_eq(main.sim.towers.size(), 1, "второй тап строит")
	assert_eq(main.sim.gold, 20)
	assert_false(main.battle_input.build_mode)
	assert_eq(_selected(), main.sim.towers[0].id, "открыта карточка новой башни")

	# Без денег режим не открывается.
	await _press_button(main.tower_panel.close_button, true)
	await _press_button(main.tower_panel.build_button, true)
	assert_false(main.battle_input.build_mode)
	assert_eq(main.tower_panel.build_button.text, "Арбалет · 80 · не хватает 60")

	# Кнопка «Построить» и отказ, если золото кончилось до подтверждения.
	main.sim.gold = 80
	await _press_button(main.tower_panel.build_button, true)
	_tap(_at(BUILD_2), true)
	main.sim.gold = 50
	await _frames(1)
	assert_eq(main.tower_panel.mode_label.text, "Нельзя: не хватает 30 · цена 80")
	_tap(_at(BUILD_2), true)
	assert_eq(main.sim.towers.size(), 1)
	assert_eq(main.sim.gold, 50)
	main.sim.gold = 80
	await _press_button(main.tower_panel.confirm_button, true)
	assert_eq(main.sim.towers.size(), 2)
	assert_eq(main.sim.gold, 0)
	await _stop()


func test_build_mouse() -> void:
	await _start()
	main.hold = true
	await _press_button(main.tower_panel.build_button, false)
	_move(_at(BUILD))
	assert_eq(_preview_cell(), BUILD, "предпросмотр под курсором")
	var state: Variant = Helpers.snapshot(main.sim)
	_tap(_at(ROAD), false)
	assert_eq(Helpers.snapshot(main.sim), state, "клик по дороге")
	assert_true(main.battle_input.build_mode)
	_mouse(_at(ROAD), true, MOUSE_BUTTON_RIGHT)
	_mouse(_at(ROAD), false, MOUSE_BUTTON_RIGHT)
	assert_false(main.battle_input.build_mode, "правая кнопка")
	assert_true((main.ui_state["build_preview"] as Dictionary).is_empty())

	await _press_button(main.tower_panel.build_button, false)
	_key(KEY_ESCAPE)
	assert_false(main.battle_input.build_mode, "Esc")
	assert_false(main.pause_menu.visible, "Esc в режиме постройки не ставит паузу")

	await _press_button(main.tower_panel.build_button, false)
	_tap(_at(BUILD), false)
	assert_eq(main.sim.towers.size(), 1, "клик строит сразу")
	assert_eq(_selected(), main.sim.towers[0].id)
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
		assert_true(rect.size.x >= 48.0 and rect.size.y >= 48.0, "цель не меньше 48 px")
		# Верх фигуры лежит над соседней клеткой земли: башня важнее.
		var top := Vector2(rect.get_center().x, rect.position.y + 4.0)
		assert_true(main.iso.cell_at(top) != BUILD)
		_tap(top, touch)
		assert_eq(_selected(), id, "выбор по фигуре, касание=%s" % touch)
		assert_eq(_hero_target(), Vector2(main.sim.map.hero_start), "выбор не двигает стража")
		await _frames(2)
		var panel: Control = main.tower_panel
		assert_eq(panel.upgrade_button.text, "Улучшить · 60")
		assert_true(panel.card_stats.text.contains("Урон 9 → 13"), panel.card_stats.text)
		var view: Vector2 = main.get_viewport_rect().size
		var card: Rect2 = panel.card.get_global_rect()
		assert_true(card.position.y >= view.y - 96.0 and card.end.y <= view.y and card.end.x <= view.x,
			"карточка в нижней полосе: %s" % card)

		await _press_button(panel.upgrade_button, touch)
		assert_eq(main.sim.towers[0].level, 2, "улучшение")
		assert_eq(main.sim.gold, 60, "ровно одно списание")
		assert_eq(panel.upgrade_button.text, "Макс. уровень")
		assert_true(panel.upgrade_button.disabled)

		await _press_button(panel.link_button, touch)
		assert_eq(main.sim.link_target_id, id, "связь")
		assert_eq(panel.link_button.text, "Разорвать связь")
		assert_eq(panel.card_status.text, "Идёт к башне")
		for i in range(150):
			main.sim.step()
		await _frames(1)
		assert_eq(panel.card_status.text, "Связь активна")
		await _press_button(panel.link_button, touch)
		assert_eq(main.sim.link_target_id, -1, "разрыв")

		# Тап по земле при открытой карточке: закрыть и отдать приказ.
		_tap(_at(GROUND), touch)
		assert_eq(_selected(), -1)
		assert_eq(_hero_target(), Vector2(GROUND))
		_tap(_at(BUILD), touch)
		await _press_button(panel.close_button, touch)
		assert_eq(_selected(), -1, "кнопка закрытия")
		await _stop()


func test_dead_hero() -> void:
	await _start()
	main.hold = true
	main.sim.resolve_damage([Helpers.hit("hero", 0, 9999.0)])
	_tap(_at(GROUND), true)
	assert_true(main.sim.hero.path.is_empty())
	assert_eq(main.battle_input.marker["text"], "Страж пал")
	await _press_button(main.tower_panel.build_button, true)
	_tap(_at(BUILD), true)
	_tap(_at(BUILD), true)
	assert_eq(main.sim.towers.size(), 1, "стройка работает")
	await _frames(2)
	assert_true(main.tower_panel.link_button.disabled, "связь недоступна")
	assert_eq(main.tower_panel.card_status.text, "Страж пал")
	await _press_button_disabled(main.tower_panel.link_button)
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
	_tap(_at(GROUND), true)
	await _frames(20)
	await _press_button(main.tower_panel.build_button, true)
	await _press_button(main.hud.pause_button, true)
	assert_true(main.pause_menu.visible and main.sim.paused, "пауза")
	assert_false(main.battle_input.build_mode, "пауза отменяет постройку")
	assert_false(main.pause_menu.last_button.visible, "итогов ещё нет")
	var state: Variant = Helpers.snapshot(main.sim)
	var time: float = main.sim.time
	await _frames(60)
	_tap(_at(SIDE), true)
	_tap(_at(SIDE), false)
	await _frames(2)
	assert_eq(Helpers.snapshot(main.sim), state, "на паузе ничего не меняется")
	assert_eq(_selected(), -1)

	await _press_button(main.pause_menu.resume_button, true)
	assert_false(main.sim.paused)
	# После секунды паузы за пару кадров проходит лишь несколько шагов (A9).
	assert_true(main.sim.time > time and main.sim.time - time < 0.25, "скачок %f" % (main.sim.time - time))
	assert_eq(_hero_target() == Vector2(SIDE), false, "нажатие по паузе не стало приказом")

	# Подтверждение перезапуска.
	await _press_button(main.hud.pause_button, false)
	await _press_button(main.pause_menu.restart_button, false)
	assert_true(main.pause_menu.confirm.visible)
	await _press_button(main.pause_menu.keep_button, false)
	assert_true(main.pause_menu.menu.visible and main.sim.wave_index == 0)
	await _press_button(main.pause_menu.restart_button, false)
	await _press_button(main.pause_menu.confirm_button, false)
	assert_false(main.pause_menu.visible)
	assert_eq(main.sim.wave_index, -1, "новая попытка")
	assert_false(main.sim.paused)
	await _stop()
	Engine.max_fps = old_fps


func test_back_and_finish() -> void:
	await _start()
	main.hold = true
	main.sim.gold = 200
	await _press_button(main.tower_panel.build_button, true)
	_go_back()
	assert_false(main.battle_input.build_mode, "«Назад»: режим постройки")
	assert_false(main.pause_menu.visible)
	main.sim.build(BUILD)
	_tap(_at(BUILD), true)
	_go_back()
	assert_eq(_selected(), -1, "«Назад»: карточка")
	assert_false(main.pause_menu.visible)
	_go_back()
	assert_true(main.pause_menu.visible and main.sim.paused, "«Назад»: пауза")
	_go_back()
	assert_false(main.pause_menu.visible or main.sim.paused, "«Назад»: продолжить")
	_key(KEY_ESCAPE)
	assert_true(main.pause_menu.visible, "Esc: пауза")
	_key(KEY_ESCAPE)
	assert_false(main.pause_menu.visible)

	# Финал сбрасывает режим и карточку.
	_tap(_at(BUILD), true)
	main.sim.apply_queue([Helpers.hit("gate", 0, 999.0)])
	main.hold = false
	await _frames(3)
	assert_eq(_selected(), -1)
	assert_false(main.battle_input.build_mode)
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
