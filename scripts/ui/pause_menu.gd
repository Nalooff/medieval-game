class_name PauseMenu
extends UIPanel
## Menu pause : reprendre, sauvegarder, charger, options graphiques/audio, quitter.

signal quit_to_title_requested
signal invite_requested
signal join_requested

var _options_box: VBoxContainer
var _quality: OptionButton
var _save_btn: Button
var _load_btn: Button
var _invite_btn: Button
var _join_btn: Button
var _title_btn: Button


func _ready() -> void:
	center_with_size(Vector2(520, 0))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(UIStyle.label("Pause", 28, UIStyle.GOLD))

	var resume := UIStyle.button("Reprendre", 300)
	resume.pressed.connect(close)
	root.add_child(resume)
	_save_btn = UIStyle.button("Sauvegarder  (F5)", 300)
	_save_btn.pressed.connect(func(): SaveManager.save_game("manual"))
	root.add_child(_save_btn)
	_load_btn = UIStyle.button("Charger la dernière sauvegarde  (F9)", 300)
	_load_btn.pressed.connect(func():
		close()
		SaveManager.load_latest())
	root.add_child(_load_btn)
	_invite_btn = UIStyle.button("Inviter des joueurs", 300)
	_invite_btn.pressed.connect(func(): invite_requested.emit())
	root.add_child(_invite_btn)
	_join_btn = UIStyle.button("Rejoindre une partie", 300)
	_join_btn.pressed.connect(func(): join_requested.emit())
	root.add_child(_join_btn)
	var opt := UIStyle.button("Options", 300)
	opt.pressed.connect(func(): _options_box.visible = not _options_box.visible)
	root.add_child(opt)

	_options_box = VBoxContainer.new()
	_options_box.visible = false
	root.add_child(_options_box)
	_build_options()

	_title_btn = UIStyle.button("Quitter vers le menu principal", 300)
	_title_btn.pressed.connect(func():
		close()
		quit_to_title_requested.emit())
	root.add_child(_title_btn)
	var quit := UIStyle.button("Quitter le jeu", 300)
	quit.pressed.connect(func(): get_tree().quit())
	root.add_child(quit)
	_refresh_online_buttons()


func _on_open() -> void:
	_refresh_online_buttons()


## L'état en ligne peut changer pendant la partie (Inviter / fermer la session) : on rafraîchit à chaque ouverture.
func _refresh_online_buttons() -> void:
	var online := NetManager.is_online()
	_save_btn.disabled = online
	_load_btn.disabled = online
	if NetManager.is_host():
		_invite_btn.text = "Session ouverte : %s  (%d)" % [String(NetManager.lobby.get("name", "")), NetManager.player_count()]
	else:
		_invite_btn.text = "Inviter des joueurs"
	_invite_btn.disabled = NetManager.is_client()
	_join_btn.disabled = online
	_join_btn.tooltip_text = "Quittez d'abord la session en cours." if online else ""
	_title_btn.text = "Quitter le lobby" if online else "Quitter vers le menu principal"


func _build_options() -> void:
	_quality = OptionButton.new()
	for n in ["Bas", "Moyen", "Élevé", "Ultra"]:
		_quality.add_item(n)
	_quality.selected = GameSettings.quality
	_quality.item_selected.connect(func(i):
		GameSettings.apply_preset(i)
		_refresh_options())
	_row("Qualité", _quality)
	_slider("Échelle de rendu (FSR si < 1)", 0.5, 1.0, 0.05, GameSettings.render_scale, func(v): GameSettings.render_scale = v; GameSettings.apply())
	_slider("Distance de chargement", 0.5, 1.5, 0.1, GameSettings.view_distance, func(v): GameSettings.view_distance = v; GameSettings.apply())
	_slider("Distance des ombres (m)", 50.0, 400.0, 10.0, GameSettings.shadow_distance, func(v): GameSettings.shadow_distance = v; GameSettings.apply())
	_slider("Sensibilité souris", 0.0005, 0.008, 0.0005, GameSettings.mouse_sensitivity, func(v): GameSettings.mouse_sensitivity = v; GameSettings.save_settings())
	_slider("Volume général", 0.0, 1.0, 0.05, GameSettings.master_volume, func(v): GameSettings.master_volume = v; GameSettings.apply())
	_check("Résolution dynamique (adapte la netteté aux FPS)", GameSettings.dynamic_resolution, func(on): GameSettings.dynamic_resolution = on; GameSettings.apply())
	_check("Plein écran", GameSettings.fullscreen, func(on): GameSettings.fullscreen = on; GameSettings.apply())
	_check("V-Sync", GameSettings.vsync, func(on): GameSettings.vsync = on; GameSettings.apply())
	_check("SSAO", GameSettings.ssao, func(on): GameSettings.ssao = on; GameSettings.apply())
	_check("Glow", GameSettings.glow, func(on): GameSettings.glow = on; GameSettings.apply())
	_check("Brouillard volumétrique", GameSettings.volumetric_fog, func(on): GameSettings.volumetric_fog = on; GameSettings.apply())
	_check("TAA (anti-crénelage)", GameSettings.taa, func(on): GameSettings.taa = on; GameSettings.apply())


func _refresh_options() -> void:
	# Reconstruit les contrôles pour refléter le préréglage choisi
	for c in _options_box.get_children():
		c.queue_free()
	_build_options.call_deferred()


func _row(label_text: String, control: Control) -> void:
	var h := HBoxContainer.new()
	var l := UIStyle.label(label_text, 14)
	l.custom_minimum_size = Vector2(230, 0)
	h.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(control)
	_options_box.add_child(h)


func _slider(label_text: String, min_v: float, max_v: float, step: float, value: float, on_change: Callable) -> void:
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(220, 20)
	s.value_changed.connect(on_change)
	_row(label_text, s)


func _check(label_text: String, value: bool, on_change: Callable) -> void:
	var c := CheckBox.new()
	c.button_pressed = value
	c.toggled.connect(on_change)
	_row(label_text, c)
