# Карта главы: три узла на дороге, берега «Двух мостов», страж и предметы.
# Здесь же общие части экранов главы (фон, отступы, кнопки, сброс главы).
extends Control

signal play_requested(node: String)
signal final_requested

const UiTheme = preload("res://game/ui_theme.gd")
const Progression = preload("res://sim/progression.gd")

const BUTTON_HEIGHT: float = 64.0
const BACKGROUND := Color("15181c")


# Дорога между соседними узлами: рисуется под карточками, видна в промежутках.
class Road extends Control:
	const Palette = preload("res://game/ui_theme.gd")
	var cards: Array[Control] = []
	var passed: Array[bool] = []

	func _draw() -> void:
		var y: float = size.y * 0.5
		for i in range(cards.size() - 1):
			var from := Vector2(cards[i].position.x + cards[i].size.x, y)
			var to := Vector2(cards[i + 1].position.x, y)
			draw_line(from, to, Color("5a4a36"), 18.0)
			if passed[i]:
				draw_line(from, to, Palette.GOLD, 6.0)
			else:
				draw_dashed_line(from, to, Palette.TEXT_DIM, 4.0, 8.0)


# Затемнение с вопросом перед сбросом главы.
class ResetDialog extends Control:
	const Palette = preload("res://game/ui_theme.gd")
	signal confirmed
	var confirm_button: Button
	var keep_button: Button
	var error_label: Label

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var shade := ColorRect.new()
		shade.color = Color(0, 0, 0, 0.7)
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
		for line: Array in [["Начать главу заново?", Palette.FONT_BIG],
				["Пройденные узлы, берег и предметы будут стёрты.", Palette.FONT_SIZE],
				["Уровень и опыт стража сохранятся.", Palette.FONT_SIZE]]:
			var text: Label = Palette.label(line[0], line[1])
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			column.add_child(text)
		error_label = Palette.label("Не удалось сохранить", Palette.FONT_SIZE, Palette.DANGER)
		error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		error_label.hide()
		column.add_child(error_label)
		confirm_button = Palette.button("Да, начать заново", 320)
		keep_button = Palette.button("Отмена", 320)
		for button: Button in [confirm_button, keep_button]:
			button.custom_minimum_size.y = 64.0
			button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			column.add_child(button)
		confirm_button.pressed.connect(func() -> void: confirmed.emit())
		keep_button.pressed.connect(hide)
		hide()

	func open() -> void:
		error_label.hide()
		show()


var app: Node
# Кнопки и тексты узлов по имени узла (для тестов).
var cards: Dictionary = {}
var play_buttons: Dictionary = {}
var state_labels: Dictionary = {}
var route_buttons: Dictionary = {}
var level_label: Label
var item_labels: Array[Label] = []
var reset_button: Button
var final_button: Button
var error_label: Label
var dialog: ResetDialog

var _content: VBoxContainer


# Фон и колонка внутри безопасных отступов.
static func make_screen(root: Control) -> VBoxContainer:
	root.theme = UiTheme.make_theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)
	var relayout := func() -> void:
		var margins: Dictionary = UiTheme.safe_margins(root.get_viewport())
		for side: String in margins:
			margin.add_theme_constant_override("margin_" + side, int(margins[side]))
	root.get_viewport().size_changed.connect(relayout)
	root.tree_exiting.connect(func() -> void: root.get_viewport().size_changed.disconnect(relayout))
	relayout.call()
	return column


static func button(text: String, width: float = 220.0) -> Button:
	var result: Button = UiTheme.button(text, width)
	result.custom_minimum_size.y = BUTTON_HEIGHT
	return result


# Перенос по словам; width задаёт наименьшую ширину строки.
static func text(value: String, font_size: int = UiTheme.FONT_SIZE, color: Color = UiTheme.TEXT,
		width: float = 100.0) -> Label:
	var result: Label = UiTheme.label(value, font_size, color)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.custom_minimum_size.x = width
	return result


# Название узла без уточнения берега.
static func node_name(balance: Dictionary, node: String) -> String:
	var mission: String = node
	if not balance["missions"].has(mission):
		mission = balance["chapter"]["routes"].values()[0]["mission"]
	return String(balance["missions"][mission]["name"]).get_slice(":", 0)


func setup(p_app: Node) -> void:
	app = p_app
	_content = make_screen(self)
	dialog = ResetDialog.new()
	add_child(dialog)
	dialog.confirmed.connect(_on_reset)
	_fill()


func back() -> void:
	dialog.hide()


func _fill() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	cards = {}
	play_buttons = {}
	state_labels = {}
	route_buttons = {}
	item_labels = []
	_build_header()
	_build_hero()
	_build_nodes()
	error_label = text("Не удалось сохранить, попробуйте ещё раз", UiTheme.FONT_SIZE, UiTheme.DANGER)
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.hide()
	_content.add_child(error_label)


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_content.add_child(row)
	var title: Label = UiTheme.label("Врата пограничья", UiTheme.FONT_BIG, UiTheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title)
	final_button = button("Итоги главы")
	final_button.visible = app.store.chapter_finished()
	final_button.pressed.connect(func() -> void: final_requested.emit())
	row.add_child(final_button)
	reset_button = button("Начать главу заново", 260)
	reset_button.pressed.connect(dialog.open)
	row.add_child(reset_button)


