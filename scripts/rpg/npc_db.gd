class_name NpcDB
extends RefCounted
## Liste des PNJ par lieu (identité, rôle, faction). Le placement (maison, travail, lieu de
## sociabilité) est calculé par le VillageSpawner à partir de la géométrie du site.

const VILLAGER_NAMES := ["Hugues", "Marthe", "Gilles", "Isabeau", "Perrin", "Aliénor", "Thibault",
	"Colette", "Renaud", "Jeanne", "Baptiste", "Mathilde", "Landry", "Odile", "Evrard", "Sibylle"]
const TRAVELER_NAMES := ["Aubin", "Ysoline", "Gaspard", "Bertrade", "Lothaire"]
const BANDIT_NAMES := ["Crâne", "Vipère", "Borgne", "Rasoir", "Loup", "Cendre", "Fouine", "Taillade"]


static func roster(site_id: String) -> Array:
	var r: Array = []
	match site_id:
		"aldermere":
			r.append(_npc("elder_aldric", "Aldric l'Ancien", "elder", "village"))
			r.append(_npc("merchant_brenna", "Brenna la marchande", "merchant", "village"))
			r.append(_npc("innkeeper_tom", "Tom l'aubergiste", "innkeeper", "village"))
			r.append_array(_group("ald_v", 5, "villager", "village", 0))
			r.append_array(_group("ald_g", 2, "guard", "village", 20))
		"castle":
			r.append(_npc("steward_edmund", "Edmund l'intendant", "steward", "castle"))
			r.append(_npc("smith_gareth", "Gareth le forgeron", "merchant", "castle"))
			r.append(_npc("lord_roderick", "Seigneur Roderick", "noble", "castle"))
			r.append_array(_group("cas_g", 6, "guard", "castle", 24))
			r.append_array(_group("cas_v", 3, "villager", "castle", 4))
		"brookham":
			r.append(_npc("healer_mara", "Mara la guérisseuse", "healer", "village"))
			r.append(_npc("merchant_otto", "Otto le marchand", "merchant", "village"))
			r.append_array(_group("bro_v", 4, "villager", "village", 8))
		"stonefield":
			r.append(_npc("merchant_lina", "Lina la fermière", "merchant", "village"))
			r.append_array(_group("sto_v", 4, "villager", "village", 12))
		"ravenhollow":
			r.append(_npc("hunter_wulf", "Wulf le chasseur", "merchant", "village"))
			r.append_array(_group("rav_v", 2, "villager", "village", 3))
		"ruins_1":
			r.append_array(_group("bandit_a", 4, "bandit", "bandit", 0))
		"ruins_2":
			r.append_array(_group("bandit_b", 2, "bandit", "bandit", 4))
		"ruins_3":
			r.append_array(_group("bandit_c", 2, "bandit", "bandit", 6))
		_:
			# Points d'intérêt : camps de voyageurs (rumeurs) / colporteurs (boutique) et repaires de bandits
			if site_id.begins_with("poi_camp"):
				var n := int(site_id.get_slice("_", 2))
				if n % 2 == 0:
					r.append(_npc("trav_" + site_id, TRAVELER_NAMES[n % TRAVELER_NAMES.size()], "villager", "village"))
				else:
					r.append(_npc("trader_" + site_id, "Colporteur " + TRAVELER_NAMES[(n + 2) % TRAVELER_NAMES.size()], "merchant", "village"))
			elif site_id.begins_with("poi_bandits"):
				r.append_array(_group(site_id + "_b", 3, "bandit", "bandit", 2 + int(site_id.get_slice("_", 2)) * 3))
	# --- intrigue principale : frère Anselme (Stonefield) et le chef des Corbeaux
	if site_id == "stonefield":
		r.append(_npc("monk_anselme", "Frère Anselme", "elder", "village"))
	if site_id == QuestDB.chief_camp():
		r.insert(0, _npc("raven_chief", "Aubert, dit le Corbeau", "bandit", "bandit"))
	return r


static var _site_of_cache: Dictionary = {}
static var _site_of_seed := -1


## Id du site où vit le PNJ `npc_id` ("" si inconnu).
static func site_of(npc_id: String) -> String:
	var wg = GameState.worldgen
	if wg == null:
		return ""
	if _site_of_seed != GameState.world_seed or _site_of_cache.is_empty():
		_site_of_cache.clear()
		_site_of_seed = GameState.world_seed
		for site in wg.sites:
			for n in roster(String(site["id"])):
				_site_of_cache[String(n["id"])] = String(site["id"])
	return String(_site_of_cache.get(npc_id, ""))


static func _npc(id: String, display_name: String, role: String, faction: String) -> Dictionary:
	return {"id": id, "name": display_name, "role": role, "faction": faction}


static func _group(prefix: String, count: int, role: String, faction: String, name_offset: int) -> Array:
	var out: Array = []
	for i in count:
		var names: Array = BANDIT_NAMES if role == "bandit" else VILLAGER_NAMES
		var nm: String = names[(i + name_offset) % names.size()]
		if role == "guard":
			nm = "Garde " + nm
		out.append(_npc("%s_%d" % [prefix, i], nm, role, faction))
	return out
