# Пауза: продолжить, начать заново (с подтверждением), на карту, последний итог.
extends Control

signal map_requested

const UiTheme = preload("res://game/ui_theme.gd")

var main: Node
var menu: VBoxContainer
var confirm: VBoxContainer
var resume_button: Button
var restart_button: Button
var last_button: Button
var map_button: Button
var confirm_button: Button
var keep_button: Button


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 24.0))
	center.add_child(panel)
	var pages := VBoxContainer.new()
	panel.add_child(pages)

	menu = _page(pages, "Пауза")
	resume_button = _button(menu, "Продолжить", close)
	UiTheme.make_primary(resume_button)
	resume_button.custom_minimum_size.y = 96.0
	resume_button.add_theme_font_size_override("font_size", 34)
	restart_button = _button(menu, "Начать заново", _show_page.bind(true))
	# Бой прерывается: исхода нет, прогресс не пишется.
	map_button = _button(menu, "На карту", func() -> void: map_requested.emit())
	# Второстепенное: без рамки и тусклым цветом.
	last_button = _button(menu, "Последний итог", _show_last)
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		last_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	last_button.add_theme_color_override("font_color", UiTheme.TEXT_DIM)

	confirm = _page(pages, "Начать заново?")
	var note: Label = UiTheme.label("Попытка не засчитается")
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm.add_child(note)
	confirm_button = _button(confirm, "Да, начать заново", func() -> void: main.restart())
	keep_button = _button(confirm, "Отмена", _show_page.bind(false))

	main.battle_restarted.connect(hide)
	hide()


func _page(parent: Control, title_text: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	parent.add_child(column)
	var title: Label = UiTheme.title(title_text)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	return column


func _button(parent: Control, text: String, action: Callable) -> Button:
	var result: Button = UiTheme.button(text, 360)
	result.custom_minimum_size.y = 72.0
	result.add_theme_font_size_override("font_size", 24)
	result.pressed.connect(action)
	parent.add_child(result)
	return result


func _show_page(asking: bool) -> void:
	menu.visible = not asking
	confirm.visible = asking


func _show_last() -> void:
	var panel: Control = main.results_panel
	panel.call("show_last" if panel.has_method("show_last") else "show_record", main.store.last_result)


func open() -> void:
	if main.sim.phase == "finished":
		return
	main.battle_input.cancel_build()
	main.battle_input.drop_press()
	main.sim.set_paused(true)
	if not visible:
		_show_page(false)
		last_button.visible = not main.store.last_result.is_empty()
		UiTheme.fade_in(self)
	show()


func close() -> void:
	main.sim.set_paused(false)
	hide()


# Esc и «Назад» на паузе: сначала закрывается то, что лежит поверх.
func back() -> void:
	if main.results_panel.visible:
		main.results_panel.hide()
	elif confirm.visible:
		_show_page(false)
	else:
		close()
