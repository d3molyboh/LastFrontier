extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const ProfileStore = preload("res://save/profile_store.gd")

var _balance: Dictionary = Balance.load_balance()
var _dirs: Array[String] = []


func _temp_path() -> String:
	var dir: String = OS.get_temp_dir().path_join(
		"lf_chapter_%d_%s" % [Time.get_ticks_usec(), Crypto.new().generate_random_bytes(6).hex_encode()])
	DirAccess.make_dir_recursive_absolute(dir)
	_dirs.append(dir)
	return dir.path_join("profile.json")


func _cleanup() -> void:
	for dir in _dirs:
		for sub in DirAccess.get_directories_at(dir):
			DirAccess.remove_absolute(dir.path_join(sub))
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
	_dirs.clear()


func _store(path: String) -> ProfileStore:
	var store := ProfileStore.new(path, _balance)
	store.load_profile()
	return store


func _win(id: String, node: String, mission_id: String, goal_met: bool = false,
		gate_hp: int = 5, hero_alive: bool = true) -> Dictionary:
	return {
		"attempt_id": id,
		"result": "victory",
		"hero_alive": hero_alive,
		"mission_xp": 30,
		"awarded_xp": 30 if hero_alive else 0,
		"zero_reason": "" if hero_alive else "hero_dead",
		"gate_hp": gate_hp,
		"gate_max_hp": 10,
		"duration": 12.5,
		"kills": 3,
		"node": node,
		"mission_id": mission_id,
		"goal_met": goal_met,
		"items": [],
		"towers_lost": 0,
	}


