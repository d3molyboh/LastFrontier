# Слева внизу строка на героя: портрет (выбор, здоровье, гибель, угроза) и его способности.
# Страж — в нижней строке: у него больше всего кнопок, а внизу больше свободного места.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")
# Статические функции рисования для вложенных кнопок.
const Painter = preload("res://game/hero_bar.gd")

const NAMES: Dictionary = {"taunt": "Вызов", "shield": "Щит", "smoke": "Дым", "volley": "Залп",
	"repair": "Ремонт"}
const PORTRAIT_SIZE := Vector2(80.0, 80.0)
const ABILITY_SIZE := Vector2(76.0, 80.0)
const GAP: int = 10
const ROW_GAP: int = 10
const CAPTION_SIZE: int = 20
const HINT_TIME: float = 1.6
const FLASH_TIME: float = 0.3
# Ниже этой доли здоровья портрет мигает красным.
const DANGER_SHARE: float = 0.3


# Круглый портрет: дуга и число здоровья, рамка выбранного, павший — серый.
class PortraitButton extends Button:
	# Дуга здоровья: снизу разрыв под число.
	const ARC_FROM: float = PI * 0.75
	const ARC_SWEEP: float = PI * 1.5
	var type: String
	var share: float = 1.0
	var selected: bool = false
	var dead: bool = false
	# Сила красной подсветки 0…1.
	var alarm: float = 0.0
	var value: String = ""
	var regen: String = ""
	# Ждёт точку: пульсирующее кольцо. Приказ принят: короткая вспышка 0…1.
	var armed: float = 0.0
	var flash: float = 0.0

	func show_order(p_armed: float, p_flash: float) -> void:
		if armed != p_armed or flash != p_flash:
			armed = p_armed
			flash = p_flash
			queue_redraw()

	func show_state(p_share: float, p_selected: bool, p_dead: bool, p_alarm: float) -> void:
		if share != p_share or selected != p_selected or dead != p_dead or alarm != p_alarm:
			share = p_share
			selected = p_selected
			dead = p_dead
			alarm = p_alarm
			queue_redraw()

	func show_numbers(p_value: String, p_regen: String) -> void:
		if value != p_value or regen != p_regen:
			value = p_value
			regen = p_regen
			queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var radius: float = size.x * 0.5 - 2.0
		draw_circle(c, radius, Color("17181d"), true, -1.0, true)
		draw_circle(c, radius - 7.0, Color("5b6b86") if not dead else Color("44454c"), true, -1.0, true)
		Painter.portrait(self, type, Rect2(c - Vector2.ONE * (radius - 7.0),
			Vector2.ONE * (radius - 7.0) * 2.0), Color(0.45, 0.45, 0.48) if dead else Color.WHITE)
		if dead:
			draw_circle(c, radius - 7.0, Color(0.32, 0.32, 0.35, 0.6), true, -1.0, true)
			for ends: Array in [[Vector2(-15, -17), Vector2(15, 11)], [Vector2(15, -17), Vector2(-15, 11)]]:
				draw_line(c + ends[0], c + ends[1], Color("141218"), 8.0, true)
				draw_line(c + ends[0], c + ends[1], Color("d8d4cc"), 4.0, true)
		elif alarm > 0.0:
			draw_circle(c, radius - 7.0, Color(0.9, 0.15, 0.1, 0.4 * alarm), true, -1.0, true)
		draw_arc(c, radius - 3.5, ARC_FROM, ARC_FROM + ARC_SWEEP, 40, Color("07070a"), 6.0, true)
		var color: Color = UiTheme.HP_BLUE if share >= DANGER_SHARE else UiTheme.DANGER
		if share > 0.0 and not dead:
			draw_arc(c, radius - 3.5, ARC_FROM, ARC_FROM + ARC_SWEEP * clampf(share, 0.0, 1.0), 40,
				color, 4.5, true)
		var ring: Color = Color("ffe08a") if selected else Color("9a7438")
		if alarm > 0.0 and not dead:
			ring = ring.lerp(Color("ff4a3a"), alarm)
		draw_arc(c, radius + 0.5, 0.0, TAU, 48, ring, 6.0 if selected else 2.0, true)
		if armed > 0.0:
			draw_arc(c, radius + 4.0 + 2.0 * armed, 0.0, TAU, 48, Color(1, 1, 1, 0.9), 3.0, true)
		if flash > 0.0:
			draw_circle(c, radius, Color(1.0, 0.95, 0.7, 0.55 * flash), true, -1.0, true)
		_text(value, size.y - 2.0, UiTheme.TEXT, true)
		if regen != "":
			_text(regen, 19.0, UiTheme.GOOD, false)

	func _text(text: String, baseline: float, color: Color, plate: bool) -> void:
		if text == "":
			return
		var font: Font = UiTheme.FONT_BOLD
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var at := Vector2((size.x - width) * 0.5, baseline)
		if plate:
			draw_style_box(UiTheme.box(Color(0.05, 0.05, 0.07, 0.92), Color("9a7438"), 1, 0.0),
				Rect2(at.x - 5.0, baseline - 20.0, width + 10.0, 24.0))
		else:
			draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color("0d130a"))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, color)


