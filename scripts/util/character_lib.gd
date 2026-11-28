class_name CharacterLib
extends RefCounted
## Personnages KayKit « Adventurers » (CC0, Kay Lousberg) : Knight, Barbarian, Mage, Rogue, Rogue_Hooded.
## Chaque GLB contient le squelette, 76 animations (Idle, Walking_A, Running_A, attaques, mort…) et TOUS les
## accessoires (armes, boucliers, chapeaux, capes) sous des BoneAttachment3D : on n'affiche que ceux voulus.
## Les animations d'arc viennent du pack « Character Animations » (même squelette, chemins de pistes à renommer).
##
## Le modèle est tourné de 180° (les GLB regardent +Z, le jeu avance vers -Z) et mis à l'échelle (≈ 1,8 m).

const DIR := "res://assets/models/characters/"
const ANIM_DIR := DIR + "anim/"
const TARGET_HEIGHT := 1.8

## Animations à jouer en boucle (les clips d'origine sont en lecture unique)
const LOOPED := ["Idle", "Walking_A", "Walking_B", "Walking_C", "Running_A", "Running_B", "Jump_Idle", "Unarmed_Idle",
	"Sit_Chair_Idle", "Sit_Floor_Idle", "Blocking", "2H_Melee_Idle", "Lie_Idle", "Spellcasting", "1H_Ranged_Aiming",
	"2H_Ranged_Aiming", "Ranged_Bow_Idle", "Ranged_Bow_Aiming_Idle", "Walking_Backwards", "Running_Strafe_Left",
	"Running_Strafe_Right", "Cheer"]

static var _looped_done: Dictionary = {}
static var _bow_anims: Dictionary = {}     # nom -> Animation (chemins déjà adaptés)


## Modèles jouables en ligne : identifiant -> nom affiché.
const PLAYER_KINDS := {"Knight": "Chevalier", "Barbarian": "Barbare", "Mage": "Mage", "Rogue": "Voleur", "Rogue_Hooded": "Capuchon"}


## Équipement visible d'un personnage joueur selon l'arme tenue (0 = rien, 1 = mêlée, 2 = arc).
static func player_loadout(kind: String, weapon: int) -> Dictionary:
	var melee := weapon == 1
	match kind:
		"Barbarian":
			return {"right": "1H_Axe" if melee else "", "left": "Barbarian_Round_Shield" if melee else "", "head": true, "cape": false}
		"Mage":
			return {"right": "2H_Staff" if melee else "", "left": "", "head": true, "cape": true}
		"Rogue", "Rogue_Hooded":
			return {"right": "Knife" if melee else "", "left": "Knife_Offhand" if melee else "", "head": false, "cape": true}
	return {"right": "1H_Sword" if melee else "", "left": "Round_Shield" if melee else "", "head": true, "cape": true}


static func available() -> bool:
	return ResourceLoader.exists(DIR + "Knight.glb")


## kind : "Knight" | "Barbarian" | "Mage" | "Rogue" | "Rogue_Hooded"
## look : {"right": String, "left": String, "head": bool, "cape": bool, "height": float}
##   right / left : nom du nœud d'accessoire à montrer dans cette main ("" = rien).
static func create(kind: String, look: Dictionary = {}) -> Node3D:
	var ps := load(DIR + kind + ".glb") as PackedScene
	if ps == null:
		return null
	var model := ps.instantiate() as Node3D
	var wrapper := Node3D.new()
	wrapper.name = "CharacterModel"
	wrapper.add_child(model)
	model.rotation.y = PI
	var sk := model.find_child("Skeleton3D", true, false) as Skeleton3D
	wrapper.set_meta("skeleton", sk)
	# Échelle : hauteur du corps (sans accessoires) -> TARGET_HEIGHT
	var h := _body_height(sk)
	var target: float = look.get("height", TARGET_HEIGHT)
	var s := target / maxf(h, 0.1)
	model.scale = Vector3.ONE * s
	wrapper.set_meta("scale", s)
	set_loadout(wrapper, look)
	var ap := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	wrapper.set_meta("anim", ap)
	if ap != null:
		_prepare_animations(ap)
	return wrapper


static func _body_height(sk: Skeleton3D) -> float:
	var top := 0.0
	for c in sk.get_children():
		if c is MeshInstance3D and not String(c.name).contains("Cape"):
			var a: AABB = (c as MeshInstance3D).get_aabb()
			top = maxf(top, a.position.y + a.size.y)
	return top


