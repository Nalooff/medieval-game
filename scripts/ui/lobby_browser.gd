class_name LobbyBrowser
extends Control
## Écran « Multijoueur » : à gauche la liste des lobbys ouverts (réseau local + Internet, trouvés automatiquement :
## personne ne tape d'adresse IP), à droite la création d'un lobby. Une petite zone « connexion directe » sert pour
## un VPN ou un hôte qui n'apparaît pas dans la liste.
## Les listes viennent de NetManager.directory (LAN) et NetManager.board (Internet), voir scripts/net/.
## Les actions réelles sont faites par Main (signaux) : cet écran ne fait que les demander.

signal back_requested
signal host_requested(opts: Dictionary)
## `lobby` = entrée de liste {name, address, port, lan?, ...}, `password` = mot de passe saisi (peut être vide).
signal join_requested(lobby: Dictionary, password: String)

const REFRESH_EVERY := 0.4
const BOARD_REFRESH_EVERY := 15.0

var _name_edit: LineEdit
var _kind_opt: OptionButton
var _tree: Tree
var _join_btn: Button
var _refresh_btn: Button
var _join_pwd: LineEdit
var _status: Label
var _create_btn: Button
var _direct_btn: Button
var _back_btn: Button

# formulaire « Créer »
var _c_name: LineEdit
var _c_pwd: LineEdit
var _c_max: SpinBox
var _c_seed: SpinBox
var _c_port: SpinBox
# connexion directe
var _d_addr: LineEdit
var _d_pwd: LineEdit

var _selected_id := -1
var _signature := ""
var _refresh_timer := 0.0
var _board_timer := BOARD_REFRESH_EVERY
var _busy := false
var _error_shown := false      # un message d'erreur reste affiché tant que le joueur n'agit pas (la liste ne l'écrase pas)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.06)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.panel_box(0.96))
	UIStyle.center(panel)
	panel.custom_minimum_size = Vector2(1000, 600)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	var title := UIStyle.label("MULTIJOUEUR", 32, UIStyle.GOLD)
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

	# --- liste (gauche) | création (droite)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	cols.add_child(_build_list_column())
	cols.add_child(VSeparator.new())
	cols.add_child(_build_create_column())

	_status = UIStyle.label("", 15, Color(1.0, 0.85, 0.5))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 44
	root.add_child(_status)

	_back_btn = UIStyle.button("Retour", 160)
	_back_btn.pressed.connect(func() -> void: back_requested.emit())
	root.add_child(_back_btn)

	NetManager.board.refreshed.connect(_on_board_refreshed)
	var err := NetManager.directory.listen()
	if err != OK:
		_set_status("Impossible de chercher les lobbys du réseau local (port UDP %d occupé, erreur %d). Vous pouvez quand même créer un lobby." % [LobbyDirectory.DISCOVERY_PORT, err], true)
	NetManager.board.refresh()
	NetManager.nat.detect_own_ip()    # permet de repérer les lobbys de notre propre réseau (à joindre par leur adresse locale)
	_rebuild_list()


func _exit_tree() -> void:
	NetManager.directory.stop_listening()
	if NetManager.board.refreshed.is_connected(_on_board_refreshed):
		NetManager.board.refreshed.disconnect(_on_board_refreshed)


# ------------------------------------------------------------------ construction

