class_name QuestPickup
extends Node3D
## Objet de quête à ramasser dans le monde (tonneau, sac de grain, minerai, fleur de lune, registre...).
## Visible et interactif seulement quand la quête correspondante est active (et la nuit pour la fleur de lune).
## Ramassé une seule fois (flag « qp_<id> », sauvegardé). Défini par QuestDB.PICKUP_DEFS.

var pid := ""
var item := ""
var item_name := ""
var quest := ""
var model := ""
var night_only := false
var _check := 0.0
var _shown := false
var _visual: Node3D
var _glow: OmniLight3D


func setup(def: Dictionary) -> void:
	pid = String(def["pid"])
	item = String(def["item"])
	item_name = String(def["name"])
	quest = String(def["quest"])
	model = String(def["model"])
	night_only = bool(def.get("night", false))


func _ready() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	_build()
	_refresh(true)


func _available() -> bool:
	if bool(GameState.flags.get("qp_" + pid, false)):
		return false
	if QuestManager.status(quest) != "active":
		return false
	return not night_only or WorldClock.is_night()


func _process(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = 0.7
		_refresh(false)


func _refresh(force: bool) -> void:
	var on := _available()
	if on == _shown and not force:
		return
	_shown = on
	_visual.visible = on
	if _glow != null:
		_glow.visible = on
	if on:
		if not is_in_group("interactable"):
			add_to_group("interactable")
	else:
		remove_from_group("interactable")


func can_interact(_player: Node) -> bool:
	return _shown


func get_prompt() -> String:
	return "Ramasser : %s" % item_name


func interact(_player: Node) -> void:
	if not _shown:
		return
	GameState.flags["qp_" + pid] = true
	Inventory.add(item, 1)
	AudioManager.play("pickup")
	EventBus.notify.emit("Vous ramassez : %s" % item_name, 2.5)
	_refresh(true)


# ------------------------------------------------------------------ apparence

func _build() -> void:
	match model:
		"barrel":
			var wd := ProcBuildings.mat(Color(0.42, 0.27, 0.15))
			ProcBuildings._cyl(_visual, 0.36, 0.36, 0.9, Vector3(0, 0.45, 0), wd, 14)
			for by in [0.18, 0.7]:
				ProcBuildings._cyl(_visual, 0.375, 0.375, 0.06, Vector3(0, by, 0), ProcBuildings.mat(Color(0.14, 0.14, 0.15)), 14)
		"sack":
			var sm := SphereMesh.new()
			sm.radius = 0.32
			sm.height = 0.7
			var mi := ProcBuildings._mesh(_visual, sm, Vector3(0, 0.3, 0), ProcBuildings.mat(Color(0.82, 0.72, 0.48), 1.0))
			mi.scale = Vector3(1.0, 1.0, 0.85)
			ProcBuildings._cyl(_visual, 0.07, 0.12, 0.16, Vector3(0, 0.66, 0), ProcBuildings.mat(Color(0.7, 0.6, 0.38)), 8)
		"ore":
			var rock := ProcBuildings.mat(Color(0.28, 0.26, 0.27), 0.95)
			var rust := ProcBuildings.mat(Color(0.65, 0.3, 0.12), 0.8)
			ProcBuildings._box(_visual, Vector3(0.5, 0.36, 0.42), Vector3(0, 0.18, 0), rock, Vector3(0.1, 0.5, 0.05))
			ProcBuildings._box(_visual, Vector3(0.3, 0.26, 0.3), Vector3(0.22, 0.12, 0.18), rock, Vector3(0.2, 1.1, 0.1))
			ProcBuildings._box(_visual, Vector3(0.12, 0.1, 0.12), Vector3(-0.05, 0.38, 0.05), rust, Vector3(0.3, 0.4, 0.2))
		"flower":
			var green := ProcBuildings.mat(Color(0.2, 0.45, 0.2))
			ProcBuildings._cyl(_visual, 0.015, 0.02, 0.4, Vector3(0, 0.2, 0), green, 5)
			var petal := StandardMaterial3D.new()
			petal.albedo_color = Color(0.7, 0.9, 1.0)
			petal.emission_enabled = true
			petal.emission = Color(0.5, 0.8, 1.0)
			petal.emission_energy_multiplier = 2.0
			for i in 6:
				var a := float(i) / 6.0 * TAU
				ProcBuildings._box(_visual, Vector3(0.05, 0.015, 0.16), Vector3(cos(a) * 0.08, 0.42, sin(a) * 0.08), petal, Vector3(0.0, -a + PI / 2.0, 0.4))
			_glow = OmniLight3D.new()
			_glow.position = Vector3(0, 0.5, 0)
			_glow.light_color = Color(0.5, 0.8, 1.0)
			_glow.light_energy = 0.9
			_glow.omni_range = 4.0
			_glow.shadow_enabled = false
			add_child(_glow)
		"book":
			var cover := ProcBuildings.mat(Color(0.4, 0.08, 0.08))
			ProcBuildings._box(_visual, Vector3(0.36, 0.07, 0.26), Vector3(0, 0.04, 0), cover)
			ProcBuildings._box(_visual, Vector3(0.33, 0.045, 0.23), Vector3(0.01, 0.045, 0), ProcBuildings.mat(Color(0.9, 0.86, 0.72)))
			_glow = OmniLight3D.new()
			_glow.position = Vector3(0, 0.5, 0)
			_glow.light_color = Color(1.0, 0.85, 0.5)
			_glow.light_energy = 0.7
			_glow.omni_range = 3.0
			_glow.shadow_enabled = false
			add_child(_glow)
