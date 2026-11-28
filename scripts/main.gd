extends Node
## Point d'entrée : écran titre -> chargement -> jeu. Gère aussi le retour au menu.

var _title: TitleScreen
var _loading: LoadingScreen
var _world: World
var _ui: UIRoot


var _browser: LobbyBrowser
var _pending_message := ""
var _aborted := false


func _ready() -> void:
	NetManager.lobby_closed.connect(_on_lobby_closed)
	_show_title()


func _show_title() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_title = TitleScreen.new()
	add_child(_title)
	_title.new_game_requested.connect(_start_game.bind(false))
	_title.continue_requested.connect(_start_game.bind(true))
	_title.multiplayer_requested.connect(_open_lobby_browser)
	if _pending_message != "":
		_title.show_message(_pending_message)
		_pending_message = ""


# ------------------------------------------------------------------ multijoueur

func _open_lobby_browser() -> void:
	_title.visible = false
	_browser = LobbyBrowser.new()
	add_child(_browser)
	_browser.back_requested.connect(func() -> void:
		_browser.queue_free()
		_browser = null
		_title.visible = true)
	_browser.host_requested.connect(_host_online)
	_browser.join_requested.connect(_join_online)


## « Créer le lobby » : ce PC devient l'hôte, le monde se génère avec la graine choisie.
func _host_online(opts: Dictionary) -> void:
	var err := NetManager.host_lobby(opts)
	if err != OK:
		_browser.show_error("Impossible de créer le lobby (aucun port UDP libre à partir de %d ?)." % int(opts.get("port", NetManager.DEFAULT_PORT)))
		return
	_browser.queue_free()
	_browser = null
	_start_game(false, {"online": true, "seed": int(opts.get("seed", 20260))})


## Adresses à essayer, dans l'ordre. Même routeur que l'hôte (notre IP publique = la sienne) : l'adresse publique ne
## « reboucle » généralement pas, on essaie donc d'abord l'adresse locale. Sinon, l'adresse publique d'abord.
func _address_candidates(lobby: Dictionary) -> Array[String]:
	var pub := String(lobby.get("address", ""))
	var lan := String(lobby.get("lan", ""))
	var out: Array[String] = []
	if lan != "" and lan != pub and NetManager.nat.own_ip == pub:
		out = [lan, pub]
	elif lan != "" and lan != pub:
		out = [pub, lan]
	else:
		out = [pub]
	return out


func _join_online(lobby: Dictionary, password: String) -> void:
	var port := int(lobby["port"])
	var tried: Array[String] = []
	var last_reason := "Impossible de joindre l'hôte."
	for address in _address_candidates(lobby):
		tried.append("%s:%d" % [address, port])
		_browser.set_busy(true, "Connexion à « %s » via %s:%d ..." % [lobby.get("name", "?"), address, port])
		var err := NetManager.join(address, port, password, NetManager.local_name, NetManager.local_kind)
		if err != OK:
			last_reason = "Adresse invalide ou connexion impossible."
			continue
		var res: Array = await NetManager.join_result
		if _browser == null:
			return
		if bool(res[0]):
			var data: Dictionary = res[2]
			_browser.queue_free()
			_browser = null
			_start_game(false, {"online": true, "seed": int(data["lobby"]["seed"]), "welcome": data})
			return
		last_reason = String(res[1])
		if not (res[2] as Dictionary).get("unreachable", false):
			break      # l'hôte a répondu et refusé (mot de passe, version, lobby plein) : inutile d'essayer une autre adresse
	var text := "Connexion impossible (%s) : %s" % [", ".join(tried), last_reason]
	if last_reason.begins_with("Impossible de joindre") or last_reason.begins_with("Délai"):
		text += "\nLe routeur de l'hôte bloque probablement la connexion (UPnP désactivé / port UDP %d non redirigé / pare-feu)." % port
	_browser.show_error(text)


func _on_lobby_closed(reason: String) -> void:
	if _browser != null:
		# connexion coupée pendant « Rejoindre » depuis la liste : c'est un échec de connexion
		NetManager.join_result.emit(false, reason, {})
		return
	_pending_message = reason
	if _world != null or _loading != null:
		_back_to_title()


# ------------------------------------------------------------------ partie

func _start_game(load_save: bool, opts: Dictionary = {}) -> void:
	var online: bool = bool(opts.get("online", false))
	_aborted = false
	if _title != null:
		_title.queue_free()
		_title = null
	_loading = LoadingScreen.new()
	add_child(_loading)

	var save_data := {}
	var world_seed := int(opts.get("seed", 20260))
	if load_save:
		save_data = SaveManager.read_save(SaveManager.latest_slot())
		world_seed = int(save_data.get("seed", world_seed))
	GameState.new_game(world_seed)
	if online and not load_save:
		for dead_id in (opts.get("welcome", {}) as Dictionary).get("dead_npcs", []):
			GameState.dead_npcs[String(dead_id)] = true      # même état des bandits que chez l'hôte

	_world = World.new()
	add_child(_world)
	var ok: bool = await _world.build(_loading.set_progress)
	if _aborted or _world == null:
		return
	if not ok:
		_loading.show_error("Échec : addon Terrain3D introuvable ou incompatible. Voir README.")
		return
	if online and not NetManager.is_online():
		_pending_message = "Connexion perdue pendant le chargement."
		_back_to_title()
		return

	_ui = UIRoot.new()
	add_child(_ui)
	_ui.overlays.chunk_manager = _world.chunks
	_ui.overlays.site_manager = _world.sites
	_ui.overlays.respawn_requested.connect(_world.player.respawn)
	_ui.quit_to_title_requested.connect(_back_to_title)

	WorldClock.set_time(9.0, 1)
	WorldClock.time_scale = 1.0
	WorldClock.running = true
	WeatherManager.enabled = true
	WeatherManager.set_state(WeatherManager.State.CLEAR, true)
	GameState.in_game = true

	if load_save and not save_data.is_empty():
		SaveManager.apply_save(save_data)
	elif online:
		var welcome: Dictionary = opts.get("welcome", {})
		if not welcome.is_empty():
			NetManager.apply_world(float(welcome["hour"]), int(welcome["day"]), int(welcome["weather"]))
			EventBus.notify.emit("Connecté au lobby « %s ». [T] : chat. La sauvegarde est désactivée en ligne." % String(NetManager.lobby.get("name", "")), 7.0)
		else:
			EventBus.notify.emit("Lobby « %s » ouvert ! Les autres joueurs peuvent vous rejoindre. [T] : chat." % String(NetManager.lobby.get("name", "")), 7.0)
		NetManager.notify_world_ready()
	else:
		EventBus.notify.emit("Bienvenue ! Parle à Aldric, l'ancien du village. [F1] : aide, [H] : siffler le cheval.", 8.0)

	_loading.queue_free()
	_loading = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _back_to_title() -> void:
	_teardown_game(true)
	# La pile d'UI est réinitialisée par GameState.new_game() au prochain démarrage
	_show_title()


## Détruit le monde et l'UI. `close_net` = false pour enchaîner sur une autre session sans couper la connexion.
func _teardown_game(close_net: bool) -> void:
	_aborted = true
	if close_net:
		NetManager.close()
	GameState.in_game = false
	WorldClock.running = false
	WeatherManager.enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _loading != null:
		_loading.queue_free()
		_loading = null
	if _ui != null:
		_ui.queue_free()
		_ui = null
	if _world != null:
		_world.queue_free()
		_world = null
	GameState.player = null
	GameState.horse = null
	GameState.terrain = null
	GameState.world = null
