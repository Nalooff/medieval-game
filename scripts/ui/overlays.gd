class_name Overlays
extends Control
## Surcouches : aide des contrôles (F1), debug performance (F3), écran de mort.

signal respawn_requested

var _help: PanelContainer
var _debug: Label
var _death: Control
var _debug_timer := 0.0
var chunk_manager: ChunkManager = null
var site_manager: SiteManager = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# --- Aide ---
	_help = PanelContainer.new()
	_help.add_theme_stylebox_override("panel", UIStyle.panel_box(0.9))
	UIStyle.center(_help)
	_help.custom_minimum_size = Vector2(560, 0)
	_help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_help.grow_vertical = Control.GROW_DIRECTION_BOTH
	_help.visible = false
	var v := VBoxContainer.new()
	_help.add_child(v)
	v.add_child(UIStyle.label("Contrôles", 24, UIStyle.GOLD))
	var lines := [
		"ZQSD / WASD : se déplacer     Souris : caméra     Molette : zoom",
		"Maj : sprint / galop     Ctrl : marcher / pas     Espace : sauter",
		"E : interagir (parler, monter, cueillir)     H : siffler le cheval",
		"1 : épée   2 : arc   3 : mains nues",
		"Clic gauche : frapper / bander l'arc (relâcher pour tirer)",
		"Clic droit : viser (arc)     F : potion / nourriture",
		"I ou Tab : inventaire     J : quêtes     Verr. Maj. : carte     Echap : pause",
		"F5 : sauvegarde rapide     F9 : charger     F3 : debug     F1 : cette aide",
		"PageUp / PageDown : accélérer / ralentir le temps     F7 : changer la météo",
	]
	for l in lines:
		v.add_child(UIStyle.label(l, 15))
	add_child(_help)

	# --- Debug ---
	_debug = UIStyle.label("", 14, Color(0.7, 1.0, 0.7))
	_debug.position = Vector2(20, 110)
	_debug.visible = false
	add_child(_debug)

	# --- Mort ---
	_death = ColorRect.new()
	(_death as ColorRect).color = Color(0.25, 0.0, 0.0, 0.7)
	_death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.visible = false
	var dv := VBoxContainer.new()
	UIStyle.center(dv)
	dv.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dv.grow_vertical = Control.GROW_DIRECTION_BOTH
	_death.add_child(dv)
	var t := UIStyle.label("VOUS ÊTES MORT", 48, Color(0.9, 0.2, 0.2))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dv.add_child(t)
	var b := UIStyle.button("Se réveiller à Aldermere", 300)
	b.pressed.connect(_on_respawn)
	dv.add_child(b)
	var b2 := UIStyle.button("Charger la dernière sauvegarde", 300)
	b2.pressed.connect(func():
		_hide_death()
		SaveManager.load_latest())
	dv.add_child(b2)
	add_child(_death)
	EventBus.player_died.connect(_show_death)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("help"):
		_help.visible = not _help.visible
	elif event.is_action_pressed("debug_overlay"):
		_debug.visible = not _debug.visible


func _show_death() -> void:
	_death.visible = true
	GameState.push_ui()


func _hide_death() -> void:
	if _death.visible:
		_death.visible = false
		GameState.pop_ui()


func _on_respawn() -> void:
	_hide_death()
	respawn_requested.emit()


func _process(delta: float) -> void:
	if not _debug.visible:
		return
	_debug_timer -= delta
	if _debug_timer > 0.0:
		return
	_debug_timer = 0.25
	var p: PlayerController = GameState.player as PlayerController
	var pos := p.global_position if p != null else Vector3.ZERO
	var s := "FPS : %d  (%.1f ms)\n" % [Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0)]
	s += "Qualité : %s   échelle de rendu : %.2f%s\n" % [["Bas", "Moyen", "Élevé", "Ultra"][GameSettings.quality], GameSettings._dyn_scale, " (dynamique)" if GameSettings.dynamic_resolution else ""]
	s += "Draw calls : %d   Objets : %d   Primitives : %d\n" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)]
	s += "Mémoire : %.0f Mo   VRAM : %.0f Mo\n" % [
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]
	s += "Position : %.0f, %.0f, %.0f\n" % [pos.x, pos.y, pos.z]
	s += "Heure : %s  Météo : %s  Vitesse du temps : x%.0f\n" % [WorldClock.time_string(), WeatherManager.state_name(), WorldClock.time_scale]
	if chunk_manager != null:
		var st := chunk_manager.stats()
		s += "Chunks végétation : %d   cellules d'herbe : %d   jobs : %d   file : %d\n" % [st.veg, st.grass, st.jobs, st.queued]
	if site_manager != null:
		s += "Sites chargés : %d   PNJ : %d\n" % [site_manager.loaded.size(), get_tree().get_nodes_in_group("interactable").size()]
	_debug.text = s
