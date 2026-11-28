class_name VillageKit
extends RefCounted
## Assemble des bâtiments à partir du « Medieval Village MegaKit » de Quaternius (CC0) : murs, portes, fenêtres,
## coins, toits, cheminées, balcons… (assets/models/village/*.gltf, grille de 2 m, murs de 3 m de haut, face +Z).
##
## Chaque variante de maison est assemblée UNE fois puis fusionnée en un seul ArrayMesh (une surface par matériau)
## et partagée : placer 20 maisons coûte quelques draw calls, pas plusieurs centaines.
## Si les modèles sont absents, available() est faux et ProcBuildings retombe sur ses placeholders.

const DIR := "res://assets/models/village/"
const WALL_H := 3.0

static var _scenes: Dictionary = {}     # nom -> PackedScene
static var _aabbs: Dictionary = {}      # nom -> AABB (espace local du module)
static var _variants: Dictionary = {}   # clé -> {"mesh", "size", "door", "collider"}


static func available() -> bool:
	return ResourceLoader.exists(DIR + "Wall_Plaster_Straight.gltf") and ResourceLoader.exists(DIR + "Roof_RoundTiles_6x8.gltf")


# ------------------------------------------------------------------ accès aux modules

static func scene(name: String) -> PackedScene:
	if not _scenes.has(name):
		_scenes[name] = load(DIR + name + ".gltf") as PackedScene
	return _scenes[name]


## Instancie un module (Node3D) ; positionné par le appelant.
static func inst(name: String) -> Node3D:
	var ps := scene(name)
	return ps.instantiate() as Node3D if ps != null else null


static func module_aabb(name: String) -> AABB:
	if _aabbs.has(name):
		return _aabbs[name]
	var box := AABB()
	var n := inst(name)
	if n != null:
		var first := true
		for m in n.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var a := mi.transform * mi.get_aabb()
			box = a if first else box.merge(a)
			first = false
		n.free()
	_aabbs[name] = box
	return box


# ------------------------------------------------------------------ fusion de modules

## Accumulateur : (module, transform) -> surfaces regroupées par nom de matériau.
class Merger extends RefCounted:
	var tools: Dictionary = {}       # nom de matériau -> SurfaceTool
	var mats: Dictionary = {}        # nom de matériau -> Material
	var _order: Array[String] = []

	func add(name: String, xf: Transform3D) -> void:
		var n := VillageKit.inst(name)
		if n == null:
			return
		for m in n.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var mesh := mi.mesh
			if mesh == null:
				continue
			# transform du MeshInstance3D dans le module (en général identité)
			var local := Transform3D.IDENTITY
			var p: Node = mi
			while p != null and p != n:
				if p is Node3D:
					local = (p as Node3D).transform * local
				p = p.get_parent()
			var full := xf * local
			for s in mesh.get_surface_count():
				var mat := mesh.surface_get_material(s)
				var key := mat.resource_name if mat != null and mat.resource_name != "" else "default"
				if not tools.has(key):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					tools[key] = st
					mats[key] = mat
					_order.append(key)
				(tools[key] as SurfaceTool).append_from(mesh, s, full)
		n.free()

	func add_mesh(key: String, mat: Material, mesh: Mesh, xf: Transform3D) -> void:
		if not tools.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = st
			mats[key] = mat
			_order.append(key)
		(tools[key] as SurfaceTool).append_from(mesh, 0, xf)

	func add_box(key: String, mat: Material, size: Vector3, pos: Vector3) -> void:
		if not tools.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = st
			mats[key] = mat
			_order.append(key)
		var bm := BoxMesh.new()
		bm.size = size
		(tools[key] as SurfaceTool).append_from(bm, 0, Transform3D(Basis(), pos))

	func build(with_lods: bool = false) -> ArrayMesh:
		if with_lods:
			# ImporterMesh génère des niveaux de détail (meshoptimizer) : les maisons lointaines coûtent beaucoup moins.
			var im := ImporterMesh.new()
			for key in _order:
				var st: SurfaceTool = tools[key]
				st.generate_tangents()
				im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, mats[key], key)
			im.generate_lods(25.0, 60.0, [])
			var lm := im.get_mesh()
			if lm != null:
				return lm
		var out := ArrayMesh.new()
		for key in _order:
			var st2: SurfaceTool = tools[key]
			st2.generate_tangents()
			st2.commit(out)
			var idx := out.get_surface_count() - 1
			out.surface_set_material(idx, mats[key])
		return out


