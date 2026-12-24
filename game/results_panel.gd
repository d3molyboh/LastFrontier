# Итоги боя: исход, цель, причина нулевого опыта, прогресс, повтор и выход на карту.
# Только показывает запись из ProfileStore: ничего не начисляет и не пишет.
extends Control

signal map_requested
signal replay_requested

const UiTheme = preload("res://game/ui_theme.gd")
const Progression = preload("res://sim/progression.gd")
const BattleSim = preload("res://sim/battle_sim.gd")

const PANEL_WIDTH: float = 640.0
# За сколько секунд заполняется полоска опыта.
const XP_TIME: float = 0.9
const FADE_TIME: float = 0.2
# Вид шапки по исходу: победа торжественно, поражение спокойно.
const BANNERS: Dictionary = {"victory": "banner_victory", "hero_dead": "banner_victory",
	"defeat": "banner_defeat"}


# Форма значка различает исходы без цвета: звезда, башня, разрушенные ворота.
class OutcomeIcon extends Control:
	var kind: String = "victory"

	func _init() -> void:
		custom_minimum_size = Vector2(64, 64)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_kind(p_kind: String) -> void:
		kind = p_kind
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		match kind:
			"victory":
				# Лучи за звездой.
				for i in range(12):
					var direction: Vector2 = Vector2.from_angle(i * TAU / 12.0)
					draw_line(c + direction * 24.0, c + direction * (46.0 if i % 2 == 0 else 38.0),
						Color(UiTheme.GOLD, 0.45), 3.0, true)
				var star := PackedVector2Array()
				for i in range(10):
					var radius: float = 30.0 if i % 2 == 0 else 13.0
					star.append(c + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * radius)
				draw_colored_polygon(star, UiTheme.GOLD)
			"hero_dead":
				var stone := Color("b7bfcc")
				draw_rect(Rect2(c + Vector2(-17, -14), Vector2(34, 42)), stone)
				draw_rect(Rect2(c + Vector2(-23, -18), Vector2(46, 8)), stone)
				for x: float in [-23.0, -5.0, 13.0]:
					draw_rect(Rect2(c + Vector2(x, -30), Vector2(10, 14)), stone)
				draw_rect(Rect2(c + Vector2(-4, -2), Vector2(8, 16)), Color("1c1a1f"))
			_:
				# Две разошедшиеся половины ворот.
				draw_colored_polygon(PackedVector2Array([c + Vector2(-28, -26), c + Vector2(-4, -26),
					c + Vector2(-12, -8), c + Vector2(-3, 8), c + Vector2(-10, 28), c + Vector2(-28, 28)]),
					UiTheme.DANGER)
				draw_colored_polygon(PackedVector2Array([c + Vector2(8, -26), c + Vector2(28, -22),
					c + Vector2(24, 30), c + Vector2(4, 28), c + Vector2(11, 8), c + Vector2(2, -8)]),
					UiTheme.DANGER)


var main: Node
var panel: PanelContainer
var banner: PanelContainer
var last_header: Label
var icon: OutcomeIcon
var title_label: Label
var outcome_label: Label
var gate_label: Label
var duration_label: Label
var kills_label: Label
var towers_label: Label
var fallen_label: Label
var goal_label: Label
var xp_label: Label
var reason_label: Label
var level_label: Label
var xp_bar: ProgressBar
var xp_bar_label: Label
var level_up_panel: PanelContainer
var level_up_label: Label
var unsaved_label: Label
var action_button: Button
var map_button: Button

var _center: CenterContainer
var _fade: Tween
var _xp_tween: Tween
var _showing_last: bool = false


func setup(p_main: Node) -> void:
	main = p_main
	theme = UiTheme.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Затемнение и сама панель забирают нажатия: поле под ними их не получает.
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_center)
	_build()
	get_viewport().size_changed.connect(_relayout)
	main.battle_restarted.connect(hide)
	hide()


