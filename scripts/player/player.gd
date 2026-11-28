class_name PlayerController
extends CharacterBody3D
## Joueur : déplacement à pied (marche / course / sprint / saut), combat (épée, arc), interaction,
## monte/descend de cheval. Construit tout par code (capsule, modèle placeholder, composants).
##
## Remplacer le modèle : déposer assets/models/characters/player.glb (scène avec squelette).
## Si le modèle contient un AnimationPlayer avec des animations nommées idle / walk / run / jump /
## attack / death elles sont jouées automatiquement (voir _play_anim).

enum Weapon { NONE, MELEE, RANGED }

const WALK_SPEED := 2.4
const JOG_SPEED := 5.0
const SPRINT_SPEED := 8.2
const ACCEL := 45.0
const AIR_ACCEL := 9.0
const JUMP_VELOCITY := 6.8
const GRAVITY := 22.0
const MELEE_COOLDOWN := 0.55
const MAX_DRAW_TIME := 1.0
const MOUNT_SIT_OFFSET := -0.35   # abaisse le modèle assis sur la selle

var camera_rig: CameraRig
var health: HealthComponent
var stamina := 100.0
var max_stamina := 100.0
var weapon: int = Weapon.MELEE
var mounted_horse: Horse = null
var interact_prompt := ""
var current_interactable: Node = null
var draw_progress := 0.0          # 0..1 tension de l'arc
var aiming := false

var _visual: Node3D
var _death_tween: Tween
var _step_timer := 0.0
var _body_mesh: MeshInstance3D
var _sword: Node3D
var _bow: Node3D
var _anim: AnimationPlayer = null
var _char: Node3D = null            # modèle KayKit (CharacterLib) ; null = placeholder procédural
var display_name := "Joueur"        # pseudo (en ligne)
var _kind := "Knight"               # personnage choisi (en ligne)
var _regen_rate := 0.0              # régénération de vie (bénédiction) : pv/s
var _regen_left := 0.0
var _release_t := 0.0               # temps restant d'animation de tir
var _attack_flip := false
var _zones: Dictionary = {}          # zones intérieures (HouseInterior) dans lesquelles on se trouve
var _in_interior := false
var _view_tween: Tween
var _fade: ColorRect
var _shape: CollisionShape3D
var _coyote := 0.0
var _jump_buffer := 0.0
var _stamina_delay := 0.0
var _melee_timer := 0.0
var _swinging := false
var _drawing := false
var _draw_time := 0.0
var _interact_timer := 0.0
var _last_vy := 0.0
var _yaw_visual := 0.0


func _ready() -> void:
	name = "Player"
	collision_layer = 2
	collision_mask = 1 | 4 | 8
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.5
	floor_constant_speed = true
	process_physics_priority = 20      # après le cheval : la selle est déjà à jour

	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.8
	_shape.shape = cap
	_shape.position.y = 0.9
	add_child(_shape)

	health = HealthComponent.new()
	health.name = "Health"
	health.max_health = 100.0
	health.use_armor = true
	add_child(health)
	health.damaged.connect(func(a, _s): EventBus.player_damaged.emit(a))
	health.died.connect(_on_died)
	health.damaged.connect(_on_hurt)

	_build_visual()
	EventBus.ui_state_changed.connect(_on_ui_state)
	GameState.player = self


func setup_camera(rig: CameraRig) -> void:
	camera_rig = rig
	rig.target = self
	rig.exclude_body(self)


# ------------------------------------------------------------------ visuel (placeholder)

