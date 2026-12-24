# Верхняя панель, следующая волна, предупреждения и старт волны.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")
const BattleSim = preload("res://sim/battle_sim.gd")

const WAVE_WIDTH: float = 276.0
const NOTICE_TIME: float = 3.0
const DEAD_TIME: float = 4.0
const TEXT_SIZE: int = 20
const VALUE_SIZE: int = 24
const BUTTON_HEIGHT: float = 72.0
const MOVE_HINT := "Потяните героя, чтобы отправить его"
const BUILD_HINT := "Нажмите на траву, чтобы построить"


class Icon extends Control:
	const ICON_NAMES: Dictionary = {"gate": "res_gate", "gold": "res_gold", "wave": "res_wave",
		"level": "res_xp"}
	var kind: String

	func _init(p_kind: String, p_size: Vector2 = Vector2(32, 36)) -> void:
		kind = p_kind
		custom_minimum_size = p_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		if UiTheme.draw_icon(self, ICON_NAMES.get(kind, "unit_" + kind), Rect2(Vector2.ZERO, size)):
			return
		match kind:
			"wave":
				draw_line(c + Vector2(-9, -14), c + Vector2(-9, 15), Color("c08a55"), 3.0)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -13), c + Vector2(13, -8),
					c + Vector2(-8, -1)]), Color("e2604d"))
			"level":
				var star := PackedVector2Array()
				for i in range(10):
					var radius: float = 13.0 if i % 2 == 0 else 6.0
					star.append(c + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * radius)
				draw_colored_polygon(star, Color("93cf70"))
			"gate":
				draw_rect(Rect2(c + Vector2(-13, -10), Vector2(26, 24)), Color("8d93a3"))
				draw_circle(c + Vector2(0, -2), 8.0, Color("1c1a1f"))
				draw_rect(Rect2(c + Vector2(-8, -2), Vector2(16, 16)), Color("1c1a1f"))
				for x: float in [-4.0, 0.0, 4.0]:
					draw_line(c + Vector2(x, -8), c + Vector2(x, 14), Color("b7bfcc"), 1.5)
				for x: float in [-13.0, -3.0, 7.0]:
					draw_rect(Rect2(c + Vector2(x, -15), Vector2(6, 6)), Color("8d93a3"))
			"gold":
				draw_circle(c, 11.0, Color("a87f22"))
				draw_circle(c, 8.0, Color("e8c14d"))
				draw_line(c + Vector2(0, -5), c + Vector2(0, 5), Color("a87f22"), 2.5)
			"warning":
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(15, 12),
					c + Vector2(-15, 12)]), Color("ffd04a"))
				draw_line(c + Vector2(0, -5), c + Vector2(0, 4), Color("1c1a1f"), 3.5)
				draw_circle(c + Vector2(0, 8.5), 2.2, Color("1c1a1f"))
			_:
				draw_set_transform(Vector2(c.x - 3.0, size.y - 2.0), 0.0, Vector2.ONE * (size.y / 70.0))
				UnitsView.draw_figure(self, kind)


# Глифа «▶» в шрифте нет: значки скорости рисуются, число пишется текстом.
class SpeedButton extends Button:
	var arrows: int = 1

	func show_speed(speed: float) -> void:
		var value: String = str(int(speed)) if speed == floorf(speed) \
			else String.num(speed, 2).replace(".", ",")
		var label: String = "×" + value
		var count: int = 2 if speed > 1.0 else 1
		if text != label or arrows != count:
			text = label
			arrows = count
			queue_redraw()

	func _draw() -> void:
		var color: Color = UiTheme.TEXT_DIM if disabled else UiTheme.TEXT
		var mid: float = size.y * 0.5
		var x: float = 16.0 if arrows == 2 else 24.0
		for i in range(arrows):
			draw_colored_polygon(PackedVector2Array([Vector2(x, mid - 9.0), Vector2(x + 14.0, mid),
				Vector2(x, mid + 9.0)]), color)
			x += 15.0


