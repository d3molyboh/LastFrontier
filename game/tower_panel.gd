# Нижняя полоса: карточка постройки, режим постройки и карточка башни.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")

const ROMAN: Array[String] = ["I", "II"]


# Значок арбалета на кнопке постройки.
class CrossbowIcon extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		draw_line(c + Vector2(-12, 12), c + Vector2(10, -10), Color("c08a55"), 6.0, true)
		draw_polyline(PackedVector2Array([c + Vector2(-6, -14), c + Vector2(8, -8), c + Vector2(14, 6)]),
			Color("f2e9d8"), 4.0, true)
		draw_line(c + Vector2(-6, -14), c + Vector2(14, 6), Color("b9b2a6"), 1.5, true)


var main: Node
var build_bar: PanelContainer
var build_button: Button
var mode_bar: PanelContainer
var mode_label: Label
var confirm_button: Button
var cancel_button: Button
var card: PanelContainer
var card_title: Label
var card_stats: Label
var card_status: Label
var upgrade_button: Button
var link_button: Button
var close_button: Button


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_build_bar()
	_build_mode_bar()
	_build_card()
	_refresh()


func _bar() -> Array:
	var panel := PanelContainer.new()
	var style: StyleBoxFlat = UiTheme.box(UiTheme.PANEL, UiTheme.PANEL_EDGE, 2, 6.0)
	style.content_margin_left = 14.0
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	return [panel, row]


func _column(row: HBoxContainer) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	return column


func _build_build_bar() -> void:
	var parts: Array = _bar()
	build_bar = parts[0]
	build_button = UiTheme.button("", 240)
	build_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	build_button.pressed.connect(func() -> void: main.battle_input.enter_build_mode())
	var icon := CrossbowIcon.new()
	icon.position = Vector2(12, 10)
	icon.size = Vector2(36, 36)
	build_button.add_child(icon)
	parts[1].add_child(build_button)


func _build_mode_bar() -> void:
	var parts: Array = _bar()
	mode_bar = parts[0]
	var row: HBoxContainer = parts[1]
	mode_label = UiTheme.label()
	mode_label.custom_minimum_size.x = 420
	mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(mode_label)
	confirm_button = UiTheme.button("Построить", 200)
	confirm_button.pressed.connect(func() -> void: main.battle_input.confirm_build())
	row.add_child(confirm_button)
	cancel_button = UiTheme.button("Отмена", 160)
	cancel_button.pressed.connect(func() -> void: main.battle_input.cancel_build())
	row.add_child(cancel_button)


func _build_card() -> void:
	var parts: Array = _bar()
	card = parts[0]
	var row: HBoxContainer = parts[1]
	var info: VBoxContainer = _column(row)
	card_title = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.ACCENT)
	info.add_child(card_title)
	card_stats = UiTheme.label("", UiTheme.FONT_SMALL)
	info.add_child(card_stats)
	card_status = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.TEXT_DIM)
	card_status.custom_minimum_size.x = 140
	card_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	card_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(card_status)
	link_button = UiTheme.button("Связать", 200)
	link_button.pressed.connect(_on_link)
	row.add_child(link_button)
	upgrade_button = UiTheme.button("Улучшить", 190)
	upgrade_button.pressed.connect(func() -> void:
		main.sim.upgrade(main.ui_state["selected_tower_id"])
		_refresh())
	row.add_child(upgrade_button)
	close_button = UiTheme.button("✕", 56)
	close_button.pressed.connect(func() -> void: main.battle_input.close_card())
	row.add_child(close_button)


func _on_link() -> void:
	var id: int = main.ui_state["selected_tower_id"]
	if main.sim.link_target_id == id:
		main.sim.unlink()
	else:
		main.sim.link(id)
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _selected() -> RefCounted:
	for tower: RefCounted in main.sim.towers:
		if tower.id == main.ui_state["selected_tower_id"]:
			return tower
	return null


func _refresh() -> void:
	if main == null or main.sim == null:
		return
	var alive: bool = main.sim.phase != "finished"
	var building: bool = main.battle_input.build_mode
	var tower: RefCounted = _selected()
	build_bar.visible = alive and not building and tower == null
	mode_bar.visible = alive and building
	card.visible = alive and not building and tower != null
	if build_bar.visible:
		_fill_build()
	if mode_bar.visible:
		_fill_mode()
	if card.visible:
		_fill_card(tower)
	_place()


