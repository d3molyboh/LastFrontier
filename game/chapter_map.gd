# Карта главы: иллюстрация на весь экран, знаки узлов на рисунке, внизу плашка выбранного узла.
# Здесь же общие части экранов главы (фон, отступы, кнопки, значки, сброс главы).
extends Control

signal play_requested(node: String)
signal final_requested

const UiTheme = preload("res://game/ui_theme.gd")
const Progression = preload("res://sim/progression.gd")
const HeroBar = preload("res://game/hero_bar.gd")

const BUTTON_HEIGHT: float = 72.0
const MAIN_BUTTON_HEIGHT: float = 84.0
const MAP_IMAGE := "res://assets/chapter/map.webp"
const ATLAS := "res://assets/atlas.json"
# Имя точки в atlas для знака берега.
const ATLAS_KEYS: Dictionary = {"bridges_north": "bridge_north", "bridges_south": "bridge_south"}
# Знак берега — башня, ради которой его выбирают.
const BANK_ICONS: Dictionary = {"north": "tower_ballista", "south": "tower_catapult"}


# Фон экранов главы: картинка карты на весь экран.
class Backdrop extends Control:
	# Затемнение поверх (экраны без узлов).
	var shade: float = 0.0
	var _image: Texture2D
	# Имя узла из atlas → точка в пикселях картинки.
	var _nodes: Dictionary = {}
	var _origin := Vector2.ZERO
	var _scale: float = 1.0

	func _init(p_shade: float = 0.0) -> void:
		shade = p_shade
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)
		_image = load(MAP_IMAGE) as Texture2D
		var atlas: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ATLAS))
		var raw: Dictionary = atlas["chapter/map"]["nodes"]
		for key: String in raw:
			_nodes[key] = Vector2(raw[key][0], raw[key][1])

	# Картинка покрывает экран, узлы держатся в середине. На узком экране (уже 16:9)
	# она уменьшается, чтобы крайние знаки не ушли за край.
	func _place_image() -> void:
		var image: Vector2 = _image.get_size()
		var bounds := Rect2(_nodes["gates"], Vector2.ZERO)
		for point: Vector2 in _nodes.values():
			bounds = bounds.expand(point)
		var fits: float = (size.x - 160.0) / bounds.size.x
		_scale = minf(maxf(size.x / image.x, size.y / image.y), fits)
		var drawn: Vector2 = image * _scale
		_origin = size * 0.5 - bounds.get_center() * _scale
		for axis in range(2):
			_origin[axis] = clampf(_origin[axis], size[axis] - drawn[axis], 0.0) \
				if drawn[axis] >= size[axis] else (size[axis] - drawn[axis]) * 0.5

	# Точка узла на экране: "gates", "siege", "bridges_north", "bridges_south".
	func node_point(key: String) -> Vector2:
		_place_image()
		return _origin + _nodes[ATLAS_KEYS.get(key, key)] * _scale

	func _draw() -> void:
		_place_image()
		draw_rect(Rect2(Vector2.ZERO, size), Color("26331f"))
		draw_texture_rect(_image, Rect2(_origin, _image.get_size() * _scale), false)
		if shade > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.05, 0.08, shade))


