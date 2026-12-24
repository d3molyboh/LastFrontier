# Глава через интерфейс: карта, выбор берега и предметов, финал. Исход боя подставляется.
# Тесты асинхронные: раннер должен делать await. Профили только временные.
extends "res://tests/test_case.gd"

const Helpers = preload("res://tests/battle_helpers.gd")
const ChapterMap = preload("res://game/chapter_map.gd")
const ItemChoice = preload("res://game/item_choice.gd")
const ChapterFinal = preload("res://game/chapter_final.gd")

const NOT_AWAITED: String = "тест не дошёл до конца (раннер не делает await?)"

var _dirs: Array[String] = []


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _temp_path() -> String:
	var dir: String = OS.get_temp_dir().path_join(
		"lf_chapter_%d_%s" % [Time.get_ticks_usec(), Crypto.new().generate_random_bytes(6).hex_encode()])
	DirAccess.make_dir_recursive_absolute(dir)
	_dirs.append(dir)
	return dir.path_join("profile.json")


func _start() -> void:
	errors.append(NOT_AWAITED)
	await _tree().process_frame


func _finish() -> void:
	for dir in _dirs:
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
	_dirs.clear()
	errors.erase(NOT_AWAITED)


func _app(path: String) -> Node:
	var app: Node = load("res://game/app.tscn").instantiate()
	app.profile_path = path
	_tree().root.add_child(app)
	return app


func _drop(app: Node) -> void:
	_tree().root.remove_child(app)
	app.free()


func _press(button: Button) -> void:
	assert_true(button.is_visible_in_tree() and not button.disabled, "кнопка доступна: " + button.text)
	if button.toggle_mode:
		button.button_pressed = true
	button.pressed.emit()


# Узел выбирается знаком на карте, затем действия идут из его карточки.
func _pick(app: Node, node: String) -> void:
	_press(app.screen.node_buttons[node])
	assert_eq(app.screen.selected_node, node)
	assert_true(app.screen.cards[node].visible, "карточка узла " + node)


func _play(app: Node, node: String) -> Node:
	_pick(app, node)
	_press(app.screen.play_buttons[node])
	var battle: Node = app.battle
	assert_true(battle != null and app.screen == null, "бой открыт вместо карты")
	# Кадры подаём вручную.
	battle.set_process(false)
	assert_eq(battle.mission_id, app.store.mission_for(node))
	assert_eq(battle.sim.items, app.store.chapter["items"])
	return battle


func _win(battle: Node, hero_dies: bool = false, gate_damage: int = 0, towers_lost: int = 0) -> void:
	var sim: RefCounted = battle.sim
	sim.wave_index = sim.mission["waves"].size() - 1
	sim.spawn_queue.clear()
	sim.towers_lost = towers_lost
	var queue: Array = []
	if hero_dies:
		queue.append(Helpers.hit("hero", 0, 100000.0))
	if gate_damage > 0:
		queue.append(Helpers.hit("gate", 0, float(gate_damage)))
	sim.apply_queue(queue)
	battle._process(0.0)


func _lose(battle: Node) -> void:
	battle.sim.apply_queue([Helpers.hit("gate", 0, 100.0)])
	battle._process(0.0)


func _take_item(app: Node, count: int) -> String:
	assert_true(app.screen is ItemChoice, "открыт выбор предмета")
	var choice: Control = app.screen
	assert_eq(choice.cards.size(), count)
	assert_eq(choice.bonus_label != null, count == 3, "отметка третьего варианта")
	assert_true(choice.confirm_button.disabled, "без карточки подтвердить нельзя")
	var id: String = choice.cards.keys().back()
	_press(choice.cards[id])
	assert_true(app.store.chapter["items"].size() < 2 and app.screen == choice, "нужно подтверждение")
	_press(choice.confirm_button)
	assert_true(id in app.store.chapter["items"])
	assert_true(app.screen is ChapterMap, "после выбора карта")
	return id


