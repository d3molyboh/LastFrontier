# Отладочный прогон: -- --demo=<alive|dead|defeat> --profile=<файл> [--speed=<n>] [--shots=<каталог>].
# Прогон тактики: -- --demo=run --strategy=<stand|mobile|hold> --layout=<имя> --profile=<файл>
# (тактики и расстановки из tools/strategies.gd; в APK этой папки нет).
# Играет только командами sim/; исход получается сам и печатается как есть.
# Показ интерфейса: -- --demo=show [--mission=<id>] [--items=<id,…>] — кадры для проверки глазами;
# золото, враги и урон в нём подставляются напрямую.
extends Node

const UiTheme = preload("res://game/ui_theme.gd")

const BUILDS: Array = [Vector2i(8, 4), Vector2i(9, 5), 0, 1, Vector2i(9, 3), 2]
# Где стоит страж: внизу у поворота (выживает) или под всей колонной (гибнет).
const HOLDS: Dictionary = {"alive": Vector2i(9, 6), "dead": Vector2i(10, 2)}
const SAFE_CELL := Vector2i(4, 4)
# Башни показа: тип, уровень, ветка V уровня. Типы, которых нет в миссии, пропускаются.
const SHOW_TOWERS: Array = [
	["ballista", 4, ""], ["crossbow", 1, ""], ["catapult", 1, ""], ["crossbow", 3, ""],
	["catapult", 5, "tar"], ["crossbow", 5, "split"], ["ballista", 5, "siege"],
	["crossbow", 5, "burst"], ["catapult", 5, "blast"], ["ballista", 5, "rapid"],
	["ballista", 1, ""], ["catapult", 3, ""],
]

var main: Node
var mode: String
var shots_dir: String = ""
var _next_build: int = 0
var _order := Vector2i(-1, -1)
var _taken: Dictionary = {}
var _busy: bool = false
var _pierced: bool = false
var _died_at: float = -1.0
var _wave_at: float = 0.0
var _finishing: bool = false
# Только для режима run.
var _player: RefCounted
var _frames: int = 0
var _started_usec: int = 0


func setup(p_main: Node, args: Dictionary) -> void:
	main = p_main
	mode = args["demo"]
	if not mode in ["alive", "dead", "defeat", "run", "show"]:
		printerr("--demo: alive, dead, defeat, run или show")
		get_tree().quit(1)
		return
	if mode == "run" and not _setup_player(args):
		get_tree().quit(1)
		return
	var speed: float = maxf(0.1, float(args.get("speed", "1")))
	main.time_scale = speed
	main.max_steps = maxi(8, ceili(speed * 4.0))
	if args.has("shots") and DisplayServer.get_name() != "headless":
		shots_dir = args["shots"]
		DirAccess.make_dir_recursive_absolute(shots_dir)
	if mode == "show":
		# Шаги боя показ делает сам.
		main.hold = true
		_show.call_deferred()
		return
	main.sim_stepping.connect(_on_step)
	main.sim_event.connect(_on_event)


func _setup_player(args: Dictionary) -> bool:
	var script: GDScript = load("res://tools/strategies.gd")
	if script == null:
		printerr("--demo=run: нет tools/strategies.gd")
		return false
	var constants: Dictionary = script.get_script_constant_map()
	var strategy: String = args.get("strategy", "")
	var layout: String = args.get("layout", "")
	if not strategy in constants["STRATEGIES"] or not constants["LAYOUTS"].has(layout):
		printerr("--demo=run: нужны --strategy=<%s> и --layout=<%s>" % [
			"|".join(constants["STRATEGIES"]), "|".join(constants["LAYOUTS"].keys())])
		return false
	_player = script.new(strategy, layout)
	return true


func _on_event(event: Dictionary) -> void:
	match event["type"]:
		"shot":
			if event["pierce"]:
				_pierced = true
		"hero_died":
			_died_at = main.sim.time
		"wave_started":
			_wave_at = main.sim.time


