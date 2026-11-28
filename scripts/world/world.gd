class_name World
extends Node3D
## Assemble le monde : ciel, eau, terrain (Terrain3D), streaming de végétation, sites, joueur, cheval.
## Tout est construit par code : pas de scène .tscn à configurer.

var wg: WorldGen
var terrain = null            # Terrain3D (non typé : GDExtension)
var sky: SkyController
var water: Water
var chunks: ChunkManager
var sites: SiteManager
var player: PlayerController
var rig: CameraRig
var horse: Horse


## progress : Callable(text, fraction). Retourne true si tout s'est bien passé.
func build(progress: Callable) -> bool:
	wg = GameState.worldgen
	GameState.world = self
	name = "World"

	progress.call("Ciel et eau...", 0.02)
	sky = SkyController.new()
	add_child(sky)
	water = Water.new()
	add_child(water)

	# Joueur + caméra créés AVANT le terrain : Terrain3D a besoin d'une caméra pour son LOD/collision.
	var center := wg.site_pos("aldermere")
	var start := Vector3(center.x + 8.0, 0.0, center.y + 6.0)
	start.y = wg.height_at(start.x, start.z) + 1.0
	player = PlayerController.new()
	add_child(player)
	player.global_position = start
	player.set_physics_process(false)    # gelé tant que le terrain n'est pas prêt
	rig = CameraRig.new()
	add_child(rig)
	player.setup_camera(rig)
	rig.global_position = start + Vector3(0, 2, 4)
	rig.yaw = 0.0
	horse = Horse.new()
	add_child(horse)
	var hp := Vector3(center.x + 11.0, 0.0, center.y + 2.0)
	hp.y = wg.height_at(hp.x, hp.z) + 1.0
	horse.global_position = hp
	horse.rotation.y = -0.8
	horse._heading = -0.8
	horse.set_physics_process(false)
	WeatherManager.attach_to_camera(rig.camera)
	await get_tree().process_frame

	var tf := TerrainFactory.new()
	terrain = await tf.build(self, wg, progress)
	if terrain == null:
		return false
	GameState.terrain = terrain
	terrain.set_camera(rig.camera)

	# Précalcule les variantes de maisons utilisées (assemblage + LOD ≈ 0,3-0,6 s chacune) : évite les saccades en jeu
	if VillageKit.available():
		progress.call("Préparation des villages...", 0.97)
		await get_tree().process_frame
		var used := {}
		for sid in wg.house_plans:
			for hp2 in wg.house_plans[sid]:
				used[int(hp2["variant"])] = true
		for vidx in used.keys():
			VillageKit.house_variant(vidx)
			await get_tree().process_frame

	chunks = ChunkManager.new()
	chunks.wg = wg
	add_child(chunks)
	sites = SiteManager.new()
	sites.wg = wg
	add_child(sites)
	sites.ensure_loaded("aldermere")

	# Attente : végétation proche, village de départ, collision du terrain
	var frames := 0
	var t0 := Time.get_ticks_msec()
	while true:
		await get_tree().process_frame
		frames += 1
		var veg_ok := chunks.is_loaded_around(start, 260.0)
		var site_ok := sites.is_site_ready("aldermere")
		var ground_ok := _ground_hit(start)
		var frac := 0.95 + 0.05 * float(int(veg_ok) + int(site_ok) + int(ground_ok)) / 3.0
		progress.call("Chargement de la végétation et du village...", frac)
		if (veg_ok and site_ok and ground_ok and frames > 30) or Time.get_ticks_msec() - t0 > 45000:
			break

	player.teleport_to(Vector3(start.x, wg.height_at(start.x, start.z) + 0.3, start.z))
	horse.teleport_to(Vector3(hp.x, wg.height_at(hp.x, hp.z) + 0.3, hp.z))
	player.set_physics_process(true)
	horse.set_physics_process(true)
	return true


func _ground_hit(pos: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 60, 0), pos + Vector3(0, -60, 0), 1)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()
