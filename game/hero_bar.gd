# Слева внизу строка на героя: портрет (выбор, здоровье, гибель, угроза) и его способности.
# Страж — в нижней строке: у него больше всего кнопок, а внизу больше свободного места.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")
# Статические функции рисования для вложенных кнопок.
const Painter = preload("res://game/hero_bar.gd")

const NAMES: Dictionary = {"taunt": "Вызов", "shield": "Щит", "smoke": "Дым", "volley": "Залп",
	"repair": "Ремонт"}
const PORTRAIT_SIZE := Vector2(72.0, 72.0)
const ABILITY_SIZE := Vector2(64.0, 72.0)
const GAP: int = 6
const CAPTION_SIZE: int = 15
const HINT_TIME: float = 1.6
const FLASH_TIME: float = 0.3
# Ниже этой доли здоровья портрет мигает красным.
const DANGER_SHARE: float = 0.3


class PortraitButton extends Button:
	var type: String
	var share: float = 1.0
	var selected: bool = false
	var dead: bool = false
	# Сила красной подсветки 0…1.
	var alarm: float = 0.0

	func show_state(p_share: float, p_selected: bool, p_dead: bool, p_alarm: float) -> void:
		if share != p_share or selected != p_selected or dead != p_dead or alarm != p_alarm:
			share = p_share
			selected = p_selected
			dead = p_dead
			alarm = p_alarm
			queue_redraw()

	func _draw() -> void:
		var full := Rect2(Vector2.ZERO, size)
		draw_style_box(UiTheme.box(Color("23232e"), UiTheme.PANEL_EDGE, 2, 0.0), full)
		Painter.portrait(self, type, Rect2(4, 3, size.x - 8, size.y - 16))
		var line := Rect2(6, size.y - 11, size.x - 12, 6)
		draw_rect(line.grow(1.0), Color(0.04, 0.04, 0.06))
		var color: Color = Color("6fc1ff") if share >= DANGER_SHARE else UiTheme.DANGER
		draw_rect(Rect2(line.position, Vector2(line.size.x * clampf(share, 0.0, 1.0), 6)), color)
		if dead:
			draw_rect(full.grow(-2.0), Color(0.35, 0.35, 0.38, 0.75))
			for ends: Array in [[Vector2(16, 14), Vector2(56, 54)], [Vector2(56, 14), Vector2(16, 54)]]:
				draw_line(ends[0], ends[1], Color("141218"), 9.0, true)
				draw_line(ends[0], ends[1], Color("d8d4cc"), 4.0, true)
		elif alarm > 0.0:
			draw_rect(full.grow(-2.0), Color(0.9, 0.15, 0.1, 0.35 * alarm))
			draw_rect(full.grow(-2.0), Color(1.0, 0.25, 0.2, alarm), false, 4.0)
		if selected:
			draw_rect(full.grow(1.0), Color("ffe08a"), false, 4.0)


