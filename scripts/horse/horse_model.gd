class_name HorseModel
extends RefCounted
## Cheval procédural lissé (corps, cou arqué, tête, crinière, queue, jambes à genou articulé, selle, harnais).
## Construit des tubes à section elliptique (SurfaceTool) avec couleurs de sommets ; pas de texture.
## Orientation : le cheval regarde vers -Z, origine au sol entre les pattes. Hauteur au garrot ≈ 1,5 m.

## Robes : corps, crinière/queue, bas de pattes, museau
const COATS := [
	{"body": Color(0.40, 0.23, 0.12), "mane": Color(0.07, 0.05, 0.04), "legs": Color(0.10, 0.07, 0.05), "muzzle": Color(0.22, 0.15, 0.11)},   # bai
	{"body": Color(0.55, 0.27, 0.11), "mane": Color(0.33, 0.15, 0.07), "legs": Color(0.45, 0.22, 0.09), "muzzle": Color(0.62, 0.40, 0.28)},   # alezan
	{"body": Color(0.10, 0.09, 0.09), "mane": Color(0.05, 0.05, 0.05), "legs": Color(0.07, 0.07, 0.07), "muzzle": Color(0.20, 0.17, 0.16)},   # noir
	{"body": Color(0.72, 0.72, 0.70), "mane": Color(0.52, 0.52, 0.52), "legs": Color(0.40, 0.40, 0.40), "muzzle": Color(0.50, 0.46, 0.45)},   # gris
	{"body": Color(0.76, 0.57, 0.31), "mane": Color(0.93, 0.87, 0.72), "legs": Color(0.70, 0.52, 0.28), "muzzle": Color(0.86, 0.72, 0.58)},   # palomino
]

const HIP_Y := 0.86
const UPPER := 0.42
const LOWER := 0.38

static var _mats: Dictionary = {}


static func _vcol_mat() -> StandardMaterial3D:
	if _mats.has("vcol"):
		return _mats["vcol"]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.72
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["vcol"] = m
	return m


