class_name HerbPickup
extends Node3D
## Botte d'herbes médicinales à cueillir (quête "Herbes pour la guérisseuse").
## L'état "déjà cueillie" est mémorisé dans GameState.flags (donc sauvegardé).

var pickup_id := ""


func _ready() -> void:
	add_to_group("interactable")
	var leaf_m := ProcBuildings.mat(Color(0.25, 0.6, 0.22))
	var flower_m := ProcBuildings.mat(Color(0.95, 0.85, 0.3))
	for i in 5:
		var a := float(i) / 5.0 * TAU
		var leaf := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.12, 0.5, 0.04)
		leaf.mesh = pm
		leaf.material_override = leaf_m
		leaf.position = Vector3(cos(a) * 0.12, 0.25, sin(a) * 0.12)
		leaf.rotation = Vector3(sin(a) * 0.4, a, cos(a) * 0.4)
		add_child(leaf)
	var flower := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	flower.mesh = sm
	flower.material_override = flower_m
	flower.position = Vector3(0, 0.55, 0)
	add_child(flower)


func can_interact(_player: Node) -> bool:
	return QuestManager.status("herbs") != "done"


func get_prompt() -> String:
	return "Cueillir des herbes"


func interact(_player: Node) -> void:
	GameState.flags["picked_" + pickup_id] = true
	Inventory.add("herb_bundle", 1)
	AudioManager.play("pickup")
	EventBus.notify.emit("Vous cueillez une botte d'herbes.", 2.0)
	remove_from_group("interactable")
	queue_free()
