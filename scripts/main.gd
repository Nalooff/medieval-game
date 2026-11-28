extends Node
## Point d'entrée : écran titre -> chargement -> jeu. Gère aussi le retour au menu.

var _title: TitleScreen
var _loading: LoadingScreen
var _world: World
var _ui: UIRoot


var _online_menu: OnlineMenu
var _pending_message := ""
var _aborted := false
var _joining := false


func _ready() -> void:
	NetManager.lobby_closed.connect(_on_lobby_closed)
	_show_title()


func _show_title() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_title = TitleScreen.new()
	add_child(_title)
	_title.new_game_requested.connect(_start_game.bind(false))
	_title.continue_requested.connect(_start_game.bind(true))
	_title.online_requested.connect(_open_online_menu)
	if _pending_message != "":
		_title.show_message(_pending_message)
		_pending_message = ""


# ------------------------------------------------------------------ en ligne

func _open_online_menu() -> void:
	_title.visible = false
	_online_menu = OnlineMenu.new()
	add_child(_online_menu)
	_online_menu.back_requested.connect(func():
		_online_menu.queue_free()
		_online_menu = null
		_title.visible = true)
	_online_menu.host_requested.connect(_host_online)
	_online_menu.join_requested.connect(_join_online)


func _host_online(opts: Dictionary) -> void:
	var err := NetManager.host_lobby(opts)
	if err != OK:
		_online_menu.show_error("Impossible de créer le lobby (le port UDP %d est-il déjà utilisé ?)." % int(opts.get("port", NetManager.DEFAULT_PORT)))
		return
	_online_menu.queue_free()
	_online_menu = null
	_start_game(false, {"online": true, "seed": int(opts.get("seed", 20260))})


func _join_online(address: String, port: int, password: String) -> void:
	_online_menu.set_busy(true, "Connexion à %s:%d ..." % [address, port])
	var err := NetManager.join(address, port, password, NetManager.local_name, NetManager.local_kind)
	if err != OK:
		_online_menu.show_error("Adresse invalide ou connexion impossible.")
		return
	var res: Array = await NetManager.join_result
	if _online_menu == null:
		return
	if not bool(res[0]):
		_online_menu.show_error(String(res[1]))
		return
	var data: Dictionary = res[2]
	_online_menu.queue_free()
	_online_menu = null
	_start_game(false, {"online": true, "seed": int(data["lobby"]["seed"]), "welcome": data})


## Pause > Inviter : la partie en cours devient une session hébergée (même monde, même graine).
func _host_in_game(opts: Dictionary) -> void:
	if _world == null or _ui == null or NetManager.is_online():
		return
	SaveManager.save_game("auto", true)       # la sauvegarde est désactivée une fois en ligne : on fige la progression solo
	opts["seed"] = GameState.world_seed
	opts["host_kind"] = "Knight"              # le joueur local est déjà construit en chevalier
	var err := NetManager.host_lobby(opts)
	if err != OK:
		_ui.invite_panel.show_error("Impossible d'ouvrir le port UDP %d (déjà utilisé ?)." % int(opts.get("port", NetManager.DEFAULT_PORT)))
		return
	NetManager.notify_world_ready()
	_ui.invite_panel.refresh_view()
	EventBus.notify.emit("Session « %s » ouverte ! Les autres joueurs peuvent vous rejoindre. [T] : chat. La sauvegarde est désactivée en ligne." % String(NetManager.lobby.get("name", "")), 7.0)


## Pause > Rejoindre : on se connecte d'abord ; la partie solo n'est remplacée qu'en cas de succès.
func _join_from_game(address: String, port: int, password: String, player_name: String, kind: String) -> void:
	if _world == null or _ui == null or NetManager.is_online() or _joining:
		return
	_joining = true
	_ui.join_panel.set_busy(true, "Connexion à %s:%d ..." % [address, port])
	SaveManager.save_game("auto", true)       # progression solo conservée dans l'emplacement « auto » (Continuer)
	var err := NetManager.join(address, port, password, player_name, kind)
	if err != OK:
		_joining = false
		_ui.join_panel.show_error("Adresse invalide ou connexion impossible.")
		return
	var res: Array = await NetManager.join_result
	_joining = false
	if _ui == null or _world == null:
		return
	if not bool(res[0]):
		_ui.join_panel.show_error(String(res[1]))
		return
	var data: Dictionary = res[2]
	_ui.join_panel.close()
	_teardown_game(false)                     # on garde la connexion : le monde est reconstruit avec la graine de l'hôte
	await get_tree().process_frame            # l'ancien monde est réellement libéré avant d'en créer un autre
	if not NetManager.is_online():
		_pending_message = "Connexion perdue pendant le changement de partie."
		_show_title()
		return
	_start_game(false, {"online": true, "seed": int(data["lobby"]["seed"]), "welcome": data})


func _on_lobby_closed(reason: String) -> void:
	if _joining:
		# connexion coupée pendant « Rejoindre » : c'est un échec de connexion, la partie solo continue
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
	_ui.host_session_requested.connect(_host_in_game)
	_ui.join_session_requested.connect(_join_from_game)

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
