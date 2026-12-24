# Карта главы: узлы на самой карте, карточка выбранного узла справа, страж и предметы внизу.
# Здесь же общие части экранов главы (фон, отступы, кнопки, сброс главы).
extends Control

signal play_requested(node: String)
signal final_requested

const UiTheme = preload("res://game/ui_theme.gd")
const Progression = preload("res://sim/progression.gd")
const HeroBar = preload("res://game/hero_bar.gd")

const BUTTON_HEIGHT: float = 64.0
const CARD_WIDTH: float = 440.0
const MAP_IMAGE := "res://assets/chapter/map.webp"
const ATLAS := "res://assets/atlas.json"
# Точки узлов на нарисованной карте (доли свободной области), пока нет assets/chapter/map.webp.
const PAINTED_POINTS: Dictionary = {
	"gates": Vector2(0.13, 0.62), "bridges_north": Vector2(0.48, 0.2),
	"bridges_south": Vector2(0.53, 0.74), "siege": Vector2(0.86, 0.4),
}


# Фон экранов главы: картинка карты или нарисованная местность.
class Backdrop extends Control:
	# Где должны оказаться узлы; пусто — весь экран.
	var focus := Rect2()
	# Затемнение поверх (экраны без узлов).
	var shade: float = 0.0
	var _image: Texture2D
	# Ключ узла → точка в пикселях картинки.
	var _nodes: Dictionary = {}
	var _origin := Vector2.ZERO
	var _scale: float = 1.0

	func _init(p_shade: float = 0.0) -> void:
		shade = p_shade
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)
		if ResourceLoader.exists(MAP_IMAGE):
			_image = load(MAP_IMAGE) as Texture2D
			_nodes = _read_nodes()

	func set_focus(rect: Rect2) -> void:
		if focus != rect:
			focus = rect
			queue_redraw()

	# "nodes" из atlas: словарь или список по порядку узлов; доли или пиксели.
	func _read_nodes() -> Dictionary:
		var result: Dictionary = {}
		var atlas: Variant = JSON.parse_string(FileAccess.get_file_as_string(ATLAS))
		if not atlas is Dictionary:
			return result
		var entry: Variant = atlas.get("chapter/map", {})
		if not entry is Dictionary:
			return result
		var raw: Variant = entry.get("nodes", {})
		if raw is Array:
			var keys: Array = ["gates", "bridges_north", "bridges_south", "siege"] if raw.size() > 3 \
				else ["gates", "bridges", "siege"]
			var named: Dictionary = {}
			for i in range(mini(raw.size(), keys.size())):
				named[keys[i]] = raw[i]
			raw = named
		for key: String in raw:
			var value: Variant = raw[key]
			var point := Vector2.ZERO
			if value is Array and value.size() >= 2:
				point = Vector2(value[0], value[1])
			elif value is Dictionary:
				point = Vector2(value.get("x", 0.0), value.get("y", 0.0))
			if point.x <= 1.0 and point.y <= 1.0:
				point *= _image.get_size()
			result[key] = point
		return result

	func _area() -> Rect2:
		return focus if focus.has_area() else Rect2(Vector2.ZERO, size)

	func _has_nodes() -> bool:
		return _nodes.has("gates") and _nodes.has("siege")

	# Картинка покрывает экран; сдвиг — чтобы узлы попали в свободную область.
	func _place_image() -> void:
		var image: Vector2 = _image.get_size()
		_scale = maxf(size.x / image.x, size.y / image.y)
		var middle: Vector2 = image * 0.5
		if _has_nodes():
			var bounds := Rect2(_nodes["gates"], Vector2.ZERO)
			for point: Vector2 in _nodes.values():
				bounds = bounds.expand(point)
			middle = bounds.get_center()
		_origin = (_area().get_center() - middle * _scale).clamp(size - image * _scale, Vector2.ZERO)

	# Точка узла на экране; берега без своих точек раздвигаются от узла bridges.
	func node_point(key: String) -> Vector2:
		var area: Rect2 = _area()
		if _image == null or not _has_nodes():
			return area.position + area.size * PAINTED_POINTS[key]
		_place_image()
		var point := Vector2.ZERO
		if _nodes.has(key):
			point = _origin + _nodes[key] * _scale
		else:
			var centre: Vector2 = _nodes.get("bridges", (_nodes["gates"] + _nodes["siege"]) * 0.5)
			point = _origin + centre * _scale + Vector2(0.0, -90.0 if key.ends_with("north") else 90.0)
		return point.clamp(area.position + Vector2(80, 44), area.end - Vector2(80, 70))

	func _draw() -> void:
		if _image != null:
			_place_image()
			draw_texture_rect(_image, Rect2(_origin, _image.get_size() * _scale), false)
		else:
			_paint()
		if shade > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.05, 0.08, shade))

	func _paint() -> void:
		var area: Rect2 = _area()
		var at := func(x: float, y: float) -> Vector2: return area.position + area.size * Vector2(x, y)
		draw_rect(Rect2(Vector2.ZERO, size), Color("5d7d3c"))
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		for i in range(46):
			draw_circle(Vector2(rng.randf() * size.x, rng.randf() * size.y), rng.randf_range(30.0, 90.0),
				Color(1.0, 0.95, 0.6, 0.035) if i % 2 == 0 else Color(0.0, 0.1, 0.0, 0.06))
		var river := PackedVector2Array([at.call(0.38, -0.4), at.call(0.44, -0.02),
			at.call(0.48, 0.2), at.call(0.46, 0.46), at.call(0.53, 0.74), at.call(0.52, 1.0),
			at.call(0.58, 1.6)])
		draw_polyline(river, Color("b9a878"), 58.0, true)
		draw_polyline(river, Color("2f93a8"), 46.0, true)
		draw_polyline(river, Color("6fc4cc", 0.7), 6.0, true)
		# Дороги и мосты — только там, где есть узлы (на карте, без затемнения).
		var sides: Array = ["bridges_north", "bridges_south"] if shade == 0.0 else []
		for side: String in sides:
			var road := PackedVector2Array([at.call(-0.2, 0.86), node_point("gates"),
				node_point(side) - Vector2(70, 0), node_point(side), node_point(side) + Vector2(70, 0),
				node_point("siege"), at.call(1.3, 0.26)])
			draw_polyline(road, Color("8f7446"), 30.0, true)
			draw_polyline(road, Color("cfab72"), 22.0, true)
			var middle: Vector2 = node_point(side)
			draw_rect(Rect2(middle - Vector2(52, 24), Vector2(104, 48)), Color("5a3a1e"))
			for plank in range(8):
				draw_rect(Rect2(middle + Vector2(-49 + plank * 12.5, -20), Vector2(10, 40)),
					Color("a8743f"))
		# Лес по краям и рощи, не закрывающие узлы и дороги.
		var clear: Array[Vector2] = []
		for key: String in PAINTED_POINTS:
			clear.append(node_point(key))
		for i in range(260):
			var tree := Vector2(rng.randf() * size.x, rng.randf() * size.y)
			var inner: Vector2 = (tree - area.position) / area.size
			var grove: bool = inner.y < 0.1 or inner.y > 0.92 or inner.x > 0.97 or inner.x < 0.02 \
				or (inner - Vector2(0.24, 0.24)).length() < 0.17 \
				or (inner - Vector2(0.78, 0.82)).length() < 0.2
			if not grove or (inner.x > 0.36 and inner.x < 0.62) \
					or clear.any(func(p: Vector2) -> bool: return p.distance_to(tree) < 90.0):
				continue
			var height: float = rng.randf_range(24.0, 38.0)
			draw_circle(tree + Vector2(7, 2), height * 0.3, Color(0, 0, 0, 0.18))
			for tier in range(2):
				var base: float = tree.y - tier * height * 0.32
				draw_colored_polygon(PackedVector2Array([Vector2(tree.x - height * 0.42, base),
					Vector2(tree.x, base - height * 0.75), Vector2(tree.x + height * 0.42, base)]),
					Color("2f5a33") if tier == 0 else Color("3d7040"))


