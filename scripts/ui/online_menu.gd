class_name OnlineMenu
extends Control
## Menu « Jouer en ligne » : liste des lobbys (serveur maître), création d'un lobby hébergé sur son PC,
## connexion directe par adresse, aide réseau. Les actions réelles sont faites par Main (signaux).

signal back_requested
signal host_requested(opts: Dictionary)
signal join_requested(address: String, port: int, password: String)

var _name_edit: LineEdit
var _kind_opt: OptionButton
var _master_edit: LineEdit
var _status: Label
var _tabs: TabContainer
var _tree: Tree
var _join_btn: Button
var _join_pwd: LineEdit
var _refresh_btn: Button
var _lobbies: Array = []
var _timer: Timer
var _busy := false
var _create_btn: Button
var _direct_btn: Button

# onglet « Créer »
var _c_name: LineEdit
var _c_pwd: LineEdit
var _c_max: SpinBox
var _c_port: SpinBox
var _c_seed: SpinBox
var _c_public: CheckBox
# onglet « Direct »
var _d_addr: LineEdit
var _d_port: SpinBox
var _d_pwd: LineEdit


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.06)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel_box(0.96))
	UIStyle.center(panel)
	panel.custom_minimum_size = Vector2(900, 600)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	var title := UIStyle.label("JOUER EN LIGNE", 32, UIStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	# --- identité
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 10)
	root.add_child(id_row)
	id_row.add_child(UIStyle.label("Pseudo :", 16))
	_name_edit = LineEdit.new()
	_name_edit.text = NetManager.local_name
	_name_edit.max_length = NetManager.MAX_NAME
	_name_edit.custom_minimum_size.x = 200
	id_row.add_child(_name_edit)
	id_row.add_child(UIStyle.label("Personnage :", 16))
	_kind_opt = OptionButton.new()
	var idx := 0
	for k in CharacterLib.PLAYER_KINDS:
		_kind_opt.add_item(CharacterLib.PLAYER_KINDS[k])
		_kind_opt.set_item_metadata(idx, k)
		if k == NetManager.local_kind:
			_kind_opt.select(idx)
		idx += 1
	id_row.add_child(_kind_opt)

	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 10)
	root.add_child(m_row)
	m_row.add_child(UIStyle.label("Serveur maître :", 16))
	_master_edit = LineEdit.new()
	_master_edit.text = NetManager.master_url
	_master_edit.placeholder_text = "http://adresse-du-serveur-maitre:8787"
	_master_edit.custom_minimum_size.x = 420
	m_row.add_child(_master_edit)
	var test_btn := UIStyle.button("Actualiser", 110)
	test_btn.pressed.connect(refresh)
	m_row.add_child(test_btn)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)
	_build_list_tab()
	_build_create_tab()
	_build_direct_tab()
	_build_help_tab()

	_status = UIStyle.label("", 15, Color(1.0, 0.85, 0.5))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 40
	root.add_child(_status)

	var back := UIStyle.button("Retour", 160)
	back.pressed.connect(func(): back_requested.emit())
	root.add_child(back)

	_timer = Timer.new()
	_timer.wait_time = 10.0
	_timer.timeout.connect(func(): if visible and _tabs.current_tab == 0 and not _busy: refresh())
	add_child(_timer)
	_timer.start()
	NetManager.lobby_client().list_received.connect(_on_list)
	refresh()


func _exit_tree() -> void:
	var lc := NetManager.lobby_client()
	if lc != null and lc.list_received.is_connected(_on_list):
		lc.list_received.disconnect(_on_list)


# ------------------------------------------------------------------ onglets

func _build_list_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Lobbys disponibles"
	v.add_theme_constant_override("separation", 6)
	_tabs.add_child(v)
	_tree = Tree.new()
	_tree.columns = 6
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	var titles := ["Lobby", "Hôte", "Joueurs", "Mot de passe", "Version", "Adresse"]
	var widths := [260, 150, 80, 100, 70, 160]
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
	row.add_child(UIStyle.label("Mot de passe du lobby :", 15))
	_join_pwd = LineEdit.new()
	_join_pwd.secret = true
	_join_pwd.custom_minimum_size.x = 200
	row.add_child(_join_pwd)
	_join_btn = UIStyle.button("Rejoindre", 160)
	_join_btn.disabled = true
	_join_btn.pressed.connect(_join_selected)
	row.add_child(_join_btn)


