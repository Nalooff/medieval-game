class_name SiteManager
extends Node3D
## Charge / décharge les "sites" (villages, hameaux, château, ruines + leurs PNJ) selon la distance
## au joueur. La construction est étalée sur plusieurs frames (1 bâtiment par frame) pour éviter les saccades.
## Détecte aussi l'entrée dans un lieu (quêtes "goto", bannière de découverte).

const LOAD_DIST := 480.0
const UNLOAD_DIST := 640.0

var wg: WorldGen
var loaded: Dictionary = {}       # site_id -> Node3D
var _timer := 0.0
var _visited_check := 0.0


func _ready() -> void:
	name = "SiteManager"


func _process(delta: float) -> void:
	var pl: PlayerController = GameState.player as PlayerController
	if pl == null or not is_instance_valid(pl) or wg == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.5
		var p2 := Vector2(pl.global_position.x, pl.global_position.z)
		var anchors: Array[Vector2] = [p2]
		anchors.append_array(NetManager.anchor_positions())     # hôte : on charge aussi autour des autres joueurs
		for site in wg.sites:
			var id: String = site["id"]
			var d := 1e9
			for a in anchors:
				d = minf(d, a.distance_to(site["pos"]))
			if d < LOAD_DIST * GameSettings.view_distance and not loaded.has(id):
				_load_site(site)
			elif d > UNLOAD_DIST * maxf(GameSettings.view_distance, 1.0) and loaded.has(id):
				loaded[id].queue_free()
				loaded.erase(id)
	_visited_check -= delta
	if _visited_check <= 0.0:
		_visited_check = 1.0
		_check_locations(Vector2(pl.global_position.x, pl.global_position.z))


func _check_locations(p2: Vector2) -> void:
	for site in wg.sites:
		var id: String = site["id"]
		if p2.distance_to(site["pos"]) < float(site["radius"]) + 10.0:
			if not GameState.flags.has("visited_" + id):
				GameState.flags["visited_" + id] = true
				EventBus.notify.emit("Vous découvrez : %s" % site["name"], 4.0)
				if bool(site.get("poi", false)):
					_poi_discovered()
			EventBus.location_entered.emit(id)


## Récompenses d'exploration : paliers de points d'intérêt découverts.
const POI_MILESTONES := {3: 60, 6: 120, 10: 200, 15: 320, 19: 500}


func _poi_discovered() -> void:
	var n := 0
	for pid in wg.poi_ids:
		if GameState.flags.has("visited_" + pid):
			n += 1
	if POI_MILESTONES.has(n):
		var gold: int = POI_MILESTONES[n]
		Inventory.add_gold(gold)
		EventBus.notify.emit("Explorateur : %d lieux d'intérêt découverts ! (+%d or)" % [n, gold], 5.0)


## Force le chargement immédiat (sans étalement) d'un site : utilisé au démarrage autour du joueur.
func ensure_loaded(site_id: String) -> void:
	if not loaded.has(site_id):
		_load_site(wg.site_by_id[site_id])


func is_site_ready(site_id: String) -> bool:
	return loaded.has(site_id) and loaded[site_id].get_meta("ready", false)


# ------------------------------------------------------------------ construction

func _load_site(site: Dictionary) -> void:
	var id: String = site["id"]
	var root := Node3D.new()
	root.name = "Site_" + id
	var p: Vector2 = site["pos"]
	root.position = Vector3(p.x, float(site["height"]), p.y)
	root.set_meta("ready", false)
	add_child(root)
	loaded[id] = root
	_build_site(site, root)


func _build_site(site: Dictionary, root: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(site["id"])) + wg.seed_value
	var info := {"houses": [], "stalls": [], "plaza": root.global_position, "camp": []}
	match String(site["type"]):
		"village", "hamlet":
			await _build_village(site, root, rng, info)
		"castle":
			await _build_castle(site, root, rng, info)
		"ruins":
			await _build_ruins(site, root, rng, info)
		"shrine", "stones", "camp", "farm", "lookout", "treasure", "bandits":
			PoiBuilder.build(site, root, rng, info, wg)
			await get_tree().process_frame
	if not is_instance_valid(root):
		return
	_spawn_npcs(site, root, rng, info)
	if String(site["id"]) == "brookham":
		_spawn_herbs(site, root, rng)
	_spawn_quest_pickups(site, root)
	root.set_meta("ready", true)


