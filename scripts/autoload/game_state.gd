extends Node
## État global de la partie : références vers le joueur/cheval/monde, drapeaux, PNJ morts.
## Le terrain (Terrain3D) est volontairement NON typé : l'addon est une GDExtension,
## donc le projet reste analysable même si l'addon n'est pas encore installé.

var world_seed: int = 20260
var worldgen: WorldGen = null
var player: Node3D = null
var horse: Node3D = null
var world: Node3D = null
var terrain = null
var in_game := false
var flags: Dictionary = {}
var dead_npcs: Dictionary = {}
var playtime := 0.0

var _ui_blockers := 0


func new_game(new_seed: int = 20260) -> void:
	world_seed = new_seed
	worldgen = WorldGen.new(new_seed)
	flags.clear()
	dead_npcs.clear()
	playtime = 0.0
	_ui_blockers = 0
	Inventory.reset_to_start()
	QuestManager.reset()


func _process(delta: float) -> void:
	if in_game:
		playtime += delta


## --- Blocage d'entrées quand une UI est ouverte ---
func push_ui() -> void:
	_ui_blockers += 1
	if _ui_blockers == 1:
		EventBus.ui_state_changed.emit(true)


func pop_ui() -> void:
	_ui_blockers = maxi(0, _ui_blockers - 1)
	if _ui_blockers == 0:
		EventBus.ui_state_changed.emit(false)


func is_ui_open() -> bool:
	return _ui_blockers > 0


func height_at(x: float, z: float) -> float:
	if worldgen == null:
		return 0.0
	return worldgen.height_at(x, z)


func set_flag(key: String, value: Variant = true) -> void:
	flags[key] = value


func get_flag(key: String, default: Variant = false) -> Variant:
	return flags.get(key, default)
