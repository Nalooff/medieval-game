class_name LoadingScreen
extends CanvasLayer
## Écran de chargement affiché au-dessus de la 3D pendant la génération du monde.

var _label: Label
var _bar: ProgressBar


func _ready() -> void:
	layer = 50
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.05)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	UIStyle.center(box)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 14)
	add_child(box)
	var t := UIStyle.label("Génération du monde...", 32, UIStyle.GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	_bar = UIStyle.bar(UIStyle.GOLD, 520, 18)
	_bar.value = 0.0
	box.add_child(_bar)
	_label = UIStyle.label("", 16)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_label)


func set_progress(text: String, fraction: float) -> void:
	if _label == null:
		return
	_label.text = text
	_bar.value = clampf(fraction, 0.0, 1.0) * 100.0


func show_error(text: String) -> void:
	_label.text = text
	_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
