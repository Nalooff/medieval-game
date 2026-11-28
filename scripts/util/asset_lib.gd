class_name AssetLib
extends RefCounted
## Cherche des modèles 3D (glb/gltf/tscn) déposés dans assets/models/... et les expose comme PackedScene.
## Permet de remplacer les placeholders procéduraux sans toucher au code :
##   assets/models/buildings/house_*.glb   -> maisons de village
##   assets/models/buildings/castle.glb    -> château (remplace le château procédural)
##   assets/models/buildings/ruin_*.glb    -> ruines
##   assets/models/vegetation/tree_*.glb   -> (voir README : à brancher dans ProcMeshes.tree_mesh)
##   assets/models/characters/npc_*.glb    -> modèles des PNJ
##   assets/models/characters/player.glb   -> modèle du joueur
##   assets/models/horse/horse.glb         -> modèle du cheval

static var _cache: Dictionary = {}


static func list_scenes(dir_path: String, prefix: String) -> Array[PackedScene]:
	var key := dir_path + "|" + prefix
	if _cache.has(key):
		return _cache[key]
	var out: Array[PackedScene] = []
	var files := DirAccess.get_files_at(dir_path)
	files.sort()
	for f in files:
		var fname := f.trim_suffix(".import").trim_suffix(".remap")
		var lower := fname.to_lower()
		if not lower.begins_with(prefix.to_lower()):
			continue
		if not (lower.ends_with(".glb") or lower.ends_with(".gltf") or lower.ends_with(".tscn") or lower.ends_with(".scn")):
			continue
		var res := load(dir_path.path_join(fname))
		if res is PackedScene and not out.has(res):
			out.append(res)
	_cache[key] = out
	return out


static func find_scene(path: String) -> PackedScene:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is PackedScene:
			return res
	return null


## Ajoute un StaticBody3D avec une boîte englobant tous les MeshInstance3D du modèle.
static func add_auto_collider(root: Node3D) -> void:
	var aabb := AABB()
	var first := true
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var local_aabb := _aabb_in(root, mi)
		if first:
			aabb = local_aabb
			first = false
		else:
			aabb = aabb.merge(local_aabb)
	if first:
		return
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = aabb.size
	cs.shape = shape
	cs.position = aabb.get_center()
	body.add_child(cs)
	root.add_child(body)


static func _aabb_in(root: Node3D, mi: MeshInstance3D) -> AABB:
	var xf := Transform3D.IDENTITY
	var n: Node = mi
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf * mi.get_aabb()
