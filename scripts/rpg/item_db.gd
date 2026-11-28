class_name ItemDB
extends RefCounted
## Base de données des objets + économie simple (prix d'achat/vente, stocks des marchands).

static var _items: Dictionary = {}

# Stock initial des marchands : merchant_id -> {item_id: quantité}
const TRADER_STOCK := {"bread": 8, "apple": 10, "cheese": 6, "healing_potion": 5, "arrow": 60, "tunic": 1, "bow_hunter": 1}
const INITIAL_STOCK := {
	"merchant_brenna": {"bread": 12, "apple": 12, "cheese": 6, "healing_potion": 4, "arrow": 80,
		"sword_iron": 1, "bow_hunter": 1, "tunic": 2},
	"merchant_otto": {"bread": 10, "cheese": 8, "healing_potion": 6, "arrow": 50, "tunic": 2, "mail": 1},
	"merchant_lina": {"apple": 30, "bread": 20, "cheese": 10, "arrow": 40},
	"smith_gareth": {"sword_iron": 3, "sword_knight": 1, "bow_long": 1, "mail": 2, "plate": 1, "arrow": 120},
	"innkeeper_tom": {"bread": 15, "cheese": 8, "apple": 10},
	"hunter_wulf": {"bow_hunter": 2, "bow_long": 1, "arrow": 200, "apple": 8},
}

# Modificateur de prix par lieu (économie simple : le château est plus cher, les hameaux moins)
const SITE_PRICE_MOD := {
	"aldermere": 1.0, "brookham": 0.95, "stonefield": 0.9, "ravenhollow": 0.9, "castle": 1.25,
}


static func get_item(id: String) -> ItemData:
	if _items.is_empty():
		_build()
	return _items.get(id, null)


static func all_ids() -> Array:
	if _items.is_empty():
		_build()
	return _items.keys()


static func buy_price(id: String, site_id: String = "aldermere") -> int:
	var it := get_item(id)
	if it == null:
		return 0
	var mod: float = SITE_PRICE_MOD.get(site_id, 1.0)
	if site_id == "castle" and bool(GameState.flags.get("gareth_discount", false)):
		mod *= 0.8          # récompense de la quête « Minerai pour la forge »
	return maxi(1, int(round(it.value * 1.3 * mod)))


static func sell_price(id: String) -> int:
	var it := get_item(id)
	if it == null or it.type == ItemData.Type.QUEST:
		return 0
	return maxi(1, int(round(it.value * 0.5)))


## --- Stocks des marchands (persistés dans GameState.flags["stock"]) ---
static func get_stock(merchant_id: String) -> Dictionary:
	var all_stock: Dictionary = GameState.flags.get("stock", {})
	if not all_stock.has(merchant_id):
		var base: Dictionary = INITIAL_STOCK.get(merchant_id, {})
		if base.is_empty() and merchant_id.begins_with("trader_"):
			base = TRADER_STOCK        # colporteurs des camps : marchandises de voyage
		all_stock[merchant_id] = base.duplicate()
		GameState.flags["stock"] = all_stock
	return all_stock[merchant_id]


static func _def(id: String, display_name: String, desc: String, type: int, value: int, extra: Dictionary = {}) -> void:
	var it := ItemData.new()
	it.id = id
	it.display_name = display_name
	it.description = desc
	it.type = type
	it.value = value
	it.damage = extra.get("damage", 0.0)
	it.heal = extra.get("heal", 0.0)
	it.defense = extra.get("defense", 0.0)
	it.icon_color = extra.get("color", Color(0.7, 0.7, 0.7))
	_items[id] = it


