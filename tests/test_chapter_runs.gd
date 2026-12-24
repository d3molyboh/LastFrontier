# Бот миссий главы: честная игра, повторяемость, бой доходит до конца.
extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const ChapterBot = preload("res://tools/chapter_bot.gd")


func _run(mission: String, plan: String, guard: String) -> Dictionary:
	return ChapterBot.run(Balance.load_balance(),
			{"mission": mission, "plan": plan, "hero": guard, "level": 3})


func _check(mission: String, plan: String, guard: String) -> void:
	var result: Dictionary = _run(mission, plan, guard)
	assert_false(result.is_empty(), "бой не закончился")
	if result.is_empty():
		return
	assert_true(result["result"] in ["victory", "defeat"], str(result["result"]))
	assert_true(result["spent"] > 0, "бот ничего не купил")
	assert_true(result["gold_left"] >= 0, "золото ушло в минус")
	assert_eq(result["spent"] + result["gold_left"], result["start_gold"] + result["earned"],
			"потрачено не из заработанного")


func test_bridges_north() -> void:
	_check("bridges_north", "crossbow", "guard")


func test_bridges_south() -> void:
	_check("bridges_south", "mixed", "mobile")


func test_siege() -> void:
	_check("siege", "tall", "link")


func test_deterministic() -> void:
	assert_eq(_run("bridges_north", "wide", "guard"), _run("bridges_north", "wide", "guard"))