func _full_path(route: String) -> void:
	await _start()
	var path: String = _temp_path()
	var app: Node = _app(path)
	var map: Control = app.screen
	assert_true(map is ChapterMap, "приложение открывается картой")
	assert_false(map.play_buttons["gates"].disabled)
	assert_true(map.play_buttons["bridges"].disabled and map.play_buttons["siege"].disabled)
	assert_true(map.route_buttons[route].disabled, "берег до первой победы не выбирается")
	assert_false(map.final_button.visible)
	app.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _tree().process_frame
	assert_true(app.screen == map and app.battle == null, "«Назад» на карте ничего не делает")

	# Поражение не открывает узел.
	var battle: Node = _play(app, "gates")
	_lose(battle)
	assert_eq(battle.results_panel.map_button.text, "На карту")
	assert_true(battle.results_panel.goal_label.text.begins_with("Цель не выполнена"))
	_press(battle.results_panel.map_button)
	assert_true(app.battle == null and app.screen is ChapterMap)
	assert_eq(app.store.node_state("bridges"), "locked")

	# Победа с погибшим стражем и целью: три предмета.
	battle = _play(app, "gates")
	_win(battle, true)
	var panel: Control = battle.results_panel
	assert_eq(panel.title_label.text, "Победа · страж пал")
	assert_eq(panel.map_button.text, "К предметам")
	assert_true(panel.action_button.visible, "повтор остаётся")
	assert_eq(panel.goal_label.text, "Цель выполнена: Сохранить не меньше 8 HP ворот")
	assert_eq(panel.towers_label.text, "Потеряно башен: 0")
	_press(panel.map_button)
	assert_true(app.screen is ItemChoice)

	# Перезапуск до выбора: выбор на месте, набор тот же.
	var offered: Array = app.screen.cards.keys()
	_drop(app)
	app = _app(path)
	assert_true(app.screen is ItemChoice and app.screen.cards.keys() == offered)
	var first: String = _take_item(app, 3)

	# Перезапуск после выбора.
	_drop(app)
	app = _app(path)
	map = app.screen
	assert_true(map is ChapterMap)
	assert_eq(app.store.chapter["items"], [first])
	assert_eq(map.item_labels[0].text, app.balance["items"][first]["name"])
	assert_eq(map.state_labels["gates"].text, "Пройден, ворота 10/10")
	assert_true(map.play_buttons["bridges"].disabled, "берег не выбран")

	# Берег можно менять до прохождения.
	var other: String = "south" if route == "north" else "north"
	_pick(app, "bridges")
	_press(map.route_buttons[other])
	assert_eq(app.store.chapter["route"], other)
	_press(map.route_buttons[route])
	assert_eq(app.store.chapter["route"], route)

	battle = _play(app, "bridges")
	assert_eq(battle.mission_id, "bridges_" + route)
	_win(battle, false, 1, 1)
	assert_eq(battle.results_panel.towers_label.text, "Потеряно башен: 1")
	assert_true(battle.results_panel.goal_label.text.begins_with("Цель не выполнена"))
	_press(battle.results_panel.map_button)
	var second: String = _take_item(app, 2)
	assert_true(second != first)
	map = app.screen
	_pick(app, "bridges")
	assert_true(map.route_buttons[other].disabled, "пройденный берег не меняется")

	# Повтор узла не даёт предмет.
	battle = _play(app, "gates")
	_win(battle)
	assert_eq(battle.results_panel.map_button.text, "На карту")
	_press(battle.results_panel.map_button)
	assert_true(app.screen is ChapterMap)
	assert_eq(app.store.chapter["items"], [first, second])

	battle = _play(app, "siege")
	_win(battle, false, 3)
	panel = battle.results_panel
	assert_eq(panel.map_button.text, "Итоги главы")
	assert_false(panel.goal_label.visible, "у осады нет цели")
	_press(panel.map_button)
	assert_true(app.screen is ChapterFinal and app.battle == null)
	var final: Control = app.screen
	assert_eq(final.route_label.text, "Маршрут: " + app.balance["chapter"]["routes"][route]["name"])
	for id: String in [first, second]:
		assert_true(final.items_label.text.contains(app.balance["items"][id]["name"]))
	assert_eq(final.level_label.text, "Итоговый уровень стража: %d" % app.store.level)
	assert_eq(final.mission_labels.size(), 3)
	assert_eq(final.mission_labels["siege"].text, "Ворота 7/10. Страж выжил")
	_press(final.map_button)

	# Финал открывается и с карты, в том числе после перезапуска.
	_drop(app)
	app = _app(path)
	_press(app.screen.final_button)
	assert_true(app.screen is ChapterFinal)
	app.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _tree().process_frame
	assert_true(app.screen is ChapterMap)

	# Сброс с подтверждением, уровень остаётся.
	map = app.screen
	var level: int = app.store.level
	var xp: int = app.store.xp
	_press(map.reset_button)
	_press(map.dialog.keep_button)
	assert_false(map.dialog.visible)
	assert_true(app.store.chapter_finished(), "отмена не сбрасывает")
	_press(map.reset_button)
	_press(map.dialog.confirm_button)
	assert_eq(app.store.chapter["completed"], {})
	assert_eq(app.store.chapter["items"], [])
	assert_eq(app.store.level, level)
	assert_eq(app.store.xp, xp)
	assert_true(map.play_buttons["siege"].disabled)
	assert_false(map.final_button.visible)
	_drop(app)
	_finish()


