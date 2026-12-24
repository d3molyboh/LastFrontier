# Кнопки способностей стража: «Вызов», «Щит», «Дым» — по ключам sim.abilities.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")

const NAMES: Dictionary = {"taunt": "Вызов", "shield": "Щит", "smoke": "Дым"}
const BUTTON_SIZE := Vector2(164.0, 68.0)
const HINT_TIME: float = 1.6


# Кнопка с заливкой восстановления: полоса растёт, пока способность готовится.
class AbilityButton extends Button:
	const Palette = preload("res://game/ui_theme.gd")
	# Доля готовности 0…1.
	var share: float = 1.0
	var active: bool = false

	func show_state(p_share: float, p_active: bool) -> void:
		if share != p_share or active != p_active:
			share = p_share
			active = p_active
			# Действующая способность — яркая, хотя повторно нажать нельзя.
			if active:
				add_theme_stylebox_override("disabled",
					Palette.box(Color("8d6a24"), Color("ffe08a"), 4))
				add_theme_color_override("font_disabled_color", Palette.TEXT)
			else:
				remove_theme_stylebox_override("disabled")
				remove_theme_color_override("font_disabled_color")
			queue_redraw()

	func _draw() -> void:
		if share < 1.0:
			draw_rect(Rect2(3, 3, (size.x - 6) * share, size.y - 6), Color(0.45, 0.75, 1.0, 0.2))
			draw_rect(Rect2(6, size.y - 9, (size.x - 12) * share, 4), Color("6fc1ff"))


var main: Node
var buttons: Dictionary = {}
var column: VBoxContainer
var hint: PanelContainer
var hint_label: Label
var _hint_left: float = 0.0


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	hint = PanelContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_label = UiTheme.label("", UiTheme.FONT_SMALL)
	hint.add_child(hint_label)
	add_child(hint)
	hint.hide()
	main.battle_restarted.connect(_rebuild)


func _rebuild() -> void:
	for child in column.get_children():
		column.remove_child(child)
		child.queue_free()
	buttons.clear()
	_hint_left = 0.0
	hint.hide()
	for name: String in main.sim.abilities:
		var button := AbilityButton.new()
		button.custom_minimum_size = BUTTON_SIZE
		button.focus_mode = Control.FOCUS_NONE
		button.text = NAMES[name]
		button.pressed.connect(_use.bind(name))
		column.add_child(button)
		buttons[name] = button


func _use(name: String) -> void:
	var result: Dictionary = main.sim.use_ability(name)
	if result["ok"]:
		_hint_left = 0.0
		return
	hint_label.text = main.battle_input.reason_text(result)
	hint.reset_size()
	_hint_left = HINT_TIME


func _process(delta: float) -> void:
	if main == null or main.sim == null:
		return
	var sim: RefCounted = main.sim
	visible = not buttons.is_empty() and sim.phase != "finished"
	if not visible:
		return
	for name: String in buttons:
		_fill(buttons[name], name)
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	var bottom: float = view.y - maxf(UiTheme.BOTTOM_BAR, margins["bottom"] + 80.0) - 8.0
	column.size = column.get_combined_minimum_size()
	column.position = Vector2(margins["left"], bottom - column.size.y)
	if not sim.paused:
		_hint_left = maxf(0.0, _hint_left - delta)
	hint.visible = _hint_left > 0.0
	hint.position = column.position - Vector2(0.0, hint.size.y + 8.0)


func _fill(button: AbilityButton, name: String) -> void:
	var sim: RefCounted = main.sim
	var state: Dictionary = sim.abilities[name]
	var left: float = state["left"]
	var cooldown: float = state["cooldown"]
	var total: float = main.balance["abilities"][name]["cooldown"]
	var text: String = NAMES[name]
	if not sim.hero.alive:
		text += "\nСтраж пал"
	elif left > 0.0:
		text += "\nдействует %d с" % ceili(left)
	elif cooldown > 0.0:
		text += "\n%d с" % ceili(cooldown)
	button.text = text
	button.disabled = not sim.hero.alive or cooldown > 0.0
	var share: float = 1.0 - cooldown / total if sim.hero.alive else 1.0
	button.show_state(share, sim.hero.alive and left > 0.0)
