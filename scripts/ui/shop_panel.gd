class_name ShopPanel
extends UIPanel
## Boutique : achat (stock du marchand) et vente (inventaire du joueur). Prix selon le lieu (ItemDB).

var _npc: Node = null
var _buy_list: ItemList
var _sell_list: ItemList
var _gold: Label
var _info: Label
var _buy_ids: Array[String] = []
var _sell_ids: Array[String] = []


func _ready() -> void:
	center_with_size(Vector2(820, 460))
	var root := VBoxContainer.new()
	add_child(root)
	root.add_child(UIStyle.label("Marchand", 24, UIStyle.GOLD))
	_gold = UIStyle.label("", 18, UIStyle.GOLD)
	root.add_child(_gold)
	var cols := HBoxContainer.new()
	root.add_child(cols)

	var left := VBoxContainer.new()
	cols.add_child(left)
	left.add_child(UIStyle.label("À vendre (double-clic : acheter)", 15))
	_buy_list = ItemList.new()
	_buy_list.custom_minimum_size = Vector2(390, 290)
	_buy_list.item_activated.connect(_on_buy)
	left.add_child(_buy_list)

	var right := VBoxContainer.new()
	cols.add_child(right)
	right.add_child(UIStyle.label("Votre sac (double-clic : vendre)", 15))
	_sell_list = ItemList.new()
	_sell_list.custom_minimum_size = Vector2(390, 290)
	_sell_list.item_activated.connect(_on_sell)
	right.add_child(_sell_list)

	_info = UIStyle.label("", 14, Color(0.85, 0.85, 0.7))
	root.add_child(_info)
	var close_btn := UIStyle.button("Fermer", 120)
	close_btn.pressed.connect(close)
	root.add_child(close_btn)

	EventBus.shop_requested.connect(_on_shop_requested)
	EventBus.inventory_changed.connect(refresh)


func _on_shop_requested(npc: Node) -> void:
	_npc = npc
	if is_open:
		refresh()
	else:
		# Le dialogue qui a déclenché la boutique se ferme juste après : on ouvre au frame suivant
		call_deferred("open")


func _on_open() -> void:
	_info.text = ""
	refresh()


func _site() -> String:
	return _npc.site_id if _npc != null else "aldermere"


func refresh() -> void:
	if not is_open or _npc == null:
		return
	_gold.text = "%s - Votre or : %d" % [_npc.display_name, Inventory.gold]
	_buy_list.clear()
	_buy_ids.clear()
	var stock := ItemDB.get_stock(_npc.npc_id)
	for id in stock.keys():
		var n := int(stock[id])
		if n <= 0:
			continue
		var it := ItemDB.get_item(id)
		_buy_list.add_item("%s (x%d) - %d or" % [it.display_name, n, ItemDB.buy_price(id, _site())])
		_buy_ids.append(id)
	_sell_list.clear()
	_sell_ids.clear()
	var ids := Inventory.items.keys()
	ids.sort()
	for id in ids:
		var price := ItemDB.sell_price(id)
		if price <= 0:
			continue
		var it2 := ItemDB.get_item(id)
		_sell_list.add_item("%s (x%d) - %d or" % [it2.display_name, Inventory.count(id), price])
		_sell_ids.append(id)


func _on_buy(index: int) -> void:
	var id := _buy_ids[index]
	var price := ItemDB.buy_price(id, _site())
	if not Inventory.spend_gold(price):
		_info.text = "Pas assez d'or."
		return
	var stock := ItemDB.get_stock(_npc.npc_id)
	stock[id] = int(stock[id]) - 1
	Inventory.add(id, 1)
	_info.text = "Acheté : %s (-%d or)" % [ItemDB.get_item(id).display_name, price]
	AudioManager.play("ui_click")


func _on_sell(index: int) -> void:
	var id := _sell_ids[index]
	if Inventory.equipped.values().has(id) and Inventory.count(id) <= 1:
		_info.text = "Déséquipez d'abord cet objet."
		return
	Inventory.remove(id, 1)
	Inventory.add_gold(ItemDB.sell_price(id))
	var stock := ItemDB.get_stock(_npc.npc_id)
	stock[id] = int(stock.get(id, 0)) + 1
	_info.text = "Vendu : %s (+%d or)" % [ItemDB.get_item(id).display_name, ItemDB.sell_price(id)]
	AudioManager.play("ui_click")