# Знак узла на карте. Центр знака стоит точно в точке узла.
class Marker extends Button:
	const SIZE := Vector2(112.0, 112.0)
	const CENTRE := Vector2(56.0, 56.0)
	const RADIUS: float = 46.0
	# "gates", "bridges_north", "bridges_south", "siege".
	var key: String
	# "locked", "open", "choose_route", "completed".
	var state: String = "locked"
	var picked: bool = false
	# Берег, который не выбран.
	var faded: bool = false
	# Текущий узел пульсирует.
	var current: bool = false
	var goal_met: bool = false
	# "N/10" под пройденным узлом.
	var gate_label: Label
	var _time: float = 0.0

	func _init(p_key: String) -> void:
		key = p_key
		size = SIZE
		custom_minimum_size = SIZE
		focus_mode = Control.FOCUS_NONE
		for style: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(style, StyleBoxEmpty.new())
		UiTheme.add_press_feel(self)
		gate_label = UiTheme.title("", 24, UiTheme.TEXT)
		gate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gate_label.position = Vector2(20, 100)
		gate_label.size = Vector2(96, 32)
		gate_label.hide()
		add_child(gate_label)

	func _process(delta: float) -> void:
		if current:
			_time += delta
			queue_redraw()

	func _draw() -> void:
		var fill: Color = {"completed": Color("2f66a8"), "locked": Color("4a4b53")}.get(state,
			Color("b0432c"))
		var rim: Color = Color("9a9ca4") if state == "locked" else Color("f0c060")
		if current:
			var wave: float = fmod(_time, 1.2) / 1.2
			draw_arc(CENTRE, RADIUS + 4.0 + wave * 26.0, 0.0, TAU, 48,
				Color(1.0, 0.9, 0.5, 1.0 - wave), 6.0, true)
		draw_circle(CENTRE + Vector2(3, 6), RADIUS, Color(0, 0, 0, 0.4), true, -1.0, true)
		if picked:
			draw_circle(CENTRE, RADIUS + 9.0, Color("fff2b0"), true, -1.0, true)
		draw_circle(CENTRE, RADIUS + 2.0, Color("1e1612"), true, -1.0, true)
		draw_circle(CENTRE, RADIUS, rim, true, -1.0, true)
		draw_circle(CENTRE, RADIUS - 7.0, fill.darkened(0.4) if faded else fill, true, -1.0, true)
		_glyph()
		if state == "locked":
			draw_circle(CENTRE + Vector2(30, 28), 20.0, Color("26272d"), true, -1.0, true)
			_lock(CENTRE + Vector2(30, 28))
		elif state == "completed" and not faded:
			_shield(CENTRE + Vector2(-34, -30))
			if goal_met:
				_star(CENTRE + Vector2(34, -32))
		if gate_label.visible:
			var plate := Rect2(4, 98, 104, 36)
			draw_style_box(UiTheme.box(Color(0.08, 0.07, 0.08, 0.95), rim, 2, 0.0), plate)
			UiTheme.draw_icon(self, "res_gate", Rect2(10, 102, 28, 28))

	func _shield(at: Vector2) -> void:
		var shape := PackedVector2Array([at + Vector2(-16, -17), at + Vector2(16, -17),
			at + Vector2(14, 4), at + Vector2(0, 19), at + Vector2(-14, 4)])
		draw_colored_polygon(shape, Color("3f8a2c"))
		shape.append(shape[0])
		draw_polyline(shape, Color("f4ead5"), 3.0, true)
		draw_polyline(PackedVector2Array([at + Vector2(-8, -1), at + Vector2(-2, 6),
			at + Vector2(9, -8)]), Color.WHITE, 4.0, true)

	func _lock(at: Vector2) -> void:
		var light := Color("e8e4da")
		draw_arc(at + Vector2(0, -4), 7.0, PI, TAU, 16, light, 4.0, true)
		draw_rect(Rect2(at + Vector2(-11, -4), Vector2(22, 16)), light)
		draw_circle(at + Vector2(0, 3), 3.0, Color("26272d"))

	func _star(at: Vector2) -> void:
		var star := PackedVector2Array()
		for i in range(10):
			star.append(at + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * (21.0 if i % 2 == 0 else 9.5))
		draw_colored_polygon(star, UiTheme.GOLD)
		star.append(star[0])
		draw_polyline(star, Color("3a2408"), 2.5, true)

	func _glyph() -> void:
		var tint: Color = Color(1, 1, 1, 0.45) if state == "locked" else Color.WHITE
		if faded:
			tint = Color(1, 1, 1, 0.5)
		var name: String = {"gates": "res_gate", "siege": "unit_ram"}.get(key,
			BANK_ICONS.get(key.get_slice("_", 1), ""))
		UiTheme.draw_icon(self, name, Rect2(CENTRE - Vector2(40, 40), Vector2(80, 80)), tint)


