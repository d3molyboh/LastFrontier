# Экран боя новых миссий: кнопки построек и веток, способности, гибель башни, все миссии.
extends "res://tests/test_case.gd"

const Helpers = preload("res://tests/battle_helpers.gd")
const Hud = preload("res://game/hud.gd")

const WINDOW := Vector2i(1280, 720)
const MISSIONS: Array[String] = ["gates", "bridges_north", "bridges_south", "siege"]

var tree: SceneTree
var root: Window
var main: Node
var _old_size: Vector2i
var _path: String


func _start(mission: String, items: Array[String] = []) -> void:
	tree = Engine.get_main_loop() as SceneTree
	root = tree.root
	_old_size = root.size
	root.size = WINDOW
	_path = OS.get_temp_dir().path_join("lf_ui_%d.json" % Time.get_ticks_usec())
	Hud.move_hint_done = false
	Hud.build_hint_done = false
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	main.profile_path = _path
	main.mission_id = mission
	main.items = items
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


func _press(button: Button) -> void:
	await _frames(2)
	assert_true(button.is_visible_in_tree(), "кнопка «%s» не видна" % button.text)
	var rect: Rect2 = button.get_global_rect()
	assert_true(rect.size.y >= 64.0, "низкая кнопка «%s» %s" % [button.text, rect.size])
	assert_true(Rect2(Vector2.ZERO, main.get_viewport_rect().size).encloses(rect),
		"кнопка «%s» за экраном: %s" % [button.text, rect])
	_tap(rect.get_center())
	await _frames(2)


func _at(cell: Vector2i) -> Vector2:
	return main.iso.to_screen(Vector2(cell))


# Свободные клетки, не закрытые панелями интерфейса.
func _free_cells(count: int) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for x in range(5, main.sim.map.width):
		for y in range(2, 7):
			var cell := Vector2i(x, y)
			# Рядом с героями тап берёт героя, а не клетку.
			if found.size() < count and main.sim.map.cell_class(cell) == "free" \
					and (x + y) % 2 == 0 \
					and main.sim.heroes.all(func(hero: RefCounted) -> bool:
						return _at(cell).distance_to(main.iso.to_screen(hero.pos)) > 130.0):
				found.append(cell)
	return found


func test_build_every_type_by_button() -> void:
	for mission: String in ["bridges_north", "bridges_south", "siege"]:
		await _start(mission)
		var menu: Control = main.field_menu
		var types: Array = main.sim.mission["towers"]
		assert_eq(menu.build_buttons.keys(), types, "кнопки всех башен")
		var cells: Array[Vector2i] = _free_cells(types.size())
		for i in range(types.size()):
			main.sim.gold = 500
			var type: String = types[i]
			_tap(_at(cells[i]))
			await _frames(2)
			assert_eq(main.ui_state["menu_cell"], cells[i], "меню %s" % type)
			assert_eq(menu.build_buttons[type].price,
				int(main.balance["towers"][type]["levels"][0]["cost"]), "цена")
			await _press(menu.build_buttons[type])
			assert_eq(main.ui_state["build_preview"]["range"],
				main.balance["towers"][type]["levels"][0]["range"], "дальность типа")
			await _press(menu.build_buttons[type])
			assert_eq(main.sim.towers.size(), i + 1, "%s построена" % type)
			assert_eq(main.sim.towers[i].type, type)
		await _stop()


func test_switch_type_gold_and_water() -> void:
	await _start("bridges_north")
	var menu: Control = main.field_menu
	main.sim.gold = 100
	_tap(_at(_free_cells(1)[0]))
	await _frames(2)
	assert_false(menu.build_buttons["ballista"].affordable)
	await _press(menu.build_buttons["ballista"])
	assert_true(menu.info_stats.text.contains("Не хватает 20"), menu.info_stats.text)
	await _press(menu.build_buttons["ballista"])
	assert_eq(main.sim.towers.size(), 0, "без золота не строится")
	assert_eq(main.sim.gold, 100)
	await _press(menu.build_buttons["crossbow"])
	await _press(menu.build_buttons["catapult"])
	assert_eq(main.ui_state["build_preview"]["type"], "catapult", "переключение типа")
	assert_eq(main.sim.towers.size(), 0, "другая кнопка не строит")
	main.battle_input.cancel_build()
	# Приказ в реку: меню нет, крест и причина.
	_tap(_at(Vector2i(8, 3)))
	await _frames(2)
	assert_eq(main.ui_state["menu_cell"], null)
	assert_eq(main.battle_input.marker["text"], "Здесь вода")
	await _stop()


