class_name Npc
extends CharacterBody3D
## PNJ : routine horaire (maison / travail / sociabilité), dialogue, marchand, ou bandit hostile.
##
## Déplacement : pas de NavigationMesh (un navmesh sur 5 km² demande un baking dédié).
## Le PNJ marche en ligne droite vers son objectif, suit le relief via WorldGen.height_at et évite
## l'eau profonde. Les points de maison/travail sont choisis hors des bâtiments par VillageSpawner.
## LOD : loin du joueur, la simulation est ralentie (pas de rendu, téléportation sur l'horaire).

const WALK_SPEED := 1.6
const CHASE_SPEED := 4.3
const NEAR_DIST := 150.0
const FAR_DIST := 240.0
const ANIM_DIST := 55.0     # au-delà : animation en pause (le squelette n'est plus mis à jour)
const AGGRO_RANGE := 20.0
const ESSENTIAL_ROLES := ["elder", "merchant", "steward", "healer", "innkeeper", "noble"]
const STATIONARY_ROLES := ["elder", "merchant", "innkeeper", "steward", "healer", "noble"]

var npc_id := ""
var display_name := ""
var role := "villager"
var faction := "village"
var site_id := ""
var home := Vector3.ZERO
var work := Vector3.ZERO
var social := Vector3.ZERO
var health: HealthComponent
var hostile := false
var is_dead := false

var _visual: Node3D
var _body_mesh: MeshInstance3D
var _char: Node3D = null            # modèle KayKit (CharacterLib)
var _anim_lock := 0.0               # tant que > 0, une animation ponctuelle (coup, attaque) joue
var _move_speed := 0.0
var _cur_anim := ""
var _anim_on := true
# --- multijoueur : sur un client, les PNJ hostiles sont des « marionnettes » pilotées par l'hôte
var puppet := false
var _net_target := Vector3.ZERO
var _net_yaw := 0.0
var _net_code := 0
var _net_has := false
var _hit_t := 0.0
var _dmg_mult := 1.0               # le chef des Corbeaux frappe plus fort
var _label: Label3D
var _state := "idle"
var _inside := false
var _wander_offset := Vector3.ZERO
var _wander_timer := 0.0
var _attack_cd := 0.0
var _windup := 0.0
var _acc := 0.0
var _snap_timer := 0.0
var _label_timer := 0.0
var _yaw := 0.0
var _walk_phase := 0.0
var _aggro := false
var _shape: CollisionShape3D


func setup(data: Dictionary, new_site: String, home_pos: Vector3, work_pos: Vector3, social_pos: Vector3) -> void:
	npc_id = data["id"]
	display_name = data["name"]
	role = data["role"]
	faction = data["faction"]
	site_id = new_site
	home = home_pos
	work = work_pos
	social = social_pos
	hostile = faction == "bandit"


func _ready() -> void:
	name = "Npc_" + npc_id
	collision_layer = 4
	collision_mask = 0
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.8
	_shape.shape = cap
	_shape.position.y = 0.9
	add_child(_shape)

	health = HealthComponent.new()
	health.name = "Health"
	match role:
		"guard":
			health.max_health = 120.0
		"bandit":
			health.max_health = 70.0
		_:
			health.max_health = 40.0
	health.invulnerable = role in ESSENTIAL_ROLES
	add_child(health)
	health.damaged.connect(_on_damaged)
	health.died.connect(_on_died)
	if npc_id == "raven_chief":
		health.max_health = 260.0
		health.current = 260.0
		_dmg_mult = 1.7
	if hostile:
		NetManager.register_npc(self)
		if NetManager.is_client():
			puppet = true
			health.net_proxy = Callable(self, "_net_proxy_damage")

	_build_visual()
	_yaw = randf() * TAU
	if not hostile:
		add_to_group("interactable")
	global_position = _scheduled_target()
	global_position.y = GameState.height_at(global_position.x, global_position.z)
	_wander_timer = randf_range(1.0, 6.0)


# ------------------------------------------------------------------ visuel (placeholder)

