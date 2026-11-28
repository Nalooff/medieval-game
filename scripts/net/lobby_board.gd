class_name LobbyBoard
extends Node
## Liste des lobbys sur INTERNET, sans serveur à soi.
##
## Principe : un « topic » public de type ntfy (BOARD_URL + BOARD_TOPIC) sert de tableau d'affichage.
##   * HÔTE      : post()    -> POST d'un petit JSON décrivant le lobby (renvoyé toutes les BOARD_HEARTBEAT s
##                              et quand le nombre de joueurs change). close() poste « closed ».
##   * NAVIGATEUR: refresh() -> GET des derniers messages, garde le plus récent par lobby, masque fermés / périmés.
## Le jeu lui-même reste en pair à pair direct (ENet) : le tableau dit seulement OÙ se connecter.
## Rien de secret n'est publié : le mot de passe reste dans le lobby (seul l'indicateur « private » est visible).
##
## Nécessite un accès HTTPS depuis le PC du joueur. Créé par l'autoload NetManager (il faut des enfants HTTPRequest).

signal refreshed

const GAME_ID := "medieval"
const ENABLED := true
## Tout serveur compatible ntfy convient (le https://ntfy.sh gratuit, ou le vôtre).
## ⚠ CHANGEZ BOARD_TOPIC pour une chaîne unique à VOTRE jeu : quiconque la connaît peut lire / écrire la liste.
var board_url := "https://ntfy.sh"
var board_topic := "open-world-medieval-lobbies-c41f9e7a"
const HEARTBEAT := 30.0   # secondes entre deux « toujours ouvert »
const STALE := 100.0      # un lobby non rafraîchi depuis ce temps est masqué (hôte planté / PC éteint)

## [{id, name, private, host, players, max, version, address, lan, port, source}]
var lobbies: Array[Dictionary] = []
var status := ""
var busy := false

var _info: Dictionary = {}
var _id: int = randi()
var _beat := 0.0
var _sent_players := -1


func _process(dt: float) -> void:
	if _info.is_empty():
		return
	_beat -= dt
	if _beat <= 0.0:
		_send(false)


## Démarre / met à jour l'annonce. `info` : {name, private, host, players, max, version, address, lan, port}
func post(info: Dictionary) -> void:
	if not ENABLED:
		return
	var changed: bool = _info.is_empty() or int(info.get("players", 0)) != _sent_players or info.get("name") != _info.get("name") \
		or info.get("address") != _info.get("address")
	_info = info
	if changed:
		_send(false)


func is_posting() -> bool:
	return not _info.is_empty()


func close() -> void:
	if _info.is_empty():
		return
	_send(true)
	_info = {}


func _send(closed: bool) -> void:
	_beat = HEARTBEAT
	_sent_players = int(_info.get("players", 0))
	var msg := _info.duplicate()
	msg["game"] = GAME_ID
	msg["id"] = _id
	msg["closed"] = closed
	var req := HTTPRequest.new()
	req.name = "BoardPost"
	req.timeout = 10.0
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		if code >= 300 or code == 0:
			status = "Impossible de publier le lobby sur la liste Internet (HTTP %d)." % code
		req.queue_free())
	var err := req.request("%s/%s" % [board_url, board_topic], ["Content-Type: text/plain", "Title: lobby"],
		HTTPClient.METHOD_POST, JSON.stringify(msg))
	if err != OK:
		status = "Liste Internet injoignable (erreur %d)." % err
		req.queue_free()


## Télécharge la liste (asynchrone). `lobbies` est mis à jour et `refreshed` émis à la fin.
func refresh() -> void:
	if not ENABLED or busy:
		return
	busy = true
	var req := HTTPRequest.new()
	req.name = "BoardPoll"
	req.timeout = 10.0
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		busy = false
		if code == 200:
			parse(body.get_string_from_utf8())
			status = ""
		else:
			status = "Liste Internet injoignable (HTTP %d)." % code
		req.queue_free()
		refreshed.emit())
	var err := req.request("%s/%s/json?poll=1&since=10m" % [board_url, board_topic])
	if err != OK:
		busy = false
		status = "Liste Internet injoignable (erreur %d)." % err
		req.queue_free()


## `text` = flux « json » de ntfy : un événement JSON par ligne ; event["message"] = ce que l'hôte a publié.
## Public pour pouvoir être testé.
func parse(text: String) -> void:
	var newest := {}   # id du lobby -> {entry, time}
	for line in text.split("\n", false):
		var ev: Variant = JSON.parse_string(line)
		if typeof(ev) != TYPE_DICTIONARY or String(ev.get("event", "message")) != "message":
			continue
		var msg: Variant = JSON.parse_string(str(ev.get("message", "")))
		if typeof(msg) != TYPE_DICTIONARY or String(msg.get("game", "")) != GAME_ID:
			continue
		var id := int(msg.get("id", 0))
		var time := float(ev.get("time", 0))
		if not newest.has(id) or time >= float(newest[id]["time"]):
			newest[id] = {"entry": msg, "time": time}
	var now := Time.get_unix_time_from_system()
	lobbies.clear()
	for id in newest:
		var e: Dictionary = newest[id]["entry"]
		if bool(e.get("closed", false)) or now - float(newest[id]["time"]) > STALE or id == _id:
			continue
		var port := int(e.get("port", 0))
		if port <= 0 or port > 65535 or String(e.get("address", "")) == "":
			continue
		lobbies.append({"id": id, "name": str(e.get("name", "?")).left(40), "private": bool(e.get("private", false)),
			"host": str(e.get("host", "?")).left(20), "players": int(e.get("players", 1)), "max": int(e.get("max", 8)),
			"version": str(e.get("version", "?")).left(12), "address": str(e.get("address", "")), "lan": str(e.get("lan", "")),
			"port": port, "source": "internet"})
	lobbies.sort_custom(func(a, b): return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0)