func _build_list_column() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var t := UIStyle.label("Lobbys ouverts", 22, UIStyle.GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	_refresh_btn = UIStyle.button("Actualiser", 120)
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	head.add_child(_refresh_btn)

	_tree = Tree.new()
	_tree.columns = 5
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	var titles := ["Lobby", "Hôte", "Joueurs", "Mot de passe", "Origine"]
	var widths := [220, 130, 70, 100, 80]
	for i in titles.size():
		_tree.set_column_title(i, titles[i])
		_tree.set_column_custom_minimum_width(i, widths[i])
	_tree.set_column_expand(0, true)
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_selected.connect(_on_selected)
	_tree.item_activated.connect(_join_selected)
	v.add_child(_tree)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	row.add_child(UIStyle.label("Mot de passe :", 15))
	_join_pwd = LineEdit.new()
	_join_pwd.secret = true
	_join_pwd.placeholder_text = "(si le lobby en demande un)"
	_join_pwd.custom_minimum_size.x = 210
	row.add_child(_join_pwd)
	_join_btn = UIStyle.button("Rejoindre", 150)
	_join_btn.disabled = true
	_join_btn.pressed.connect(_join_selected)
	row.add_child(_join_btn)

	# connexion directe (VPN, hôte absent de la liste)
	var dtitle := UIStyle.label("Connexion directe (VPN, ami non listé)", 14, Color(0.75, 0.75, 0.75))
	v.add_child(dtitle)
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 8)
	v.add_child(drow)
	_d_addr = LineEdit.new()
	_d_addr.placeholder_text = "ip:port  (ex. 203.0.113.7:24565)"
	_d_addr.custom_minimum_size.x = 230
	drow.add_child(_d_addr)
	_d_pwd = LineEdit.new()
	_d_pwd.secret = true
	_d_pwd.placeholder_text = "mot de passe"
	_d_pwd.custom_minimum_size.x = 130
	drow.add_child(_d_pwd)
	_direct_btn = UIStyle.button("Se connecter", 130)
	_direct_btn.pressed.connect(_direct)
	drow.add_child(_direct_btn)
	return v


func _spin(min_v: float, max_v: float, value: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.value = value
	s.custom_minimum_size.x = 150
	return s


func _row(parent: Control, text: String, field: Control) -> void:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	var l := UIStyle.label(text, 15)
	l.custom_minimum_size.x = 120
	r.add_child(l)
	r.add_child(field)
	parent.add_child(r)


func _build_create_column() -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 340
	v.add_theme_constant_override("separation", 8)
	v.add_child(UIStyle.label("Créer un lobby", 22, UIStyle.GOLD))
	_c_name = LineEdit.new()
	_c_name.text = "Lobby de %s" % NetManager.local_name
	_c_name.max_length = 40
	_c_name.custom_minimum_size.x = 200
	_row(v, "Nom :", _c_name)
	_c_pwd = LineEdit.new()
	_c_pwd.secret = true
	_c_pwd.placeholder_text = "(aucun : lobby ouvert)"
	_c_pwd.custom_minimum_size.x = 200
	_row(v, "Mot de passe :", _c_pwd)
	_c_max = _spin(2, 16, 8)
	_row(v, "Joueurs max :", _c_max)
	_c_seed = _spin(1, 2147483647, GameState.world_seed)
	_row(v, "Graine du monde :", _c_seed)
	_c_port = _spin(1024, 65535, NetManager.DEFAULT_PORT)
	_row(v, "Port UDP :", _c_port)
	var hint := UIStyle.label("Votre PC héberge la partie (vous jouez aussi). Le lobby apparaît dans la liste du réseau local et sur Internet. " +
		"Le jeu essaie d'ouvrir le port tout seul (UPnP) ; sinon redirigez le port UDP vers votre PC. Un mot de passe affiche un cadenas.", 13, Color(0.75, 0.75, 0.75))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 330
	v.add_child(hint)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	_create_btn = UIStyle.button("Créer le lobby", 330)
	_create_btn.pressed.connect(_create)
	v.add_child(_create_btn)
	return v


# ------------------------------------------------------------------ liste

func _process(dt: float) -> void:
	_refresh_timer -= dt
	if _refresh_timer > 0.0:
		return
	_refresh_timer = REFRESH_EVERY
	_board_timer -= REFRESH_EVERY
	if _board_timer <= 0.0:
		_board_timer = BOARD_REFRESH_EVERY
		NetManager.board.refresh()   # liste Internet : toutes les 15 s (et via « Actualiser »)
	if not _busy:
		_rebuild_list()


func _rebuild_list() -> void:
	var lobbies := NetManager.all_lobbies()
	var sig := JSON.stringify(lobbies) + str(_selected_id)
	if sig == _signature:
		return
	_signature = sig
	_tree.clear()
	var root := _tree.create_item()
	for l in lobbies:
		var it := _tree.create_item(root)
		it.set_text(0, String(l["name"]))
		it.set_text(1, String(l["host"]))
		it.set_text(2, "%d / %d" % [int(l["players"]), int(l["max"])])
		it.set_text(3, "Oui" if bool(l["private"]) else "Non")
		it.set_text(4, "Internet" if String(l.get("source", "")) == "internet" else "LAN")
		it.set_metadata(0, int(l["id"]))
		if String(l.get("version", "")) != NetManager.GAME_VERSION:
			it.set_custom_color(0, Color(1.0, 0.45, 0.35))
			it.set_tooltip_text(0, "Version incompatible : %s (vous : %s)" % [l.get("version", "?"), NetManager.GAME_VERSION])
		if int(l["players"]) >= int(l["max"]):
			it.set_custom_color(2, Color(1.0, 0.45, 0.35))
		if int(l["id"]) == _selected_id:
			it.select(0)
	if _find(_selected_id).is_empty():
		_selected_id = -1
		_join_btn.disabled = true
	if _error_shown:
		return
	if lobbies.is_empty():
		_set_status("Aucun lobby ouvert pour le moment. Créez le vôtre, ou appuyez sur Actualiser. " + NetManager.board.status)
	elif lobbies.size() == 1:
		_set_status("1 lobby ouvert. Double-cliquez pour le rejoindre.")
	else:
		_set_status("%d lobbys ouverts. Double-cliquez pour en rejoindre un." % lobbies.size())


func _find(id: int) -> Dictionary:
	for l in NetManager.all_lobbies():
		if int(l["id"]) == id:
			return l
	return {}


func _on_board_refreshed() -> void:
	_signature = ""


func _on_selected() -> void:
	var it := _tree.get_selected()
	if it == null:
		return
	_selected_id = int(it.get_metadata(0))
	_join_btn.disabled = _busy


func _on_refresh_pressed() -> void:
	NetManager.directory.clear()
	NetManager.board.refresh()
	_signature = ""
	_set_status("Recherche...")


# ------------------------------------------------------------------ état

func _set_status(text: String, error: bool = false) -> void:
	_error_shown = error
	_status.text = text
	_status.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if error else Color(0.9, 0.9, 0.6))