# Значок паузы: две черты.
class PauseButton extends Button:
	func _draw() -> void:
		var c: Vector2 = size * 0.5
		for dx: float in [-14.0, 4.0]:
			draw_rect(Rect2(c + Vector2(dx, -16.0), Vector2(10.0, 32.0)), UiTheme.TEXT)


# Подсказки первого боя: надписи и подвижные стрелки поверх поля.
class Hints extends Control:
	# Список {from, to, text, at}: стрелка от from к to и надпись с центром в at.
	var items: Array[Dictionary] = []
	var clock: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var font: Font = UiTheme.FONT_BOLD
		for item: Dictionary in items:
			var from: Vector2 = item["from"]
			var to: Vector2 = item["to"]
			var dir: Vector2 = from.direction_to(to)
			# Стрелка подталкивает к цели.
			var shift: Vector2 = dir * (8.0 * sin(clock * 5.0))
			var head: Vector2 = to + shift
			var side: Vector2 = dir.orthogonal() * 15.0
			draw_line(from + shift, head - dir * 16.0, Color("1c1208"), 13.0, true)
			draw_line(from + shift, head - dir * 16.0, Color("ffd04a"), 7.0, true)
			var tip := PackedVector2Array([head + dir * 8.0, head - dir * 20.0 + side,
				head - dir * 20.0 - side])
			draw_colored_polygon(tip, Color("ffd04a"))
			tip.append(tip[0])
			draw_polyline(tip, Color("1c1208"), 3.0, true)
			var text: String = item["text"]
			var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				TEXT_SIZE).x
			var at: Vector2 = (item["at"] as Vector2).clamp(Vector2(width * 0.5 + 24.0, 30.0),
				size - Vector2(width * 0.5 + 24.0, 30.0))
			draw_style_box(UiTheme.box(Color(0.09, 0.07, 0.06, 0.94), Color("ffd04a"), 2, 0.0),
				Rect2(at - Vector2(width * 0.5 + 14.0, 21.0), Vector2(width + 28.0, 42.0)))
			draw_string(font, at + Vector2(-width * 0.5, 7.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				TEXT_SIZE, UiTheme.TEXT)


# Подсказки показываются, пока в этой сессии не было приказа и постройки.
static var move_hint_done: bool = false
static var build_hint_done: bool = false

var main: Node
var gate_label: Label
var level_label: Label
var gold_label: Label
var wave_label: Label
var speed_button: SpeedButton
var pause_button: Button
var top_panel: PanelContainer
var controls: HBoxContainer
var wave_panel: PanelContainer
var wave_title: Label
var wave_list: HFlowContainer
var wave_timer: Label
var start_button: Button
var banner: PanelContainer
var banner_label: Label
var goal_panel: PanelContainer
var goal_label: Label
var notice: PanelContainer
var notice_label: Label
var hints: Hints
var _notice_left: float = 0.0
var _notice_cell := Vector2.ZERO
var _dead_left: float = 0.0
var _dead_at := Vector2.ZERO
var _shown_wave: int = -100


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top()
	_build_wave_panel()
	_build_goal()
	_build_banner()
	_build_notice()
	hints = Hints.new()
	add_child(hints)
	main.battle_restarted.connect(func() -> void:
		_shown_wave = -100
		_notice_left = 0.0
		_dead_left = 0.0)
	main.sim_event.connect(_on_event)


# Слева табличка с ресурсами, справа кнопки: середина верха остаётся полю.
func _build_top() -> void:
	top_panel = PanelContainer.new()
	var style: StyleBoxTexture = UiTheme.skin("panel", 4.0)
	style.content_margin_left = 16.0
	style.content_margin_right = 18.0
	top_panel.add_theme_stylebox_override("panel", style)
	add_child(top_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_panel.add_child(row)
	row.add_child(Icon.new("gate", Vector2(34, 38)))
	gate_label = _item(row, 72)
	_separator(row)
	row.add_child(Icon.new("gold", Vector2(34, 38)))
	gold_label = _item(row, 52)
	_separator(row)
	row.add_child(Icon.new("wave", Vector2(34, 38)))
	wave_label = _item(row, 40)
	_separator(row)
	row.add_child(Icon.new("level", Vector2(32, 38)))
	level_label = _item(row, 52)
	controls = HBoxContainer.new()
	controls.add_theme_constant_override("separation", 12)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(controls)
	speed_button = SpeedButton.new()
	speed_button.custom_minimum_size = Vector2(108, BUTTON_HEIGHT)
	speed_button.focus_mode = Control.FOCUS_NONE
	speed_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	speed_button.add_theme_font_size_override("font_size", VALUE_SIZE)
	UiTheme.add_press_feel(speed_button)
	speed_button.show_speed(main.time_scale)
	speed_button.pressed.connect(_toggle_speed)
	controls.add_child(speed_button)
	pause_button = PauseButton.new()
	pause_button.custom_minimum_size = Vector2(80, BUTTON_HEIGHT)
	pause_button.focus_mode = Control.FOCUS_NONE
	UiTheme.add_press_feel(pause_button)
	pause_button.pressed.connect(func() -> void: main.pause_menu.open())
	controls.add_child(pause_button)


func _toggle_speed() -> void:
	main.time_scale = 1.0 if main.time_scale > 1.0 else 2.0
	speed_button.show_speed(main.time_scale)


func _item(row: HBoxContainer, width: float) -> Label:
	var result: Label = UiTheme.label("", VALUE_SIZE)
	result.add_theme_font_override("font", UiTheme.FONT_BOLD)
	result.custom_minimum_size.x = width
	result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(result)
	return result


func _separator(row: HBoxContainer) -> void:
	var line := VSeparator.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)


# Справа внизу: что идёт следующим и кнопка старта.
func _build_wave_panel() -> void:
	wave_panel = PanelContainer.new()
	wave_panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 10.0))
	wave_panel.custom_minimum_size.x = WAVE_WIDTH
	add_child(wave_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wave_panel.add_child(column)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(head)
	wave_title = UiTheme.label("", TEXT_SIZE, UiTheme.ACCENT)
	wave_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(wave_title)
	wave_timer = UiTheme.label("", TEXT_SIZE)
	head.add_child(wave_timer)
	wave_list = HFlowContainer.new()
	wave_list.add_theme_constant_override("h_separation", 6)
	wave_list.add_theme_constant_override("v_separation", 0)
	wave_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(wave_list)
	start_button = UiTheme.button("Начать волну")
	start_button.custom_minimum_size.y = BUTTON_HEIGHT
	start_button.add_theme_font_size_override("font_size", VALUE_SIZE)
	UiTheme.make_primary(start_button)
	start_button.pressed.connect(func() -> void: main.sim.start_wave())
	column.add_child(start_button)


# Цель миссии: под ресурсами, только до первой волны.
func _build_goal() -> void:
	goal_panel = PanelContainer.new()
	goal_panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 8.0))
	goal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	goal_label = UiTheme.label("", TEXT_SIZE, UiTheme.GOOD)
	goal_panel.add_child(goal_label)
	add_child(goal_panel)
	goal_panel.hide()


