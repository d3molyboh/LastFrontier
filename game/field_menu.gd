# Меню прямо на поле: круглые кнопки стройки вокруг клетки и карточка башни рядом с ней.
# Только показывает main.ui_state и вызывает команды battle_input и sim/.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")
const HeroBar = preload("res://game/hero_bar.gd")

const ROMAN: Array[String] = ["I", "II", "III", "IV", "V"]
const SHORT_NAMES: Dictionary = {
	"crossbow": "Арбалет", "ballista": "Баллиста", "catapult": "Катапульта", "barrier": "Застава",
}
const TEXT_SIZE: int = 20
const TITLE_SIZE: int = 24
const PRICE_SIZE: int = 24
# Круглая кнопка стройки и дуги вокруг клетки: расстояние и шаг в градусах.
# Дальние и пологие нужны у краёв экрана и рядом с панелями.
const ROUND: float = 88.0
const ARCS: Array[Vector2] = [Vector2(108, 62), Vector2(126, 50), Vector2(154, 40)]
# Насколько нежелательно накрыть героя по сравнению с панелью.
const HERO_WEIGHT: float = 0.3
const BUTTON_HEIGHT: float = 72.0
const CARD_WIDTH: float = 344.0
const BRANCH_WIDTH: float = 244.0
const GAP: float = 12.0
const BAD := Color("ff8a78")


# Значок башни: tower_<семейство> или уменьшенный силуэт.
class FieldIcons:
	static func tower(c: CanvasItem, type: String, rect: Rect2, tint: Color) -> void:
		if UiTheme.draw_icon(c, "tower_" + type, rect, tint):
			return
		c.draw_set_transform(Vector2(rect.get_center().x, rect.end.y - 8.0), 0.0,
			Vector2.ONE * (rect.size.y / 90.0))
		UnitsView.draw_tower_figure(c, type, 1, "", Vector2(0.9, -0.45).normalized(), 0.0)
		c.draw_set_transform(Vector2.ZERO)


# Круглая кнопка меню стройки: башня с ценой или «сюда» с портретом героя.
class RoundButton extends Button:
	# Тип башни или "" для кнопки «сюда».
	var type: String
	var hero_type: String = "guardian"
	var price: int = 0
	var affordable: bool = true
	# Вместо цены, когда построить больше нельзя («2 из 2»); кнопка серая.
	var note: String = ""
	# Выбрана: следующий тап строит.
	var chosen: bool = false

	func _init(p_type: String) -> void:
		type = p_type
		custom_minimum_size = Vector2.ONE * ROUND
		size = custom_minimum_size
		focus_mode = Control.FOCUS_NONE
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		UiTheme.add_press_feel(self)

	func _has_point(point: Vector2) -> bool:
		return point.distance_to(size * 0.5) <= size.x * 0.5

	func show_state(p_price: int, p_affordable: bool, p_chosen: bool, p_hero: String,
			p_note: String = "") -> void:
		if price != p_price or affordable != p_affordable or chosen != p_chosen \
				or hero_type != p_hero or note != p_note:
			note = p_note
			price = p_price
			affordable = p_affordable
			chosen = p_chosen
			hero_type = p_hero
			queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var radius: float = size.x * 0.5 - 2.0
		draw_circle(c + Vector2(0, 3), radius, Color(0, 0, 0, 0.45), true, -1.0, true)
		draw_circle(c, radius, Color("8a3324") if chosen else Color("2a2320"), true, -1.0, true)
		draw_arc(c, radius - 2.0, 0.0, TAU, 48, Color("ffe08a") if chosen else Color("c99a4a"),
			5.0 if chosen else 3.0, true)
		if type == "":
			HeroBar.portrait(self, hero_type, Rect2(c - Vector2(27, 37), Vector2(54, 54)))
			_text("сюда", size.y - 11.0, TEXT_SIZE, UiTheme.TEXT)
			return
		if chosen and affordable and note == "":
			# Галочка: второй тап строит.
			var check := PackedVector2Array([c + Vector2(-20, -16), c + Vector2(-6, -2),
				c + Vector2(22, -30)])
			draw_polyline(check, Color("1c1208"), 13.0, true)
			draw_polyline(check, Color("b9f59a"), 7.0, true)
		else:
			FieldIcons.tower(self, type, Rect2(c - Vector2(27, 38), Vector2(54, 54)),
				Color.WHITE if affordable and note == "" else Color(0.55, 0.55, 0.6))
		if note != "":
			_text(note, size.y - 11.0, TEXT_SIZE, UiTheme.TEXT_DIM)
			return
		_text(str(price), size.y - 10.0, PRICE_SIZE, UiTheme.GOLD if affordable else BAD)

	func _text(text_value: String, baseline: float, font_size: int, color: Color) -> void:
		var font: Font = UiTheme.FONT_BOLD
		draw_string_outline(font, Vector2(0, baseline), text_value, HORIZONTAL_ALIGNMENT_CENTER,
			size.x, font_size, 8, Color("140d08"))
		draw_string(font, Vector2(0, baseline), text_value, HORIZONTAL_ALIGNMENT_CENTER, size.x,
			font_size, color)


