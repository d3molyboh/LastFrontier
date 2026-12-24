# Профиль игрока: уровень, опыт, последний результат и глава в одном JSON-файле.
extends RefCounted

const Progression = preload("res://sim/progression.gd")

const VERSION: int = 2
# Узел, где игрок выбирает маршрут.
const ROUTE_NODE: String = "bridges"
# Миссия первой версии игры: её исход не несёт mission_id и node.
const FIRST_NODE: String = "gates"
const MAX_APPLIED: int = 50
const INT_RECORD_KEYS: Array[String] = [
	"mission_xp", "awarded_xp", "gate_hp", "kills",
	"level_before", "xp_before", "level_after", "xp_after",
	"gate_max_hp", "towers_lost",
]

var level: int = 1
var xp: int = 0
var mission_1_completed: bool = false
var last_result: Dictionary = {}
# Раздел главы в формате файла. Снаружи только читать.
var chapter: Dictionary = _empty_chapter()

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
		var saved_record: Dictionary = last_result.duplicate(true)
		saved_record["saved"] = true
		return saved_record
	var record: Dictionary = outcome.duplicate(true)
	record["level_before"] = level
	record["xp_before"] = xp
	# Старая попытка уже учтена: ничего не начисляем.
	if attempt_id in _applied:
		record["awarded_xp"] = 0
		record["level_after"] = level
		record["xp_after"] = xp
		record["offer"] = []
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
	var next_chapter: Dictionary = chapter.duplicate(true)
	var offer: Array = _record_victory(next_chapter, outcome) if outcome["result"] == "victory" else []
	record["offer"] = offer
	var data: Dictionary = _data(progress["level"], progress["xp"], completed, record, applied, next_chapter)
	if not _write(data):
		record["offer"] = []
		record["saved"] = false
		return record
	level = progress["level"]
	xp = progress["xp"]
	mission_1_completed = completed
	last_result = record.duplicate(true)
	_applied = applied
	chapter = next_chapter
	record["saved"] = true
	return record


func choose_item(id: String) -> Dictionary:
	var pending: Dictionary = chapter["pending"]
	if pending.is_empty():
		return {"ok": false, "reason": "no_pending"}
	if not id in pending["options"]:
		return {"ok": false, "reason": "not_offered"}
	var next_chapter: Dictionary = chapter.duplicate(true)
	next_chapter["items"].append(id)
	next_chapter["rewarded"].append(pending["node"])
	next_chapter["pending"] = {}
	if not _save_chapter(next_chapter):
		return {"ok": false, "reason": "save_failed"}
	return {"ok": true, "reason": ""}


func choose_route(route: String) -> Dictionary:
	if not _balance["chapter"]["routes"].has(route):
		return {"ok": false, "reason": "unknown"}
	var state: String = node_state(ROUTE_NODE)
	if state != "open" and state != "choose_route":
		return {"ok": false, "reason": "locked"}
	var next_chapter: Dictionary = chapter.duplicate(true)
	next_chapter["route"] = route
	if not _save_chapter(next_chapter):
		return {"ok": false, "reason": "save_failed"}
	return {"ok": true, "reason": ""}


# "locked", "open", "completed"; у узла с маршрутом до выбора — "choose_route".
func node_state(node: String) -> String:
	var nodes: Array = _balance["chapter"]["nodes"]
	var index: int = nodes.find(node)
	if index < 0:
		return "locked"
	if chapter["completed"].has(node):
		return "completed"
	if not chapter["pending"].is_empty() or (index > 0 and not chapter["completed"].has(nodes[index - 1])):
		return "locked"
	if node == ROUTE_NODE and chapter["route"] == "":
		return "choose_route"
	return "open"


# Пустая строка: узел неизвестен или маршрут не выбран.
func mission_for(node: String) -> String:
	if not node in _balance["chapter"]["nodes"]:
		return ""
	if node != ROUTE_NODE:
		return node
	if chapter["route"] == "":
		return ""
	return _balance["chapter"]["routes"][chapter["route"]]["mission"]


func chapter_finished() -> bool:
	var nodes: Array = _balance["chapter"]["nodes"]
	return chapter["completed"].has(nodes.back())


func reset_chapter() -> bool:
	return _save_chapter(_empty_chapter())


# Записывает победу в next_chapter и возвращает новый набор предметов или [].
func _record_victory(next_chapter: Dictionary, outcome: Dictionary) -> Array:
	var node: String = outcome.get("node", FIRST_NODE)
	if not node in _balance["chapter"]["nodes"]:
		return []
	var entry: Dictionary = {
		"gate_hp": int(outcome["gate_hp"]),
		"gate_max_hp": int(outcome.get("gate_max_hp", _balance["missions"][FIRST_NODE]["gate_hp"])),
		"hero_alive": bool(outcome["hero_alive"]),
		"goal_met": bool(outcome.get("goal_met", false)),
		"mission_id": String(outcome.get("mission_id", FIRST_NODE)),
	}
	var completed: Dictionary = next_chapter["completed"]
	# Хранится прохождение с лучшими воротами, при равенстве — последнее.
	if not completed.has(node) or entry["gate_hp"] >= completed[node]["gate_hp"]:
		completed[node] = entry
	return _make_offer(next_chapter, node, outcome["attempt_id"], entry["goal_met"])


