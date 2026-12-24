extends "res://tests/test_case.gd"

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const Outcome = preload("res://sim/outcome.gd")
const Progression = preload("res://sim/progression.gd")
const ProfileStore = preload("res://save/profile_store.gd")

var _balance: Dictionary = Balance.load_balance()
var _dirs: Array[String] = []


func _temp_path() -> String:
	var dir: String = OS.get_temp_dir().path_join(
		"lf_test_%d_%s" % [Time.get_ticks_usec(), Crypto.new().generate_random_bytes(6).hex_encode()])
	DirAccess.make_dir_recursive_absolute(dir)
	_dirs.append(dir)
	return dir.path_join("profile.json")


func _cleanup() -> void:
	for dir in _dirs:
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
	_dirs.clear()


func _store(path: String) -> ProfileStore:
	var store := ProfileStore.new(path, _balance)
	store.load_profile()
	return store


func _outcome(id: String, result: String, hero_alive: bool, mission_xp: int) -> Dictionary:
	return {
		"attempt_id": id,
		"result": result,
		"hero_alive": hero_alive,
		"mission_xp": mission_xp,
		"awarded_xp": Outcome.awarded_xp(result, hero_alive, mission_xp),
		"zero_reason": Outcome.zero_reason(result, hero_alive),
		"gate_hp": 0 if result == "defeat" else 5,
		"duration": 12.5,
		"kills": 3,
	}


func _write_text(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_xp_to_next() -> void:
	assert_eq(Progression.xp_to_next(_balance, 1), 80)
	assert_eq(Progression.xp_to_next(_balance, 2), 100)
	assert_eq(Progression.xp_to_next(_balance, 3), 120)


func test_level_ups() -> void:
	assert_eq(Progression.apply_xp(_balance, 2, 80, 30), {"level": 3, "xp": 10})
	assert_eq(Progression.apply_xp(_balance, 1, 0, 310), {"level": 4, "xp": 10})
	assert_eq(Progression.apply_xp(_balance, 1, 50, 30), {"level": 2, "xp": 0})


func test_three_outcomes() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	assert_false(FileAccess.file_exists(path), "конструктор и загрузка не пишут")

	var lost: Dictionary = store.commit(_outcome("a", "defeat", true, 40))
	assert_true(lost["saved"])
	assert_eq(lost["zero_reason"], "defeat")
	assert_eq(lost["awarded_xp"], 0)
	assert_false(store.mission_1_completed)

	var dead: Dictionary = store.commit(_outcome("b", "victory", false, 40))
	assert_eq(dead["zero_reason"], "hero_dead")
	assert_eq(dead["awarded_xp"], 0)
	assert_true(store.mission_1_completed)
	assert_eq(store.level, 1)
	assert_eq(store.xp, 0)

	var won: Dictionary = store.commit(_outcome("c", "victory", true, 90))
	assert_eq(won["zero_reason"], "")
	assert_eq(won["level_before"], 1)
	assert_eq(won["xp_before"], 0)
	assert_eq(won["level_after"], 2)
	assert_eq(won["xp_after"], 10)

	store.commit(_outcome("d", "defeat", false, 500))
	assert_true(store.mission_1_completed, "поражение не сбрасывает")
	assert_eq(store.level, 2)
	assert_eq(store.xp, 10)
	var loaded: ProfileStore = _store(path)
	assert_eq(loaded.level, 2)
	assert_eq(loaded.xp, 10)
	assert_true(loaded.mission_1_completed)
	assert_eq(loaded.last_result["attempt_id"], "d")
	_cleanup()


func test_double_commit() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	var outcome: Dictionary = _outcome("a", "victory", true, 30)
	var first: Dictionary = store.commit(outcome)
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	assert_eq(store.commit(outcome), first)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)

	var loaded: ProfileStore = _store(path)
	var again: Dictionary = loaded.commit(outcome)
	assert_eq(again, first)
	assert_eq(typeof(again["level_after"]), TYPE_INT)
	assert_eq(typeof(again["awarded_xp"]), TYPE_INT)
	assert_eq(loaded.xp, 30)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)

	loaded.commit(_outcome("b", "victory", true, 20))
	bytes = FileAccess.get_file_as_bytes(path)
	var old: Dictionary = _store(path).commit(outcome)
	assert_eq(old["awarded_xp"], 0)
	assert_eq(old["xp_after"], 50)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)
	_cleanup()


func test_applied_attempts_limit() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	for i in range(55):
		store.commit(_outcome("id%d" % i, "defeat", true, 0))
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_eq(data["applied_attempts"].size(), 50)
	assert_eq(data["applied_attempts"][0], "id5")
	_cleanup()


func test_corrupt_and_empty_file() -> void:
	var bad: Array[String] = [
		"", "{не json", "[1, 2]", "{}",
		'{"version":1,"level":-2,"xp":0,"mission_1_completed":false,"last_result":{},"applied_attempts":[]}',
		'{"version":1,"level":"3","xp":0,"mission_1_completed":false,"last_result":{},"applied_attempts":[]}',
		'{"version":1,"level":1,"xp":-1,"mission_1_completed":false,"last_result":{},"applied_attempts":[]}',
		'{"version":2,"level":1,"xp":0,"mission_1_completed":false,"last_result":{},"applied_attempts":[]}',
	]
	for text in bad:
		var path: String = _temp_path()
		_write_text(path, text)
		var store: ProfileStore = _store(path)
		assert_eq(store.level, 1, text)
		assert_eq(store.xp, 0, text)
		assert_false(store.mission_1_completed, text)
		assert_true(FileAccess.file_exists(path + ".corrupt"), text)
		assert_eq(FileAccess.get_file_as_string(path + ".corrupt"), text)
		assert_false(FileAccess.file_exists(path), text)
	_cleanup()


func test_restore_from_tmp() -> void:
	var path: String = _temp_path()
	_store(path).commit(_outcome("a", "victory", true, 90))
	DirAccess.rename_absolute(path, path + ".tmp")
	var store: ProfileStore = _store(path)
	assert_eq(store.level, 2)
	assert_eq(store.xp, 10)
	assert_true(FileAccess.file_exists(path))
	assert_false(FileAccess.file_exists(path + ".tmp"))
	_cleanup()


func test_failed_write() -> void:
	var path: String = _temp_path().get_base_dir().path_join("missing/profile.json")
	var store: ProfileStore = _store(path)
	var record: Dictionary = store.commit(_outcome("a", "victory", true, 90))
	assert_false(record["saved"])
	assert_eq(store.level, 1)
	assert_eq(store.xp, 0)
	assert_false(store.mission_1_completed)
	assert_eq(store.last_result, {})
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	_dirs.push_front(path.get_base_dir())
	assert_true(store.commit(_outcome("a", "victory", true, 90))["saved"], "повтор после сбоя")
	assert_eq(store.level, 2)
	_cleanup()


func test_next_battle_hp() -> void:
	var path: String = _temp_path()
	var store: ProfileStore = _store(path)
	var before := BattleSim.new(_balance, store.level, "a")
	store.commit(_outcome("a", "victory", true, 80))
	var after := BattleSim.new(_balance, _store(path).level, "b")
	assert_near(after.hero.max_hp - before.hero.max_hp, 10.0)
	_cleanup()


func test_attempt_ids_unique() -> void:
	var path: String = _temp_path()
	var ids: Dictionary = {}
	for i in range(200):
		ids[ProfileStore.new(path, _balance).new_attempt_id()] = true
	assert_eq(ids.size(), 200)
	assert_false(FileAccess.file_exists(path))
	_cleanup()
