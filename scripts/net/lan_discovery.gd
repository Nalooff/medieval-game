class_name LanDiscovery
extends Node
## Découverte des sessions publiques sur le réseau local, sans aucun serveur : l'hôte diffuse (broadcast UDP)
## une petite annonce toutes les 1,5 s ; la liste « Rejoindre » écoute et affiche ce qu'elle reçoit.
## Hors réseau local, il n'existe pas de liste sans point de rendez-vous : on rejoint par adresse ip:port.

signal list_changed

const PORT := 24566
const ANNOUNCE_EVERY := 1.5
const EXPIRE_AFTER := 5.0

var _tx: PacketPeerUDP
var _rx: PacketPeerUDP
var _info_getter: Callable
var _timer := 0.0
var _found: Dictionary = {}       # "ip:port" -> session (voir _on_packet)


## Hôte : annonce la session ; `getter` renvoie un Dictionary (voir NetManager._lan_info).
func start_announce(getter: Callable) -> void:
	stop_announce()
	_info_getter = getter
	_tx = PacketPeerUDP.new()
	_tx.set_broadcast_enabled(true)
	_tx.set_dest_address("255.255.255.255", PORT)
	_timer = 0.0


func stop_announce() -> void:
	if _tx != null:
		_tx.close()
		_tx = null


## Client : écoute les annonces. Renvoie une erreur si le port d'écoute est déjà pris.
func start_listen() -> Error:
	if _rx != null:
		return OK
	_rx = PacketPeerUDP.new()
	var err := _rx.bind(PORT)
	if err != OK:
		_rx = null
		return err
	_found.clear()
	return OK


func stop_listen() -> void:
	if _rx != null:
		_rx.close()
		_rx = null
	_found.clear()


func sessions() -> Array:
	return _found.values()


func _process(delta: float) -> void:
	if _tx != null and _info_getter.is_valid():
		_timer -= delta
		if _timer <= 0.0:
			_timer = ANNOUNCE_EVERY
			_tx.put_packet(JSON.stringify(_info_getter.call()).to_utf8_buffer())
	if _rx == null:
		return
	var changed := false
	while _rx.get_available_packet_count() > 0:
		var raw := _rx.get_packet()
		var ip := _rx.get_packet_ip()
		if _on_packet(ip, raw.get_string_from_utf8()):
			changed = true
	var now := Time.get_ticks_msec() / 1000.0
	for key in _found.keys():
		if now - float(_found[key]["seen"]) > EXPIRE_AFTER:
			_found.erase(key)
			changed = true
	if changed:
		list_changed.emit()


func _on_packet(ip: String, text: String) -> bool:
	var j: Variant = JSON.parse_string(text)
	if not (j is Dictionary) or String(j.get("g", "")) != "medieval":
		return false
	var port := int(j.get("port", 0))
	if port <= 0 or port > 65535:
		return false
	var key := "%s:%d" % [ip, port]
	var entry := {
		"name": String(j.get("name", "?")).substr(0, 40),
		"host_name": String(j.get("host", "?")).substr(0, 20),
		"players": int(j.get("players", 1)),
		"max_players": int(j.get("max", 8)),
		"password": bool(j.get("pwd", false)),
		"version": String(j.get("v", "?")),
		"address": ip,
		"port": port,
		"seen": Time.get_ticks_msec() / 1000.0,
	}
	var is_new := not _found.has(key)
	var changed: bool = is_new or int(_found[key]["players"]) != int(entry["players"]) or String(_found[key]["name"]) != String(entry["name"])
	_found[key] = entry
	return changed