func _spin(min_v: float, max_v: float, value: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.value = value
	s.custom_minimum_size.x = 140
	return s


func _row(parent: Control, text: String, field: Control) -> void:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var l := UIStyle.label(text, 16)
	l.custom_minimum_size.x = 230
	r.add_child(l)
	r.add_child(field)
	parent.add_child(r)


func _build_create_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Créer un lobby"
	v.add_theme_constant_override("separation", 8)
	_tabs.add_child(v)
	_c_name = LineEdit.new()
	_c_name.text = "Lobby de %s" % NetManager.local_name
	_c_name.max_length = 40
	_c_name.custom_minimum_size.x = 320
	_row(v, "Nom du lobby :", _c_name)
	_c_pwd = LineEdit.new()
	_c_pwd.secret = true
	_c_pwd.placeholder_text = "(aucun)"
	_c_pwd.custom_minimum_size.x = 200
	_row(v, "Mot de passe (optionnel) :", _c_pwd)
	_c_max = _spin(2, 16, 8)
	_row(v, "Joueurs maximum :", _c_max)
	_c_port = _spin(1024, 65535, NetManager.DEFAULT_PORT)
	_row(v, "Port UDP du jeu :", _c_port)
	_c_seed = _spin(1, 2147483647, GameState.world_seed)
	_row(v, "Graine du monde :", _c_seed)
	_c_public = CheckBox.new()
	_c_public.text = "Publier dans la liste des lobbys (serveur maître)"
	_c_public.button_pressed = true
	v.add_child(_c_public)
	var hint := UIStyle.label("Votre PC sera le serveur : les autres joueurs se connectent à votre adresse IP publique sur le port UDP choisi. Le jeu essaie d'ouvrir ce port automatiquement (UPnP) ; sinon redirigez-le sur votre box (voir l'onglet Aide).", 14, Color(0.75, 0.75, 0.75))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 820
	v.add_child(hint)
	_create_btn = UIStyle.button("Créer le lobby et lancer la partie", 360)
	_create_btn.pressed.connect(_create)
	v.add_child(_create_btn)


func _build_direct_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Connexion directe"
	v.add_theme_constant_override("separation", 8)
	_tabs.add_child(v)
	_d_addr = LineEdit.new()
	_d_addr.placeholder_text = "ex. 203.0.113.7 ou mon-serveur.exemple.org"
	_d_addr.custom_minimum_size.x = 320
	_row(v, "Adresse de l'hôte :", _d_addr)
	_d_port = _spin(1024, 65535, NetManager.DEFAULT_PORT)
	_row(v, "Port UDP :", _d_port)
	_d_pwd = LineEdit.new()
	_d_pwd.secret = true
	_d_pwd.custom_minimum_size.x = 200
	_row(v, "Mot de passe :", _d_pwd)
	_direct_btn = UIStyle.button("Se connecter", 220)
	_direct_btn.pressed.connect(_direct)
	v.add_child(_direct_btn)
	var hint := UIStyle.label("Utile entre amis (sans serveur maître) ou via un VPN (ZeroTier, Tailscale, Radmin...).", 14, Color(0.75, 0.75, 0.75))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 820
	v.add_child(hint)


func _build_help_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Aide"
	_tabs.add_child(v)
	var t := UIStyle.label(
		"Comment ça marche ?\n\n" +
		"• Le créateur du lobby héberge la partie sur son PC (il joue aussi). Les autres rejoignent via la liste ou par adresse directe.\n" +
		"• Chacun garde son propre inventaire, ses quêtes et ses coffres ; le monde, l'heure, la météo, les autres joueurs et les ennemis (bandits) sont partagés.\n" +
		"• La sauvegarde est désactivée en ligne.\n\n" +
		"Pour héberger depuis Internet : le port UDP du lobby (24565 par défaut) doit être joignable. Le jeu tente l'UPnP ; si votre routeur refuse, " +
		"redirigez le port UDP vers votre PC (ou utilisez un VPN comme ZeroTier / Tailscale et la connexion directe).\n\n" +
		"La liste des lobbys vient d'un serveur maître (script server/master_server.py, Python 3) à héberger sur une machine publique ; " +
		"saisissez son URL ci-dessus. Sans lui, la connexion directe fonctionne toujours.", 15)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size.x = 840
	v.add_child(t)


# ------------------------------------------------------------------ actions

func _apply_identity() -> void:
	NetManager.local_name = NetManager.sanitize_name(_name_edit.text)
	_name_edit.text = NetManager.local_name
	NetManager.local_kind = String(_kind_opt.get_item_metadata(_kind_opt.selected))
	NetManager.master_url = LobbyClient.normalize_url(_master_edit.text)
	NetManager.save_config()


func set_busy(busy: bool, text: String = "") -> void:
	_busy = busy
	for b in [_join_btn, _create_btn, _direct_btn]:
		if b != null:
			b.disabled = busy or (b == _join_btn and _tree.get_selected() == null)
	if text != "":
		_status.text = text
		_status.add_theme_color_override("font_color", Color(0.9, 0.9, 0.6))


func show_error(text: String) -> void:
	set_busy(false)
	_status.text = text
	_status.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))


