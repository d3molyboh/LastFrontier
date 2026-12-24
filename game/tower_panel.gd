# Нижняя полоса: кнопки постройки, режим постройки, карточка башни и выбор ветки.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")

const ROMAN: Array[String] = ["I", "II", "III", "IV", "V"]
const SHORT_NAMES: Dictionary = {
	"crossbow": "Арбалет", "ballista": "Баллиста", "catapult": "Катапульта",
}
const HEIGHT: float = 64.0
const UNAFFORDABLE := Color(0.62, 0.62, 0.68)
const STAT_COLUMN: float = 196.0


# Значок арбалета на кнопке постройки миссии с одной башней.
class CrossbowIcon extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if UiTheme.draw_icon(self, "tower_crossbow", Rect2(Vector2.ZERO, size).grow(8.0)):
			return
		var c: Vector2 = size * 0.5
		draw_line(c + Vector2(-12, 12), c + Vector2(10, -10), Color("c08a55"), 6.0, true)
		draw_polyline(PackedVector2Array([c + Vector2(-6, -14), c + Vector2(8, -8),
			c + Vector2(14, 6)]), Color("f2e9d8"), 4.0, true)
		draw_line(c + Vector2(-6, -14), c + Vector2(14, 6), Color("b9b2a6"), 1.5, true)


# Башня: значок tower_<семейство>[_<ветка>] или уменьшенный силуэт.
class TowerIcon extends Control:
	var type: String
	var branch: String = ""
	var level: int = 1

	func _init(p_type: String) -> void:
		type = p_type
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_tower(p_type: String, p_level: int, p_branch: String) -> void:
		if type != p_type or level != p_level or branch != p_branch:
			type = p_type
			level = p_level
			branch = p_branch
			queue_redraw()

	func _draw() -> void:
		var full := Rect2(Vector2.ZERO, size)
		if branch != "" and UiTheme.draw_icon(self, "tower_%s_%s" % [type, branch], full):
			return
		if UiTheme.draw_icon(self, "tower_" + type, full):
			return
		draw_set_transform(Vector2(size.x * 0.5, size.y - 9.0), 0.0,
			Vector2.ONE * minf(0.62, size.y / 90.0))
		UnitsView.draw_tower_figure(self, type, level, branch, Vector2(0.9, -0.45).normalized(), 0.0)


# Уровень башни шевронами: заполненные — пройденные.
class Chevrons extends Control:
	var level: int = 1

	func _init() -> void:
		custom_minimum_size = Vector2(68, 20)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_level(p_level: int) -> void:
		if level != p_level:
			level = p_level
			queue_redraw()

	func _draw() -> void:
		for i in range(5):
			var at := Vector2(7.0 + i * 13.0, size.y * 0.5)
			var color: Color = UiTheme.GOLD if i < level else Color(1, 1, 1, 0.22)
			draw_polyline(PackedVector2Array([at + Vector2(-5, 4), at + Vector2(0, -4),
				at + Vector2(5, 4)]), color, 3.5, true)


var main: Node
var build_bar: PanelContainer
# Кнопка первой башни миссии.
var build_button: Button
# Тип → кнопка: в полосе постройки и в режиме постройки.
var build_buttons: Dictionary = {}
var mode_buttons: Dictionary = {}
var mode_bar: PanelContainer
var mode_label: Label
var confirm_button: Button
var cancel_button: Button
var card: PanelContainer
var card_icon: TowerIcon
var card_chevrons: Chevrons
var card_title: Label
var card_stats: Label
var card_status: Label
var upgrade_button: Button
var link_button: Button
var close_button: Button
var branch_panel: PanelContainer
# Ветка → кнопка для выбранной башни.
var branch_buttons: Dictionary = {}
var _branch_row: HBoxContainer
var _branch_type: String = ""
var _types: Array = []


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_types = main.balance["missions"][main.mission_id]["towers"]
	_build_build_bar()
	_build_mode_bar()
	_build_card()
	_build_branch_panel()
	_refresh()


func _several() -> bool:
	return _types.size() > 1


func _bar() -> Array:
	var panel := PanelContainer.new()
	var style: StyleBoxTexture = UiTheme.skin("panel", 6.0)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	return [panel, row]


func _button(text: String, width: float) -> Button:
	var result: Button = UiTheme.button(text, width)
	result.custom_minimum_size.y = HEIGHT
	return result


func _column(row: HBoxContainer) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	return column


# Кнопка типа башни со значком слева.
func _type_button(row: HBoxContainer, type: String, width: float) -> Button:
	var result: Button = _button("", width)
	result.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	result.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
	result.pressed.connect(func() -> void: main.battle_input.enter_build_mode(type))
	var icon := TowerIcon.new(type)
	icon.position = Vector2(8, 4)
	icon.size = Vector2(48, 56)
	result.add_child(icon)
	row.add_child(result)
	return result


