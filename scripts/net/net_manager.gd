extends Node
## Multijoueur en ligne (autoload « NetManager »).
##
## Architecture : serveur HÉBERGÉ PAR UN JOUEUR (l'hôte joue ET sert la partie), ENet / UDP, pair 1 = hôte.
## Le monde est déterministe : tous génèrent le même monde depuis la graine (WorldGen) ; seuls l'état des joueurs,
## l'heure / la météo, les PNJ hostiles (autorité de l'hôte) et le chat transitent par le réseau.
## Inventaire, quêtes, coffres, portes restent locaux à chaque joueur. Toutes les RPC passent par ce nœud
## (même chemin /root/NetManager chez tout le monde).

const PROTOCOL_VERSION := 1
const GAME_VERSION := "1.0"
const DEFAULT_PORT := 24565
const DEFAULT_MASTER_URL := "http://127.0.0.1:8787"
const MAX_NAME := 20
const STATE_HZ := 15.0
const NPC_HZ := 10.0
const WORLD_SYNC_EVERY := 2.5
const NPC_VISIBLE_DIST := 220.0
const CONFIG_PATH := "user://online.cfg"

enum Mode { OFFLINE, HOST, CLIENT }

signal join_result(ok: bool, reason: String, data: Dictionary)
signal lobby_closed(reason: String)
signal players_changed
signal chat_message(sender: String, text: String, system: bool)
signal upnp_status(ok: bool, text: String)
signal master_status(ok: bool, text: String)

var mode := Mode.OFFLINE
var lobby: Dictionary = {}
var local_name := "Joueur"
var local_kind := "Knight"
var master_url := DEFAULT_MASTER_URL
var players: Dictionary = {}          # id -> {"name", "kind", "ready", "ping"}
var remote: Dictionary = {}           # id -> RemotePlayer
var joined := false                   # client : bienvenue reçue
var world_ready := false              # le monde local est construit et en jeu
var upnp_external_ip := ""
var upnp_status_text := ""            # dernier message UPnP (affiché dans le menu « Inviter »)
var master_status_text := ""          # dernier message du serveur maître (idem)

var _peer: ENetMultiplayerPeer
var _password := ""
var _join_timeout := 0.0
var _pending_hello: Dictionary = {}   # hôte : id -> secondes restantes pour envoyer le hello
var _states: Dictionary = {}          # hôte : id -> dernier état reçu
var _chat_last: Dictionary = {}       # hôte : id -> horodatage du dernier message (anti-spam)
var _dmg_last: Dictionary = {}        # hôte : id -> horodatage du dernier coup rapporté
var _state_t := 0.0
var _npc_t := 0.0
var _world_t := 0.0
var _ping_t := 0.0
var _npcs: Dictionary = {}            # hash(npc_id) -> Npc hostile
var _lobby_client: LobbyClient     # ancien annuaire HTTP (menu principal uniquement, plus utilisé par Inviter / Rejoindre)
var _lan: LanDiscovery
var _upnp: UPNP
var _upnp_port := 0
var _status_queue: Array[String] = []   # messages d'état (UPnP, serveur maître) en attente de l'affichage en jeu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_lobby_client = LobbyClient.new()
	_lobby_client.name = "LobbyClient"
	add_child(_lobby_client)
	_lan = LanDiscovery.new()
	_lan.name = "LanDiscovery"
	add_child(_lan)
	_lobby_client.registered.connect(func(ok: bool, err: String) -> void:
		var t := "Session publiée dans la liste des sessions." if ok else "Publication impossible : " + err
		master_status_text = t
		master_status.emit(ok, t)
		_post_status(t))
	load_config()


# ------------------------------------------------------------------ état

func is_online() -> bool:
	return mode != Mode.OFFLINE


func is_host() -> bool:
	return mode == Mode.HOST


func is_client() -> bool:
	return mode == Mode.CLIENT


