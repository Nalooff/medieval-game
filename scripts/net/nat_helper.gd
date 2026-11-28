class_name NatHelper
extends Node
## Rend un PC domestique joignable depuis Internet, sans serveur :
##   1. demande au routeur (UPnP) de rediriger le port UDP du jeu vers ce PC,
##   2. trouve l'IP publique (petites requêtes HTTPS, plusieurs services essayés à tour de rôle ; la réponse du routeur en dernier recours),
##   3. trouve l'adresse LAN de ce PC (les joueurs du MÊME réseau, qui ne peuvent pas utiliser l'adresse publique, s'y connectent).
## Tout est « au mieux » ; `message` dit en clair ce qui a marché, pour que l'hôte voie pourquoi un ami ne peut pas rejoindre.
##
## La redirection n'est PAS supprimée à la fermeture du lobby : elle est louée LEASE secondes et renouvelée pendant l'hébergement,
## elle expire donc d'elle-même (supprimer depuis le thread principal bloque et échoue souvent sur les box).

signal finished(ok: bool)
signal ip_found   # l'adresse publique est connue : le lobby peut être listé même si l'UPnP travaille encore

const LEASE := 1800
const PUBLIC_IP_URLS: Array[String] = ["https://api.ipify.org", "https://icanhazip.com", "https://checkip.amazonaws.com"]

var public_ip := ""
## Notre propre IP publique, conservée après stop() (le navigateur s'en sert pour repérer les lobbys de notre réseau).
var own_ip := ""
var lan_ip := ""
var port_open := false      # le routeur a accepté la redirection
var message := ""
var _port := 0
var _upnp_external := ""
var _thread: Thread
var _pending := 0
var _service_index := 0
var _renew_in := 0.0
var _hosting := false
var _upnp_first := false    # le premier UPnP compte comme une étape de open() ; les suivants sont des renouvellements


func open(port: int) -> void:
	_port = port
	_pending = 2
	_hosting = true
	public_ip = ""
	lan_ip = _find_lan_ip()
	_upnp_first = true
	message = "Ouverture du port %d sur votre routeur..." % port
	_start_upnp()
	_service_index = 0
	_lookup_public_ip()


## Pour ceux qui REJOIGNENT seulement : trouve notre IP publique (pour savoir si un lobby est sur notre réseau).
func detect_own_ip() -> void:
	if own_ip != "":
		return
	_pending = 1
	_service_index = 0
	_lookup_public_ip()


## Arrête le renouvellement (le routeur supprime la redirection tout seul après le bail).
func stop() -> void:
	_hosting = false
	port_open = false
	public_ip = ""
	message = ""


func _process(dt: float) -> void:
	if _hosting and port_open and _thread == null:
		_renew_in -= dt
		if _renew_in <= 0.0:
			_start_upnp()   # même appel = renouvellement


func _exit_tree() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


# ----------------------------------------------------------------- UPnP (appels bloquants -> thread)
func _start_upnp() -> void:
	if _thread != null:
		return
	_renew_in = LEASE * 0.5
	_thread = Thread.new()
	_thread.start(_run_upnp)


func _run_upnp() -> void:
	var u := UPNP.new()
	var ok := false
	var external := ""
	if u.discover(2000) == UPNP.UPNP_RESULT_SUCCESS and u.get_gateway() != null and u.get_gateway().is_valid_gateway():
		ok = u.add_port_mapping(_port, _port, "Open World Medieval", "UDP", LEASE) == UPNP.UPNP_RESULT_SUCCESS
		external = u.query_external_address()
	call_deferred("_upnp_done", ok, external)


func _upnp_done(ok: bool, external: String) -> void:
	_thread.wait_to_finish()
	_thread = null
	var first := _upnp_first
	_upnp_first = false
	port_open = ok
	_upnp_external = external
	if public_ip == "" and external.is_valid_ip_address() and not _is_private(external):
		public_ip = external
		own_ip = external
		ip_found.emit()
	_update_message()
	if first:
		_step_done()


# ----------------------------------------------------------------- IP publique
func _lookup_public_ip() -> void:
	if _service_index >= PUBLIC_IP_URLS.size():
		_step_done()
		return
	var req := HTTPRequest.new()
	req.name = "PublicIpLookup%d" % _service_index
	req.timeout = 6.0
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		var ip := body.get_string_from_utf8().strip_edges()
		if code == 200 and ip.is_valid_ip_address():
			if _hosting:
				public_ip = ip
			own_ip = ip
			_update_message()
			ip_found.emit()
			_step_done()
		else:
			_service_index += 1
			_lookup_public_ip())   # service suivant
	if req.request(PUBLIC_IP_URLS[_service_index]) != OK:
		req.queue_free()
		_service_index += 1
		_lookup_public_ip()


## `finished` est émis quand la tentative UPnP ET la recherche d'IP publique sont terminées.
func _step_done() -> void:
	_pending -= 1
	if _pending == 0:
		if _hosting:
			_update_message()
		finished.emit(port_open)


func _update_message() -> void:
	if not _hosting:
		return
	var parts: Array[String] = []
	parts.append("UPnP : port %d ouvert sur votre routeur." % _port if port_open else
		"UPnP : votre routeur n'a pas ouvert le port %d automatiquement - redirigez le port UDP %d vers ce PC dans les réglages de la box." % [_port, _port])
	if public_ip == "":
		parts.append("IP publique introuvable (pas d'Internet ?) : le lobby n'est listé que sur votre réseau local.")
	else:
		parts.append("Adresse publique : %s:%d" % [public_ip, _port])
		if _upnp_external != "" and _is_private(_upnp_external):
			parts.append("Votre routeur annonce une adresse privée (%s) : votre fournisseur partage une adresse entre abonnés (CGNAT), les joueurs hors de votre réseau ne pourront pas vous joindre (utilisez un VPN)." % _upnp_external)
	message = "\n".join(parts)


# ----------------------------------------------------------------- utilitaires
func _find_lan_ip() -> String:
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and _is_private(a) and not a.begins_with("169.254.") and not a.begins_with("127."):
			return a
	return ""


static func _is_private(ip: String) -> bool:
	if ip.begins_with("10.") or ip.begins_with("192.168.") or ip.begins_with("169.254."):
		return true
	if ip.begins_with("172."):
		var second := int(ip.split(".")[1])
		return second >= 16 and second <= 31
	if ip.begins_with("100."):
		var s2 := int(ip.split(".")[1])
		return s2 >= 64 and s2 <= 127   # plage CGNAT
	return false
