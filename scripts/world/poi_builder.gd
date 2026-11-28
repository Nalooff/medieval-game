class_name PoiBuilder
extends RefCounted
## Construit les points d'intérêt du monde (voir WorldGen.POI_TYPES) : sanctuaire au bord des routes, cercle de
## pierres, camp de voyageur / colporteur, ferme abandonnée, belvédère, cache enterrée, repaire de bandits.
## Matériaux : textures du Medieval Village MegaKit (Quaternius) ; rochers / buissons / fleurs : Ultimate Stylized Nature.
## Chaque fonction construit sous `root` (origine = centre du site, au niveau du sol aplani).

static func build(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary, wg: WorldGen) -> void:
	match String(site["type"]):
		"shrine": _shrine(site, root, rng, wg)
		"stones": _stones(site, root, rng, wg)
		"camp": _camp(site, root, rng, info, wg)
		"farm": _farm(site, root, rng, wg)
		"lookout": _lookout(site, root, rng, wg)
		"treasure": _treasure(site, root, rng, wg)
		"bandits": _bandits(site, root, rng, info, wg)


# ------------------------------------------------------------------ matériaux et aides

static func _stone(tint: Color = Color(0.86, 0.84, 0.8)) -> Material:
	if VillageKit.available():
		return VillageKit.tex_mat("T_Brick", 0.3, tint)
	return ProcBuildings.mat(Color(0.5, 0.5, 0.48) * tint)


static func _wood(tint: Color = Color(0.6, 0.42, 0.28)) -> Material:
	if VillageKit.available():
		return VillageKit.wood_mat(tint)
	return ProcBuildings.mat(tint * 0.7)


static func _tiles(tint: Color = Color(0.9, 0.9, 0.9)) -> Material:
	if VillageKit.available():
		return VillageKit.tex_mat("T_RoundTiles", 0.5, tint)
	return ProcBuildings.mat(Color(0.6, 0.25, 0.18))


static func _cloth(c: Color) -> Material:
	return ProcBuildings.mat(c, 0.95)


static func _ground_y(wg: WorldGen, root: Node3D, local: Vector3) -> float:
	var g := root.to_global(local)
	return wg.height_at(g.x, g.z) - root.global_position.y


static func _static_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, scale_v: Vector3, rot_y: float, tilt: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale_v
	mi.rotation = Vector3(tilt.x, rot_y, tilt.z)
	parent.add_child(mi)
	return mi


## Rochers, buissons et fleurs Quaternius répartis en couronne (décor naturel autour du lieu).
static func _decor(root: Node3D, rng: RandomNumberGenerator, wg: WorldGen, inner: float, outer: float, bushes: int, flowers: int, rocks: int) -> void:
	if not NatureLib.available():
		return
	var plan := [["bush", bushes, 1.3, 0.8, 1.4], ["flower", flowers, 1.1, 0.8, 1.4], ["rock", rocks, 1.3, 0.7, 1.8]]
	for entry in plan:
		var kind: String = entry[0]
		for i in int(entry[1]):
			var a := rng.randf() * TAU
			var r := rng.randf_range(inner, outer)
			var lp := Vector3(cos(a) * r, 0.0, sin(a) * r)
			lp.y = _ground_y(wg, root, lp) - 0.05
			var mesh := NatureLib.variant_mesh(kind, rng.randi() % NatureLib.variant_count(kind))
			if mesh == null:
				continue
			var k: float = float(entry[2]) * rng.randf_range(float(entry[3]), float(entry[4]))
			_static_mesh(root, mesh, lp, Vector3(k, k * rng.randf_range(0.8, 1.2), k), rng.randf() * TAU)


static func _interact(root: Node3D, kind: String, poi_id: String, pos: Vector3, prompt: String) -> void:
	var o := PoiObject.new()
	o.name = "Interact_" + kind
	o.position = pos
	o.setup(kind, poi_id, prompt)
	root.add_child(o)


static func _sit_log(root: Node3D, body: StaticBody3D, pos: Vector3, rot_y: float) -> void:
	ProcBuildings._cyl(root, 0.16, 0.16, 1.5, pos + Vector3(0, 0.18, 0), _wood(Color(0.5, 0.36, 0.24)), 8, Vector3(0, rot_y, PI / 2.0))
	ProcBuildings._col_box(body, Vector3(1.5, 0.4, 0.4), pos + Vector3(0, 0.2, 0), rot_y)


