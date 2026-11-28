class_name InventoryPanel
extends UIPanel
## Inventaire : liste des objets, description, utiliser / équiper, jeter.

var _list: ItemList
var _desc: RichTextLabel
var _gold: Label
var _stats: Label
var _use_btn: Button
var _drop_btn: Button
var _ids: Array[String] = []
var _selected := -1


func _ready() -> void:
	center_with_size(Vector2(760, 440))
	var root := VBoxContainer.new()
	add_child(root)
	root.add_child(UIStyle.label("Inventaire", 24, UIStyle.GOLD))

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(340, 330)
	_list.item_selected.connect(_on_selected)
	_list.item_activated.connect(func(_i): _on_use())
	cols.add_child(_list)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(360, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	_gold = UIStyle.label("", 18, UIStyle.GOLD)
	right.add_child(_gold)
	_stats = UIStyle.label("", 14)
	right.add_child(_stats)
	_desc = RichTextLabel.new()
	_desc.bbcode_enabled = true
	_desc.fit_content = false
	_desc.custom_minimum_size = Vector2(340, 170)
	_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_desc)
	var btns := HBoxContainer.new()
	right.add_child(btns)
	_use_btn = UIStyle.button("Utiliser / Équiper", 150)
	_use_btn.pressed.connect(_on_use)
	btns.add_child(_use_btn)
	_drop_btn = UIStyle.button("Jeter", 90)
	_drop_btn.pressed.connect(_on_drop)
	btns.add_child(_drop_btn)
	root.add_child(UIStyle.label("[I] / [Tab] fermer   -   double-clic : utiliser", 13, Color(0.7, 0.7, 0.7)))

	EventBus.inventory_changed.connect(refresh)


func _on_open() -> void:
	refresh()


func refresh() -> void:
	if not is_open:
		return
	_list.clear()
	_ids.clear()
	var ids := Inventory.items.keys()
	ids.sort()
	for id in ids:
		var it := ItemDB.get_item(id)
		if it == null:
			continue
		var equipped := Inventory.equipped.values().has(id)
		_list.add_item("%s x%d%s" % [it.display_name, Inventory.count(id), "  (équipé)" if equipped else ""])
		_ids.append(id)
	_gold.text = "Or : %d" % Inventory.gold
	_stats.text = "Dégâts épée : %d   Arc : %d   Défense : %d" % [int(Inventory.melee_damage()), int(Inventory.ranged_damage()), int(Inventory.defense())]
	_selected = -1
	_desc.text = ""
	_use_btn.disabled = true
	_drop_btn.disabled = true


func _on_selected(index: int) -> void:
	_selected = index
	var it := ItemDB.get_item(_ids[index])
	var text := "[b]%s[/b]\n[i]%s[/i]\n\n%s\n\nValeur : %d or" % [it.display_name, it.type_name(), it.description, it.value]
	if it.damage > 0.0:
		text += "\nDégâts : %d" % int(it.damage)
	if it.defense > 0.0:
		text += "\nDéfense : %d" % int(it.defense)
	if it.heal > 0.0:
		text += "\nSoin : %d PV" % int(it.heal)
	_desc.text = text
	var usable := it.type in [ItemData.Type.CONSUMABLE, ItemData.Type.WEAPON, ItemData.Type.BOW, ItemData.Type.ARMOR]
	_use_btn.disabled = not usable
	_drop_btn.disabled = it.type == ItemData.Type.QUEST


func _on_use() -> void:
	if _selected < 0:
		return
	Inventory.use(_ids[_selected])
	AudioManager.play("ui_click")


func _on_drop() -> void:
	if _selected < 0:
		return
	Inventory.remove(_ids[_selected], 1)
