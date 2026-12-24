# Прогоны миссий главы ботом.
# godot --headless --path . -s tools/chapter_runs.gd -- [--mission=id] [--plan=имя|all]
#   [--hero=имя|all] [--branch=ветка,...] [--items=a,b] [--level=1] [--set=путь=число ...]
#   [--table] [--verbose] [--barriers]
# --barriers: бот ещё и ставит заставы на дороге.
# --table: все планы и все стражи одной миссии.
extends SceneTree

const Balance = preload("res://sim/balance.gd")
const ChapterBot = preload("res://tools/chapter_bot.gd")

const ROW := "%-9s %-7s %-8s %-5s %-8s %-5s %-6s %-4s %-6s %s"


func _init() -> void:
	quit(_run(OS.get_cmdline_user_args()))


func _run(args: PackedStringArray) -> int:
	var mission_id: String = "bridges_north"
	var plan: String = "mixed"
	var guard: String = "mobile"
	var branches: PackedStringArray = []
	var items: PackedStringArray = []
	var level: int = 1
	var table: bool = false
	var verbose: bool = false
	var barriers: bool = false
	var balance: Dictionary = Balance.load_balance()
	for arg in args:
		var parts: PackedStringArray = arg.split("=", true, 1)
		var value: String = parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"--mission":
				mission_id = value
			"--plan":
				plan = value
			"--hero":
				guard = value
			"--branch":
				branches = value.split(",", false)
			"--items":
				items = value.split(",", false)
			"--level":
				level = value.to_int() if value.is_valid_int() else 0
			"--set":
				if not _override(balance, value):
					return _error("Неверный --set: %s" % value)
			"--table":
				table = true
			"--barriers":
				barriers = true
			"--verbose":
				verbose = true
			_:
				return _error("Неизвестный аргумент: %s" % arg)
	var problem: String = _check(balance, mission_id, items, branches)
	if level < 1:
		problem = "Неверный уровень"
	if problem != "":
		return _error(problem)
	var plans: Array = ChapterBot.PLANS if table or plan == "all" else [plan]
	var guards: Array = ChapterBot.GUARDS if table or guard == "all" else [guard]
	if plans.any(func(n: String) -> bool: return not n in ChapterBot.PLANS) \
			or guards.any(func(n: String) -> bool: return not n in ChapterBot.GUARDS):
		return _error("Нет плана или тактики стража: %s %s" % [plan, guard])

	var chosen: Dictionary = ChapterBot.new(balance, "mixed", "idle", Array(branches)).branches
	print("Миссия: %s, уровень: %d, предметы: %s, ветки: %s, заставы: %s" % [mission_id, level,
		"-" if items.is_empty() else ",".join(items), ",".join(PackedStringArray(chosen.values())),
		"да" if barriers else "нет"])
	print(ROW % ["план", "страж", "исход", "врата", "герой/HP", "потер", "золото", "макс",
		"V волна", "время"])
	for p: String in plans:
		for g: String in guards:
			var result: Dictionary = ChapterBot.run(balance, {"mission": mission_id, "plan": p,
				"hero": g, "level": level, "items": Array(items), "branches": Array(branches),
				"barriers": barriers})
			if result.is_empty():
				return _error("Бой не закончился: %s %s" % [p, g])
			var outcome: String = "победа" if result["result"] == "victory" \
					else "пор.в%d" % result["wave"]
			var hero: String = "жив %d" % result["hero_hp"] if result["hero_alive"] else "пал"
			print(ROW % [p, g, outcome, str(result["gate_hp"]), hero, str(result["towers_lost"]),
				str(result["gold_left"]), str(result["max_level"]),
				str(result["v_wave"]) if result["v_wave"] > 0 else "-",
				"%.0f" % result["duration"]])
			if verbose:
				print(JSON.stringify(result))
	return 0


# Текст ошибки или пустая строка.
func _check(balance: Dictionary, mission_id: String, items: PackedStringArray,
		branches: PackedStringArray) -> String:
	if not balance["missions"].has(mission_id):
		return "Нет миссии: %s" % mission_id
	for item: String in items:
		if not balance["items"].has(item):
			return "Нет предмета: %s" % item
	for branch: String in branches:
		if not balance["towers"].values().any(func(f: Dictionary) -> bool:
				return f["branches"].has(branch)):
			return "Нет ветки: %s" % branch
	return ""


# Как в compare_runs: "enemies.knight.dps=12", элементы массивов — по номеру.
func _override(balance: Dictionary, spec: String) -> bool:
	var parts: PackedStringArray = spec.split("=")
	if parts.size() != 2 or not parts[1].is_valid_float():
		return false
	var keys: PackedStringArray = parts[0].split(".")
	var node: Variant = balance
	for i in range(keys.size()):
		var key: Variant = keys[i]
		if node is Array:
			if not keys[i].is_valid_int() or keys[i].to_int() < 0 or keys[i].to_int() >= node.size():
				return false
			key = keys[i].to_int()
		elif not node is Dictionary or not node.has(key):
			return false
		if i < keys.size() - 1:
			node = node[key]
		elif node[key] is int:
			if not parts[1].is_valid_int():
				return false
			node[key] = parts[1].to_int()
		elif node[key] is float:
			node[key] = parts[1].to_float()
		else:
			return false
	return true


func _error(message: String) -> int:
	printerr(message)
	return 1