func _on_step() -> void:
	var sim: RefCounted = main.sim
	if _busy:
		return
	if mode == "run":
		# Тот же порядок, что в tools/compare_runs.gd.
		if sim.phase == "ready":
			_player.tick(sim)
			sim.start_wave()
			_started_usec = Time.get_ticks_usec()
		_player.tick(sim)
		return
	if sim.phase == "ready":
		if mode != "defeat" and shots_dir != "":
			if not _taken.has("01_preview_ok"):
				_preview(Vector2i(8, 4))
				_capture("01_preview_ok")
				return
			if not _taken.has("02_preview_bad"):
				_preview(Vector2i(7, 6))
				_capture("02_preview_bad")
				return
		main.battle_input.cancel_build()
		sim.start_wave()
	if mode != "defeat":
		_play(sim)
	_take_moments(sim)


func _play(sim: RefCounted) -> void:
	while _next_build < BUILDS.size():
		var action: Variant = BUILDS[_next_build]
		var result: Dictionary = sim.build(action) if action is Vector2i else sim.upgrade(sim.towers[action].id)
		if not result["ok"]:
			break
		_next_build += 1
	if not sim.hero.alive:
		return
	var retreat: bool = mode == "alive" and sim.hero.hp < sim.hero.max_hp * 0.25
	var want: Vector2i = SAFE_CELL if retreat else HOLDS[mode]
	if want != _order and sim.move_hero(want)["ok"]:
		_order = want
	if not retreat and sim.link_target_id == -1:
		for tower: RefCounted in sim.towers:
			if Vector2(tower.cell).distance_to(Vector2(HOLDS[mode])) <= main.balance["hero"]["link_radius"]:
				sim.link(tower.id)
				break


func _take_moments(sim: RefCounted) -> void:
	if shots_dir == "":
		return
	var into: float = sim.time - _wave_at
	var wave: int = sim.wave_index
	if sim.gate_hp <= sim.gate_max_hp * 0.3 and not _taken.has("12_gate_damaged"):
		_capture("12_gate_damaged")
	elif _pierced and not _taken.has("05_pierce"):
		_capture("05_pierce")
	elif wave == 0 and into > 14.0 and not _taken.has("03_wave1"):
		if not sim.towers.is_empty():
			main.ui_state["selected_tower_id"] = sim.towers[0].id
		_capture("03_wave1_selected")
		_taken["03_wave1"] = true
	elif wave == 1 and into > 8.0 and not _taken.has("13_pause"):
		_capture_pause()
	elif sim.phase == "prep" and sim.prep_left < 4.0 and not _taken.has("04_prep"):
		_capture("04_prep")
	elif wave == 2 and into > 13.0 and not _taken.has("06_wave3"):
		_capture("06_wave3")
	elif wave == 3 and into > 12.0 and not _taken.has("07_knight"):
		_capture("07_knight")
	elif wave == 4 and into > 12.0 and not _taken.has("08_wave5"):
		_capture("08_wave5")
	elif sim.hero.alive and sim.hero.hp < sim.hero.max_hp * UiTheme.LOW_HP_SHARE and not _taken.has("09_low_hp"):
		_capture("09_low_hp")
	elif _died_at >= 0.0 and sim.time - _died_at > 2.0 and not _taken.has("10_hero_dead"):
		_capture("10_hero_dead")


func _preview(cell: Vector2i) -> void:
	main.battle_input.open_build(cell)
	main.battle_input.choose_type("crossbow")


# Бой стоит, пока кадр не нарисован и не сохранён.
func _capture(title: String) -> void:
	_busy = true
	_taken[title] = true
	main.hold = true
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path: String = shots_dir.path_join("%s_%s.png" % [mode, title])
	var error: Error = get_viewport().get_texture().get_image().save_png(path)
	print("DEMO shot %s %s" % [path, error_string(error)])
	main.ui_state["selected_tower_id"] = -1
	main.hold = false
	_busy = false


func _capture_pause() -> void:
	main.pause_menu.open()
	await _capture("13_pause")
	main.pause_menu.close()


