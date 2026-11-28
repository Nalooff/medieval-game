class_name QuestDB
extends RefCounted
## Définition des quêtes. Chaque quête = objectifs séquentiels.
## Types d'objectifs :
##   kill    : tuer `count` ennemis dont la faction ou l'id == target
##   collect : posséder `count` exemplaires de l'objet `target`
##   talk    : parler à un PNJ (choix de dialogue "turn_in")
##   goto    : entrer dans le périmètre du lieu `target` (id de site)
## Champs facultatifs d'une quête :
##   requires : quêtes à avoir terminées avant de pouvoir la prendre
##   chapter  : intitulé de chapitre affiché au démarrage (intrigue principale)
##   main     : vrai pour l'intrigue principale (affichée en premier dans le HUD)
##   start_items / rewards{gold, items, take_items, flag, max_hp} / rewards_by_flag{flag: {gold, items}}
## Un objectif peut avoir "take_items" (retirés à la validation de l'étape).
##
## L'INTRIGUE PRINCIPALE « Le Corbeau d'Aldermere » :
##   bandits -> letter -> raven_insignias -> raven_whispers -> raven_ledger -> raven_confront -> raven_end

static var _quests: Dictionary = {}

## Objets de quête à ramasser dans le monde (voir QuestPickup). "sites" : ids de sites ou jetons
## ("@stones" = cercles de pierres, "@bandit_camps" = repaires de bandits, "@ledger" = camp du registre).
const PICKUP_DEFS := [
	{"id": "ale", "item": "ale_barrel", "name": "Tonneau de bière", "quest": "ale_barrel", "sites": ["ruins_2"], "model": "barrel"},
	{"id": "grain", "item": "grain_sack", "name": "Sac de grain", "quest": "grain", "sites": ["ruins_3", "@bandit_camps", "@bandit_camps"], "model": "sack"},
	{"id": "ore", "item": "iron_ore", "name": "Minerai de fer", "quest": "iron_ore", "sites": ["ruins_1", "ruins_1", "ruins_2", "ruins_3"], "model": "ore"},
	{"id": "moon", "item": "moonflower", "name": "Fleur de lune", "quest": "moonflower", "sites": ["@stones", "@stones"], "model": "flower", "night": true},
	{"id": "ledger", "item": "bandit_ledger", "name": "Registre du Corbeau", "quest": "raven_ledger", "sites": ["@ledger"], "model": "book"},
]


static func reset() -> void:
	_quests.clear()


static func get_quest(id: String) -> Dictionary:
	if _quests.is_empty():
		_build()
	return _quests.get(id, {})


static func all_ids() -> Array:
	if _quests.is_empty():
		_build()
	return _quests.keys()


# ------------------------------------------------------------------ lieux de l'intrigue (selon le monde généré)

static func _site_exists(id: String) -> bool:
	var wg = GameState.worldgen
	return wg != null and wg.site_by_id.has(id)


static func site_name(id: String) -> String:
	var wg = GameState.worldgen
	if wg != null and wg.site_by_id.has(id):
		return String(wg.site_by_id[id]["name"])
	return id


## Ids de points d'intérêt commençant par `prefix` (ex. "poi_stones_").
static func pois_of(prefix: String) -> Array:
	var out: Array = []
	var wg = GameState.worldgen
	if wg != null:
		for id in wg.poi_ids:
			if String(id).begins_with(prefix):
				out.append(String(id))
	return out


## Repaire où se cache le registre du Corbeau.
static func ledger_camp() -> String:
	return "poi_bandits_0" if _site_exists("poi_bandits_0") else "ruins_2"


## Repaire du chef des Corbeaux (Aubert, « le Corbeau »).
static func chief_camp() -> String:
	return "poi_bandits_1" if _site_exists("poi_bandits_1") else "ruins_3"


static func _resolve_sites(tokens: Array) -> Array:
	var out: Array = []
	for t in tokens:
		var s := String(t)
		match s:
			"@stones": out.append_array(pois_of("poi_stones_"))
			"@bandit_camps": out.append_array(pois_of("poi_bandits_"))
			"@ledger": out.append(ledger_camp())
			_: out.append(s)
	return out


