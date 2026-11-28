class_name TerrainFactory
extends RefCounted
## Construit le terrain Terrain3D ENTIÈREMENT PAR CODE (aucun .tres à créer) :
##  1. instancie le nœud Terrain3D (GDExtension) et configure matériau / textures,
##  2. génère la heightmap 2304x2304 en multi-thread à partir de WorldGen.height_at,
##  3. l'importe (9x9 régions de 256 m), peint chemins et berges,
##  4. met le résultat en cache dans user:// pour accélérer les lancements suivants.
##
## Le code est tolérant aux différences d'API entre Terrain3D 1.0.x et 1.1.x
## (auto_shader / auto_shader_enabled, set_texture / set_texture_asset).
## Le terrain est volontairement non typé (GDExtension).

const CACHE_VERSION := 2
const ROWS_PER_TASK := 24

var _wg: WorldGen
var _mutex := Mutex.new()
var _blocks: Array = []
var _done := 0


static func is_available() -> bool:
	return ClassDB.class_exists("Terrain3D")


## progress : Callable(text: String, fraction: float)
func build(host: Node3D, wg: WorldGen, progress: Callable):
	_wg = wg
	if not is_available():
		push_error("Addon Terrain3D introuvable. Copie addons/terrain_3d dans le projet (voir README).")
		return null

	var t = ClassDB.instantiate("Terrain3D")
	t.name = "Terrain3D"
	host.add_child(t)
	await host.get_tree().process_frame

	var cache_dir := "user://terrain_cache_s%d_v%d" % [wg.seed_value, CACHE_VERSION]
	var loaded := false
	if FileAccess.file_exists(cache_dir + "/cache_ok.txt"):
		progress.call("Chargement du terrain (cache)...", 0.1)
		t.set("data_directory", cache_dir)   # charge les régions sauvegardées
		await host.get_tree().process_frame
		loaded = t.data.get_region_count() > 0

	# Matériau + textures (toujours reconstruits : ce ne sont pas des données de région)
	_setup_material(t)
	var tex_builder := TerrainTextures.new()   # référence gardée : le coroutine peut durer plusieurs frames
	var textures: Array = await tex_builder.build_all(host, progress)
	_setup_textures(t, textures)

	if not loaded:
		await _generate(host, t, progress)
		await _paint(host, t, progress)
		DirAccess.make_dir_recursive_absolute(cache_dir)
		t.set("data_directory", cache_dir)    # dossier vide -> garde les données courantes
		t.data.save_directory(cache_dir)
		var f := FileAccess.open(cache_dir + "/cache_ok.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("ok")
			f.close()

	# Collision autour de la caméra (mode dynamique par défaut)
	# Rayon de collision plus petit sur les petites configs (moins de physique à mettre à jour)
	t.set("collision_radius", [40, 64, 96, 128][clampi(GameSettings.quality, 0, 3)])
	# Maillage du terrain moins dense sur les petites configs (moins de triangles par image)
	if "mesh_size" in t:
		t.set("mesh_size", [32, 40, 48, 64][clampi(GameSettings.quality, 0, 3)])
	progress.call("Terrain prêt", 0.95)
	return t


# ------------------------------------------------------------------ matériau / textures

func _setup_material(t) -> void:
	var m = t.material
	if m == null:
		return
	m.world_background = 0   # NONE : pas de terrain "infini" hors régions
	if "auto_shader" in m:
		m.auto_shader = true
	elif "auto_shader_enabled" in m:
		m.auto_shader_enabled = true
	# ATTENTION (Terrain3D) : dans l'auto-shader le poids de la texture « overlay » vaut 1 sur le PLAT
	# et diminue sur les pentes. Donc overlay = herbe (plat), base = roche (pentes).
	m.set_shader_param("auto_base_texture", 1)       # roche sur les pentes
	m.set_shader_param("auto_overlay_texture", 0)    # herbe sur le plat
	m.set_shader_param("auto_slope", 4.0)
	# Anti-répétition des textures : variation de teinte à grande échelle + texture double échelle au loin
	if "macro_variation_enabled" in m:
		m.macro_variation_enabled = true
	m.set_shader_param("macro_variation1", Color(0.82, 0.95, 0.72))
	m.set_shader_param("macro_variation2", Color(1.12, 1.05, 0.86))
	if "dual_scaling_enabled" in m:
		m.dual_scaling_enabled = true
	m.set_shader_param("dual_scale_texture", 0)       # l'herbe est celle qui se répète le plus
	m.set_shader_param("dual_scale_reduction", 0.3)
	m.set_shader_param("blend_sharpness", 0.8)


func _setup_textures(t, textures: Array) -> void:
	if t.assets == null:
		t.assets = ClassDB.instantiate("Terrain3DAssets")
	for i in textures.size():
		if t.assets.has_method("set_texture_asset"):
			t.assets.set_texture_asset(i, textures[i])   # Terrain3D 1.1+
		else:
			t.assets.set_texture(i, textures[i])          # Terrain3D 1.0.x


# ------------------------------------------------------------------ heightmap

func _generate(host: Node3D, t, progress: Callable) -> void:
	var n := WorldGen.WORLD_SIZE
	var task_count := n / ROWS_PER_TASK
	_blocks.clear()
	_blocks.resize(task_count)
	_done = 0
	var gid := WorkerThreadPool.add_group_task(_height_task, task_count, -1, true, "Heightmap")
	while not WorkerThreadPool.is_group_task_completed(gid):
		progress.call("Génération du relief...", 0.05 + 0.5 * float(_done) / float(task_count))
		await host.get_tree().process_frame
	WorkerThreadPool.wait_for_group_task_completion(gid)

	var all := PackedFloat32Array()
	for block in _blocks:
		all.append_array(block)
	_blocks.clear()
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RF, all.to_byte_array())
	progress.call("Import du terrain...", 0.7)
	await host.get_tree().process_frame
	# Le monde commence à (-1024, -1024) : aligné sur la grille de régions de 256 m.
	t.data.import_images([img, null, null], Vector3(WorldGen.WORLD_MIN, 0.0, WorldGen.WORLD_MIN), 0.0, 1.0)


