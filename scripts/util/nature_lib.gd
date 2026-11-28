class_name NatureLib
extends RefCounted
## Végétation Quaternius "Ultimate Stylized Nature" (CC0) : arbres, rochers, buissons, fleurs.
## Charge les .fbx de assets/models/vegetation/, applique les matériaux (les FBX n'ont pas de textures
## embarquées : on les assigne par nom de matériau) et fournit des meshes partagés pour les MultiMesh.
## Si les modèles sont absents, available() est faux et le jeu retombe sur les meshes procéduraux.

const DIR := "res://assets/models/vegetation/"
const TEX := DIR + "textures/"

## Variantes utilisées par type (peu de variantes = peu de MultiMesh par chunk).
const KINDS := {
	"pine": ["PineTree_1", "PineTree_2", "PineTree_5"],
	"oak": ["MapleTree_1", "MapleTree_2", "MapleTree_5"],
	"birch": ["BirchTree_4", "BirchTree_5"],
	"dead": ["DeadTree_6", "DeadTree_9"],
	"rock": ["Rock_1", "Rock_3", "Rock_5"],
	"bush": ["Bush", "Bush_Large", "Bush_Small_Flowers"],
	"flower": ["Flower_1_Clump", "Flower_3_Clump"],
}
## Facteur d'échelle de base (les modèles Quaternius sont petits : 3 à 7 m de haut).
const BASE_SCALE := {"pine": 2.1, "oak": 1.7, "birch": 1.9, "dead": 1.6, "rock": 1.3, "bush": 1.3, "flower": 1.1}

## Teinte des cartes de feuilles (multipliée sur la texture) par matériau.
const LEAF_TINT := {
	"PineTree_Leaves": Color(0.55, 0.66, 0.42),
	"NormalTree_Leaves": Color(0.26, 0.44, 0.10),
	"MapleTree_Leaves": Color(0.28, 0.46, 0.11),
	"BirchTree_Leaves": Color(0.46, 0.60, 0.16),
	"Bush_Leaves": Color(0.22, 0.40, 0.11),
}
## Texture de feuille (les versions N&B sont teintées en vert naturel au lieu du vert fluo d'origine).
const LEAF_TEX := {
	"PineTree_Leaves": "PineTree_Leaves",
	"NormalTree_Leaves": "Leaves_BW",
	"MapleTree_Leaves": "MapleTree_Leaves_BW",
	"BirchTree_Leaves": "Leaves_BW",
	"Bush_Leaves": "Leaves_BW",
}

static var _meshes: Dictionary = {}
static var _mats: Dictionary = {}


static func available() -> bool:
	return ResourceLoader.exists(DIR + "PineTree_1.fbx")


static func variant_count(kind: String) -> int:
	return (KINDS[kind] as Array).size()


static func base_scale(kind: String) -> float:
	return BASE_SCALE[kind]


## Mesh (avec matériaux) d'une variante : kind = "pine" | "oak" | ... ; index modulo le nombre de variantes.
static func variant_mesh(kind: String, index: int) -> Mesh:
	var names: Array = KINDS[kind]
	return model_mesh(names[index % names.size()])


static func model_mesh(model: String) -> Mesh:
	if _meshes.has(model):
		return _meshes[model]
	var mesh: Mesh = null
	var ps := load(DIR + model + ".fbx") as PackedScene
	if ps != null:
		var root := ps.instantiate()
		var mi := root.find_children("*", "MeshInstance3D", true, false)
		if not mi.is_empty():
			mesh = (mi[0] as MeshInstance3D).mesh
			for s in mesh.get_surface_count():
				var src := mesh.surface_get_material(s)
				var mname := src.resource_name if src != null else ""
				mesh.surface_set_material(s, _material_for(mname))
		root.free()
	_meshes[model] = mesh
	return mesh


static func _tex(name: String) -> Texture2D:
	var p := TEX + name + ".png"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null


static func _material_for(mname: String) -> Material:
	if _mats.has(mname):
		return _mats[mname]
	var m: Material
	if LEAF_TEX.has(mname):
		var sm := ShaderMaterial.new()
		sm.shader = load("res://shaders/leaves.gdshader")
		sm.set_shader_parameter("albedo_tex", _tex(LEAF_TEX[mname]))
		sm.set_shader_parameter("tint", LEAF_TINT[mname])
		if mname == "Bush_Leaves":
			sm.set_shader_parameter("sway_height", 1.2)
			sm.set_shader_parameter("sway_amount", 0.35)
		m = sm
	elif mname.ends_with("_Bark"):
		var sb := StandardMaterial3D.new()
		sb.albedo_texture = _tex(mname)
		var nrm := _tex(mname + "_Normal")
		if nrm != null:
			sb.normal_enabled = true
			sb.normal_texture = nrm
		sb.roughness = 0.95
		sb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m = sb
	elif mname == "Flowers":
		var sf := StandardMaterial3D.new()
		sf.albedo_texture = _tex("Flowers")
		sf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		sf.alpha_scissor_threshold = 0.5
		sf.cull_mode = BaseMaterial3D.CULL_DISABLED
		sf.roughness = 0.9
		m = sf
	else:   # Rock (et inconnus)
		var sr := StandardMaterial3D.new()
		sr.albedo_texture = _tex("Rocks")
		sr.albedo_color = Color(0.85, 0.85, 0.82)
		sr.roughness = 0.96
		m = sr
	m.resource_name = mname
	_mats[mname] = m
	return m


# ------------------------------------------------------------------ proxys lointains (LOD)

## Silhouette à très peu de polygones pour les arbres lointains. kind : "pine" | "oak".
## Dimensions moyennes des variantes Quaternius (avant mise à l'échelle par instance).
static func proxy_mesh(kind: String) -> ArrayMesh:
	var key := "proxy_" + kind
	if _meshes.has(key):
		return _meshes[key]
	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk_col := Color(0.30, 0.20, 0.13)
	var leaf_a: Color
	var leaf_b: Color
	if kind == "pine":
		trunk.append_from(_cyl(0.10, 0.18, 2.0, 5), 0, Transform3D(Basis(), Vector3(0, 1.0, 0)))
		leaves.append_from(_cyl(0.0, 1.7, 4.8, 7), 0, Transform3D(Basis(), Vector3(0, 3.0, 0)))
		leaf_a = Color(0.10, 0.22, 0.10)
		leaf_b = Color(0.20, 0.34, 0.16)
	else:
		trunk.append_from(_cyl(0.12, 0.22, 2.4, 5), 0, Transform3D(Basis(), Vector3(0, 1.2, 0)))
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		sph.radial_segments = 7
		sph.rings = 4
		leaves.append_from(sph, 0, Transform3D(Basis().scaled(Vector3(2.5, 1.9, 2.5)), Vector3(0, 4.3, 0)))
		leaf_a = Color(0.18, 0.32, 0.08)
		leaf_b = Color(0.32, 0.46, 0.12)
	trunk.set_material(_flat(trunk_col))
	trunk.commit(mesh)
	var fm := ShaderMaterial.new()
	fm.shader = load("res://shaders/foliage.gdshader")
	fm.set_shader_parameter("leaf_color", leaf_a)
	fm.set_shader_parameter("leaf_tip_color", leaf_b)
	fm.set_shader_parameter("sway_height", 6.0)
	leaves.set_material(fm)
	leaves.commit(mesh)
	_meshes[key] = mesh
	return mesh


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.95
	return m


static func _cyl(top_r: float, bottom_r: float, h: float, seg: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bottom_r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c