func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var scene := AssetLib.find_scene("res://assets/models/characters/player.glb")
	if CharacterLib.available():
		# Chevalier KayKit (CC0) : squelette + 76 animations ; accessoires affichés selon l'arme tenue
		_kind = NetManager.local_kind if NetManager.is_online() and CharacterLib.PLAYER_KINDS.has(NetManager.local_kind) else "Knight"
		display_name = NetManager.local_name if NetManager.is_online() else "Joueur"
		_char = CharacterLib.create(_kind, CharacterLib.player_loadout(_kind, 1))
		_visual.add_child(_char)
		_anim = CharacterLib.anim_player(_char)
		_bow = CharacterLib.make_bow()
		_bow.visible = false
		for att in (_char.get_meta("skeleton") as Skeleton3D).get_children():
			if att is BoneAttachment3D and att.name == "handslot_l":
				att.add_child(_bow)
		_sword = Node3D.new()     # (non affiché : le balayage est dans l'animation)
		_update_weapon_visuals()
		return
	if scene != null:
		var model := scene.instantiate() as Node3D
		_visual.add_child(model)
		_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	else:
		_body_mesh = MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.32
		cm.height = 1.5
		_body_mesh.mesh = cm
		_body_mesh.material_override = ProcBuildings.mat(Color(0.25, 0.35, 0.6))
		_body_mesh.position.y = 0.85
		_visual.add_child(_body_mesh)
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.2
		sm.height = 0.4
		head.mesh = sm
		head.material_override = ProcBuildings.mat(Color(0.85, 0.7, 0.55))
		head.position.y = 1.72
		_visual.add_child(head)
		var nose := MeshInstance3D.new()
		var nb := BoxMesh.new()
		nb.size = Vector3(0.08, 0.08, 0.12)
		nose.mesh = nb
		nose.material_override = ProcBuildings.mat(Color(0.85, 0.7, 0.55))
		nose.position = Vector3(0, 1.7, -0.2)
		_visual.add_child(nose)
	# Épée (main droite) et arc (main gauche) : simples placeholders
	_sword = Node3D.new()
	_sword.position = Vector3(0.42, 1.0, -0.2)
	_visual.add_child(_sword)
	var blade := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(0.06, 0.06, 0.95)
	blade.mesh = bb
	blade.material_override = ProcBuildings.mat(Color(0.8, 0.82, 0.88), 0.3)
	blade.position = Vector3(0, 0, -0.55)
	_sword.add_child(blade)
	_bow = Node3D.new()
	_bow.position = Vector3(-0.42, 1.2, -0.25)
	_bow.visible = false
	_visual.add_child(_bow)
	var arc := MeshInstance3D.new()
	var ab := BoxMesh.new()
	ab.size = Vector3(0.05, 1.1, 0.08)
	arc.mesh = ab
	arc.material_override = ProcBuildings.mat(Color(0.45, 0.3, 0.15))
	_bow.add_child(arc)
	_update_weapon_visuals()


func _update_weapon_visuals() -> void:
	if _char != null:
		CharacterLib.set_loadout(_char, CharacterLib.player_loadout(_kind, weapon))
		_bow.visible = weapon == Weapon.RANGED
		return
	_sword.visible = weapon == Weapon.MELEE
	_bow.visible = weapon == Weapon.RANGED


## Noms de rôles du joueur -> clips KayKit
const CHAR_ANIMS := {"idle": "Idle", "walk": "Walking_A", "run": "Running_A", "jump": "Jump_Idle",
	"death": "Death_A", "attack": "Melee_Slice", "attack2": "Melee_Chop"}
const MELEE_CLIPS := {"attack": "1H_Melee_Attack_Slice_Horizontal", "attack2": "1H_Melee_Attack_Chop"}


func _play_anim(anim_name: String) -> void:
	if _anim == null:
		return
	var n := anim_name
	if _char != null:
		n = MELEE_CLIPS.get(anim_name, CHAR_ANIMS.get(anim_name, anim_name))
	if _anim.has_animation(n) and _anim.current_animation != n:
		_anim.play(n, 0.12)


## Animation du personnage KayKit selon l'état (à pied).
func _update_char_anim(moving: bool, speed: float, delta: float) -> void:
	if health.is_dead:
		return
	# Rotation du modèle : en visée à l'arc, le personnage tire de profil (90°)
	var bow_stance := weapon == Weapon.RANGED and (_drawing or aiming or _release_t > 0.0)
	_char.rotation.y = lerp_angle(_char.rotation.y, PI * 0.5 if bow_stance else 0.0, 1.0 - exp(-delta * 14.0))
	_release_t = maxf(0.0, _release_t - delta)
	if _swinging:
		return
	if bow_stance:
		if _release_t > 0.0:
			_play_anim("Ranged_Bow_Release")
		elif _drawing:
			_play_anim("Ranged_Bow_Draw")
		else:
			_play_anim("Ranged_Bow_Aiming_Idle")
		_anim.speed_scale = 1.0
		return
	if not is_on_floor() and _coyote < -0.1:   # en l'air depuis un moment (évite le clignotement sur les bosses)
		_play_anim("jump")
		_anim.speed_scale = 1.0
	elif moving:
		var running := speed > JOG_SPEED - 0.1
		_play_anim("run" if running else "walk")
		_anim.speed_scale = clampf(speed / (4.4 if running else 1.7), 0.7, 1.8)
	else:
		_play_anim("idle")
		_anim.speed_scale = 1.0