static func _barrel(root: Node3D, body: StaticBody3D, pos: Vector3) -> void:
	var wd := _wood(Color(0.42, 0.28, 0.18))
	ProcBuildings._cyl(root, 0.34, 0.34, 0.85, pos + Vector3(0, 0.425, 0), wd, 12)
	for by in [0.2, 0.65]:
		ProcBuildings._cyl(root, 0.355, 0.355, 0.05, pos + Vector3(0, by, 0), ProcBuildings.mat(Color(0.14, 0.14, 0.15)), 12)
	ProcBuildings._col_cyl(body, 0.36, 0.85, pos + Vector3(0, 0.425, 0))


static func _crate(root: Node3D, body: StaticBody3D, pos: Vector3, rot_y: float, scale_k: float = 0.8) -> void:
	if VillageKit.available():
		var c := VillageKit.inst("Prop_Crate")
		if c != null:
			c.position = pos
			c.rotation.y = rot_y
			c.scale = Vector3.ONE * scale_k
			root.add_child(c)
			ProcBuildings._col_box(body, Vector3.ONE * 1.0 * scale_k, pos + Vector3(0, 0.5 * scale_k, 0), rot_y)
			return
	ProcBuildings._box(root, Vector3.ONE * 0.8 * scale_k, pos + Vector3(0, 0.4 * scale_k, 0), _wood(), Vector3(0, rot_y, 0))
	ProcBuildings._col_box(body, Vector3.ONE * 0.8 * scale_k, pos + Vector3(0, 0.4 * scale_k, 0), rot_y)


static func _banner(root: Node3D, pos: Vector3, color: Color, height: float = 3.2) -> void:
	ProcBuildings._cyl(root, 0.05, 0.06, height, pos + Vector3(0, height * 0.5, 0), _wood(Color(0.4, 0.3, 0.2)), 6)
	ProcBuildings._box(root, Vector3(0.04, 1.0, 0.8), pos + Vector3(0, height - 0.7, 0.45), _cloth(color))


# ------------------------------------------------------------------ sanctuaire

static func _shrine(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, wg: WorldGen) -> void:
	var stone := _stone()
	var dark := _stone(Color(0.62, 0.6, 0.58))
	var body := ProcBuildings._body(root)
	ProcBuildings._cyl(root, 2.6, 2.75, 0.3, Vector3(0, 0.15, 0), stone, 12)
	ProcBuildings._col_cyl(body, 2.75, 0.3, Vector3(0, 0.15, 0))
	# quatre piliers + toit pyramidal de tuiles
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			ProcBuildings._box(root, Vector3(0.36, 2.7, 0.36), Vector3(sx * 1.7, 1.65, sz * 1.7), stone)
			ProcBuildings._col_box(body, Vector3(0.36, 2.7, 0.36), Vector3(sx * 1.7, 1.65, sz * 1.7))
	for a in [0.0, PI / 2.0]:
		for off in [-1.7, 1.7]:
			var v := Vector3(3.8, 0.22, 0.3) if a == 0.0 else Vector3(0.3, 0.22, 3.8)
			var pos := Vector3(0, 3.1, off) if a == 0.0 else Vector3(off, 3.1, 0)
			ProcBuildings._box(root, v, pos, _wood(Color(0.5, 0.36, 0.24)))
	ProcBuildings._cyl(root, 0.05, 3.1, 1.4, Vector3(0, 3.9, 0), _tiles(), 4, Vector3(0, PI / 4.0, 0))
	# autel, statue et offrandes
	ProcBuildings._box(root, Vector3(1.1, 0.85, 0.7), Vector3(0, 0.72, -0.5), dark)
	ProcBuildings._col_box(body, Vector3(1.1, 0.85, 0.7), Vector3(0, 0.72, -0.5))
	ProcBuildings._box(root, Vector3(0.36, 0.9, 0.28), Vector3(0, 1.6, -0.7), stone)
	var head := SphereMesh.new()
	head.radius = 0.15
	head.height = 0.3
	ProcBuildings._mesh(root, head, Vector3(0, 2.2, -0.7), stone)
	ProcBuildings._cyl(root, 0.24, 0.15, 0.1, Vector3(0.3, 1.19, -0.35), ProcBuildings.mat(Color(0.75, 0.6, 0.25), 0.4), 10)
	for cx in [-0.35, 0.0]:
		ProcBuildings._cyl(root, 0.03, 0.03, 0.16, Vector3(cx, 1.23, -0.3), _cloth(Color(0.92, 0.88, 0.78)), 6)
	var glow := FlickerLight.new()
	glow.position = Vector3(-0.15, 1.7, 0.2)
	glow.only_at_night = true
	glow.base_energy = 1.1
	root.add_child(glow)
	glow.omni_range = 8.0
	glow.light_color = Color(1.0, 0.82, 0.5)
	_interact(root, "shrine", String(site["id"]), Vector3(0, 0.3, 1.5), "Prier")
	_decor(root, rng, wg, 3.2, 8.0, 3, 10, 2)


