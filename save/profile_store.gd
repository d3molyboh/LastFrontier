# Профиль игрока: уровень, опыт и последний результат в одном JSON-файле.
extends RefCounted

const Progression = preload("res://sim/progression.gd")

const VERSION: int = 1
const MAX_APPLIED: int = 50
const INT_RECORD_KEYS: Array[String] = [
	"mission_xp", "awarded_xp", "gate_hp", "kills",
	"level_before", "xp_before", "level_after", "xp_after",
]

var level: int = 1
var xp: int = 0
var mission_1_completed: bool = false
var last_result: Dictionary = {}

var _path: String
var _balance: Dictionary
var _applied: Array[String] = []


func _init(p_path: String, p_balance: Dictionary) -> void:
	_path = p_path
	_balance = p_balance


func load_profile() -> void:
	_reset()
	var tmp: String = _path + ".tmp"
	if not FileAccess.file_exists(_path):
		# Запись оборвалась между временным файлом и переименованием.
		if FileAccess.file_exists(tmp) and _apply_data(_read(tmp)):
			DirAccess.rename_absolute(tmp, _path)
		return
	if not _apply_data(_read(_path)):
		push_warning("Профиль повреждён, сохранён как %s.corrupt" % _path)
		DirAccess.rename_absolute(_path, _path + ".corrupt")


func new_attempt_id() -> String:
	var crypto := Crypto.new()
	return "%d-%s" % [
		int(Time.get_unix_time_from_system() * 1000000.0),
		crypto.generate_random_bytes(8).hex_encode(),
	]


func commit(outcome: Dictionary) -> Dictionary:
	var attempt_id: String = outcome["attempt_id"]
	if last_result.get("attempt_id", "") == attempt_id:
		var saved_record: Dictionary = last_result.duplicate()
		saved_record["saved"] = true
		return saved_record
	var record: Dictionary = outcome.duplicate()
	record["level_before"] = level
	record["xp_before"] = xp
	# Старая попытка уже учтена: ничего не начисляем.
	if attempt_id in _applied:
		record["awarded_xp"] = 0
		record["level_after"] = level
		record["xp_after"] = xp
		record["saved"] = true
		return record
	var progress: Dictionary = Progression.apply_xp(_balance, level, xp, int(outcome["awarded_xp"]))
	record["level_after"] = progress["level"]
	record["xp_after"] = progress["xp"]

	var applied: Array[String] = _applied.duplicate()
	applied.append(attempt_id)
	while applied.size() > MAX_APPLIED:
		applied.pop_front()
	var completed: bool = mission_1_completed or outcome["result"] == "victory"
	var data: Dictionary = {
		"version": VERSION,
		"level": progress["level"],
		"xp": progress["xp"],
		"mission_1_completed": completed,
		"last_result": record,
		"applied_attempts": applied,
	}
	if not _write(data):
		record["saved"] = false
		return record
	level = progress["level"]
	xp = progress["xp"]
	mission_1_completed = completed
	last_result = record.duplicate()
	_applied = applied
	record["saved"] = true
	return record


func _reset() -> void:
	level = 1
	xp = 0
	mission_1_completed = false
	last_result = {}
	_applied = []


# JSON.new().parse не пишет ошибку в лог, в отличие от parse_string.
func _read(path: String) -> Variant:
	var json := JSON.new()
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty() or json.parse(bytes.get_string_from_utf8()) != OK:
		return null
	return json.data


# Меняет состояние только если весь файл корректен.
func _apply_data(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var dict: Dictionary = data
	if not _is_count(dict.get("version")) or int(dict["version"]) != VERSION:
		return false
	if not _is_count(dict.get("level")) or int(dict["level"]) < 1 or not _is_count(dict.get("xp")):
		return false
	if not dict.get("mission_1_completed") is bool or not dict.get("last_result") is Dictionary:
		return false
	if not dict.get("applied_attempts") is Array:
		return false
	var applied: Array[String] = []
	for id: Variant in dict["applied_attempts"]:
		if not id is String:
			return false
		applied.append(id)
	var record: Dictionary = (dict["last_result"] as Dictionary).duplicate()
	if not record.get("attempt_id", "") is String:
		return false
	for key: String in INT_RECORD_KEYS:
		if record.has(key):
			if not _is_count(record[key]):
				return false
			record[key] = int(record[key])
	level = int(dict["level"])
	xp = int(dict["xp"])
	mission_1_completed = dict["mission_1_completed"]
	last_result = record
	_applied = applied
	return true


# Целое неотрицательное число (JSON отдаёт float).
func _is_count(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	return value >= 0 and value <= 1000000000 and value == floorf(value)


func _write(data: Dictionary) -> bool:
	var tmp: String = _path + ".tmp"
	var file: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_warning("Не удалось записать профиль: %s" % tmp)
		return false
	var stored: bool = file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	stored = stored and file.get_error() == OK
	file.close()
	if not stored or DirAccess.rename_absolute(tmp, _path) != OK:
		push_warning("Не удалось записать профиль: %s" % _path)
		DirAccess.remove_absolute(tmp)
		return false
	return true