# ------------------------------------------------------------------ boucle physique

## Applique le bonus de vie maximale gagné en quêtes (flag « bonus_hp »).
func apply_hp_bonus(heal_bonus: bool) -> void:
	var bonus := int(GameState.flags.get("bonus_hp", 0))
	var old := health.max_health
	health.max_health = 100.0 + float(bonus)
	if heal_bonus and health.max_health > old:
		health.current = minf(health.max_health, health.current + (health.max_health - old))


## État envoyé aux autres joueurs : [pos, cap, animation, vitesse d'anim, drapeaux, arme, posture d'arc, vitesse du cheval].
func get_net_state() -> Array:
	var flags := 0
	if mounted_horse != null:
		flags |= 1
	if health.is_dead:
		flags |= 2
	var an := "Idle"
	var asp := 1.0
	if _anim != null:
		if _anim.current_animation != "":
			an = _anim.current_animation
		asp = _anim.speed_scale
	var stance := _char.rotation.y if _char != null else 0.0
	var hs := float(mounted_horse.speed) if mounted_horse != null else 0.0
	var yaw := _visual.global_rotation.y if _visual != null else 0.0
	return [global_position, yaw, an, asp, flags, int(weapon), stance, hs]


## Régénération temporaire de vie (sanctuaires).
func add_regen(hp_per_second: float, seconds: float) -> void:
	_regen_rate = hp_per_second
	_regen_left = seconds


func _physics_process(delta: float) -> void:
	if _regen_left > 0.0 and not health.is_dead:
		_regen_left -= delta
		health.heal(_regen_rate * delta)
	if not _zones.is_empty():
		_refresh_interior()     # purge les zones déchargées
	if mounted_horse != null:
		_follow_horse()
		_update_combat(delta)
		_update_interaction(delta)
		if _char != null and not health.is_dead:
			_char.rotation.y = lerp_angle(_char.rotation.y, 0.0, 1.0 - exp(-delta * 10.0))
			_play_anim("Sit_Chair_Idle")
			_anim.speed_scale = 1.0
		return

	var ui_blocked := GameState.is_ui_open() or health.is_dead
	var input_dir := Vector2.ZERO
	if not ui_blocked:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	var yaw := camera_rig.yaw if camera_rig != null else 0.0
	var wish := Vector3(input_dir.x, 0.0, input_dir.y).rotated(Vector3.UP, yaw)

	# Vitesse selon l'état
	var moving := wish.length_squared() > 0.01
	var speed := JOG_SPEED
	var sprinting := false
	if not ui_blocked and Input.is_action_pressed("slow"):
		speed = WALK_SPEED
	elif not ui_blocked and Input.is_action_pressed("sprint") and moving and stamina > 4.0 and not _drawing:
		speed = SPRINT_SPEED
		sprinting = true
	if _drawing or aiming:
		speed = minf(speed, WALK_SPEED)
	if global_position.y < WorldGen.WATER_LEVEL - 0.25:
		speed *= 0.6   # on patauge

	# Stamina
	if sprinting:
		stamina = maxf(0.0, stamina - 16.0 * delta)
		_stamina_delay = 1.0
	else:
		_stamina_delay -= delta
		if _stamina_delay <= 0.0:
			stamina = minf(max_stamina, stamina + 14.0 * delta)

	# Accélération horizontale
	var accel := ACCEL if is_on_floor() else AIR_ACCEL
	var target := wish * speed
	velocity.x = move_toward(velocity.x, target.x, accel * delta)
	velocity.z = move_toward(velocity.z, target.z, accel * delta)

	# Saut (coyote time + jump buffer)
	if is_on_floor():
		_coyote = 0.12
	else:
		_coyote -= delta
	if not ui_blocked and Input.is_action_just_pressed("jump"):
		_jump_buffer = 0.12
	_jump_buffer -= delta
	if _jump_buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP_VELOCITY
		_jump_buffer = 0.0
		_coyote = 0.0
		_play_anim("jump")
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	_last_vy = velocity.y
	move_and_slide()

	# Dégâts de chute
	if is_on_floor() and _last_vy < -17.0:
		health.take_damage((absf(_last_vy) - 17.0) * 4.0, self)

	_apply_world_safety()
	_update_visual_facing(delta, wish, moving, yaw)
	# Bruit de pas, cadencé selon la vitesse
	if moving and is_on_floor() and not ui_blocked:
		_step_timer -= delta * (speed / JOG_SPEED)
		if _step_timer <= 0.0:
			_step_timer = 0.42
			AudioManager.play("footstep", -14.0)
	_update_combat(delta)
	_update_interaction(delta)

	if _char != null:
		_update_char_anim(moving, speed, delta)
	elif moving:
		_play_anim("run" if speed > JOG_SPEED - 0.1 else "walk")
	else:
		_play_anim("idle")


