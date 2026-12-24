# Глава целиком через приложение: бои играет бот, исход не подставляется.
extends "res://tests/test_case.gd"

const ItemChoice = preload("res://game/item_choice.gd")
const ChapterBot = preload("res://tools/chapter_bot.gd")
const NOT_AWAITED: String = "тест не дошёл до конца (раннер не делает await?)"
const MAX_STEPS: int = 30 * 60 * 20


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


# Бой от кнопки «В бой» до выхода на следующий экран.
func _play(app: Node, node: String, plan: String, guard: String) -> void:
	app.screen.markers[node].pressed.emit()
	assert_false(app.screen.play_button.disabled, "бой доступен: " + node)
	app.screen.play_button.pressed.emit()
	var battle: Node = app.battle
	battle.set_process(false)
	var bot := ChapterBot.new(battle.balance, plan, guard)
	for i in range(MAX_STEPS):
		bot.tick(battle.sim)
		battle.sim.step()
		if battle.sim.phase == "finished":
			break
	battle._process(0.0)
	assert_eq(battle.sim.outcome.get("result", ""), "victory", battle.mission_id)
	assert_eq(battle.sim.heroes.size(), battle.sim.mission["heroes"].size())
	battle.results_panel.map_button.pressed.emit()


func _take_item(app: Node) -> void:
	assert_true(app.screen is ItemChoice, "открыт выбор предмета")
	var card: Button = app.screen.cards.values()[0]
	card.button_pressed = true
	card.pressed.emit()
	app.screen.confirm_button.pressed.emit()


func _chapter(route: String) -> void:
	errors.append(NOT_AWAITED)
	await _tree().process_frame
	var path: String = OS.get_temp_dir().path_join("lf_played_%d_%s.json" % [OS.get_process_id(), route])
	var app: Node = load("res://game/app.tscn").instantiate()
	app.profile_path = path
	_tree().root.add_child(app)
	_play(app, "gates", "crossbow", "mobile")
	_take_item(app)
	_play(app, "bridges_" + route, "wide", "mobile")
	assert_eq(app.store.chapter["completed"]["bridges"]["mission_id"], "bridges_" + route)
	_take_item(app)
	_play(app, "siege", "mixed", "mobile")
	assert_true(app.store.chapter_finished())
	assert_eq(app.store.chapter["items"].size(), 2)
	assert_true(app.store.level > 1, "опыт трёх боёв начислен")
	_tree().root.remove_child(app)
	app.free()
	DirAccess.remove_absolute(path)
	errors.erase(NOT_AWAITED)


func test_north_chapter_is_winnable() -> void:
	await _chapter("north")


func test_south_chapter_is_winnable() -> void:
	await _chapter("south")
