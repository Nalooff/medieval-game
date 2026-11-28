class_name PauseMenu
extends UIPanel
## Menu pause : reprendre, sauvegarder, charger, options graphiques/audio, quitter.

signal quit_to_title_requested

var _options_box: VBoxContainer
var _quality: OptionButton
var _save_btn: Button
var _load_btn: Button
var _lobby_info: Label
var _copy_btn: Button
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
	# Lobby en cours (hôte ou client) : nom, joueurs, adresse à partager, état du réseau
	_lobby_info = UIStyle.label("", 14, Color(0.8, 0.9, 0.7))
	_lobby_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_info.custom_minimum_size.x = 440
	root.add_child(_lobby_info)
	_copy_btn = UIStyle.button("Copier l'adresse du lobby", 300)
	_copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(NetManager.share_address())
		EventBus.notify.emit("Adresse copiée : envoyez-la à vos amis (Connexion directe).", 3.0))
	root.add_child(_copy_btn)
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
	quit.pressed.connect(func(): NetManager.quit_game())
	root.add_child(quit)
	_refresh_online_buttons()
	NetManager.players_changed.connect(func() -> void:
		if is_open:
			_refresh_online_buttons())
	NetManager.net_status_changed.connect(func() -> void:
		if is_open:
			_refresh_online_buttons())


func _on_open() -> void:
	_refresh_online_buttons()


## L'état en ligne peut changer pendant la partie (Inviter / fermer la session) : on rafraîchit à chaque ouverture.
func _refresh_online_buttons() -> void:
	var online := NetManager.is_online()
	_save_btn.disabled = online
	_load_btn.disabled = online
	_lobby_info.visible = online
	_copy_btn.visible = false
	if online:
		var l: Dictionary = NetManager.lobby
		var text := "Lobby « %s » : %d / %d joueurs" % [String(l.get("name", "")), NetManager.player_count(), int(l.get("max_players", 0))]
		if NetManager.is_host():
			var addr := NetManager.share_address()
			if addr != "":
				text += "\nAdresse à partager : %s" % addr
			_copy_btn.visible = addr != ""
			var st := NetManager.net_status()
			if st != "":
				text += "\n" + st
		_lobby_info.text = text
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