func _update_visual_facing(delta: float, wish: Vector3, moving: bool, cam_yaw: float) -> void:
	var target_yaw := _yaw_visual
	if aiming or _drawing:
		target_yaw = cam_yaw
	elif moving:
		target_yaw = atan2(-wish.x, -wish.z)
	_yaw_visual = lerp_angle(_yaw_visual, target_yaw, 1.0 - exp(-delta * 14.0))
	_visual.rotation.y = _yaw_visual
	if _body_mesh != null:
		var bob := sin(Time.get_ticks_msec() * 0.012) * 0.03 * clampf(Vector2(velocity.x, velocity.z).length() / SPRINT_SPEED, 0.0, 1.0)
		_body_mesh.position.y = 0.85 + bob


## Filet de sécurité : reste dans les limites du monde et ne passe jamais sous le terrain
## (ex. collision Terrain3D pas encore générée juste après la téléportation).
func _apply_world_safety() -> void:
	var p := global_position
	p.x = clampf(p.x, WorldGen.WORLD_MIN + 25.0, WorldGen.WORLD_MAX - 25.0)
	p.z = clampf(p.z, WorldGen.WORLD_MIN + 25.0, WorldGen.WORLD_MAX - 25.0)
	var gh := GameState.height_at(p.x, p.z)
	if p.y < gh - 1.5:
		p.y = gh + 0.6
		velocity.y = 0.0
	global_position = p


func _on_ui_state(open: bool) -> void:
	if open:
		_drawing = false
		draw_progress = 0.0
		aiming = false


# ------------------------------------------------------------------ téléportation