# Предупреждение о страже: у его фигуры.
func _build_banner() -> void:
	banner = PanelContainer.new()
	banner.add_theme_stylebox_override("panel", UiTheme.skin("panel_danger", 8.0))
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(row)
	row.add_child(Icon.new("warning", Vector2(28, 30)))
	banner_label = UiTheme.label("", TEXT_SIZE)
	row.add_child(banner_label)
	banner.hide()


func _build_notice() -> void:
	notice = PanelContainer.new()
	notice.add_theme_stylebox_override("panel", UiTheme.skin("panel_danger", 8.0))
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice_label = UiTheme.label("", TEXT_SIZE)
	notice.add_child(notice_label)
	add_child(notice)
	notice.hide()


func _on_event(event: Dictionary) -> void:
	if event["type"] == "hero_died" and event["hero_id"] == 0:
		_dead_left = DEAD_TIME
		_dead_at = main.sim.hero.pos
	if event["type"] != "tower_destroyed":
		return
	var family: Dictionary = main.balance["towers"][event["tower_type"]]
	notice_label.text = "Застава разрушена" if family.get("on_road", false) \
		else "Башня разрушена: %s" % family["name"]
	_notice_cell = Vector2(event["cell"] as Vector2i)
	_notice_left = NOTICE_TIME
	notice.reset_size()
	UiTheme.fade_in(notice)


