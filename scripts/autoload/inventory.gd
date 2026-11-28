extends Node
## Inventaire du joueur : objets (id -> quantité), or, équipement.

## Bonus de dégâts de toutes les épées (+10 %).
const SWORD_DAMAGE_BONUS := 1.1

var items: Dictionary = {}
var gold: int = 0
var equipped: Dictionary = {"melee": "", "ranged": "", "armor": ""}


func reset_to_start() -> void:
	items = {"sword_rusty": 1, "bow_hunter": 1, "tunic": 1, "bread": 3, "arrow": 20, "healing_potion": 1}
	gold = 40
	equipped = {"melee": "sword_rusty", "ranged": "bow_hunter", "armor": "tunic"}
	EventBus.inventory_changed.emit()


func count(id: String) -> int:
	return int(items.get(id, 0))


func has(id: String, amount: int = 1) -> bool:
	return count(id) >= amount


func add(id: String, amount: int = 1) -> void:
	if ItemDB.get_item(id) == null or amount <= 0:
		return
	items[id] = count(id) + amount
	EventBus.item_added.emit(id, amount)
	EventBus.inventory_changed.emit()


func remove(id: String, amount: int = 1) -> bool:
	if not has(id, amount):
		return false
	items[id] = count(id) - amount
	if items[id] <= 0:
		items.erase(id)
		# Retire l'équipement s'il n'en reste plus
		for slot in equipped.keys():
			if equipped[slot] == id:
				equipped[slot] = ""
	EventBus.inventory_changed.emit()
	return true


func add_gold(amount: int) -> void:
	gold += amount
	EventBus.inventory_changed.emit()


func spend_gold(amount: int) -> bool:
	if gold < amount:
		return false
	gold -= amount
	EventBus.inventory_changed.emit()
	return true


## Utilise un objet (consommable) ou l'équipe (arme/arc/armure).
func use(id: String) -> bool:
	var it := ItemDB.get_item(id)
	if it == null or not has(id):
		return false
	match it.type:
		ItemData.Type.CONSUMABLE:
			var player: PlayerController = GameState.player as PlayerController
			if player == null or not ("health" in player):
				return false
			if player.health.current >= player.health.max_health:
				EventBus.notify.emit("Vous êtes déjà en pleine forme.", 2.0)
				return false
			player.health.heal(it.heal)
			remove(id, 1)
			EventBus.notify.emit("%s : +%d PV" % [it.display_name, int(it.heal)], 2.0)
			return true
		ItemData.Type.WEAPON:
			equipped["melee"] = id
		ItemData.Type.BOW:
			equipped["ranged"] = id
		ItemData.Type.ARMOR:
			equipped["armor"] = id
		_:
			return false
	EventBus.inventory_changed.emit()
	return true


func unequip(slot: String) -> void:
	if equipped.has(slot):
		equipped[slot] = ""
		EventBus.inventory_changed.emit()


func use_best_potion() -> void:
	for id in ["healing_potion", "cheese", "bread", "apple"]:
		if has(id) and use(id):
			return


func melee_damage() -> float:
	var it := ItemDB.get_item(equipped["melee"])
	# Épée : +10 % de dégâts ; à mains nues : 5
	return it.damage * SWORD_DAMAGE_BONUS if it != null else 5.0


func ranged_damage() -> float:
	var it := ItemDB.get_item(equipped["ranged"])
	return it.damage if it != null else 0.0


func defense() -> float:
	var it := ItemDB.get_item(equipped["armor"])
	return it.defense if it != null else 0.0


func to_dict() -> Dictionary:
	return {"items": items.duplicate(), "gold": gold, "equipped": equipped.duplicate()}


func from_dict(d: Dictionary) -> void:
	items = {}
	for k in d.get("items", {}).keys():
		items[k] = int(d["items"][k])
	gold = int(d.get("gold", 0))
	equipped = {"melee": "", "ranged": "", "armor": ""}
	var eq: Dictionary = d.get("equipped", {})
	for k in eq.keys():
		equipped[k] = String(eq[k])
	EventBus.inventory_changed.emit()