func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var custom := AssetLib.list_scenes("res://assets/models/characters", "npc_")
	if not custom.is_empty():
		var idx := absi(npc_id.hash()) % custom.size()
		_visual.add_child(custom[idx].instantiate())
	elif CharacterLib.available():
		var look := _look()
		_char = CharacterLib.create(look["kind"], look)
		_visual.add_child(_char)
		CharacterLib.play(_char, "Idle", 0.0, randf_range(0.9, 1.1))
		var ap := CharacterLib.anim_player(_char)
		if ap != null:
			ap.seek(randf() * 1.0, true)    # PNJ désynchronisés
	else:
		var colors := {
			"villager": [Color(0.55, 0.42, 0.28), Color(0.45, 0.5, 0.3), Color(0.6, 0.35, 0.3)],
			"guard": [Color(0.25, 0.3, 0.5)], "bandit": [Color(0.22, 0.1, 0.1)],
			"merchant": [Color(0.2, 0.45, 0.3)], "elder": [Color(0.55, 0.55, 0.6)],
			"innkeeper": [Color(0.6, 0.45, 0.2)], "steward": [Color(0.45, 0.15, 0.4)],
			"healer": [Color(0.3, 0.55, 0.5)], "noble": [Color(0.7, 0.15, 0.15)],
		}
		var list: Array = colors.get(role, colors["villager"])
		var col: Color = list[absi(npc_id.hash()) % list.size()]
		_body_mesh = MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.31
		cm.height = 1.5
		_body_mesh.mesh = cm
		_body_mesh.material_override = ProcBuildings.mat(col)
		_body_mesh.position.y = 0.85
		_visual.add_child(_body_mesh)
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.19
		sm.height = 0.38
		head.mesh = sm
		head.material_override = ProcBuildings.mat(Color(0.82, 0.66, 0.52))
		head.position.y = 1.7
		_visual.add_child(head)
		if role == "guard" or role == "bandit":
			var weapon := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.03
			cyl.bottom_radius = 0.03
			cyl.height = 2.0 if role == "guard" else 0.9
			weapon.mesh = cyl
			weapon.material_override = ProcBuildings.mat(Color(0.4, 0.3, 0.2) if role == "guard" else Color(0.75, 0.75, 0.8), 0.4)
			weapon.position = Vector3(0.4, 1.0, 0.0) if role == "guard" else Vector3(0.4, 1.0, -0.3)
			if role == "bandit":
				weapon.rotation.x = PI * 0.5
			_visual.add_child(weapon)
	_label = Label3D.new()
	_label.text = display_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.006
	_label.font_size = 36
	_label.outline_size = 8
	_label.position = Vector3(0, 2.3, 0)
	_label.modulate = Color(1.0, 0.5, 0.45) if hostile else Color(1, 1, 1)
	_label.visible = false
	add_child(_label)


## Apparence KayKit selon le rôle (et un tirage stable par identifiant pour varier les villageois).
func _look() -> Dictionary:
	var h := absi(npc_id.hash())
	if npc_id == "raven_chief":
		return {"kind": "Barbarian", "right": "2H_Axe", "left": "", "head": true, "cape": false, "height": 2.05}
	var height := 1.62 + float(h % 24) / 100.0          # 1,62 à 1,85 m
	var shields := ["Badge_Shield", "Spike_Shield", "Rectangle_Shield", "Round_Shield"]
	match role:
		"guard":
			return {"kind": "Knight", "right": "1H_Sword", "left": shields[h % shields.size()], "head": true, "cape": h % 2 == 0, "height": 1.86}
		"bandit":
			if h % 2 == 0:
				return {"kind": "Barbarian", "right": "1H_Axe", "left": "Barbarian_Round_Shield" if h % 3 == 0 else "1H_Axe_Offhand", "head": h % 3 != 1, "cape": false, "height": height + 0.05}
			return {"kind": "Rogue_Hooded", "right": "Knife", "left": "Knife_Offhand", "head": false, "cape": true, "height": height}
		"elder":
			return {"kind": "Mage", "right": "2H_Staff", "left": "", "head": true, "cape": true, "height": 1.6}
		"healer":
			return {"kind": "Mage", "right": "", "left": "Spellbook", "head": false, "cape": true, "height": 1.68}
		"steward":
			return {"kind": "Mage", "right": "", "left": "Spellbook", "head": h % 2 == 0, "cape": false, "height": 1.74}
		"noble":
			return {"kind": "Knight", "right": "", "left": "", "head": false, "cape": true, "height": 1.84}
		"innkeeper":
			return {"kind": "Barbarian", "right": "Mug", "left": "", "head": false, "cape": false, "height": 1.78}
		"merchant":
			if npc_id.contains("smith"):
				return {"kind": "Barbarian", "right": "1H_Axe", "left": "", "head": false, "cape": false, "height": 1.88}
			if npc_id.contains("hunter"):
				return {"kind": "Rogue_Hooded", "right": "1H_Crossbow", "left": "", "head": false, "cape": true, "height": 1.78}
			return {"kind": "Rogue", "right": "", "left": "", "head": false, "cape": h % 2 == 0, "height": height}
	var kinds := ["Rogue", "Barbarian", "Rogue_Hooded", "Rogue"]
	var k: String = kinds[h % kinds.size()]
	return {"kind": k, "right": "", "left": "", "head": k == "Barbarian" and h % 2 == 0, "cape": k != "Barbarian" and h % 3 == 0, "height": height}