# Узел на карте: круглый знак и подпись под ним.
class Marker extends Button:
	const SIZE := Vector2(172.0, 108.0)
	const CENTRE := Vector2(86.0, 36.0)
	var kind: String
	var caption: String
	# "locked", "open", "choose_route", "completed".
	var state: String = "locked"
	var picked: bool = false
	# Берег, который не выбран.
	var faded: bool = false

	func _init(p_kind: String, p_caption: String) -> void:
		kind = p_kind
		caption = p_caption
		size = SIZE
		custom_minimum_size = SIZE
		focus_mode = Control.FOCUS_NONE
		for style: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(style, StyleBoxEmpty.new())
		UiTheme.add_press_feel(self)

	func _draw() -> void:
		var fill: Color = {"completed": Color("31639c"), "locked": Color("55565e")}.get(state,
			Color("a03c28"))
		var rim: Color = Color("8a8c94") if state == "locked" else Color("e8b45a")
		draw_circle(CENTRE + Vector2(3, 5), 35.0, Color(0, 0, 0, 0.35), true, -1.0, true)
		if picked:
			draw_circle(CENTRE, 43.0, Color(1.0, 0.92, 0.6, 0.45), true, -1.0, true)
		draw_circle(CENTRE, 35.0, Color("1e1612"), true, -1.0, true)
		draw_circle(CENTRE, 33.0, rim, true, -1.0, true)
		draw_circle(CENTRE, 27.0, fill.darkened(0.3) if faded else fill, true, -1.0, true)
		_glyph()
		if state == "completed" and not faded:
			var badge: Vector2 = CENTRE + Vector2(25, -22)
			draw_circle(badge, 13.0, Color("2f6320"), true, -1.0, true)
			draw_polyline(PackedVector2Array([badge + Vector2(-6, 0), badge + Vector2(-2, 5),
				badge + Vector2(7, -5)]), Color.WHITE, 3.0, true)
		elif state == "locked":
			var lock: Vector2 = CENTRE + Vector2(25, -20)
			draw_circle(lock, 13.0, Color("26272d"), true, -1.0, true)
			draw_arc(lock + Vector2(0, -2), 5.0, PI, TAU, 12, Color("d8d4cc"), 2.5, true)
			draw_rect(Rect2(lock + Vector2(-7, -2), Vector2(14, 9)), Color("d8d4cc"))
		var font: Font = UiTheme.head_font()
		var width: float = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
		var plate := Rect2((size.x - width) * 0.5 - 10.0, 76.0, width + 20.0, 28.0)
		draw_style_box(UiTheme.box(Color(0.08, 0.07, 0.08, 0.92), rim if picked else Color("6a5530"),
			2, 0.0), plate)
		draw_string(font, Vector2(plate.position.x + 10.0, 96.0), caption, HORIZONTAL_ALIGNMENT_LEFT,
			-1, 19, UiTheme.TEXT_DIM if state == "locked" or faded else UiTheme.TEXT)

	func _glyph() -> void:
		var area := Rect2(CENTRE - Vector2(22, 22), Vector2(44, 44))
		var tint: Color = Color(1, 1, 1, 0.55) if state == "locked" else Color.WHITE
		var light: Color = Color("f4ead5") * tint
		match kind:
			"gates":
				if UiTheme.draw_icon(self, "res_gate", area, tint):
					return
				draw_rect(Rect2(CENTRE + Vector2(-14, -8), Vector2(28, 23)), light)
				for x: float in [-14.0, -4.0, 6.0]:
					draw_rect(Rect2(CENTRE + Vector2(x, -16), Vector2(8, 9)), light)
				draw_circle(CENTRE + Vector2(0, 3), 7.0, Color("241a14"), true, -1.0, true)
				draw_rect(Rect2(CENTRE + Vector2(-7, 3), Vector2(14, 12)), Color("241a14"))
			"siege":
				if UiTheme.draw_icon(self, "unit_ram", area, tint):
					return
				for side: float in [-1.0, 1.0]:
					draw_line(CENTRE + Vector2(-14 * side, 15), CENTRE + Vector2(13 * side, -14), light,
						5.0, true)
					draw_line(CENTRE + Vector2(-16 * side, 5), CENTRE + Vector2(-4 * side, 16),
						Color("e8b45a") * tint, 4.0, true)
			_:
				draw_arc(CENTRE + Vector2(0, 13), 16.0, PI, TAU, 24, light, 6.0, true)
				draw_line(CENTRE + Vector2(-20, -5), CENTRE + Vector2(20, -5), light, 5.0, true)
				for x: float in [-14.0, 0.0, 14.0]:
					draw_line(CENTRE + Vector2(x, -12), CENTRE + Vector2(x, -4), light, 3.0, true)