func _build() -> void:
	panel = PanelContainer.new()
	panel.custom_minimum_size.x = PANEL_WIDTH
	panel.add_theme_stylebox_override("panel", UiTheme.skin("panel", 18.0))
	_center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)

	last_header = _centered("Последний итог", UiTheme.FONT_SIZE, UiTheme.TEXT_DIM)
	column.add_child(last_header)
	banner = PanelContainer.new()
	column.add_child(banner)
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 28)
	banner.add_child(head)
	icon = OutcomeIcon.new()
	head.add_child(icon)
	var names := VBoxContainer.new()
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)
	title_label = UiTheme.title("", 46)
	names.add_child(title_label)
	outcome_label = UiTheme.label()
	names.add_child(outcome_label)

	var gate := HBoxContainer.new()
	gate.alignment = BoxContainer.ALIGNMENT_CENTER
	gate.add_theme_constant_override("separation", 12)
	column.add_child(gate)
	var gate_icon := TextureRect.new()
	gate_icon.texture = UiTheme.icon("res_gate")
	gate_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gate_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	gate_icon.custom_minimum_size = Vector2(48, 48)
	gate.add_child(gate_icon)
	gate_label = UiTheme.title("", 36, UiTheme.TEXT)
	gate.add_child(gate_label)
	goal_label = _wrapped(column, UiTheme.FONT_SIZE, UiTheme.TEXT)

	level_label = _centered("", 24, UiTheme.TEXT)
	column.add_child(level_label)
	xp_bar = ProgressBar.new()
	xp_bar.show_percentage = false
	xp_bar.custom_minimum_size.y = 34
	xp_bar.add_theme_stylebox_override("background",
		UiTheme.box(Color("101015"), UiTheme.ACCENT, 1, 0.0))
	xp_bar.add_theme_stylebox_override("fill",
		UiTheme.box(UiTheme.HERO_BLUE, UiTheme.HERO_BLUE, 0, 0.0))
	column.add_child(xp_bar)
	xp_bar_label = _centered("", UiTheme.FONT_SIZE, UiTheme.TEXT)
	xp_bar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	xp_bar_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	xp_bar.add_child(xp_bar_label)
	xp_label = _wrapped(column, UiTheme.FONT_SIZE, UiTheme.TEXT)
	reason_label = _wrapped(column, UiTheme.FONT_SIZE, UiTheme.ACCENT)

	level_up_panel = PanelContainer.new()
	level_up_panel.add_theme_stylebox_override("panel", UiTheme.skin("banner_good", 8.0))
	column.add_child(level_up_panel)
	level_up_label = _centered("", UiTheme.FONT_SIZE, UiTheme.TEXT)
	# Длинные числа переносятся, а не расширяют панель.
	level_up_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_up_panel.add_child(level_up_label)

	# Второстепенное: мелкой строкой.
	var details := HFlowContainer.new()
	details.alignment = FlowContainer.ALIGNMENT_CENTER
	details.add_theme_constant_override("h_separation", 24)
	column.add_child(details)
	duration_label = _detail(details)
	kills_label = _detail(details)
	towers_label = _detail(details)
	fallen_label = _detail(details)

	unsaved_label = _centered("Прогресс не сохранён", 24, UiTheme.DANGER)
	column.add_child(unsaved_label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	column.add_child(buttons)
	action_button = UiTheme.button("Сыграть снова", 240)
	action_button.pressed.connect(_on_action)
	map_button = UiTheme.button("На карту", 240)
	map_button.pressed.connect(func() -> void: map_requested.emit())
	for button: Button in [action_button, map_button]:
		buttons.add_child(button)


func _centered(text: String, font_size: int, color: Color) -> Label:
	var result: Label = UiTheme.label(text, font_size, color)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return result


func _wrapped(box: VBoxContainer, font_size: int, color: Color) -> Label:
	var result: Label = _centered("", font_size, color)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.custom_minimum_size.x = 560
	box.add_child(result)
	return result


func _detail(box: Control) -> Label:
	var result: Label = UiTheme.label("", UiTheme.FONT_SIZE, UiTheme.TEXT_DIM)
	box.add_child(result)
	return result


# Главная кнопка одна: крупная, красная и справа.
func _set_main(target: Button, primary: bool) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		target.remove_theme_stylebox_override(state)
	if primary:
		UiTheme.make_primary(target)
		target.get_parent().move_child(target, -1)
	target.custom_minimum_size = Vector2(320 if primary else 220, 88 if primary else 72)
	target.add_theme_font_size_override("font_size", 30 if primary else 22)
	target.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func show_record(record: Dictionary) -> void:
	_showing_last = false
	_present(record)


# Повторный просмотр сохранённого результата: только чтение.
func show_last(record: Dictionary) -> void:
	if record.is_empty():
		return
	_showing_last = true
	_present(record)


func _present(record: Dictionary) -> void:
	_fill(record)
	last_header.visible = _showing_last
	action_button.text = "Закрыть" if _showing_last else "Сыграть снова"
	map_button.visible = not _showing_last
	map_button.text = _map_text(record)
	# Поражение: главное действие — сыграть ещё раз. Из паузы кнопка одна.
	var retry: bool = _showing_last or record.get("result", "") != "victory"
	_set_main(action_button, retry)
	_set_main(map_button, not retry)
	_relayout()
	show()
	# Меняется только прозрачность: кнопка нажимается с первого кадра.
	if _fade != null:
		_fade.kill()
	modulate.a = 0.0
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 1.0, FADE_TIME)