func _build_build_bar() -> void:
	var parts: Array = _bar()
	build_bar = parts[0]
	if _several():
		for type: String in _types:
			build_buttons[type] = _type_button(parts[1], type, 224)
		build_button = build_buttons[_types[0]]
		return
	build_button = _button("", 240)
	build_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	build_button.pressed.connect(func() -> void: main.battle_input.enter_build_mode())
	var icon := CrossbowIcon.new()
	icon.position = Vector2(16, 14)
	icon.size = Vector2(36, 36)
	build_button.add_child(icon)
	parts[1].add_child(build_button)
	build_buttons[_types[0]] = build_button


func _build_mode_bar() -> void:
	var parts: Array = _bar()
	mode_bar = parts[0]
	var row: HBoxContainer = parts[1]
	if _several():
		row.add_theme_constant_override("separation", 8)
		for type: String in _types:
			mode_buttons[type] = _type_button(row, type, 200)
	mode_label = UiTheme.label("", UiTheme.FONT_SMALL if _several() else UiTheme.FONT_SIZE)
	mode_label.custom_minimum_size.x = 240 if _several() else 420
	mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if _several():
		mode_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(mode_label)
	confirm_button = _button("Построить", 160 if _several() else 200)
	UiTheme.make_primary(confirm_button)
	confirm_button.pressed.connect(func() -> void: main.battle_input.confirm_build())
	row.add_child(confirm_button)
	cancel_button = _button("Отмена", 130 if _several() else 160)
	cancel_button.pressed.connect(func() -> void: main.battle_input.cancel_build())
	row.add_child(cancel_button)


func _build_card() -> void:
	var parts: Array = _bar()
	card = parts[0]
	var row: HBoxContainer = parts[1]
	row.add_theme_constant_override("separation", 10)
	card_icon = TowerIcon.new(_types[0])
	card_icon.custom_minimum_size = Vector2(60, 64)
	row.add_child(card_icon)
	var info: VBoxContainer = _column(row)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(head)
	card_title = UiTheme.title("", UiTheme.FONT_SMALL, UiTheme.ACCENT)
	head.add_child(card_title)
	card_chevrons = Chevrons.new()
	head.add_child(card_chevrons)
	# Сетка из одной надписи: колонки задают позиции табуляции.
	card_stats = UiTheme.label("", UiTheme.FONT_SMALL)
	card_stats.tab_stops = PackedFloat32Array([STAT_COLUMN])
	card_stats.add_theme_constant_override("line_spacing", 0)
	info.add_child(card_stats)
	card_status = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.TEXT_DIM)
	card_status.custom_minimum_size.x = 130
	card_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	card_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(card_status)
	link_button = _button("Связать", 190)
	link_button.pressed.connect(_on_link)
	link_button.icon = UiTheme.icon("link")
	link_button.add_theme_constant_override("icon_max_width", 28)
	row.add_child(link_button)
	upgrade_button = _button("Улучшить", 180)
	UiTheme.make_primary(upgrade_button)
	upgrade_button.pressed.connect(func() -> void:
		main.sim.upgrade(main.ui_state["selected_tower_id"])
		_refresh())
	row.add_child(upgrade_button)
	close_button = _button("✕", 64)
	close_button.pressed.connect(func() -> void: main.battle_input.close_card())
	row.add_child(close_button)