var main: Node
# Меню стройки: тип → кнопка, «сюда» и две строки о выбранной башне.
var build_buttons: Dictionary = {}
# Кнопки меню на дороге: застава.
var road_buttons: Dictionary = {}
var here_button: RoundButton
var info: PanelContainer
var info_title: Label
var info_stats: Label
var card: PanelContainer
var card_title: Label
var card_health: Label
var card_stats: Label
var card_status: Label
var upgrade_button: Button
var link_button: Button
# Две ветки V уровня внутри карточки.
var branch_panel: HBoxContainer
var branch_buttons: Dictionary = {}
var _branch_type: String = ""
var _types: Array = []
# Места меню считаются один раз: идущие мимо герои не двигают кнопки из-под пальца.
var _ring_key: String = ""
var _ring: Array[Rect2] = []
var _info_key: String = ""
var _card_key: String = ""


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_types = main.balance["missions"][main.mission_id]["towers"]
	_build_ring()
	_build_info()
	_build_card()
	main.battle_restarted.connect(_refresh)
	_refresh()


func _build_ring() -> void:
	for type: String in _types:
		build_buttons[type] = _type_button(type)
	for type: String in main.balance["missions"][main.mission_id].get("road_towers", []):
		road_buttons[type] = _type_button(type)
	here_button = RoundButton.new("")
	here_button.pressed.connect(func() -> void:
		main.battle_input.move_here()
		_refresh())
	add_child(here_button)


func _type_button(type: String) -> RoundButton:
	var button := RoundButton.new(type)
	button.pressed.connect(func() -> void:
		main.battle_input.choose_type(type)
		_refresh())
	add_child(button)
	return button


# Кнопки кольца вокруг клетки: на дороге — застава, на траве — башни; затем «сюда».
func ring_buttons(cell: Vector2i) -> Array:
	var on_road: bool = main.sim.map.cell_class(cell) == "road"
	var family: Dictionary = road_buttons if on_road else build_buttons
	return family.values() + [here_button]


func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 12.0))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	return panel