# ------------------------------------------------------------------ interaction

func can_interact(_player: Node) -> bool:
	return not is_dead and not hostile and not _inside


func get_prompt() -> String:
	return "Parler à %s" % display_name


func interact(player: Node) -> void:
	# Se tourne vers le joueur pendant la conversation
	var to: Vector3 = player.global_position - global_position
	_yaw = atan2(-to.x, -to.z)
	_visual.rotation.y = _yaw
	EventBus.dialogue_requested.emit(self)


# ------------------------------------------------------------------ horaire

func _is_sleep_time() -> bool:
	return WorldClock.hour >= 22.0 or WorldClock.hour < 6.0


func _scheduled_target() -> Vector3:
	var h := WorldClock.hour
	match role:
		"bandit":
			return work
		"guard":
			return work if (int(h) / 2) % 2 == 0 else social
		"merchant":
			if h >= 8.0 and h < 19.0:
				return work
			elif h >= 19.0 and h < 22.0:
				return social
			return home
	if h >= 22.0 or h < 6.0:
		return home
	if h < 18.0:
		return work
	if h < 21.0:
		return social
	return home


func _exit_tree() -> void:
	if hostile:
		NetManager.unregister_npc(self)


# ------------------------------------------------------------------ boucle

func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_hit_t = maxf(0.0, _hit_t - delta)
	var pl: Node3D = GameState.player
	var dist := 9999.0
	if pl != null and is_instance_valid(pl):
		dist = pl.global_position.distance_to(global_position)
	if not puppet:
		for rp in NetManager.remote_targets():      # hôte : les autres joueurs comptent aussi
			dist = minf(dist, rp.global_position.distance_to(global_position))

	_update_anim_active(dist)
	if dist > FAR_DIST:
		# Hors de portée : invisible, on recale juste la position sur l'horaire (toutes les 2 s)
		visible = false
		_snap_timer -= delta
		if _snap_timer <= 0.0 and not hostile:
			_snap_timer = 2.0
			var t := _scheduled_target()
			global_position = Vector3(t.x, GameState.height_at(t.x, t.z), t.z)
		return
	if not _inside:
		visible = true
	if puppet:
		_puppet_step(delta)
		_label_timer -= delta
		if _label_timer <= 0.0:
			_label_timer = 0.2
			_label.visible = dist < 9.0 and not is_dead
		return

	if dist > NEAR_DIST:
		_acc += delta
		if _acc < 0.4:
			return
		_step(_acc)
		_acc = 0.0
	else:
		_step(delta)

	_label_timer -= delta
	if _label_timer <= 0.0:
		_label_timer = 0.2
		_label.visible = dist < 9.0 and not _inside and not is_dead


## Recul subi (vitesse horizontale en m/s), amorti rapidement : effet « Minecraft ».
var _knock := Vector3.ZERO


func apply_knockback(dir: Vector3, strength: float) -> void:
	if is_dead:
		return
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	_knock = dir.normalized() * strength
	_attack_cd = maxf(_attack_cd, 0.5)   # l'ennemi est déséquilibré un instant


func _apply_knockback_step(dt: float) -> void:
	var np := global_position + _knock * dt
	np.y = GameState.height_at(np.x, np.z)
	if np.y >= WorldGen.WATER_LEVEL - 0.6:   # pas de recul dans l'eau profonde
		global_position = np
	_knock *= exp(-dt * 7.0)
	if _knock.length_squared() < 0.04:
		_knock = Vector3.ZERO