# Выбор ветки V уровня: отдельная панель над полосой, две крупные кнопки.
func _build_branch_panel() -> void:
	branch_panel = PanelContainer.new()
	branch_panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 8.0))
	branch_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(branch_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	branch_panel.add_child(column)
	var title: Label = UiTheme.title("Уровень V: выберите ветку до конца боя",
		UiTheme.FONT_SIZE, UiTheme.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	_branch_row = HBoxContainer.new()
	_branch_row.add_theme_constant_override("separation", 12)
	column.add_child(_branch_row)
	branch_panel.hide()


func _make_branches(type: String) -> void:
	if type == _branch_type:
		return
	_branch_type = type
	for child in _branch_row.get_children():
		_branch_row.remove_child(child)
		child.queue_free()
	branch_buttons.clear()
	for branch: String in main.balance["towers"][type]["branches"]:
		var button: Button = _button("", 440)
		button.custom_minimum_size.y = 104
		# Длинные строки переносятся: панель стоит правее кнопок героев.
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_override("font", UiTheme.FONT_TEXT)
		button.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		# Слева место под значок ветки.
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var style: StyleBoxTexture = UiTheme.skin(
				"button_disabled" if state == "disabled" else "button_pressed"
				if state.contains("pressed") else "button", 4.0, 20.0)
			style.content_margin_left = 84.0
			button.add_theme_stylebox_override(state, style)
		var icon := TowerIcon.new(type)
		icon.show_tower(type, 5, branch)
		icon.position = Vector2(12, 16)
		icon.size = Vector2(68, 72)
		button.add_child(icon)
		button.pressed.connect(func() -> void:
			main.sim.upgrade(main.ui_state["selected_tower_id"], branch)
			_refresh())
		_branch_row.add_child(button)
		branch_buttons[branch] = button


func _on_link() -> void:
	var id: int = main.ui_state["selected_tower_id"]
	if main.sim.link_target_id == id:
		main.sim.unlink()
	else:
		main.sim.link(id)
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if main == null or main.sim == null:
		return
	var alive: bool = main.sim.phase != "finished"
	var building: bool = main.battle_input.build_mode
	var tower: RefCounted = main.sim.find_tower(main.ui_state["selected_tower_id"])
	build_bar.visible = alive and not building and tower == null
	mode_bar.visible = alive and building
	card.visible = alive and not building and tower != null
	var choosing: bool = card.visible and tower.level == 4 and main.sim.next_cost(tower) >= 0
	branch_panel.visible = choosing
	if build_bar.visible:
		_fill_build()
	if mode_bar.visible:
		_fill_mode()
	if card.visible:
		_fill_card(tower)
	if choosing:
		_fill_branches(tower)
	_place(tower)


# Всё помещается в нижнюю полосу под полем.
func _place(tower: RefCounted) -> void:
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	var top: float = view.y - maxf(UiTheme.BOTTOM_BAR, margins["bottom"] + 80.0)
	var width: float = view.x - margins["left"] - margins["right"]
	for panel: PanelContainer in [build_bar, mode_bar, card]:
		var wanted := Vector2(width if panel == card else 0.0, 0.0)
		panel.size = wanted.max(panel.get_combined_minimum_size())
		panel.position = Vector2(margins["left"],
			top + (view.y - margins["bottom"] - top - panel.size.y) * 0.5)
	if not branch_panel.visible:
		return
	branch_panel.size = branch_panel.get_combined_minimum_size()
	# Правее кнопок героев и так, чтобы не накрыть саму башню.
	var x: float = maxf(main.hero_bar.right_edge() + 8.0, (view.x - branch_panel.size.x) * 0.5)
	var y: float = top - branch_panel.size.y - 8.0
	if main.iso.to_screen(Vector2(tower.cell)).y > y - 12.0:
		y = margins["top"] + UiTheme.TOP_BAR + 8.0
	branch_panel.position = Vector2(x, y)


func _fill_build() -> void:
	if _several():
		for type: String in build_buttons:
			_fill_type(build_buttons[type], type)
		return
	var cost: int = main.battle_input.build_cost(_types[0])
	var missing: int = cost - int(main.sim.gold)
	var text: String = "Арбалет · %d" % cost
	if missing > 0:
		text += " · не хватает %d" % missing
	build_button.text = text
	# Кнопка остаётся нажимаемой, но выглядит неактивной.
	build_button.modulate = UNAFFORDABLE if missing > 0 else Color.WHITE
	build_button.custom_minimum_size.x = 370 if missing > 0 else 240


# compact — в режиме постройки кнопки уже: название и число на разных строках.
func _fill_type(button: Button, type: String, compact: bool = false) -> void:
	var cost: int = main.battle_input.build_cost(type)
	var missing: int = cost - int(main.sim.gold)
	var text: String = "%s · %d" % [SHORT_NAMES[type], cost]
	if compact:
		text = "%s\n%s" % [SHORT_NAMES[type],
			"не хватает %d" % missing if missing > 0 else "цена %d" % cost]
	elif missing > 0:
		text += "\nне хватает %d" % missing
	button.text = text
	button.modulate = UNAFFORDABLE if missing > 0 else Color.WHITE


func _fill_mode() -> void:
	var type: String = main.battle_input.build_type
	for other: String in mode_buttons:
		var button: Button = mode_buttons[other]
		_fill_type(button, other, true)
		# Выбранный тип — в толстой светлой рамке.
		if other == type:
			button.add_theme_stylebox_override("normal", UiTheme.skin("button_primary", 8.0, 20.0))
		else:
			button.remove_theme_stylebox_override("normal")
	var preview: Dictionary = main.ui_state["build_preview"]
	confirm_button.visible = main.battle_input.preview_from_touch and not preview.is_empty()
	if preview.is_empty():
		mode_label.text = "Выберите клетку"
		mode_label.add_theme_color_override("font_color", UiTheme.TEXT)
		return
	var result: Dictionary = main.sim.can_build(preview["cell"], type)
	var cost: int = main.battle_input.build_cost(type)
	confirm_button.disabled = not result["ok"]
	if result["ok"]:
		mode_label.text = "Можно строить · цена %d · дальность %s" % [
			cost, _number(preview["range"])]
		mode_label.add_theme_color_override("font_color", UiTheme.GOOD)
		return
	var reason: String = main.battle_input.reason_text(result)
	# Причины с заглавной буквы — готовая фраза.
	if result["reason"] != "water":
		reason = "Нельзя: %s" % reason
	mode_label.text = "%s · цена %d" % [reason, cost]
	mode_label.add_theme_color_override("font_color", Color("ff8a78"))


func _number(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0").replace(".", ",")


func _fill_card(tower: RefCounted) -> void:
	var sim: RefCounted = main.sim
	var family: Dictionary = main.balance["towers"][tower.type]
	var now: Dictionary = sim.tower_stats(tower)
	var cost: int = sim.next_cost(tower)
	# Обычное улучшение; выбор ветки показывает своя панель.
	var next: Dictionary = family["levels"][tower.level] if cost >= 0 and tower.level < 4 else {}
	var title: String = "%s · уровень %s" % [SHORT_NAMES[tower.type], ROMAN[tower.level - 1]]
	if tower.branch != "":
		title += " «%s»" % now["name"]
	card_title.text = title
	card_icon.show_tower(tower.type, tower.level, tower.branch)
	card_chevrons.show_level(tower.level)
	card_stats.text = _stats_grid(tower, now, next)

	upgrade_button.visible = not (tower.level == 4 and cost >= 0)
	upgrade_button.disabled = cost < 0 or cost > int(sim.gold)
	if cost < 0:
		upgrade_button.text = "Макс. уровень"
	elif cost > int(sim.gold):
		upgrade_button.text = "Не хватает %d" % (cost - int(sim.gold))
	else:
		upgrade_button.text = "Улучшить · %d" % cost

	var linked: bool = sim.hero.alive and sim.link_target_id == tower.id
	link_button.disabled = not sim.hero.alive
	link_button.text = "Разорвать связь" if linked else "Связать"
	if not sim.hero.alive:
		card_status.text = "Страж пал"
	elif linked:
		card_status.text = "Связь активна" if sim.link_active else "Идёт к башне"
	else:
		card_status.text = ""
	card_status.visible = card_status.text != ""


# «Урон 9 → 13»: новое значение только там, где улучшение его меняет.
func _stat(title: String, now: Dictionary, next: Dictionary, key: String) -> String:
	var text: String = "%s %s" % [title, _number(now[key])]
	if not next.is_empty() and next[key] != now[key]:
		text += " → %s" % _number(next[key])
	return text


# Две строки по три колонки.
func _stats_grid(tower: RefCounted, now: Dictionary, next: Dictionary) -> String:
	var health: String = "HP %d/%d" % [ceili(tower.hp), int(tower.max_hp)]
	if not next.is_empty():
		health += " → %d" % int(next["hp"])
	var second: Array[String] = [health]
	if now.has("radius"):
		second.append(_stat("Радиус", now, next, "radius"))
	return "%s\n%s" % ["\t".join(PackedStringArray([_stat("Урон", now, next, "damage"),
		_stat("Дальность", now, next, "range"), _stat("Выстр./с", now, next, "rate")])),
		"\t".join(PackedStringArray(second))]


func _fill_branches(tower: RefCounted) -> void:
	_make_branches(tower.type)
	var now: Dictionary = main.sim.tower_stats(tower)
	var rows: Dictionary = main.balance["towers"][tower.type]["branches"]
	for branch: String in branch_buttons:
		var row: Dictionary = rows[branch]
		var button: Button = branch_buttons[branch]
		var missing: int = int(row["cost"]) - int(main.sim.gold)
		var head: String = "%s · %d" % [row["name"], row["cost"]]
		if missing > 0:
			head += " · не хватает %d" % missing
		var after: String = "Урон %s · даль %s · темп %s" % [_number(row["damage"]),
			_number(row["range"]), _number(row["rate"])]
		var before: String = "Было %s · %s · %s" % [_number(now["damage"]), _number(now["range"]),
			_number(now["rate"])]
		if now.has("radius"):
			after += " · радиус %s" % _number(row["radius"])
			before += " · %s" % _number(now["radius"])
		button.text = "%s\n%s\n%s\n%s" % [head, row["note"], after, before]
		button.disabled = missing > 0