func my_id() -> int:
	return multiplayer.get_unique_id() if is_online() else 1


func lobby_client() -> LobbyClient:
	return _lobby_client


func lan() -> LanDiscovery:
	return _lan


## Contenu de l'annonce LAN d'une session publique.
func _lan_info() -> Dictionary:
	return {
		"g": "medieval", "v": GAME_VERSION, "name": lobby.get("name", ""), "host": local_name,
		"players": players.size(), "max": int(lobby.get("max_players", 8)), "pwd": bool(lobby.get("password", false)),
		"port": int(lobby.get("port", DEFAULT_PORT)),
	}


func player_count() -> int:
	return players.size()


## Adresse « ip:port » à donner aux amis (hôte), "" si l'IP publique n'est pas connue (UPnP indisponible).
func share_address() -> String:
	if not is_host() or upnp_external_ip == "":
		return ""
	return "%s:%d" % [upnp_external_ip, int(lobby.get("port", DEFAULT_PORT))]


func load_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	local_name = String(cfg.get_value("online", "name", local_name))
	local_kind = String(cfg.get_value("online", "kind", local_kind))
	master_url = String(cfg.get_value("online", "master_url", master_url))


func save_config() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("online", "name", local_name)
	cfg.set_value("online", "kind", local_kind)
	cfg.set_value("online", "master_url", master_url)
	cfg.save(CONFIG_PATH)


static func sanitize_name(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges():
		if ch.unicode_at(0) >= 32 and ch != "[" and ch != "]":
			out += ch
	out = out.substr(0, MAX_NAME).strip_edges()
	return out if out != "" else "Joueur"


# ------------------------------------------------------------------ héberger / rejoindre / fermer

## opts : name, max_players, port, password, seed, public (bool), master_url, host_name, host_kind
func host_lobby(opts: Dictionary) -> Error:
	close()
	var port := int(opts.get("port", DEFAULT_PORT))
	var max_players := clampi(int(opts.get("max_players", 8)), 2, 16)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, max_players - 1)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	mode = Mode.HOST
	_password = String(opts.get("password", ""))
	local_name = sanitize_name(String(opts.get("host_name", local_name)))
	local_kind = String(opts.get("host_kind", local_kind))
	lobby = {
		"name": String(opts.get("name", "Lobby de %s" % local_name)).substr(0, 40),
		"max_players": max_players, "seed": int(opts.get("seed", 20260)), "port": port,
		"password": _password != "", "public": bool(opts.get("public", true)),
	}
	players = {1: {"name": local_name, "kind": local_kind, "ready": false, "ping": 0}}
	joined = true
	world_ready = false
	upnp_status_text = ""
	master_status_text = ""
	_start_upnp(port)
	if bool(lobby["public"]):
		# Publique = annoncée sur le réseau local, sans serveur. Hors LAN : on rejoint par adresse ip:port.
		_lan.start_announce(Callable(self, "_lan_info"))
		master_status_text = "Session visible dans la liste « Rejoindre » des joueurs du même réseau local."
		if bool(opts.get("use_master", false)):      # annuaire HTTP facultatif (non utilisé par le menu pause)
			master_url = LobbyClient.normalize_url(String(opts.get("master_url", master_url)))
			_lobby_client.register(master_url, {
				"name": lobby["name"], "host_name": local_name, "port": port, "players": 1,
				"max_players": max_players, "version": GAME_VERSION, "password": lobby["password"], "seed": lobby["seed"],
			}, func() -> int: return players.size())
	save_config()
	return OK


## Rejoint un lobby ; le résultat arrive par le signal join_result.
func join(address: String, port: int, password: String, player_name: String, kind: String) -> Error:
	close()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(address.strip_edges(), port)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	mode = Mode.CLIENT
	_password = password
	local_name = sanitize_name(player_name)
	local_kind = kind
	joined = false
	world_ready = false
	_join_timeout = 12.0
	players = {}
	save_config()
	return OK