# Первый принятый приказ и первая постройка убирают свою подсказку.
func order_given() -> void:
	move_hint_done = true


func built() -> void:
	build_hint_done = true


func _lanes() -> bool:
	return main.sim.map.lane_count() > 1


func relayout(margins: Dictionary) -> void:
	var view: Vector2 = get_viewport_rect().size
	top_panel.position = Vector2(margins["left"], margins["top"])
	top_panel.size = top_panel.get_combined_minimum_size()
	controls.size = controls.get_combined_minimum_size()
	controls.position = Vector2(view.x - margins["right"] - controls.size.x, margins["top"])
	goal_panel.position = top_panel.position + Vector2(0.0, top_panel.size.y + 8.0)
	_place_wave_panel(margins)


func _place_wave_panel(margins: Dictionary) -> void:
	wave_panel.size = wave_panel.get_combined_minimum_size()
	wave_panel.position = get_viewport_rect().size - wave_panel.size \
		- Vector2(margins["right"], margins["bottom"])


func _process(delta: float) -> void:
	if main == null or main.sim == null:
		return
	var sim: RefCounted = main.sim
	var total: int = main.sim.mission["waves"].size()
	gate_label.text = "%d/%d" % [sim.gate_hp, sim.gate_max_hp]
	speed_button.show_speed(main.time_scale)
	speed_button.disabled = sim.paused or sim.phase == "finished"
	level_label.text = "Ур. %d" % main.store.level
	gold_label.text = "%d" % sim.gold
	wave_label.text = "%d/%d" % [maxi(1, sim.wave_index + 1), total]
	_update_wave_panel(sim, total)
	_update_banner(sim, delta)
	_update_notice(sim, delta)
	_update_hints(sim, delta)


func _update_wave_panel(sim: RefCounted, total: int) -> void:
	var next: int = sim.wave_index + 1
	wave_panel.visible = (sim.phase == "ready" or sim.phase == "prep") and next < total
	goal_panel.visible = sim.phase == "ready" and _lanes() and sim.mission["goal"] != null
	if not wave_panel.visible:
		return
	if next != _shown_wave:
		_shown_wave = next
		_fill_wave(next)
	if sim.phase == "ready":
		wave_timer.text = ""
		start_button.text = "Начать волну"
	else:
		wave_timer.text = "через %d с" % ceili(sim.prep_left)
		start_button.text = "Начать сейчас"
	_place_wave_panel(UiTheme.safe_margins(get_viewport()))


func _fill_wave(index: int) -> void:
	var goal: Variant = main.sim.mission["goal"]
	goal_label.text = "Цель: %s" % goal["text"] if goal != null else ""
	wave_title.text = "Волна %d" % (index + 1)
	for child in wave_list.get_children():
		wave_list.remove_child(child)
		child.queue_free()
	var counts: Dictionary = {}
	for spawn: Dictionary in BattleSim.build_schedule(main.sim.mission["waves"][index]):
		counts[spawn["type"]] = counts.get(spawn["type"], 0) + 1
	for type: String in counts:
		# Значок над числом: все виды волны помещаются в одну строку.
		var item := VBoxContainer.new()
		item.add_theme_constant_override("separation", -4)
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(Icon.new(type, Vector2(50 if type == "ram" else 44, 40)))
		var count: Label = UiTheme.label("×%d" % counts[type], VALUE_SIZE)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item.add_child(count)
		wave_list.add_child(item)