func _write_text(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _v1(completed: bool, record: Dictionary) -> String:
	return JSON.stringify({
		"version": 1, "level": 3, "xp": 40, "mission_1_completed": completed,
		"last_result": record, "applied_attempts": ["old"],
	})


func _pick_first(store: ProfileStore) -> String:
	var id: String = store.chapter["pending"]["options"][0]
	assert_true(store.choose_item(id)["ok"])
	return id


# Новый профиль, пройдены ворота и выбран предмет.
func _after_gates(path: String) -> ProfileStore:
	var store: ProfileStore = _store(path)
	store.commit(_win("g", "gates", "gates"))
	_pick_first(store)
	return store


func test_migrate_v1_completed() -> void:
	var path: String = _temp_path()
	var text: String = _v1(true, {"attempt_id": "old", "result": "victory", "gate_hp": 7, "hero_alive": true})
	_write_text(path, text)
	var store: ProfileStore = _store(path)
	assert_eq([store.level, store.xp, store.mission_1_completed], [3, 40, true])
	assert_eq(store.last_result["attempt_id"], "old")
	assert_eq(store.node_state("gates"), "completed")
	assert_eq(store.chapter["completed"]["gates"]["gate_hp"], 7)
	assert_eq(store.chapter["pending"]["node"], "gates")
	assert_eq(store.chapter["pending"]["options"].size(), 2)
	assert_eq(store.node_state("bridges"), "locked")
	assert_eq(FileAccess.get_file_as_string(path), text, "загрузка не пишет")
	assert_eq(_store(path).chapter, store.chapter)
	_pick_first(store)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_eq(int(data["version"]), 2)
	assert_eq(data["applied_attempts"], ["old"])
	assert_eq(_store(path).chapter, store.chapter)
	_cleanup()


func test_migrate_v1_defeat_last_and_not_completed() -> void:
	var path: String = _temp_path()
	_write_text(path, _v1(true, {"attempt_id": "old", "result": "defeat", "gate_hp": 0}))
	assert_eq(_store(path).chapter["completed"]["gates"]["gate_hp"], 0)

	path = _temp_path()
	_write_text(path, _v1(false, {}))
	var store: ProfileStore = _store(path)
	assert_eq([store.level, store.xp, store.mission_1_completed], [3, 40, false])
	assert_eq(store.chapter["completed"], {})
	assert_eq(store.chapter["pending"], {})
	assert_eq(store.node_state("gates"), "open")
	assert_false(FileAccess.file_exists(path + ".corrupt"))
	_cleanup()


func test_dead_hero_victory_then_item_then_route() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	var record: Dictionary = store.commit(_win("a", "gates", "gates", false, 5, false))
	assert_true(record["saved"])
	assert_eq([store.level, store.xp], [1, 0])
	assert_eq(record["offer"], store.chapter["pending"]["options"])
	assert_eq(record["offer"].size(), 2)
	assert_true(record["offer"][0] != record["offer"][1])
	assert_eq(store.node_state("bridges"), "locked")
	assert_eq(store.choose_route("north"), {"ok": false, "reason": "locked"})

	# Закрытие до выбора: тот же набор.
	var loaded: ProfileStore = _store(path)
	assert_eq(loaded.chapter, store.chapter)
	assert_eq(loaded.commit(_win("a", "gates", "gates", false, 5, false)), record)
	assert_eq(loaded.choose_item("nothing"), {"ok": false, "reason": "not_offered"})
	var id: String = _pick_first(loaded)
	assert_eq(loaded.choose_item(id), {"ok": false, "reason": "no_pending"})

	# Закрытие после выбора.
	var after: ProfileStore = _store(path)
	assert_eq(after.chapter["items"], [id])
	assert_eq(after.chapter["rewarded"], ["gates"])
	assert_eq(after.chapter["pending"], {})
	assert_eq(after.node_state("bridges"), "choose_route")
	assert_eq(after.mission_for("bridges"), "")
	assert_true(after.choose_route("north")["ok"])
	assert_eq(after.node_state("bridges"), "open")
	assert_eq(_store(path).node_state("bridges"), "open")
	_cleanup()


func test_old_outcome() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	var outcome: Dictionary = _win("a", "gates", "gates")
	for key: String in ["node", "mission_id", "goal_met", "gate_max_hp", "items", "towers_lost"]:
		outcome.erase(key)
	store.commit(outcome)
	assert_eq(store.chapter["completed"]["gates"], {
		"gate_hp": 5, "gate_max_hp": 10, "hero_alive": true, "goal_met": false, "mission_id": "gates",
	})
	assert_eq(store.chapter["pending"]["options"].size(), 2)
	_cleanup()


func test_goal_met_and_exclusion() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	assert_eq(store.commit(_win("a", "gates", "gates", true))["offer"].size(), 3)
	var first: String = _pick_first(store)
	store.choose_route("south")
	for i in range(20):
		var other: ProfileStore = _after_gates(_temp_path())
		other.choose_route("south")
		var offer: Array = other.commit(_win("b%d" % i, "bridges", "bridges_south", true))["offer"]
		assert_eq(offer.size(), 3)
		assert_false(other.chapter["items"][0] in offer)
	var second: Array = store.commit(_win("b", "bridges", "bridges_south", true))["offer"]
	assert_false(first in second)
	_cleanup()


func test_fewer_items_than_needed() -> void:
	var balance: Dictionary = _balance.duplicate(true)
	balance["items"] = {"banner": _balance["items"]["banner"], "siege_horn": _balance["items"]["siege_horn"]}
	var store := ProfileStore.new(_temp_path(), balance)
	assert_eq(store.commit(_win("a", "gates", "gates", true))["offer"].size(), 2)
	_pick_first(store)
	assert_eq(store.commit(_win("b", "bridges", "bridges_north", true))["offer"].size(), 1)
	_cleanup()


func test_repeat_gives_no_item() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	store.commit(_win("a", "gates", "gates", false, 6))
	var pending: Dictionary = store.chapter["pending"].duplicate(true)
	assert_eq(store.commit(_win("b", "gates", "gates", true, 4))["offer"], [])
	assert_eq(store.chapter["pending"], pending)
	assert_eq(store.chapter["completed"]["gates"]["gate_hp"], 6, "лучший результат")
	_pick_first(store)
	assert_eq(store.commit(_win("c", "gates", "gates", true, 9))["offer"], [])
	assert_eq(store.chapter["pending"], {})
	assert_eq(store.chapter["completed"]["gates"]["gate_hp"], 9)
	assert_eq(store.chapter["items"].size(), 1)
	_cleanup()


func test_old_attempt_makes_no_pending() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	store.commit(_win("a", "gates", "gates"))
	_pick_first(store)
	var defeat: Dictionary = _win("d", "gates", "gates")
	defeat["result"] = "defeat"
	defeat["awarded_xp"] = 0
	assert_eq(store.commit(defeat)["offer"], [])
	assert_true(store.reset_chapter())
	assert_eq(store.commit(_win("a", "gates", "gates"))["offer"], [])
	assert_eq(store.chapter["pending"], {})
	assert_eq(store.chapter["completed"], {})
	_cleanup()


func test_both_routes() -> void:
	for route: String in ["north", "south"]:
		var path: String = _temp_path()
		var store: ProfileStore = _after_gates(path)
		assert_eq(store.choose_route("west"), {"ok": false, "reason": "unknown"})
		assert_true(store.choose_route(route)["ok"])
		assert_eq(_store(path).mission_for("bridges"), "bridges_" + route)
		assert_eq(store.mission_for("gates"), "gates")
		assert_eq(store.mission_for("siege"), "siege")
	_cleanup()


func test_full_chapter_and_reset() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _after_gates(path)
	assert_true(store.choose_route("north")["ok"])
	assert_true(store.choose_route("south")["ok"], "до bridges маршрут меняется")
	store.commit(_win("b", "bridges", "bridges_south"))
	assert_eq(store.choose_route("north"), {"ok": false, "reason": "locked"})
	assert_eq(store.node_state("siege"), "locked")
	assert_eq(_store(path).node_state("siege"), "locked")
	_pick_first(store)
	assert_eq(store.node_state("siege"), "open")
	assert_eq(store.chapter["items"].size(), 2)
	assert_false(store.chapter_finished())
	assert_eq(store.commit(_win("s", "siege", "siege", true))["offer"], [])
	assert_true(store.chapter_finished())
	assert_true(_store(path).chapter_finished())

	var level: int = store.level
	var xp: int = store.xp
	assert_true(level > 1)
	assert_true(store.reset_chapter())
	var loaded: ProfileStore = _store(path)
	assert_eq([loaded.level, loaded.xp], [level, xp])
	assert_eq(loaded.chapter, {"route": "", "completed": {}, "items": [], "rewarded": [], "pending": {}})
	assert_false(loaded.chapter_finished())
	assert_eq(loaded.node_state("gates"), "open")
	_cleanup()


func test_corrupt_chapter() -> void:
	var source: String = _temp_path()
	_after_gates(source).choose_route("north")
	var good: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(source))
	var item: String = good["chapter"]["items"][0]
	var entry: Dictionary = good["chapter"]["completed"]["gates"]
	var bad: Array = [
		["route", "west"], ["route", 1], ["completed", []], ["completed", {"moon": entry}],
		["completed", {"gates": 1}], ["completed", {"gates": {}}], ["completed", {"siege": entry}],
		["items", "banner"], ["items", ["sword"]], ["items", [1]], ["items", [item, item]],
		["items", ["banner", "siege_horn", "smoke_cloak"]],
		["rewarded", ["siege"]], ["rewarded", {}], ["pending", []],
		["pending", {"node": "moon", "options": ["banner"]}],
		["pending", {"node": "bridges", "options": []}],
		["pending", {"node": "bridges", "options": ["sword"]}],
		["pending", {"node": "bridges", "options": [item]}],
		["pending", {"node": "gates", "options": ["banner"]}],
	]
	var cases: Array[String] = []
	for change: Array in bad:
		var data: Dictionary = good.duplicate(true)
		data["chapter"][change[0]] = change[1]
		cases.append(JSON.stringify(data))
	for value: Variant in [null, [], {}]:
		var data: Dictionary = good.duplicate(true)
		data["chapter"] = value
		cases.append(JSON.stringify(data))
	for text in cases:
		var path: String = _temp_path()
		_write_text(path, text)
		var store: ProfileStore = _store(path)
		assert_eq([store.level, store.chapter["items"]], [1, []], text)
		assert_true(FileAccess.file_exists(path + ".corrupt"), text)
		assert_false(FileAccess.file_exists(path), text)
	_cleanup()