## Quitte / ferme la partie en ligne (hôte : le lobby disparaît de la liste).
func close() -> void:
	if mode == Mode.OFFLINE and _peer == null:
		return
	_lobby_client.unregister()
	_lan.stop_announce()
	_stop_upnp()
	for id in remote.keys():
		_remove_avatar(id)
	remote.clear()
	if _peer != null:
		_peer.close()
	multiplayer.multiplayer_peer = null
	_peer = null
	mode = Mode.OFFLINE
	players = {}
	lobby = {}
	joined = false
	world_ready = false
	_states.clear()
	# _npcs n'est PAS vidé : on peut fermer une session en restant dans le monde, les bandits
	# restent enregistrés pour une éventuelle réouverture (Npc._exit_tree les retire à la sortie).
	_pending_hello.clear()
	_status_queue.clear()
	players_changed.emit()


## Le monde local est construit : on peut afficher les autres joueurs et recevoir les PNJ.
func notify_world_ready() -> void:
	world_ready = true
	for t in _status_queue:
		chat_message.emit("", t, true)
	_status_queue.clear()
	if is_host():
		players[1]["ready"] = true
		players_changed.emit()
		rpc("_rpc_player_ready", 1)
	elif is_client():
		rpc_id(1, "_rpc_ready")


func _post_status(text: String) -> void:
	if world_ready:
		chat_message.emit("", text, true)
	else:
		_status_queue.append(text)


# ------------------------------------------------------------------ UPnP (ouverture automatique du port)

func _start_upnp(port: int) -> void:
	_upnp_port = port
	upnp_external_ip = ""
	WorkerThreadPool.add_task(func() -> void:
		var u := UPNP.new()
		var res := u.discover(2000, 2, "InternetGatewayDevice")
		if res != UPNP.UPNP_RESULT_SUCCESS or u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
			call_deferred("_upnp_done", null, false, "UPnP indisponible : redirigez le port UDP %d sur votre routeur." % port)
			return
		var m := u.add_port_mapping(port, port, "Open World Medieval", "UDP", 7200)
		if m != UPNP.UPNP_RESULT_SUCCESS:
			call_deferred("_upnp_done", null, false, "UPnP refusé par le routeur (code %d) : redirigez le port UDP %d à la main." % [m, port])
			return
		call_deferred("_upnp_done", u, true, "Port UDP %d ouvert automatiquement (UPnP). IP publique : %s" % [port, u.query_external_address()]))


func _upnp_done(u: UPNP, ok: bool, text: String) -> void:
	if mode != Mode.HOST:
		if ok and u != null and _upnp_port > 0:
			u.delete_port_mapping(_upnp_port, "UDP")
		return
	_upnp = u
	if ok and u != null:
		upnp_external_ip = u.query_external_address()
	upnp_status_text = text
	upnp_status.emit(ok, text)
	_post_status(text)


func _stop_upnp() -> void:
	if _upnp != null and _upnp_port > 0:
		_upnp.delete_port_mapping(_upnp_port, "UDP")
	_upnp = null
	_upnp_port = 0


# ------------------------------------------------------------------ signaux de connexion

func _on_peer_connected(id: int) -> void:
	if is_host():
		_pending_hello[id] = 6.0      # doit se présenter (hello) sous 6 s, sinon éjecté


func _on_peer_disconnected(id: int) -> void:
	if not is_host():
		return
	_pending_hello.erase(id)
	if players.has(id):
		var nm: String = players[id]["name"]
		players.erase(id)
		_states.erase(id)
		_remove_avatar(id)
		rpc("_rpc_player_removed", id)
		_broadcast_chat("", "%s a quitté la partie." % nm, true)
		players_changed.emit()


func _on_connected_to_server() -> void:
	rpc_id(1, "_rpc_hello", local_name, local_kind, GAME_VERSION, PROTOCOL_VERSION, _password)


