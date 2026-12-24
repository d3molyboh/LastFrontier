# Выбор предмета после первой победы в узле: тап по большой карточке, затем «Взять».
extends Control

signal chosen

const UiTheme = preload("res://game/ui_theme.gd")
const ChapterMap = preload("res://game/chapter_map.gd")

const CARD := Vector2(372.0, 430.0)
# На сколько поднимается выбранная карточка.
const LIFT: float = 18.0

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
	var title: Label = UiTheme.title("Новый предмет", 44)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	content.add_child(row)
	var group := ButtonGroup.new()
	var options: Array = app.store.chapter["pending"]["options"]
	for i in range(options.size()):
		# Держатель не даёт контейнеру вернуть поднятую карточку на место.
		var holder := Control.new()
		holder.custom_minimum_size = CARD + Vector2(0, LIFT)
		row.add_child(holder)
		var card: Button = _card(options[i], i == 2)
		card.position.y = LIFT
		card.size = CARD
		card.button_group = group
		card.pressed.connect(_select.bind(options[i]))
		cards[options[i]] = card
		holder.add_child(card)

	error_label = ChapterMap.text("Не удалось сохранить, попробуйте ещё раз", 24, UiTheme.DANGER)
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.hide()
	content.add_child(error_label)
	confirm_button = ChapterMap.main_button("Взять", 360)
	confirm_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	confirm_button.disabled = true
	confirm_button.pressed.connect(_on_confirm)
	content.add_child(confirm_button)


# Карточка целиком кнопка: подписи внутри не перехватывают нажатие.
func _card(id: String, for_goal: bool) -> Button:
	var item: Dictionary = app.balance["items"][id]
	var card := Button.new()
	card.toggle_mode = true
	card.focus_mode = Control.FOCUS_NONE
	var normal: StyleBoxTexture = UiTheme.skin("parchment", 16.0)
	var picked: StyleBoxTexture = UiTheme.skin("parchment_selected", 16.0)
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", normal)
	card.add_theme_stylebox_override("pressed", picked)
	card.add_theme_stylebox_override("hover_pressed", picked)
	var glow := Panel.new()
	var halo: StyleBoxFlat = UiTheme.box(Color(0, 0, 0, 0), Color("ffe27a"), 6, 0.0)
	halo.draw_center = false
	halo.set_corner_radius_all(16)
	halo.shadow_color = Color(1.0, 0.85, 0.3, 0.55)
	halo.shadow_size = 18
	glow.add_theme_stylebox_override("panel", halo)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.hide()
	card.add_child(glow)
	card.toggled.connect(func(on: bool) -> void:
		glow.visible = on
		card.create_tween().tween_property(card, "position:y", 0.0 if on else LIFT, 0.12))

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 20)
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	var top := Control.new()
	top.custom_minimum_size.y = 20
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	var emblem := ChapterMap.Emblem.new(id, 176.0)
	emblem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(emblem)
	var heading: Label = ChapterMap.text(item["name"], 30, UiTheme.INK)
	heading.add_theme_font_override("font", UiTheme.head_font())
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	ChapterMap.signed_line(column, true, UiTheme.INK_GOOD).text = item["gain"]
	ChapterMap.signed_line(column, false, UiTheme.INK_BAD).text = item["price"]
	if for_goal:
		# Лента поверх верхнего края карточки.
		var ribbon := PanelContainer.new()
		ribbon.add_theme_stylebox_override("panel", UiTheme.skin("button_primary", 8.0))
		ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ribbon.position = Vector2((CARD.x - 200.0) * 0.5, -16.0)
		ribbon.custom_minimum_size = Vector2(200, 48)
		bonus_label = UiTheme.title("За цель", 26, UiTheme.GOLD)
		bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ribbon.add_child(bonus_label)
		card.add_child(ribbon)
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