func test_restore_chapter_from_tmp() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _after_gates(path)
	DirAccess.rename_absolute(path, path + ".tmp")
	assert_eq(_store(path).chapter, store.chapter)
	assert_true(FileAccess.file_exists(path))
	_cleanup()


func test_failed_write_keeps_memory() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	# Каталог на месте временного файла не даёт его открыть.
	DirAccess.make_dir_absolute(path + ".tmp")
	var record: Dictionary = store.commit(_win("a", "gates", "gates"))
	assert_false(record["saved"])
	assert_eq(record["offer"], [])
	assert_eq(store.chapter["completed"], {})
	assert_eq(store.chapter["pending"], {})

	DirAccess.remove_absolute(path + ".tmp")
	store.commit(_win("a", "gates", "gates"))
	var before: Dictionary = store.chapter.duplicate(true)
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	DirAccess.make_dir_absolute(path + ".tmp")
	assert_eq(store.choose_item(before["pending"]["options"][0]), {"ok": false, "reason": "save_failed"})
	assert_false(store.reset_chapter())
	assert_eq(store.chapter, before)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)

	DirAccess.remove_absolute(path + ".tmp")
	_pick_first(store)
	before = store.chapter.duplicate(true)
	DirAccess.make_dir_absolute(path + ".tmp")
	assert_eq(store.choose_route("north"), {"ok": false, "reason": "save_failed"})
	assert_eq(store.chapter, before)
	_cleanup()
