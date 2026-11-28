class_name Hud
extends Control
## HUD : vie, endurance (joueur + cheval), heure/météo, or, arme, quête suivie, invite d'interaction,
## viseur (arc), notifications, flash de dégâts.

class Crosshair extends Control:
	var tension := 0.0
	var show_ring := false

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 2.0, Color(1, 1, 1, 0.9))
		if show_ring:
			draw_arc(c, 22.0 - tension * 14.0, 0.0, TAU, 40, Color(1.0, 0.9, 0.5, 0.35 + tension * 0.6), 2.0)

var _health: ProgressBar
var _stamina: ProgressBar
var _horse: ProgressBar
var _clock: Label
var _gold: Label
var _weapon: Label
var _quest: Label
var _prompt: Label
var _notifs: VBoxContainer
var _cross: Crosshair
var _flash: ColorRect


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# --- haut gauche : barres ---
	var tl := VBoxContainer.new()
	tl.position = Vector2(20, 16)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tl)
	_health = UIStyle.bar(Color(0.78, 0.15, 0.15), 280, 18)
	_stamina = UIStyle.bar(Color(0.85, 0.7, 0.2), 220, 10)
	_horse = UIStyle.bar(Color(0.45, 0.6, 0.85), 220, 10)
	tl.add_child(_health)
	tl.add_child(_stamina)
	tl.add_child(_horse)

	# --- haut droite : horloge / météo ---
	_clock = UIStyle.label("", 18)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UIStyle.place(_clock, Control.PRESET_TOP_RIGHT, Vector2(-300, 16))
	_clock.custom_minimum_size = Vector2(280, 0)
	add_child(_clock)

	# --- bas gauche : quête ---
	_quest = UIStyle.label("", 15)
	UIStyle.place(_quest, Control.PRESET_BOTTOM_LEFT, Vector2(20, -110))
	add_child(_quest)

	# --- bas droite : or / arme ---
	_gold = UIStyle.label("", 18, UIStyle.GOLD)
	_gold.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UIStyle.place(_gold, Control.PRESET_BOTTOM_RIGHT, Vector2(-320, -80))
	_gold.custom_minimum_size = Vector2(300, 0)
	add_child(_gold)
	_weapon = UIStyle.label("", 15)
	_weapon.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UIStyle.place(_weapon, Control.PRESET_BOTTOM_RIGHT, Vector2(-320, -52))
	_weapon.custom_minimum_size = Vector2(300, 0)
	add_child(_weapon)

	# --- bas centre : invite d'interaction ---
	_prompt = UIStyle.label("", 20, Color(1, 1, 0.85))
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UIStyle.place(_prompt, Control.PRESET_CENTER_BOTTOM, Vector2(-250, -150))
	_prompt.custom_minimum_size = Vector2(500, 0)
	add_child(_prompt)

	# --- viseur ---
	_cross = Crosshair.new()
	UIStyle.place(_cross, Control.PRESET_CENTER, Vector2(-30, -30))
	_cross.custom_minimum_size = Vector2(60, 60)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cross)

	# --- notifications (haut centre) ---
	_notifs = VBoxContainer.new()
	UIStyle.place(_notifs, Control.PRESET_CENTER_TOP, Vector2(-250, 70))
	_notifs.custom_minimum_size = Vector2(500, 0)
	_notifs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_notifs)

	# --- flash de dégâts ---
	_flash = ColorRect.new()
	_flash.color = Color(0.8, 0.0, 0.0, 0.0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)

	EventBus.notify.connect(_on_notify)
	EventBus.player_damaged.connect(_on_damaged)


func _process(_delta: float) -> void:
	var p: PlayerController = GameState.player as PlayerController
	if p == null or not is_instance_valid(p):
		return
	_health.value = p.health.fraction() * 100.0
	_stamina.value = p.stamina
	var horse: Horse = p.mounted_horse as Horse
	_horse.visible = horse != null
	if horse != null:
		_horse.value = horse.stamina

	var wname := WeatherManager.state_name()
	_clock.text = "Jour %d  %s\n%s" % [WorldClock.day, WorldClock.time_string(), wname]
	_gold.text = "%d or" % Inventory.gold
	match p.weapon:
		PlayerController.Weapon.MELEE:
			var it := ItemDB.get_item(Inventory.equipped["melee"])
			_weapon.text = "[1] %s" % (it.display_name if it != null else "Poings")
		PlayerController.Weapon.RANGED:
			var it2 := ItemDB.get_item(Inventory.equipped["ranged"])
			_weapon.text = "[2] %s  (flèches : %d)" % [it2.display_name if it2 != null else "Aucun arc", Inventory.count("arrow")]
		_:
			_weapon.text = "[3] Mains nues"
	var q := QuestManager.tracked_text()
	_quest.text = ("Quêtes\n" + q) if q != "" else ""
	_prompt.text = p.interact_prompt if not GameState.is_ui_open() else ""
	_cross.visible = not GameState.is_ui_open()
	_cross.show_ring = p.weapon == PlayerController.Weapon.RANGED
	_cross.tension = p.draw_progress
	_cross.queue_redraw()


func _on_notify(text: String, duration: float) -> void:
	var l := UIStyle.label(text, 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notifs.add_child(l)
	var tw := create_tween()
	tw.tween_interval(maxf(duration, 1.0))
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)
	while _notifs.get_child_count() > 5:
		_notifs.get_child(0).queue_free()
		break


func _on_damaged(_amount: float) -> void:
	_flash.color.a = 0.35
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.45)