# ------------------------------------------------------------------ cercle de pierres

static func _stones(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, wg: WorldGen) -> void:
	var body := ProcBuildings._body(root)
	var n := 9
	var ring := float(site["radius"]) * 0.55
	if NatureLib.available():
		for i in n:
			var a := float(i) / n * TAU + rng.randf_range(-0.12, 0.12)
			var lp := Vector3(cos(a) * ring, 0.0, sin(a) * ring)
			lp.y = _ground_y(wg, root, lp) - 0.25
			var mesh := NatureLib.model_mesh("Rock_%d" % (1 + i % 5))
			if mesh != null:
				var h := rng.randf_range(3.0, 4.6)
				_static_mesh(root, mesh, lp, Vector3(1.5, h, 1.5), rng.randf() * TAU, Vector3(rng.randf_range(-0.06, 0.06), 0, rng.randf_range(-0.06, 0.06)))
			ProcBuildings._col_cyl(body, 0.95, 3.4, lp + Vector3(0, 1.7, 0))
		var altar := NatureLib.model_mesh("Rock_3")
		if altar != null:
			_static_mesh(root, altar, Vector3(0, -0.2, 0), Vector3(2.4, 0.95, 2.4), rng.randf() * TAU)
	else:
		for i in n:
			var a2 := float(i) / n * TAU
			ProcBuildings._box(root, Vector3(1.2, 3.6, 1.0), Vector3(cos(a2) * ring, 1.8, sin(a2) * ring), _stone(Color(0.7, 0.7, 0.68)), Vector3(0, a2, 0))
			ProcBuildings._col_cyl(body, 0.8, 3.4, Vector3(cos(a2) * ring, 1.7, sin(a2) * ring))
		ProcBuildings._box(root, Vector3(2.0, 0.9, 2.0), Vector3(0, 0.45, 0), _stone(Color(0.7, 0.7, 0.68)))
	ProcBuildings._col_cyl(body, 1.3, 0.9, Vector3(0, 0.45, 0))
	# disque de runes lumineuses sur l'autel
	var rune := ProcBuildings._cyl(root, 1.0, 1.0, 0.03, Vector3(0, 0.95, 0), _glow(Color(0.3, 0.85, 1.0)), 16)
	rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glow := FlickerLight.new()
	glow.position = Vector3(0, 1.6, 0)
	glow.only_at_night = true
	glow.base_energy = 1.0
	glow.flicker = 0.1
	root.add_child(glow)
	glow.omni_range = 12.0
	glow.light_color = Color(0.4, 0.85, 1.0)
	_interact(root, "menhir", String(site["id"]), Vector3(0, 0.5, 1.6), "Toucher la pierre ancienne")
	_decor(root, rng, wg, ring + 2.5, ring + 8.0, 4, 8, 3)


static func _glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 2.2
	return m


# ------------------------------------------------------------------ camp de voyageur / colporteur

