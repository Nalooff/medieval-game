extends Node
# usage: -- host <port> <password> <max> | client <name> <port> <password>
# Teste aussi la liste LAN (LobbyDirectory) : l'hôte annonce, le client l'écoute (UDP broadcast + loopback).
var role := ""
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	role = a[0]
	NetManager.chat_message.connect(func(sender, text, system): print("N[%s] chat: %s%s" % [role, "" if system else sender + ": ", text]))
	NetManager.players_changed.connect(func(): print("N[%s] players=%s" % [role, str(NetManager.players.values().map(func(p): return p["name"]))]))
	if role == "host": await _host(a)
	else: await _client(a)
	get_tree().quit()
func _host(a: Array) -> void:
	var err := NetManager.host_lobby({"name": "Lobby test", "port": int(a[1]), "password": a[2], "max_players": int(a[3]), "seed": 424242, "lan_only": true, "host_name": "Hote", "host_kind": "Knight"})
	print("N[host] host_lobby err=", err)
	NetManager.notify_world_ready()
	await get_tree().create_timer(6.0).timeout
	NetManager.send_chat("bonjour du serveur")
	await get_tree().create_timer(16.0).timeout
	print("N[host] final players=", NetManager.players.size())
	NetManager.close()
func _client(a: Array) -> void:
	var nm: String = a[1]
	var t0 := Time.get_ticks_msec()
	NetManager.join("127.0.0.1", int(a[2]), a[3], nm, "Mage")
	var res: Array = await NetManager.join_result
	print("N[%s] join ok=%s reason='%s'" % [nm, res[0], res[1]])
	if not res[0]:
		return
	print("N[%s] seed=%s lobby=%s" % [nm, res[2]["lobby"]["seed"], res[2]["lobby"]["name"]])
	NetManager.notify_world_ready()
	await get_tree().create_timer(2.0).timeout
	NetManager.send_chat("salut de " + nm)
	await get_tree().create_timer(5.0).timeout
	var lerr := NetManager.directory.listen()
	await get_tree().create_timer(2.5).timeout
	var lobbies := NetManager.all_lobbies()
	print("N[%s] LAN listen err=%s count=%d %s" % [nm, lerr, lobbies.size(), str(lobbies.map(func(l): return "%s %d/%d lock=%s src=%s" % [l["name"], l["players"], l["max"], l["private"], l["source"]]))])
	NetManager.directory.stop_listening()
	await get_tree().create_timer(4.0).timeout
	NetManager.close()