# Значок способности, подпись, круговая заливка восстановления и секунды.
class AbilityButton extends Button:
	const ICON_AT := Vector2(38.0, 30.0)
	const ICON_RADIUS: float = 22.0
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
		for state: String in ["normal", "hover"]:
			add_theme_stylebox_override(state, UiTheme.skin("button", 0.0, 20.0))
		add_theme_stylebox_override("pressed", UiTheme.skin("button_pressed", 0.0, 20.0))
		add_theme_stylebox_override("disabled", UiTheme.skin("button_disabled", 0.0, 20.0))
		UiTheme.add_press_feel(self)
		caption = UiTheme.label(NAMES[ability], CAPTION_SIZE)
		caption.add_theme_font_override("font", UiTheme.FONT_BOLD)
		caption.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.02, 0.85))
		caption.add_theme_constant_override("outline_size", 4)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.position = Vector2(0, 52)
		caption.size = Vector2(ABILITY_SIZE.x, 24)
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
			add_theme_stylebox_override("disabled",
				UiTheme.skin("button_primary" if active else "button_disabled", 0.0, 20.0))
		caption.add_theme_color_override("font_color",
			UiTheme.TEXT if active or not disabled else UiTheme.TEXT_DIM)
		queue_redraw()

	func _draw() -> void:
		draw_circle(ICON_AT, ICON_RADIUS, Color(0.06, 0.06, 0.08, 0.6), true, -1.0, true)
		Painter.ability_icon(self, ability, ICON_AT,
			Color(1, 1, 1, 0.45) if seconds > 0 or disabled else Color.WHITE)
		# Оставшееся восстановление — тёмный сектор по часовой стрелке.
		var shade := Color(0.02, 0.03, 0.06, 0.68)
		if share <= 0.005:
			draw_circle(ICON_AT, ICON_RADIUS, shade, true, -1.0, true)
		elif share < 0.99:
			var points := PackedVector2Array([ICON_AT])
			for i in range(33):
				var angle: float = -PI / 2.0 + TAU * (share + (1.0 - share) * i / 32.0)
				points.append(ICON_AT + Vector2.from_angle(angle) * ICON_RADIUS)
			draw_colored_polygon(points, shade)
		if share < 1.0:
			draw_arc(ICON_AT, ICON_RADIUS, -PI / 2.0, -PI / 2.0 + TAU * share, 40, UiTheme.HP_BLUE,
				3.0, true)
		if active:
			draw_arc(ICON_AT, ICON_RADIUS + 1.0, 0.0, TAU, 40, Color("ffe08a"), 3.0, true)
		if seconds > 0:
			var font: Font = UiTheme.FONT_BOLD
			draw_string_outline(font, Vector2(0, ICON_AT.y + 10.0), str(seconds),
				HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, 7, Color("141218"))
			draw_string(font, Vector2(0, ICON_AT.y + 10.0), str(seconds), HORIZONTAL_ALIGNMENT_CENTER,
				size.x, 28, Color("ffe08a") if active else UiTheme.TEXT)


var main: Node
var column: VBoxContainer
# id героя → портрет; имя способности → кнопка.
var portraits: Dictionary = {}
var buttons: Dictionary = {}
var hint: PanelContainer
var hint_label: Label
var _hint_left: float = 0.0
var _hint_row: Control
var _flash: Dictionary = {}
# id героя → остаток вспышки принятого приказа.
var _ordered: Dictionary = {}
var _clock: float = 0.0