static func _camp(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary, wg: WorldGen) -> void:
	var body := ProcBuildings._body(root)
	root.add_child(ProcBuildings.make_campfire())
	var idx := int(String(site["id"]).get_slice("_", 2))
	for i in 2:
		var ang := float(i) * 2.4 + 0.6 + float(idx)
		var tent := ProcBuildings.make_tent(rng)
		tent.position = Vector3(cos(ang) * 5.6, 0.0, sin(ang) * 5.6)
		tent.position.y = _ground_y(wg, root, tent.position)
		tent.rotation.y = -ang
		tent.scale = Vector3.ONE * 0.85
		root.add_child(tent)
	for i in 3:
		var a := float(i) / 3.0 * TAU + 0.4
		_sit_log(root, body, Vector3(cos(a) * 2.3, 0, sin(a) * 2.3), -a + PI / 2.0)
	_crate(root, body, Vector3(-3.4, 0, -2.6), 0.4)
	_crate(root, body, Vector3(-3.9, 0, -1.6), 1.1, 0.65)
	_barrel(root, body, Vector3(-2.8, 0, -3.6))
	if idx % 2 == 1 and VillageKit.available():
		# Colporteur : une charrette de marchandises
		var wagon := VillageKit.make_prop("Prop_Wagon", true)
		if wagon != null:
			wagon.position = Vector3(-6.5, 0, 3.0)
			wagon.rotation.y = 0.5
			root.add_child(wagon)
	# couchage
	ProcBuildings._box(root, Vector3(0.85, 0.12, 1.9), Vector3(3.3, 0.06, 2.0), _cloth(Color(0.5, 0.3, 0.2)), Vector3(0, 0.5, 0))
	_interact(root, "rest", String(site["id"]), Vector3(0, 0.3, 0), "Se réchauffer près du feu")
	info["camp"] = [root.global_position]
	_decor(root, rng, wg, 6.5, 12.0, 4, 6, 2)


# ------------------------------------------------------------------ ferme abandonnée

static func _farm(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, wg: WorldGen) -> void:
	var body := ProcBuildings._body(root)
	var plan: Array = wg.house_plans.get(String(site["id"]), [])
	var yaw := 0.0
	var hw := 4.0
	var hd := 5.0
	if not plan.is_empty():
		var hp: Dictionary = plan[0]
		yaw = float(hp["yaw"])
		hw = float(hp["hw"]) - VillageLayout.MARGIN
		hd = float(hp["hd"]) - VillageLayout.MARGIN
		var house := ProcBuildings.make_house(rng, String(site["id"]) + "_h1", int(hp["variant"]), 1)   # coffres de valeur
		house.rotation.y = yaw
		root.add_child(house)
	var basis := Basis(Vector3.UP, yaw)
	# enclos : clôture partielle (abandonnée) tout autour de la maison, ouverte côté porte
	if VillageKit.available():
		var seg := maxf(VillageKit.module_aabb("Prop_WoodenFence_Single").size.x, 1.5)
		var ax := hw + 5.5
		var az := hd + 5.5
		var perimeter: Array = []
		var x := -ax
		while x < ax:
			perimeter.append([Vector3(x + seg * 0.5, 0, -az), 0.0])
			if absf(x + seg * 0.5) > 2.2:       # ouverture devant la porte (+Z local)
				perimeter.append([Vector3(x + seg * 0.5, 0, az), 0.0])
			x += seg
		var z := -az
		while z < az:
			perimeter.append([Vector3(-ax, 0, z + seg * 0.5), PI / 2.0])
			perimeter.append([Vector3(ax, 0, z + seg * 0.5), PI / 2.0])
			z += seg
		for e in perimeter:
			if rng.randf() < 0.3:
				continue        # morceau manquant
			var f := VillageKit.make_prop("Prop_WoodenFence_Single", true)
			if f == null:
				break
			var lp: Vector3 = basis * (e[0] as Vector3)
			lp.y = _ground_y(wg, root, lp)
			f.position = lp
			f.rotation = Vector3(rng.randf_range(-0.05, 0.05), yaw + float(e[1]), rng.randf_range(-0.05, 0.05))
			root.add_child(f)
		# charrette cassée devant la maison
		var wagon := VillageKit.make_prop("Prop_Wagon", true)
		if wagon != null:
			var wp: Vector3 = basis * Vector3(-5.0, 0, hd + 3.5)
			wp.y = _ground_y(wg, root, wp)
			wagon.position = wp
			wagon.rotation = Vector3(0.0, yaw + 0.6, 0.22)
			root.add_child(wagon)
	# meules de foin, puits
	for i in 2:
		var hay := ProcBuildings.make_haystack()
		var hp2: Vector3 = basis * Vector3(6.0 + float(i) * 3.2, 0, -hd - 1.5 + float(i))
		hp2.y = _ground_y(wg, root, hp2)
		hay.position = hp2
		root.add_child(hay)
	var well := ProcBuildings.make_well()
	var wl: Vector3 = basis * Vector3(-hw - 4.0, 0, 1.0)
	wl.y = _ground_y(wg, root, wl)
	well.position = wl
	root.add_child(well)
	# végétation qui reprend ses droits
	_decor(root, rng, wg, 5.0, float(site["radius"]) + 4.0, 9, 14, 4)
	var _unused := body