# Круг «плюс» или «минус» перед строкой выгоды или цены.
class Sign extends Control:
	var plus: bool

	func _init(p_plus: bool) -> void:
		plus = p_plus
		custom_minimum_size = Vector2(30, 30)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		draw_circle(c, 14.0, Color("2f7a25") if plus else Color("a8321f"), true, -1.0, true)
		draw_line(c + Vector2(-7, 0), c + Vector2(7, 0), Color.WHITE, 4.0)
		if plus:
			draw_line(c + Vector2(0, -7), c + Vector2(0, 7), Color.WHITE, 4.0)


# Портрет стража и значки предметов.
class Emblem extends Control:
	# "" — пустой слот, "guardian"/"archer"/"engineer" — портрет, иначе id предмета.
	var id: String

	func _init(p_id: String, p_size: float) -> void:
		id = p_id
		custom_minimum_size = Vector2.ONE * p_size
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.5 - 1.0
		draw_circle(c, r, Color("c89a4a"), true, -1.0, true)
		draw_circle(c, r - 3.0, Color("2a2c35"), true, -1.0, true)
		if id in ["guardian", "archer", "engineer"]:
			HeroBar.portrait(self, id, Rect2(c - Vector2.ONE * (r - 3.0), Vector2.ONE * (r - 3.0) * 2.0))
		elif id == "":
			draw_line(c + Vector2(-r * 0.3, 0), c + Vector2(r * 0.3, 0), Color(1, 1, 1, 0.3), 3.0)
			draw_line(c + Vector2(0, -r * 0.3), c + Vector2(0, r * 0.3), Color(1, 1, 1, 0.3), 3.0)
		else:
			UiTheme.draw_icon(self, "item_" + id, Rect2(c - Vector2.ONE * r * 0.8,
				Vector2.ONE * r * 1.6))


# Кнопка-шестерёнка.
class Gear extends Button:
	func _init() -> void:
		custom_minimum_size = Vector2(72, 72)
		focus_mode = Control.FOCUS_NONE
		UiTheme.add_press_feel(self)

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var light := Color("f4ead5")
		for i in range(8):
			draw_line(c + Vector2.from_angle(i * TAU / 8.0) * 12.0,
				c + Vector2.from_angle(i * TAU / 8.0) * 22.0, light, 8.0)
		draw_arc(c, 12.0, 0.0, TAU, 32, light, 9.0, true)


# Затемнение с вопросом перед сбросом главы.
class ResetDialog extends Control:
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
		panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 24.0))
		center.add_child(panel)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 12)
		panel.add_child(column)
		var question: Label = UiTheme.title("Начать главу заново?")
		question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(question)
		for line: String in ["Пройденные узлы, берег и предметы будут стёрты.",
				"Уровень и опыт стража сохранятся."]:
			var text: Label = UiTheme.label(line)
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			column.add_child(text)
		error_label = UiTheme.label("Не удалось сохранить", UiTheme.FONT_SIZE, UiTheme.DANGER)
		error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		error_label.hide()
		column.add_child(error_label)
		confirm_button = UiTheme.button("Да, начать заново", 320)
		UiTheme.make_primary(confirm_button)
		keep_button = UiTheme.button("Отмена", 320)
		for button: Button in [confirm_button, keep_button]:
			button.custom_minimum_size.y = 72.0
			button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			column.add_child(button)
		confirm_button.pressed.connect(func() -> void: confirmed.emit())
		keep_button.pressed.connect(hide)
		hide()

	func open() -> void:
		error_label.hide()
		UiTheme.fade_in(self)
		show()


var app: Node
# Знаки на карте: "gates", "bridges_north", "bridges_south", "siege".
var markers: Dictionary = {}
# Узел → знак, которым его выбирают.
var node_buttons: Dictionary = {}
var selected_node: String = ""
# Берег, показанный в плашке; в профиль пишется по тапу на мост или по «В бой».
var selected_route: String = ""
var card: PanelContainer
var name_label: Label
var goal_label: Label
var gain_label: Label
var price_label: Label
var play_button: Button
var final_button: Button
var level_label: Label
var xp_bar: ProgressBar
var item_buttons: Array[Button] = []
var popup: Control
var popup_name: Label
var popup_gain: Label
var popup_price: Label
var gear_button: Button
var menu: Control
var reset_button: Button
var error_label: Label
var dialog: ResetDialog
var backdrop: Backdrop