static func _t(pos: Vector3, rot_y: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, rot_y), pos)


# ------------------------------------------------------------------ maisons

## Variantes disponibles : [étages, largeur en modules (x), profondeur en modules (z), style]
## Largeur 2..4 et profondeur 2..7 (voir les toits Roof_RoundTiles_{2W*}x{2D*} fournis par le kit).
const HOUSE_PLANS := [
	[1, 2, 3, "plaster"],
	[1, 3, 3, "plaster"],
	[1, 3, 4, "brick"],
	[2, 2, 3, "mixed"],
	[2, 3, 4, "mixed"],
	[2, 3, 4, "mixed"],
	[2, 3, 5, "mixed"],
	[2, 4, 5, "mixed"],
	[2, 3, 6, "plaster"],
]


static func roof_name(w: int, d: int) -> String:
	return "Roof_RoundTiles_%dx%d" % [w * 2, d * 2]


static func house_variant(index: int) -> Dictionary:
	var key := "house_%d" % index
	if _variants.has(key):
		return _variants[key]
	var plan: Array = HOUSE_PLANS[index % HOUSE_PLANS.size()]
	var v := _build_house(int(plan[0]), int(plan[1]), int(plan[2]), String(plan[3]), index)
	_variants[key] = v
	return v


static func house_variant_count() -> int:
	return HOUSE_PLANS.size()


static func _ground_wall(style: String, kind: String) -> String:
	# kind : "straight" | "window" | "door"
	if style == "plaster":
		match kind:
			"window": return "Wall_Plaster_Window_Wide_Round"
			"door": return "Wall_Plaster_Door_Round"
			_: return "Wall_Plaster_Straight_Base"
	match kind:
		"window": return "Wall_UnevenBrick_Window_Wide_Round"
		"door": return "Wall_UnevenBrick_Door_Round"
		_: return "Wall_UnevenBrick_Straight"


static func _upper_wall(style: String, kind: String, i: int) -> String:
	if style == "brick":
		return "Wall_UnevenBrick_Window_Wide_Round" if kind == "window" else "Wall_UnevenBrick_Straight"
	match kind:
		"window": return "Wall_Plaster_Window_Wide_Round"
		_: return ["Wall_Plaster_Straight", "Wall_Plaster_Straight_L", "Wall_Plaster_Straight_R"][i % 3]


