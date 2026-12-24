# Выбор предмета после первой победы в узле: нажатие по карточке, затем подтверждение.
extends Control

signal chosen

const UiTheme = preload("res://game/ui_theme.gd")
const ChapterMap = preload("res://game/chapter_map.gd")

var app: Node
var cards: Dictionary = {}
var bonus_label: Label
var confirm_button: Button
var error_label: Label
var selected: String = ""


func setup(p_app: Node) -> void:
	app = p_app
	var content: VBoxContainer = ChapterMap.make_screen(self)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 16)
	var pending: Dictionary = app.store.chapter["pending"]
	_centered(content, "Выберите предмет", UiTheme.FONT_BIG, UiTheme.GOLD)
	_centered(content, "Победа в узле «%s». Предмет останется у стража до конца главы."
		% ChapterMap.node_name(app.balance, pending["node"]), UiTheme.FONT_SIZE, UiTheme.TEXT)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)
	content.add_child(row)
	var group := ButtonGroup.new()
	var options: Array = pending["options"]
	for i in range(options.size()):
		var card: Button = _card(app.balance["items"][options[i]], i == 2)
		card.button_group = group
		card.pressed.connect(_select.bind(options[i]))
		cards[options[i]] = card
		row.add_child(card)

	error_label = _centered(content, "Не удалось сохранить, попробуйте ещё раз",
		UiTheme.FONT_SIZE, UiTheme.DANGER)
	error_label.hide()
	confirm_button = ChapterMap.button("Взять предмет", 320)
	confirm_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	confirm_button.disabled = true
	confirm_button.pressed.connect(_on_confirm)
	content.add_child(confirm_button)


func _centered(parent: Control, value: String, font_size: int, color: Color) -> Label:
	var result: Label = ChapterMap.text(value, font_size, color)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(result)
	return result


# Карточка целиком кнопка: подписи внутри не перехватывают нажатие.
func _card(item: Dictionary, for_goal: bool) -> Button:
	var card := Button.new()
	card.toggle_mode = true
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = Vector2(340, 320)
	var normal: StyleBoxFlat = UiTheme.box(Color("22222c"), UiTheme.PANEL_EDGE, 2)
	var picked: StyleBoxFlat = UiTheme.box(Color("3a2c17"), UiTheme.GOLD, 5)
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", normal)
	card.add_theme_stylebox_override("pressed", picked)
	card.add_theme_stylebox_override("hover_pressed", picked)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	column.add_theme_constant_override("separation", 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	column.add_child(ChapterMap.text(item["name"], 26, UiTheme.ACCENT))
	column.add_child(ChapterMap.text("Выгода", UiTheme.FONT_SMALL, UiTheme.GOOD))
	column.add_child(ChapterMap.text(item["gain"]))
	column.add_child(ChapterMap.text("Цена решения", UiTheme.FONT_SMALL, UiTheme.DANGER))
	column.add_child(ChapterMap.text(item["price"]))
	if for_goal:
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(spacer)
		bonus_label = ChapterMap.text("Третий вариант за цель", UiTheme.FONT_SMALL, UiTheme.GOLD)
		column.add_child(bonus_label)
	return card


func _select(id: String) -> void:
	selected = id
	confirm_button.disabled = false


func _on_confirm() -> void:
	if selected == "":
		return
	if app.store.choose_item(selected)["ok"]:
		chosen.emit()
	else:
		error_label.show()