func test_branch_choice_by_button() -> void:
	for type: String in ["crossbow", "ballista", "catapult"]:
		for branch: int in [0, 1]:
			await _start("siege")
			var panel: Control = main.field_menu
			main.sim.gold = 2000
			var id: int = main.sim.build(_free_cells(1)[0], type)["tower_id"]
			main.ui_state["selected_tower_id"] = id
			for level in range(2, 5):
				await _press(panel.upgrade_button)
				assert_eq(main.sim.towers[0].level, level, "%s уровень" % type)
			await _frames(2)
			assert_true(panel.branch_panel.visible, "выбор ветки")
			assert_false(panel.upgrade_button.visible)
			var name: String = main.balance["towers"][type]["branches"].keys()[branch]
			var row: Dictionary = main.balance["towers"][type]["branches"][name]
			var button: Button = panel.branch_buttons[name]
			assert_true(button.text.contains(row["name"]) and button.text.contains(row["note"])
				and button.text.contains(str(int(row["cost"]))), button.text)
			assert_true(button.text.contains(" → "), "было и станет: %s" % button.text)
			assert_eq(panel.branch_buttons.size(), 2)
			assert_true(Rect2(Vector2.ZERO, main.get_viewport_rect().size).encloses(
				panel.card.get_global_rect()), "карточка на экране")
			var gold: int = main.sim.gold
			await _press(button)
			assert_eq(main.sim.towers[0].level, 5)
			assert_eq(main.sim.towers[0].branch, name)
			assert_eq(main.sim.gold, gold - int(row["cost"]))
			assert_false(panel.branch_panel.visible)
			assert_eq(panel.upgrade_button.text, "Макс. уровень")
			assert_true(panel.card_title.text.contains(row["name"]), panel.card_title.text)
			await _stop()


func test_link_in_new_mission() -> void:
	await _start("siege")
	main.sim.gold = 500
	var id: int = main.sim.build(_free_cells(1)[0], "ballista")["tower_id"]
	main.ui_state["selected_tower_id"] = id
	await _press(main.field_menu.link_button)
	assert_eq(main.sim.link_target_id, id)
	await _stop()


func test_ability_buttons() -> void:
	await _start("siege", ["smoke_cloak"])
	var bar: Control = main.hero_bar
	await _frames(2)
	assert_eq(bar.buttons.keys(), ["taunt", "shield", "smoke", "volley", "repair"])
	for button: Button in bar.buttons.values() + bar.portraits.values():
		var rect: Rect2 = button.get_global_rect()
		assert_true(rect.size.x >= 72.0 and rect.size.y >= 72.0, "мелкая кнопка %s" % rect)
		for other: Control in [main.hud.pause_button,
				main.hud.speed_button, main.hud.wave_panel]:
			assert_false(rect.intersects(other.get_global_rect()), "пересечение: %s" % rect)
	var before: Array = main.sim.hero.path.duplicate()
	await _press(bar.buttons["taunt"])
	assert_true(bar.hint.visible, "подсказка")
	assert_eq(bar.hint_label.text, "Рядом нет врагов")
	assert_eq(main.sim.abilities["taunt"]["cooldown"], 0.0, "восстановление не тратится")

	main.sim.spawn_enemy("infantry", main.sim.map.lane_length(0) - 5.0, 0)
	for name: String in ["taunt", "shield", "smoke"]:
		# «Вызов» раньше дыма: в дыму звать некого.
		await _press(bar.buttons[name])
		assert_true(main.sim.abilities[name]["left"] > 0.0, name)
		assert_true(bar.buttons[name].active, "активное состояние %s" % name)
		assert_true(bar.buttons[name].disabled)
		assert_true(bar.buttons[name].seconds > 0, "секунды действия")
	assert_eq(main.sim.hero.path, before, "кнопки не двигают стража")
	for i in range(roundi(5.0 / main.sim.DT)):
		main.sim.step()
	await _frames(2)
	assert_false(bar.buttons["shield"].active)
	assert_true(bar.buttons["shield"].seconds > 0, "секунды восстановления")
	assert_true(bar.buttons["shield"].share < 1.0)

	main.sim.resolve_damage([Helpers.hit("hero", 0, 9999.0)])
	await _frames(2)
	for name: String in ["taunt", "shield", "smoke"]:
		assert_true(bar.buttons[name].disabled, "после гибели")
	assert_true(bar.portraits[0].dead)
	assert_false(bar.buttons["volley"].disabled, "способности живых остаются")
	main.sim.resolve_damage([Helpers.hit("hero", 1, 9999.0)])
	await _frames(2)
	assert_true(bar.buttons["volley"].disabled)
	assert_false(bar.buttons["repair"].disabled)
	await _stop()


func test_no_abilities_in_gates() -> void:
	await _start("gates")
	assert_true(main.hero_bar.buttons.is_empty())
	assert_eq(main.hero_bar.portraits.size(), 1, "портрет стража")
	assert_false(main.hud.goal_panel.visible, "у первой миссии нет цели")
	assert_eq(main.field_menu.build_buttons.size(), 1)
	await _stop()


