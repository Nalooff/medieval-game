class_name HouseDoor
extends Node3D
## Porte de maison : [E] pour l'ouvrir ou la fermer. Le battant pivote sur sa charnière, vers l'intérieur.
## Fermée, elle bloque le passage (collision couche 1) ; ouverte, la collision est coupée.
## Placer ce nœud au centre de l'ouverture, au niveau du sol, face +Z vers l'extérieur.

const HINGE_X := -0.56            # charnière par rapport au centre de l'ouverture (modèle Door_*_Round)
const OPEN_ANGLE := deg_to_rad(105.0)

var is_open := false
var _busy := false
var _pivot: Node3D
var _body: StaticBody3D
var _tween: Tween


func _ready() -> void:
	add_to_group("interactable")


## model : nom du module du kit ("Door_1_Round", "Door_2_Round").
func setup(model: String) -> void:
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	_pivot.position = Vector3(HINGE_X, 0.0, 0.0)
	add_child(_pivot)
	var leaf := VillageKit.inst(model)
	if leaf != null:
		_pivot.add_child(leaf)
	var box := VillageKit.module_aabb(model)
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(box.size.x, box.size.y, maxf(box.size.z, 0.16))
	cs.shape = shape
	cs.position = box.get_center()
	_body.add_child(cs)
	_pivot.add_child(_body)
	# Point d'interaction : à hauteur de poignée (la distance au joueur est mesurée sur ce nœud)
	position.y = 0.0


func can_interact(_player: Node) -> bool:
	return not _busy


func get_prompt() -> String:
	return "Fermer la porte" if is_open else "Ouvrir la porte"


func interact(_player: Node) -> void:
	if _busy:
		return
	_busy = true
	is_open = not is_open
	# (accès dynamique : ce script est compilé avant l'enregistrement des autoloads)
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play("ui_click", -4.0)
	if is_open:
		_body.collision_layer = 0   # on peut passer dès que ça s'ouvre
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_pivot, "rotation:y", OPEN_ANGLE if is_open else 0.0, 0.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.finished.connect(_on_done, CONNECT_ONE_SHOT)


func _on_done() -> void:
	_busy = false
	if not is_open:
		_body.collision_layer = 1
