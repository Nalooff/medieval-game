class_name HouseInterior
extends Area3D
## Zone couvrant l'intérieur d'une maison : le joueur y passe en vue première personne (et revient en 3e
## personne en sortant), ce qui évite de voir la tête traverser le plafond ou la caméra se coller aux murs.

func _ready() -> void:
	collision_layer = 0
	collision_mask = 2          # joueur
	monitoring = true
	monitorable = false
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)


func _on_enter(body: Node) -> void:
	if body.has_method("enter_zone"):
		body.enter_zone(self)


func _on_exit(body: Node) -> void:
	if body.has_method("exit_zone"):
		body.exit_zone(self)


func _exit_tree() -> void:
	# Maison déchargée avec le joueur dedans : on le prévient (sinon il resterait en 1re personne)
	for b in get_overlapping_bodies():
		if is_instance_valid(b) and b.has_method("exit_zone"):
			b.exit_zone(self)