## Affiche uniquement les accessoires demandés.
static func set_loadout(wrapper: Node3D, look: Dictionary) -> void:
	var sk: Skeleton3D = wrapper.get_meta("skeleton")
	var right: String = look.get("right", "")
	var left: String = look.get("left", "")
	var head: bool = look.get("head", false)
	var cape: bool = look.get("cape", false)
	for att in sk.get_children():
		if not (att is BoneAttachment3D):
			continue
		var an := String(att.name)
		for it in att.get_children():
			if String(it.name) == "Bow":
				continue     # arc procédural : géré par le joueur
			var vis := false
			match an:
				"handslot_r": vis = String(it.name) == right
				"handslot_l": vis = String(it.name) == left
				"head": vis = head
				"chest": vis = cape
				_: vis = false
			(it as Node3D).visible = vis


static func _prepare_animations(ap: AnimationPlayer) -> void:
	var key := ap.get_animation_list().size()
	if _looped_done.has(key):
		pass
	for nm in LOOPED:
		if ap.has_animation(nm):
			ap.get_animation(nm).loop_mode = Animation.LOOP_LINEAR
	_looped_done[key] = true
	_add_bow_animations(ap)


## Importe les clips d'arc (pack CombatRanged) en adaptant les chemins de pistes au squelette « Rig ».
static func _add_bow_animations(ap: AnimationPlayer) -> void:
	if _bow_anims.is_empty():
		var ps := load(ANIM_DIR + "Rig_Medium_CombatRanged.glb") as PackedScene
		if ps != null:
			var src := ps.instantiate()
			var sap := src.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if sap != null:
				for nm in ["Ranged_Bow_Aiming_Idle", "Ranged_Bow_Draw", "Ranged_Bow_Release", "Ranged_Bow_Idle"]:
					if not sap.has_animation(nm):
						continue
					var a := sap.get_animation(nm).duplicate() as Animation
					for t in a.get_track_count():
						var p := String(a.track_get_path(t))
						a.track_set_path(t, NodePath(p.replace("Rig_Medium/", "Rig/")))
					a.loop_mode = Animation.LOOP_LINEAR if nm in ["Ranged_Bow_Aiming_Idle", "Ranged_Bow_Idle"] else Animation.LOOP_NONE
					_bow_anims[nm] = a
			src.free()
	if _bow_anims.is_empty():
		return
	var lib: AnimationLibrary
	if ap.has_animation_library(""):
		lib = ap.get_animation_library("")
	else:
		lib = AnimationLibrary.new()
		ap.add_animation_library("", lib)
	for nm in _bow_anims:
		if not lib.has_animation(nm):
			lib.add_animation(nm, _bow_anims[nm])


static func anim_player(wrapper: Node3D) -> AnimationPlayer:
	return wrapper.get_meta("anim", null) as AnimationPlayer


## Joue un clip s'il existe et n'est pas déjà en cours. Retourne vrai si le clip existe.
static func play(wrapper: Node3D, anim_name: String, blend: float = 0.2, speed: float = 1.0) -> bool:
	var ap := anim_player(wrapper)
	if ap == null or not ap.has_animation(anim_name):
		return false
	if ap.current_animation != anim_name or not ap.is_playing():
		ap.play(anim_name, blend)
	ap.speed_scale = speed
	return true


# ------------------------------------------------------------------ arc procédural

## Arc en bois courbe + corde, tenu dans la main gauche (nœud à ajouter sous le BoneAttachment « handslot_l »).
static func make_bow() -> Node3D:
	var root := Node3D.new()
	root.name = "Bow"
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.45, 0.28, 0.13)
	wood.roughness = 0.8
	var cord := StandardMaterial3D.new()
	cord.albedo_color = Color(0.9, 0.88, 0.8)
	var n := 14
	var half := 0.62
	var pts: Array[Vector3] = []
	for i in n + 1:
		var t := float(i) / n * 2.0 - 1.0              # -1..1
		pts.append(Vector3(0.0, t * half, -0.16 * (1.0 - t * t)))   # courbure vers l'arrière
	for i in n:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var thick := lerpf(0.035, 0.02, absf(float(i) / n * 2.0 - 1.0))
		bm.size = Vector3(thick, a.distance_to(b) + 0.005, thick)
		seg.mesh = bm
		seg.material_override = wood
		seg.position = (a + b) * 0.5
		seg.rotation.x = atan2(b.z - a.z, b.y - a.y)
		root.add_child(seg)
	var cm := MeshInstance3D.new()
	var cb := BoxMesh.new()
	cb.size = Vector3(0.006, half * 2.0, 0.006)
	cm.mesh = cb
	cm.material_override = cord
	cm.position = Vector3(0, 0, 0.0)
	root.add_child(cm)
	return root
