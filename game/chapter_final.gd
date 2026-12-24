# Финал главы: маршрут, предметы, уровень и состояние ворот по миссиям.
extends Control

signal map_requested

const UiTheme = preload("res://game/ui_theme.gd")
const ChapterMap = preload("res://game/chapter_map.gd")
const ResultsPanel = preload("res://game/results_panel.gd")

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

	var banner := PanelContainer.new()
	banner.add_theme_stylebox_override("panel", UiTheme.skin("banner_victory", 12.0))
	banner.custom_minimum_size.x = 760
	banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(banner)
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 28)
	banner.add_child(head)
	var left := ResultsPanel.OutcomeIcon.new()
	head.add_child(left)
	var title: Label = UiTheme.title("Глава пройдена", 42)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(title)
	head.add_child(ResultsPanel.OutcomeIcon.new())
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 20.0))
	panel.custom_minimum_size.x = 760
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)

	var route: String = chapter["route"]
	route_label = _line(column, "Маршрут: %s"
		% (app.balance["chapter"]["routes"][route]["name"] if route != "" else "не выбран"))
	var names: Array = chapter["items"].map(func(id: String) -> String: return app.balance["items"][id]["name"])
	items_label = _line(column, "Предметы: %s" % (", ".join(names) if not names.is_empty() else "нет"))
	level_label = _line(column, "Итоговый уровень стража: %d" % app.store.level)
	if not chapter["items"].is_empty():
		var shelf := HBoxContainer.new()
		shelf.add_theme_constant_override("separation", 10)
		column.add_child(shelf)
		shelf.add_child(ChapterMap.Emblem.new("guardian", 64.0))
		for id: String in chapter["items"]:
			shelf.add_child(ChapterMap.Emblem.new(id, 64.0))
	column.add_child(HSeparator.new())
	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("h_separation", 28)
	table.add_theme_constant_override("v_separation", 8)
	column.add_child(table)
	for node: String in app.balance["chapter"]["nodes"]:
		if not chapter["completed"].has(node):
			continue
		var done: Dictionary = chapter["completed"][node]
		var name_label: Label = UiTheme.title(ChapterMap.node_name(app.balance, node),
			UiTheme.FONT_SIZE, UiTheme.ACCENT)
		table.add_child(name_label)
		var result: Label = UiTheme.label("Ворота %d/%d. %s" % [done["gate_hp"], done["gate_max_hp"],
			"Страж выжил" if done["hero_alive"] else "Страж пал"])
		table.add_child(result)
		mission_labels[node] = result

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	content.add_child(buttons)
	map_button = ChapterMap.button("На карту", 280)
	UiTheme.make_primary(map_button)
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
