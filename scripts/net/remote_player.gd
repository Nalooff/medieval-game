class_name RemotePlayer
extends Node3D
## Avatar d'un autre joueur (en ligne) : modèle KayKit animé, pseudo flottant, interpolation des positions,
## cheval quand il est monté. Sans collision (on se traverse). Le serveur (hôte) peut aussi le cibler :
## `health` expose is_dead / take_damage comme un vrai joueur ; les dégâts sont envoyés au propriétaire.

## Faux composant de santé : les PNJ de l'hôte appellent pl.health.take_damage(...) sur leur cible.
class RemoteHealth extends RefCounted:
	var is_dead := false
	var owner_peer := 0

	func take_damage(amount: float, source: Node = null) -> float:
		var nm := ""
		if source != null and "display_name" in source:
			nm = String(source.display_name)
		var net: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("NetManager")
		if net != null:
			net.send_damage_to(owner_peer, amount, nm)
		return amount


const FLAG_MOUNTED := 1
const FLAG_DEAD := 2
const SNAP_DISTANCE := 25.0
const MOUNT_SIT_OFFSET := -0.35       # identique au joueur local (player.gd)
const SEAT_Y := 1.3                   # hauteur de la selle (horse.gd)

var peer_id := 0
var player_name := ""
var kind := "Knight"
var health := RemoteHealth.new()

var _holder: Node3D                   # tourné selon le cap ; contient le personnage et le cheval
var _char: Node3D
var _label: Label3D
var _horse_root: Node3D
var _horse_legs: Array[Node3D] = []
var _horse_knees: Array[Node3D] = []
var _horse_neck: Node3D
var _horse_tail: Node3D

var _target_pos := Vector3.ZERO
var _target_yaw := 0.0
var _anim := "Idle"
var _anim_speed := 1.0
var _flags := 0
var _weapon := 1
var _stance := 0.0
var _hspeed := 0.0
var _phase := 0.0
var _got_state := false
var _applied_weapon := -1
var _dead_played := false


func setup(id: int, display: String, character_kind: String) -> void:
	peer_id = id
	player_name = display
	kind = character_kind
	health.owner_peer = id
	name = "Remote_%d" % id


func _ready() -> void:
	_holder = Node3D.new()
	_holder.name = "Holder"
	add_child(_holder)
	if CharacterLib.available():
		_char = CharacterLib.create(kind, CharacterLib.player_loadout(kind, 1))
		if _char != null:
			_holder.add_child(_char)
			# bow : même attache que le joueur local, affiché seulement quand l'arc est tenu
			_applied_weapon = -1
	_label = Label3D.new()
	_label.text = player_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.0046
	_label.font_size = 56
	_label.outline_size = 14
	_label.modulate = _name_color()
	_label.position = Vector3(0, 2.3, 0)
	_label.no_depth_test = false
	add_child(_label)


func _name_color() -> Color:
	var h := float(absi(player_name.hash()) % 360) / 360.0
	return Color.from_hsv(h, 0.45, 1.0)


## Applique un état reçu : [pos, yaw, anim, anim_speed, flags, weapon, stance, horse_speed].
func apply_state(s: Array) -> void:
	if s.size() < 8:
		return
	_target_pos = s[0]
	_target_yaw = s[1]
	_anim = String(s[2])
	_anim_speed = float(s[3])
	_flags = int(s[4])
	_weapon = int(s[5])
	_stance = float(s[6])
	_hspeed = float(s[7])
	health.is_dead = (_flags & FLAG_DEAD) != 0
	if not _got_state:
		_got_state = true
		global_position = _target_pos
		_holder.rotation.y = _target_yaw


func _process(delta: float) -> void:
	if not _got_state:
		return
	if global_position.distance_to(_target_pos) > SNAP_DISTANCE:
		global_position = _target_pos
	else:
		global_position = global_position.lerp(_target_pos, 1.0 - exp(-delta * 13.0))
	_holder.rotation.y = lerp_angle(_holder.rotation.y, _target_yaw, 1.0 - exp(-delta * 12.0))
	var mounted := (_flags & FLAG_MOUNTED) != 0
	_update_mount(mounted)
	if _char != null:
		if _weapon != _applied_weapon:
			_applied_weapon = _weapon
			CharacterLib.set_loadout(_char, CharacterLib.player_loadout(kind, _weapon))
		var dead := (_flags & FLAG_DEAD) != 0
		if dead:
			if not _dead_played:
				_dead_played = true
				CharacterLib.play(_char, "Death_A", 0.1, 1.0)
		else:
			_dead_played = false
			CharacterLib.play(_char, _anim, 0.15, _anim_speed)
			_char.rotation.y = lerp_angle(_char.rotation.y, _stance, 1.0 - exp(-delta * 12.0))
	if mounted:
		_animate_horse(delta)
	_label.position.y = 3.05 if mounted else 2.3


func _update_mount(mounted: bool) -> void:
	if mounted and _horse_root == null:
		_horse_root = Node3D.new()
		_horse_root.name = "Horse"
		_horse_root.position = Vector3(0, -SEAT_Y, 0.05)
		_holder.add_child(_horse_root)
		var parts := HorseModel.build(_horse_root, absi(player_name.hash()) % HorseModel.COATS.size())
		_horse_neck = parts["neck"]
		_horse_tail = parts["tail"]
		for l in parts["legs"]:
			_horse_legs.append(l)
		for k in parts["knees"]:
			_horse_knees.append(k)
	if _horse_root != null:
		_horse_root.visible = mounted
	if _char != null:
		_char.position.y = MOUNT_SIT_OFFSET if mounted else 0.0


## Même allure que Horse._animate (jambes à genoux articulés), à partir de la vitesse reçue.
func _animate_horse(delta: float) -> void:
	if _horse_legs.size() < 4:
		return
	_phase += delta * (2.0 + _hspeed * 0.95)
	var amp := clampf(_hspeed / 15.0, 0.0, 1.0) * 0.8 + (0.18 if _hspeed > 0.5 else 0.0)
	var moving := _hspeed > 0.4
	var gallop := 1.0 if _hspeed > 9.0 else 0.0
	var ph := [_phase, _phase + PI, _phase + PI + lerpf(0.0, 0.5, gallop), _phase + lerpf(0.0, 0.5, gallop)]
	for i in 4:
		var hip: float = 0.14 if i >= 2 else 0.0
		var knee := 0.0
		if moving:
			var lift := maxf(0.0, cos(ph[i])) * (0.5 + amp * 1.1)
			hip += sin(ph[i]) * amp
			knee = -lift - (0.28 if i >= 2 else 0.0)
		else:
			knee = -0.28 if i >= 2 else 0.0
		_horse_legs[i].rotation.x = lerpf(_horse_legs[i].rotation.x, hip, 0.4)
		_horse_knees[i].rotation.x = lerpf(_horse_knees[i].rotation.x, knee, 0.4)
	var run_k := clampf(_hspeed / 8.0, 0.0, 1.0)
	if _horse_neck != null:
		_horse_neck.rotation.x = sin(_phase * 0.5) * 0.07 * run_k
	if _horse_tail != null:
		_horse_tail.rotation.x = -0.1 + sin(_phase * 0.7) * 0.18 * run_k