var _content: VBoxContainer
var _layer: Control
var _bank: VBoxContainer


# Фон и колонка внутри безопасных отступов.
static func make_screen(root: Control, shade: float = 0.68) -> VBoxContainer:
	root.theme = UiTheme.make_theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := Backdrop.new(shade)
	background.name = "Backdrop"
	root.add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	result.add_theme_font_size_override("font_size", 24)
	return result


# Главная кнопка экрана: красная, выше и крупнее остальных.
static func main_button(text: String, width: float = 320.0) -> Button:
	var result: Button = button(text, width)
	result.custom_minimum_size.y = MAIN_BUTTON_HEIGHT
	result.add_theme_font_size_override("font_size", 32)
	UiTheme.make_primary(result)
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


# Строка «значок плюс или минус и текст»; возвращает подпись.
static func signed_line(parent: Control, plus: bool, color: Color) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	row.add_child(Sign.new(plus))
	var result: Label = text("", UiTheme.FONT_SIZE, color)
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.add_theme_font_override("font", UiTheme.FONT_BOLD)
	row.add_child(result)
	return result


func setup(p_app: Node) -> void:
	app = p_app
	_content = make_screen(self, 0.0)
	backdrop = get_node("Backdrop")
	_layer = Control.new()
	_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	backdrop.resized.connect(_place_markers)
	_fill()


# «Назад» закрывает то, что лежит поверх карты.
func back() -> void:
	dialog.hide()
	menu.hide()
	popup.hide()


func select_node(node: String) -> void:
	selected_node = node
	_show_card()


func _on_marker(key: String) -> void:
	var node: String = key.get_slice("_", 0)
	error_label.hide()
	if node == app.store.ROUTE_NODE:
		var route: String = key.get_slice("_", 1)
		var state: String = app.store.node_state(node)
		# Тап по мосту выбирает берег сразу; пройденный берег не меняется.
		if state == "completed":
			route = app.store.chapter["route"]
		elif state != "locked" and app.store.chapter["route"] != route:
			if not app.store.choose_route(route)["ok"]:
				error_label.show()
				return
		selected_route = route
		selected_node = node
		_update_markers()
		_show_card()
		return
	select_node(node)


func _default_node() -> String:
	var nodes: Array = app.balance["chapter"]["nodes"]
	for node: String in nodes:
		if app.store.node_state(node) in ["open", "choose_route"]:
			return node
	return nodes.back()


func _fill() -> void:
	for parent: Control in [_content, _layer]:
		for child in parent.get_children():
			parent.remove_child(child)
			child.queue_free()
	for old: Node in [popup, menu, dialog]:
		if old != null:
			remove_child(old)
			old.queue_free()
	markers = {}
	node_buttons = {}
	item_buttons = []
	var routes: Dictionary = app.balance["chapter"]["routes"]
	selected_route = app.store.chapter["route"]
	if selected_route == "":
		selected_route = routes.keys()[0]
	_build_top()
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(spacer)
	error_label = text("Не удалось сохранить, попробуйте ещё раз", 24, UiTheme.DANGER)
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.add_theme_color_override("font_outline_color", Color.BLACK)
	error_label.add_theme_constant_override("outline_size", 6)
	error_label.hide()
	_content.add_child(error_label)
	_build_card()
	_build_markers()
	_build_popups()
	if selected_node == "":
		selected_node = _default_node()
	_update_markers()
	_show_card()
	_place_markers()


