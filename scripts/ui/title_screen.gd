class_name TitleScreen
extends Control
## Écran titre : nouvelle partie / continuer / quitter. Vérifie la présence de l'addon Terrain3D.

signal new_game_requested
signal continue_requested
signal multiplayer_requested

var _message: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.06)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var box := VBoxContainer.new()
	UIStyle.center(box)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 12)
	add_child(box)

	var title := UIStyle.label("OPEN WORLD MÉDIÉVAL", 54, UIStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := UIStyle.label("Un monde de 5 km² à explorer à pied et à cheval", 18)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size.x = 520.0
	box.add_child(sub)
	box.add_child(Control.new())

	var ok := TerrainFactory.is_available()
	var new_btn := UIStyle.button("Nouvelle partie", 320)
	new_btn.disabled = not ok
	new_btn.pressed.connect(func(): new_game_requested.emit())
	box.add_child(new_btn)
	var cont := UIStyle.button("Continuer", 320)
	cont.disabled = not ok or not SaveManager.has_save()
	cont.pressed.connect(func(): continue_requested.emit())
	box.add_child(cont)
	var multi := UIStyle.button("Multijoueur", 320)
	multi.disabled = not ok
	multi.pressed.connect(func(): multiplayer_requested.emit())
	box.add_child(multi)
	var quit := UIStyle.button("Quitter", 320)
	quit.pressed.connect(func(): get_tree().quit())
	box.add_child(quit)

	_message = UIStyle.label("", 17, Color(1.0, 0.75, 0.4))
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size.x = 520.0
	box.add_child(_message)

	if not ok:
		var warn := UIStyle.label("Addon Terrain3D introuvable !\nCopie le dossier addons/terrain_3d dans le projet (voir README) puis relance.", 18, Color(1.0, 0.4, 0.3))
		warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.custom_minimum_size.x = 520.0
		box.add_child(warn)
	else:
		var hint := UIStyle.label("Au premier lancement, la génération du monde prend quelques dizaines de secondes (mise en cache ensuite).", 14, Color(0.7, 0.7, 0.7))
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size.x = 520.0
		box.add_child(hint)


## Message sous les boutons (ex. « Le serveur a fermé la partie. »).
func show_message(text: String) -> void:
	if _message != null:
		_message.text = text
