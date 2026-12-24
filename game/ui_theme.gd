# Цвета, размеры, шрифты, стили и безопасные отступы интерфейса.
extends RefCounted

const FONT_SIZE: int = 20
const FONT_SMALL: int = 18
const FONT_BIG: int = 34
const BUTTON_HEIGHT: float = 64.0
const TOP_BAR: float = 64.0
# Нижняя полоса под карточки башен (вместе с безопасным отступом).
const BOTTOM_BAR: float = 96.0
const DESKTOP_MARGIN: float = 16.0
const LOW_HP_SHARE: float = 0.35
const FADE_TIME: float = 0.18
# Лёгкое увеличение кнопки под пальцем.
const PRESS_SCALE: float = 1.03

const TEXT := Color("f4ead5")
const TEXT_DIM := Color("c4bba9")
const PANEL := Color(0.11, 0.11, 0.14, 0.93)
const PANEL_EDGE := Color("757886")
const ACCENT := Color("e8b45a")
const DANGER := Color("e2604d")
const GOOD := Color("93cf70")
const GOLD := Color("eec85a")
const HERO_BLUE := Color("3f6fc4")
const HP_BLUE := Color("6fc1ff")
# Тёмный текст на пергаменте.
const INK := Color("33241a")
const INK_DIM := Color("6a5138")
const INK_GOOD := Color("2f6320")
const INK_BAD := Color("9c2a1c")

const FONT_TEXT: Font = preload("res://assets/fonts/AlegreyaSans-Medium.ttf")
const FONT_BOLD: Font = preload("res://assets/fonts/AlegreyaSans-Bold.ttf")
const FONT_HEAD: Font = preload("res://assets/fonts/Alegreya.ttf")
const UI_DIR := "res://assets/ui/"
const ICON_DIR := "res://assets/icons/"

# Отступ для тестов; -1 — определять автоматически.
static var safe_margin_override: float = -1.0
static var _head: FontVariation
static var _icons: Dictionary = {}


static func safe_margins(viewport: Viewport) -> Dictionary:
	var result: Dictionary = {"left": DESKTOP_MARGIN, "top": DESKTOP_MARGIN,
		"right": DESKTOP_MARGIN, "bottom": DESKTOP_MARGIN}
	if safe_margin_override >= 0.0:
		for key: String in result:
			result[key] = safe_margin_override
		return result
	if not OS.has_feature("mobile"):
		return result
	var safe := Rect2(DisplayServer.get_display_safe_area())
	safe.position -= Vector2(DisplayServer.window_get_position())
	var local: Rect2 = viewport.get_screen_transform().affine_inverse() * safe
	var size: Vector2 = viewport.get_visible_rect().size
	result["left"] = maxf(DESKTOP_MARGIN, local.position.x)
	result["top"] = maxf(DESKTOP_MARGIN, local.position.y)
	result["right"] = maxf(DESKTOP_MARGIN, size.x - local.end.x)
	result["bottom"] = maxf(DESKTOP_MARGIN, size.y - local.end.y)
	return result


# Значок из assets/icons; null, пока файла нет — тогда рисуется запасной.
static func icon(name: String) -> Texture2D:
	if _icons.has(name):
		return _icons[name]
	for extension: String in [".png", ".webp"]:
		var path: String = ICON_DIR + name + extension
		if ResourceLoader.exists(path):
			# Ссылку надо держать: освобождённая текстура рисуется белым прямоугольником.
			_icons[name] = load(path) as Texture2D
			return _icons[name]
	return null


# Значок, вписанный в rect без искажения. false — значка нет.
static func draw_icon(canvas: CanvasItem, name: String, rect: Rect2,
		tint: Color = Color.WHITE) -> bool:
	var texture: Texture2D = icon(name)
	if texture == null:
		return false
	var size: Vector2 = texture.get_size()
	var fit: Vector2 = size * minf(rect.size.x / size.x, rect.size.y / size.y)
	canvas.draw_texture_rect(texture, Rect2(rect.get_center() - fit * 0.5, fit), false, tint)
	return true


