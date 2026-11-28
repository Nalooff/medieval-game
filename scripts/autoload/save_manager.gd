extends Node
## Sauvegarde / chargement JSON versionné (user://save_<slot>.json) + sauvegarde auto toutes les 5 min.
## Contenu : joueur, cheval, horloge, météo, inventaire, quêtes, drapeaux, PNJ morts, stocks marchands.
## Le monde lui-même est régénéré depuis la graine (seed) : inutile de sauvegarder le terrain.

const VERSION := 1
const AUTOSAVE_INTERVAL := 300.0

var _autosave_timer := AUTOSAVE_INTERVAL


func _process(delta: float) -> void:
	if not GameState.in_game:
		return
	_autosave_timer -= delta
	if _autosave_timer <= 0.0:
		_autosave_timer = AUTOSAVE_INTERVAL
		if GameState.player != null and not GameState.player.health.is_dead:
			save_game("auto", true)


func path_for(slot: String) -> String:
	return "user://save_%s.json" % slot


func has_save() -> bool:
	return latest_slot() != ""


## Slot le plus récent ("manual" ou "auto"), "" s'il n'y en a pas.
func latest_slot() -> String:
	var best := ""
	var best_time := -1.0
	for slot in ["manual", "auto"]:
		var d := read_save(slot)
		if not d.is_empty() and float(d.get("saved_at", 0)) > best_time:
			best_time = float(d.get("saved_at", 0))
			best = slot
	return best


func save_game(slot: String = "manual", silent: bool = false) -> bool:
	if NetManager.is_online():
		if not silent:
			EventBus.notify.emit("Sauvegarde désactivée en ligne.", 2.5)
		return false
	var player: PlayerController = GameState.player as PlayerController
	if player == null or not GameState.in_game:
		return false
	var horse: Horse = GameState.horse as Horse
	var data := {
		"version": VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"seed": GameState.world_seed,
		"playtime": GameState.playtime,
		"player": {
			"pos": _v3(player.global_position),
			"yaw": player.camera_rig.yaw if player.camera_rig != null else 0.0,
			"health": player.health.current,
			"stamina": player.stamina,
			"weapon": player.weapon,
			"mounted": player.mounted_horse != null,
		},
		"horse": {
			"pos": _v3(horse.global_position) if horse != null else [0, 0, 0],
			"heading": horse.rotation.y if horse != null else 0.0,
			"stamina": horse.stamina if horse != null else 100.0,
		},
		"clock": {"hour": WorldClock.hour, "day": WorldClock.day},
		"weather": WeatherManager.to_dict(),
		"inventory": Inventory.to_dict(),
		"quests": QuestManager.to_dict(),
		"flags": GameState.flags,
		"dead_npcs": GameState.dead_npcs.keys(),
	}
	var f := FileAccess.open(path_for(slot), FileAccess.WRITE)
	if f == null:
		EventBus.game_saved.emit(false)
		EventBus.notify.emit("Échec de la sauvegarde.", 3.0)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	EventBus.game_saved.emit(true)
	if not silent:
		EventBus.notify.emit("Partie sauvegardée.", 2.5)
	else:
		EventBus.notify.emit("Sauvegarde automatique.", 1.5)
	return true


func read_save(slot: String) -> Dictionary:
	var path := path_for(slot)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary and int(parsed.get("version", 0)) <= VERSION:
		return parsed
	return {}


## Applique une sauvegarde lue à la partie en cours (le monde doit déjà exister, même graine).
func apply_save(data: Dictionary) -> bool:
	var player: PlayerController = GameState.player as PlayerController
	if data.is_empty() or player == null:
		return false
	GameState.playtime = float(data.get("playtime", 0.0))
	GameState.flags = data.get("flags", {})
	player.apply_hp_bonus(false)
	GameState.dead_npcs = {}
	for id in data.get("dead_npcs", []):
		GameState.dead_npcs[String(id)] = true
	get_tree().call_group("loot_chests", "refresh_from_flags")   # coffres déjà instanciés : relire leur état
	WorldClock.set_time(float(data["clock"]["hour"]), int(data["clock"]["day"]))
	WeatherManager.from_dict(data.get("weather", {}))
	Inventory.from_dict(data.get("inventory", {}))
	QuestManager.from_dict(data.get("quests", {}))

	if player.mounted_horse != null:
		player.dismount()
	var pd: Dictionary = data["player"]
	var pp: Array = pd["pos"]
	var horse: Horse = GameState.horse as Horse
	if horse != null:
		var hd: Dictionary = data["horse"]
		var hp: Array = hd["pos"]
		horse.teleport_to(Vector3(hp[0], hp[1], hp[2]))
		horse.rotation.y = float(hd.get("heading", 0.0))
		horse._heading = horse.rotation.y
		horse.stamina = float(hd.get("stamina", 100.0))
	player.health.revive(1.0)
	player.stand_up()
	player.health.current = float(pd["health"])
	player.stamina = float(pd["stamina"])
	player.weapon = int(pd.get("weapon", 1))
	player._update_weapon_visuals()
	player.teleport_to(Vector3(pp[0], pp[1], pp[2]))
	if player.camera_rig != null:
		player.camera_rig.yaw = float(pd.get("yaw", 0.0))
	if bool(pd.get("mounted", false)) and horse != null:
		player.mount(horse)
	EventBus.inventory_changed.emit()
	EventBus.game_loaded.emit(true)
	EventBus.notify.emit("Partie chargée.", 2.5)
	return true


func load_latest() -> bool:
	if NetManager.is_online():
		return false
	var slot := latest_slot()
	if slot == "":
		return false
	return apply_save(read_save(slot))


func _v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