func _fill(record: Dictionary) -> void:
	var kind: String = "defeat"
	if record.get("result", "") == "victory":
		kind = "victory" if record.get("hero_alive", false) else "hero_dead"
	icon.set_kind(kind)
	banner.add_theme_stylebox_override("panel", UiTheme.skin(BANNERS[kind], 14.0))
	title_label.text = {"victory": "Победа", "hero_dead": "Победа · страж пал", "defeat": "Поражение"}[kind]
	title_label.add_theme_color_override("font_color",
		UiTheme.TEXT if kind == "defeat" else UiTheme.GOLD)
	outcome_label.text = {"victory": "Страж выстоял", "hero_dead": "Ворота удержаны башнями",
		"defeat": "Ворота разрушены"}[kind]

	# «Последний итог» может быть из другой миссии, чем идущий бой.
	var mission: Dictionary = main.balance["missions"][record.get("mission_id", main.sim.mission_id)]
	gate_label.text = "Ворота %d/%d" % [record.get("gate_hp", 0), record.get("gate_max_hp", mission["gate_hp"])]
	var seconds: int = int(record.get("duration", 0.0))
	duration_label.text = "Длительность %d:%02d" % [seconds / 60, seconds % 60]
	kills_label.text = "Убито %d из %d" % [record.get("kills", 0), _total_enemies(mission)]
	towers_label.text = "Потеряно башен: %d" % record.get("towers_lost", 0)
	# Страж виден в заголовке; здесь — только стрелок и инженер.
	var fallen: Array = record.get("fallen", []).filter(func(type: String) -> bool:
		return type != "guardian")
	fallen_label.visible = not fallen.is_empty()
	var names: Array = fallen.map(func(type: String) -> String:
		return main.balance["heroes"][type]["name"].to_lower())
	fallen_label.text = "Пали: %s" % ", ".join(PackedStringArray(names))
	var goal: Variant = mission["goal"]
	goal_label.visible = goal != null
	if goal != null:
		var met: bool = record.get("goal_met", false)
		goal_label.text = "%s: %s" % ["Цель выполнена" if met else "Цель не выполнена", goal["text"]]
		goal_label.add_theme_color_override("font_color", UiTheme.GOOD if met else UiTheme.TEXT_DIM)

	var awarded: int = record.get("awarded_xp", 0)
	xp_label.text = "Опыт за бой: накоплено %d, начислено %d" % [record.get("mission_xp", 0), awarded]
	var reason: String = ""
	if awarded == 0:
		reason = {
			"hero_dead": "Страж пал: опыт этой миссии потерян, прежний уровень сохранён",
			"defeat": "Поражение: опыт не начисляется, прежний уровень сохранён",
		}.get(record.get("zero_reason", ""), "")
	reason_label.text = reason
	reason_label.visible = reason != ""

	var before: int = record.get("level_before", 1)
	var after: int = record.get("level_after", before)
	level_label.text = "Уровень %d → %d" % [before, after]
	var needed: int = Progression.xp_to_next(main.balance, after)
	var xp: int = record.get("xp_after", 0)
	xp_bar.max_value = needed
	# Полоска заполняется от прежнего значения; подпись сразу итоговая.
	var from: int = maxi(0, xp - awarded) if after == before else 0
	xp_bar.value = from
	if _xp_tween != null:
		_xp_tween.kill()
	_xp_tween = create_tween()
	_xp_tween.tween_property(xp_bar, "value", float(xp), XP_TIME).set_delay(FADE_TIME)
	xp_bar_label.text = "%d / %d" % [xp, needed]

	# В сохранённой записи нет "saved": она уже на диске.
	var saved: bool = record.get("saved", true)
	# Несохранённый уровень в следующем бою не действует — не обещаем его.
	level_up_panel.visible = after > before and saved
	level_up_label.text = "Новый уровень: +%d здоровья и +%s HP/с со следующего боя" % [
		Progression.hero_max_hp(main.balance, after) - Progression.hero_max_hp(main.balance, before),
		String.num(Progression.hero_regen(main.balance, after)
			- Progression.hero_regen(main.balance, before), 2).replace(".", ",")]
	unsaved_label.visible = not saved


# Куда ведёт вторая кнопка: app.gd решает так же по профилю.
func _map_text(record: Dictionary) -> String:
	if not record.get("offer", []).is_empty() or not main.store.chapter["pending"].is_empty():
		return "К предметам"
	if record.get("result", "") == "victory" and record.get("saved", true) \
			and record.get("node", "") == main.balance["chapter"]["nodes"].back():
		return "Итоги главы"
	return "На карту"


func _total_enemies(mission: Dictionary) -> int:
	var total: int = 0
	for wave: Dictionary in mission["waves"]:
		total += BattleSim.build_schedule(wave).size()
	return total


func _relayout() -> void:
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	_center.offset_left = margins["left"]
	_center.offset_top = margins["top"]
	_center.offset_right = -margins["right"]
	_center.offset_bottom = -margins["bottom"]
	panel.reset_size()


func _on_action() -> void:
	if _showing_last:
		hide()
	else:
		replay_requested.emit()
