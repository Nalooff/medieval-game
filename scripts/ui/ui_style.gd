class_name UIStyle
extends RefCounted
## Petits utilitaires de style pour l'UI construite par code (thème sombre / or médiéval).

const GOLD := Color(0.85, 0.7, 0.35)
const PARCHMENT := Color(0.93, 0.88, 0.75)
const BG := Color(0.07, 0.06, 0.05)


static func panel_box(alpha: float = 0.92) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(BG.r, BG.g, BG.b, alpha)
	sb.border_color = Color(0.65, 0.5, 0.2)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	return sb


static func bar_fill(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(3)
	return sb


static func bar_bg() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	sb.border_color = Color(0.0, 0.0, 0.0, 0.8)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	return sb


static func label(text: String, size: int = 16, color: Color = PARCHMENT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 3)
	return l


static func bar(color: Color, width: float = 260.0, height: float = 16.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(width, height)
	b.show_percentage = false
	b.min_value = 0.0
	b.max_value = 100.0
	b.value = 100.0
	b.add_theme_stylebox_override("fill", bar_fill(color))
	b.add_theme_stylebox_override("background", bar_bg())
	return b


static func button(text: String, min_width: float = 160.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 34)
	return b


## Place un Control ancré (preset) avec un décalage `off` depuis le point d'ancrage.
## Les offsets sont écrits explicitement : indépendant de la taille du parent au moment de l'appel.
static func place(c: Control, preset: int, off: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = off.x
	c.offset_right = off.x
	c.offset_top = off.y
	c.offset_bottom = off.y
	c.grow_horizontal = Control.GROW_DIRECTION_END
	c.grow_vertical = Control.GROW_DIRECTION_END


## Centre un Control au milieu de son parent (il grandit des deux côtés selon son contenu).
static func center(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_CENTER)
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_top = 0.0
	c.offset_bottom = 0.0
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	c.grow_vertical = Control.GROW_DIRECTION_BOTH