func _step(dt: float) -> void:
	if _knock != Vector3.ZERO:
		_apply_knockback_step(dt)
	_attack_cd = maxf(0.0, _attack_cd - dt)
	if hostile:
		_hostile_step(dt)
	else:
		_routine_step(dt)
	_animate(dt)


func _routine_step(dt: float) -> void:
	var tgt := _scheduled_target()
	var d := _flat_dist(tgt)
	# Dormir : on "entre" dans la maison (invisible, non interactif)
	var should_hide := _is_sleep_time() and d < 3.0 and tgt == home
	if should_hide != _inside:
		_inside = should_hide
		visible = not _inside
		_shape.disabled = _inside
	if _inside:
		return

	var goal := tgt
	if d < 2.5 and not (role in STATIONARY_ROLES):
		# Petit va-et-vient autour du point de travail / de sociabilité
		_wander_timer -= dt
		if _wander_timer <= 0.0:
			_wander_timer = randf_range(5.0, 11.0)
			var a := randf() * TAU
			var r := randf_range(1.0, 4.0)
			_wander_offset = _safe_offset(tgt, Vector3(cos(a) * r, 0.0, sin(a) * r))
		goal = tgt + _wander_offset
		d = _flat_dist(goal)
	if d > 0.6:
		_move_toward(goal, WALK_SPEED, dt)
		_state = "walk"
	else:
		_state = "idle"


## Cible la plus proche (joueur local, ou autres joueurs sur l'hôte).
func _pick_target() -> Node3D:
	var best: Node3D = null
	var bd := 1e9
	var cands: Array = [GameState.player]
	cands.append_array(NetManager.remote_targets())
	for c in cands:
		if c == null or not is_instance_valid(c) or c.health.is_dead:
			continue
		var d := _flat_dist(c.global_position)
		if d < bd:
			bd = d
			best = c
	return best


func _hostile_step(dt: float) -> void:
	var pl: Node3D = _pick_target()
	var alive_player: bool = pl != null
	var d_pl := _flat_dist(pl.global_position) if alive_player else 9999.0
	var d_camp := _flat_dist(work)

	if _state != "chase" and alive_player and (d_pl < AGGRO_RANGE or _aggro) and d_camp < 70.0:
		_state = "chase"
	if _state == "chase":
		if not alive_player or d_pl > 48.0 or d_camp > 75.0:
			_state = "return"
			_aggro = false
		else:
			if d_pl > 1.9:
				_move_toward(pl.global_position, CHASE_SPEED, dt)
			_try_attack(pl, d_pl, dt)
			return
	if _state == "return" or d_camp > 6.0:
		_state = "return"
		_move_toward(work, WALK_SPEED, dt)
		if d_camp < 3.0:
			_state = "idle"
		return
	# Au camp : patrouille légère
	_wander_timer -= dt
	if _wander_timer <= 0.0:
		_wander_timer = randf_range(4.0, 9.0)
		var a := randf() * TAU
		_wander_offset = _safe_offset(work, Vector3(cos(a), 0.0, sin(a)) * randf_range(1.0, 5.0))
	var goal := work + _wander_offset
	if _flat_dist(goal) > 0.6:
		_move_toward(goal, WALK_SPEED * 0.7, dt)


func _try_attack(pl: Node3D, d_pl: float, dt: float) -> void:
	if _windup > 0.0:
		_windup -= dt
		if _char == null:
			_visual.rotation.x = -0.35
		if _windup <= 0.0:
			_visual.rotation.x = 0.0
			if _flat_dist(pl.global_position) < 2.8 and not pl.health.is_dead:
				pl.health.take_damage(randf_range(7.0, 12.0) * _dmg_mult, self)
				AudioManager.play("hit")
		return
	if d_pl < 2.1 and _attack_cd <= 0.0:
		_attack_cd = 1.5
		_windup = 0.45
		if _char != null:
			var clip := "1H_Melee_Attack_Slice_Horizontal" if role != "villager" else "Unarmed_Melee_Attack_Punch_A"
			CharacterLib.play(_char, clip, 0.08, 1.7)
			_anim_lock = 0.7


# ------------------------------------------------------------------ mouvement

