class_name InvitePanel
extends UIPanel
## Pause > « Inviter » : ouvre la partie en cours aux autres joueurs (pair à pair : votre PC est l'hôte).
## - Publique : la session apparaît (avec son nom) dans la liste du bouton « Rejoindre » des autres joueurs.
## - Privée : hors liste, protégée par un mot de passe ; on la rejoint par adresse directe.
## Quand une session est déjà ouverte, le panneau affiche son état (adresse à partager, joueurs) et permet de la fermer.

signal host_requested(opts: Dictionary)
signal back_requested

var _form: VBoxContainer
var _info: VBoxContainer
var _pseudo: LineEdit
var _name_edit: LineEdit
var _vis: OptionButton
var _pwd_row: HBoxContainer
var _pwd: LineEdit
var _max: SpinBox
var _port: SpinBox
var _error: Label
var _open_btn: Button

var _info_title: Label
var _info_kind: Label
var _info_players: Label
var _info_addr: Label
var _info_status: Label
var _copy_btn: Button


func _ready() -> void:
	center_with_size(Vector2(620, 0))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(UIStyle.label("Inviter des joueurs", 28, UIStyle.GOLD))

	_form = VBoxContainer.new()
	_form.add_theme_constant_override("separation", 8)
	root.add_child(_form)
	_build_form()

	_info = VBoxContainer.new()
	_info.add_theme_constant_override("separation", 8)
	_info.visible = false
	root.add_child(_info)
	_build_info()

	NetManager.players_changed.connect(_on_net_changed)
	NetManager.upnp_status.connect(_on_net_status)
	NetManager.master_status.connect(_on_net_status)


# ------------------------------------------------------------------ construction

func _row(parent: Control, text: String, field: Control) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var l := UIStyle.label(text, 16)
	l.custom_minimum_size.x = 190
	r.add_child(l)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(field)
	parent.add_child(r)
	return r


func _spin(min_v: float, max_v: float, value: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.value = value
	return s


func _hint(text: String) -> Label:
	var h := UIStyle.label(text, 14, Color(0.75, 0.75, 0.75))
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.custom_minimum_size.x = 560
	return h


func _build_form() -> void:
	_pseudo = LineEdit.new()
	_pseudo.max_length = NetManager.MAX_NAME
	_row(_form, "Votre pseudo :", _pseudo)

	_name_edit = LineEdit.new()
	_name_edit.max_length = 40
	_name_edit.placeholder_text = "Nom de la session"
	_row(_form, "Nom de la session :", _name_edit)

	_vis = OptionButton.new()
	_vis.add_item("Publique : visible dans la liste (réseau local)")
	_vis.add_item("Privée : hors liste, mot de passe demandé")
	_vis.item_selected.connect(_on_vis_changed)
	_row(_form, "Visibilité :", _vis)

	_pwd = LineEdit.new()
	_pwd.secret = true
	_pwd.placeholder_text = "Mot de passe à donner à vos amis"
	_pwd_row = _row(_form, "Mot de passe :", _pwd)

	_max = _spin(2, 16, 8)
	_row(_form, "Joueurs maximum :", _max)
	_port = _spin(1024, 65535, NetManager.DEFAULT_PORT)
	_row(_form, "Port UDP :", _port)

	_form.add_child(_hint("Votre PC héberge la partie (vous continuez à jouer), sans serveur : les autres se connectent directement à vous. " +
		"Publique : la session apparaît dans la liste « Rejoindre » des joueurs du même réseau local. Par Internet, envoyez votre adresse " +
		"(donnée une fois la session ouverte) à vos amis. Le jeu essaie d'ouvrir le port automatiquement (UPnP). " +
		"Votre progression solo est sauvegardée avant l'ouverture."))

	_error = UIStyle.label("", 15, Color(1.0, 0.45, 0.35))
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.custom_minimum_size.x = 560
	_form.add_child(_error)

	_open_btn = UIStyle.button("Ouvrir la session", 300)
	_open_btn.pressed.connect(_confirm)
	_form.add_child(_open_btn)
	var back := UIStyle.button("Retour", 300)
	back.pressed.connect(func() -> void: back_requested.emit())
	_form.add_child(back)
	_on_vis_changed(0)


func _build_info() -> void:
	_info_title = UIStyle.label("", 20, UIStyle.GOLD)
	_info.add_child(_info_title)
	_info_kind = _hint("")
	_info.add_child(_info_kind)
	_info_players = UIStyle.label("", 16)
	_info.add_child(_info_players)
	_info_addr = _hint("")
	_info.add_child(_info_addr)
	_copy_btn = UIStyle.button("Copier l'adresse", 300)
	_copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(NetManager.share_address())
		EventBus.notify.emit("Adresse copiée : envoyez-la à vos amis.", 3.0))
	_info.add_child(_copy_btn)
	_info_status = _hint("")
	_info.add_child(_info_status)
	var cont := UIStyle.button("Continuer la partie", 300)
	cont.pressed.connect(close)
	_info.add_child(cont)
	var stop := UIStyle.button("Fermer la session", 300)
	stop.pressed.connect(_close_session)
	_info.add_child(stop)


