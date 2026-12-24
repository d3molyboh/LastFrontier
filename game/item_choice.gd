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
	var title: Label = _centered(content, "Выберите предмет", UiTheme.FONT_BIG, UiTheme.GOLD)
	title.add_theme_font_override("font", UiTheme.head_font())
	_centered(content, "Победа в узле «%s». Предмет останется у стража до конца главы."
		% ChapterMap.node_name(app.balance, pending["node"]), UiTheme.FONT_SIZE, UiTheme.TEXT)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)
	content.add_child(row)
	var group := ButtonGroup.new()
	var options: Array = pending["options"]
	for i in range(options.size()):
		var card: Button = _card(options[i], i == 2)
		card.button_group = group
		card.pressed.connect(_select.bind(options[i]))
		cards[options[i]] = card
		row.add_child(card)

	error_label = _centered(content, "Не удалось сохранить, попробуйте ещё раз",
		UiTheme.FONT_SIZE, UiTheme.DANGER)
	error_label.hide()
	confirm_button = ChapterMap.button("Взять предмет", 320)
	confirm_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiTheme.make_primary(confirm_button)
	confirm_button.disabled = true
	confirm_button.pressed.connect(_on_confirm)
	content.add_child(confirm_button)


func _centered(parent: Control, value: String, font_size: int, color: Color) -> Label:
	var result: Label = ChapterMap.text(value, font_size, color)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(result)
	return result


# Карточка целиком кнопка: подписи внутри не перехватывают нажатие.
func _card(id: String, for_goal: bool) -> Button:
	var item: Dictionary = app.balance["items"][id]
	var card := Button.new()
	card.toggle_mode = true
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = Vector2(340, 390)
	var normal: StyleBoxTexture = UiTheme.skin("parchment", 16.0)
	var picked: StyleBoxTexture = UiTheme.skin("parchment_selected", 16.0)
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", normal)
	card.add_theme_stylebox_override("pressed", picked)
	card.add_theme_stylebox_override("hover_pressed", picked)
	UiTheme.add_press_feel(card)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 18)
	column.add_theme_constant_override("separation", 5)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	var emblem := ChapterMap.Emblem.new(id, 92.0)
	emblem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(emblem)
	var heading: Label = _centered(column, item["name"], 28, UiTheme.INK)
	heading.add_theme_font_override("font", UiTheme.head_font())
	_centered(column, "Выгода", UiTheme.FONT_SMALL, UiTheme.INK_DIM)
	_centered(column, item["gain"], UiTheme.FONT_SIZE, UiTheme.INK_GOOD) \
		.add_theme_font_override("font", UiTheme.FONT_BOLD)
	_centered(column, "Цена решения", UiTheme.FONT_SMALL, UiTheme.INK_DIM)
	_centered(column, item["price"], UiTheme.FONT_SIZE, UiTheme.INK_BAD) \
		.add_theme_font_override("font", UiTheme.FONT_BOLD)
	if for_goal:
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(spacer)
		bonus_label = _centered(column, "Третий вариант за цель", UiTheme.FONT_SMALL, UiTheme.INK)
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