func _on_connection_failed() -> void:
	var cb := mode == Mode.CLIENT
	close()
	if cb:
		join_result.emit(false, "Impossible de joindre le serveur (adresse, port UDP ou pare-feu ?).", {})


func _on_server_disconnected() -> void:
	close()
	lobby_closed.emit("Le serveur a fermé la partie.")


func _kick(id: int, reason: String) -> void:
	rpc_id(id, "_rpc_rejected", reason)
	get_tree().create_timer(0.4).timeout.connect(func() -> void:
		if _peer != null and _peer.get_peer(id) != null:
			_peer.disconnect_peer(id))


# ------------------------------------------------------------------ RPC : connexion

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(player_name: String, kind: String, version: String, protocol: int, password: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	_pending_hello.erase(id)
	if protocol != PROTOCOL_VERSION or version != GAME_VERSION:
		_kick(id, "Version incompatible (serveur %s, vous %s)." % [GAME_VERSION, version])
		return
	if bool(lobby.get("password", false)) and password != _password:
		_kick(id, "Mot de passe incorrect.")
		return
	if players.size() >= int(lobby["max_players"]):
		_kick(id, "Le lobby est plein.")
		return
	var nm := sanitize_name(player_name)
	var base := nm
	var n := 2
	while _name_taken(nm):
		nm = "%s (%d)" % [base, n]
		n += 1
	var k := kind if CharacterLib.PLAYER_KINDS.has(kind) else "Knight"
	players[id] = {"name": nm, "kind": k, "ready": false, "ping": 0}
	var hour := 9.0
	var day := 1
	var weather := 0
	var clock := get_node_or_null("/root/WorldClock")
	if clock != null:
		hour = clock.hour
		day = clock.day
	var wm := get_node_or_null("/root/WeatherManager")
	if wm != null:
		weather = wm.state
	rpc_id(id, "_rpc_welcome", {
		"lobby": lobby, "players": players, "your_name": nm, "hour": hour, "day": day, "weather": weather,
		"dead_npcs": GameState.dead_npcs.keys(),     # bandits déjà tués par l'hôte (partie commencée en solo)
	})
	rpc("_rpc_player_added", id, players[id])
	_broadcast_chat("", "%s a rejoint la partie." % nm, true)
	players_changed.emit()


func _name_taken(nm: String) -> bool:
	for id in players:
		if String(players[id]["name"]).to_lower() == nm.to_lower():
			return true
	return false


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(data: Dictionary) -> void:
	lobby = data["lobby"]
	players = data["players"]
	local_name = String(data.get("your_name", local_name))
	joined = true
	_join_timeout = 0.0
	join_result.emit(true, "", data)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason: String) -> void:
	var was := mode == Mode.CLIENT
	close()
	if was:
		join_result.emit(false, reason, {})


@rpc("authority", "call_remote", "reliable")
func _rpc_player_added(id: int, info: Dictionary) -> void:
	if id == my_id():
		return
	players[id] = info
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_player_removed(id: int) -> void:
	players.erase(id)
	_remove_avatar(id)
	players_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ready() -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	players[id]["ready"] = true
	# le nouvel arrivant découvre ceux déjà prêts ; tout le monde découvre le nouvel arrivant
	for pid in players:
		if pid != id and bool(players[pid]["ready"]):
			rpc_id(id, "_rpc_player_ready", pid)
	rpc("_rpc_player_ready", id)
	players_changed.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_player_ready(id: int) -> void:
	if players.has(id):
		players[id]["ready"] = true
	players_changed.emit()


# ------------------------------------------------------------------ avatars