# Портрет стража и значки предметов.
class Emblem extends Control:
	# "" — пустой слот, "guardian" — портрет, иначе id предмета.
	var id: String

	func _init(p_id: String, p_size: float) -> void:
		id = p_id
		custom_minimum_size = Vector2.ONE * p_size
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.5 - 1.0
		draw_circle(c, r, Color("9a7438"), true, -1.0, true)
		draw_circle(c, r - 3.0, Color("2a2c35"), true, -1.0, true)
		if id == "guardian":
			HeroBar.portrait(self, id, Rect2(c - Vector2.ONE * (r - 3.0), Vector2.ONE * (r - 3.0) * 2.0))
			return
		if id == "":
			draw_arc(c, r * 0.45, 0.0, TAU, 24, Color(1, 1, 1, 0.18), 2.0, true)
			return
		if UiTheme.draw_icon(self, "item_" + id, Rect2(c - Vector2.ONE * r * 0.75,
				Vector2.ONE * r * 1.5)):
			return
		var u: float = r / 32.0
		var light := Color("f4ead5")
		var gold := Color("e8b45a")
		match id:
			"heavy_shield":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-14, -16) * u, c + Vector2(14, -16) * u,
					c + Vector2(12, 4) * u, c + Vector2(0, 18) * u, c + Vector2(-12, 4) * u]), light)
				draw_line(c + Vector2(0, -12) * u, c + Vector2(0, 12) * u, gold, 5.0 * u)
			"banner":
				draw_line(c + Vector2(-10, -18) * u, c + Vector2(-10, 19) * u, gold, 4.0 * u)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -16) * u, c + Vector2(16, -16) * u,
					c + Vector2(9, -7) * u, c + Vector2(16, 2) * u, c + Vector2(-9, 2) * u]), Color("c2503a"))
			"scout_boots":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -17) * u, c + Vector2(4, -17) * u,
					c + Vector2(4, 3) * u, c + Vector2(17, 8) * u, c + Vector2(17, 16) * u,
					c + Vector2(-9, 16) * u]), Color("b98350"))
				draw_line(c + Vector2(-9, -10) * u, c + Vector2(4, -10) * u, gold, 3.0 * u)
			"smoke_cloak":
				HeroBar.ability_icon(self, "smoke", c, Color.WHITE)
			"siege_horn":
				draw_arc(c + Vector2(2, -6) * u, 15.0 * u, 0.3, PI, 20, gold, 8.0 * u, true)
				draw_circle(c + Vector2(17, -1) * u, 7.0 * u, light, true, -1.0, true)
			_:
				draw_line(c + Vector2(-13, 13) * u, c + Vector2(10, -10) * u, Color("c08a55"), 6.0 * u, true)
				draw_polyline(PackedVector2Array([c + Vector2(-7, -15) * u, c + Vector2(8, -9) * u,
					c + Vector2(15, 7) * u]), light, 4.0 * u, true)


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
# Карточки, кнопки и тексты узлов по имени узла (для тестов).
var cards: Dictionary = {}
var play_buttons: Dictionary = {}
var state_labels: Dictionary = {}
var route_buttons: Dictionary = {}
# Знаки на карте: "gates", "bridges_north", "bridges_south", "siege".
var markers: Dictionary = {}
# Узел → знак, которым его выбирают.
var node_buttons: Dictionary = {}
var selected_node: String = ""
var level_label: Label
var item_labels: Array[Label] = []
var reset_button: Button
var final_button: Button
var error_label: Label
var dialog: ResetDialog
var backdrop: Backdrop

