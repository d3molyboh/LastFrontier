# Итоги (минимальная заготовка, наполняется в 01.8).
extends Control

signal replay_requested

const UiTheme = preload("res://game/ui_theme.gd")

var main: Node
var _title: Label
var _details: Label


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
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
	_title = UiTheme.label("", UiTheme.FONT_BIG)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_title)
	_details = UiTheme.label()
	column.add_child(_details)
	var replay: Button = UiTheme.button("Сыграть снова", 300)
	replay.pressed.connect(func() -> void: replay_requested.emit())
	column.add_child(replay)
	main.battle_restarted.connect(hide)
	hide()


func show_record(record: Dictionary) -> void:
	_title.text = "Победа" if record["result"] == "victory" else "Поражение"
	var reason: String = {"defeat": " (поражение)", "hero_dead": " (страж пал)"}.get(record["zero_reason"], "")
	_details.text = "Ворота: %d\nСтраж: %s\nОпыт: +%d%s\nУровень: %d → %d" % [
		record["gate_hp"], "жив" if record["hero_alive"] else "пал", record["awarded_xp"], reason,
		record["level_before"], record["level_after"]]
	if not record.get("saved", true):
		_details.text += "\nПрогресс не сохранён"
	show()