static func _flat(c: Color, rough: float = 0.85, metal: float = 0.0) -> StandardMaterial3D:
	var key := "f%s_%s_%s" % [c.to_html(), rough, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


## Tube lisse le long d'une polyligne. pts : centres ; rx / ry : rayons latéral / vertical ; cols : couleur par section.
## Contre-ombrage léger (dos plus sombre, ventre plus clair) via la normale.
static func tube(pts: Array, rx: Array, ry: Array, cols: Array, seg: int = 10) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	var ring_pos: Array = []
	var ring_nrm: Array = []
	for i in n:
		var t: Vector3 = ((pts[mini(i + 1, n - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		var up := Vector3.UP if absf(t.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
		var side := t.cross(up).normalized()
		var u := side.cross(t).normalized()
		var rp: Array = []
		var rn: Array = []
		for k in seg:
			var a := TAU * float(k) / seg
			var ca := cos(a)
			var sa := sin(a)
			rp.append((pts[i] as Vector3) + side * ca * float(rx[i]) + u * sa * float(ry[i]))
			rn.append((side * ca * float(ry[i]) + u * sa * float(rx[i])).normalized())
		ring_pos.append(rp)
		ring_nrm.append(rn)
	for i in n - 1:
		for k in seg:
			var k2 := (k + 1) % seg
			var idx := [[i, k], [i + 1, k], [i, k2], [i, k2], [i + 1, k], [i + 1, k2]]
			for v in idx:
				var ii: int = v[0]
				var kk: int = v[1]
				var nrm: Vector3 = ring_nrm[ii][kk]
				var base: Color = cols[ii]
				var shade := 1.0 + clampf(-nrm.y, -1.0, 1.0) * 0.12 - 0.04
				st.set_color(Color(base.r * shade, base.g * shade, base.b * shade))
				st.set_normal(nrm)
				st.add_vertex(ring_pos[ii][kk])
	# bouchons
	for end in [0, n - 1]:
		var c: Vector3 = pts[end]
		var sgn := -1.0 if end == 0 else 1.0
		var tdir: Vector3 = ((pts[mini(end + 1, n - 1)] as Vector3) - (pts[maxi(end - 1, 0)] as Vector3)).normalized()
		for k in seg:
			var k2 := (k + 1) % seg
			var a1: Vector3 = ring_pos[end][k]
			var a2: Vector3 = ring_pos[end][k2]
			st.set_color(cols[end])
			st.set_normal(tdir * sgn)
			if end == 0:
				st.add_vertex(c); st.add_vertex(a2); st.add_vertex(a1)
			else:
				st.add_vertex(c); st.add_vertex(a1); st.add_vertex(a2)
	return st.commit()


static func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := _mi(parent, bm, mat, pos)
	mi.rotation = rot
	return mi


static func _fill(c: Color, n: int) -> Array:
	var a: Array = []
	for i in n:
		a.append(c)
	return a


## Construit le cheval sous `root`. Retourne {"legs": [FL, FR, RL, RR] (pivots de hanche),
## "knees": [..] (pivots de genou), "neck": Node3D, "tail": Node3D}.
static func build(root: Node3D, coat_index: int) -> Dictionary:
	var coat: Dictionary = COATS[coat_index % COATS.size()]
	var body_c: Color = coat["body"]
	var mane_c: Color = coat["mane"]
	var legs_c: Color = coat["legs"]
	var muzzle_c: Color = coat["muzzle"]
	var vm := _vcol_mat()

	# --- Corps : poitrail -> croupe
	var body_pts := [Vector3(0, 1.05, -0.95), Vector3(0, 1.10, -0.80), Vector3(0, 1.15, -0.55), Vector3(0, 1.16, -0.2), Vector3(0, 1.14, 0.2),
		Vector3(0, 1.17, 0.55), Vector3(0, 1.16, 0.85), Vector3(0, 1.10, 1.02), Vector3(0, 1.02, 1.08)]
	var body_rx := [0.10, 0.24, 0.31, 0.33, 0.33, 0.32, 0.28, 0.18, 0.07]
	var body_ry := [0.17, 0.34, 0.42, 0.43, 0.41, 0.40, 0.38, 0.28, 0.12]
	var body_cols: Array = []
	for i in body_pts.size():
		body_cols.append(body_c)
	_mi(root, tube(body_pts, body_rx, body_ry, body_cols, 16), vm)

	# --- Cou (pivot à la base du cou) : cou arqué + tête
	var neck := Node3D.new()
	neck.name = "Neck"
	neck.position = Vector3(0, 1.32, -0.78)
	root.add_child(neck)
	var neck_pts := [Vector3(0, -0.02, 0.05), Vector3(0, 0.2, -0.1), Vector3(0, 0.44, -0.2), Vector3(0, 0.64, -0.3), Vector3(0, 0.74, -0.4)]
	var neck_rx := [0.19, 0.17, 0.14, 0.12, 0.11]
	var neck_ry := [0.27, 0.23, 0.19, 0.16, 0.15]
	_mi(neck, tube(neck_pts, neck_rx, neck_ry, _fill(body_c, 5), 12), vm)
	# Tête : de la nuque au museau
	var head_pts := [Vector3(0, 0.74, -0.38), Vector3(0, 0.64, -0.55), Vector3(0, 0.48, -0.72), Vector3(0, 0.36, -0.86), Vector3(0, 0.31, -0.93)]
	var head_rx := [0.11, 0.115, 0.095, 0.075, 0.07]
	var head_ry := [0.15, 0.15, 0.12, 0.09, 0.08]
	var head_cols := [body_c, body_c, body_c.lerp(muzzle_c, 0.4), muzzle_c, muzzle_c]
	_mi(neck, tube(head_pts, head_rx, head_ry, head_cols, 10), vm)
	# Oreilles
	for sx in [-1.0, 1.0]:
		var ear := CylinderMesh.new()
		ear.top_radius = 0.0
		ear.bottom_radius = 0.03
		ear.height = 0.17
		ear.radial_segments = 5
		var em := _mi(neck, ear, vm, Vector3(sx * 0.07, 0.93, -0.36))
		em.material_override = _flat(body_c)
		em.rotation = Vector3(-0.25, 0, -sx * 0.18)
	# Yeux
	for sx in [-1.0, 1.0]:
		var eye := SphereMesh.new()
		eye.radius = 0.022
		eye.height = 0.044
		eye.radial_segments = 6
		eye.rings = 3
		_mi(neck, eye, _flat(Color(0.02, 0.02, 0.02), 0.2), Vector3(sx * 0.105, 0.68, -0.5))
	# Naseaux
	for sx in [-1.0, 1.0]:
		var nos := SphereMesh.new()
		nos.radius = 0.013
		nos.height = 0.026
		nos.radial_segments = 5
		nos.rings = 2
		_mi(neck, nos, _flat(Color(0.03, 0.02, 0.02), 0.5), Vector3(sx * 0.035, 0.31, -0.99))
	# Crinière : ruban sombre le long de l'encolure
	var mane_pts := [Vector3(0, 0.32, 0.12), Vector3(0, 0.5, -0.0), Vector3(0, 0.7, -0.1), Vector3(0, 0.86, -0.2), Vector3(0, 0.95, -0.34)]
	_mi(neck, tube(mane_pts, [0.03, 0.035, 0.035, 0.03, 0.025], [0.11, 0.12, 0.11, 0.09, 0.06], _fill(mane_c, 5), 6), _flat(mane_c, 0.9))
	# Harnais : sangle de tête, frontal, muserolle
	var leather := _flat(Color(0.22, 0.11, 0.06), 0.7)
	_box(neck, Vector3(0.235, 0.03, 0.04), Vector3(0, 0.74, -0.46), leather)
	_box(neck, Vector3(0.2, 0.035, 0.18), Vector3(0, 0.46, -0.77), leather, Vector3(0.62, 0, 0))
	_box(neck, Vector3(0.03, 0.26, 0.03), Vector3(0.105, 0.60, -0.5), leather, Vector3(0.0, 0, 0.0))
	_box(neck, Vector3(0.03, 0.26, 0.03), Vector3(-0.105, 0.60, -0.5), leather)
	var ring := _flat(Color(0.7, 0.62, 0.35), 0.3, 0.8)
	for sx in [-1.0, 1.0]:
		_box(neck, Vector3(0.02, 0.05, 0.05), Vector3(sx * 0.1, 0.40, -0.80), ring)

	# --- Queue (pivot à la croupe)
	var tail := Node3D.new()
	tail.name = "Tail"
	tail.position = Vector3(0, 1.3, 0.98)
	root.add_child(tail)
	var tail_pts := [Vector3(0, 0, 0), Vector3(0, -0.12, 0.1), Vector3(0, -0.34, 0.17), Vector3(0, -0.6, 0.2), Vector3(0, -0.82, 0.19)]
	_mi(tail, tube(tail_pts, [0.04, 0.06, 0.075, 0.07, 0.035], [0.04, 0.07, 0.08, 0.075, 0.04], _fill(mane_c, 5), 7), _flat(mane_c, 0.9))

	# --- Jambes : hanche -> genou -> boulet -> sabot
	var legs: Array = []
	var knees: Array = []
	var leg_defs := [
		Vector3(-0.19, HIP_Y, -0.62), Vector3(0.19, HIP_Y, -0.62),     # avant gauche / droite
		Vector3(-0.2, HIP_Y, 0.72), Vector3(0.2, HIP_Y, 0.72),         # arrière
	]
	for li in 4:
		var hip := Node3D.new()
		hip.name = "Hip%d" % li
		hip.position = leg_defs[li]
		root.add_child(hip)
		var hind := li >= 2
		# cuisse / avant-bras
		var up_pts := [Vector3(0, 0.02, 0), Vector3(0, -UPPER * 0.5, 0), Vector3(0, -UPPER, 0)]
		var up_rx: Array = [0.12, 0.09, 0.06] if hind else [0.1, 0.075, 0.055]
		var up_ry: Array = [0.13, 0.095, 0.06] if hind else [0.11, 0.08, 0.055]
		_mi(hip, tube(up_pts, up_rx, up_ry, _fill(body_c.lerp(legs_c, 0.15), 3), 8), vm)
		var knee := Node3D.new()
		knee.name = "Knee"
		knee.position = Vector3(0, -UPPER, 0)
		hip.add_child(knee)
		var lo_pts := [Vector3(0, 0, 0), Vector3(0, -LOWER * 0.5, 0), Vector3(0, -LOWER, 0)]
		var lo_cols := [body_c.lerp(legs_c, 0.55), legs_c, legs_c]
		_mi(knee, tube(lo_pts, [0.05, 0.04, 0.042], [0.055, 0.042, 0.045], lo_cols, 8), vm)
		# boulet + sabot
		var hoof := CylinderMesh.new()
		hoof.top_radius = 0.052
		hoof.bottom_radius = 0.062
		hoof.height = 0.085
		hoof.radial_segments = 8
		_mi(knee, hoof, _flat(Color(0.09, 0.07, 0.06), 0.6), Vector3(0, -LOWER - 0.035, 0))
		legs.append(hip)
		knees.append(knee)

	# --- Selle : tapis, selle (troussequin / pommeau), sangle, étriers
	var cloth := _flat(Color(0.55, 0.12, 0.12), 0.9)
	var sad := _flat(Color(0.34, 0.18, 0.09), 0.6)
	_box(root, Vector3(0.7, 0.04, 0.78), Vector3(0, 1.545, -0.05), cloth)
	_box(root, Vector3(0.54, 0.07, 0.62), Vector3(0, 1.585, -0.05), sad)
	_box(root, Vector3(0.38, 0.12, 0.09), Vector3(0, 1.63, 0.24), sad)       # troussequin
	_box(root, Vector3(0.14, 0.12, 0.09), Vector3(0, 1.64, -0.33), sad)      # pommeau
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(0.03, 0.34, 0.06), Vector3(sx * 0.36, 1.3, -0.05), leather)    # étrivière
		_box(root, Vector3(0.07, 0.025, 0.1), Vector3(sx * 0.36, 1.12, -0.05), ring)      # étrier
		_box(root, Vector3(0.05, 0.55, 0.05), Vector3(sx * 0.345, 1.02, -0.05), leather)  # sangle
	# Rênes
	for sx in [-1.0, 1.0]:
		var rein := tube([Vector3(sx * 0.11, 1.35 + 0.4, -0.78 - 0.82), Vector3(sx * 0.15, 1.62, -1.0), Vector3(sx * 0.12, 1.66, -0.4)], [0.008, 0.008, 0.008], [0.008, 0.008, 0.008], _fill(Color(0.2, 0.1, 0.05), 3), 4)
		_mi(root, rein, _flat(Color(0.2, 0.1, 0.05), 0.7))

	return {"legs": legs, "knees": knees, "neck": neck, "tail": tail}
