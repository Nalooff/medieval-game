class_name ProcMeshes
extends RefCounted
## Meshes procéduraux (arbres, rochers, touffes d'herbe) utilisés comme PLACEHOLDERS jouables.
## Chaque mesh est mis en cache et partagé par tous les MultiMesh.
## Pour remplacer par de vrais modèles (Quaternius, Kenney...), voir README (section "Remplacer les placeholders").

static var _cache: Dictionary = {}


static func std_mat(color: Color, rough: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


static func _foliage_mat(color: Color, tip: Color, sway_h: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/foliage.gdshader")
	m.set_shader_parameter("leaf_color", color)
	m.set_shader_parameter("leaf_tip_color", tip)
	m.set_shader_parameter("sway_height", sway_h)
	return m


static func _cyl(top_r: float, bottom_r: float, h: float, seg: int, cap_top: bool = true) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bottom_r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	c.cap_top = cap_top
	return c


static func _sphere(radius: float, radial: int, rings: int) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = radial
	s.rings = rings
	return s


static func _commit(st: SurfaceTool, mesh: ArrayMesh, material: Material) -> void:
	st.set_material(material)
	st.commit(mesh)


## kind : "pine" | "oak" ; lod : 0 (détaillé) ou 1 (lointain, très peu de polygones)
static func tree_mesh(kind: String, lod: int) -> ArrayMesh:
	var key := "tree_%s_%d" % [kind, lod]
	if _cache.has(key):
		return _cache[key]
	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg_trunk := 8 if lod == 0 else 5

	if kind == "pine":
		trunk.append_from(_cyl(0.12, 0.30, 3.4, seg_trunk), 0, Transform3D(Basis(), Vector3(0, 1.7, 0)))
		if lod == 0:
			# 4 cônes empilés
			var cones := [[2.6, 2.8, 2.9], [2.3, 2.7, 4.4], [1.95, 2.6, 5.8], [1.55, 2.5, 7.1], [1.1, 2.3, 8.3], [0.6, 1.8, 9.2]]
			for c in cones:
				leaves.append_from(_cyl(0.0, c[0], c[1], 10, false), 0, Transform3D(Basis(), Vector3(0, c[2], 0)))
		else:
			leaves.append_from(_cyl(0.0, 2.1, 7.6, 7, false), 0, Transform3D(Basis(), Vector3(0, 6.0, 0)))
		_commit(trunk, mesh, std_mat(Color(0.28, 0.2, 0.13)))
		_commit(leaves, mesh, _foliage_mat(Color(0.08, 0.22, 0.12), Color(0.17, 0.36, 0.2), 10.0))
	else:
		trunk.append_from(_cyl(0.2, 0.36, 3.6, seg_trunk), 0, Transform3D(Basis(), Vector3(0, 1.8, 0)))
		if lod == 0:
			leaves.append_from(_sphere(2.1, 10, 6), 0, Transform3D(Basis(), Vector3(0, 5.2, 0)))
			leaves.append_from(_sphere(1.6, 9, 5), 0, Transform3D(Basis(), Vector3(1.3, 4.5, 0.7)))
			leaves.append_from(_sphere(1.7, 9, 5), 0, Transform3D(Basis(), Vector3(-1.1, 4.7, -0.8)))
			leaves.append_from(_sphere(1.4, 8, 5), 0, Transform3D(Basis(), Vector3(-0.4, 6.0, 1.2)))
			leaves.append_from(_sphere(1.3, 8, 5), 0, Transform3D(Basis(), Vector3(0.9, 6.2, -0.9)))
			leaves.append_from(_sphere(1.2, 8, 5), 0, Transform3D(Basis(), Vector3(2.2, 3.9, -0.6)))
		else:
			leaves.append_from(_sphere(2.7, 7, 4), 0, Transform3D(Basis(), Vector3(0, 5.0, 0)))
		_commit(trunk, mesh, std_mat(Color(0.30, 0.22, 0.14)))
		_commit(leaves, mesh, _foliage_mat(Color(0.20, 0.36, 0.08), Color(0.36, 0.50, 0.14), 9.0))
	_cache[key] = mesh
	return mesh


static func rock_mesh() -> ArrayMesh:
	if _cache.has("rock"):
		return _cache["rock"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(_sphere(1.0, 7, 4), 0, Transform3D(Basis().scaled(Vector3(1.0, 0.65, 0.85)), Vector3(0, 0.3, 0)))
	var mesh := ArrayMesh.new()
	_commit(st, mesh, std_mat(Color(0.42, 0.41, 0.39), 0.95))
	_cache["rock"] = mesh
	return mesh


## Touffe d'herbe : 4 brins en triangles ; COLOR.r = hauteur relative (0 base -> 1 pointe).
static func grass_mesh(blades: int = 6) -> ArrayMesh:
	var cache_key := "grass%d" % blades
	if _cache.has(cache_key):
		return _cache[cache_key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in blades:
		var ang := float(i) * TAU / float(blades) + rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var origin := dir * rng.randf_range(0.0, 0.16)
		var h := rng.randf_range(0.45, 0.85)
		var w := 0.055 * (6.0 / float(blades)) ** 0.5     # moins de brins -> brins un peu plus larges
		var lean := dir * rng.randf_range(0.05, 0.18)
		var bl := origin - side * w
		var br := origin + side * w
		var ml := origin + lean * 0.5 + Vector3(0, h * 0.55, 0) - side * w * 0.65
		var mr := origin + lean * 0.5 + Vector3(0, h * 0.55, 0) + side * w * 0.65
		var tip := origin + lean + Vector3(0, h, 0)
		_grass_vert(st, bl, 0.0)
		_grass_vert(st, br, 0.0)
		_grass_vert(st, ml, 0.55)
		_grass_vert(st, br, 0.0)
		_grass_vert(st, mr, 0.55)
		_grass_vert(st, ml, 0.55)
		_grass_vert(st, ml, 0.55)
		_grass_vert(st, mr, 0.55)
		_grass_vert(st, tip, 1.0)
	var mesh := ArrayMesh.new()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	_commit(st, mesh, mat)
	_cache[cache_key] = mesh
	return mesh


static func _grass_vert(st: SurfaceTool, pos: Vector3, h: float) -> void:
	st.set_color(Color(h, 0.0, 0.0))
	st.set_normal(Vector3.UP)
	st.add_vertex(pos)
