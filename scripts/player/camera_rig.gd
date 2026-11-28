class_name CameraRig
extends Node3D
## Caméra à la 3e personne : pivot (yaw) -> SpringArm3D (pitch, anti-collision) -> Camera3D.
## - Souris : orbite. Molette : zoom. Visée à l'arc : caméra rapprochée par-dessus l'épaule.
## - Suit `target` (joueur ou cheval) avec lissage ; lit la transformation INTERPOLÉE du physique
##   (physics interpolation activée dans project.godot) pour un rendu fluide à toute fréquence d'écran.

var target: Node3D = null
var camera: Camera3D
var yaw := 0.0
var pitch := -0.3
var distance := 4.6
var min_distance := 2.0
var max_distance := 10.0
var height_offset := 1.6          # hauteur du point de regard au-dessus de la cible
var aiming := false
var fov_boost := 0.0              # ajouté au FOV de base (vitesse du cheval...)
var first_person := false         # vue à la première personne (intérieur des maisons)
var follow_heading := false       # à cheval : la caméra se replace derrière le cheval quand on avance
const FP_HEIGHT := 1.62           # hauteur des yeux au-dessus des pieds
const FP_FOV := 78.0

var _idle_look := 0.0             # temps depuis le dernier mouvement de souris
var _recenter_left := 0.0         # recentrage animé (au moment de monter à cheval)
var _recenter_yaw := 0.0

var _arm: SpringArm3D
var _current_distance := 4.6
var _base_fov := 70.0


func _ready() -> void:
	name = "CameraRig"
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_arm = SpringArm3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.25
	_arm.shape = shape
	_arm.margin = 0.3
	_arm.collision_mask = 1
	_arm.spring_length = distance
	add_child(_arm)
	camera = Camera3D.new()
	camera.fov = _base_fov
	camera.far = 4000.0
	camera.near = 0.1
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_arm.add_child(camera)
	camera.make_current()
	_current_distance = distance


func exclude_body(body: CollisionObject3D) -> void:
	if _arm != null and body != null:
		_arm.add_excluded_object(body.get_rid())


func _unhandled_input(event: InputEvent) -> void:
	if GameState.is_ui_open():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var m := event as InputEventMouseMotion
		yaw -= m.relative.x * GameSettings.mouse_sensitivity
		pitch = clampf(pitch - m.relative.y * GameSettings.mouse_sensitivity, -1.3, 0.65 if not first_person else 1.45)
		_idle_look = 0.0
		_recenter_left = 0.0
	elif event.is_action_pressed("zoom_in"):
		distance = clampf(distance - 0.5, min_distance, max_distance)
	elif event.is_action_pressed("zoom_out"):
		distance = clampf(distance + 0.5, min_distance, max_distance)


## Place la caméra derrière `heading` (même convention que rotation.y du cheval), en douceur.
func recenter_behind(heading: float, new_pitch: float = -0.28) -> void:
	_recenter_yaw = heading
	_recenter_left = 0.7
	pitch = new_pitch


func set_first_person(on: bool) -> void:
	first_person = on
	if on:
		_arm.spring_length = 0.0
		_current_distance = 0.0
		camera.h_offset = 0.0
		camera.near = 0.04
		pitch = clampf(pitch, -1.3, 1.45)
	else:
		camera.near = 0.1
		_current_distance = distance
		_arm.spring_length = distance
		pitch = clampf(pitch, -1.3, 0.65)


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	if first_person:
		# Yeux du joueur : pas de lissage de position, caméra collée à la tête
		global_position = target.get_global_transform_interpolated().origin + Vector3(0.0, FP_HEIGHT, 0.0)
		rotation = Vector3(0.0, yaw, 0.0)
		_arm.rotation.x = pitch
		_arm.spring_length = 0.0
		camera.h_offset = 0.0
		camera.fov = lerpf(camera.fov, FP_FOV, 1.0 - exp(-delta * 8.0))
		return
	_idle_look += delta
	if _recenter_left > 0.0:
		_recenter_left -= delta
		yaw = lerp_angle(yaw, _recenter_yaw, 1.0 - exp(-delta * 7.0))
	elif follow_heading and _idle_look > 1.0 and "_heading" in target and "speed" in target and target.speed > 1.5:
		# À cheval : la vue revient derrière le cheval quand on avance et qu'on ne touche pas à la souris
		yaw = lerp_angle(yaw, float(target._heading), 1.0 - exp(-delta * 2.2))
	var goal := target.get_global_transform_interpolated().origin + Vector3(0.0, height_offset, 0.0)
	global_position = global_position.lerp(goal, 1.0 - exp(-delta * 22.0))
	rotation = Vector3(0.0, yaw, 0.0)
	_arm.rotation.x = pitch

	var wanted := 2.3 if aiming else distance
	_current_distance = lerpf(_current_distance, wanted, 1.0 - exp(-delta * 8.0))
	_arm.spring_length = _current_distance
	camera.h_offset = lerpf(camera.h_offset, 0.55 if aiming else 0.0, 1.0 - exp(-delta * 8.0))
	var fov_goal := (52.0 if aiming else _base_fov) + fov_boost
	camera.fov = lerpf(camera.fov, fov_goal, 1.0 - exp(-delta * 6.0))


## Direction horizontale "avant" de la caméra.
func forward_flat() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## Point visé au centre de l'écran (raycast), ou un point lointain si rien n'est touché.
func aim_point(max_range: float = 120.0, exclude: Array[RID] = []) -> Vector3:
	var from := camera.global_position
	var to := from + (-camera.global_transform.basis.z) * max_range
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
	query.exclude = exclude
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else to
