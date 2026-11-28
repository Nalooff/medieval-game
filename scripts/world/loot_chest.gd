class_name LootChest
extends Node3D
## Coffre à fouiller : [E] pour l'ouvrir. Le contenu est tiré de façon déterministe à partir de l'identifiant
## (même coffre = même butin), et l'état « déjà ouvert » est mémorisé dans GameState.flags (donc sauvegardé).
## Face avant vers +Z ; origine au sol, au centre.

const W := 0.92
const D := 0.58
const BASE_H := 0.46
const LID_H := 0.16

var chest_id := ""
var tier := 0            # 0 = coffre de maison, 1 = coffre de valeur
var _opened := false
var _lid: Node3D
var _tween: Tween


## Accès dynamique aux autoloads : ce script est compilé avant leur enregistrement (VillageKit est chargé tôt).
static func _auto(autoload_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(autoload_name) if tree != null else null


func setup(id: String, loot_tier: int = 0) -> void:
	chest_id = id
	tier = loot_tier
	var gs := _auto("GameState")
	_opened = gs != null and bool(gs.flags.get(_flag(), false))


func _flag() -> String:
	return "chest_" + chest_id


func _ready() -> void:
	add_to_group("loot_chests")
	_build()
	if _opened:
		_lid.rotation.x = -deg_to_rad(112.0)
	else:
		add_to_group("interactable")


## Relit l'état « ouvert » depuis GameState.flags (appelé après le chargement d'une sauvegarde).
func refresh_from_flags() -> void:
	var gs := _auto("GameState")
	var should_be_open := gs != null and bool(gs.flags.get(_flag(), false))
	if should_be_open == _opened:
		return
	_opened = should_be_open
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if _opened:
		_lid.rotation.x = -deg_to_rad(112.0)
		remove_from_group("interactable")
	else:
		_lid.rotation.x = 0.0
		add_to_group("interactable")


func _build() -> void:
	var wood := VillageKit.tex_mat("T_Planks", 0.9, Color(0.62, 0.42, 0.26))
	var band := VillageKit.flat_mat(Color(0.16, 0.15, 0.15), 0.5, 0.6)
	# Caisse
	_box(self, Vector3(W, BASE_H, D), Vector3(0, BASE_H * 0.5, 0), wood)
	for sx in [-0.3, 0.3]:
		_box(self, Vector3(0.07, BASE_H + 0.02, D + 0.02), Vector3(sx, BASE_H * 0.5, 0), band)
	# Couvercle articulé à l'arrière
	_lid = Node3D.new()
	_lid.position = Vector3(0, BASE_H, -D * 0.5)
	add_child(_lid)
	_box(_lid, Vector3(W + 0.04, LID_H, D + 0.04), Vector3(0, LID_H * 0.5, D * 0.5), wood)
	for sx in [-0.3, 0.3]:
		_box(_lid, Vector3(0.07, LID_H + 0.02, D + 0.06), Vector3(sx, LID_H * 0.5, D * 0.5), band)
	_box(_lid, Vector3(0.1, 0.12, 0.04), Vector3(0, 0.0, D + 0.03), band)   # serrure
	# Collision
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(W, BASE_H + LID_H, D)
	cs.shape = shape
	cs.position = Vector3(0, (BASE_H + LID_H) * 0.5, 0)
	body.add_child(cs)
	add_child(body)


func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)


func can_interact(_player: Node) -> bool:
	return not _opened


func get_prompt() -> String:
	return "Ouvrir le coffre"


func interact(_player: Node) -> void:
	if _opened:
		return
	_opened = true
	var gs := _auto("GameState")
	if gs != null:
		gs.flags[_flag()] = true
	remove_from_group("interactable")
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_lid, "rotation:x", -deg_to_rad(112.0), 0.5) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var am := _auto("AudioManager")
	if am != null:
		am.play("pickup")
	_give_loot()


## Butin déterministe selon l'identifiant.
func _give_loot() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(chest_id) + 17
	var lines: PackedStringArray = []
	var gold := rng.randi_range(4, 30) if tier == 0 else rng.randi_range(40, 140)
	var inv := _auto("Inventory")
	var bus := _auto("EventBus")
	if inv == null:
		return
	inv.add_gold(gold)
	lines.append("%d or" % gold)
	var drops: Array = []
	var common := ["bread", "apple", "cheese", "arrow"]
	for i in rng.randi_range(1, 2):
		var id: String = common[rng.randi() % common.size()]
		drops.append([id, rng.randi_range(5, 14) if id == "arrow" else rng.randi_range(1, 3)])
	if rng.randf() < (0.3 if tier == 0 else 0.7):
		drops.append(["healing_potion", 1])
	var rare_roll := rng.randf()
	if tier == 0:
		if rare_roll < 0.10:
			drops.append(["tunic", 1])
		elif rare_roll < 0.16:
			drops.append(["sword_iron", 1])
	else:
		if rare_roll < 0.25:
			drops.append(["mail", 1])
		elif rare_roll < 0.5:
			drops.append(["sword_knight", 1])
		elif rare_roll < 0.65:
			drops.append(["bow_long", 1])
	for d in drops:
		var item_id: String = d[0]
		var n: int = d[1]
		inv.add(item_id, n)
		var data = ItemDB.get_item(item_id)
		var nm: String = data.display_name if data != null else item_id
		lines.append("%d× %s" % [n, nm] if n > 1 else nm)
	if bus != null:
		bus.notify.emit("Coffre : " + ", ".join(lines), 4.0)
