# Финал главы: маршрут, предметы, уровень и состояние ворот по миссиям.
extends Control

signal map_requested

const UiTheme = preload("res://game/ui_theme.gd")
const ChapterMap = preload("res://game/chapter_map.gd")

var app: Node
var route_label: Label
var items_label: Label
var level_label: Label
var mission_labels: Dictionary = {}
var map_button: Button
var reset_button: Button
var dialog: ChapterMap.ResetDialog


func setup(p_app: Node) -> void:
	app = p_app
	var content: VBoxContainer = ChapterMap.make_screen(self)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	var chapter: Dictionary = app.store.chapter

	var title: Label = UiTheme.label("Глава пройдена", UiTheme.FONT_BIG, UiTheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 760
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var route: String = chapter["route"]
	route_label = _line(column, "Маршрут: %s"
		% (app.balance["chapter"]["routes"][route]["name"] if route != "" else "не выбран"))
	var names: Array = chapter["items"].map(func(id: String) -> String: return app.balance["items"][id]["name"])
	items_label = _line(column, "Предметы: %s" % (", ".join(names) if not names.is_empty() else "нет"))
	level_label = _line(column, "Итоговый уровень стража: %d" % app.store.level)
	column.add_child(HSeparator.new())
	for node: String in app.balance["chapter"]["nodes"]:
		if not chapter["completed"].has(node):
			continue
		var done: Dictionary = chapter["completed"][node]
		_line(column, ChapterMap.node_name(app.balance, node), UiTheme.ACCENT)
		mission_labels[node] = _line(column, "Ворота %d/%d. %s" % [done["gate_hp"], done["gate_max_hp"],
			"Страж выжил" if done["hero_alive"] else "Страж пал"])

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	content.add_child(buttons)
	map_button = ChapterMap.button("На карту", 280)
	map_button.pressed.connect(func() -> void: map_requested.emit())
	buttons.add_child(map_button)
	reset_button = ChapterMap.button("Начать главу заново", 280)
	buttons.add_child(reset_button)
	dialog = ChapterMap.ResetDialog.new()
	add_child(dialog)
	reset_button.pressed.connect(dialog.open)
	dialog.confirmed.connect(_on_reset)


func back() -> void:
	if dialog.visible:
		dialog.hide()
	else:
		map_requested.emit()


func _line(parent: Control, value: String, color: Color = UiTheme.TEXT) -> Label:
	var result: Label = ChapterMap.text(value, UiTheme.FONT_SIZE, color)
	parent.add_child(result)
	return result


func _on_reset() -> void:
	if app.store.reset_chapter():
		map_requested.emit()
	else:
		dialog.error_label.show()
