# Верхняя панель, следующая волна, предупреждения и старт волны.
extends Control

const UiTheme = preload("res://game/ui_theme.gd")
const UnitsView = preload("res://game/units_view.gd")
const BattleSim = preload("res://sim/battle_sim.gd")

const NAMES: Dictionary = {"infantry": "пехотинец", "runner": "бегун", "knight": "рыцарь",
	"sapper": "сапёр", "ram": "таран"}
const WAVE_WIDTH: float = 320.0
# На картах с несколькими линиями панель волны стоит слева: справа — входы врагов.
const LANES_WAVE_WIDTH: float = 290.0
const NOTICE_TIME: float = 3.0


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
		var x: float = 14.0 if arrows == 2 else 22.0
		for i in range(arrows):
			draw_colored_polygon(PackedVector2Array([Vector2(x, mid - 9.0), Vector2(x + 14.0, mid),
				Vector2(x, mid + 9.0)]), color)
			x += 15.0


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
var wave_direction: Label
var wave_timer: Label
var start_button: Button
var banner: PanelContainer
var banner_label: Label
var mission_label: Label
var goal_label: Label
var notice: PanelContainer
var notice_label: Label
var _notice_left: float = 0.0
var _shown_wave: int = -100


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top()
	_build_wave_panel()
	_build_banner()
	_build_notice()
	main.battle_restarted.connect(func() -> void:
		_shown_wave = -100
		_notice_left = 0.0)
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
	row.add_child(Icon.new("gate", Vector2(36, 40)))
	gate_label = _item(row, 126)
	_separator(row)
	row.add_child(Icon.new("gold", Vector2(36, 40)))
	gold_label = _item(row, 126)
	_separator(row)
	row.add_child(Icon.new("wave", Vector2(36, 40)))
	wave_label = _item(row, 108)
	_separator(row)
	row.add_child(Icon.new("level", Vector2(34, 40)))
	level_label = _item(row, 52)
	controls = HBoxContainer.new()
	controls.add_theme_constant_override("separation", 10)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(controls)
	speed_button = SpeedButton.new()
	speed_button.custom_minimum_size = Vector2(104, UiTheme.BUTTON_HEIGHT)
	speed_button.focus_mode = Control.FOCUS_NONE
	speed_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UiTheme.add_press_feel(speed_button)
	speed_button.show_speed(main.time_scale)
	speed_button.pressed.connect(_toggle_speed)
	controls.add_child(speed_button)
	pause_button = UiTheme.button("II Пауза", 140)
	pause_button.pressed.connect(func() -> void: main.pause_menu.open())
	controls.add_child(pause_button)


func _toggle_speed() -> void:
	main.time_scale = 1.0 if main.time_scale > 1.0 else 2.0
	speed_button.show_speed(main.time_scale)


func _item(row: HBoxContainer, width: float) -> Label:
	var result: Label = UiTheme.label("", 22)
	result.add_theme_font_override("font", UiTheme.FONT_BOLD)
	result.custom_minimum_size.x = width
	result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(result)
	return result


func _separator(row: HBoxContainer) -> void:
	var line := VSeparator.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)


func _build_wave_panel() -> void:
	wave_panel = PanelContainer.new()
	wave_panel.custom_minimum_size.x = WAVE_WIDTH
	add_child(wave_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wave_panel.add_child(column)
	mission_label = UiTheme.title("", 21)
	goal_label = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.GOOD)
	for label: Label in [mission_label, goal_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = LANES_WAVE_WIDTH - 30.0
		column.add_child(label)
	wave_title = UiTheme.label("", UiTheme.FONT_SIZE, UiTheme.ACCENT)
	column.add_child(wave_title)
	wave_list = HFlowContainer.new()
	wave_list.add_theme_constant_override("h_separation", 8)
	wave_list.add_theme_constant_override("v_separation", 0)
	wave_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(wave_list)
	wave_direction = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.TEXT_DIM)
	column.add_child(wave_direction)
	wave_timer = UiTheme.label("", UiTheme.FONT_SMALL)
	column.add_child(wave_timer)
	start_button = UiTheme.button("Начать волну")
	UiTheme.make_primary(start_button)
	start_button.pressed.connect(func() -> void: main.sim.start_wave())
	column.add_child(start_button)


func _build_banner() -> void:
	banner = PanelContainer.new()
	banner.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(banner)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(row)
	row.add_child(Icon.new("warning"))
	banner_label = UiTheme.label()
	banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_label.custom_minimum_size.x = 250
	row.add_child(banner_label)


func _build_notice() -> void:
	notice = PanelContainer.new()
	notice.add_theme_stylebox_override("panel", UiTheme.skin("panel_danger"))
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice_label = UiTheme.label()
	notice.add_child(notice_label)
	add_child(notice)
	notice.hide()


func _on_event(event: Dictionary) -> void:
	if event["type"] != "tower_destroyed":
		return
	notice_label.text = "Башня разрушена: %s" % main.balance["towers"][event["tower_type"]]["name"]
	_notice_left = NOTICE_TIME
	notice.reset_size()
	UiTheme.fade_in(notice)


func _lanes() -> bool:
	return main.sim.map.lane_count() > 1