# Слева страж с опытом и предметами, справа шестерёнка.
func _build_top() -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(row)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiTheme.skin("panel", 10.0))
	plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(plate)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	plate.add_child(line)
	line.add_child(Emblem.new("guardian", 76.0))
	var about := VBoxContainer.new()
	about.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(about)
	var store: RefCounted = app.store
	level_label = UiTheme.title("Уровень %d" % store.level, 24, UiTheme.TEXT)
	about.add_child(level_label)
	xp_bar = ProgressBar.new()
	xp_bar.show_percentage = false
	xp_bar.custom_minimum_size = Vector2(140, 14)
	xp_bar.max_value = Progression.xp_to_next(app.balance, store.level)
	xp_bar.value = store.xp
	xp_bar.add_theme_stylebox_override("background",
		UiTheme.box(Color("101015"), UiTheme.ACCENT, 1, 0.0))
	xp_bar.add_theme_stylebox_override("fill", UiTheme.box(UiTheme.HP_BLUE, UiTheme.HP_BLUE, 0, 0.0))
	about.add_child(xp_bar)
	var items: Array = store.chapter["items"]
	for slot in range(int(app.balance["chapter"]["item_slots"])):
		var id: String = items[slot] if slot < items.size() else ""
		var item := Button.new()
		item.custom_minimum_size = Vector2(76, 76)
		item.focus_mode = Control.FOCUS_NONE
		for style: String in ["normal", "hover", "pressed", "hover_pressed"]:
			item.add_theme_stylebox_override(style, StyleBoxEmpty.new())
		UiTheme.add_press_feel(item)
		var emblem := Emblem.new(id, 76.0)
		emblem.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		item.add_child(emblem)
		item.pressed.connect(_show_item.bind(id))
		item_buttons.append(item)
		line.add_child(item)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	gear_button = Gear.new()
	gear_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	gear_button.pressed.connect(_open_menu)
	row.add_child(gear_button)


# Плашка: название и цель, для берега плюс и цена, справа кнопка боя.
func _build_card() -> void:
	card = PanelContainer.new()
	var style: StyleBoxTexture = UiTheme.skin("parchment", 14.0)
	style.content_margin_left = 24.0
	card.add_theme_stylebox_override("panel", style)
	_content.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	card.add_child(row)
	var about := VBoxContainer.new()
	about.alignment = BoxContainer.ALIGNMENT_CENTER
	about.add_theme_constant_override("separation", 0)
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(about)
	name_label = text("", 28, UiTheme.INK)
	name_label.add_theme_font_override("font", UiTheme.head_font())
	about.add_child(name_label)
	goal_label = text("", UiTheme.FONT_SIZE, UiTheme.INK)
	about.add_child(goal_label)
	_bank = VBoxContainer.new()
	_bank.alignment = BoxContainer.ALIGNMENT_CENTER
	_bank.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_bank)
	gain_label = signed_line(_bank, true, UiTheme.INK_GOOD)
	price_label = signed_line(_bank, false, UiTheme.INK_BAD)
	var finished: bool = app.store.chapter_finished()
	play_button = button("В бой", 160) if finished else main_button("В бой", 240)
	play_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	play_button.pressed.connect(_on_play)
	row.add_child(play_button)
	final_button = main_button("Итоги главы", 240)
	final_button.visible = finished
	final_button.pressed.connect(func() -> void: final_requested.emit())
	row.add_child(final_button)


func _show_card() -> void:
	var store: RefCounted = app.store
	var node: String = selected_node
	var state: String = store.node_state(node)
	var forked: bool = node == store.ROUTE_NODE
	var mission: String = node
	_bank.visible = forked
	if forked:
		var route: Dictionary = app.balance["chapter"]["routes"][selected_route]
		mission = route["mission"]
		name_label.text = "%s: %s" % [node_name(app.balance, node), String(route["name"]).to_lower()]
		gain_label.text = route["gain"]
		price_label.text = route["price"]
	else:
		name_label.text = node_name(app.balance, node)
	var goal: Variant = app.balance["missions"][mission]["goal"]
	goal_label.text = "Цель: %s" % goal["text"] if goal != null else "Цель: удержать ворота"
	if state == "locked":
		var nodes: Array = app.balance["chapter"]["nodes"]
		goal_label.text = "Сначала пройдите «%s»" % node_name(app.balance, nodes[nodes.find(node) - 1])
	play_button.disabled = state == "locked"
	for key: String in markers:
		var marker: Marker = markers[key]
		marker.picked = key == (node if not forked else "bridges_" + selected_route)
		marker.queue_redraw()


