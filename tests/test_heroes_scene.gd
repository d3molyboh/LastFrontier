# Управление тремя героями на настоящей сцене: портрет, тап, приказ, перезапуск.
extends "res://tests/test_case.gd"

const Helpers = preload("res://tests/battle_helpers.gd")
const Hud = preload("res://game/hud.gd")

const WINDOW := Vector2i(1280, 720)

var tree: SceneTree
var root: Window
var main: Node
var _old_size: Vector2i
var _path: String


func _start(mission: String = "siege") -> void:
	tree = Engine.get_main_loop() as SceneTree
	root = tree.root
	_old_size = root.size
	root.size = WINDOW
	_path = OS.get_temp_dir().path_join("lf_hero_%d.json" % Time.get_ticks_usec())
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


func _tap(pos: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = root.get_final_transform() * pos
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await _frames(2)


func _at(cell: Vector2i) -> Vector2:
	return main.iso.to_screen(Vector2(cell))


# Точка на груди фигуры героя.
func _figure(id: int) -> Vector2:
	var anchor: Vector2 = main.units_view.hero_anchor(main.sim.heroes[id])
	return main.iso.to_screen(anchor, 24.0)


func _selected() -> int:
	return main.ui_state["selected_hero_id"]


func _target(id: int) -> Vector2:
	var path: Array = main.sim.heroes[id].path
	return path.back() if not path.is_empty() else main.sim.heroes[id].pos


func test_portrait_selects_and_order_goes_to_selected() -> void:
	await _start()
	assert_eq(_selected(), 0)
	for id: int in [1, 2, 0]:
		await _tap(main.hero_bar.portraits[id].get_global_rect().get_center())
		assert_eq(_selected(), id)
		assert_true(main.hero_bar.portraits[id].selected)
	await _tap(main.hero_bar.portraits[2].get_global_rect().get_center())
	assert_true(main.ui_state["armed"])
	await _tap(_at(Vector2i(5, 3)))
	assert_eq(_target(2), Vector2(5, 3))
	assert_false(main.ui_state["armed"], "после приказа режим снят")
	assert_eq(_target(0), main.sim.heroes[0].pos, "остальные стоят")
	assert_eq(_target(1), main.sim.heroes[1].pos)
	await _stop()


func test_tap_on_figure_selects_hero() -> void:
	await _start()
	# Все трое в одной клетке: фигуры раздвинуты, в каждую можно попасть.
	for id: int in [1, 2, 0]:
		await _tap(_figure(id))
		assert_eq(_selected(), id)
		for each in range(3):
			assert_false(main.sim.heroes[each].moving, "тап по герою — не приказ")
	await _stop()


func test_tower_tap_and_move_still_work() -> void:
	await _start()
	main.sim.gold = 500
	var id: int = main.sim.build(Vector2i(5, 3), "crossbow")["tower_id"]
	# Герой в стороне: тап по клетке башни открывает карточку.
	await _tap(_at(Vector2i(5, 3)))
	assert_eq(main.ui_state["selected_tower_id"], id)
	assert_eq(_selected(), 0)
	main.battle_input.close_card()
	await _frames(2)
	# Дорога без выбора: меню заставы, «сюда» ведёт активного героя.
	await _tap(_at(Vector2i(7, 3)))
	await _tap(main.field_menu.here_button.get_global_rect().get_center())
	assert_eq(_target(0), Vector2(7, 3))
	# Герой в клетке башни ловится раньше башни.
	main.sim.heroes[1].pos = Vector2(5, 3)
	await _frames(2)
	await _tap(_figure(1))
	assert_eq(_selected(), 1)
	assert_eq(main.ui_state["selected_tower_id"], -1)
	await _stop()


func test_selection_passes_on_death_and_resets_on_restart() -> void:
	await _start()
	main.battle_input.select_hero(1)
	main.sim.resolve_damage([Helpers.hit("hero", 1, 9999.0)])
	main._dispatch_events()
	assert_eq(_selected(), 0)
	main.battle_input.select_hero(1)
	assert_eq(_selected(), 0, "павшего не выбрать")
	main.sim.resolve_damage([Helpers.hit("hero", 0, 9999.0)])
	main._dispatch_events()
	assert_eq(_selected(), 2)
	assert_false(main.ui_state["armed"])
	await _tap(_at(Vector2i(7, 3)))
	await _tap(main.field_menu.here_button.get_global_rect().get_center())
	assert_eq(_target(2), Vector2(7, 3))
	main.restart()
	await _frames(2)
	assert_eq(_selected(), 0)
	assert_eq(main.hero_bar.portraits.size(), 3)
	assert_false(main.hero_bar.portraits[1].dead)
	await _stop()


func test_fallen_line_in_results() -> void:
	await _start()
	main.results_panel.show_record({"result": "victory", "hero_alive": true, "mission_id": "siege",
		"fallen": ["archer", "engineer"]})
	assert_eq(main.results_panel.fallen_label.text, "Пали: стрелок, инженер")
	main.results_panel.show_record({"result": "victory", "hero_alive": true, "mission_id": "siege"})
	assert_false(main.results_panel.fallen_label.visible)
	await _stop()