# Портрет героя в круге, вписанном в rect: значок portrait_<тип> или прежняя фигура.
static func portrait(canvas: CanvasItem, type: String, rect: Rect2,
		tint: Color = Color.WHITE) -> void:
	var texture: Texture2D = UiTheme.icon("portrait_" + type)
	if texture != null:
		var points := PackedVector2Array()
		var uvs := PackedVector2Array()
		for i in range(32):
			var direction: Vector2 = Vector2.from_angle(TAU * i / 32.0)
			points.append(rect.get_center() + direction * rect.size.x * 0.5)
			uvs.append(Vector2(0.5, 0.5) + direction * 0.5)
		canvas.draw_colored_polygon(points, tint, uvs, texture)
		return
	var scale_value: float = rect.size.y / 74.0
	canvas.draw_set_transform(Vector2(rect.get_center().x - 2.0, rect.end.y - 6.0), 0.0,
		Vector2.ONE * scale_value)
	UnitsView.draw_figure(canvas, "hero" if type == "guardian" else type)
	canvas.draw_set_transform(Vector2.ZERO)


# Значок способности около точки at: ability_<имя> или простой рисунок.
static func ability_icon(c: CanvasItem, ability: String, at: Vector2, tint: Color) -> void:
	if UiTheme.draw_icon(c, "ability_" + ability, Rect2(at - Vector2(21, 21), Vector2(42, 42)), tint):
		return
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
	column.add_theme_constant_override("separation", ROW_GAP)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	hint = PanelContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_label = UiTheme.label("", CAPTION_SIZE)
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
	_ordered.clear()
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
		# Тап и перетаскивание от портрета разбирает battle_input: нажатие идёт мимо кнопки.
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	var reason: String = main.battle_input.reason_text(result, main.sim.abilities[name]["hero"])
	hint_label.text = reason.left(1).to_upper() + reason.substr(1)
	_hint_row = buttons[name].get_parent()
	if result["reason"] == "no_target" and name == "repair":
		hint_label.text = "Нечего чинить рядом"
	hint.reset_size()
	_hint_left = HINT_TIME


# id героя, чей портрет под точкой экрана, или -1.
func portrait_at(pos: Vector2) -> int:
	if not is_visible_in_tree():
		return -1
	for id: int in portraits:
		if portraits[id].get_global_rect().has_point(pos):
			return id
	return -1


# Приказ принят: портрет коротко вспыхивает.
func flash_order(hero_id: int) -> void:
	_ordered[hero_id] = FLASH_TIME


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
		for id: int in _ordered.keys():
			_ordered[id] -= delta
			if _ordered[id] <= 0.0:
				_ordered.erase(id)
	for id: int in portraits:
		var hero: RefCounted = sim.heroes[id]
		var share: float = hero.hp / hero.max_hp
		var alarm: float = 1.0 if _flash.has(id) else 0.0
		if hero.alive and share < DANGER_SHARE:
			alarm = maxf(alarm, 0.25 + 0.75 * absf(sin(_clock * 6.0)))
		portraits[id].show_state(share, hero.alive and main.ui_state["selected_hero_id"] == id,
			not hero.alive, alarm)
		var waiting: bool = main.ui_state["armed"] and main.ui_state["selected_hero_id"] == id
		portraits[id].show_order(0.5 + 0.5 * sin(_clock * 7.0) if waiting else 0.0,
			_ordered.get(id, 0.0) / FLASH_TIME)
		var healing: bool = hero.alive and hero.regen_active and sim.phase != "finished"
		portraits[id].show_numbers("%d/%d" % [ceili(hero.hp), int(hero.max_hp)] if hero.alive
			else "пал", "+%s/с" % String.num(hero.regen, 2).replace(".", ",") if healing else "")
	for name: String in buttons:
		_fill(buttons[name], name)
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var view: Vector2 = get_viewport_rect().size
	var bottom: float = view.y - margins["bottom"]
	column.size = column.get_combined_minimum_size()
	column.position = Vector2(margins["left"], bottom - column.size.y)
	hint.visible = _hint_left > 0.0
	# Причина отказа — сбоку от строки нажатой кнопки.
	if hint.visible:
		var row: Rect2 = _hint_row.get_global_rect()
		hint.position = Vector2(row.end.x + 10.0, row.get_center().y - hint.size.y * 0.5)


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