# Значок способности, подпись, заливка восстановления и секунды.
class AbilityButton extends Button:
	var ability: String
	var caption: Label
	# Доля готовности 0…1.
	var share: float = 1.0
	var active: bool = false
	# Секунды действия или восстановления; 0 — готова.
	var seconds: int = 0

	func _init(p_ability: String) -> void:
		ability = p_ability
		custom_minimum_size = ABILITY_SIZE
		focus_mode = Control.FOCUS_NONE
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var fill: Color = Color("3a3a40") if state == "disabled" else Color("7a4f22")
			var edge: Color = UiTheme.PANEL_EDGE if state == "disabled" else UiTheme.ACCENT
			add_theme_stylebox_override(state, UiTheme.box(fill, edge, 2, 0.0))
		caption = UiTheme.label(NAMES[ability], CAPTION_SIZE)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.position = Vector2(0, 49)
		caption.size = Vector2(ABILITY_SIZE.x, 20)
		add_child(caption)

	func show_state(p_share: float, p_active: bool, p_seconds: int, p_disabled: bool) -> void:
		if share == p_share and active == p_active and seconds == p_seconds \
				and disabled == p_disabled:
			return
		share = p_share
		seconds = p_seconds
		disabled = p_disabled
		if active != p_active:
			active = p_active
			# Действующая способность — яркая, хотя повторно нажать нельзя.
			if active:
				add_theme_stylebox_override("disabled",
					UiTheme.box(Color("8d6a24"), Color("ffe08a"), 4, 0.0))
			else:
				add_theme_stylebox_override("disabled",
					UiTheme.box(Color("3a3a40"), UiTheme.PANEL_EDGE, 2, 0.0))
		caption.add_theme_color_override("font_color",
			UiTheme.TEXT if active or not disabled else UiTheme.TEXT_DIM)
		queue_redraw()

	func _draw() -> void:
		if share < 1.0:
			draw_rect(Rect2(3, 3, (size.x - 6) * share, size.y - 6), Color(0.45, 0.75, 1.0, 0.2))
			draw_rect(Rect2(5, size.y - 6, (size.x - 10) * share, 3), Color("6fc1ff"))
		Painter.ability_icon(self, ability, Vector2(size.x * 0.5, 27.0),
			Color(1, 1, 1, 0.3) if seconds > 0 or disabled else Color.WHITE)
		if seconds > 0:
			var font: Font = ThemeDB.fallback_font
			draw_string_outline(font, Vector2(0, 36), str(seconds), HORIZONTAL_ALIGNMENT_CENTER,
				size.x, 26, 6, Color("141218"))
			draw_string(font, Vector2(0, 36), str(seconds), HORIZONTAL_ALIGNMENT_CENTER, size.x, 26,
				Color("ffe08a") if active else UiTheme.TEXT)


var main: Node
var column: VBoxContainer
# id героя → портрет; имя способности → кнопка.
var portraits: Dictionary = {}
var buttons: Dictionary = {}
var hint: PanelContainer
var hint_label: Label
var _hint_left: float = 0.0
var _flash: Dictionary = {}
var _clock: float = 0.0


# Портрет героя в рамке rect. Пока фигура из простых форм; позже здесь будет текстура.
static func portrait(canvas: CanvasItem, type: String, rect: Rect2) -> void:
	var scale_value: float = rect.size.y / 70.0
	canvas.draw_set_transform(Vector2(rect.get_center().x - 2.0, rect.end.y - 2.0), 0.0,
		Vector2.ONE * scale_value)
	UnitsView.draw_figure(canvas, "hero" if type == "guardian" else type)
	canvas.draw_set_transform(Vector2.ZERO)


# Значок-заглушка способности около точки at.
static func ability_icon(c: CanvasItem, ability: String, at: Vector2, tint: Color) -> void:
	var light: Color = Color("f2e9d8") * tint
	var gold: Color = Color("e8c14d") * tint
	match ability:
		"taunt":
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(-14, -5), at + Vector2(12, -15),
				at + Vector2(12, 15), at + Vector2(-14, 5)]), gold)
			c.draw_line(at + Vector2(-10, 4), at + Vector2(-7, 15), light, 4.0, true)
		"shield":
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(-13, -15), at + Vector2(13, -15),
				at + Vector2(11, 3), at + Vector2(0, 16), at + Vector2(-11, 3)]), light)
			c.draw_line(at + Vector2(0, -11), at + Vector2(0, 11), gold, 4.0)
		"smoke":
			for puff: Vector3 in [Vector3(-9, 4, 9), Vector3(4, -4, 11), Vector3(9, 7, 8)]:
				c.draw_circle(at + Vector2(puff.x, puff.y), puff.z, light)
		"volley":
			for x: float in [-10.0, 0.0, 10.0]:
				c.draw_line(at + Vector2(x - 4, 14), at + Vector2(x + 3, -9), gold, 3.0, true)
				c.draw_colored_polygon(PackedVector2Array([at + Vector2(x + 5, -16),
					at + Vector2(x - 2, -9), at + Vector2(x + 7, -6)]), light)
		"repair":
			c.draw_line(at + Vector2(-9, 14), at + Vector2(5, -5), gold, 6.0, true)
			c.draw_line(at + Vector2(-4, -15), at + Vector2(14, -1), light, 11.0, true)


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation", GAP)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	hint = PanelContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_label = UiTheme.label("", UiTheme.FONT_SMALL)
	hint.add_child(hint_label)
	add_child(hint)
	hint.hide()
	main.battle_restarted.connect(_rebuild)
	main.sim_event.connect(func(event: Dictionary) -> void:
		if event["type"] == "hero_hit":
			_flash[event["hero_id"]] = FLASH_TIME)


