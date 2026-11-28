class_name JoinPanel
extends UIPanel
## Pause > « Rejoindre » : liste des sessions publiques (celles dont les hôtes ont cliqué sur « Inviter »),
## et connexion directe (adresse + mot de passe) pour les sessions privées.
## L'action de rejoindre est faite par Main (signal) : la partie solo n'est quittée qu'une fois la connexion réussie.

signal join_requested(address: String, port: int, password: String, player_name: String, kind: String)
signal back_requested

var _pseudo: LineEdit
var _kind_opt: OptionButton
var _tabs: TabContainer
var _tree: Tree
var _pwd: LineEdit
var _join_btn: Button
var _refresh_btn: Button
var _d_addr: LineEdit
var _d_port: SpinBox
var _d_pwd: LineEdit
var _direct_btn: Button
var _back_btn: Button
var _status: Label
var _timer: Timer
var _busy := false


func _ready() -> void:
	center_with_size(Vector2(780, 0))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(UIStyle.label("Rejoindre une partie", 28, UIStyle.GOLD))

	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 10)
	root.add_child(id_row)
	id_row.add_child(UIStyle.label("Pseudo :", 16))
	_pseudo = LineEdit.new()
	_pseudo.max_length = NetManager.MAX_NAME
	_pseudo.custom_minimum_size.x = 180
	id_row.add_child(_pseudo)
	id_row.add_child(UIStyle.label("Personnage :", 16))
	_kind_opt = OptionButton.new()
	var idx := 0
	for k in CharacterLib.PLAYER_KINDS:
		_kind_opt.add_item(CharacterLib.PLAYER_KINDS[k])
		_kind_opt.set_item_metadata(idx, k)
		idx += 1
	id_row.add_child(_kind_opt)

	_tabs = TabContainer.new()
	_tabs.custom_minimum_size = Vector2(740, 300)
	root.add_child(_tabs)
	_build_list_tab()
	_build_direct_tab()

	_status = UIStyle.label("", 15, Color(1.0, 0.85, 0.5))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(740, 40)
	root.add_child(_status)

	_back_btn = UIStyle.button("Retour", 200)
	_back_btn.pressed.connect(func() -> void: back_requested.emit())
	root.add_child(_back_btn)

	_timer = Timer.new()
	_timer.wait_time = 10.0
	_timer.timeout.connect(_on_timer)
	add_child(_timer)
	NetManager.lan().list_changed.connect(_render)


func _build_list_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Sessions du réseau local"
	v.add_theme_constant_override("separation", 6)
	_tabs.add_child(v)

	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 10)
	v.add_child(m_row)
	var lan_hint := UIStyle.label("Sessions publiques annoncées sur votre réseau local. Par Internet : onglet « Par adresse ».", 14, Color(0.75, 0.75, 0.75))
	lan_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_row.add_child(lan_hint)
	_refresh_btn = UIStyle.button("Actualiser", 110)
	_refresh_btn.pressed.connect(refresh)
	m_row.add_child(_refresh_btn)

	_tree = Tree.new()
	_tree.columns = 5
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	var titles := ["Session", "Hôte", "Joueurs", "Mot de passe", "Version"]
	var widths := [280, 160, 80, 110, 70]
	for i in titles.size():
		_tree.set_column_title(i, titles[i])
		_tree.set_column_custom_minimum_width(i, widths[i])
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_activated.connect(_join_selected)
	_tree.item_selected.connect(_on_selected)
	v.add_child(_tree)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	row.add_child(UIStyle.label("Mot de passe (si demandé) :", 15))
	_pwd = LineEdit.new()
	_pwd.secret = true
	_pwd.custom_minimum_size.x = 180
	row.add_child(_pwd)
	_join_btn = UIStyle.button("Rejoindre", 160)
	_join_btn.disabled = true
	_join_btn.pressed.connect(_join_selected)
	row.add_child(_join_btn)


func _build_direct_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Par adresse (Internet / privée)"
	v.add_theme_constant_override("separation", 8)
	_tabs.add_child(v)
	_d_addr = LineEdit.new()
	_d_addr.placeholder_text = "ex. 203.0.113.7:24565 ou mon-ami.exemple.org"
	_d_addr.custom_minimum_size.x = 340
	var paste := UIStyle.button("Coller", 90)
	paste.pressed.connect(func() -> void: _d_addr.text = DisplayServer.clipboard_get().strip_edges())
	var addr_box := HBoxContainer.new()
	addr_box.add_child(_d_addr)
	addr_box.add_child(paste)
	_row(v, "Adresse de l'hôte :", addr_box)
	_d_port = SpinBox.new()
	_d_port.min_value = 1024
	_d_port.max_value = 65535
	_d_port.value = NetManager.DEFAULT_PORT
	_row(v, "Port UDP :", _d_port)
	_d_pwd = LineEdit.new()
	_d_pwd.secret = true
	_d_pwd.custom_minimum_size.x = 200
	_row(v, "Mot de passe :", _d_pwd)
	_direct_btn = UIStyle.button("Se connecter", 220)
	_direct_btn.pressed.connect(_direct)
	v.add_child(_direct_btn)
	var hint := UIStyle.label("Pour jouer par Internet : votre ami ouvre une session (Pause > Inviter), copie son adresse « ip:port » et vous l'envoie, " +
		"avec le mot de passe s'il y en a un. Collez-la ici. Fonctionne aussi via un VPN (ZeroTier, Tailscale...).", 14, Color(0.75, 0.75, 0.75))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 720
	v.add_child(hint)