func teleport_to(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	reset_physics_interpolation()


# ------------------------------------------------------------------ intérieur des maisons (vue 1re personne)

func enter_zone(z: Node) -> void:
	_zones[z] = true
	_refresh_interior()


func exit_zone(z: Node) -> void:
	_zones.erase(z)
	_refresh_interior()


func _refresh_interior() -> void:
	for z in _zones.keys():
		if not is_instance_valid(z):
			_zones.erase(z)
	var inside := not _zones.is_empty() and mounted_horse == null
	if inside == _in_interior:
		return
	_in_interior = inside
	_transition_view(inside)


## Fondu au noir bref (≈ 0,3 s) pendant lequel on bascule entre 3e et 1re personne.
func _transition_view(first_person: bool) -> void:
	if camera_rig == null:
		return
	if _fade == null:
		var layer := CanvasLayer.new()
		layer.layer = 80
		_fade = ColorRect.new()
		_fade.color = Color(0, 0, 0, 0)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(_fade)
		add_child(layer)
	if _view_tween != null and _view_tween.is_valid():
		_view_tween.kill()
	_view_tween = create_tween()
	_view_tween.tween_property(_fade, "color:a", 1.0, 0.12)
	_view_tween.tween_callback(_apply_view.bind(first_person))
	_view_tween.tween_property(_fade, "color:a", 0.0, 0.18)


func _apply_view(first_person: bool) -> void:
	if camera_rig != null:
		camera_rig.set_first_person(first_person)
	if _visual != null:
		_visual.visible = not first_person


# ------------------------------------------------------------------ cheval

func mount(horse: Horse) -> void:
	if mounted_horse != null or health.is_dead:
		return
	mounted_horse = horse
	_shape.disabled = true
	velocity = Vector3.ZERO
	horse.set_rider(self)
	if _in_interior:
		_in_interior = false
		_apply_view(false)
	if camera_rig != null:
		camera_rig.target = horse
		camera_rig.follow_heading = true
		camera_rig.recenter_behind(horse.rotation.y)
		camera_rig.distance = 6.5
		camera_rig.height_offset = 2.1
		camera_rig.max_distance = 12.0
		camera_rig.exclude_body(horse)
	EventBus.notify.emit("Vous montez à cheval. [E] pour descendre, [Maj] galop, [Espace] saut.", 4.0)


func dismount() -> void:
	if mounted_horse == null:
		return
	var horse := mounted_horse
	mounted_horse = null
	horse.set_rider(null)
	var side := horse.global_transform.basis.x.normalized()
	var p := horse.global_position + side * 1.6
	p.y = GameState.height_at(p.x, p.z) + 0.3
	_shape.disabled = false
	if _char != null:
		_char.position.y = 0.0
	teleport_to(p)
	if camera_rig != null:
		camera_rig.target = self
		camera_rig.follow_heading = false
		camera_rig.distance = 4.6
		camera_rig.height_offset = 1.6
		camera_rig.max_distance = 10.0
		camera_rig.fov_boost = 0.0


func _follow_horse() -> void:
	var seat: Node3D = mounted_horse.saddle
	global_transform = seat.global_transform
	if _char != null:
		_char.position.y = MOUNT_SIT_OFFSET
	velocity = Vector3.ZERO
	_visual.rotation.y = 0.0
	_yaw_visual = 0.0


# ------------------------------------------------------------------ combat

func _update_combat(delta: float) -> void:
	_melee_timer = maxf(0.0, _melee_timer - delta)
	if health.is_dead or GameState.is_ui_open():
		_drawing = false
		draw_progress = 0.0
		aiming = false
		if camera_rig != null:
			camera_rig.aiming = false
		return

	if Input.is_action_just_pressed("weapon_melee"):
		weapon = Weapon.MELEE
		_update_weapon_visuals()
	elif Input.is_action_just_pressed("weapon_ranged"):
		weapon = Weapon.RANGED
		_update_weapon_visuals()
	elif Input.is_action_just_pressed("weapon_none"):
		weapon = Weapon.NONE
		_update_weapon_visuals()
	if Input.is_action_just_pressed("use_potion"):
		Inventory.use_best_potion()

	aiming = weapon == Weapon.RANGED and Input.is_action_pressed("aim")
	if camera_rig != null:
		camera_rig.aiming = aiming

	match weapon:
		Weapon.MELEE:
			if Input.is_action_just_pressed("attack") and _melee_timer <= 0.0 and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				_melee_attack()
		Weapon.RANGED:
			if Input.is_action_just_pressed("attack") and Inventory.count("arrow") > 0 and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				_drawing = true
				_draw_time = 0.0
			if _drawing:
				_draw_time += delta
				draw_progress = clampf(_draw_time / MAX_DRAW_TIME, 0.0, 1.0)
				if Input.is_action_just_released("attack"):
					_fire_arrow()
					_drawing = false
					draw_progress = 0.0
			elif Input.is_action_just_pressed("attack") and Inventory.count("arrow") <= 0:
				EventBus.notify.emit("Plus de flèches !", 2.0)


func _melee_attack() -> void:
	_melee_timer = MELEE_COOLDOWN
	_swinging = true
	_attack_flip = not _attack_flip
	_play_anim("attack2" if _attack_flip else "attack")
	if _char != null:
		_anim.speed_scale = 2.0
	# Animation placeholder : l'épée balaie devant le joueur
	var tw := create_tween()
	_sword.rotation = Vector3(-0.9, 0.9, 0.0)
	tw.tween_property(_sword, "rotation", Vector3(0.5, -0.9, 0.0), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_sword, "rotation", Vector3.ZERO, 0.2)
	tw.finished.connect(func(): _swinging = false)
	# Le coup touche au milieu du balayage
	get_tree().create_timer(0.14).timeout.connect(_melee_hit)
	AudioManager.play("sword_swing")


func _melee_hit() -> void:
	if health.is_dead:
		return
	var facing := -_visual.global_transform.basis.z if mounted_horse == null else -mounted_horse.global_transform.basis.z
	var reach := 1.5 if mounted_horse == null else 2.2
	var center := global_position + facing * reach + Vector3(0, 1.0, 0)
	var shape := SphereShape3D.new()
	shape.radius = 1.3
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), center)
	q.collision_mask = 4          # PNJ
	var hit_ids := {}
	for r in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var c: Object = r.collider
		if c == null or hit_ids.has(c.get_instance_id()):
			continue
		hit_ids[c.get_instance_id()] = true
		if "health" in c and c.health != null:
			var dmg := Inventory.melee_damage() * randf_range(0.9, 1.15)
			c.health.take_damage(dmg, self)
			if c.has_method("apply_knockback"):
				var away: Vector3 = c.global_position - global_position
				c.apply_knockback(away, 9.0)   # ≈ 1,3 m de recul
			AudioManager.play("hit")