var _content: VBoxContainer
var _map_area: Control


# Фон и колонка внутри безопасных отступов.
static func make_screen(root: Control, shade: float = 0.74) -> VBoxContainer:
	root.theme = UiTheme.make_theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := Backdrop.new(shade)
	background.name = "Backdrop"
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
	_content = make_screen(self, 0.0)
	backdrop = get_node("Backdrop")
	dialog = ResetDialog.new()
	add_child(dialog)
	dialog.confirmed.connect(_on_reset)
	_fill()


func back() -> void:
	dialog.hide()


func select_node(node: String) -> void:
	selected_node = node
	for other: String in cards:
		cards[other].visible = other == node
	for key: String in markers:
		var marker: Marker = markers[key]
		marker.picked = _node_of(key) == node \
			and (not key.begins_with("bridges_") or _route_picked(key))
		marker.queue_redraw()


func _node_of(key: String) -> String:
	return key.get_slice("_", 0)


# Берег подсвечен, если выбран он или не выбран ни один.
func _route_picked(key: String) -> bool:
	var route: String = app.store.chapter["route"]
	return route == "" or key == "bridges_" + route


func _default_node() -> String:
	var nodes: Array = app.balance["chapter"]["nodes"]
	for node: String in nodes:
		if app.store.node_state(node) in ["open", "choose_route"]:
			return node
	return nodes.back()