func _column(parent: Control, separation: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", separation)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(column)
	return column


func _label(parent: Control, size_value: int, color: Color = UiTheme.TEXT) -> Label:
	var result: Label = UiTheme.label("", size_value, color)
	parent.add_child(result)
	return result


func _build_info() -> void:
	info = _panel()
	var column: VBoxContainer = _column(info, 0)
	info_title = _label(column, TITLE_SIZE, UiTheme.ACCENT)
	info_title.add_theme_font_override("font", UiTheme.FONT_BOLD)
	info_stats = _label(column, TEXT_SIZE)


func _build_card() -> void:
	card = _panel()
	var column: VBoxContainer = _column(card, 4)
	card_title = _label(column, TITLE_SIZE, UiTheme.ACCENT)
	card_title.add_theme_font_override("font", UiTheme.FONT_BOLD)
	card_health = _label(column, TEXT_SIZE, UiTheme.TEXT_DIM)
	card_stats = _label(column, TEXT_SIZE)
	card_status = _label(column, TEXT_SIZE, UiTheme.GOOD)
	branch_panel = HBoxContainer.new()
	branch_panel.add_theme_constant_override("separation", int(GAP))
	branch_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(branch_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(GAP))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(row)
	upgrade_button = _button(row, "Улучшить")
	UiTheme.make_primary(upgrade_button)
	upgrade_button.pressed.connect(func() -> void:
		main.sim.upgrade(main.ui_state["selected_tower_id"])
		_refresh())
	link_button = _button(row, "Связать")
	link_button.pressed.connect(_on_link)


func _button(parent: Control, text: String) -> Button:
	var result: Button = UiTheme.button(text, 150.0)
	result.custom_minimum_size.y = BUTTON_HEIGHT
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.add_theme_font_size_override("font_size", PRICE_SIZE)
	parent.add_child(result)
	return result


func _make_branches(type: String) -> void:
	if type == _branch_type:
		return
	_branch_type = type
	for child in branch_panel.get_children():
		branch_panel.remove_child(child)
		child.queue_free()
	branch_buttons.clear()
	for branch: String in main.balance["towers"][type]["branches"]:
		var button: Button = UiTheme.button("", BRANCH_WIDTH)
		button.custom_minimum_size.y = 190.0
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_override("font", UiTheme.FONT_TEXT)
		button.add_theme_font_size_override("font_size", TEXT_SIZE)
		button.pressed.connect(func() -> void:
			main.sim.upgrade(main.ui_state["selected_tower_id"], branch)
			_refresh())
		branch_panel.add_child(button)
		branch_buttons[branch] = button


func _on_link() -> void:
	var id: int = main.ui_state["selected_tower_id"]
	if main.sim.link_target_id == id:
		main.sim.unlink()
	elif main.sim.link(id)["ok"]:
		main.hero_bar.flash_order(0)
		main.hud.order_given()
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if main == null or main.sim == null:
		return
	var alive: bool = main.sim.phase != "finished"
	var tower: RefCounted = main.sim.find_tower(main.ui_state["selected_tower_id"])
	var cell: Variant = main.ui_state["menu_cell"]
	var building: bool = alive and tower == null and cell != null
	card.visible = alive and tower != null
	var shown: Array = ring_buttons(cell) if building else []
	for button: RoundButton in build_buttons.values() + road_buttons.values() + [here_button]:
		button.visible = button in shown
	info.visible = building and not (main.ui_state["build_preview"] as Dictionary).is_empty()
	if building:
		_fill_ring()
		_place_ring(cell)
	else:
		_ring_key = ""
	if not info.visible:
		_info_key = ""
	if not card.visible:
		_card_key = ""
	if card.visible:
		_fill_card(tower)
		_place_card(tower)


func _hero() -> RefCounted:
	return main.sim.heroes[main.ui_state["selected_hero_id"]]


func _fill_ring() -> void:
	var preview: Dictionary = main.ui_state["build_preview"]
	var chosen: String = preview.get("type", "")
	for button: RoundButton in build_buttons.values() + road_buttons.values():
		var cost: int = main.battle_input.build_cost(button.type)
		button.show_state(cost, cost <= int(main.sim.gold), chosen == button.type, "",
			_full_note(button.type))
	here_button.show_state(0, true, false, _hero().type)
	if chosen == "":
		return
	var row: Dictionary = main.balance["towers"][chosen]["levels"][0]
	var missing: int = int(row["cost"]) - int(main.sim.gold)
	var full: bool = _full_note(chosen) != ""
	var verdict: String = "Не хватает %d" % missing if missing > 0 else "Нажмите ещё раз: построить"
	if full:
		verdict = "Уже две заставы"
	if row.has("stun"):
		info_title.text = SHORT_NAMES[chosen]
		info_stats.text = "Оглушает на %s с\n%s" % [_number(row["stun"]), verdict]
	else:
		info_title.text = "%s · дальность %s" % [SHORT_NAMES[chosen], _number(row["range"])]
		info_stats.text = "Урон %s, выстр./с %s\n%s" % [_number(row["damage"]),
			_number(row["rate"]), verdict]
	info_stats.add_theme_color_override("font_color",
		BAD if missing > 0 or full else UiTheme.TEXT)


# «2 из 2», если построек этого типа уже предел; иначе пусто.
func _full_note(type: String) -> String:
	var limit: int = main.balance["towers"][type].get("max_count", 0)
	var built: int = main.sim.tower_system.count(main.sim, type)
	return "%d из %d" % [built, limit] if limit > 0 and built >= limit else ""


# Поле вьюпорта без безопасных отступов.
func _area() -> Rect2:
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	return Rect2(margins["left"] * 0.5, margins["top"] * 0.5,
		view.x - (margins["left"] + margins["right"]) * 0.5,
		view.y - (margins["top"] + margins["bottom"]) * 0.5)


# Постоянные панели, которые меню старается не накрывать.
func _busy_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for control: Control in [main.hud.top_panel, main.hud.controls, main.hud.wave_panel,
			main.hud.goal_panel, main.hero_bar.column]:
		if control.is_visible_in_tree():
			result.append(control.get_global_rect())
	for warning: Dictionary in main.sim.lane_warnings():
		if main.sim.map.lane_count() > 1:
			result.append(main.units_view.warning_rect(warning["lane"], warning["types"].size()))
	return result


# Клетка вместе с фигурой на ней: её меню не закрывает.
func cell_rect(cell: Vector2i, height: float = 34.0) -> Rect2:
	var zoom: float = main.iso.zoom
	var at: Vector2 = main.iso.to_screen(Vector2(cell))
	return Rect2(at + Vector2(-40.0, -height) * zoom, Vector2(80.0, height + 22.0) * zoom)


# Насколько прямоугольник вылезает за экран и накрывает занятое: чем меньше, тем лучше.
func _penalty(rect: Rect2, busy: Array[Rect2]) -> float:
	var inside: Rect2 = rect.intersection(_area())
	# Допуск в пиксель: дробные координаты не считаются выходом за экран.
	var result: float = maxf(0.0, rect.get_area() - inside.get_area() - rect.size.x) * 100.0
	for other: Rect2 in busy:
		result += rect.intersection(other).get_area()
	return result


# Кнопки по дуге вокруг клетки; дуга смотрит туда, где есть место (сначала вверх).
func _place_ring(cell: Vector2i) -> void:
	# Постройка на дороге меняет набор кнопок.
	var buttons: Array = ring_buttons(cell)
	var key: String = str([cell, _area(), main.hud.wave_panel.visible, buttons.size()])
	if key != _ring_key:
		_ring_key = key
		_info_key = ""
		_ring = _arrange(cell)
	for i in range(buttons.size()):
		buttons[i].position = _ring[i].position
	if info.visible:
		_place_info(cell)


func _arrange(cell: Vector2i) -> Array[Rect2]:
	var center: Vector2 = main.iso.to_screen(Vector2(cell))
	var buttons: Array = ring_buttons(cell)
	var busy: Array[Rect2] = _busy_rects()
	var heroes: Array[Rect2] = _hero_rects()
	var area: Rect2 = _area()
	var best: Array[Rect2] = []
	var best_penalty: float = INF
	for arc: Vector2 in ARCS:
		# 0, -5, 5, -10, 10 … градусов от направления вверх.
		for turn in range(72):
			var direction: float = -90.0 + 5.0 * ceilf(turn / 2.0) * (-1.0 if turn % 2 else 1.0)
			var rects: Array[Rect2] = []
			var penalty: float = 0.0
			for i in range(buttons.size()):
				var angle: float = deg_to_rad(direction + (i - (buttons.size() - 1) * 0.5) * arc.y)
				var rect := Rect2(center + Vector2.from_angle(angle) * arc.x
					- Vector2.ONE * ROUND * 0.5, Vector2.ONE * ROUND)
				# Вылезшая кнопка придвигается к краю, но не на клетку и не на соседку.
				rect.position = rect.position.clamp(area.position, area.end - rect.size)
				if rect.get_center().distance_to(center) < ROUND * 0.5 + 24.0:
					penalty += 1.0e6
				for other: Rect2 in rects:
					if other.get_center().distance_to(rect.get_center()) < ROUND + 11.0:
						penalty += 1.0e6
				rects.append(rect)
				penalty += _penalty(rect, busy) + _covered(rect, heroes) * HERO_WEIGHT
			if penalty < best_penalty:
				best = rects
				best_penalty = penalty
		if best_penalty <= 0.0:
			break
	return best


func _covered(rect: Rect2, others: Array[Rect2]) -> float:
	var result: float = 0.0
	for other: Rect2 in others:
		result += rect.intersection(other).get_area()
	return result


func _hero_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for hero: RefCounted in main.sim.heroes:
		if hero.alive:
			result.append(Rect2(main.battle_input.chest(hero) - Vector2(28, 40), Vector2(56, 80)))
	return result


func _place_info(cell: Vector2i) -> void:
	info.size = info.get_combined_minimum_size()
	var key: String = str([main.ui_state["build_preview"]["type"], info.size])
	if key == _info_key:
		return
	_info_key = key
	var own: Rect2 = cell_rect(cell)
	var all: Rect2 = own
	for rect: Rect2 in _ring:
		all = all.merge(rect)
	info.position = _beside(info.size, all, _busy_rects() + _hero_rects() + _ring + [own])


# Место для панели рядом с anchor: справа, слева, сверху или снизу, в пределах экрана.
func _beside(panel_size: Vector2, anchor: Rect2, busy: Array) -> Vector2:
	var area: Rect2 = _area()
	var mid: Vector2 = anchor.get_center() - panel_size * 0.5
	var spots: Array[Vector2] = [
		Vector2(anchor.end.x + GAP, mid.y), Vector2(anchor.position.x - GAP - panel_size.x, mid.y),
		Vector2(mid.x, anchor.position.y - GAP - panel_size.y), Vector2(mid.x, anchor.end.y + GAP),
	]
	var best := Vector2.ZERO
	var best_penalty: float = INF
	var rects: Array[Rect2] = []
	rects.assign(busy)
	for spot: Vector2 in spots:
		# Вдоль свободной стороны панель прижимается к краю экрана.
		var at: Vector2 = spot.clamp(area.position, area.end - panel_size)
		var rect := Rect2(at, panel_size)
		var penalty: float = _penalty(rect, rects) + rect.intersection(anchor).get_area() * 10.0
		if penalty < best_penalty:
			best = at
			best_penalty = penalty
		if penalty <= 0.0:
			break
	return best


func _place_card(tower: RefCounted) -> void:
	card.size = card.get_combined_minimum_size()
	var key: String = str([tower.id, card.size, _area()])
	if key == _card_key:
		return
	_card_key = key
	var own: Rect2 = cell_rect(tower.cell, 70.0)
	var busy: Array[Rect2] = _busy_rects()
	busy.append(own)
	card.position = _beside(card.size, own, busy)


func _number(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0").replace(".", ",")


# «Урон 9 → 13»: новое значение только там, где оно меняется.
func _stat(title: String, now: Dictionary, next: Dictionary, key: String) -> String:
	var text: String = "%s %s" % [title, _number(now[key])]
	if not next.is_empty() and next[key] != now[key]:
		text += " → %s" % _number(next[key])
	return text


# То же для параметра, которого на уровне может не быть: «Урон нет → 8».
func _road_stat(title: String, now: Dictionary, next: Dictionary, key: String,
		unit: String = "") -> String:
	var value: String = _number(now[key]) + unit if now.has(key) else "нет"
	if not next.is_empty() and next.get(key) != now.get(key):
		if now.has(key):
			value = _number(now[key])
		value += " → %s%s" % [_number(next[key]), unit]
	return "%s %s" % [title, value]


func _fill_card(tower: RefCounted) -> void:
	var sim: RefCounted = main.sim
	var family: Dictionary = main.balance["towers"][tower.type]
	var now: Dictionary = sim.tower_stats(tower)
	var cost: int = sim.next_cost(tower)
	var levels: int = (family["levels"] as Array).size()
	var choosing: bool = tower.level == levels and cost >= 0
	var next: Dictionary = family["levels"][tower.level] if cost >= 0 and tower.level < levels else {}
	var title: String = "%s · уровень %s" % [SHORT_NAMES[tower.type], ROMAN[tower.level - 1]]
	if tower.branch != "":
		title = "%s · %s" % [SHORT_NAMES[tower.type], now["name"]]
	card_title.text = title
	var health: String = "HP %d/%d" % [ceili(tower.hp), int(tower.max_hp)]
	if not next.is_empty():
		health += " → %d" % int(next["hp"])
	card_health.text = health
	var road: bool = family.get("on_road", false)
	var lines: Array[String] = []
	if road:
		lines.assign([_road_stat("Оглушение", now, next, "stun", " с"),
			_road_stat("Урон", now, next, "damage"), _road_stat("Целей", now, next, "targets"),
			_road_stat("Дальность", now, next, "range"),
			_road_stat("Ударов/с", now, next, "rate")])
	else:
		lines.assign([_stat("Урон", now, next, "damage"),
			_stat("Дальность", now, next, "range"), _stat("Выстр./с", now, next, "rate")])
	if now.has("radius"):
		lines.append(_stat("Радиус", now, next, "radius"))
	card_stats.text = "\n".join(PackedStringArray(lines))
	# На IV уровне параметры «было → станет» показывают кнопки веток.
	card_stats.visible = not choosing
	card.custom_minimum_size.x = BRANCH_WIDTH * 2.0 + GAP + 24.0 if choosing else CARD_WIDTH

	upgrade_button.visible = not choosing
	upgrade_button.disabled = cost < 0 or cost > int(sim.gold)
	if cost < 0:
		upgrade_button.text = "Макс. уровень"
	elif cost > int(sim.gold):
		upgrade_button.text = "Не хватает %d" % (cost - int(sim.gold))
	else:
		upgrade_button.text = "Улучшить · %d" % cost

	var linked: bool = sim.hero.alive and sim.link_target_id == tower.id
	link_button.disabled = not sim.hero.alive
	link_button.text = "Разорвать" if linked else "Связать"
	# С заставой страж не связывается.
	link_button.visible = not road
	if road:
		card_status.text = ""
	elif not sim.hero.alive:
		card_status.text = "Страж пал"
	elif linked:
		card_status.text = "Связь активна" if sim.link_active else "Страж идёт к башне"
	else:
		card_status.text = ""
	card_status.visible = card_status.text != ""

	branch_panel.visible = choosing
	if choosing:
		_fill_branches(tower)


func _fill_branches(tower: RefCounted) -> void:
	_make_branches(tower.type)
	var now: Dictionary = main.sim.tower_stats(tower)
	var rows: Dictionary = main.balance["towers"][tower.type]["branches"]
	for branch: String in branch_buttons:
		var row: Dictionary = rows[branch]
		var button: Button = branch_buttons[branch]
		var missing: int = int(row["cost"]) - int(main.sim.gold)
		var lines: Array[String] = [row["name"], "Цена %d" % row["cost"], row["note"],
			_stat("Урон", now, row, "damage"), _stat("Дальность", now, row, "range"),
			_stat("Выстр./с", now, row, "rate")]
		if now.has("radius"):
			lines.append(_stat("Радиус", now, row, "radius"))
		if missing > 0:
			lines.append("Не хватает %d" % missing)
		button.text = "\n".join(PackedStringArray(lines))
		button.disabled = missing > 0