func _ensure_avatars() -> void:
	var world: Node = GameState.world if GameState.get("world") != null else null
	if world == null or not GameState.in_game or not world_ready:
		return
	for id in players:
		if id == my_id() or not bool(players[id].get("ready", false)):
			continue
		if remote.has(id) and is_instance_valid(remote[id]):
			continue
		var rp := RemotePlayer.new()
		rp.setup(id, String(players[id]["name"]), String(players[id]["kind"]))
		world.add_child(rp)
		remote[id] = rp
		if _states.has(id):
			rp.apply_state(_states[id])
	for id in remote.keys():
		if not players.has(id) or not is_instance_valid(remote[id]):
			_remove_avatar(id)


func _remove_avatar(id: int) -> void:
	if remote.has(id):
		if is_instance_valid(remote[id]):
			remote[id].queue_free()
		remote.erase(id)


## Hôte : positions (x, z) des autres joueurs, pour charger villages / PNJ autour d'eux.
func anchor_positions() -> Array[Vector2]:
	var out: Array[Vector2] = []
	if is_host():
		for id in remote:
			if is_instance_valid(remote[id]):
				var p: Vector3 = remote[id].global_position
				out.append(Vector2(p.x, p.z))
	return out


## Hôte : avatars des autres joueurs (cibles possibles des PNJ hostiles).
func remote_targets() -> Array:
	var out: Array = []
	if is_host():
		for id in remote:
			if is_instance_valid(remote[id]):
				out.append(remote[id])
	return out


# ------------------------------------------------------------------ boucle

func _process(delta: float) -> void:
	if not is_online():
		return
	if is_client() and not joined:
		_join_timeout -= delta
		if _join_timeout <= 0.0:
			close()
			join_result.emit(false, "Délai dépassé : le serveur ne répond pas.", {})
			return
	if is_host():
		for id in _pending_hello.keys():
			_pending_hello[id] -= delta
			if _pending_hello[id] <= 0.0:
				_pending_hello.erase(id)
				if _peer != null and _peer.get_peer(id) != null:
					_peer.disconnect_peer(id)
	if joined:
		_ensure_avatars()


func _physics_process(delta: float) -> void:
	if not is_online() or not joined or not world_ready or not GameState.in_game:
		return
	_state_t += delta
	if _state_t >= 1.0 / STATE_HZ:
		_state_t = 0.0
		_send_local_state()
		if is_host():
			_broadcast_snapshots()
	if is_host():
		_npc_t += delta
		if _npc_t >= 1.0 / NPC_HZ:
			_npc_t = 0.0
			_send_npc_snapshots()
		_world_t += delta
		if _world_t >= WORLD_SYNC_EVERY:
			_world_t = 0.0
			_send_world()
		_ping_t += delta
		if _ping_t >= 3.0:
			_ping_t = 0.0
			_update_pings()
	elif is_client():
		_ping_t += delta
		if _ping_t >= 2.0:
			_ping_t = 0.0
			_update_pings()


func _update_pings() -> void:
	if _peer == null:
		return
	if is_host():
		for id in players:
			if id == 1:
				continue
			var pp := _peer.get_peer(id)
			if pp != null:
				players[id]["ping"] = int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
		rpc("_rpc_pings", _ping_table())
		players_changed.emit()
	else:
		var sp := _peer.get_peer(1)
		if sp != null and players.has(my_id()):
			players[my_id()]["ping"] = int(sp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))


func _ping_table() -> Dictionary:
	var t := {}
	for id in players:
		t[id] = int(players[id].get("ping", 0))
	return t


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_pings(table: Dictionary) -> void:
	for id in table:
		if players.has(id) and id != my_id():
			players[id]["ping"] = int(table[id])
	players_changed.emit()


# ------------------------------------------------------------------ état des joueurs

