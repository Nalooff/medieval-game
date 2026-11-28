class_name LobbyDirectory
extends RefCounted
## Liste des lobbys du RÉSEAU LOCAL, sans que personne ne tape d'adresse.
##
## HÔTE : advertise() envoie chaque seconde un petit paquet UDP « je suis un lobby » (broadcast + loopback).
## NAVIGATEUR : listen() reçoit ces paquets ; `lobbies` = lobbys vus ces dernières secondes.
## Le mot de passe n'est JAMAIS envoyé : seulement l'indicateur « private ».
## Pour Internet, voir LobbyBoard. Cette classe est sondée (poll) par l'autoload NetManager.

const GAME_ID := "medieval"
const DISCOVERY_PORT := 24566
const SEND_EVERY := 1.0
const EXPIRE_AFTER := 3.5

## Lobbys vus : [{id, name, private, host, players, max, version, address, port, source}]
var lobbies: Array[Dictionary] = []

var _sender: PacketPeerUDP
var _listener: PacketPeerUDP
var _info: Dictionary = {}
var _send_timer := 0.0
var _seen: Dictionary = {}   # id -> {entry, last}
var _clock := 0.0
var _id: int = randi()


## Démarre (ou met à jour) l'annonce. `info` : {name, private, host, players, max, port, version}
func advertise(info: Dictionary) -> void:
	_info = info
	if _sender == null:
		_sender = PacketPeerUDP.new()
		_sender.set_broadcast_enabled(true)
	_send_timer = 0.0   # envoi immédiat


func stop_advertising() -> void:
	_info = {}
	if _sender != null:
		_sender.close()
		_sender = null


## Commence l'écoute. Renvoie une erreur (ERR_ALREADY_IN_USE) si un autre jeu de ce PC écoute déjà.
func listen() -> Error:
	if _listener != null:
		return OK
	_listener = PacketPeerUDP.new()
	var err := _listener.bind(DISCOVERY_PORT)
	if err != OK:
		_listener = null
	return err


func stop_listening() -> void:
	if _listener != null:
		_listener.close()
		_listener = null
	_seen.clear()
	lobbies.clear()


func is_listening() -> bool:
	return _listener != null


func clear() -> void:
	_seen.clear()
	lobbies.clear()


func poll(dt: float) -> void:
	_clock += dt
	if not _info.is_empty() and _sender != null:
		_send_timer -= dt
		if _send_timer <= 0.0:
			_send_timer = SEND_EVERY
			_send_packet()
	if _listener != null:
		while _listener.get_available_packet_count() > 0:
			var text := _listener.get_packet().get_string_from_utf8()
			var ip := _listener.get_packet_ip()
			var parsed: Variant = JSON.parse_string(text)
			if typeof(parsed) != TYPE_DICTIONARY or String(parsed.get("game", "")) != GAME_ID:
				continue
			var d: Dictionary = parsed
			d["address"] = ip
			_seen[int(d.get("id", 0))] = {"entry": d, "last": _clock}
		_rebuild()


func _send_packet() -> void:
	var d := _info.duplicate()
	d["game"] = GAME_ID
	d["id"] = _id
	var data := JSON.stringify(d).to_utf8_buffer()
	for dest in ["255.255.255.255", "127.0.0.1"]:
		_sender.set_dest_address(dest, DISCOVERY_PORT)
		_sender.put_packet(data)


func _rebuild() -> void:
	lobbies.clear()
	for id in _seen.keys():
		var rec: Dictionary = _seen[id]
		if _clock - float(rec["last"]) > EXPIRE_AFTER:
			_seen.erase(id)
			continue
		var e: Dictionary = rec["entry"]
		var port := int(e.get("port", 0))
		if port <= 0 or port > 65535:
			continue
		lobbies.append({"id": id, "name": String(e.get("name", "?")).left(40), "private": bool(e.get("private", false)),
			"host": String(e.get("host", "?")).left(20), "players": int(e.get("players", 1)), "max": int(e.get("max", 8)),
			"version": String(e.get("version", "?")), "address": String(e["address"]), "port": port, "source": "lan"})
	lobbies.sort_custom(func(a, b): return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0)
