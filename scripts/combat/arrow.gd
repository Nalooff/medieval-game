class_name Arrow
extends Node3D
## Flèche balistique : gravité + raycast à chaque pas (pas de tunneling). Touche le monde (couche 1)
## et les PNJ (couche 3 = valeur 4). Inflige des dégâts à tout collider qui possède une propriété "health".

const GRAVITY := 14.0
const LIFETIME := 8.0
const HIT_MASK := 1 | 4

var velocity := Vector3.ZERO
var damage := 20.0
var shooter: Node = null
var _stuck := false
var _age := 0.0


func _ready() -> void:
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.012
	cyl.bottom_radius = 0.012
	cyl.height = 0.8
	mesh.mesh = cyl
	mesh.rotation.x = PI * 0.5   # le cylindre pointe selon -Z
	mesh.material_override = ProcBuildings.mat(Color(0.7, 0.6, 0.4))
	add_child(mesh)
	var tip := MeshInstance3D.new()
	var tm := PrismMesh.new()
	tm.size = Vector3(0.06, 0.12, 0.02)
	tip.mesh = tm
	tip.position = Vector3(0, 0, -0.42)
	tip.rotation.x = -PI * 0.5
	tip.material_override = ProcBuildings.mat(Color(0.5, 0.5, 0.55), 0.4)
	add_child(tip)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age > LIFETIME:
		queue_free()
		return
	if _stuck:
		return
	velocity.y -= GRAVITY * delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, HIT_MASK)
	query.collide_with_areas = false
	if shooter is CollisionObject3D:
		query.exclude = [(shooter as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		if velocity.length_squared() > 0.01:
			look_at(to + velocity, Vector3.UP)
	else:
		global_position = hit.position
		_stuck = true
		var collider: Object = hit.collider
		if collider != null and "health" in collider and collider.health != null:
			collider.health.take_damage(damage, shooter)
			queue_free()
		else:
			_age = LIFETIME - 5.0   # reste plantée 5 s puis disparaît