func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func _move_toward(target: Vector3, speed: float, dt: float) -> void:
	var dir := target - global_position
	dir.y = 0.0
	var dist := dir.length()
	if dist < 0.05:
		return
	dir /= dist
	_move_speed = speed
	var step := minf(speed * dt, dist)
	var np := global_position + dir * step
	np.y = GameState.height_at(np.x, np.z)
	# Ne pas entrer dans l'eau profonde
	if np.y < WorldGen.WATER_LEVEL - 0.6 and global_position.y >= WorldGen.WATER_LEVEL - 0.6:
		_wander_offset = Vector3.ZERO
		return
	global_position = np
	_yaw = lerp_angle(_yaw, atan2(-dir.x, -dir.z), clampf(dt * 8.0, 0.0, 1.0))
	_visual.rotation.y = _yaw


func _animate(dt: float) -> void:
	if _char != null:
		_animate_char(dt)
		return
	if _body_mesh == null:
		return
	if _state == "walk" or _state == "chase" or _state == "return":
		_walk_phase += dt * (9.0 if _state == "chase" else 6.0)
		_body_mesh.position.y = 0.85 + absf(sin(_walk_phase)) * 0.05
		_body_mesh.rotation.z = sin(_walk_phase) * 0.05
	else:
		_body_mesh.position.y = 0.85
		_body_mesh.rotation.z = 0.0


## Évite qu'un PNJ choisisse une destination à l'intérieur d'une maison (murs, meubles) : retourne alors un décalage nul.
func _safe_offset(base: Vector3, off: Vector3) -> Vector3:
	var wg = GameState.worldgen
	if wg != null and wg.in_house(base.x + off.x, base.z + off.z):
		return Vector3.ZERO
	return off


## Met l'AnimationPlayer en pause quand le PNJ est loin, caché ou mort depuis longtemps : gros gain CPU avec beaucoup de PNJ.
func _update_anim_active(dist: float) -> void:
	if _char == null:
		return
	var want := dist < ANIM_DIST and not _inside
	if want == _anim_on:
		return
	_anim_on = want
	var ap := CharacterLib.anim_player(_char)
	if ap != null:
		ap.active = want


func _animate_char(dt: float) -> void:
	if is_dead:
		return
	_anim_lock = maxf(0.0, _anim_lock - dt)
	if _anim_lock > 0.0:
		return
	var ap := CharacterLib.anim_player(_char)
	if ap == null:
		return
	if _state == "chase" or (_state == "return" and _move_speed > 4.0):
		CharacterLib.play(_char, "Running_A", 0.15, clampf(_move_speed / 4.6, 0.8, 1.6))
	elif _state == "walk" or _state == "return":
		CharacterLib.play(_char, "Walking_A", 0.2, clampf(_move_speed / 1.7, 0.7, 1.5))
	else:
		CharacterLib.play(_char, "Idle", 0.25, 1.0)
	_move_speed = 0.0


# ------------------------------------------------------------------ dégâts / mort

func _on_damaged(_amount: float, _source: Node) -> void:
	_hit_t = 0.4
	if hostile:
		_aggro = true
	if _char != null:
		if not is_dead and _windup <= 0.0:
			CharacterLib.play(_char, "Hit_A", 0.05, 1.3)
			_anim_lock = 0.45
		return
	if _body_mesh != null:
		var original := _body_mesh.material_override as StandardMaterial3D
		if original != null:
			var flash := original.duplicate() as StandardMaterial3D
			flash.emission_enabled = true
			flash.emission = Color(1, 0.2, 0.1)
			_body_mesh.material_override = flash
			get_tree().create_timer(0.12).timeout.connect(_restore_material.bind(original))


func _restore_material(original: Material) -> void:
	if is_instance_valid(_body_mesh):
		_body_mesh.material_override = original


func _death_visuals() -> void:
	is_dead = true
	GameState.dead_npcs[npc_id] = true
	remove_from_group("interactable")
	collision_layer = 0
	_label.visible = false
	if _char != null:
		_visual.rotation.x = 0.0
		CharacterLib.play(_char, "Death_A" if hash(npc_id) % 2 == 0 else "Death_B", 0.1, 1.2)
	else:
		var tw := create_tween()
		tw.tween_property(_visual, "rotation:x", -PI * 0.5, 0.45)
	get_tree().create_timer(30.0).timeout.connect(queue_free)


