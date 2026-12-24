# Главная сцена: карта главы, выбор предмета, финал и бой. Профиль один на приложение.
extends Node

const Balance = preload("res://sim/balance.gd")
const ProfileStore = preload("res://save/profile_store.gd")
const ChapterMap = preload("res://game/chapter_map.gd")
const ItemChoice = preload("res://game/item_choice.gd")
const ChapterFinal = preload("res://game/chapter_final.gd")
const UiTheme = preload("res://game/ui_theme.gd")
const BATTLE_SCENE: PackedScene = preload("res://game/main.tscn")

const DEFAULT_PROFILE := "user://profile.json"

# Можно задать до add_child (тесты).
var profile_path: String = ""
var balance: Dictionary
var store: ProfileStore
# Открытый экран главы или null во время боя.
var screen: Control
# Сцена боя или null.
var battle: Node


func _ready() -> void:
	var args: Dictionary = _user_args()
	if args.has("demo"):
		# Отладочный прогон сам проверяет аргументы и работает со своим профилем.
		battle = BATTLE_SCENE.instantiate()
		add_child(battle)
		return
	if profile_path == "":
		profile_path = args.get("profile", DEFAULT_PROFILE)
	balance = Balance.load_balance()
	store = ProfileStore.new(profile_path, balance)
	store.load_profile()
	show_map()


func _user_args() -> Dictionary:
	var result: Dictionary = {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			result[arg.get_slice("=", 0).trim_prefix("--")] = arg.substr(arg.find("=") + 1)
	return result


# Пока предмет не выбран, вместо карты открывается выбор.
func show_map() -> void:
	if not store.chapter["pending"].is_empty():
		var choice := ItemChoice.new()
		_show(choice)
		choice.chosen.connect(show_map)
		return
	var map := ChapterMap.new()
	_show(map)
	map.play_requested.connect(start_battle)
	map.final_requested.connect(show_final)


func show_final() -> void:
	var final := ChapterFinal.new()
	_show(final)
	final.map_requested.connect(show_map)


func start_battle(node: String) -> void:
	var state: String = store.node_state(node)
	if battle != null or (state != "open" and state != "completed"):
		return
	var mission: String = store.mission_for(node)
	if mission == "":
		return
	_drop_screen()
	battle = BATTLE_SCENE.instantiate()
	battle.mission_id = mission
	battle.items.assign(store.chapter["items"])
	battle.profile_path = profile_path
	battle.store = store
	battle.exit_requested.connect(_on_battle_exit)
	add_child(battle)


# Выход из боя: после победы в последнем узле открываются итоги главы.
func _on_battle_exit() -> void:
	if battle == null:
		return
	var outcome: Dictionary = battle.sim.outcome
	var finale: bool = outcome.get("result", "") == "victory" \
		and outcome.get("node", "") == balance["chapter"]["nodes"].back() and store.chapter_finished()
	remove_child(battle)
	battle.queue_free()
	battle = null
	if finale and store.chapter["pending"].is_empty():
		show_final()
	else:
		show_map()


func _show(next: Control) -> void:
	_drop_screen()
	screen = next
	add_child(screen)
	screen.setup(self)
	UiTheme.fade_in(screen)


func _drop_screen() -> void:
	if screen == null:
		return
	remove_child(screen)
	screen.queue_free()
	screen = null


# «Назад» в бою обрабатывает battle_input; на карте приложение не закрывается.
# Отложенно: во время рассылки уведомления дерево занято и экран сменить нельзя.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and screen != null and screen.has_method("back"):
		screen.call_deferred("back")
