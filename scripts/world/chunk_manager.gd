class_name ChunkManager
extends Node3D
## Streaming asynchrone de la végétation autour du joueur.
##
## - Grille "végétation" : chunks de 128 m (arbres + rochers, MultiMesh, 2 LOD par visibility_range).
## - Grille "herbe"     : cellules de 32 m, uniquement près du joueur.
## - Le calcul des transformations se fait dans des threads (WorkerThreadPool, VegBuilder, thread-safe) ;
##   le thread principal ne fait que créer les MultiMesh (quelques ms par chunk, max 2 par frame).
## - Collisions des arbres : pool de StaticBody3D déplacés autour du joueur (pas un collider par arbre).
##
## Le terrain lui-même (Terrain3D) gère son propre streaming/LOD (clipmap + régions).

const VEG_CHUNK := VegBuilder.CHUNK
const GRASS_CELL := VegBuilder.GRASS_CELL
const MAX_JOBS := 4
const APPLY_PER_FRAME := 2
const TREE_POOL := 64
const TREE_COLLIDER_RADIUS := 26.0

class Job extends RefCounted:
	var kind := ""
	var cell := Vector2i.ZERO
	var task_id := -1
	var data: Dictionary = {}

var wg: WorldGen
var veg_chunks: Dictionary = {}      # Vector2i -> Node3D
var grass_cells: Dictionary = {}     # Vector2i -> Node3D
var tree_positions: Dictionary = {}  # Vector2i -> PackedVector3Array

var _jobs: Array[Job] = []
var _pending_veg: Dictionary = {}
var _pending_grass: Dictionary = {}
var _want_queue: Array = []          # [{"kind","cell","d"}] triés par distance
var _timer := 0.0
var _tree_timer := 0.0
var _tree_bodies: Array[StaticBody3D] = []
var _focus_pos := Vector3.ZERO

# Réglages (mis à jour depuis GameSettings)
var veg_radius := 700.0
var grass_radius := 110.0


func _ready() -> void:
	name = "ChunkManager"
	VegBuilder.use_nature = NatureLib.available()
	_build_tree_pool()
	EventBus.settings_changed.connect(_on_settings)
	_on_settings()


var _built_lod := -1.0
var _built_density := -1.0
var _built_flowers := true


func _on_settings() -> void:
	VegBuilder.density_scale = GameSettings.tree_density
	VegBuilder.flowers_enabled = GameSettings.flowers
	# Si le préréglage change la densité / les distances de détail, on régénère la végétation déjà chargée
	if _built_lod >= 0.0 and (absf(_built_lod - GameSettings.lod_scale) > 0.01 or absf(_built_density - GameSettings.tree_density) > 0.01 or _built_flowers != GameSettings.flowers):
		for cell in veg_chunks.keys():
			veg_chunks[cell].queue_free()
		veg_chunks.clear()
		tree_positions.clear()
	_built_lod = GameSettings.lod_scale
	_built_density = GameSettings.tree_density
	_built_flowers = GameSettings.flowers
	veg_radius = 700.0 * GameSettings.view_distance
	grass_radius = 120.0 * clampf(GameSettings.view_distance, 0.5, 1.3)
	match GameSettings.quality:
		GameSettings.Quality.LOW:
			VegBuilder.grass_step = 1.15
		GameSettings.Quality.MEDIUM:
			VegBuilder.grass_step = 0.85
		GameSettings.Quality.HIGH:
			VegBuilder.grass_step = 0.62
		_:
			VegBuilder.grass_step = 0.5


func _process(delta: float) -> void:
	if GameState.player != null and is_instance_valid(GameState.player):
		_focus_pos = GameState.player.global_position
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.3
		_refresh_wanted()
	_tree_timer -= delta
	if _tree_timer <= 0.0:
		_tree_timer = 0.35
		_update_tree_colliders()
	_pump_jobs()


# ------------------------------------------------------------------ sélection des cellules

func _refresh_wanted() -> void:
	_want_queue.clear()
	_collect(VEG_CHUNK, veg_radius, "veg", veg_chunks, _pending_veg)
	_collect(GRASS_CELL, grass_radius, "grass", grass_cells, _pending_grass)
	_want_queue.sort_custom(func(a, b): return a.d < b.d)