func test_full_chapter_north() -> void:
	await _full_path("north")


func test_full_chapter_south() -> void:
	await _full_path("south")


# Все кнопки карты с самым высоким содержимым помещаются на экране.
func test_map_layout_fits() -> void:
	await _start()
	var root: Window = _tree().root
	var old_size: Vector2i = root.size
	var app: Node = _app(_temp_path())
	app.store.chapter = {"route": "south", "items": ["banner", "scout_boots"], "rewarded": ["gates", "bridges"],
		"pending": {}, "completed": {}}
	for node: String in ["gates", "bridges", "siege"]:
		app.store.chapter["completed"][node] = {"gate_hp": 10, "gate_max_hp": 10, "hero_alive": true,
			"goal_met": false, "mission_id": "bridges_south" if node == "bridges" else node}
	app.show_map()
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1280, 960)]:
		root.size = size
		for i in range(4):
			await _tree().process_frame
		var map: Control = app.screen
		var view := Rect2(Vector2.ZERO, map.get_viewport_rect().size)
		# Карточка видна только у выбранного узла: обходим все.
		for node: String in ["gates", "bridges", "siege"]:
			_press(map.node_buttons[node])
			for i in range(3):
				await _tree().process_frame
			var buttons: Array = [map.play_buttons[node], map.reset_button, map.final_button] \
				+ map.markers.values()
			if node == "bridges":
				buttons.append_array(map.route_buttons.values())
			for button: Button in buttons:
				assert_true(button.is_visible_in_tree(), "%s: кнопка не видна" % node)
				assert_true(view.encloses(button.get_global_rect()),
					"%s на %s: %s" % [button.text, size, button.get_global_rect()])
				assert_true(button.size.y >= 64.0, "высота кнопки")
	root.size = old_size
	_drop(app)
	_finish()


func test_pause_to_map_writes_nothing() -> void:
	await _start()
	var path: String = _temp_path()
	var app: Node = _app(path)
	var battle: Node = _play(app, "gates")
	battle.sim.start_wave()
	battle.sim.step()
	battle.pause_menu.open()
	_press(battle.pause_menu.map_button)
	assert_true(app.battle == null and app.screen is ChapterMap)
	assert_false(FileAccess.file_exists(path), "прогресс не писался")
	await _tree().process_frame
	assert_false(is_instance_valid(battle), "бой удалён")
	_drop(app)
	_finish()


func test_final_reset() -> void:
	await _start()
	var app: Node = _app(_temp_path())
	app.show_final()
	var final: Control = app.screen
	_press(final.reset_button)
	_press(final.dialog.confirm_button)
	assert_true(app.screen is ChapterMap)
	_drop(app)
	_finish()


# Аргументы командной строки проверяются отдельным процессом.
func _run_game(args: Array, frames: int) -> Array:
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--quit-after", str(frames), "--"] + args, output, true)
	return [code, "".join(output)]


func test_command_line_demo_and_profile() -> void:
	await _start()
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://game/app.tscn")
	var demo: Array = _run_game(["--demo=defeat", "--profile=" + _temp_path(), "--speed=60"], 20000)
	assert_eq(demo[0], 0)
	assert_true(String(demo[1]).contains("DEMO mode=defeat result=defeat"), demo[1])
	assert_false(String(demo[1]).contains("SCRIPT ERROR"), demo[1])
	# Повреждённый профиль переименовывается: значит, app.gd открыл именно этот файл.
	var path: String = _temp_path()
	FileAccess.open(path, FileAccess.WRITE).store_string("мусор")
	var plain: Array = _run_game(["--profile=" + path], 60)
	assert_eq(plain[0], 0)
	assert_true(FileAccess.file_exists(path + ".corrupt"), plain[1])
	assert_false(String(plain[1]).contains("SCRIPT ERROR"), plain[1])
	_finish()