static func box(fill: Color, edge: Color, border: int = 2, padding: float = 12.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(padding)
	return style


# 9-patch из assets/ui (рисует art/ui.py).
static func skin(name: String, padding: float = 12.0, margin: float = 22.0) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = load(UI_DIR + name + ".png")
	style.set_texture_margin_all(margin)
	style.set_content_margin_all(padding)
	if name.begins_with("parchment"):
		style.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		style.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	return style


static func _button_skin(name: String, pressed: bool = false) -> StyleBoxTexture:
	var style: StyleBoxTexture = skin(name, 12.0, 20.0)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	# Нажатая кнопка «проседает»: содержимое на 2 px ниже.
	style.content_margin_top = 8.0 if pressed else 6.0
	style.content_margin_bottom = 4.0 if pressed else 6.0
	return style


static func head_font() -> Font:
	if _head == null:
		var server: TextServer = TextServerManager.get_primary_interface()
		_head = FontVariation.new()
		_head.base_font = FONT_HEAD
		_head.variation_opentype = {server.name_to_tag("wght"): 700}
		_head.opentype_features = {server.name_to_tag("lnum"): 1}
	return _head


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = FONT_TEXT
	theme.default_font_size = FONT_SIZE
	theme.set_color("font_color", "Label", TEXT)
	theme.set_stylebox("panel", "PanelContainer", skin("panel"))
	theme.set_font("font", "Button", FONT_BOLD)
	theme.set_stylebox("normal", "Button", _button_skin("button"))
	theme.set_stylebox("hover", "Button", _button_skin("button_hover"))
	theme.set_stylebox("pressed", "Button", _button_skin("button_pressed", true))
	theme.set_stylebox("hover_pressed", "Button", _button_skin("button_pressed", true))
	theme.set_stylebox("disabled", "Button", _button_skin("button_disabled"))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for state: String in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color", "font_hover_pressed_color"]:
		theme.set_color(state, "Button", TEXT)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_color("font_outline_color", "Button", Color(0.1, 0.05, 0.02, 0.8))
	theme.set_constant("outline_size", "Button", 3)
	var line := StyleBoxLine.new()
	line.color = Color(ACCENT, 0.35)
	line.thickness = 2
	theme.set_stylebox("separator", "HSeparator", line)
	var vline: StyleBoxLine = line.duplicate()
	vline.vertical = true
	theme.set_stylebox("separator", "VSeparator", vline)
	return theme


static func label(text: String = "", size: int = FONT_SIZE, color: Color = TEXT) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


# Заголовок: антиква.
static func title(text: String = "", size: int = FONT_BIG, color: Color = GOLD) -> Label:
	var result: Label = label(text, size, color)
	result.add_theme_font_override("font", head_font())
	result.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.02, 0.85))
	result.add_theme_constant_override("outline_size", 4)
	return result


static func button(text: String, width: float = 160.0) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = Vector2(width, BUTTON_HEIGHT)
	result.focus_mode = Control.FOCUS_NONE
	add_press_feel(result)
	return result


# Главное действие экрана.
static func make_primary(target: Button) -> void:
	target.add_theme_stylebox_override("normal", _button_skin("button_primary"))
	target.add_theme_stylebox_override("hover", _button_skin("button_primary"))
	target.add_theme_stylebox_override("pressed", _button_skin("button_primary_pressed", true))
	target.add_theme_stylebox_override("hover_pressed",
		_button_skin("button_primary_pressed", true))


static func add_press_feel(target: Button) -> void:
	target.button_down.connect(_press_scale.bind(target, PRESS_SCALE))
	target.button_up.connect(_press_scale.bind(target, 1.0))


static func _press_scale(target: Button, value: float) -> void:
	if not target.is_inside_tree():
		return
	target.pivot_offset = target.size * 0.5
	target.create_tween().tween_property(target, "scale", Vector2.ONE * value, 0.07)


# Короткое проявление; нажатия принимаются с первого кадра.
static func fade_in(target: CanvasItem) -> void:
	target.modulate.a = 0.0
	target.create_tween().tween_property(target, "modulate:a", 1.0, FADE_TIME)