func _make_offer(next_chapter: Dictionary, node: String, seed_id: String, goal_met: bool) -> Array:
	if not node in _balance["chapter"]["reward_nodes"] or node in next_chapter["rewarded"]:
		return []
	if not next_chapter["pending"].is_empty():
		return []
	if next_chapter["items"].size() >= int(_balance["chapter"]["item_slots"]):
		return []
	# Порядок по хешу пары «попытка, предмет»: случаен на вид, но повторяем.
	var keys: Array = []
	for id: String in _balance["items"]:
		if not id in next_chapter["items"]:
			keys.append([(seed_id + "/" + id).sha256_text(), id])
	keys.sort()
	var options: Array = []
	for key: Array in keys.slice(0, 3 if goal_met else 2):
		options.append(key[1])
	if options.is_empty():
		return []
	next_chapter["pending"] = {"node": node, "options": options}
	return options.duplicate()


func _empty_chapter() -> Dictionary:
	return {"route": "", "completed": {}, "items": [], "rewarded": [], "pending": {}}


func _data(p_level: int, p_xp: int, completed: bool, record: Dictionary,
		applied: Array[String], p_chapter: Dictionary) -> Dictionary:
	return {
		"version": VERSION,
		"level": p_level,
		"xp": p_xp,
		"mission_1_completed": completed,
		"last_result": record,
		"applied_attempts": applied,
		"chapter": p_chapter,
	}


func _save_chapter(next_chapter: Dictionary) -> bool:
	if not _write(_data(level, xp, mission_1_completed, last_result, _applied, next_chapter)):
		return false
	chapter = next_chapter
	return true


func _reset() -> void:
	level = 1
	xp = 0
	mission_1_completed = false
	last_result = {}
	_applied = []
	chapter = _empty_chapter()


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
	if not _is_count(dict.get("version")) or not int(dict["version"]) in [1, VERSION]:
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
	var parsed: Variant = _empty_chapter()
	if int(dict["version"]) == VERSION:
		parsed = _parse_chapter(dict.get("chapter"))
		if parsed == null:
			return false
	elif dict["mission_1_completed"]:
		parsed = _migrate_v1(record)
	level = int(dict["level"])
	xp = int(dict["xp"])
	mission_1_completed = dict["mission_1_completed"]
	last_result = record
	_applied = applied
	chapter = parsed
	return true


# Пройденная миссия v1: узел gates и выбор из двух предметов.
func _migrate_v1(record: Dictionary) -> Dictionary:
	var won: bool = record.get("result") is String and record["result"] == "victory"
	var max_hp: int = int(_balance["missions"][FIRST_NODE]["gate_hp"])
	var result: Dictionary = _empty_chapter()
	result["completed"][FIRST_NODE] = {
		"gate_hp": int(record.get("gate_hp", 0)) if won else 0,
		"gate_max_hp": max_hp,
		"hero_alive": won and record.get("hero_alive") is bool and record["hero_alive"],
		"goal_met": false,
		"mission_id": FIRST_NODE,
	}
	# Зерно берётся из файла, поэтому набор не меняется между загрузками.
	_make_offer(result, FIRST_NODE, record.get("attempt_id", ""), false)
	return result


# Проверенная копия раздела chapter или null, если в нём мусор.
func _parse_chapter(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	var source: Dictionary = value
	var rules: Dictionary = _balance["chapter"]
	var route: Variant = source.get("route")
	if not route is String or (route != "" and not rules["routes"].has(route)):
		return null
	if not source.get("completed") is Dictionary or not source.get("pending") is Dictionary:
		return null

	var completed: Dictionary = {}
	for node: Variant in source["completed"]:
		if not node is String or not node in rules["nodes"] or not source["completed"][node] is Dictionary:
			return null
		var entry: Dictionary = source["completed"][node]
		if not _is_count(entry.get("gate_hp")) or not _is_count(entry.get("gate_max_hp")):
			return null
		if not entry.get("hero_alive") is bool or not entry.get("goal_met") is bool:
			return null
		var mission_id: Variant = entry.get("mission_id")
		if not mission_id is String or not _balance["missions"].has(mission_id) \
				or _balance["missions"][mission_id]["node"] != node:
			return null
		completed[node] = {
			"gate_hp": int(entry["gate_hp"]),
			"gate_max_hp": int(entry["gate_max_hp"]),
			"hero_alive": entry["hero_alive"],
			"goal_met": entry["goal_met"],
			"mission_id": mission_id,
		}

	var items: Variant = _parse_ids(source.get("items"), _balance["items"].keys())
	var rewarded: Variant = _parse_ids(source.get("rewarded"), rules["reward_nodes"])
	if items == null or rewarded == null or items.size() > int(rules["item_slots"]):
		return null

	var pending: Dictionary = {}
	if not source["pending"].is_empty():
		var node: Variant = source["pending"].get("node")
		var options: Variant = _parse_ids(source["pending"].get("options"), _balance["items"].keys())
		if not node is String or not node in rules["reward_nodes"] or node in rewarded:
			return null
		if options == null or options.is_empty() or items.size() >= int(rules["item_slots"]):
			return null
		for id: String in options:
			if id in items:
				return null
		pending = {"node": node, "options": options}
	return {"route": route, "completed": completed, "items": items, "rewarded": rewarded, "pending": pending}


# Массив разных строк из known, иначе null.
func _parse_ids(value: Variant, known: Array) -> Variant:
	if not value is Array:
		return null
	var ids: Array = []
	for id: Variant in value:
		if not id is String or not id in known or id in ids:
			return null
		ids.append(id)
	return ids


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