func _height_task(index: int) -> void:
	var n := WorldGen.WORLD_SIZE
	var out := PackedFloat32Array()
	out.resize(ROWS_PER_TASK * n)
	var i := 0
	var z0 := index * ROWS_PER_TASK
	for row in ROWS_PER_TASK:
		var wz := WorldGen.WORLD_MIN + float(z0 + row)
		for col in n:
			out[i] = _wg.height_at(WorldGen.WORLD_MIN + float(col), wz)
			i += 1
	_mutex.lock()
	_blocks[index] = out
	_done += 1
	_mutex.unlock()


# ------------------------------------------------------------------ peinture (chemins, berges)

func _paint(host: Node3D, t, progress: Callable) -> void:
	progress.call("Peinture des chemins et des berges...", 0.8)
	var data = t.data
	var calls := 0

	# Berges / lit de rivière (texture 3) là où le terrain est près du niveau de l'eau
	for z in range(int(WorldGen.WORLD_MIN), int(WorldGen.WORLD_MAX), 2):
		var cx := WorldGen.river_x(float(z))
		for off in range(-16, 17, 2):
			var x := cx + float(off)
			if _wg.height_at(x, float(z)) < WorldGen.WATER_LEVEL + 1.2:
				var pos := Vector3(x, 0.0, float(z))
				data.set_control_base_id(pos, 3)
				data.set_control_auto(pos, false)
		calls += 1
		if calls % 400 == 0:
			await host.get_tree().process_frame

	# Routes (texture 2), largeur ~5 m
	for poly in _wg.roads:
		for p in poly:
			for ox in range(-2, 3):
				for oz in range(-2, 3):
					var pos2 := Vector3(p.x + ox, 0.0, p.y + oz)
					data.set_control_base_id(pos2, 2)
					data.set_control_auto(pos2, false)
		await host.get_tree().process_frame

	data.update_maps(3, true, false)   # 3 = tous les types de cartes