static func _build() -> void:
	var W := ItemData.Type.WEAPON
	var B := ItemData.Type.BOW
	var A := ItemData.Type.ARMOR
	var C := ItemData.Type.CONSUMABLE
	var M := ItemData.Type.AMMO
	var Q := ItemData.Type.QUEST
	var X := ItemData.Type.MISC
	_def("sword_rusty", "Épée rouillée", "Une vieille lame ébréchée. Mieux que rien.", W, 15, {"damage": 12.0, "color": Color(0.55, 0.45, 0.4)})
	_def("sword_iron", "Épée de fer", "Une épée solide forgée par un artisan local.", W, 90, {"damage": 20.0, "color": Color(0.75, 0.78, 0.82)})
	_def("sword_knight", "Épée de chevalier", "Lame équilibrée, digne de la garde du château.", W, 300, {"damage": 30.0, "color": Color(0.9, 0.92, 1.0)})
	_def("bow_hunter", "Arc de chasseur", "Arc court en frêne, léger et précis.", B, 80, {"damage": 25.0, "color": Color(0.5, 0.35, 0.2)})
	_def("bow_long", "Arc long", "Grande portée et grande puissance.", B, 250, {"damage": 38.0, "color": Color(0.6, 0.45, 0.25)})
	_def("arrow", "Flèche", "Munition pour arc.", M, 1, {"color": Color(0.8, 0.7, 0.5)})
	_def("tunic", "Tunique matelassée", "Protection légère contre les coups.", A, 20, {"defense": 2.0, "color": Color(0.5, 0.4, 0.3)})
	_def("mail", "Cotte de mailles", "Anneaux d'acier entrelacés.", A, 220, {"defense": 6.0, "color": Color(0.6, 0.62, 0.68)})
	_def("plate", "Armure de plates", "Armure complète de chevalier.", A, 600, {"defense": 10.0, "color": Color(0.8, 0.82, 0.9)})
	_def("bread", "Pain", "Rend 15 points de vie.", C, 3, {"heal": 15.0, "color": Color(0.8, 0.6, 0.3)})
	_def("apple", "Pomme", "Rend 8 points de vie.", C, 2, {"heal": 8.0, "color": Color(0.8, 0.2, 0.2)})
	_def("cheese", "Fromage", "Rend 20 points de vie.", C, 6, {"heal": 20.0, "color": Color(0.95, 0.85, 0.4)})
	_def("healing_potion", "Potion de soin", "Rend 60 points de vie.", C, 40, {"heal": 60.0, "color": Color(0.9, 0.2, 0.4)})
	_def("herb_bundle", "Botte d'herbes médicinales", "Cueillies pour la guérisseuse.", Q, 0, {"color": Color(0.3, 0.7, 0.3)})
	_def("sealed_letter", "Lettre scellée", "Destinée à l'intendant du château.", Q, 0, {"color": Color(0.9, 0.85, 0.7)})
	_def("bandit_insignia", "Insigne de bandit", "Un trophée sinistre.", X, 5, {"color": Color(0.4, 0.1, 0.1)})
	_def("bandit_ledger", "Registre du Corbeau", "Des colonnes de chiffres, des noms de villages... et une initiale en marge : « R. ».", Q, 0, {"color": Color(0.35, 0.12, 0.12)})
	_def("raven_mask", "Masque du Corbeau", "Un masque d'oiseau noir, taillé dans le cuir. Il sent la fumée et le sang.", Q, 0, {"color": Color(0.1, 0.1, 0.12)})
	_def("parcel", "Colis de Brenna", "Un paquet ficelé, lourd comme des pièces.", Q, 0, {"color": Color(0.7, 0.55, 0.35)})
	_def("ale_barrel", "Tonneau de bière", "La « Réserve » de l'auberge de Tom.", Q, 0, {"color": Color(0.55, 0.35, 0.18)})
	_def("grain_sack", "Sac de grain", "Un sac de blé, encore marqué du sceau de Stonefield.", Q, 0, {"color": Color(0.85, 0.75, 0.5)})
	_def("iron_ore", "Minerai de fer", "Un bloc de roche sombre veinée de rouille.", Q, 0, {"color": Color(0.35, 0.3, 0.3)})
	_def("moonflower", "Fleur de lune", "Une corolle pâle qui luit faiblement dans le noir.", Q, 0, {"color": Color(0.6, 0.85, 1.0)})
	_def("lord_signet", "Chevalière de Roderick", "Frappée aux armes du château : les portes s'ouvrent devant elle.", X, 250, {"color": Color(0.9, 0.75, 0.2)})
