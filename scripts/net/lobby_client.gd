class_name LobbyClient
extends Node
## Client HTTP du serveur maître (server/master_server.py) : publier son lobby, lister les lobbys.

signal list_received(ok: bool, lobbies: Array, error: String)
signal registered(ok: bool, error: String)

const HEARTBEAT_EVERY := 15.0

var base_url := ""
var lobby_id := ""
var token := ""
var _hb_timer := 0.0
var _players_getter: Callable


static func normalize_url(url: String) -> String:
	var u := url.strip_edges()
	if u == "":
		return ""
	if not (u.begins_with("http://") or u.begins_with("https://")):
		u = "http://" + u
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	return u


func _request(method: int, url: String, body: Variant, done: Callable) -> void:
	var r := HTTPRequest.new()
	r.timeout = 8.0
	add_child(r)
	r.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, data: PackedByteArray) -> void:
		r.queue_free()
		done.call(result, code, data))
	var payload := "" if body == null else JSON.stringify(body)
	var err := r.request(url, ["Content-Type: application/json"], method, payload)
	if err != OK:
		r.queue_free()
		done.call(-1, 0, PackedByteArray())


static func _parse(data: PackedByteArray) -> Variant:
	if data.is_empty():
		return null
	return JSON.parse_string(data.get_string_from_utf8())


func _error_text(result: int, code: int, data: PackedByteArray) -> String:
	if result != HTTPRequest.RESULT_SUCCESS:
		return "Serveur maître injoignable (%s)" % base_url
	var j: Variant = _parse(data)
	if j is Dictionary and j.has("error"):
		return str(j["error"])
	return "Erreur HTTP %d" % code


## Liste des lobbys publiés sur le serveur maître `url`.
func fetch_list(url: String) -> void:
	var u := normalize_url(url)
	if u == "":
		list_received.emit(false, [], "Adresse du serveur maître manquante")
		return
	base_url = u
	_request(HTTPClient.METHOD_GET, u + "/api/lobbies", null, func(result: int, code: int, data: PackedByteArray) -> void:
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var j: Variant = _parse(data)
			if j is Dictionary and j.get("lobbies") is Array:
				list_received.emit(true, j["lobbies"], "")
				return
		list_received.emit(false, [], _error_text(result, code, data)))


## Publie un lobby ; `players_getter` renvoie le nombre de joueurs courant (pour les heartbeats).
func register(url: String, info: Dictionary, players_getter: Callable) -> void:
	var u := normalize_url(url)
	if u == "":
		registered.emit(false, "Adresse du serveur maître manquante")
		return
	base_url = u
	_players_getter = players_getter
	_request(HTTPClient.METHOD_POST, u + "/api/lobbies", info, func(result: int, code: int, data: PackedByteArray) -> void:
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var j: Variant = _parse(data)
			if j is Dictionary and j.has("id"):
				lobby_id = str(j["id"])
				token = str(j["token"])
				_hb_timer = HEARTBEAT_EVERY
				registered.emit(true, "")
				return
		registered.emit(false, _error_text(result, code, data)))


func _process(delta: float) -> void:
	if lobby_id == "":
		return
	_hb_timer -= delta
	if _hb_timer <= 0.0:
		_hb_timer = HEARTBEAT_EVERY
		var n := 1
		if _players_getter.is_valid():
			n = int(_players_getter.call())
		_request(HTTPClient.METHOD_PUT, "%s/api/lobbies/%s" % [base_url, lobby_id], {"token": token, "players": n}, func(_r: int, _c: int, _d: PackedByteArray) -> void: pass)


## Retire le lobby de la liste (à la fermeture de la partie).
func unregister() -> void:
	if lobby_id == "":
		return
	var url := "%s/api/lobbies/%s?token=%s" % [base_url, lobby_id, token]
	lobby_id = ""
	token = ""
	_request(HTTPClient.METHOD_DELETE, url, null, func(_r: int, _c: int, _d: PackedByteArray) -> void: pass)