func _fill() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	cards = {}
	play_buttons = {}
	state_labels = {}
	route_buttons = {}
	markers = {}
	node_buttons = {}
	item_labels = []
	_build_header()
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(body)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(left)
	_map_area = Control.new()
	_map_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_map_area)
	_build_hero(left)
	for node: String in app.balance["chapter"]["nodes"]:
		var card: PanelContainer = _node_card(node)
		body.add_child(card)
	_build_markers()
	error_label = text("Не удалось сохранить, попробуйте ещё раз", UiTheme.FONT_SIZE, UiTheme.DANGER)
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.hide()
	_content.add_child(error_label)
	select_node(selected_node if cards.has(selected_node) else _default_node())
	_map_area.item_rect_changed.connect(_place_markers)
	_place_markers.call_deferred()


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(row)
	var plate := PanelContainer.new()
	var style: StyleBoxTexture = UiTheme.skin("panel", 6.0)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	plate.add_theme_stylebox_override("panel", style)
	row.add_child(plate)
	var title: Label = UiTheme.title("Врата пограничья")
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	final_button = button("Итоги главы")
	UiTheme.make_primary(final_button)
	final_button.visible = app.store.chapter_finished()
	final_button.pressed.connect(func() -> void: final_requested.emit())
	row.add_child(final_button)
	reset_button = button("Начать главу заново", 260)
	reset_button.pressed.connect(dialog.open)
	row.add_child(reset_button)