# Плашка над точкой поля, не выходя за экран.
func _pin(panel: Control, cell: Vector2, lift: float) -> void:
	panel.size = panel.get_combined_minimum_size()
	var at: Vector2 = main.iso.to_screen(cell, lift) - Vector2(panel.size.x * 0.5, panel.size.y)
	panel.position = at.clamp(Vector2(8, 8), get_viewport_rect().size - panel.size - Vector2(8, 8))


func _update_banner(sim: RefCounted, delta: float) -> void:
	if not sim.paused:
		_dead_left = maxf(0.0, _dead_left - delta)
	var low: bool = sim.hero.alive and sim.hero.hp < sim.hero.max_hp * UiTheme.LOW_HP_SHARE
	var dead: bool = not sim.hero.alive and _dead_left > 0.0
	banner.visible = (dead or low) and sim.phase != "finished"
	if not banner.visible:
		return
	var text: String = "Страж пал" if dead else "Страж ранен"
	if banner_label.text != text:
		banner_label.text = text
		banner.reset_size()
	_pin(banner, _dead_at if dead else main.units_view.hero_anchor(sim.hero), 100.0)
	banner.modulate.a = 1.0 if dead \
		else 0.65 + 0.35 * absf(sin(Time.get_ticks_msec() * 0.006))


# У клетки, где стояла башня.
func _update_notice(sim: RefCounted, delta: float) -> void:
	if not sim.paused:
		_notice_left = maxf(0.0, _notice_left - delta)
	notice.visible = _notice_left > 0.0 and sim.phase != "finished"
	if notice.visible:
		_pin(notice, _notice_cell, 40.0)


func _update_hints(sim: RefCounted, delta: float) -> void:
	hints.clock += delta
	hints.items.clear()
	var busy: bool = sim.phase == "finished" or sim.paused \
		or main.ui_state["menu_cell"] != null or main.ui_state["selected_tower_id"] != -1 \
		or not (main.ui_state["drag"] as Dictionary).is_empty()
	if not busy:
		var hero: RefCounted = sim.heroes[main.ui_state["selected_hero_id"]]
		var feet: Vector2 = main.units_view.hero_anchor(hero)
		if not move_hint_done and hero.alive:
			var from: Vector2 = main.iso.to_screen(feet, 30.0)
			# Стрелка показывает, куда тянуть: от героя вправо и вверх.
			var to: Vector2 = from + Vector2(150.0, -58.0)
			hints.items.append({"from": from + Vector2(30.0, -12.0), "to": to,
				"text": MOVE_HINT, "at": from + Vector2(60.0, -112.0)})
		if not build_hint_done:
			var cell: Vector2i = _hint_cell(sim, feet)
			if cell.x >= 0:
				var target: Vector2 = main.iso.to_screen(Vector2(cell))
				hints.items.append({"from": target + Vector2(0.0, 76.0),
					"to": target + Vector2(0.0, 8.0), "text": BUILD_HINT,
					"at": target + Vector2(0.0, 102.0)})
	hints.queue_redraw()


# Свободная клетка у дороги в стороне от героя и его подсказки.
func _hint_cell(sim: RefCounted, away: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score: float = INF
	var start: Vector2 = main.iso.to_screen(away)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var cell := Vector2i(x, y)
			if sim.map.cell_class(cell) != "free":
				continue
			var at: Vector2 = main.iso.to_screen(Vector2(cell))
			# Ниже героя: там стрелка и надпись не накрывают первую подсказку.
			if at.y < start.y + 40.0 or at.y > get_viewport_rect().size.y - 140.0 \
					or at.distance_to(start) < 170.0:
				continue
			var near: float = INF
			for lane in range(sim.map.lane_count()):
				near = minf(near, (sim.map.nearest_on_lane(Vector2(cell), lane)["pos"] as Vector2) \
					.distance_to(Vector2(cell)))
			var score: float = near * 200.0 + at.distance_to(start)
			if score < best_score:
				best = cell
				best_score = score
	return best