func _send_local_state() -> void:
	var p = GameState.player
	if p == null or not p.has_method("get_net_state"):
		return
	var s: Array = p.get_net_state()
	if is_host():
		_states[1] = s
	else:
		rpc_id(1, "_rpc_state", s)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_state(s: Array) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id) or s.size() != 8:
		return
	var pos: Variant = s[0]
	if typeof(pos) != TYPE_VECTOR3 or not Vector3(pos).is_finite():
		return
	if typeof(s[1]) != TYPE_FLOAT or typeof(s[3]) != TYPE_FLOAT or typeof(s[6]) != TYPE_FLOAT or typeof(s[7]) != TYPE_FLOAT:
		return
	if typeof(s[2]) != TYPE_STRING:
		return
	s[2] = String(s[2]).substr(0, 48)
	_states[id] = s
	if remote.has(id) and is_instance_valid(remote[id]):
		remote[id].apply_state(s)


func _broadcast_snapshots() -> void:
	for id in players:
		if id == 1 or not bool(players[id].get("ready", false)):
			continue
		var snap := {}
		for other in _states:
			if other != id and players.has(other) and bool(players[other].get("ready", false)):
				snap[other] = _states[other]
		if not snap.is_empty():
			rpc_id(id, "_rpc_snapshot", snap)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_snapshot(snap: Dictionary) -> void:
	for id in snap:
		_states[id] = snap[id]
		if id != my_id() and remote.has(id) and is_instance_valid(remote[id]):
			remote[id].apply_state(snap[id])


# ------------------------------------------------------------------ heure et météo (autorité : hôte)

func _send_world() -> void:
	var clock := get_node_or_null("/root/WorldClock")
	var wm := get_node_or_null("/root/WeatherManager")
	if clock == null or wm == null:
		return
	rpc("_rpc_world", clock.hour, clock.day, wm.state)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_world(hour: float, day: int, weather: int) -> void:
	apply_world(hour, day, weather)


func apply_world(hour: float, day: int, weather: int) -> void:
	var clock := get_node_or_null("/root/WorldClock")
	if clock != null:
		var diff := absf(fposmod(clock.hour - hour + 12.0, 24.0) - 12.0)
		if diff > 0.04 or clock.day != day:
			clock.set_time(hour, day)
	var wm := get_node_or_null("/root/WeatherManager")
	if wm != null and wm.state != weather:
		wm.set_state(weather, false)


# ------------------------------------------------------------------ PNJ hostiles (autorité : hôte)

func register_npc(npc: Node) -> void:
	_npcs[String(npc.npc_id).hash()] = npc


func unregister_npc(npc: Node) -> void:
	var h := String(npc.npc_id).hash()
	if _npcs.get(h) == npc:
		_npcs.erase(h)


func _send_npc_snapshots() -> void:
	for id in players:
		if id == 1 or not bool(players[id].get("ready", false)):
			continue
		var rp: Node3D = remote.get(id)
		if rp == null or not is_instance_valid(rp):
			continue
		var ids := PackedInt64Array()
		var data := PackedFloat32Array()
		for h in _npcs:
			var n: Node3D = _npcs[h]
			if not is_instance_valid(n) or n.global_position.distance_to(rp.global_position) > NPC_VISIBLE_DIST:
				continue
			ids.append(h)
			data.append_array(n.net_snapshot())
		if not ids.is_empty():
			rpc_id(id, "_rpc_npcs", ids, data)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_npcs(ids: PackedInt64Array, data: PackedFloat32Array) -> void:
	for i in ids.size():
		var n = _npcs.get(ids[i])
		if n != null and is_instance_valid(n) and data.size() >= (i + 1) * 6:
			n.net_apply(Vector3(data[i * 6], data[i * 6 + 1], data[i * 6 + 2]), data[i * 6 + 3], data[i * 6 + 4], int(data[i * 6 + 5]))