## W, D en modules de 2 m. La maison est centrée sur l'origine, au sol ; la porte est sur la face +Z.
## Retourne le mesh fusionné + les colliders (murs avec ouverture de porte, sol, mobilier) + les emplacements de coffres.
static func _build_house(floors: int, W: int, D: int, style: String, seed_i: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (seed_i + 1)
	var mg := Merger.new()
	var hw := float(W)    # demi-largeur (m)
	var hd := float(D)    # demi-profondeur (m)
	var door_x := (float((W - 1) / 2) - (W - 1) / 2.0) * 2.0   # module central (ou juste à gauche si W pair)

	for f in floors:
		var y := float(f) * WALL_H
		var ground := f == 0
		# Façades +Z / -Z (le long de x)
		for i in W:
			var x := (float(i) - (W - 1) / 2.0) * 2.0
			var door_here: bool = ground and (i == (W - 1) / 2)
			var front: String
			if door_here:
				front = _ground_wall(style, "door")
			elif (i + f) % 2 == 0 or W == 2:
				front = (_ground_wall(style, "window") if ground else _upper_wall(style, "window", i))
			else:
				front = (_ground_wall(style, "straight") if ground else _upper_wall(style, "straight", i))
			mg.add(front, _t(Vector3(x, y, hd)))
			if front.contains("Window"):
				mg.add("Window_Wide_Round1", _t(Vector3(x, y, hd)))
				# Volets ouverts : pas sur les modules d'angle (ils dépasseraient du poteau)
				if W > 2 and i > 0 and i < W - 1 and rng.randf() < 0.8:
					mg.add("WindowShutters_Wide_Round_Open", _t(Vector3(x, y, hd)))
			var back := _ground_wall(style, "straight") if ground else _upper_wall(style, "straight", i + 1)
			if (i + f) % 2 == 1 and W > 2:
				back = _ground_wall(style, "window") if ground else _upper_wall(style, "window", i)
				mg.add("Window_Wide_Round1", _t(Vector3(x, y, -hd), PI))
			mg.add(back, _t(Vector3(x, y, -hd), PI))
		# Pignons gauche / droite (le long de z)
		for j in D:
			var z := (float(j) - (D - 1) / 2.0) * 2.0
			var windowed := (j + f) % 2 == 0
			for side in [-1, 1]:
				var wname: String
				if windowed:
					wname = _ground_wall(style, "window") if ground else _upper_wall(style, "window", j)
				else:
					wname = _ground_wall(style, "straight") if ground else _upper_wall(style, "straight", j)
				var rot := -PI / 2.0 if side < 0 else PI / 2.0
				mg.add(wname, _t(Vector3(side * hw, y, z), rot))
				if windowed:
					mg.add("Window_Wide_Round1", _t(Vector3(side * hw, y, z), rot))
		# Poteaux d'angle
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				mg.add("Corner_Exterior_Wood", _t(Vector3(sx * hw, y, sz * hd)))

	var top := float(floors) * WALL_H

	# (La porte est un nœud à part : HouseDoor, créé à chaque instance.)
	# Seuil : bordure de pierre devant la porte
	mg.add("Prop_ExteriorBorder_Straight1", _t(Vector3(door_x, 0.0, hd + 0.05)))

	# Balcon à l'étage (maisons à 2 étages à partir de 3 modules de large)
	if floors == 2 and W >= 3 and seed_i % 2 == 0:
		mg.add("Balcony_Simple_Straight", _t(Vector3(0, WALL_H, hd + 0.0)))

	# Toit + remplissage des pignons
	var rname := roof_name(W, D)
	mg.add(rname, _t(Vector3(0, top, 0)))
	var gable := "Roof_Front_Brick%d" % (W * 2)
	if W == 2:
		gable = "Roof_Front_Brick4"
	mg.add(gable, _t(Vector3(0, top, hd)))
	mg.add(gable, _t(Vector3(0, top, -hd), PI))

	# Cheminée à cheval sur le faîtage
	var rb := module_aabb(rname)
	var ridge_y := top + rb.position.y + rb.size.y
	mg.add("Prop_Chimney", _t(Vector3(0, ridge_y - 1.7, -hd + 1.4 + float(seed_i % 3))))

	# ---- Intérieur : sol en bois, plafond, mobilier (mesh séparé : masqué de loin, sans ombres)
	var mgi := Merger.new()
	for i in W:
		for j in D:
			mgi.add("Floor_WoodLight", _t(Vector3((float(i) - (W - 1) / 2.0) * 2.0, FLOOR_Y, (float(j) - (D - 1) / 2.0) * 2.0)))
	var ceil_m := wood_mat(Color(0.42, 0.30, 0.20))
	mgi.add_box("ceiling", ceil_m, Vector3(hw * 2.0 - 0.3, 0.12, hd * 2.0 - 0.3), Vector3(0, WALL_H - 0.06, 0))
	if floors == 1:
		pass   # le plafond à 2,94 m cache déjà la charpente
	var colliders: Array = []
	_wall_colliders(colliders, hw, hd, top, door_x)
	var furn := _furnish(mgi, colliders, hw, hd, door_x, seed_i, W, D)

	var mesh := mg.build(true)
	var interior_mesh := mgi.build()
	var height := top + rb.position.y + rb.size.y
	return {
		"mesh": mesh,
		"interior_mesh": interior_mesh,
		"size": Vector3(hw * 2.0, height, hd * 2.0),
		"door": Vector3(door_x, 0, hd + 3.0),
		"door_x": door_x,
		"hd": hd,
		"colliders": colliders,
		"zone_size": Vector3(hw * 2.0 - 0.9, WALL_H - 0.1, hd * 2.0 - 0.55),
		"zone_pos": Vector3(0, (WALL_H - 0.1) * 0.5, 0.175),
		"chests": furn["chests"],
		"light_pos": Vector3(0, WALL_H - 0.7, 0),
		"light_range": maxf(hw, hd) + 1.5,
		"radius": maxf(hw, hd) * 1.15,
	}


const FLOOR_Y := 0.04            # dessus du sol intérieur ≈ 0,05 m
const WALL_T := 0.42             # épaisseur des colliders de murs
const OPEN_W := 1.3              # largeur de l'ouverture de porte du kit
const OPEN_H := 2.35


## Murs pleins (couche 1) avec une ouverture à la porte, + dalle de sol.
static func _wall_colliders(cols: Array, hw: float, hd: float, top: float, door_x: float) -> void:
	var c := 0.105   # décalage entre la ligne d'empreinte et le centre du mur (module : z de -0,31 à +0,10)
	cols.append([Vector3(hw * 2.0 + 0.5, top, WALL_T), Vector3(0, top * 0.5, -hd + c)])           # fond
	cols.append([Vector3(WALL_T, top, hd * 2.0 + 0.5), Vector3(-hw + c, top * 0.5, 0)])           # gauche
	cols.append([Vector3(WALL_T, top, hd * 2.0 + 0.5), Vector3(hw - c, top * 0.5, 0)])            # droite
	# façade : gauche de la porte, droite de la porte, linteau
	var left_end := door_x - OPEN_W * 0.5
	var right_start := door_x + OPEN_W * 0.5
	var left_w := left_end - (-hw - 0.25)
	var right_w := (hw + 0.25) - right_start
	cols.append([Vector3(left_w, top, WALL_T), Vector3(-hw - 0.25 + left_w * 0.5, top * 0.5, hd - c)])
	cols.append([Vector3(right_w, top, WALL_T), Vector3(right_start + right_w * 0.5, top * 0.5, hd - c)])
	cols.append([Vector3(OPEN_W, top - OPEN_H, WALL_T), Vector3(door_x, OPEN_H + (top - OPEN_H) * 0.5, hd - c)])
	# sol intérieur
	cols.append([Vector3(hw * 2.0 - 0.4, 0.1, hd * 2.0 - 0.4), Vector3(0, FLOOR_Y + 0.01 - 0.05, 0)])
	# plafond (face basse à 2,88 m) : empêche de traverser en sautant
	cols.append([Vector3(hw * 2.0 - 0.5, 0.3, hd * 2.0 - 0.5), Vector3(0, WALL_H - 0.12 + 0.15, 0)])


# ------------------------------------------------------------------ mobilier

static var _flat_mats: Dictionary = {}


static func flat_mat(c: Color, rough: float = 0.9, metal: float = 0.0) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [c.to_html(), rough, metal]
	if _flat_mats.has(key):
		return _flat_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	m.set_meta("flat_color", c)      # le mobilier fusionne ces matériaux unis en une seule surface (couleurs de sommets)
	_flat_mats[key] = m
	return m


static var _vcol_mat: StandardMaterial3D = null


static func _vertex_color_mat() -> StandardMaterial3D:
	if _vcol_mat == null:
		_vcol_mat = StandardMaterial3D.new()
		_vcol_mat.vertex_color_use_as_albedo = true
		_vcol_mat.roughness = 0.85
	return _vcol_mat


## Copie d'un mesh à une surface avec une couleur de sommet uniforme.
static func _colored(mesh: Mesh, c: Color) -> ArrayMesh:
	var arr := mesh.surface_get_arrays(0)
	var n := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var cols := PackedColorArray()
	cols.resize(n)
	cols.fill(c)
	arr[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am


## Ajoute un mesh de mobilier ; les matériaux unis (flat_mat) vont tous dans la surface « flat » à couleurs de sommets.
static func _add_part(mg: Merger, key: String, mat: Material, mesh: Mesh, xf: Transform3D) -> void:
	if mat.has_meta("flat_color"):
		mg.add_mesh("flat", _vertex_color_mat(), _colored(mesh, mat.get_meta("flat_color")), xf)
	else:
		mg.add_mesh(key, mat, mesh, xf)


static func wood_mat(tint: Color) -> StandardMaterial3D:
	return tex_mat("T_Planks", 0.9, tint)


static func glow_mat(c: Color) -> StandardMaterial3D:
	var key := "glow_" + c.to_html()
	if _flat_mats.has(key):
		return _flat_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 2.5
	_flat_mats[key] = m
	return m


## Dimensions (largeur x, profondeur z, hauteur du collider) par type de meuble ; face avant = +Z.
const FURN := {
	"bed": Vector3(1.0, 2.0, 0.6),
	"table": Vector3(1.5, 0.85, 0.85),
	"bench": Vector3(1.3, 0.34, 0.5),
	"cupboard": Vector3(1.2, 0.5, 1.9),
	"hearth": Vector3(1.8, 0.8, 1.2),
	"barrel": Vector3(0.7, 0.7, 0.85),
	"crate": Vector3(0.66, 0.66, 0.66),
	"chest": Vector3(0.92, 0.58, 0.62),
}


static func _fbox(mg: Merger, key: String, mat: Material, xf: Transform3D, size: Vector3, pos: Vector3) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	_add_part(mg, key, mat, bm, xf * Transform3D(Basis(), pos))


static func _fcyl(mg: Merger, key: String, mat: Material, xf: Transform3D, radius: float, h: float, pos: Vector3, seg: int = 12) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	_add_part(mg, key, mat, cm, xf * Transform3D(Basis(), pos))


static func _build_furn(kind: String, mg: Merger, xf: Transform3D) -> void:
	var wl := wood_mat(Color(0.66, 0.46, 0.30))
	var wd := wood_mat(Color(0.42, 0.28, 0.18))
	var iron := flat_mat(Color(0.14, 0.14, 0.15), 0.5, 0.6)
	match kind:
		"bed":
			_fbox(mg, "wood_dark", wd, xf, Vector3(1.0, 0.3, 2.0), Vector3(0, 0.15, 0))
			_fbox(mg, "wood_dark", wd, xf, Vector3(1.0, 0.75, 0.08), Vector3(0, 0.45, -1.0))
			_fbox(mg, "cloth_cream", flat_mat(Color(0.82, 0.78, 0.66)), xf, Vector3(0.9, 0.16, 1.9), Vector3(0, 0.38, 0.0))
			_fbox(mg, "cloth_red", flat_mat(Color(0.5, 0.14, 0.12)), xf, Vector3(0.94, 0.18, 1.2), Vector3(0, 0.39, 0.32))
			_fbox(mg, "cloth_cream", flat_mat(Color(0.82, 0.78, 0.66)), xf, Vector3(0.6, 0.12, 0.34), Vector3(0, 0.52, -0.74))
		"table":
			_fbox(mg, "wood_light", wl, xf, Vector3(1.5, 0.07, 0.85), Vector3(0, 0.78, 0))
			for lx in [-0.65, 0.65]:
				for lz in [-0.3, 0.3]:
					_fbox(mg, "wood_dark", wd, xf, Vector3(0.09, 0.75, 0.09), Vector3(lx, 0.375, lz))
			_fcyl(mg, "candle", flat_mat(Color(0.9, 0.86, 0.75)), xf, 0.03, 0.14, Vector3(0.35, 0.89, 0.05), 8)
			mg.add_mesh("flame", glow_mat(Color(1.0, 0.7, 0.25)), _sphere(0.035), xf * Transform3D(Basis(), Vector3(0.35, 0.99, 0.05)))
			_fcyl(mg, "iron", iron, xf, 0.11, 0.05, Vector3(-0.3, 0.84, -0.1), 10)
		"bench":
			_fbox(mg, "wood_light", wl, xf, Vector3(1.3, 0.06, 0.32), Vector3(0, 0.45, 0))
			for lx in [-0.55, 0.55]:
				_fbox(mg, "wood_dark", wd, xf, Vector3(0.06, 0.45, 0.28), Vector3(lx, 0.225, 0))
		"cupboard":
			_fbox(mg, "wood_dark", wd, xf, Vector3(1.2, 1.9, 0.5), Vector3(0, 0.95, 0))
			for dx in [-0.29, 0.29]:
				_fbox(mg, "wood_light", wl, xf, Vector3(0.54, 1.7, 0.03), Vector3(dx, 0.95, 0.26))
			for dx in [-0.05, 0.05]:
				_fbox(mg, "iron", iron, xf, Vector3(0.03, 0.12, 0.04), Vector3(dx, 0.95, 0.29))
			_fbox(mg, "wood_light", wl, xf, Vector3(1.3, 0.06, 0.56), Vector3(0, 1.93, 0.02))
		"hearth":
			var stone := tex_mat("T_Brick", 0.5, Color(0.85, 0.82, 0.78))
			_fbox(mg, "stone", stone, xf, Vector3(1.6, 1.15, 0.7), Vector3(0, 0.575, 0))
			_fbox(mg, "iron", iron, xf, Vector3(0.86, 0.62, 0.1), Vector3(0, 0.42, 0.33))
			_fbox(mg, "flame", glow_mat(Color(1.0, 0.55, 0.15)), xf, Vector3(0.5, 0.24, 0.03), Vector3(0, 0.25, 0.39))
			_fbox(mg, "flame", glow_mat(Color(1.0, 0.8, 0.3)), xf, Vector3(0.28, 0.14, 0.03), Vector3(0, 0.2, 0.405))
			_fbox(mg, "wood_dark", wd, xf, Vector3(1.8, 0.08, 0.8), Vector3(0, 1.19, 0.02))
		"barrel":
			_fcyl(mg, "wood_dark", wd, xf, 0.34, 0.85, Vector3(0, 0.425, 0), 14)
			for by in [0.2, 0.65]:
				_fcyl(mg, "iron", iron, xf, 0.355, 0.05, Vector3(0, by, 0), 14)
		"crate":
			var cm := Transform3D(Basis().scaled(Vector3(0.6, 0.6, 0.6)), Vector3.ZERO)
			mg.add("Prop_Crate", xf * cm)
		"rug":
			_fbox(mg, "cloth_rug", flat_mat(Color(0.45, 0.16, 0.12)), xf, Vector3(2.0, 0.012, 1.4), Vector3(0, FLOOR_Y + 0.011, 0))
			_fbox(mg, "cloth_rug2", flat_mat(Color(0.75, 0.62, 0.35)), xf, Vector3(1.8, 0.014, 1.2), Vector3(0, FLOOR_Y + 0.012, 0))
			_fbox(mg, "cloth_rug", flat_mat(Color(0.45, 0.16, 0.12)), xf, Vector3(1.55, 0.016, 0.95), Vector3(0, FLOOR_Y + 0.013, 0))


static func _sphere(r: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	return sm


## Place le mobilier sans chevauchement ni blocage de la porte. Retourne {"chests": [[pos, yaw, tier], ...]}.
static func _furnish(mg: Merger, cols: Array, hw: float, hd: float, door_x: float, seed_i: int, W: int, D: int) -> Dictionary:
	var ix := hw - 0.45     # demi-étendue utile (face intérieure des murs ≈ 0,31 + marge)
	var iz := hd - 0.45
	var room := Rect2(-ix, -iz, ix * 2.0, iz * 2.0)
	var door_zone := Rect2(door_x - 0.8, iz - 2.4, 1.6, 3.3)
	var rects: Array[Rect2] = []
	var chests: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 104729 * (seed_i + 3)

	# (type, x, z, yaw) candidats essayés dans l'ordre jusqu'au premier qui rentre
	var plan: Array = [
		["bed", [[-ix + 0.55, -iz + 1.05, 0.0], [ix - 0.55, -iz + 1.05, 0.0]]],
		["cupboard", [[ix - 0.7, -iz + 0.3, 0.0], [-ix + 0.7, -iz + 0.3, 0.0], [ix - 0.3, -iz + 1.0, -PI / 2], [-ix + 0.3, -iz + 1.6, PI / 2]]],
		["hearth", [[ix - 0.38, -0.2, -PI / 2], [-ix + 0.38, -0.2, PI / 2], [ix - 0.38, 0.9, -PI / 2], [-ix + 0.38, 0.9, PI / 2]]],
		["table", [[-ix * 0.5, 0.2, 0.0], [ix * 0.5, 0.2, 0.0], [-ix * 0.45, 0.3, PI / 2], [ix * 0.45, 0.3, PI / 2], [-ix * 0.5, -0.6, 0.0], [ix * 0.5, -0.6, 0.0]]],
	]
	var table_at := Vector3(INF, 0, 0)
	for entry in plan:
		var kind: String = entry[0]
		for c in entry[1]:
			if _try_place(mg, cols, rects, kind, c[0], c[1], c[2], room, door_zone):
				if kind == "table":
					table_at = Vector3(c[0], 0.0, c[1])
					# bancs de part et d'autre de la table
					var along := Vector2(0, 1) if absf(c[2]) < 0.1 else Vector2(1, 0)
					for sgn in [-1.0, 1.0]:
						_try_place(mg, cols, rects, "bench", c[0] + along.x * 0.72 * sgn, c[1] + along.y * 0.72 * sgn, c[2], room, door_zone)
				break
	# coffres : près du lit / contre les murs
	var chest_spots: Array = [
		[-ix + 1.9, -iz + 0.36, 0.0], [ix - 1.9, -iz + 0.36, 0.0], [-ix + 0.36, 0.2, PI / 2], [ix - 0.36, 0.2, -PI / 2],
		[-ix + 0.36, -iz + 2.9, PI / 2], [ix - 0.36, -iz + 2.9, -PI / 2], [0.0, -iz + 0.36, 0.0],
		[-ix + 0.36, iz - 1.2, PI / 2], [ix - 0.36, iz - 1.2, -PI / 2],
	]
	var want := 2 if (W >= 3 and D >= 4) else 1
	for sp in chest_spots:
		if chests.size() >= want:
			break
		if _try_place(mg, cols, rects, "chest", sp[0], sp[1], sp[2], room, door_zone, false):
			chests.append([Vector3(sp[0], FLOOR_Y + 0.01, sp[1]), sp[2], 0])
	# tonneaux et caisses dans les coins libres
	var corners: Array = [[-ix + 0.42, iz - 0.42], [ix - 0.42, iz - 0.42], [ix - 0.42, -iz + 0.42], [-ix + 0.42, -iz + 0.42]]
	var nprops := 0
	for cn in corners:
		if nprops >= 3:
			break
		var kind2 := "barrel" if rng.randf() < 0.6 else "crate"
		if _try_place(mg, cols, rects, kind2, cn[0], cn[1], rng.randf() * TAU, room, door_zone):
			nprops += 1
	# tapis au centre (décor au sol, sans collision)
	_build_furn("rug", mg, Transform3D(Basis(Vector3.UP, 0.0), Vector3(table_at.x if table_at.x != INF else 0.0, 0.0, table_at.z if table_at.x != INF else 0.0)))
	return {"chests": chests}


static func _try_place(mg: Merger, cols: Array, rects: Array[Rect2], kind: String, x: float, z: float, yaw: float, room: Rect2, door_zone: Rect2, draw: bool = true) -> bool:
	var dims: Vector3 = FURN[kind]
	var swap := absf(sin(yaw)) > 0.7 and kind != "barrel" and kind != "crate"
	var hx := (dims.y if swap else dims.x) * 0.5
	var hz := (dims.x if swap else dims.y) * 0.5
	var r := Rect2(x - hx, z - hz, hx * 2.0, hz * 2.0)
	if not room.grow(0.05).encloses(r):
		return false
	if r.intersects(door_zone):
		return false
	for o in rects:
		if r.grow(0.06).intersects(o):
			return false
	rects.append(r)
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(x, FLOOR_Y + 0.01, z))
	if draw:
		_build_furn(kind, mg, xf)
	cols.append([Vector3(hx * 2.0, dims.z, hz * 2.0), Vector3(x, FLOOR_Y + 0.01 + dims.z * 0.5, z)])
	return true


## Maison prête à être placée : MeshInstance3D partagé, murs avec ouverture, porte interactive, coffres, lumière.
## house_id : identifiant stable (ex. "aldermere_h3") pour que les coffres ouverts soient sauvegardés.
static func make_house(rng: RandomNumberGenerator, house_id: String = "", variant: int = -1, chest_tier: int = 0) -> Node3D:
	var idx := variant if variant >= 0 else rng.randi() % house_variant_count()
	var v := house_variant(idx)
	var root := Node3D.new()
	root.name = "House"
	var mi := MeshInstance3D.new()
	mi.mesh = v["mesh"]
	root.add_child(mi)
	# Intérieur : visible seulement de près (≈ 70 m), sans ombres
	var mii := MeshInstance3D.new()
	mii.name = "Interior"
	mii.mesh = v["interior_mesh"]
	mii.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mii.visibility_range_end = 70.0
	mii.visibility_range_end_margin = 10.0
	mii.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	root.add_child(mii)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	for c in v["colliders"]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = c[0]
		cs.shape = box
		cs.position = c[1]
		body.add_child(cs)
	root.add_child(body)
	# Zone intérieure (bascule en vue 1re personne)
	var zone := HouseInterior.new()
	zone.name = "InteriorZone"
	var zs := CollisionShape3D.new()
	var zb := BoxShape3D.new()
	zb.size = v["zone_size"]
	zs.shape = zb
	zs.position = v["zone_pos"]
	zone.add_child(zs)
	root.add_child(zone)
	# Porte
	var door := HouseDoor.new()
	door.name = "Door"
	door.position = Vector3(v["door_x"], 0.0, v["hd"])
	root.add_child(door)
	door.setup("Door_1_Round")
	# Coffres
	var k := 0
	for ch in v["chests"]:
		var chest := LootChest.new()
		chest.name = "Chest%d" % k
		chest.position = ch[0]
		chest.rotation.y = ch[1]
		var cid := "%s_c%d" % [house_id, k] if house_id != "" else "anon_%d_%d" % [rng.randi(), k]
		chest.setup(cid, maxi(int(ch[2]), chest_tier))
		root.add_child(chest)
		k += 1
	# Lumière intérieure (sans ombres ; s'efface avec la distance)
	var light := OmniLight3D.new()
	light.name = "InteriorLight"
	light.position = v["light_pos"]
	light.light_color = Color(1.0, 0.78, 0.5)
	light.light_energy = 1.4
	light.omni_range = v["light_range"]
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 30.0
	light.distance_fade_length = 12.0
	root.add_child(light)
	root.set_meta("door_local", v["door"])
	root.set_meta("radius", v["radius"])
	return root


# ------------------------------------------------------------------ accessoires

## Accessoire unique (charrette, caisse, clôture…) avec une boîte de collision optionnelle (AABB du module).
static func make_prop(name: String, collide: bool = true) -> Node3D:
	var n := inst(name)
	if n == null:
		return null
	var root := Node3D.new()
	root.name = name
	root.add_child(n)
	if collide:
		var box := module_aabb(name)
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box.size
		cs.shape = shape
		cs.position = box.get_center()
		body.add_child(cs)
		root.add_child(body)
	return root


## Matériau texturé (triplanar) à partir des textures du kit, pour les surfaces procédurales (château, ruines).
## base : "T_Brick" | "T_UnevenBrick" | "T_RoundTiles" | ... ; scale : répétitions par mètre.
static var _tex_mats: Dictionary = {}


static func tex_mat(base: String, scale: float, tint: Color = Color.WHITE) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [base, scale, tint.to_html()]
	if _tex_mats.has(key):
		return _tex_mats[key]
	var m := StandardMaterial3D.new()
	for ext in ["jpg", "png"]:
		var path: String = DIR + base + "_BaseColor." + String(ext)
		if ResourceLoader.exists(path):
			m.albedo_texture = load(path) as Texture2D
			break
	var npath := DIR + base + "_Normal.png"
	if ResourceLoader.exists(npath):
		m.normal_enabled = true
		m.normal_texture = load(npath) as Texture2D
	m.albedo_color = tint
	m.roughness = 0.9
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_tex_mats[key] = m
	return m