func _show() -> void:
	var sim: RefCounted = main.sim
	var several: bool = sim.map.lane_count() > 1
	await _frame("01_ready")

	# Меню на дороге: застава и «сюда».
	var road: Vector2i = _road_spot(5)
	sim.gold = 150
	main.battle_input.open_build(road)
	main.battle_input.choose_type("barrier")
	await _frame("02_road_menu")
	main.battle_input.cancel_build()

	# Хватает на часть башен: видно и доступные, и недоступные.
	sim.gold = 150
	var types: Array = sim.mission["towers"]
	var spots: Array[Vector2i] = _spots(SHOW_TOWERS.size())
	main.battle_input.open_build(spots[0])
	main.battle_input.choose_type(types[types.size() - 1])
	await _frame("02_build")
	main.battle_input.cancel_build()

	var built: Array[int] = []
	sim.gold = 100000
	for plan: Array in SHOW_TOWERS:
		if not plan[0] in types:
			continue
		var level: int = mini(plan[1], sim.mission["max_level"])
		var id: int = sim.build(spots[built.size()], plan[0])["tower_id"]
		for next in range(2, level + 1):
			sim.upgrade(id, plan[2] if next == 5 else "")
		built.append(id)
		if not several and built.size() == 2:
			break
	var barrier: int = sim.build(road, "barrier")["tower_id"]
	sim.upgrade(barrier)
	sim.gold = 200
	# Стрелок и инженер расходятся по своим местам, чтобы в кадре были все.
	var posts: Array[Vector2i] = [Vector2i(5, 3), Vector2i(5, 5)]
	for hero: RefCounted in sim.heroes.slice(1):
		sim.move_hero(posts[hero.id - 1], hero.id)
	sim.start_wave()
	_advance(4.0)
	sim.spawn_enemy("knight", 4.0)
	sim.spawn_enemy("runner", 3.0)
	if several:
		sim.spawn_enemy("sapper", 7.0, 1)
		sim.spawn_enemy("sapper", 5.0, 0)
		sim.spawn_enemy("ram", 4.0, 0)
		sim.spawn_enemy("knight", 6.0, 1)
	_advance(1.4)
	await _frame("03_battle")
	main.ui_state["selected_tower_id"] = barrier
	await _frame("03_barrier_card")
	main.ui_state["selected_tower_id"] = -1
	# Подряд идущие кадры: ходьба, удары и эффекты.
	for i in range(4):
		_advance(0.1)
		await _frame("03_step%d" % (i + 1))

	if several:
		main.ui_state["selected_tower_id"] = built[0]
		await _frame("04_branch")
		main.ui_state["selected_tower_id"] = -1

	for enemy: RefCounted in sim.enemies:
		if enemy.type == "ram":
			sim.resolve_damage([{"target": "enemy", "id": enemy.id,
				"amount": enemy.hp - enemy.max_hp * 0.45, "physical": false}])
	sim.move_hero(Vector2i(4, 3) if several else Vector2i(9, 4))
	_advance(1.6)
	var near: Dictionary = sim.map.nearest_on_lane(sim.hero.pos, 0)
	sim.spawn_enemy("infantry", maxf(0.0, near["dist"] - 1.6))
	sim.spawn_enemy("infantry", maxf(0.0, near["dist"] - 2.2))
	sim.link(built[1])
	if sim.heroes.size() > 1:
		# Повреждённые башни — чтобы было что чинить; приказ стрелку — кольцо и маршрут.
		sim.resolve_damage(sim.towers.map(func(tower: RefCounted) -> Dictionary:
			return {"target": "tower", "id": tower.id, "amount": tower.max_hp * 0.4,
				"physical": false}))
		main.battle_input.select_hero(1)
	for ability: String in sim.abilities:
		sim.use_ability(ability)
	_advance(0.3)
	if sim.heroes.size() > 1:
		sim.move_hero(Vector2i(7, 2), 1)
		_advance(0.1)
	await _frame("05_abilities")

	# Нажатие «Вызова» без целей и гибель выбранной башни.
	main.ui_state["selected_tower_id"] = built[1]
	await get_tree().process_frame
	sim.resolve_damage([{"target": "tower", "id": built[0], "amount": 100000.0,
		"physical": false}])
	_advance(0.25)
	await _frame("06_destroyed")
	print("DEMO mode=show mission=%s towers=%d texture_mem=%.1fMB" % [sim.mission_id,
		sim.towers.size(), RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0])
	get_tree().quit(0)