func _build_markers() -> void:
	var routes: Array = app.balance["chapter"]["routes"].keys()
	for node: String in app.balance["chapter"]["nodes"]:
		var forked: bool = node == app.store.ROUTE_NODE
		var keys: Array = routes.map(func(route: String) -> String: return "bridges_" + route) \
			if forked else [node]
		for key: String in keys:
			var marker := Marker.new(key)
			marker.pressed.connect(_on_marker.bind(key))
			_layer.add_child(marker)
			markers[key] = marker
		node_buttons[node] = markers[keys[0]]


func _update_markers() -> void:
	var store: RefCounted = app.store
	var chosen: String = store.chapter["route"]
	var now: String = _default_node()
	for key: String in markers:
		var marker: Marker = markers[key]
		var node: String = key.get_slice("_", 0)
		var forked: bool = node == store.ROUTE_NODE
		marker.state = store.node_state(node)
		marker.faded = forked and chosen != "" and key != "bridges_" + chosen
		marker.current = node == now and marker.state != "completed" and not marker.faded
		var done: Dictionary = store.chapter["completed"].get(node, {})
		marker.goal_met = done.get("goal_met", false)
		marker.gate_label.visible = not done.is_empty() and not marker.faded
		if not done.is_empty():
			marker.gate_label.text = "%d/%d" % [done["gate_hp"], done["gate_max_hp"]]
		marker.queue_redraw()
		if forked and key == "bridges_" + chosen:
			node_buttons[node] = marker


func _place_markers() -> void:
	for key: String in markers:
		markers[key].position = backdrop.node_point(key) - Marker.CENTRE


func _build_popups() -> void:
	popup = _overlay()
	var about := PanelContainer.new()
	about.add_theme_stylebox_override("panel", UiTheme.skin("parchment", 20.0))
	popup.add_child(about)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.custom_minimum_size.x = 400
	about.add_child(column)
	popup_name = text("", 28, UiTheme.INK)
	popup_name.add_theme_font_override("font", UiTheme.head_font())
	column.add_child(popup_name)
	popup_gain = signed_line(column, true, UiTheme.INK_GOOD)
	popup_price = signed_line(column, false, UiTheme.INK_BAD)
	# Строки короткие: без переноса карточка сразу получает верную высоту.
	for line: Label in [popup_name, popup_gain, popup_price]:
		line.autowrap_mode = TextServer.AUTOWRAP_OFF

	menu = _overlay()
	reset_button = button("Начать главу заново", 320)
	menu.add_child(reset_button)

	dialog = ResetDialog.new()
	add_child(dialog)
	dialog.confirmed.connect(_on_reset)
	reset_button.pressed.connect(func() -> void:
		menu.hide()
		dialog.open())


# Прозрачный слой на весь экран: тап мимо карточки закрывает его.
func _overlay() -> Control:
	var result := ColorRect.new()
	result.color = Color(0, 0, 0, 0.35)
	result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			result.hide())
	result.hide()
	add_child(result)
	return result


func _show_item(id: String) -> void:
	var item: Dictionary = app.balance["items"].get(id, {})
	popup_name.text = item.get("name", "Пустой слот")
	popup_gain.text = item.get("gain", "")
	popup_price.text = item.get("price", "")
	if item.is_empty():
		popup_gain.text = "Предмет за первую победу"
	popup_gain.get_parent().get_child(0).visible = not item.is_empty()
	popup_price.get_parent().visible = not item.is_empty()
	popup.show()
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	popup.get_child(0).position = Vector2(margins["left"], margins["top"] + 110.0)
	popup.get_child(0).reset_size()


# Меню встаёт под шестерёнкой при любых отступах.
func _open_menu() -> void:
	menu.show()
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	reset_button.reset_size()
	reset_button.position = Vector2(size.x - margins["right"] - reset_button.size.x,
		margins["top"] + 84.0)


func _on_play() -> void:
	if app.store.node_state(selected_node) == "choose_route" \
			and not app.store.choose_route(selected_route)["ok"]:
		error_label.show()
		return
	play_requested.emit(selected_node)


func _on_reset() -> void:
	if not app.store.reset_chapter():
		dialog.error_label.show()
		return
	selected_node = ""
	_fill()
