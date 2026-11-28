class_name Horse
extends CharacterBody3D
## Cheval monté : accélération progressive, 4 allures (pas, trot, petit galop, galop), endurance,
## virage dépendant de la vitesse, saut, collisions, ralentissement dans l'eau et dans les pentes.
## Contrôles (monté) : ZQSD/WASD = direction (relative à la caméra), Maj = galop, Ctrl = pas, Espace = saut.
## Quand personne ne le monte : il attend, et vient vers le joueur si on appuie sur H (appel).
##
## Modèle : placeholder procédural. Pour le remplacer : assets/models/horse/horse.glb
## (origine aux sabots, l'avant du cheval doit pointer vers -Z).

enum Gait { STOP, WALK, TROT, CANTER, GALLOP }

const GAIT_SPEED := [0.0, 3.0, 6.5, 10.0, 15.0]
const ACCEL := 4.5
const BRAKE := 11.0
const GRAVITY := 20.0
const JUMP_BASE := 6.6

var saddle: Marker3D
var rider: PlayerController = null
var stamina := 100.0
var gait: int = Gait.STOP
var speed := 0.0
var exhausted := false

var _visual: Node3D
var _legs: Array[Node3D] = []
var _knees: Array[Node3D] = []
@export var coat_index := 0      # robe : 0 bai, 1 alezan, 2 noir, 3 gris, 4 palomino
var _neck: Node3D
var _tail: Node3D
var _phase := 0.0
var _heading := 0.0
var _call_target: Node3D = null
var _anim: AnimationPlayer = null


func _ready() -> void:
	name = "Horse"
	collision_layer = 8
	collision_mask = 1
	floor_max_angle = deg_to_rad(48.0)
	floor_snap_length = 0.6
	floor_constant_speed = true
	process_physics_priority = 0
	add_to_group("interactable")
	add_to_group("horses")

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.6
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)

	saddle = Marker3D.new()
	saddle.name = "Saddle"
	saddle.position = Vector3(0, 1.3, -0.05)
	add_child(saddle)

	_build_visual()
	_heading = rotation.y
	GameState.horse = self


# ------------------------------------------------------------------ interaction (monter)

func can_interact(_player: Node) -> bool:
	return rider == null


func get_prompt() -> String:
	return "Monter à cheval"


func interact(player: Node) -> void:
	if player.has_method("mount"):
		player.mount(self)


func set_rider(new_rider: PlayerController) -> void:
	rider = new_rider
	_call_target = null
	if rider == null:
		gait = Gait.STOP


func call_to(target: Node3D) -> void:
	if rider == null:
		_call_target = target
		EventBus.notify.emit("Vous sifflez : le cheval arrive !", 2.0)


# ------------------------------------------------------------------ physique

func _physics_process(delta: float) -> void:
	var wish := Vector3.ZERO     # direction souhaitée (monde)
	var want_gallop := false
	var want_walk := false
	var want_jump := false

	if rider != null and not GameState.is_ui_open() and not rider.health.is_dead:
		var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var yaw: float = rider.camera_rig.yaw if rider.camera_rig != null else 0.0
		wish = Vector3(iv.x, 0.0, iv.y).rotated(Vector3.UP, yaw)
		want_gallop = Input.is_action_pressed("sprint")
		want_walk = Input.is_action_pressed("slow")
		want_jump = Input.is_action_just_pressed("jump")
	elif _call_target != null and is_instance_valid(_call_target):
		var to := _call_target.global_position - global_position
		to.y = 0.0
		if to.length() < 4.0:
			_call_target = null
		else:
			wish = to.normalized()
			want_gallop = to.length() > 25.0

	# --- Endurance ---
	var galloping := false
	if want_gallop and not exhausted and wish.length_squared() > 0.01:
		galloping = true
	if galloping:
		stamina = maxf(0.0, stamina - 14.0 * delta)
		if stamina <= 0.0:
			exhausted = true
	else:
		stamina = minf(100.0, stamina + (10.0 if speed < 1.0 else 5.0) * delta)
		if exhausted and stamina > 30.0:
			exhausted = false

	# --- Allure et vitesse cible ---
	var target_speed := 0.0
	if wish.length_squared() > 0.01:
		if want_walk:
			gait = Gait.WALK
		elif galloping:
			gait = Gait.GALLOP
		elif exhausted:
			gait = Gait.CANTER
		else:
			gait = Gait.TROT
		target_speed = GAIT_SPEED[gait]
		# Ralentit si on demande un virage serré
		var desired_heading := atan2(-wish.x, -wish.z)
		var diff := absf(angle_difference(_heading, desired_heading))
		target_speed *= lerpf(1.0, 0.35, clampf(diff / PI, 0.0, 1.0))
		# Virage : plus lent à grande vitesse
		var turn_rate := lerpf(3.4, 1.0, clampf(speed / 15.0, 0.0, 1.0))
		_heading = rotate_toward(_heading, desired_heading, turn_rate * delta)
	else:
		gait = Gait.STOP
	rotation.y = _heading

	# Eau peu profonde et pentes
	if global_position.y < WorldGen.WATER_LEVEL - 0.3:
		target_speed *= 0.65
	if is_on_floor():
		var slope_angle := get_floor_normal().angle_to(Vector3.UP)
		if slope_angle > deg_to_rad(30.0):
			target_speed *= 0.6

	var rate := ACCEL if target_speed > speed else BRAKE
	speed = move_toward(speed, target_speed, rate * delta)

	var forward := -global_transform.basis.z
	velocity.x = forward.x * speed
	velocity.z = forward.z * speed

	# Saut
	if is_on_floor():
		velocity.y = JUMP_BASE + speed * 0.16 if (want_jump and speed > 1.5) else 0.0
	else:
		velocity.y -= GRAVITY * delta

	move_and_slide()

	# Sécurité monde / terrain
	var p := global_position
	p.x = clampf(p.x, WorldGen.WORLD_MIN + 25.0, WorldGen.WORLD_MAX - 25.0)
	p.z = clampf(p.z, WorldGen.WORLD_MIN + 25.0, WorldGen.WORLD_MAX - 25.0)
	var gh := GameState.height_at(p.x, p.z)
	if p.y < gh - 1.5:
		p.y = gh + 0.6
		velocity.y = 0.0
	global_position = p

	if rider != null and rider.camera_rig != null:
		rider.camera_rig.fov_boost = clampf(speed - 6.0, 0.0, 9.0) * 1.2

	_animate(delta)


