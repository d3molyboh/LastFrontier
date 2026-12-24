# Пауза (минимальная заготовка, наполняется в 01.7).
extends Control

const UiTheme = preload("res://game/ui_theme.gd")

var main: Node


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	var title: Label = UiTheme.label("Пауза", UiTheme.FONT_BIG)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var resume: Button = UiTheme.button("Продолжить", 260)
	resume.pressed.connect(close)
	column.add_child(resume)
	main.battle_restarted.connect(hide)
	hide()


func open() -> void:
	if main.sim.phase == "finished":
		return
	main.sim.set_paused(true)
	show()


func close() -> void:
	main.sim.set_paused(false)
	hide()