## Client -> hôte : un coup porté à un PNJ hostile (le PNJ « marionnette » ne perd pas de vie localement).
func request_npc_damage(npc: Node, amount: float) -> void:
	if is_client() and joined:
		rpc_id(1, "_rpc_npc_damage", String(npc.npc_id).hash(), amount)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_npc_damage(npc_hash: int, amount: float) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	var rp: Node3D = remote.get(id)
	var n = _npcs.get(npc_hash)
	if rp == null or n == null or not is_instance_valid(n) or not is_instance_valid(rp):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_dmg_last.get(id, 0.0)) < 0.08:     # anti-rafale
		return
	_dmg_last[id] = now
	if n.global_position.distance_to(rp.global_position) > 14.0:     # trop loin pour un coup valide
		return
	amount = clampf(amount, 0.0, 60.0)
	n.health.take_damage(amount, rp)
	var away: Vector3 = n.global_position - rp.global_position
	away.y = 0.0
	if away.length() > 0.01 and n.has_method("apply_knockback"):
		n.apply_knockback(away.normalized(), 6.0)


## Hôte -> propriétaire : un PNJ lui inflige des dégâts.
func send_damage_to(peer: int, amount: float, source_name: String) -> void:
	if is_host() and peer != 1:
		rpc_id(peer, "_rpc_take_damage", amount, source_name)


@rpc("authority", "call_remote", "reliable")
func _rpc_take_damage(amount: float, _source_name: String) -> void:
	var p = GameState.player
	if p != null and not p.health.is_dead:
		p.health.take_damage(amount, null)


## Hôte -> tueur : récompenses d'un PNJ hostile tué (or, insigne) et progression de quêtes.
func credit_kill(peer: int, npc_id: String, faction: String, gold: int, insignia: bool, extra_item: String = "") -> void:
	if is_host() and peer != 1:
		rpc_id(peer, "_rpc_kill_credit", npc_id, faction, gold, insignia, extra_item)


@rpc("authority", "call_remote", "reliable")
func _rpc_kill_credit(npc_id: String, faction: String, gold: int, insignia: bool, extra_item: String) -> void:
	var inv := get_node_or_null("/root/Inventory")
	var bus := get_node_or_null("/root/EventBus")
	if inv != null and gold > 0:
		inv.add_gold(gold)
	if inv != null and insignia:
		inv.add("bandit_insignia", 1)
	if inv != null and extra_item != "":
		inv.add(extra_item, 1)
	if bus != null:
		bus.npc_killed.emit(npc_id, faction)


## Mort d'un PNJ non hostile (local à qui l'a tué) : on prévient les autres pour qu'ils voient le corps.
func report_npc_death(npc_id: String) -> void:
	if is_host():
		rpc("_rpc_npc_dead", String(npc_id).hash())
	elif is_client() and joined:
		rpc_id(1, "_rpc_npc_dead_report", String(npc_id).hash())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_npc_dead_report(npc_hash: int) -> void:
	if is_host():
		rpc("_rpc_npc_dead", npc_hash)
		_net_kill_local(npc_hash)


@rpc("authority", "call_remote", "reliable")
func _rpc_npc_dead(npc_hash: int) -> void:
	_net_kill_local(npc_hash)


func _net_kill_local(npc_hash: int) -> void:
	for n in get_tree().root.find_children("*", "Npc", true, false):
		if String(n.npc_id).hash() == npc_hash and not n.is_dead:
			n.net_kill()


# ------------------------------------------------------------------ chat

func send_chat(text: String) -> void:
	var t := text.strip_edges().substr(0, 200)
	if t == "" or not is_online():
		return
	if is_host():
		_broadcast_chat(local_name, t, false)
	else:
		rpc_id(1, "_rpc_chat", t)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_chat(text: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_chat_last.get(id, 0.0)) < 0.5:
		return
	_chat_last[id] = now
	_broadcast_chat(String(players[id]["name"]), text.strip_edges().substr(0, 200), false)


func _broadcast_chat(sender: String, text: String, system: bool) -> void:
	chat_message.emit(sender, text, system)
	rpc("_rpc_chat_msg", sender, text, system)


@rpc("authority", "call_remote", "reliable")
func _rpc_chat_msg(sender: String, text: String, system: bool) -> void:
	chat_message.emit(sender, text, system)