# Клетка дороги линии 0 под заставу: первая годная от dist к воротам.
func _road_spot(dist: int) -> Vector2i:
	var sim: RefCounted = main.sim
	for at in range(dist, int(sim.map.lane_length(0))):
		var cell := Vector2i(sim.map.pos_at(at, 0).round())
		if sim.tower_system.place_reason(sim, cell, "barrier") == "":
			return cell
	return Vector2i(-1, -1)


# Свободные клетки, откуда видно больше всего дороги; не вплотную друг к другу.
func _spots(count: int) -> Array[Vector2i]:
	var map: RefCounted = main.sim.map
	var scored: Array = []
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			if map.cell_class(cell) != "free":
				continue
			var score: int = 0
			for lane in range(map.lane_count()):
				for i in range(int(map.lane_length(lane)) + 1):
					if map.pos_at(i, lane).distance_to(Vector2(cell)) <= 2.0:
						score += 1
			scored.append([score * 1000 - y * 13 - x, cell])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var result: Array[Vector2i] = []
	for gap: float in [1.9, 1.0]:
		for entry: Array in scored:
			var cell: Vector2i = entry[1]
			if result.size() < count and not result.any(func(other: Vector2i) -> bool:
					return Vector2(other).distance_to(Vector2(cell)) < gap):
				result.append(cell)
	return result


func _advance(seconds: float) -> void:
	var sim: RefCounted = main.sim
	for i in range(roundi(seconds / sim.DT)):
		main.units_view.snapshot()
		sim.step()
		main.units_view.after_step()
		main._dispatch_events()
		main.units_view.advance(sim.DT)


func _frame(title: String) -> void:
	for i in range(3):
		await get_tree().process_frame
	if shots_dir == "":
		return
	await RenderingServer.frame_post_draw
	var path: String = shots_dir.path_join("%s_%s.png" % [main.sim.mission_id, title])
	var error: Error = get_viewport().get_texture().get_image().save_png(path)
	print("DEMO shot %s %s" % [path, error_string(error)])


func _process(_delta: float) -> void:
	if mode == "show":
		return
	if _started_usec > 0 and not _finishing:
		_frames += 1
	if _finishing or main == null or main.sim.phase != "finished" or _busy:
		return
	_finishing = true
	if mode == "run":
		var wall: float = (Time.get_ticks_usec() - _started_usec) / 1000000.0
		print("DEMO perf wall=%.1f frames=%d fps=%.1f" % [wall, _frames, _frames / wall])
	_finish()


func _finish() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if shots_dir != "":
		# Панель итогов проявляется плавно: кадр нужен после этого.
		await get_tree().create_timer(main.results_panel.FADE_TIME + 0.1).timeout
		await _capture("11_results")
	var out: Dictionary = main.sim.outcome
	if mode == "run":
		_print_run(out)
		get_tree().quit(0)
		return
	print("DEMO mode=%s result=%s hero_alive=%s gate=%d waves=%d kills=%d awarded_xp=%d duration=%.1f" % [
		mode, out["result"], out["hero_alive"], out["gate_hp"], main.sim.wave_index + 1,
		out["kills"], out["awarded_xp"], out["duration"]])
	get_tree().quit(0)


func _print_run(out: Dictionary) -> void:
	var record: Dictionary = main.store.last_result
	print(JSON.stringify({
		"result": out["result"], "gate_hp": out["gate_hp"], "hero_alive": out["hero_alive"],
		"hero_hp": ceili(main.sim.hero.hp), "mission_xp": out["mission_xp"],
		"awarded_xp": out["awarded_xp"], "duration": snappedf(out["duration"], 0.001),
		"level_before": int(record["level_before"]), "level_after": int(record["level_after"]),
	}, "", false))
