# Финал главы: портреты героев, ворота трёх боёв, маршрут, предметы и уровень.
extends Control

signal map_requested

const UiTheme = preload("res://game/ui_theme.gd")
const ChapterMap = preload("res://game/chapter_map.gd")


# Золотые лучи за заголовком.
class Rays extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, 80.0)
		for i in range(20):
			var angle: float = i * TAU / 20.0
			draw_colored_polygon(PackedVector2Array([c, c + Vector2.from_angle(angle - 0.07) * size.x,
				c + Vector2.from_angle(angle + 0.07) * size.x]), Color(1.0, 0.82, 0.35, 0.09))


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
	var content: VBoxContainer = ChapterMap.make_screen(self, 0.72)
	var rays := Rays.new()
	add_child(rays)
	move_child(rays, 1)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 16)
	var chapter: Dictionary = app.store.chapter

	var title: Label = UiTheme.title("Глава пройдена!", 60)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)

	var heroes: HBoxContainer = _row(content, 24)
	for type: String in ["archer", "guardian", "engineer"]:
		heroes.add_child(ChapterMap.Emblem.new(type, 144.0 if type == "guardian" else 108.0))
	level_label = _centered(content, "Итоговый уровень стража: %d" % app.store.level, 28)

	var gates: HBoxContainer = _row(content, 16)
	for node: String in app.balance["chapter"]["nodes"]:
		if not chapter["completed"].has(node):
			continue
		var done: Dictionary = chapter["completed"][node]
		var column: VBoxContainer = _plate(gates, 280.0)
		var name_label: Label = UiTheme.title(ChapterMap.node_name(app.balance, node), 24,
			UiTheme.ACCENT)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(name_label)
		var icon := TextureRect.new()
		icon.texture = UiTheme.icon("res_gate")
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size.y = 44
		column.add_child(icon)
		mission_labels[node] = _centered(column, "Ворота %d/%d. %s" % [done["gate_hp"],
			done["gate_max_hp"], "Страж выжил" if done["hero_alive"] else "Страж пал"],
			UiTheme.FONT_SIZE)

	var route: String = chapter["route"]
	var path: HBoxContainer = _row(content, 24)
	var names: Array = chapter["items"].map(func(id: String) -> String:
		return app.balance["items"][id]["name"])
	for id: String in chapter["items"]:
		path.add_child(ChapterMap.Emblem.new(id, 80.0))
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	path.add_child(words)
	items_label = UiTheme.label("Предметы: %s" % (", ".join(names) if not names.is_empty() else "нет"))
	words.add_child(items_label)
	route_label = UiTheme.label("Маршрут: %s"
		% (app.balance["chapter"]["routes"][route]["name"] if route != "" else "не выбран"))
	words.add_child(route_label)

	var buttons: HBoxContainer = _row(content, 20)
	reset_button = ChapterMap.button("Начать главу заново", 300)
	reset_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buttons.add_child(reset_button)
	map_button = ChapterMap.main_button("На карту", 320)
	map_button.pressed.connect(func() -> void: map_requested.emit())
	buttons.add_child(map_button)
	dialog = ChapterMap.ResetDialog.new()
	add_child(dialog)
	reset_button.pressed.connect(dialog.open)
	dialog.confirmed.connect(_on_reset)


func back() -> void:
	if dialog.visible:
		dialog.hide()
	else:
		map_requested.emit()


func _row(parent: Control, separation: int) -> HBoxContainer:
	var result := HBoxContainer.new()
	result.alignment = BoxContainer.ALIGNMENT_CENTER
	result.add_theme_constant_override("separation", separation)
	parent.add_child(result)
	return result


func _plate(parent: Control, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	parent.add_child(panel)
	var result := VBoxContainer.new()
	panel.add_child(result)
	return result


func _centered(parent: Control, value: String, font_size: int) -> Label:
	var result: Label = ChapterMap.text(value, font_size)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(result)
	return result


func _on_reset() -> void:
	if app.store.reset_chapter():
		map_requested.emit()
	else:
		dialog.error_label.show()