func teleport_to(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	speed = 0.0
	reset_physics_interpolation()


# ------------------------------------------------------------------ visuel / animation

func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var scene := AssetLib.find_scene("res://assets/models/horse/horse.glb")
	if scene != null:
		var model := scene.instantiate() as Node3D
		_visual.add_child(model)
		_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		return
	var parts := HorseModel.build(_visual, coat_index)
	_neck = parts["neck"]
	_tail = parts["tail"]
	for l in parts["legs"]:
		_legs.append(l)
	for k in parts["knees"]:
		_knees.append(k)


func _part(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


func _animate(delta: float) -> void:
	if _anim != null:
		var anim_name: String = ["idle", "walk", "trot", "canter", "gallop"][gait]
		if _anim.has_animation(anim_name) and _anim.current_animation != anim_name:
			_anim.play(anim_name, 0.2)
		return
	if _legs.size() < 4:
		return
	var airborne := not is_on_floor()
	# Fréquence des foulées proportionnelle à la vitesse
	_phase += delta * (2.0 + speed * 0.95)
	var amp := clampf(speed / 15.0, 0.0, 1.0) * 0.8 + (0.18 if speed > 0.5 else 0.0)
	var moving := speed > 0.4
	if airborne:
		# Saut : antérieurs repliés vers l'avant, postérieurs tendus vers l'arrière
		for i in 4:
			var tgt_hip := -0.75 if i < 2 else 0.55
			var tgt_knee := -1.1 if i < 2 else -0.5
			_legs[i].rotation.x = lerpf(_legs[i].rotation.x, tgt_hip, 0.2)
			_knees[i].rotation.x = lerpf(_knees[i].rotation.x, tgt_knee, 0.2)
	else:
		var gallop_mix := 1.0 if gait == Gait.GALLOP or gait == Gait.CANTER else 0.0
		# Marche/trot : diagonales opposées ; galop : paires avant/arrière
		var ph := [_phase, _phase + PI, _phase + PI + lerpf(0.0, 0.5, gallop_mix), _phase + lerpf(0.0, 0.5, gallop_mix)]
		for i in 4:
			if moving:
				var sw: float = sin(ph[i])
				_legs[i].rotation.x = lerpf(_legs[i].rotation.x, sw * amp + (0.14 if i >= 2 else 0.0), 0.5)
				# genou plié quand la jambe se porte vers l'avant (cos > 0)
				var lift := maxf(0.0, cos(ph[i])) * (0.5 + amp * 1.1)
				_knees[i].rotation.x = lerpf(_knees[i].rotation.x, -lift - (0.28 if i >= 2 else 0.0), 0.5)
			else:
				_legs[i].rotation.x = lerpf(_legs[i].rotation.x, 0.14 if i >= 2 else 0.0, 0.15)
				_knees[i].rotation.x = lerpf(_knees[i].rotation.x, -0.28 if i >= 2 else 0.0, 0.15)
	var bob := absf(sin(_phase)) * 0.05 * clampf(speed / 8.0, 0.0, 1.0)
	# Respiration au repos
	var breath := sin(Time.get_ticks_msec() * 0.0021) * 0.006 if not moving else 0.0
	_visual.position.y = bob + breath
	var run_k := clampf(speed / 8.0, 0.0, 1.0)
	if _neck != null:
		# Tête qui se balance à la course, légère baisse au repos
		_neck.rotation.x = sin(_phase * 0.5) * 0.07 * run_k + (sin(Time.get_ticks_msec() * 0.0013) * 0.03 if not moving else 0.0)
	if _tail != null:
		_tail.rotation.x = -0.1 + sin(_phase * 0.7) * 0.18 * run_k + (sin(Time.get_ticks_msec() * 0.0017) * 0.05 if not moving else 0.0)
