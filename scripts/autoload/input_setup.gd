extends Node
## Déclare toutes les actions d'entrée par code (pas besoin de les créer dans l'éditeur).
## On utilise des touches PHYSIQUES : sur un clavier AZERTY, "W" physique = Z, "A" = Q.
## Donc ZQSD fonctionne automatiquement.

func _ready() -> void:
	_key("move_forward", KEY_W)
	_key("move_forward", KEY_UP)
	_key("move_back", KEY_S)
	_key("move_back", KEY_DOWN)
	_key("move_left", KEY_A)
	_key("move_left", KEY_LEFT)
	_key("move_right", KEY_D)
	_key("move_right", KEY_RIGHT)
	_key("jump", KEY_SPACE)
	_key("sprint", KEY_SHIFT)
	_key("slow", KEY_CTRL)
	_key("interact", KEY_E)
	_key("call_horse", KEY_H)
	_key("inventory", KEY_I)
	_key("inventory", KEY_TAB)
	_key("quest_log", KEY_J)
	_key("weapon_melee", KEY_1)
	_key("weapon_ranged", KEY_2)
	_key("weapon_none", KEY_3)
	_key("use_potion", KEY_F)
	_key("quick_save", KEY_F5)
	_key("quick_load", KEY_F9)
	_key("debug_overlay", KEY_F3)
	_key("help", KEY_F1)
	_key("map", KEY_M)
	_key("chat", KEY_T)
	_key("chat", KEY_ENTER)
	_key("chat", KEY_KP_ENTER)
	_key("map", KEY_CAPSLOCK)
	_key("pause", KEY_ESCAPE)
	_key("time_faster", KEY_PAGEUP)
	_key("time_slower", KEY_PAGEDOWN)
	_key("weather_next", KEY_F7)
	_mouse("attack", MOUSE_BUTTON_LEFT)
	_mouse("aim", MOUSE_BUTTON_RIGHT)
	_mouse("zoom_in", MOUSE_BUTTON_WHEEL_UP)
	_mouse("zoom_out", MOUSE_BUTTON_WHEEL_DOWN)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)


func _key(action: String, keycode: Key) -> void:
	_ensure(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _mouse(action: String, button: MouseButton) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