func _row(parent: Control, text: String, field: Control) -> void:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var l := UIStyle.label(text, 16)
	l.custom_minimum_size.x = 190
	r.add_child(l)
	r.add_child(field)
	parent.add_child(r)


# ------------------------------------------------------------------ ouverture / fermeture

func _on_open() -> void:
	_pseudo.text = NetManager.local_name
	for i in _kind_opt.item_count:
		if String(_kind_opt.get_item_metadata(i)) == NetManager.local_kind:
			_kind_opt.select(i)
	_pwd.text = ""
	_d_pwd.text = ""
	_timer.start()
	refresh()


func _on_close() -> void:
	_timer.stop()
	NetManager.lan().stop_listen()


func is_busy() -> bool:
	return _busy


func _on_timer() -> void:
	if is_open and _tabs.current_tab == 0 and not _busy:
		_render()


# ------------------------------------------------------------------ liste

func _apply_identity() -> void:
	NetManager.local_name = NetManager.sanitize_name(_pseudo.text)
	_pseudo.text = NetManager.local_name
	NetManager.local_kind = String(_kind_opt.get_item_metadata(_kind_opt.selected))
	NetManager.save_config()


func refresh() -> void:
	_apply_identity()
	_status.add_theme_color_override("font_color", Color(0.9, 0.9, 0.6))
	_status.text = "Recherche des sessions du réseau local..."
	NetManager.lan().stop_listen()
	var err := NetManager.lan().start_listen()
	if err != OK:
		_status.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		_status.text = "Écoute du réseau local impossible (port UDP %d occupé ?). Utilisez l'onglet « Par adresse »." % LanDiscovery.PORT
		return
	_render()


func _render() -> void:
	if not is_open:
		return
	var lobbies: Array = NetManager.lan().sessions()
	var selected_addr := ""
	var cur := _tree.get_selected()
	if cur != null:
		selected_addr = "%s:%d" % [(cur.get_metadata(0) as Dictionary)["address"], int((cur.get_metadata(0) as Dictionary)["port"])]
	_tree.clear()
	_join_btn.disabled = true
	var root := _tree.create_item()
	for l in lobbies:
		var it := _tree.create_item(root)
		it.set_text(0, String(l.get("name", "?")))
		it.set_text(1, String(l.get("host_name", "?")))
		it.set_text(2, "%d / %d" % [int(l.get("players", 0)), int(l.get("max_players", 0))])
		it.set_text(3, "Oui" if bool(l.get("password", false)) else "Non")
		it.set_text(4, String(l.get("version", "?")))
		it.set_metadata(0, l)
		if selected_addr == "%s:%d" % [l["address"], int(l["port"])]:
			it.select(0)
			_join_btn.disabled = _busy
		if String(l.get("version", "")) != NetManager.GAME_VERSION:
			it.set_custom_color(4, Color(1.0, 0.4, 0.3))
		if int(l.get("players", 0)) >= int(l.get("max_players", 1)):
			it.set_custom_color(2, Color(1.0, 0.4, 0.3))
	_status.add_theme_color_override("font_color", Color(0.7, 0.95, 0.7))
	if lobbies.is_empty():
		_status.text = "Personne n'invite sur ce réseau pour le moment. Par Internet : onglet « Par adresse »."
	else:
		_status.text = "%d session(s) disponible(s)." % lobbies.size()


func _on_selected() -> void:
	_join_btn.disabled = _busy or _tree.get_selected() == null


# ------------------------------------------------------------------ état

func set_busy(busy: bool, text: String = "") -> void:
	_busy = busy
	_back_btn.disabled = busy
	_refresh_btn.disabled = busy
	_direct_btn.disabled = busy
	_join_btn.disabled = busy or _tree.get_selected() == null
	if text != "":
		_status.text = text
		_status.add_theme_color_override("font_color", Color(0.9, 0.9, 0.6))


func show_error(text: String) -> void:
	set_busy(false)
	_status.text = text
	_status.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))


# ------------------------------------------------------------------ actions

func _join_selected() -> void:
	var it := _tree.get_selected()
	if it == null or _busy:
		return
	var l: Dictionary = it.get_metadata(0)
	if String(l.get("version", "")) != NetManager.GAME_VERSION:
		show_error("Version incompatible : la session est en %s, vous êtes en %s." % [l.get("version", "?"), NetManager.GAME_VERSION])
		return
	if int(l.get("players", 0)) >= int(l.get("max_players", 1)):
		show_error("Cette session est pleine.")
		return
	if bool(l.get("password", false)) and _pwd.text == "":
		show_error("Cette session est protégée : saisissez le mot de passe puis rejoignez.")
		_pwd.grab_focus()
		return
	_apply_identity()
	join_requested.emit(String(l["address"]), int(l["port"]), _pwd.text, NetManager.local_name, NetManager.local_kind)


func _direct() -> void:
	if _busy:
		return
	var addr := _d_addr.text.strip_edges()
	var port := int(_d_port.value)
	# « ip:port » accepté (une seule paire de deux-points, donc pas d'IPv6 brute)
	if addr.count(":") == 1:
		var parts := addr.split(":")
		addr = parts[0].strip_edges()
		if parts[1].strip_edges().is_valid_int():
			port = clampi(parts[1].strip_edges().to_int(), 1, 65535)
	if addr == "":
		show_error("Saisissez l'adresse de l'hôte.")
		return
	_apply_identity()
	join_requested.emit(addr, port, _d_pwd.text, NetManager.local_name, NetManager.local_kind)
