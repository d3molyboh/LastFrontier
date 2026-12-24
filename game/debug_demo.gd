# Отладочный прогон: -- --demo=<alive|dead|defeat> --profile=<файл> [--speed=<n>] [--shots=<каталог>].
# Прогон тактики: -- --demo=run --strategy=<stand|mobile|hold> --layout=<имя> --profile=<файл>
# (тактики и расстановки из tools/strategies.gd; в APK этой папки нет).
# Играет только командами sim/; исход получается сам и печатается как есть.
extends Node

const UiTheme = preload("res://game/ui_theme.gd")

const BUILDS: Array = [Vector2i(8, 4), Vector2i(9, 5), 0, 1, Vector2i(9, 3), 2]
# Где стоит страж: внизу у поворота (выживает) или под всей колонной (гибнет).
const HOLDS: Dictionary = {"alive": Vector2i(9, 6), "dead": Vector2i(10, 2)}
const SAFE_CELL := Vector2i(4, 4)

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
	if not mode in ["alive", "dead", "defeat", "run"]:
		printerr("--demo: alive, dead, defeat или run")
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
		main.ui_state["build_preview"] = {}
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
	main.ui_state["build_preview"] = {"cell": cell, "ok": main.sim.can_build(cell)["ok"],
		"range": main.balance["towers"]["crossbow"]["levels"][0]["range"]}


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


func _process(_delta: float) -> void:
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