func _build_hero() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_content.add_child(row)
	var store: RefCounted = app.store
	var hero := PanelContainer.new()
	hero.custom_minimum_size.x = 230
	row.add_child(hero)
	level_label = UiTheme.label("Уровень %d\nОпыт %d / %d\nЗдоровье стража %d" % [store.level,
		store.xp, Progression.xp_to_next(app.balance, store.level),
		Progression.hero_max_hp(app.balance, store.level)])
	hero.add_child(level_label)
	var items: Array = store.chapter["items"]
	for slot in range(int(app.balance["chapter"]["item_slots"])):
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(panel)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		panel.add_child(column)
		var heading: String = "Слот %d: пусто" % (slot + 1)
		var about: String = "Предмет выдаётся за первую победу в узле"
		if slot < items.size():
			var item: Dictionary = app.balance["items"][items[slot]]
			heading = item["name"]
			about = "Плюс: %s\nЦена: %s" % [item["gain"], item["price"]]
		var name_label: Label = text(heading, UiTheme.FONT_SIZE, UiTheme.ACCENT)
		column.add_child(name_label)
		var about_label: Label = text(about, UiTheme.FONT_SMALL, UiTheme.TEXT_DIM)
		column.add_child(about_label)
		item_labels.append(name_label)


func _build_nodes() -> void:
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(holder)
	var road := Road.new()
	road.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(road)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 40)
	holder.add_child(row)
	for node: String in app.balance["chapter"]["nodes"]:
		var card: PanelContainer = _node_card(node)
		row.add_child(card)
		road.cards.append(card)
		road.passed.append(app.store.node_state(node) == "completed")
	row.sort_children.connect(road.queue_redraw)


func _node_card(node: String) -> PanelContainer:
	var store: RefCounted = app.store
	var state: String = store.node_state(node)
	var forked: bool = node == store.ROUTE_NODE
	var edge: Color = {"completed": UiTheme.GOLD, "locked": UiTheme.PANEL_EDGE}.get(state, UiTheme.ACCENT)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.box(Color("17171f"), edge, 3))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.8 if forked else 1.0
	cards[node] = card
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	card.add_child(column)
	column.add_child(text(node_name(app.balance, node), 26))

	var done: Dictionary = store.chapter["completed"].get(node, {})
	var state_text: String = {"completed": "Пройден", "locked": "Закрыт"}.get(state, "Открыт")
	if not done.is_empty():
		state_text += ", ворота %d/%d" % [done["gate_hp"], done["gate_max_hp"]]
	state_labels[node] = text(state_text, UiTheme.FONT_SIZE, edge if state != "locked" else UiTheme.TEXT_DIM)
	column.add_child(state_labels[node])

	var mission: String = done.get("mission_id", store.mission_for(node))
	if mission == "":
		mission = app.balance["chapter"]["routes"].values()[0]["mission"]
	var goal: Variant = app.balance["missions"][mission]["goal"]
	column.add_child(text("Цель: %s" % goal["text"] if goal != null else "Цель: удержать ворота",
		UiTheme.FONT_SMALL))
	if goal != null and not done.is_empty():
		var met: bool = done["goal_met"]
		column.add_child(text("Цель выполнена" if met else "Цель не выполнена", UiTheme.FONT_SMALL,
			UiTheme.GOOD if met else UiTheme.TEXT_DIM))
	if forked:
		_build_routes(column, state)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var why: String = ""
	if state == "locked":
		var nodes: Array = app.balance["chapter"]["nodes"]
		why = "Сначала пройдите «%s»" % node_name(app.balance, nodes[nodes.find(node) - 1])
	elif state == "choose_route":
		why = "Выберите берег, чтобы начать бой"
	if why != "":
		column.add_child(text(why, UiTheme.FONT_SMALL, UiTheme.ACCENT))
	var play: Button = button("Сыграть ещё раз" if state == "completed" else "В бой", 180)
	play.disabled = state != "open" and state != "completed"
	play.pressed.connect(func() -> void: play_requested.emit(node))
	play_buttons[node] = play
	column.add_child(play)
	return card


func _build_routes(column: VBoxContainer, state: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)
	var routes: Dictionary = app.balance["chapter"]["routes"]
	for route: String in routes:
		var data: Dictionary = routes[route]
		var chosen: bool = app.store.chapter["route"] == route
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiTheme.box(Color("22222c"),
			UiTheme.GOOD if chosen else UiTheme.PANEL_EDGE, 3 if chosen else 1, 8.0))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		card.add_child(box)
		box.add_child(text(data["name"], UiTheme.FONT_SIZE, UiTheme.ACCENT))
		box.add_child(text("Плюс: %s" % data["gain"], UiTheme.FONT_SMALL))
		box.add_child(text("Цена: %s" % data["price"], UiTheme.FONT_SMALL, UiTheme.TEXT_DIM))
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(spacer)
		var pick: Button = button("Выбран" if chosen else "Выбрать", 140)
		pick.disabled = chosen or (state != "open" and state != "choose_route")
		pick.pressed.connect(_on_route.bind(route))
		route_buttons[route] = pick
		box.add_child(pick)


func _on_route(route: String) -> void:
	if app.store.choose_route(route)["ok"]:
		_fill()
	else:
		error_label.show()


func _on_reset() -> void:
	if not app.store.reset_chapter():
		dialog.error_label.show()
		return
	dialog.hide()
	_fill()