func _build_hero(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	var store: RefCounted = app.store
	var hero := PanelContainer.new()
	row.add_child(hero)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	hero.add_child(line)
	line.add_child(Emblem.new("guardian", 76.0))
	var about_hero := VBoxContainer.new()
	about_hero.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(about_hero)
	var needed: int = Progression.xp_to_next(app.balance, store.level)
	level_label = UiTheme.label("Уровень %d\nОпыт %d / %d\nЗдоровье стража %d" % [store.level,
		store.xp, needed, Progression.hero_max_hp(app.balance, store.level)], UiTheme.FONT_SMALL)
	about_hero.add_child(level_label)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 8
	bar.max_value = needed
	bar.value = store.xp
	bar.add_theme_stylebox_override("background",
		UiTheme.box(Color("101015"), UiTheme.ACCENT, 1, 0.0))
	bar.add_theme_stylebox_override("fill", UiTheme.box(UiTheme.HP_BLUE, UiTheme.HP_BLUE, 0, 0.0))
	about_hero.add_child(bar)

	var items: Array = store.chapter["items"]
	for slot in range(int(app.balance["chapter"]["item_slots"])):
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(panel)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		panel.add_child(column)
		var id: String = items[slot] if slot < items.size() else ""
		var heading: String = "Слот %d: пусто" % (slot + 1)
		if id != "":
			heading = app.balance["items"][id]["name"]
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		column.add_child(head)
		head.add_child(Emblem.new(id, 40.0))
		var name_label: Label = text(heading, UiTheme.FONT_SIZE, UiTheme.ACCENT)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		head.add_child(name_label)
		item_labels.append(name_label)
		if id == "":
			column.add_child(text("Предмет выдаётся за первую победу в узле", UiTheme.FONT_SMALL,
				UiTheme.TEXT_DIM))
		else:
			var item: Dictionary = app.balance["items"][id]
			column.add_child(text("Плюс: %s" % item["gain"], UiTheme.FONT_SMALL, UiTheme.GOOD))
			column.add_child(text("Цена: %s" % item["price"], UiTheme.FONT_SMALL, Color("f09a8a")))


func _build_markers() -> void:
	var routes: Dictionary = app.balance["chapter"]["routes"]
	for node: String in app.balance["chapter"]["nodes"]:
		var forked: bool = node == app.store.ROUTE_NODE
		var keys: Array = routes.keys().map(func(route: String) -> String: return "bridges_" + route) \
			if forked else [node]
		for key: String in keys:
			var caption: String = node_name(app.balance, node)
			if forked:
				caption = routes[key.get_slice("_", 1)]["name"]
			var marker := Marker.new(node, caption)
			marker.state = app.store.node_state(node)
			marker.faded = forked and not _route_picked(key)
			marker.pressed.connect(select_node.bind(node))
			_map_area.add_child(marker)
			markers[key] = marker
			if not node_buttons.has(node) or (forked and _route_picked(key)
					and app.store.chapter["route"] != ""):
				node_buttons[node] = marker


func _place_markers() -> void:
	if not is_inside_tree() or not is_instance_valid(_map_area):
		return
	backdrop.set_focus(_map_area.get_global_rect())
	for key: String in markers:
		markers[key].position = backdrop.node_point(key) - _map_area.global_position - Marker.CENTRE


func _node_card(node: String) -> PanelContainer:
	var store: RefCounted = app.store
	var state: String = store.node_state(node)
	var forked: bool = node == store.ROUTE_NODE
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.skin("parchment", 18.0))
	card.custom_minimum_size.x = CARD_WIDTH
	cards[node] = card
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	card.add_child(column)
	var title: Label = text(node_name(app.balance, node), 30, UiTheme.INK)
	title.add_theme_font_override("font", UiTheme.head_font())
	column.add_child(title)

	var done: Dictionary = store.chapter["completed"].get(node, {})
	var state_text: String = {"completed": "Пройден", "locked": "Закрыт"}.get(state, "Открыт")
	if not done.is_empty():
		state_text += ", ворота %d/%d" % [done["gate_hp"], done["gate_max_hp"]]
	var color: Color = {"completed": UiTheme.INK_GOOD, "locked": UiTheme.INK_DIM}.get(state,
		UiTheme.INK_BAD)
	state_labels[node] = text(state_text, UiTheme.FONT_SIZE, color)
	state_labels[node].add_theme_font_override("font", UiTheme.FONT_BOLD)
	column.add_child(state_labels[node])

	var mission: String = done.get("mission_id", store.mission_for(node))
	if mission == "":
		mission = app.balance["chapter"]["routes"].values()[0]["mission"]
	var goal: Variant = app.balance["missions"][mission]["goal"]
	column.add_child(text("Цель: %s" % goal["text"] if goal != null else "Цель: удержать ворота",
		UiTheme.FONT_SMALL, UiTheme.INK))
	if goal != null and not done.is_empty():
		var met: bool = done["goal_met"]
		column.add_child(text("Цель выполнена" if met else "Цель не выполнена", UiTheme.FONT_SMALL,
			UiTheme.INK_GOOD if met else UiTheme.INK_DIM))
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
		column.add_child(text(why, UiTheme.FONT_SMALL, UiTheme.INK_BAD))
	var play: Button = button("Сыграть ещё раз" if state == "completed" else "В бой", 180)
	UiTheme.make_primary(play)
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
		card.add_theme_stylebox_override("panel", UiTheme.box(Color(0.45, 0.3, 0.1, 0.12),
			UiTheme.INK_GOOD if chosen else Color(UiTheme.INK_DIM, 0.6), 3 if chosen else 1, 8.0))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		card.add_child(box)
		var name_label: Label = text(data["name"], UiTheme.FONT_SIZE, UiTheme.INK)
		name_label.add_theme_font_override("font", UiTheme.FONT_BOLD)
		box.add_child(name_label)
		box.add_child(text("Плюс: %s" % data["gain"], UiTheme.FONT_SMALL, UiTheme.INK_GOOD))
		box.add_child(text("Цена: %s" % data["price"], UiTheme.FONT_SMALL, UiTheme.INK_BAD))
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
	selected_node = ""
	_fill()