func _rebuild() -> void:
	for child in column.get_children():
		column.remove_child(child)
		child.queue_free()
	portraits.clear()
	buttons.clear()
	_flash.clear()
	_hint_left = 0.0
	hint.hide()
	var rows: Array[HBoxContainer] = []
	for hero: RefCounted in main.sim.heroes:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", GAP)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(row)
		column.move_child(row, 0)
		rows.append(row)
		var face := PortraitButton.new()
		face.type = hero.type
		face.custom_minimum_size = PORTRAIT_SIZE
		face.focus_mode = Control.FOCUS_NONE
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			face.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		face.pressed.connect(main.battle_input.select_hero.bind(hero.id))
		row.add_child(face)
		portraits[hero.id] = face
	for name: String in main.sim.abilities:
		var button := AbilityButton.new(name)
		button.pressed.connect(_use.bind(name))
		rows[main.sim.abilities[name]["hero"]].add_child(button)
		buttons[name] = button


func _use(name: String) -> void:
	var result: Dictionary = main.sim.use_ability(name)
	if result["ok"]:
		_hint_left = 0.0
		return
	hint_label.text = main.battle_input.reason_text(result, main.sim.abilities[name]["hero"])
	if result["reason"] == "no_target" and name == "repair":
		hint_label.text = "Нечего чинить рядом"
	hint.reset_size()
	_hint_left = HINT_TIME


# Правый край строк: панели внизу не должны заезжать под них.
func right_edge() -> float:
	return column.position.x + column.get_combined_minimum_size().x


func _process(delta: float) -> void:
	if main == null or main.sim == null:
		return
	var sim: RefCounted = main.sim
	visible = sim.phase != "finished"
	if not visible:
		return
	if not sim.paused:
		_clock += delta
		_hint_left = maxf(0.0, _hint_left - delta)
		for id: int in _flash.keys():
			_flash[id] -= delta
			if _flash[id] <= 0.0:
				_flash.erase(id)
	for id: int in portraits:
		var hero: RefCounted = sim.heroes[id]
		var share: float = hero.hp / hero.max_hp
		var alarm: float = 1.0 if _flash.has(id) else 0.0
		if hero.alive and share < DANGER_SHARE:
			alarm = maxf(alarm, 0.25 + 0.75 * absf(sin(_clock * 6.0)))
		portraits[id].show_state(share, hero.alive and main.ui_state["selected_hero_id"] == id,
			not hero.alive, alarm)
	for name: String in buttons:
		_fill(buttons[name], name)
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	var bottom: float = view.y - maxf(UiTheme.BOTTOM_BAR, margins["bottom"] + 80.0) - 8.0
	column.size = column.get_combined_minimum_size()
	column.position = Vector2(margins["left"], bottom - column.size.y)
	hint.visible = _hint_left > 0.0
	hint.position = column.position - Vector2(0.0, hint.size.y + 8.0)


func _fill(button: AbilityButton, name: String) -> void:
	var state: Dictionary = main.sim.abilities[name]
	var alive: bool = main.sim.heroes[state["hero"]].alive
	var left: float = state["left"]
	var cooldown: float = state["cooldown"]
	var total: float = main.balance["abilities"][name]["cooldown"]
	var seconds: int = 0
	if alive:
		seconds = ceili(left) if left > 0.0 else ceili(cooldown)
	button.show_state(1.0 - cooldown / total if alive else 1.0, alive and left > 0.0, seconds,
		not alive or cooldown > 0.0)