func _collect(size: float, radius: float, kind: String, loaded: Dictionary, pending: Dictionary) -> void:
	var half := size * 0.5
	var max_cells := int(WorldGen.WORLD_SIZE / size)
	var c0 := Vector2i(int(floor((_focus_pos.x - WorldGen.WORLD_MIN) / size)), int(floor((_focus_pos.z - WorldGen.WORLD_MIN) / size)))
	var span := int(ceil(radius / size)) + 1
	for dz in range(-span, span + 1):
		for dx in range(-span, span + 1):
			var cell := c0 + Vector2i(dx, dz)
			if cell.x < 0 or cell.y < 0 or cell.x >= max_cells or cell.y >= max_cells:
				continue
			var center := Vector2(WorldGen.WORLD_MIN + (cell.x + 0.5) * size, WorldGen.WORLD_MIN + (cell.y + 0.5) * size)
			var d := center.distance_to(Vector2(_focus_pos.x, _focus_pos.z))
			if d < radius + half and not loaded.has(cell) and not pending.has(cell):
				_want_queue.append({"kind": kind, "cell": cell, "d": d})
	# Déchargement avec hystérésis
	for cell in loaded.keys():
		var center2 := Vector2(WorldGen.WORLD_MIN + (cell.x + 0.5) * size, WorldGen.WORLD_MIN + (cell.y + 0.5) * size)
		if center2.distance_to(Vector2(_focus_pos.x, _focus_pos.z)) > radius + half + size * 0.8:
			loaded[cell].queue_free()
			loaded.erase(cell)
			if kind == "veg":
				tree_positions.erase(cell)


# ------------------------------------------------------------------ jobs (threads)

func _pump_jobs() -> void:
	# 1) Récupère les jobs terminés (max APPLY_PER_FRAME par frame)
	var applied := 0
	for job in _jobs.duplicate():
		if applied >= APPLY_PER_FRAME:
			break
		if WorkerThreadPool.is_task_completed(job.task_id):
			WorkerThreadPool.wait_for_task_completion(job.task_id)
			_jobs.erase(job)
			if job.kind == "veg":
				_pending_veg.erase(job.cell)
				_apply_veg(job)
			else:
				_pending_grass.erase(job.cell)
				_apply_grass(job)
			applied += 1
	# 2) Lance de nouveaux jobs
	while _jobs.size() < MAX_JOBS and not _want_queue.is_empty():
		var want: Dictionary = _want_queue.pop_front()
		var job := Job.new()
		job.kind = want.kind
		job.cell = want.cell
		if job.kind == "veg":
			_pending_veg[job.cell] = true
			job.task_id = WorkerThreadPool.add_task(_run_veg.bind(job), false, "veg_chunk")
		else:
			_pending_grass[job.cell] = true
			job.task_id = WorkerThreadPool.add_task(_run_grass.bind(job), false, "grass_cell")
		_jobs.append(job)


func _run_veg(job: Job) -> void:
	job.data = VegBuilder.build_veg(wg, job.cell)


func _run_grass(job: Job) -> void:
	job.data = VegBuilder.build_grass(wg, job.cell)


# ------------------------------------------------------------------ application (thread principal)

func _apply_veg(job: Job) -> void:
	# Le joueur a pu s'éloigner pendant le calcul : on ignore si la cellule est trop loin
	var root := Node3D.new()
	root.name = "Veg_%d_%d" % [job.cell.x, job.cell.y]
	add_child(root)
	veg_chunks[job.cell] = root
	tree_positions[job.cell] = job.data.positions
	var d := job.data
	if d.has("groups"):
		_apply_veg_nature(root, d)
		return
	_add_mmi(root, ProcMeshes.tree_mesh("pine", 0), d.pine, 0.0, 0.0, 240.0, 25.0, true)
	_add_mmi(root, ProcMeshes.tree_mesh("pine", 1), d.pine, 215.0, 25.0, 900.0, 40.0, false)
	_add_mmi(root, ProcMeshes.tree_mesh("oak", 0), d.oak, 0.0, 0.0, 240.0, 25.0, true)
	_add_mmi(root, ProcMeshes.tree_mesh("oak", 1), d.oak, 215.0, 25.0, 900.0, 40.0, false)
	_add_mmi(root, ProcMeshes.rock_mesh(), d.rock, 0.0, 0.0, 450.0, 40.0, false)


## Distance d'affichage (début, fin, ombres) selon le type : arbres détaillés de près, petits objets seulement proches.
const NATURE_RANGE := {
	"pine": [240.0, true], "oak": [240.0, true], "birch": [240.0, true], "dead": [200.0, true],
	"rock": [450.0, false], "bush": [130.0, false], "flower": [75.0, false],
}


