class_name UIPanel
extends PanelContainer
## Base des fenêtres (inventaire, quêtes, dialogue, boutique, pause) :
## ouverture/fermeture + blocage des entrées du joueur via GameState.push_ui/pop_ui.

var is_open := false


func _init() -> void:
	visible = false
	add_theme_stylebox_override("panel", UIStyle.panel_box())
	mouse_filter = Control.MOUSE_FILTER_STOP


## Centre la fenêtre à l'écran avec une taille minimale.
func center_with_size(min_size: Vector2) -> void:
	custom_minimum_size = min_size
	UIStyle.center(self)


func open() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	GameState.push_ui()
	_on_open()


func close() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	GameState.pop_ui()
	_on_close()


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func _on_open() -> void:
	pass


func _on_close() -> void:
	pass