# ------------------------------------------------------------------ vues

func _on_open() -> void:
	refresh_view()


## Formulaire si aucune session n'est ouverte, état de la session sinon.
func refresh_view() -> void:
	var hosting := NetManager.is_host()
	_form.visible = not hosting
	_info.visible = hosting
	if hosting:
		_update_info()
		return
	_error.text = ""
	_open_btn.disabled = false
	_pseudo.text = NetManager.local_name
	if _name_edit.text.strip_edges() == "":
		_name_edit.text = "Partie de %s" % NetManager.local_name


func show_error(text: String) -> void:
	_error.text = text
	_open_btn.disabled = false


func _on_vis_changed(idx: int) -> void:
	_pwd_row.visible = idx == 1


func _update_info() -> void:
	var l: Dictionary = NetManager.lobby
	_info_title.text = "« %s »" % String(l.get("name", ""))
	if bool(l.get("public", false)):
		_info_kind.text = "Session publique : visible dans la liste « Rejoindre » du réseau local. Par Internet, envoyez l'adresse ci-dessous."
	else:
		_info_kind.text = "Session privée : hors liste. Envoyez l'adresse et le mot de passe à vos amis (Rejoindre > Connexion directe)."
	_info_players.text = "Joueurs : %d / %d" % [NetManager.player_count(), int(l.get("max_players", 0))]
	var addr := NetManager.share_address()
	_copy_btn.visible = addr != ""
	if addr != "":
		_info_addr.text = "Adresse à partager : %s" % addr
	else:
		_info_addr.text = "Adresse : votre IP publique (cherchez « mon IP » sur Internet) + le port %d. Même réseau : votre IP locale." % int(l.get("port", NetManager.DEFAULT_PORT))
	var lines: Array[String] = []
	if NetManager.upnp_status_text != "":
		lines.append(NetManager.upnp_status_text)
	if bool(l.get("public", false)) and NetManager.master_status_text != "":
		lines.append(NetManager.master_status_text)
	if addr == "":
		lines.append("Sans UPnP, votre IP publique n'est pas détectable ici : cherchez « mon IP » sur Internet et redirigez le port UDP %d sur votre box." % int(l.get("port", NetManager.DEFAULT_PORT)))
	_info_status.text = "\n".join(lines)


func _on_net_changed() -> void:
	if is_open and NetManager.is_host():
		_update_info()


func _on_net_status(_ok: bool, _text: String) -> void:
	_on_net_changed()


# ------------------------------------------------------------------ actions

func _confirm() -> void:
	var is_public := _vis.selected == 0
	var pwd := _pwd.text
	if not is_public and pwd == "":
		show_error("Une session privée demande un mot de passe.")
		_pwd.grab_focus()
		return
	NetManager.local_name = NetManager.sanitize_name(_pseudo.text)
	NetManager.save_config()
	var nm := _name_edit.text.strip_edges()
	if nm == "":
		nm = "Partie de %s" % NetManager.local_name
	_error.text = ""
	_open_btn.disabled = true
	host_requested.emit({
		"name": nm,
		"password": "" if is_public else pwd,
		"max_players": int(_max.value),
		"port": int(_port.value),
		"public": is_public,
		"host_name": NetManager.local_name,
	})


func _close_session() -> void:
	NetManager.close()
	EventBus.notify.emit("Session fermée : la partie continue en solo.", 4.0)
	close()