func _on_died(source: Node) -> void:
	_death_visuals()
	var remote_killer := source is RemotePlayer
	if not remote_killer:
		EventBus.npc_killed.emit(npc_id, faction)
	if source != null and source == GameState.player and hostile:
		var gold := randi_range(4, 14)
		Inventory.add_gold(gold)
		if randf() < 0.6:
			Inventory.add("bandit_insignia", 1)
		if npc_id == "raven_chief":
			Inventory.add("raven_mask", 1)
			Inventory.add_gold(100)
			EventBus.notify.emit("Le Corbeau est tombé. Vous prenez son masque.", 4.0)
		EventBus.notify.emit("%s vaincu : +%d or" % [display_name, gold], 2.5)
	elif remote_killer and hostile:
		# le tueur est un autre joueur : l'hôte lui envoie les récompenses
		NetManager.credit_kill((source as RemotePlayer).peer_id, npc_id, faction, randi_range(4, 14), randf() < 0.6, "raven_mask" if npc_id == "raven_chief" else "")
	if not hostile:
		NetManager.report_npc_death(npc_id)


# ------------------------------------------------------------------ réseau (autorité de l'hôte pour les hostiles)

## Hôte : état compact envoyé aux clients [x, y, z, cap, vie (0..1), code].
## Codes : 0 repos, 1 marche, 2 course, 3 attaque, 4 coup reçu, 5 mort.
func net_snapshot() -> PackedFloat32Array:
	var code := 0
	if is_dead:
		code = 5
	elif _windup > 0.0:
		code = 3
	elif _hit_t > 0.0:
		code = 4
	elif _state == "chase" or (_state == "return" and _move_speed > 4.0):
		code = 2
	elif _state == "walk" or _state == "return":
		code = 1
	var hp := clampf(health.current / maxf(health.max_health, 1.0), 0.0, 1.0)
	return PackedFloat32Array([global_position.x, global_position.y, global_position.z, _yaw, hp, float(code)])


## Client : applique l'état de l'hôte.
func net_apply(pos: Vector3, yaw: float, hp: float, code: int) -> void:
	if is_dead:
		return
	_net_target = pos
	_net_yaw = yaw
	if not _net_has:
		_net_has = true
		global_position = pos
		_yaw = yaw
	health.current = hp * health.max_health
	if code != _net_code:
		if code == 3 and _char != null:
			var clip := "1H_Melee_Attack_Slice_Horizontal" if role != "villager" else "Unarmed_Melee_Attack_Punch_A"
			CharacterLib.play(_char, clip, 0.08, 1.7)
			_anim_lock = 0.7
		elif code == 4 and _char != null:
			CharacterLib.play(_char, "Hit_A", 0.05, 1.3)
			_anim_lock = 0.45
		elif code == 5:
			_death_visuals()
		_net_code = code
	if code == 2:
		_state = "chase"
		_move_speed = CHASE_SPEED
	elif code == 1:
		_state = "walk"
		_move_speed = WALK_SPEED
	elif code == 0:
		_state = "idle"
		_move_speed = 0.0


## Marionnette : suit la position envoyée par l'hôte (lissée) et joue les animations.
func _puppet_step(dt: float) -> void:
	if not _net_has:
		return
	var k := 1.0 - exp(-dt * 10.0)
	var flat := Vector3(_net_target.x, 0.0, _net_target.z)
	var cur := Vector3(global_position.x, 0.0, global_position.z).lerp(flat, k)
	global_position = Vector3(cur.x, GameState.height_at(cur.x, cur.z), cur.z)
	_yaw = lerp_angle(_yaw, _net_yaw, k)
	_visual.rotation.y = _yaw
	_hit_t = maxf(0.0, _hit_t - dt)
	_animate(dt)


## Client : un coup porté à cette marionnette part vers l'hôte ; retour visuel immédiat.
func _net_proxy_damage(amount: float, _source: Node) -> void:
	NetManager.request_npc_damage(self, amount)
	if _char != null and not is_dead:
		CharacterLib.play(_char, "Hit_A", 0.05, 1.3)
		_anim_lock = 0.35
	AudioManager.play("hit")


## Mort décidée par un autre joueur (PNJ non hostile) : on affiche le corps, sans récompense.
func net_kill() -> void:
	if not is_dead:
		_death_visuals()