# Всё помещается в нижнюю полосу под полем.
func _place() -> void:
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	var top: float = view.y - maxf(UiTheme.BOTTOM_BAR, margins["bottom"] + 80.0)
	var width: float = view.x - margins["left"] - margins["right"]
	for panel: PanelContainer in [build_bar, mode_bar, card]:
		var wanted := Vector2(width if panel == card else 0.0, 0.0)
		panel.size = wanted.max(panel.get_combined_minimum_size())
		panel.position = Vector2(margins["left"], top + (view.y - margins["bottom"] - top - panel.size.y) * 0.5)


func _fill_build() -> void:
	var cost: int = int(main.balance["towers"]["crossbow"]["levels"][0]["cost"])
	var missing: int = cost - int(main.sim.gold)
	var text: String = "Арбалет · %d" % cost
	if missing > 0:
		text += " · не хватает %d" % missing
	build_button.text = text
	# Кнопка остаётся нажимаемой, но выглядит неактивной.
	build_button.modulate = Color(0.68, 0.68, 0.72) if missing > 0 else Color.WHITE
	build_button.custom_minimum_size.x = 370 if missing > 0 else 240


func _fill_mode() -> void:
	var preview: Dictionary = main.ui_state["build_preview"]
	confirm_button.visible = main.battle_input.preview_from_touch and not preview.is_empty()
	if preview.is_empty():
		mode_label.text = "Выберите клетку"
		mode_label.add_theme_color_override("font_color", UiTheme.TEXT)
		return
	var result: Dictionary = main.sim.can_build(preview["cell"])
	var cost: int = int(main.balance["towers"]["crossbow"]["levels"][0]["cost"])
	confirm_button.disabled = not result["ok"]
	if result["ok"]:
		mode_label.text = "Можно строить · цена %d · дальность %s" % [cost, _number(preview["range"])]
		mode_label.add_theme_color_override("font_color", UiTheme.GOOD)
	else:
		mode_label.text = "Нельзя: %s · цена %d" % [main.battle_input.reason_text(result), cost]
		mode_label.add_theme_color_override("font_color", Color("ff8a78"))


func _number(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0").replace(".", ",")


func _stat(title: String, now: Dictionary, next: Dictionary, key: String) -> String:
	var text: String = "%s %s" % [title, _number(now[key])]
	if not next.is_empty():
		text += " → %s" % _number(next[key])
	return text


func _fill_card(tower: RefCounted) -> void:
	var sim: RefCounted = main.sim
	var levels: Array = main.balance["towers"]["crossbow"]["levels"]
	var now: Dictionary = levels[tower.level - 1]
	var max_level: int = main.sim.mission["max_level"]
	var next: Dictionary = levels[tower.level] if tower.level < max_level else {}
	card_title.text = "Арбалет · уровень %s" % ROMAN[tower.level - 1]
	if not next.is_empty():
		card_title.text += " → %s · цена %d" % [ROMAN[tower.level], next["cost"]]
	card_stats.text = "%s · %s · %s" % [_stat("Урон", now, next, "damage"),
		_stat("Дальность", now, next, "range"), _stat("Выстр./с", now, next, "rate")]

	var check: Dictionary = sim.can_upgrade(tower.id)
	upgrade_button.disabled = not check["ok"]
	if next.is_empty():
		upgrade_button.text = "Макс. уровень"
	elif check["reason"] == "no_gold":
		upgrade_button.text = "Не хватает %d" % check["missing"]
	else:
		upgrade_button.text = "Улучшить · %d" % next["cost"]

	var linked: bool = sim.hero.alive and sim.link_target_id == tower.id
	link_button.disabled = not sim.hero.alive
	link_button.text = "Разорвать связь" if linked else "Связать"
	if not sim.hero.alive:
		card_status.text = "Страж пал"
	elif linked:
		card_status.text = "Связь активна" if sim.link_active else "Идёт к башне"
	else:
		card_status.text = ""
