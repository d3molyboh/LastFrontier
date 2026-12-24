# Сборка сцены боя, цикл фиксированного шага и перезапуск.
extends Node2D

signal battle_restarted
# Вернуться на карту главы (слушает app.gd).
signal exit_requested
signal sim_event(event: Dictionary)
# Перед каждым шагом боя (нужно отладочному прогону).
signal sim_stepping

const Balance = preload("res://sim/balance.gd")
const BattleSim = preload("res://sim/battle_sim.gd")
const ProfileStore = preload("res://save/profile_store.gd")
const Iso = preload("res://game/iso.gd")
const UiTheme = preload("res://game/ui_theme.gd")
const FieldView = preload("res://game/field_view.gd")
const UnitsView = preload("res://game/units_view.gd")
const Hud = preload("res://game/hud.gd")
const BattleInput = preload("res://game/battle_input.gd")
const FieldMenu = preload("res://game/field_menu.gd")
const HeroBar = preload("res://game/hero_bar.gd")
const PauseMenu = preload("res://game/pause_menu.gd")
const ResultsPanel = preload("res://game/results_panel.gd")

const DEFAULT_PROFILE := "user://profile.json"

var profile_path: String = ""
# Задаются до add_child: миссия, предметы и общий профиль приложения.
var mission_id: String = "gates"
var items: Array[String] = []
var balance: Dictionary
var store: ProfileStore
var sim: BattleSim
var iso := Iso.new()
var field_view: FieldView
var units_view: UnitsView
var ui: CanvasLayer
var hud: Hud
var battle_input: BattleInput
var field_menu: FieldMenu
var hero_bar: HeroBar
var pause_menu: PauseMenu
var results_panel: ResultsPanel
# Состояние управления (пишет battle_input, остальные показывают):
# build_preview — {} или {cell, type, ok, range}; menu_cell — клетка меню стройки или null;
# selected_tower_id — башня с карточкой или -1; selected_hero_id — активный герой;
# armed — активный герой ждёт точку; drag — {} или план перетаскивания.
var ui_state: Dictionary = {"build_preview": {}, "menu_cell": null, "selected_tower_id": -1,
	"selected_hero_id": 0, "armed": false, "drag": {}}

# Скорость боя (кнопка ×1/×2, отладочный прогон) и остановка цикла для прогона.
# restart() скорость не сбрасывает.
var time_scale: float = 1.0
var max_steps: int = 8
var hold: bool = false

var _accumulator: float = 0.0
var _committed: bool = false


func _ready() -> void:
	var args: Dictionary = _user_args()
	if args.has("demo") and not args.has("profile"):
		printerr("--demo требует --profile=<файл>: настоящий профиль не трогаем")
		set_process(false)
		get_tree().quit(1)
		return
	if profile_path == "":
		profile_path = args.get("profile", DEFAULT_PROFILE)
	balance = Balance.load_balance()
	mission_id = args.get("mission", mission_id)
	if args.has("items"):
		items.assign(args["items"].split(",", false))
	if store == null:
		store = ProfileStore.new(profile_path, balance)
		store.load_profile()
	_assemble()
	restart()
	get_viewport().size_changed.connect(_relayout)
	if args.has("demo"):
		var demo: Node = load("res://game/debug_demo.gd").new()
		add_child(demo)
		demo.setup(self, args)


func _user_args() -> Dictionary:
	var result: Dictionary = {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			result[arg.get_slice("=", 0).trim_prefix("--")] = arg.substr(arg.find("=") + 1)
	return result


func _assemble() -> void:
	field_view = FieldView.new()
	add_child(field_view)
	units_view = UnitsView.new()
	add_child(units_view)
	battle_input = BattleInput.new()
	add_child(battle_input)
	ui = CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	hero_bar = HeroBar.new()
	field_menu = FieldMenu.new()
	pause_menu = PauseMenu.new()
	results_panel = ResultsPanel.new()
	for panel: Control in [hud, hero_bar, field_menu, pause_menu, results_panel]:
		ui.add_child(panel)
	for part: Node in [field_view, units_view, hud, hero_bar, battle_input, field_menu,
			pause_menu, results_panel]:
		part.call("setup", self)
	results_panel.replay_requested.connect(restart)
	results_panel.map_requested.connect(exit_requested.emit)
	pause_menu.map_requested.connect(exit_requested.emit)


func restart() -> void:
	sim = BattleSim.new(balance, store.level, store.new_attempt_id(), mission_id, items)
	_accumulator = 0.0
	_committed = false
	ui_state["build_preview"] = {}
	ui_state["menu_cell"] = null
	ui_state["selected_tower_id"] = -1
	ui_state["selected_hero_id"] = 0
	ui_state["armed"] = false
	ui_state["drag"] = {}
	_relayout()
	battle_restarted.emit()


# Доля шага, прошедшая с последнего step(), для плавного движения.
func alpha() -> float:
	return clampf(_accumulator / BattleSim.DT, 0.0, 1.0)


func _relayout() -> void:
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	# Поле занимает почти весь экран: панели лежат в пустых углах ромба.
	iso.layout(Rect2(margins["left"], margins["top"],
		view.x - margins["left"] - margins["right"], view.y - margins["top"] - margins["bottom"]),
		sim.map.width, sim.map.height)
	hud.relayout(margins)
	field_view.queue_redraw()


func _process(delta: float) -> void:
	_dispatch_events()
	if not hold and not sim.paused:
		# Эффекты догорают и после конца боя.
		units_view.advance(delta * time_scale)
	if not hold and not sim.paused and sim.phase != "finished":
		_accumulator += delta * time_scale
		var steps: int = 0
		while _accumulator >= BattleSim.DT and steps < max_steps and not hold and sim.phase != "finished":
			sim_stepping.emit()
			if hold:
				break
			units_view.snapshot()
			sim.step()
			units_view.after_step()
			_dispatch_events()
			_accumulator -= BattleSim.DT
			steps += 1
		# Отставание больше лимита сбрасываем, чтобы не догонять рывком.
		if steps >= max_steps:
			_accumulator = fmod(_accumulator, BattleSim.DT)
	if sim.phase == "finished" and not _committed:
		_committed = true
		results_panel.show_record(store.commit(sim.outcome))


func _dispatch_events() -> void:
	for event: Dictionary in sim.drain_events():
		sim_event.emit(event)


func _notification(what: int) -> void:
	# Только сворачивание приложения: потеря фокуса окна на ПК бой не останавливает.
	if what == NOTIFICATION_APPLICATION_PAUSED and pause_menu != null:
		pause_menu.open()