func _fire_arrow() -> void:
	if not Inventory.remove("arrow", 1):
		return
	var factor := clampf(draw_progress, 0.25, 1.0)
	var arrow := Arrow.new()
	arrow.shooter = self
	arrow.damage = Inventory.ranged_damage() * factor
	var origin := global_position + Vector3(0, 1.5, 0)
	var aim_target := origin + Vector3.FORWARD
	if camera_rig != null:
		var ex: Array[RID] = [get_rid()]
		if mounted_horse != null:
			ex.append(mounted_horse.get_rid())
		aim_target = camera_rig.aim_point(120.0, ex)
		origin += camera_rig.forward_flat() * 0.6
	var dir := (aim_target - origin).normalized()
	arrow.velocity = dir * (18.0 + 36.0 * factor)
	get_tree().current_scene.add_child(arrow)
	arrow.global_position = origin
	AudioManager.play("bow_shot")
	_release_t = 0.35


func _on_hurt(_amount: float, _source: Node) -> void:
	AudioManager.play("hurt", -4.0)


func _on_died(_source: Node) -> void:
	EventBus.player_died.emit()
	_play_anim("death")
	if mounted_horse != null:
		dismount()
	if _char != null:
		_char.rotation.y = 0.0
		return
	_death_tween = create_tween()
	_death_tween.tween_property(_visual, "rotation:x", -PI * 0.5, 0.5)


## Remet le personnage debout (après respawn OU chargement d'une sauvegarde).
func stand_up() -> void:
	if _death_tween != null:
		_death_tween.kill()
		_death_tween = null
	_visual.rotation.x = 0.0
	_visual.position.y = 0.0
	if _char != null:
		_char.position.y = 0.0
		_anim.speed_scale = 1.0
		_anim.play("Idle")
	elif _anim != null and _anim.has_animation("idle"):
		_anim.play("idle")


func respawn() -> void:
	health.revive(0.6)
	stamina = max_stamina
	stand_up()
	var site: Dictionary = GameState.worldgen.site_by_id["aldermere"]
	var p: Vector2 = site["pos"]
	teleport_to(Vector3(p.x + 6.0, GameState.height_at(p.x + 6.0, p.y) + 0.5, p.y))
	Inventory.gold = int(Inventory.gold * 0.9)
	EventBus.inventory_changed.emit()
	EventBus.notify.emit("Vous vous réveillez à Aldermere (-10 % d'or).", 4.0)


# ------------------------------------------------------------------ interaction

func _update_interaction(delta: float) -> void:
	_interact_timer -= delta
	if _interact_timer <= 0.0:
		_interact_timer = 0.1
		_find_interactable()
	if health.is_dead or GameState.is_ui_open():
		return
	if Input.is_action_just_pressed("interact"):
		if mounted_horse != null:
			dismount()
		elif current_interactable != null and current_interactable.has_method("interact"):
			current_interactable.interact(self)
	if Input.is_action_just_pressed("call_horse") and mounted_horse == null and GameState.horse != null:
		GameState.horse.call_to(self)


func _find_interactable() -> void:
	current_interactable = null
	interact_prompt = ""
	if mounted_horse != null:
		interact_prompt = "[E] Descendre"
		return
	var best := 3.2
	for n in get_tree().get_nodes_in_group("interactable"):
		var n3 := n as Node3D
		if n3 == null or not n3.is_inside_tree():
			continue
		var d := global_position.distance_to(n3.global_position)
		if d < best and n.has_method("can_interact") and n.can_interact(self):
			best = d
			current_interactable = n
	if current_interactable != null:
		interact_prompt = "[E] " + current_interactable.get_prompt()