## Pendant une tentative de connexion : on bloque les boutons.
func set_busy(busy: bool, text: String = "") -> void:
	_busy = busy
	_create_btn.disabled = busy
	_direct_btn.disabled = busy
	_refresh_btn.disabled = busy
	_back_btn.disabled = busy
	_join_btn.disabled = busy or _selected_id < 0
	if text != "":
		_set_status(text)


func show_error(text: String) -> void:
	set_busy(false)
	_set_status(text, true)


func is_busy() -> bool:
	return _busy


# ------------------------------------------------------------------ actions

func _apply_identity() -> void:
	_error_shown = false
	NetManager.local_name = NetManager.sanitize_name(_name_edit.text)
	_name_edit.text = NetManager.local_name
	NetManager.local_kind = String(_kind_opt.get_item_metadata(_kind_opt.selected))
	NetManager.save_config()


func _join_selected() -> void:
	if _busy:
		return
	var l := _find(_selected_id)
	if l.is_empty():
		return
	if String(l.get("version", "")) != NetManager.GAME_VERSION:
		show_error("Version incompatible : le lobby est en %s, vous êtes en %s." % [l.get("version", "?"), NetManager.GAME_VERSION])
		return
	if int(l["players"]) >= int(l["max"]):
		show_error("Ce lobby est plein.")
		return
	if bool(l["private"]) and _join_pwd.text == "":
		show_error("Ce lobby est protégé : saisissez le mot de passe puis rejoignez.")
		_join_pwd.grab_focus()
		return
	_apply_identity()
	join_requested.emit(l, _join_pwd.text)


func _direct() -> void:
	if _busy:
		return
	var addr := _d_addr.text.strip_edges()
	var port := NetManager.DEFAULT_PORT
	# « ip:port » accepté (une seule paire de deux-points, donc pas d'IPv6 brute)
	if addr.count(":") == 1:
		var parts := addr.split(":")
		addr = parts[0].strip_edges()
		if parts[1].strip_edges().is_valid_int():
			port = clampi(parts[1].strip_edges().to_int(), 1, 65535)
	if addr == "":
		show_error("Saisissez l'adresse de l'hôte (ip:port).")
		return
	_apply_identity()
	join_requested.emit({"name": addr, "address": addr, "port": port, "lan": "", "source": "direct"}, _d_pwd.text)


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
		"host_name": NetManager.local_name,
		"host_kind": NetManager.local_kind,
	})