func relayout(margins: Dictionary) -> void:
	var view: Vector2 = get_viewport_rect().size
	top_panel.position = Vector2(margins["left"], margins["top"])
	top_panel.size = Vector2(0.0, UiTheme.TOP_BAR).max(top_panel.get_combined_minimum_size())
	controls.size = controls.get_combined_minimum_size()
	controls.position = Vector2(view.x - margins["right"] - controls.size.x, margins["top"])
	var below: float = margins["top"] + UiTheme.TOP_BAR + 8.0
	var lanes: bool = _lanes()
	mission_label.visible = lanes
	goal_label.visible = lanes
	wave_direction.visible = not lanes
	wave_panel.custom_minimum_size.x = LANES_WAVE_WIDTH if lanes else WAVE_WIDTH
	wave_panel.position = Vector2(margins["left"] if lanes
		else view.x - margins["right"] - WAVE_WIDTH, below)
	banner.position = Vector2(margins["left"], below)


func _process(delta: float) -> void:
	if main == null or main.sim == null:
		return
	var sim: RefCounted = main.sim
	var total: int = main.sim.mission["waves"].size()
	gate_label.text = "Ворота %d/%d" % [sim.gate_hp, sim.gate_max_hp]
	speed_button.show_speed(main.time_scale)
	speed_button.disabled = sim.paused or sim.phase == "finished"
	level_label.text = "Ур. %d" % main.store.level
	gold_label.text = "Золото %d" % sim.gold
	wave_label.text = "Волна %d/%d" % [maxi(1, sim.wave_index + 1), total]
	_update_wave_panel(sim, total)
	_update_banner(sim)
	_update_notice(sim, delta)


func _update_wave_panel(sim: RefCounted, total: int) -> void:
	var next: int = sim.wave_index + 1
	wave_panel.visible = (sim.phase == "ready" or sim.phase == "prep") and next < total
	if not wave_panel.visible:
		return
	if next != _shown_wave:
		_shown_wave = next
		_fill_wave(next)
	if sim.phase == "ready":
		wave_timer.text = "Начало по вашей команде"
		start_button.text = "Начать волну"
	else:
		wave_timer.text = "Начнётся через %d с" % ceili(sim.prep_left)
		start_button.text = "Начать сейчас"


func _fill_wave(index: int) -> void:
	var lanes: bool = _lanes()
	mission_label.text = main.sim.mission["name"]
	var goal: Variant = main.sim.mission["goal"]
	goal_label.visible = lanes and goal != null
	goal_label.text = "Цель: %s" % goal["text"] if goal != null else ""
	wave_title.text = "Следующая волна: %d" % (index + 1)
	for child in wave_list.get_children():
		wave_list.remove_child(child)
		child.queue_free()
	var counts: Dictionary = {}
	for spawn: Dictionary in BattleSim.build_schedule(main.sim.mission["waves"][index]):
		counts[spawn["type"]] = counts.get(spawn["type"], 0) + 1
	for type: String in counts:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if lanes:
			# Коротко: значок и число, имена не помещаются.
			row.add_child(Icon.new(type, Vector2(44 if type == "ram" else 28, 32)))
			row.add_child(UiTheme.label("×%d" % counts[type]))
		else:
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.custom_minimum_size.x = WAVE_WIDTH - 40.0
			row.add_child(Icon.new(type))
			row.add_child(UiTheme.label("%d × %s" % [counts[type], NAMES.get(type, type)]))
		wave_list.add_child(row)
	wave_direction.text = _direction()
	wave_panel.reset_size()


# Сторона света и дорога — из первых точек карты (x = 0 — запад, y = 0 — север).
func _direction() -> String:
	var map: RefCounted = main.sim.map
	var from: Vector2i = map.road_points[0]
	var side: String = "с запада" if from.x == 0 else "с востока" if from.x == map.width - 1 \
		else "с севера" if from.y == 0 else "с юга"
	var road: String = "верхняя дорога" if from.y < map.height / 2 else "нижняя дорога"
	return "Идут %s, %s" % [side, road]


func _update_banner(sim: RefCounted) -> void:
	var dead: bool = not sim.hero.alive
	var low: bool = sim.hero.alive and sim.hero.hp < sim.hero.max_hp * UiTheme.LOW_HP_SHARE
	banner.visible = (dead or low) and sim.phase != "finished"
	if not banner.visible:
		return
	if _lanes():
		banner.position.x = _right_edge() - banner.size.x
	var text: String = "Страж пал · оборона продолжается" if dead \
		else "Страж тяжело ранен, отведите его"
	if banner_label.text != text:
		banner_label.text = text
		banner.add_theme_stylebox_override("panel",
			UiTheme.skin("panel" if dead else "panel_danger"))
		banner.reset_size()
	banner.modulate.a = 1.0 if dead \
		else 0.65 + 0.35 * absf(sin(Time.get_ticks_msec() * 0.006))


func _right_edge() -> float:
	return get_viewport_rect().size.x - UiTheme.safe_margins(get_viewport())["right"]


# Под предупреждением о страже, чтобы не накрывать его.
func _update_notice(sim: RefCounted, delta: float) -> void:
	if not sim.paused:
		_notice_left = maxf(0.0, _notice_left - delta)
	notice.visible = _notice_left > 0.0 and sim.phase != "finished"
	if not notice.visible:
		return
	var x: float = _right_edge() - notice.size.x if _lanes() else top_panel.position.x
	var y: float = banner.position.y
	if banner.visible:
		y += banner.size.y + 8.0
	notice.position = Vector2(x, y)