## Objets à ramasser présents sur un site : [{pid, item, name, quest, model, night}, ...] (ids stables).
static func pickups_for_site(site_id: String) -> Array:
	var out: Array = []
	for def in PICKUP_DEFS:
		var n := 0
		for sid in _resolve_sites(def["sites"]):
			if sid == site_id:
				out.append({"pid": "%s_%s_%d" % [def["id"], site_id, n], "item": def["item"], "name": def["name"],
					"quest": def["quest"], "model": def["model"], "night": bool(def.get("night", false))})
				n += 1
	return out


## Sites où l'on peut trouver l'objet `item` (marqueurs de carte).
static func pickup_sites(item: String) -> Array:
	for def in PICKUP_DEFS:
		if def["item"] == item:
			return _resolve_sites(def["sites"])
	return []


# ------------------------------------------------------------------ définitions

static func _build() -> void:
	var camp_l := ledger_camp()
	var camp_c := chief_camp()

	# ============================== INTRIGUE PRINCIPALE ==============================
	_quests["bandits"] = {
		"title": "Les bandits des ruines", "main": true, "chapter": "Prologue — Les routes ne sont plus sûres",
		"summary": "Aldric, l'ancien d'Aldermere, veut que les routes soient sûres. Des bandits se cachent dans les ruines à l'ouest.",
		"objectives": [
			{"type": "kill", "target": "bandit", "count": 4, "text": "Éliminer les bandits des ruines"},
			{"type": "talk", "target": "elder_aldric", "text": "Retourner voir Aldric à Aldermere"},
		],
		"turn_in_text": "Les bandits ne menaceront plus personne.",
		"rewards": {"gold": 120, "items": {"healing_potion": 2}, "flag": "bandits_done"},
	}
	_quests["letter"] = {
		"title": "Une lettre pour le château", "main": true, "requires": ["bandits"],
		"summary": "Aldric te confie une lettre scellée pour l'intendant du château, à l'est de la rivière.",
		"start_items": {"sealed_letter": 1},
		"objectives": [
			{"type": "talk", "target": "steward_edmund", "text": "Remettre la lettre à l'intendant Edmund"},
		],
		"turn_in_text": "J'ai une lettre d'Aldric pour vous.",
		"rewards": {"gold": 80, "items": {"sword_iron": 1}, "take_items": {"sealed_letter": 1}},
	}
	_quests["raven_insignias"] = {
		"title": "Les insignes du Corbeau", "main": true, "chapter": "Chapitre I — Un oiseau noir",
		"requires": ["letter"],
		"summary": "La lettre d'Aldric parlait de brigands marqués d'un corbeau noir. L'intendant Edmund veut des preuves : trois insignes pris sur des bandits.",
		"objectives": [
			{"type": "collect", "target": "bandit_insignia", "count": 3, "text": "Rapporter trois insignes de bandits"},
			{"type": "talk", "target": "steward_edmund", "text": "Remettre les insignes à Edmund, au château"},
		],
		"rewards": {"gold": 100, "items": {"healing_potion": 2}, "take_items": {"bandit_insignia": 3}, "flag": "raven_known"},
	}
	_quests["raven_whispers"] = {
		"title": "Murmures à Ravenhollow", "main": true, "chapter": "Chapitre II — Ce que disent les bois",
		"requires": ["raven_insignias"],
		"summary": "Edmund soupçonne que les Corbeaux ont des complices. Wulf, le chasseur de Ravenhollow, surveille les bois du nord-ouest.",
		"objectives": [
			{"type": "goto", "target": "ravenhollow", "text": "Se rendre à Ravenhollow, au nord-ouest"},
			{"type": "talk", "target": "hunter_wulf", "text": "Interroger Wulf le chasseur"},
		],
		"rewards": {"gold": 60},
	}
	_quests["raven_ledger"] = {
		"title": "Le registre du Corbeau", "main": true, "chapter": "Chapitre III — Les comptes du Corbeau",
		"requires": ["raven_whispers"],
		"summary": "Wulf a vu des cavaliers aux couleurs du château rencontrer les Corbeaux. Leurs comptes sont gardés dans un repaire des bois.",
		"objectives": [
			{"type": "goto", "target": camp_l, "text": "Repérer le repaire : %s" % site_name(camp_l)},
			{"type": "kill", "target": "bandit", "count": 3, "text": "Éliminer les gardes du repaire"},
			{"type": "collect", "target": "bandit_ledger", "count": 1, "text": "Fouiller le repaire : trouver le registre"},
			{"type": "talk", "target": "steward_edmund", "text": "Apporter le registre à Edmund, au château"},
		],
		"rewards": {"gold": 150, "items": {"bow_hunter": 1, "arrow": 30}, "flag": "raven_ledger_found"},
	}
	_quests["raven_confront"] = {
		"title": "Trahison au château", "main": true, "chapter": "Chapitre IV — Le sceau du seigneur",
		"requires": ["raven_ledger"],
		"summary": "Le registre porte une initiale, « R. », et l'empreinte d'un sceau que seul le château utilise. Edmund n'ose pas accuser son seigneur : à toi de lui parler.",
		"objectives": [
			{"type": "talk", "target": "lord_roderick", "text": "Montrer le registre au seigneur Roderick"},
		],
		"rewards": {"gold": 80},
	}
	_quests["raven_end"] = {
		"title": "La chute du Corbeau", "main": true, "chapter": "Chapitre V — Le dernier vol",
		"requires": ["raven_confront"],
		"summary": "Le Corbeau est Aubert, le frère cadet de Roderick. Il se terre dans son repaire, entouré de ses hommes.",
		"objectives": [
			{"type": "goto", "target": camp_c, "text": "Gagner le repaire d'Aubert : %s" % site_name(camp_c)},
			{"type": "kill", "target": "raven_chief", "count": 1, "text": "Abattre Aubert, dit le Corbeau"},
			{"type": "collect", "target": "raven_mask", "count": 1, "text": "Prendre le masque du Corbeau"},
			{"type": "talk", "target": "lord_roderick", "text": "Rapporter le masque à Roderick"},
		],
		"rewards": {"flag": "raven_done", "take_items": {"raven_mask": 1}},
		"rewards_by_flag": {
			"raven_secret": {"gold": 300, "items": {"lord_signet": 1}},
			"raven_truth": {"gold": 180, "items": {"sword_knight": 1}},
		},
	}

	# ============================== QUÊTES ANNEXES ==============================
	_quests["herbs"] = {
		"title": "Herbes pour la guérisseuse",
		"summary": "Mara, la guérisseuse de Brookham, manque d'herbes médicinales. Elles poussent près du village.",
		"objectives": [
			{"type": "collect", "target": "herb_bundle", "count": 3, "text": "Cueillir des herbes médicinales autour de Brookham"},
			{"type": "talk", "target": "healer_mara", "text": "Rapporter les herbes à Mara"},
		],
		"turn_in_text": "J'ai les herbes que vous cherchiez.",
		"rewards": {"gold": 60, "items": {"mail": 1}, "take_items": {"herb_bundle": 3}},
	}
	_quests["ale_barrel"] = {
		"title": "Le tonneau de Tom",
		"summary": "Des brigands ont pillé un chariot de la brasserie de Tom, l'aubergiste d'Aldermere. Son meilleur tonneau a fini dans les ruines de l'est.",
		"objectives": [
			{"type": "collect", "target": "ale_barrel", "count": 1, "text": "Retrouver le tonneau dans les ruines de l'est"},
			{"type": "talk", "target": "innkeeper_tom", "text": "Rapporter le tonneau à Tom"},
		],
		"rewards": {"gold": 60, "items": {"cheese": 3}, "take_items": {"ale_barrel": 1}, "flag": "tom_friend"},
	}
	_quests["parcel"] = {
		"title": "Un colis pour Lina",
		"summary": "Brenna, la marchande d'Aldermere, doit faire parvenir un colis à Lina, la fermière de Stonefield, au sud-ouest.",
		"start_items": {"parcel": 1},
		"objectives": [
			{"type": "talk", "target": "merchant_lina", "text": "Livrer le colis à Lina, à Stonefield", "take_items": {"parcel": 1}},
			{"type": "talk", "target": "merchant_brenna", "text": "Dire à Brenna que le colis est livré"},
		],
		"rewards": {"gold": 70, "items": {"arrow": 20}},
	}
	_quests["grain"] = {
		"title": "Le pain de l'hiver",
		"summary": "Lina, de Stonefield, s'est fait voler trois sacs de blé par des bandits. Ils les cachent dans leurs repaires et leurs ruines.",
		"objectives": [
			{"type": "collect", "target": "grain_sack", "count": 3, "text": "Récupérer les sacs de grain volés (repaires de bandits)"},
			{"type": "talk", "target": "merchant_lina", "text": "Rapporter le grain à Lina"},
		],
		"rewards": {"gold": 90, "items": {"healing_potion": 2}, "take_items": {"grain_sack": 3}, "flag": "lina_friend"},
	}
	_quests["iron_ore"] = {
		"title": "Minerai pour la forge",
		"summary": "Gareth, le forgeron du château, n'a plus de fer. Les murs des vieilles ruines en sont pleins, mais les bandits y rôdent.",
		"objectives": [
			{"type": "collect", "target": "iron_ore", "count": 4, "text": "Ramasser du minerai de fer dans les ruines"},
			{"type": "talk", "target": "smith_gareth", "text": "Apporter le minerai à Gareth"},
		],
		"rewards": {"gold": 200, "take_items": {"iron_ore": 4}, "flag": "gareth_discount"},
	}
	_quests["moonflower"] = {
		"title": "Fleurs de lune",
		"requires": ["herbs"],
		"summary": "La petite Isabeau, de Brookham, a une fièvre étrange. Seule la fleur de lune, qui ne s'ouvre qu'à la nuit près des cercles de pierres, peut l'apaiser.",
		"objectives": [
			{"type": "collect", "target": "moonflower", "count": 2, "text": "Cueillir deux fleurs de lune la nuit, près des cercles de pierres"},
			{"type": "talk", "target": "healer_mara", "text": "Rapporter les fleurs à Mara, à Brookham"},
		],
		"rewards": {"gold": 100, "items": {"healing_potion": 4}, "take_items": {"moonflower": 2}, "max_hp": 10, "flag": "isabeau_saved"},
	}
	var treasure_objs: Array = []
	for tid in pois_of("poi_treasure_"):
		treasure_objs.append({"type": "goto", "target": tid, "text": "Trouver la cachette : %s" % site_name(tid)})
	if treasure_objs.is_empty():
		treasure_objs.append({"type": "goto", "target": "ruins_1", "text": "Fouiller les ruines de l'ouest"})
	treasure_objs.append({"type": "talk", "target": "hunter_wulf", "text": "Raconter à Wulf ce que tu as trouvé"})
	_quests["treasure_map"] = {
		"title": "Les cachettes du contrebandier",
		"summary": "Wulf a noté sur ses cartes les cachettes d'un vieux contrebandier. Il est trop vieux pour les visiter : il t'en laisse la primeur.",
		"objectives": treasure_objs,
		"rewards": {"gold": 200, "flag": "treasure_hunter"},
	}
	var shrine_objs: Array = []
	for sid in pois_of("poi_shrine_"):
		shrine_objs.append({"type": "goto", "target": sid, "text": "Se recueillir au sanctuaire : %s" % site_name(sid)})
	if shrine_objs.is_empty():
		shrine_objs.append({"type": "goto", "target": "stonefield", "text": "Marcher jusqu'à Stonefield"})
	shrine_objs.append({"type": "talk", "target": "monk_anselme", "text": "Retourner voir frère Anselme, à Stonefield"})
	_quests["pilgrimage"] = {
		"title": "Le pèlerinage",
		"summary": "Frère Anselme, de Stonefield, veut que les sanctuaires oubliés du pays reçoivent à nouveau la visite d'un pèlerin.",
		"objectives": shrine_objs,
		"rewards": {"gold": 120, "max_hp": 20, "flag": "pilgrim"},
	}
