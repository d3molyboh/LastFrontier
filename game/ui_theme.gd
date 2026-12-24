# Цвета, размеры, стили и безопасные отступы интерфейса.
extends RefCounted

const FONT_SIZE: int = 20
const FONT_SMALL: int = 18
const FONT_BIG: int = 32
const BUTTON_HEIGHT: float = 56.0
const TOP_BAR: float = 64.0
# Нижняя полоса под карточки башен (вместе с безопасным отступом).
const BOTTOM_BAR: float = 96.0
const DESKTOP_MARGIN: float = 16.0
const LOW_HP_SHARE: float = 0.35

const TEXT := Color("f2e9d8")
const TEXT_DIM := Color("b9b2a6")
const PANEL := Color(0.09, 0.09, 0.13, 0.94)
const PANEL_EDGE := Color("6d6a78")
const ACCENT := Color("e0a64a")
const DANGER := Color("d9503f")
const GOOD := Color("7fc06a")
const GOLD := Color("e8c14d")
const HERO_BLUE := Color("3f6fc4")

# Отступ для тестов; -1 — определять автоматически.
static var safe_margin_override: float = -1.0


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


static func box(fill: Color, edge: Color, border: int = 2, padding: float = 12.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(padding)
	return style


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = FONT_SIZE
	theme.set_color("font_color", "Label", TEXT)
	theme.set_stylebox("panel", "PanelContainer", box(PANEL, PANEL_EDGE))
	theme.set_stylebox("normal", "Button", box(Color("7a4f22"), ACCENT))
	theme.set_stylebox("hover", "Button", box(Color("8d5c28"), ACCENT))
	theme.set_stylebox("pressed", "Button", box(Color("5a3a18"), TEXT, 3))
	theme.set_stylebox("disabled", "Button", box(Color("3a3a40"), PANEL_EDGE))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(state, "Button", TEXT)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	return theme


static func label(text: String = "", size: int = FONT_SIZE, color: Color = TEXT) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


static func button(text: String, width: float = 160.0) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = Vector2(width, BUTTON_HEIGHT)
	result.focus_mode = Control.FOCUS_NONE
	return result