func refresh() -> void:
	_apply_identity()
	_status.add_theme_color_override("font_color", Color(0.9, 0.9, 0.6))
	_status.text = "Recherche des lobbys..."
	NetManager.lobby_client().fetch_list(NetManager.master_url)


func _on_list(ok: bool, lobbies: Array, error: String) -> void:
	_tree.clear()
	_join_btn.disabled = true
	if not ok:
		_lobbies = []
		_status.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		_status.text = "%s. Vous pouvez quand même utiliser la connexion directe." % error
		return
	_lobbies = lobbies
	var root := _tree.create_item()
	for l in lobbies:
		var it := _tree.create_item(root)
		it.set_text(0, String(l.get("name", "?")))
		it.set_text(1, String(l.get("host_name", "?")))
		it.set_text(2, "%d / %d" % [int(l.get("players", 0)), int(l.get("max_players", 0))])
		it.set_text(3, "Oui" if bool(l.get("password", false)) else "Non")
		it.set_text(4, String(l.get("version", "?")))
		it.set_text(5, "%s:%d" % [l.get("address", "?"), int(l.get("port", 0))])
		it.set_metadata(0, l)
		if String(l.get("version", "")) != NetManager.GAME_VERSION:
			it.set_custom_color(4, Color(1.0, 0.4, 0.3))
		if int(l.get("players", 0)) >= int(l.get("max_players", 1)):
			it.set_custom_color(2, Color(1.0, 0.4, 0.3))
	_status.add_theme_color_override("font_color", Color(0.7, 0.95, 0.7))
	_status.text = "%d lobby(s) disponible(s)." % lobbies.size() if not lobbies.is_empty() else "Aucun lobby pour le moment : créez le vôtre !"


func _on_selected() -> void:
	_join_btn.disabled = _busy or _tree.get_selected() == null


func _join_selected() -> void:
	var it := _tree.get_selected()
	if it == null or _busy:
		return
	var l: Dictionary = it.get_metadata(0)
	if String(l.get("version", "")) != NetManager.GAME_VERSION:
		show_error("Version incompatible : le lobby est en %s, vous êtes en %s." % [l.get("version", "?"), NetManager.GAME_VERSION])
		return
	if int(l.get("players", 0)) >= int(l.get("max_players", 1)):
		show_error("Ce lobby est plein.")
		return
	if bool(l.get("password", false)) and _join_pwd.text == "":
		show_error("Ce lobby est protégé : saisissez le mot de passe puis rejoignez.")
		_join_pwd.grab_focus()
		return
	_apply_identity()
	join_requested.emit(String(l["address"]), int(l["port"]), _join_pwd.text)


func _direct() -> void:
	if _busy:
		return
	if _d_addr.text.strip_edges() == "":
		show_error("Saisissez l'adresse de l'hôte.")
		return
	_apply_identity()
	join_requested.emit(_d_addr.text.strip_edges(), int(_d_port.value), _d_pwd.text)


func _create() -> void:
	if _busy:
		return
	_apply_identity()
	host_requested.emit({
		"name": _c_name.text.strip_edges(),
		"password": _c_pwd.text,
		"max_players": int(_c_max.value),
		"port": int(_c_port.value),
		"seed": int(_c_seed.value),
		"public": _c_public.button_pressed,
		"master_url": NetManager.master_url,
		"host_name": NetManager.local_name,
		"host_kind": NetManager.local_kind,
	})