func _apply_veg_nature(root: Node3D, d: Dictionary) -> void:
	var groups: Dictionary = d.groups
	var lod: float = GameSettings.lod_scale      # distances de détail réduites sur les petites configs
	for key in groups.keys():
		var parts: PackedStringArray = String(key).rsplit("_", true, 1)
		var kind := parts[0]
		var mesh := NatureLib.variant_mesh(kind, int(parts[1]))
		if mesh == null:
			continue
		var rng_info: Array = NATURE_RANGE[kind]
		var vend: float = float(rng_info[0]) * lod
		_add_mmi(root, mesh, groups[key], 0.0, 0.0, vend, vend * 0.1, rng_info[1])
	# Silhouettes simplifiées pour les arbres lointains (prennent le relais quand le détail disparaît)
	var pbegin := 215.0 * lod
	_add_mmi(root, NatureLib.proxy_mesh("pine"), d.far_pine, pbegin, 25.0 * lod, 900.0, 40.0, false)
	_add_mmi(root, NatureLib.proxy_mesh("oak"), d.far_oak, pbegin, 25.0 * lod, 900.0, 40.0, false)


func _apply_grass(job: Job) -> void:
	var root := Node3D.new()
	root.name = "Grass_%d_%d" % [job.cell.x, job.cell.y]
	add_child(root)
	grass_cells[job.cell] = root
	var blades := 3 if GameSettings.quality == GameSettings.Quality.LOW else (4 if GameSettings.quality == GameSettings.Quality.MEDIUM else 6)
	var mesh := ProcMeshes.grass_mesh(blades)
	var reach := maxf(grass_radius - 5.0, 30.0)
	var near := minf(55.0, reach)
	# Touffes denses seulement près du joueur ; au-delà, 1 touffe sur 3 (plus grosse)
	_add_mmi(root, mesh, job.data.grass, 0.0, 0.0, near, 10.0, false)
	_add_mmi(root, mesh, job.data.grass_far, 0.0, 0.0, reach, 15.0, false)


func _add_mmi(parent: Node3D, mesh: Mesh, buf: PackedFloat32Array, vis_begin: float, begin_margin: float,
		vis_end: float, end_margin: float, shadows: bool) -> void:
	if buf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = buf.size() / 12
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_begin = vis_begin
	mmi.visibility_range_begin_margin = begin_margin
	mmi.visibility_range_end = vis_end
	mmi.visibility_range_end_margin = end_margin
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


# ------------------------------------------------------------------ collisions des arbres

func _build_tree_pool() -> void:
	var shape := CylinderShape3D.new()
	shape.radius = 0.38
	shape.height = 7.0
	for i in TREE_POOL:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		add_child(body)
		body.top_level = true
		body.global_position = Vector3(0, -5000, 0)
		_tree_bodies.append(body)


func _update_tree_colliders() -> void:
	var c := Vector2i(int(floor((_focus_pos.x - WorldGen.WORLD_MIN) / VEG_CHUNK)), int(floor((_focus_pos.z - WorldGen.WORLD_MIN) / VEG_CHUNK)))
	var used := 0
	var r2 := TREE_COLLIDER_RADIUS * TREE_COLLIDER_RADIUS
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var arr: PackedVector3Array = tree_positions.get(c + Vector2i(dx, dz), PackedVector3Array())
			for t in arr:
				if used >= TREE_POOL:
					break
				var ddx := t.x - _focus_pos.x
				var ddz := t.z - _focus_pos.z
				if ddx * ddx + ddz * ddz < r2:
					_tree_bodies[used].global_position = Vector3(t.x, t.y + 3.5, t.z)
					used += 1
	for i in range(used, TREE_POOL):
		if _tree_bodies[i].global_position.y > -4000.0:
			_tree_bodies[i].global_position = Vector3(0, -5000, 0)


# ------------------------------------------------------------------ utilitaires

## Vrai quand toutes les cellules de végétation dans `radius` autour de `pos` sont chargées.
func is_loaded_around(pos: Vector3, radius: float) -> bool:
	_focus_pos = pos
	_refresh_wanted()
	for w in _want_queue:
		if w.kind == "veg" and w.d < radius:
			return false
	for job in _jobs:
		if job.kind == "veg":
			return false
	return true


func stats() -> Dictionary:
	return {"veg": veg_chunks.size(), "grass": grass_cells.size(), "jobs": _jobs.size(), "queued": _want_queue.size()}
