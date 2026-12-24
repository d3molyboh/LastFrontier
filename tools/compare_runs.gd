# Сравнение тактик в симуляции.
# godot --headless --path . -s tools/compare_runs.gd -- [--level=1] [--layout=имя|all]
#   [--strategy=имя|all] [--mission=id] [--items=a,b] [--set=путь=число ...] [--verbose]
# Расстановки и посты составлены для gates.
extends SceneTree

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const Strategies = preload("res://tools/strategies.gd")

const MAX_STEPS: int = 60 * 60 * 30
const ROW := "%-7s %-7s %-8s %-6s %-9s %-7s %-8s %-7s %-5s %s"


func _init() -> void:
	quit(_run(OS.get_cmdline_user_args()))


func _run(args: PackedStringArray) -> int:
	var level: int = 1
	var layout_name: String = "all"
	var strategy_name: String = "all"
	var verbose: bool = false
	var mission_id: String = "gates"
	var items: PackedStringArray = []
	var balance: Dictionary = Balance.load_balance()
	for arg in args:
		var parts: PackedStringArray = arg.split("=", true, 1)
		var value: String = parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"--level":
				if not value.is_valid_int() or value.to_int() < 1:
					return _error("Неверный уровень: %s" % arg)
				level = value.to_int()
			"--layout":
				layout_name = value
			"--strategy":
				strategy_name = value
			"--mission":
				mission_id = value
			"--items":
				items = value.split(",", false)
			"--verbose":
				verbose = true
			"--set":
				if not _override(balance, value):
					return _error("Неверный --set: %s" % value)
			_:
				return _error("Неизвестный аргумент: %s" % arg)
	var layouts: Array = Strategies.LAYOUTS.keys() if layout_name == "all" else [layout_name]
	var strategies: Array = Strategies.STRATEGIES if strategy_name == "all" else [strategy_name]
	for name: String in layouts:
		if not Strategies.LAYOUTS.has(name):
			return _error("Нет расстановки: %s" % name)
	for name: String in strategies:
		if not name in Strategies.STRATEGIES:
			return _error("Нет тактики: %s" % name)

	if not balance["missions"].has(mission_id):
		return _error("Нет миссии: %s" % mission_id)
	for item: String in items:
		if not balance["items"].has(item):
			return _error("Нет предмета: %s" % item)

	print("Уровень стража: %d" % level)
	if mission_id != "gates" or not items.is_empty():
		print("Миссия: %s, предметы: %s" % [mission_id, ",".join(items)])
	print(ROW % ["layout", "tactic", "result", "gate", "hero", "hp", "xp/got", "time", "kills",
		"min hp по волнам"])
	for layout: String in layouts:
		for strategy: String in strategies:
			var run: Dictionary = _battle(balance, level, layout, strategy, mission_id, items)
			if run.is_empty():
				return _error("Бой не закончился: %s %s" % [layout, strategy])
			var fate: String = "жив" if run["hero_alive"] else "пал в%d" % run["death_wave"]
			var mins: Array = run["min_hp"].map(func(v: Variant) -> String:
				return "-" if v == null else str(v))
			print(ROW % [layout, strategy, run["result"], str(run["gate_hp"]), fate,
				str(run["hero_hp"]), "%d/%d" % [run["mission_xp"], run["awarded_xp"]],
				"%.1f" % run["duration"], str(run["kills"]), "/".join(mins)])
			if verbose:
				print(JSON.stringify(run))
	return 0


func _battle(balance: Dictionary, level: int, layout: String, strategy: String,
		mission_id: String, items: PackedStringArray) -> Dictionary:
	var sim := BattleSim.new(balance, level, "compare", mission_id, Array(items))
	var player := Strategies.new(strategy, layout)
	var min_hp: Array = []
	min_hp.resize(sim.mission["waves"].size())
	var death_wave: int = 0
	player.tick(sim)
	sim.start_wave()
	for i in range(MAX_STEPS):
		player.tick(sim)
		sim.step()
		var wave: int = sim.wave_index
		var hp: int = ceili(sim.hero.hp)
		if min_hp[wave] == null or hp < min_hp[wave]:
			min_hp[wave] = hp
		for event: Dictionary in sim.drain_events():
			if event["type"] == "hero_died":
				death_wave = wave + 1
		if sim.phase == "finished":
			var towers: Array = sim.towers.map(func(t: RefCounted) -> Array:
				return [t.cell.x, t.cell.y, t.level])
			return {
				"level": level, "layout": layout, "strategy": strategy,
				"result": sim.outcome["result"], "gate_hp": sim.gate_hp,
				"hero_alive": sim.hero.alive, "death_wave": death_wave,
				"hero_hp": ceili(sim.hero.hp), "mission_xp": sim.mission_xp,
				"awarded_xp": sim.outcome["awarded_xp"], "duration": snappedf(sim.time, 0.001),
				"kills": sim.kills, "wave_reached": sim.wave_index + 1,
				"min_hp": min_hp, "towers": towers, "gold_left": sim.gold,
			}
	return {}


# "enemies.knight.dps=12"; элементы массивов — по номеру: towers.crossbow.levels.0.damage=10.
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
