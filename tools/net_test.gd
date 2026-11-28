extends Node
# usage: -- host <port> <password> <max> | client <name> <port> <password> [master]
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
	var err := NetManager.host_lobby({"name": "Lobby test", "port": int(a[1]), "password": a[2], "max_players": int(a[3]), "seed": 424242, "public": true, "master_url": "http://127.0.0.1:8787", "host_name": "Hote", "host_kind": "Knight"})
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
	var lc := NetManager.lobby_client()
	lc.fetch_list("127.0.0.1:8787")
	var lr: Array = await lc.list_received
	print("N[%s] master list ok=%s count=%d %s" % [nm, lr[0], lr[1].size(), str(lr[1].map(func(l): return l["name"] + " " + str(l["players"]) + "/" + str(l["max_players"])))])
	await get_tree().create_timer(4.0).timeout
	NetManager.close()
