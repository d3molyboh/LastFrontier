# Экран итогов в настоящей сцене боя. Тесты асинхронные: раннер должен делать await.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const ProfileStore = preload("res://save/profile_store.gd")
const Progression = preload("res://sim/progression.gd")
const Helpers = preload("res://tests/battle_helpers.gd")

const NOT_AWAITED: String = "тест не дошёл до конца (раннер не делает await?)"

var _balance: Dictionary = Balance.load_balance()
var _dirs: Array[String] = []


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _temp_path() -> String:
	var dir: String = OS.get_temp_dir().path_join(
		"lf_results_%d_%s" % [Time.get_ticks_usec(), Crypto.new().generate_random_bytes(6).hex_encode()])
	DirAccess.make_dir_recursive_absolute(dir)
	_dirs.append(dir)
	return dir.path_join("profile.json")


func _cleanup() -> void:
	for dir in _dirs:
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
	_dirs.clear()


# До первого кадра корень ещё не в дереве и _ready не вызывается.
func _start() -> void:
	errors.append(NOT_AWAITED)
	await _tree().process_frame


func _finish() -> void:
	_cleanup()
	errors.erase(NOT_AWAITED)


func _scene(path: String) -> Node:
	var main: Node = load("res://game/main.tscn").instantiate()
	main.profile_path = path
	_tree().root.add_child(main)
	# Кадры подаём вручную.
	main.set_process(false)
	return main


func _drop(main: Node) -> void:
	_tree().root.remove_child(main)
	main.free()


# Победа с заданным накопленным опытом; страж по желанию гибнет.
func _win(main: Node, mission_xp: int, hero_dies: bool = false) -> void:
	var sim: RefCounted = main.sim
	sim.wave_index = main.sim.mission["waves"].size() - 1
	sim.spawn_queue.clear()
	sim.mission_xp = mission_xp
	var queue: Array = [Helpers.hit("hero", 0, 100000.0)] if hero_dies else []
	for enemy: RefCounted in sim.enemies:
		queue.append(Helpers.hit("enemy", enemy.id, 100000.0))
		sim.mission_xp -= main.balance["enemies"][enemy.type]["xp"]
	sim.apply_queue(queue)
	main._process(0.0)


func _lose(main: Node) -> void:
	main.sim.mission_xp = 30
	main.sim.apply_queue([Helpers.hit("gate", 0, 100.0)])
	main._process(0.0)


func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


# Главная кнопка одна: крупнее и стоит последней.
func _is_main(panel: Control, button: Button) -> bool:
	var other: Button = panel.map_button if button == panel.action_button else panel.action_button
	return button.get_index() == 1 and button.custom_minimum_size.y > other.custom_minimum_size.y


func test_a5_record_is_saved_once_and_replay_starts_fresh() -> void:
	await _start()
	var path: String = _temp_path()
	var main: Node = _scene(path)
	var panel: Control = main.results_panel
	var seen_on_show: Array[String] = []
	panel.visibility_changed.connect(func() -> void:
		if panel.visible:
			seen_on_show.append(_bytes(path).get_string_from_utf8()))

	# В бою есть враг и башня, чтобы было что очищать.
	main.sim.start_wave()
	main.sim.step()
	assert_false(main.sim.enemies.is_empty(), "враг появился")
	assert_true(main.sim.build(Vector2i(8, 4))["ok"], "башня построена")
	var attempt: String = main.sim.attempt_id
	_win(main, 90)

	assert_true(panel.visible, "итоги показаны")
	assert_eq(seen_on_show.size(), 1)
	assert_true(not seen_on_show.is_empty() and seen_on_show[0].contains(attempt), "профиль записан до показа")
	var stored: PackedByteArray = _bytes(path)
	main._process(0.1)
	panel.show_record(main.store.commit(main.sim.outcome))
	panel.show_last(main.store.last_result)
	assert_true(_bytes(path) == stored, "повторный показ не меняет файл")
	assert_eq(main.store.level, 2)
	assert_eq(main.store.xp, 10)

	panel.show_record(main.store.commit(main.sim.outcome))
	assert_eq(panel.action_button.text, "Сыграть снова")
	assert_false(panel.action_button.disabled)
	panel.action_button.pressed.emit()
	assert_false(panel.visible, "панель скрыта после повтора")
	assert_eq(main.sim.phase, "ready")
	assert_eq(main.sim.gold, 100)
	assert_eq(int(main.sim.hero.max_hp), Progression.hero_max_hp(_balance, 2))
	assert_eq(main.sim.hero.hp, main.sim.hero.max_hp)
	assert_true(main.sim.towers.is_empty(), "нет башен")
	assert_true(main.sim.enemies.is_empty(), "нет врагов")
	assert_true(_bytes(path) == stored, "повтор не меняет файл")
	_drop(main)

	var reloaded: Node = _scene(path)
	assert_eq(reloaded.store.level, 2)
	assert_eq(reloaded.store.xp, 10)
	assert_eq(reloaded.sim.phase, "ready")
	assert_eq(reloaded.sim.gold, 100)
	assert_eq(reloaded.sim.kills, 0)
	assert_eq(reloaded.sim.wave_index, -1)
	assert_eq(int(reloaded.sim.hero.max_hp), Progression.hero_max_hp(_balance, 2))
	assert_false(reloaded.results_panel.visible)

	# «Последний итог» берёт уровень и полосу из записи и только закрывается.
	var last: Control = reloaded.results_panel
	var sim: RefCounted = reloaded.sim
	last.show_last(reloaded.store.last_result)
	assert_true(last.visible and last.last_header.visible)
	assert_eq(last.action_button.text, "Закрыть")
	assert_eq(last.level_label.text, "Уровень 1 → 2")
	assert_eq(last.xp_bar_label.text, "10 / 100")
	assert_false(last.unsaved_label.visible)
	last.action_button.pressed.emit()
	assert_false(last.visible)
	assert_true(reloaded.sim == sim, "бой не перезапущен")
	assert_true(_bytes(path) == stored, "«Закрыть» не меняет файл")
	_drop(reloaded)
	_finish()