# ------------------------------------------------------------------ belvédère

static func _lookout(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, wg: WorldGen) -> void:
	var body := ProcBuildings._body(root)
	var wd := _wood(Color(0.62, 0.45, 0.3))
	var wdd := _wood(Color(0.45, 0.32, 0.22))
	var H := 1.6
	# plate-forme, poteaux
	ProcBuildings._box(root, Vector3(4.6, 0.22, 4.6), Vector3(0, H, 0), wd)
	ProcBuildings._col_box(body, Vector3(4.6, 0.22, 4.6), Vector3(0, H, 0))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			ProcBuildings._box(root, Vector3(0.28, H + 0.1, 0.28), Vector3(sx * 2.1, (H + 0.1) * 0.5, sz * 2.1), wdd)
			ProcBuildings._box(root, Vector3(0.12, 1.0, 0.12), Vector3(sx * 2.15, H + 0.6, sz * 2.15), wdd)
	# garde-corps sur 3 côtés (côté +Z = escalier)
	for rail_y in [H + 0.55, H + 1.05]:
		ProcBuildings._box(root, Vector3(4.7, 0.07, 0.07), Vector3(0, rail_y, -2.15), wdd)
		ProcBuildings._box(root, Vector3(0.07, 0.07, 4.7), Vector3(-2.15, rail_y, 0), wdd)
		ProcBuildings._box(root, Vector3(0.07, 0.07, 4.7), Vector3(2.15, rail_y, 0), wdd)
	ProcBuildings._col_box(body, Vector3(4.6, 1.2, 0.15), Vector3(0, H + 0.7, -2.15))
	ProcBuildings._col_box(body, Vector3(0.15, 1.2, 4.6), Vector3(-2.15, H + 0.7, 0))
	ProcBuildings._col_box(body, Vector3(0.15, 1.2, 4.6), Vector3(2.15, H + 0.7, 0))
	# escalier (marches visibles + rampe de collision)
	for i in 5:
		ProcBuildings._box(root, Vector3(1.5, 0.3, 0.62), Vector3(0, 0.15 + float(i) * 0.3, 2.2 + (4.0 - float(i)) * 0.62 + 0.31), wd)
	var run := 5.0 * 0.62
	var ang := atan2(H, run + 0.3)
	var length := sqrt(H * H + (run + 0.3) * (run + 0.3))
	var ramp := CollisionShape3D.new()
	var rs := BoxShape3D.new()
	rs.size = Vector3(1.5, 0.25, length)
	ramp.shape = rs
	ramp.position = Vector3(0, H * 0.5 - 0.1, 2.3 + run * 0.5)
	ramp.rotation.x = ang
	body.add_child(ramp)
	# banc, bannière
	ProcBuildings._box(root, Vector3(1.6, 0.1, 0.4), Vector3(-0.8, H + 0.55, -1.8), wd)
	ProcBuildings._box(root, Vector3(1.6, 0.35, 0.08), Vector3(-0.8, H + 0.3, -1.8), wdd)
	_banner(root, Vector3(-2.1, H + 0.1, -2.1), Color(0.7, 0.12, 0.12), 3.4)
	# longue-vue sur trépied
	var metal := ProcBuildings.mat(Color(0.65, 0.55, 0.3), 0.35)
	for k in 3:
		var a := float(k) / 3.0 * TAU
		ProcBuildings._cyl(root, 0.02, 0.025, 1.0, Vector3(1.2 + cos(a) * 0.18, H + 0.62, 0.6 + sin(a) * 0.18), wdd, 5, Vector3(sin(a) * 0.3, 0, -cos(a) * 0.3))
	ProcBuildings._cyl(root, 0.06, 0.08, 0.9, Vector3(1.2, H + 1.25, 0.6), metal, 8, Vector3(0.45, 0.4, 0))
	_interact(root, "telescope", String(site["id"]), Vector3(1.2, H + 0.5, 0.6), "Observer l'horizon")
	# panneau indicateur au pied de l'escalier
	ProcBuildings._cyl(root, 0.06, 0.07, 1.8, Vector3(2.4, 0.9, 4.4), wdd, 6)
	ProcBuildings._box(root, Vector3(0.9, 0.22, 0.05), Vector3(2.4, 1.6, 4.4), wd, Vector3(0, 0.2, 0))
	ProcBuildings._box(root, Vector3(0.8, 0.2, 0.05), Vector3(2.4, 1.3, 4.4), wd, Vector3(0, -0.25, 0))
	_interact(root, "signpost", String(site["id"]), Vector3(2.4, 0.5, 4.2), "Lire le panneau")
	_decor(root, rng, wg, 5.5, 12.0, 3, 8, 4)