func test_selected_tower_destroyed() -> void:
	await _start("bridges_south")
	main.sim.gold = 2000
	var id: int = main.sim.build(_free_cells(1)[0], "crossbow")["tower_id"]
	for level in range(3):
		main.sim.upgrade(id)
	main.ui_state["selected_tower_id"] = id
	await _frames(2)
	assert_true(main.field_menu.card.visible and main.field_menu.branch_panel.visible)
	main.sim.link(id)
	main.sim.resolve_damage([Helpers.hit("tower", id, 9999.0)])
	main._dispatch_events()
	await _frames(3)
	assert_eq(main.ui_state["selected_tower_id"], -1)
	assert_false(main.field_menu.card.visible)
	assert_false(main.field_menu.branch_panel.is_visible_in_tree())
	assert_true(main.hud.notice.visible)
	assert_eq(main.hud.notice_label.text, "Башня разрушена: Арбалет")
	await _stop()


func test_lane_warnings_on_screen() -> void:
	for mission: String in ["bridges_north", "bridges_south", "siege"]:
		await _start(mission)
		var view := Rect2(Vector2.ZERO, main.get_viewport_rect().size)
		for lane in range(main.sim.map.lane_count()):
			var rect: Rect2 = main.units_view.warning_rect(lane, 5)
			assert_true(view.encloses(rect), "%s: знак за экраном %s" % [mission, rect])
			assert_false(rect.intersects(main.hud.wave_panel.get_global_rect()),
				"%s: знак под панелью волны %s" % [mission, rect])
		await _stop()


# Шаг идёт по пройденному пути, удержанный не накрывает героя, павший враг оставляет след.
func test_unit_animation() -> void:
	await _start("gates")
	main.set_process(false)
	var view: Node2D = main.units_view
	var sim: RefCounted = main.sim
	sim.start_wave()
	sim.spawn_enemy("infantry", 2.0)
	var enemy: RefCounted = sim.enemies[0]
	var from: float = enemy.dist
	for i in range(30):
		view.snapshot()
		sim.step()
		view.after_step()
		view.advance(sim.DT)
	await _frames(1)
	assert_near(view._walked[enemy.id], enemy.dist - from, 0.01, "путь для шага")
	assert_true(view._dirs.has(enemy.id), "направление выбрано")
	var key := "units/infantry"
	var walking: int = view._frame_of(key, "infantry", enemy.id, true)
	assert_true(walking != main.field_view.sprites.column(key, "idle"), "идёт")
	view._walked[enemy.id] += view.STRIDE["infantry"] * 0.5
	assert_true(view._frame_of(key, "infantry", enemy.id, true) != walking, "кадр сменился")
	view._attack[enemy.id] = view.ATTACK_TIME * 0.6
	var attack: Array = main.field_view.sprites.entry(key)["anims"]["attack"]
	var col: int = view._frame_of(key, "infantry", enemy.id, false)
	assert_true(col >= attack[0] and col < attack[0] + attack[1], "кадр удара")
	sim.resolve_damage([Helpers.hit("enemy", enemy.id, 9999.0)])
	main._dispatch_events()
	assert_eq(view._corpses.size(), 1)
	view.advance(view.CORPSE_TIME + 0.1)
	assert_eq(view._corpses.size(), 0)
	await _stop()


# Листы выгружаются вместе со сценой боя.
func test_sheets_released_with_battle() -> void:
	await _start("gates")
	var cache: WeakRef = weakref(main.field_view.sprites)
	await _stop()
	await _frames(1)
	assert_true(cache.get_ref() == null, "кэш спрайтов остался")


# 20 секунд боя с кадрами: отрисовка всех фигур и эффектов без ошибок.
func test_every_mission_runs() -> void:
	for mission: String in MISSIONS:
		await _start(mission, ["smoke_cloak", "spare_crossbow"])
		main.set_process(false)
		main.sim.gold = 5000
		var types: Array = main.sim.mission["towers"]
		var cells: Array[Vector2i] = _free_cells(6)
		for i in range(cells.size()):
			var type: String = types[i % types.size()]
			var id: int = main.sim.build(cells[i], type)["tower_id"]
			var branches: Array = main.balance["towers"][type]["branches"].keys()
			for level in range(2, int(main.sim.mission["max_level"]) + 1):
				main.sim.upgrade(id, branches[i / types.size() % 2] if level == 5 else "")
		main.hold = false
		main.sim.start_wave()
		var last: int = main.sim.map.lane_count() - 1
		main.sim.spawn_enemy("sapper", 6.0, last)
		main.sim.spawn_enemy("ram", 4.0, 0)
		var steps: int = roundi(20.0 * 60.0)
		for i in range(steps):
			main._process(1.0 / 60.0)
			if i == 120:
				for enemy: RefCounted in main.sim.enemies:
					if enemy.type == "ram":
						main.sim.resolve_damage([Helpers.hit("enemy", enemy.id, enemy.hp * 0.6)])
				for name: String in main.sim.abilities:
					main.sim.use_ability(name)
			if i % 20 == 0:
				await tree.process_frame
		assert_near(main.sim.time, 20.0, 0.1, mission)
		await _stop()