## Objets de quête du site (visibles seulement quand la quête est active, voir QuestPickup).
func _spawn_quest_pickups(site: Dictionary, root: Node3D) -> void:
	var sid := String(site["id"])
	for def in QuestDB.pickups_for_site(sid):
		var h := absi(String(def["pid"]).hash())
		var ang := float(h % 628) / 100.0
		var ring := 3.6 + float(h % 7) * 0.45
		var lp := Vector3(cos(ang) * ring, 0.0, sin(ang) * ring)
		var g := root.to_global(lp)
		lp.y = wg.height_at(g.x, g.z) - root.global_position.y
		var pk := QuestPickup.new()
		pk.setup(def)
		pk.position = lp
		pk.rotation.y = ang
		root.add_child(pk)


func _build_village(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var center: Vector2 = site["pos"]
	var radius: float = site["radius"]
	var count: int = site["houses"]
	var custom := AssetLib.list_scenes("res://assets/models/buildings", "house_")

	# Puits central + torches
	var well := ProcBuildings.make_well()
	root.add_child(well)
	for a in 4:
		var torch := ProcBuildings.make_torch_post(true)
		var ang := float(a) / 4.0 * TAU + 0.4
		torch.position = Vector3(cos(ang) * 6.0, 0.0, sin(ang) * 6.0)
		root.add_child(torch)

	# Étals de marché
	var stall_count := 2 if String(site["type"]) == "village" else 1
	for i in stall_count:
		var stall := ProcBuildings.make_stall(rng)
		var ang2 := PI * float(i) + 1.1
		stall.position = Vector3(cos(ang2) * 9.0, 0.0, sin(ang2) * 9.0)
		stall.rotation.y = atan2(-cos(ang2), -sin(ang2))   # le comptoir (+Z) regarde la place
		root.add_child(stall)
		info["stalls"].append(stall.global_position - stall.global_transform.basis.z * 1.1)   # le marchand se tient derrière le comptoir

	# Maisons : plan déterministe calculé par WorldGen (le même que celui utilisé pour exclure l'herbe)
	var plan: Array = wg.house_plans.get(String(site["id"]), [])
	var hidx := 0
	for hp in plan:
		hidx += 1
		var local: Vector2 = hp["local"]
		var house: Node3D
		if not custom.is_empty():
			house = custom[rng.randi() % custom.size()].instantiate() as Node3D
			AssetLib.add_auto_collider(house)
			house.set_meta("door_local", Vector3(0, 0, 4.0))
		else:
			house = ProcBuildings.make_house(rng, "%s_h%d" % [site["id"], hidx], int(hp["variant"]))
		house.position = Vector3(local.x, 0.0, local.y)
		house.rotation.y = float(hp["yaw"])
		root.add_child(house)
		var door_local: Vector3 = house.get_meta("door_local", Vector3(0, 0, 4.0))
		info["houses"].append(house.to_global(door_local))
		await get_tree().process_frame
		if not is_instance_valid(root):
			return

	if VillageKit.available():
		_dress_village(root, rng, center, radius)

	# Quelques meules de foin en périphérie
	for i in 3:
		var a4 := rng.randf() * TAU
		var hay := ProcBuildings.make_haystack()
		hay.position = Vector3(cos(a4) * radius * 0.95, 0.0, sin(a4) * radius * 0.95)
		root.add_child(hay)


## Accessoires du kit Quaternius autour de la place : charrette, caisses, tonneaux de marché.
func _dress_village(root: Node3D, rng: RandomNumberGenerator, center: Vector2, radius: float) -> void:
	var specs := [
		["Prop_Wagon", 1.1 + PI * 0.5, 12.5, true],
		["Prop_Crate", 1.1 + 0.28, 9.4, true],
		["Prop_Crate", 1.1 + PI - 0.3, 9.6, true],
		["Prop_Crate", 1.1 + PI + 0.12, 9.0, true],
	]
	for sp in specs:
		var a: float = sp[1]
		var r: float = sp[2]
		var local := Vector2(cos(a), sin(a)) * r
		if wg.is_near_road(center.x + local.x, center.y + local.y):
			continue
		var prop := VillageKit.make_prop(sp[0], sp[3])
		if prop == null:
			continue
		prop.position = Vector3(local.x, 0.0, local.y)
		prop.rotation.y = rng.randf() * TAU if String(sp[0]) == "Prop_Crate" else atan2(-local.x, -local.y) + PI * 0.5
		root.add_child(prop)


func _build_castle(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var scene := AssetLib.find_scene("res://assets/models/buildings/castle.glb")
	var castle: Node3D
	if scene != null:
		castle = scene.instantiate() as Node3D
		AssetLib.add_auto_collider(castle)
	else:
		castle = ProcBuildings.make_castle(rng)
	root.add_child(castle)
	await get_tree().process_frame
	# Points de vie du château : maisons de cour = foyers, donjon = intendant
	for i in 4:
		var node := castle.get_node_or_null("CourtHouse%d" % i) as Node3D
		if node != null:
			info["houses"].append(node.to_global(node.get_meta("door_local", Vector3(0, 0, 4.0))))
	info["plaza"] = root.global_position + Vector3(0, 0, 8)
	info["stalls"].append(root.global_position + Vector3(-12, 0, 20))   # étal du forgeron


func _build_ruins(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var radius: float = site["radius"]
	var ruin := ProcBuildings.make_ruin(rng, radius)
	root.add_child(ruin)
	await get_tree().process_frame
	# Camp de bandits au centre
	var fire := ProcBuildings.make_campfire()
	root.add_child(fire)
	for i in 3:
		var ang := float(i) / 3.0 * TAU + rng.randf() * 0.5
		var tent := ProcBuildings.make_tent(rng)
		tent.position = Vector3(cos(ang) * 6.5, 0.0, sin(ang) * 6.5)
		tent.rotation.y = -ang
		root.add_child(tent)
	info["camp"] = [root.global_position]


# ------------------------------------------------------------------ PNJ

func _spawn_npcs(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var id: String = site["id"]
	var typ: String = site["type"]
	var radius: float = site["radius"]
	var center: Vector3 = root.global_position
	var houses: Array = info["houses"]
	var stalls: Array = info["stalls"]
	var plaza: Vector3 = info["plaza"]
	var merchant_idx := 0
	var guard_idx := 0
	var i := 0
	var npc_root := Node3D.new()
	npc_root.name = "Npcs"
	root.add_child(npc_root)

	for data in NpcDB.roster(id):
		if GameState.dead_npcs.has(data["id"]):
			continue
		var home := plaza
		if not houses.is_empty():
			home = houses[i % houses.size()]
		var work := plaza
		var social := plaza + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5))
		match String(data["role"]):
			"merchant":
				work = stalls[merchant_idx % stalls.size()] if not stalls.is_empty() else plaza + Vector3(4, 0, 0)
				merchant_idx += 1
				social = plaza + Vector3(3, 0, 3)
			"elder":
				work = plaza + Vector3(3, 0, 2)
			"innkeeper":
				work = houses[0] if not houses.is_empty() else plaza
				home = work
			"healer":
				work = houses[1 % maxi(1, houses.size())] if not houses.is_empty() else plaza
				home = work
			"steward":
				work = center + Vector3(0, 0, -2)
				home = work
			"noble":
				work = center + Vector3(0, 0, -6)
				home = work
			"guard":
				var a := (float(guard_idx) / 6.0) * TAU + 0.5
				if typ == "castle":
					work = center + Vector3(cos(a) * 36.0, 0, sin(a) * 36.0)
					social = center + Vector3(0, 0, 50.0 + guard_idx * 1.5)   # devant la porte
				else:
					work = center + Vector3(cos(a) * radius * 0.7, 0, sin(a) * radius * 0.7)
					social = center + Vector3(cos(a + PI) * radius * 0.7, 0, sin(a + PI) * radius * 0.7)
				guard_idx += 1
			"bandit":
				var a2 := rng.randf() * TAU
				var camp: Vector3 = info["camp"][0] if not info["camp"].is_empty() else center
				work = camp + Vector3(cos(a2) * 4.0, 0, sin(a2) * 4.0)
				home = work
				social = work
			_:
				var a3 := rng.randf() * TAU
				var rr := rng.randf_range(radius * 0.5, radius * 0.85)
				work = center + Vector3(cos(a3) * rr, 0, sin(a3) * rr)
		if typ == "camp":
			# Camp de voyageur / colporteur : le PNJ reste près du feu
			var ac := rng.randf() * TAU
			work = center + Vector3(cos(ac) * 2.8, 0, sin(ac) * 2.8)
			home = work
			social = work
		var npc := Npc.new()
		npc.setup(data, id, home, work, social)
		npc_root.add_child(npc)
		i += 1


func _spawn_herbs(site: Dictionary, root: Node3D, rng: RandomNumberGenerator) -> void:
	var center: Vector2 = site["pos"]
	for i in 6:
		var pid := "herb_%d" % i
		if GameState.flags.has("picked_" + pid):
			continue
		var ang := float(i) / 6.0 * TAU + 0.3
		var r := rng.randf_range(85.0, 130.0)
		var x := center.x + cos(ang) * r
		var z := center.y + sin(ang) * r
		var h := wg.height_at(x, z)
		if h < WorldGen.WATER_LEVEL + 0.5:
			continue
		var herb := HerbPickup.new()
		herb.pickup_id = pid
		root.add_child(herb)
		herb.global_position = Vector3(x, h, z)