# ------------------------------------------------------------------ cache enterrée

static func _treasure(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, wg: WorldGen) -> void:
	var dirt := ProcBuildings.mat(Color(0.34, 0.24, 0.15), 1.0)
	var mound := SphereMesh.new()
	mound.radius = 1.6
	mound.height = 3.2
	mound.radial_segments = 14
	mound.rings = 6
	ProcBuildings._mesh(root, mound, Vector3(0, -0.05, 0.2), dirt).scale = Vector3(1.0, 0.18, 1.0)
	# dalle gravée d'une croix
	var slab := ProcBuildings._box(root, Vector3(1.2, 0.14, 0.85), Vector3(1.9, 0.06, 0.9), _stone(Color(0.7, 0.7, 0.68)), Vector3(0, 0.5, 0.04))
	slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ProcBuildings.mat(Color(0.12, 0.1, 0.08))
	ProcBuildings._box(root, Vector3(0.7, 0.02, 0.07), Vector3(1.9, 0.14, 0.9), ink, Vector3(0, 0.5 + 0.78, 0.04))
	ProcBuildings._box(root, Vector3(0.7, 0.02, 0.07), Vector3(1.9, 0.14, 0.9), ink, Vector3(0, 0.5 - 0.78, 0.04))
	# pelle plantée
	ProcBuildings._cyl(root, 0.03, 0.03, 1.2, Vector3(-1.7, 0.6, 0.6), _wood(Color(0.5, 0.36, 0.24)), 5, Vector3(0.25, 0, 0.1))
	ProcBuildings._box(root, Vector3(0.22, 0.3, 0.03), Vector3(-1.7, 0.12, 0.45), ProcBuildings.mat(Color(0.35, 0.35, 0.38), 0.5), Vector3(0.25, 0, 0.1))
	# le coffre, à demi enterré
	var chest := LootChest.new()
	chest.name = "BuriedChest"
	chest.position = Vector3(0, -0.04, 0.15)
	chest.rotation.y = rng.randf_range(-0.6, 0.6)
	chest.setup(String(site["id"]) + "_c0", 1)
	root.add_child(chest)
	_decor(root, rng, wg, 2.5, 6.0, 4, 4, 3)


# ------------------------------------------------------------------ repaire de bandits

static func _bandits(site: Dictionary, root: Node3D, rng: RandomNumberGenerator, info: Dictionary, wg: WorldGen) -> void:
	var body := ProcBuildings._body(root)
	root.add_child(ProcBuildings.make_campfire())
	for i in 3:
		var ang := float(i) / 3.0 * TAU + rng.randf() * 0.5
		var tent := ProcBuildings.make_tent(rng)
		tent.position = Vector3(cos(ang) * 6.5, 0.0, sin(ang) * 6.5)
		tent.position.y = _ground_y(wg, root, tent.position)
		tent.rotation.y = -ang
		tent.scale = Vector3.ONE * 0.85
		root.add_child(tent)
	for i in 3:
		var a := float(i) / 3.0 * TAU + 0.9
		_sit_log(root, body, Vector3(cos(a) * 2.4, 0, sin(a) * 2.4), -a + PI / 2.0)
	_crate(root, body, Vector3(3.6, 0, -2.4), 0.3)
	_crate(root, body, Vector3(4.3, 0, -1.4), 1.0, 0.65)
	_barrel(root, body, Vector3(-3.5, 0, 2.5))
	_barrel(root, body, Vector3(-4.2, 0, 3.3))
	_banner(root, Vector3(0, 0, -8.5), Color(0.25, 0.05, 0.05), 3.8)
	# le butin du repaire
	var chest := LootChest.new()
	chest.name = "LootChest"
	chest.position = Vector3(4.6, 0, 1.2)
	chest.rotation.y = -PI / 2.0 - 0.3
	chest.setup(String(site["id"]) + "_c0", 1)
	root.add_child(chest)
	info["camp"] = [root.global_position]
	_decor(root, rng, wg, 8.0, 15.0, 4, 2, 4)