func test_three_outcomes_and_reasons() -> void:
	await _start()
	var main: Node = _scene(_temp_path())
	var panel: Control = main.results_panel

	main.sim.time = 125.4
	_win(main, 40)
	# Длительность берётся из итога боя.
	assert_eq(panel.duration_label.text, "Длительность 2:05")
	assert_eq(panel.title_label.text, "Победа")
	assert_eq(panel.outcome_label.text, "Страж выстоял")
	assert_eq(panel.icon.kind, "victory")
	assert_eq(panel.gate_label.text, "Ворота 10/10")
	assert_eq(panel.kills_label.text, "Убито 0 из 67")
	assert_eq(panel.xp_label.text, "Опыт за бой: накоплено 40, начислено 40")
	assert_false(panel.reason_label.visible)
	assert_false(panel.level_up_panel.visible)
	assert_false(panel.unsaved_label.visible)
	assert_false(panel.last_header.visible)
	assert_eq(panel.xp_bar_label.text, "40 / 80")
	assert_true(_is_main(panel, panel.map_button), "после победы главная — дальше")

	main.restart()
	_win(main, 50, true)
	assert_eq(panel.title_label.text, "Победа · страж пал")
	assert_eq(panel.outcome_label.text, "Ворота удержаны башнями")
	assert_eq(panel.icon.kind, "hero_dead")
	assert_eq(panel.xp_label.text, "Опыт за бой: накоплено 50, начислено 0")
	assert_eq(panel.reason_label.text, "Страж пал: опыт этой миссии потерян, прежний уровень сохранён")
	assert_eq(panel.level_label.text, "Уровень 1 → 1")
	assert_eq(panel.xp_bar_label.text, "40 / 80")

	main.restart()
	_lose(main)
	assert_eq(panel.title_label.text, "Поражение")
	assert_eq(panel.outcome_label.text, "Ворота разрушены")
	assert_eq(panel.icon.kind, "defeat")
	assert_eq(panel.gate_label.text, "Ворота 0/10")
	assert_eq(panel.reason_label.text, "Поражение: опыт не начисляется, прежний уровень сохранён")
	assert_true(_is_main(panel, panel.action_button), "после поражения главная — ещё раз")
	assert_eq(panel.xp_bar_label.text, "40 / 80")
	_drop(main)
	_finish()


func test_several_levels_at_once() -> void:
	await _start()
	var main: Node = _scene(_temp_path())
	var panel: Control = main.results_panel
	_win(main, 200)
	assert_eq(panel.level_label.text, "Уровень 1 → 3")
	assert_true(panel.level_up_panel.visible)
	var hp_gain: int = Progression.hero_max_hp(_balance, 3) - Progression.hero_max_hp(_balance, 1)
	var regen_gain: float = Progression.hero_regen(_balance, 3) - Progression.hero_regen(_balance, 1)
	assert_eq(panel.level_up_label.text, "Новый уровень: +%d здоровья и +%s HP/с со следующего боя" % [
		hp_gain, String.num(regen_gain, 2).replace(".", ",")])
	assert_eq(panel.xp_bar_label.text, "20 / 120")
	_drop(main)
	_finish()


func test_unsaved_progress_is_reported() -> void:
	await _start()
	var path: String = _temp_path().get_base_dir().path_join("missing/profile.json")
	var main: Node = _scene(path)
	_win(main, 90)
	var panel: Control = main.results_panel
	assert_true(panel.visible)
	assert_true(panel.unsaved_label.visible, "есть предупреждение")
	assert_false(panel.level_up_panel.visible, "несохранённый уровень не обещаем")
	assert_false(FileAccess.file_exists(path))
	_drop(main)
	_finish()


func test_layout_fits_and_blocks_field() -> void:
	await _start()
	var root: Window = _tree().root
	var old_size: Vector2i = root.size
	var main: Node = _scene(_temp_path())
	var panel: Control = main.results_panel
	_win(main, 200)
	# Самый высокий вариант: все строки сразу.
	var record: Dictionary = main.store.last_result.duplicate()
	record["awarded_xp"] = 0
	record["zero_reason"] = "hero_dead"
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1280, 960)]:
		root.size = size
		panel.show_last(record)
		for i in range(3):
			await _tree().process_frame
		var view := Rect2(Vector2.ZERO, panel.get_viewport_rect().size)
		assert_eq(view.size, Vector2(size))
		var rect: Rect2 = panel.panel.get_global_rect()
		assert_true(view.encloses(rect), "панель помещается в %s: %s" % [size, rect])
		assert_near(rect.size.x, 640.0, 1.0, "ширина на %s" % size)
		assert_true(rect.encloses(panel.action_button.get_global_rect()), "кнопка внутри панели")
		assert_true(rect.encloses(panel.action_button.get_global_rect()), "кнопка на %s" % size)
		assert_true(panel.action_button.size.y >= 72.0, "высота кнопки")
		assert_true(panel.get_global_rect().encloses(view), "перекрывает всё поле")
		assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_STOP)
	root.size = old_size
	_drop(main)
	_finish()
