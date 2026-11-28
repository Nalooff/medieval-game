class_name ProcBuildings
extends RefCounted
## Bâtiments procéduraux (placeholders) : maisons, puits, étals, tentes, ruines, château.
## Chaque fonction retourne un Node3D dont l'origine est au SOL, avec un StaticBody3D (couche 1).
## Si tu déposes des modèles dans assets/models/buildings/, VillageSpawner les utilise à la place.

static var _mats: Dictionary = {}


static func mat(color: Color, rough: float = 0.92) -> StandardMaterial3D:
	var key := "%s_%s" % [color.to_html(), rough]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	_mats[key] = m
	return m


static func _body(parent: Node3D) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = "Body"
	b.collision_layer = 1
	b.collision_mask = 0
	parent.add_child(b)
	return b


static func _col_box(body: StaticBody3D, size: Vector3, pos: Vector3, rot_y: float = 0.0) -> void:
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	cs.position = pos
	cs.rotation.y = rot_y
	body.add_child(cs)


static func _col_cyl(body: StaticBody3D, radius: float, height: float, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var s := CylinderShape3D.new()
	s.radius = radius
	s.height = height
	cs.shape = s
	cs.position = pos
	body.add_child(cs)


static func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _mesh(parent, bm, pos, material, rot)


static func _cyl(parent: Node3D, top_r: float, bottom_r: float, h: float, pos: Vector3, material: Material, seg: int = 12, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bottom_r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return _mesh(parent, c, pos, material, rot)


# ------------------------------------------------------------------ maison

## Porte sur la face +Z (gable). meta "door_local" = point devant la porte.
static func make_house(rng: RandomNumberGenerator, house_id: String = "", variant: int = -1, chest_tier: int = 0) -> Node3D:
	if VillageKit.available():
		return VillageKit.make_house(rng, house_id, variant, chest_tier)
	var root := Node3D.new()
	root.name = "House"
	var w := rng.randf_range(5.0, 7.5)
	var d := rng.randf_range(6.5, 10.0)
	var wh := rng.randf_range(2.6, 3.2)
	var rh := w * 0.5
	var walls := [Color(0.80, 0.74, 0.62), Color(0.62, 0.60, 0.56), Color(0.72, 0.62, 0.48)]
	var roofs := [Color(0.56, 0.44, 0.22), Color(0.50, 0.22, 0.16), Color(0.34, 0.30, 0.28)]
	var wall_m := mat(walls[rng.randi() % 3])
	var roof_m := mat(roofs[rng.randi() % 3])
	var wood_m := mat(Color(0.25, 0.17, 0.10))
	var glass_m := mat(Color(0.12, 0.16, 0.22), 0.3)
	var stone_m := mat(Color(0.5, 0.49, 0.47))

	_box(root, Vector3(w, wh, d), Vector3(0, wh * 0.5, 0), wall_m)
	# Poutres d'angle
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, Vector3(0.28, wh, 0.28), Vector3(sx * w * 0.5, wh * 0.5, sz * d * 0.5), wood_m)
	# Toit
	var prism := PrismMesh.new()
	prism.size = Vector3(w + 1.1, rh, d + 1.1)
	_mesh(root, prism, Vector3(0, wh + rh * 0.5, 0), roof_m)
	# Porte et fenêtres
	_box(root, Vector3(1.1, 2.0, 0.14), Vector3(0, 1.0, d * 0.5 + 0.02), wood_m)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(0.9, 0.9, 0.1), Vector3(sx * w * 0.32, 1.75, d * 0.5 + 0.02), glass_m)
		_box(root, Vector3(0.1, 0.9, 0.9), Vector3(sx * (w * 0.5 + 0.02), 1.75, 0.0), glass_m)
	# Cheminée
	_box(root, Vector3(0.7, rh + 1.3, 0.7), Vector3(w * 0.25, wh + rh * 0.45, -d * 0.25), stone_m)
	# Collision
	var body := _body(root)
	_col_box(body, Vector3(w, wh + rh * 0.55, d), Vector3(0, (wh + rh * 0.55) * 0.5, 0))
	root.set_meta("door_local", Vector3(0, 0, d * 0.5 + 1.8))
	root.set_meta("radius", maxf(w, d) * 0.6)
	return root


# ------------------------------------------------------------------ mobilier de village

static func make_well() -> Node3D:
	var root := Node3D.new()
	root.name = "Well"
	var stone_m := mat(Color(0.55, 0.54, 0.52))
	var wood_m := mat(Color(0.3, 0.2, 0.12))
	_cyl(root, 1.1, 1.2, 1.0, Vector3(0, 0.5, 0), stone_m, 14)
	var water := _cyl(root, 0.85, 0.85, 0.05, Vector3(0, 0.85, 0), mat(Color(0.05, 0.12, 0.2), 0.1), 14)
	water.name = "WellWater"
	_box(root, Vector3(0.15, 2.2, 0.15), Vector3(-1.0, 1.1, 0), wood_m)
	_box(root, Vector3(0.15, 2.2, 0.15), Vector3(1.0, 1.1, 0), wood_m)
	var prism := PrismMesh.new()
	prism.size = Vector3(2.8, 0.9, 1.8)
	_mesh(root, prism, Vector3(0, 2.6, 0), mat(Color(0.45, 0.2, 0.15)))
	var body := _body(root)
	_col_cyl(body, 1.2, 1.2, Vector3(0, 0.6, 0))
	return root


static func make_stall(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.name = "Stall"
	var wood_m := mat(Color(0.35, 0.24, 0.14))
	var cloth := [Color(0.7, 0.18, 0.15), Color(0.2, 0.35, 0.6), Color(0.75, 0.62, 0.2)]
	var cloth_m := mat(cloth[rng.randi() % 3])
	for sx in [-1.5, 1.5]:
		for sz in [-0.9, 0.9]:
			_box(root, Vector3(0.14, 2.4, 0.14), Vector3(sx, 1.2, sz), wood_m)
	_box(root, Vector3(3.6, 0.12, 2.4), Vector3(0, 2.45, 0), cloth_m, Vector3(0.12, 0, 0))
	_box(root, Vector3(3.0, 0.9, 0.9), Vector3(0, 0.45, 0.4), wood_m)
	for i in 5:
		var c := Color(0.8, 0.3, 0.2) if i % 2 == 0 else Color(0.85, 0.7, 0.3)
		_box(root, Vector3(0.3, 0.2, 0.3), Vector3(-1.1 + i * 0.55, 1.0, 0.4), mat(c))
	var body := _body(root)
	_col_box(body, Vector3(3.0, 1.0, 0.9), Vector3(0, 0.5, 0.4))
	return root


static func make_tent(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.name = "Tent"
	var colors := [Color(0.45, 0.32, 0.2), Color(0.35, 0.3, 0.25), Color(0.5, 0.15, 0.12)]
	var prism := PrismMesh.new()
	prism.size = Vector3(3.2, 2.2, 3.8)
	_mesh(root, prism, Vector3(0, 1.1, 0), mat(colors[rng.randi() % 3]))
	var body := _body(root)
	_col_box(body, Vector3(3.0, 1.6, 3.6), Vector3(0, 0.8, 0))
	return root


static func make_campfire() -> Node3D:
	var root := Node3D.new()
	root.name = "Campfire"
	var stone_m := mat(Color(0.35, 0.34, 0.33))
	for i in 8:
		var a := float(i) / 8.0 * TAU
		_box(root, Vector3(0.3, 0.25, 0.3), Vector3(cos(a) * 0.7, 0.12, sin(a) * 0.7), stone_m, Vector3(0, a, 0))
	_box(root, Vector3(0.12, 0.12, 1.0), Vector3(0, 0.2, 0), mat(Color(0.2, 0.12, 0.08)), Vector3(0, 0.6, 0))
	_box(root, Vector3(0.12, 0.12, 1.0), Vector3(0, 0.22, 0), mat(Color(0.2, 0.12, 0.08)), Vector3(0, -0.6, 0))
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.25
	fm.height = 0.6
	flame.mesh = fm
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color(1.0, 0.6, 0.2)
	flame.material_override = flame_mat
	flame.position = Vector3(0, 0.45, 0)
	root.add_child(flame)
	var light := FlickerLight.new()
	light.position = Vector3(0, 1.0, 0)
	light.base_energy = 2.2
	root.add_child(light)
	return root


static func make_torch_post(night_only: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "TorchPost"
	_box(root, Vector3(0.14, 2.6, 0.14), Vector3(0, 1.3, 0), mat(Color(0.3, 0.2, 0.12)))
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.12
	fm.height = 0.3
	flame.mesh = fm
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color(1.0, 0.65, 0.25)
	flame.material_override = flame_mat
	flame.position = Vector3(0, 2.75, 0)
	root.add_child(flame)
	var light := FlickerLight.new()
	light.position = Vector3(0, 3.0, 0)
	light.only_at_night = night_only
	light.base_energy = 1.4
	root.add_child(light)
	return root


static func make_haystack() -> Node3D:
	var root := Node3D.new()
	root.name = "Haystack"
	_cyl(root, 0.4, 1.3, 2.0, Vector3(0, 1.0, 0), mat(Color(0.75, 0.62, 0.28)), 10)
	var body := _body(root)
	_col_cyl(body, 1.2, 2.0, Vector3(0, 1.0, 0))
	return root


# ------------------------------------------------------------------ ruines

static func make_ruin(rng: RandomNumberGenerator, radius: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Ruin"
	var stone_m: Material = mat(Color(0.48, 0.47, 0.44))
	var moss_m: Material = mat(Color(0.34, 0.4, 0.28))
	if VillageKit.available():
		stone_m = VillageKit.tex_mat("T_Brick", 0.3, Color(0.82, 0.8, 0.76))
		moss_m = VillageKit.tex_mat("T_Brick", 0.3, Color(0.56, 0.66, 0.46))
	var body := _body(root)
	var n := 7
	for i in n:
		var a := float(i) / n * TAU + rng.randf_range(-0.2, 0.2)
		var r := radius * rng.randf_range(0.55, 0.8)
		var h := rng.randf_range(1.5, 5.5)
		var wlen := rng.randf_range(4.0, 7.0)
		var p := Vector3(cos(a) * r, h * 0.5, sin(a) * r)
		var yaw := -a + PI * 0.5
		_box(root, Vector3(wlen, h, 0.9), p, stone_m if i % 3 != 0 else moss_m, Vector3(0, yaw, 0))
		_col_box(body, Vector3(wlen, h, 0.9), p, yaw)
	for i in 4:
		var a2 := rng.randf() * TAU
		var r2 := radius * rng.randf_range(0.2, 0.7)
		var ch := rng.randf_range(2.0, 4.5)
		var pos := Vector3(cos(a2) * r2, ch * 0.5, sin(a2) * r2)
		_cyl(root, 0.45, 0.55, ch, pos, stone_m, 10)
		_col_cyl(body, 0.55, ch, pos)
	for i in 14:
		var a3 := rng.randf() * TAU
		var r3 := radius * rng.randf_range(0.1, 0.9)
		var s := rng.randf_range(0.3, 0.9)
		_box(root, Vector3(s, s * 0.6, s), Vector3(cos(a3) * r3, s * 0.3, sin(a3) * r3), stone_m, Vector3(rng.randf(), rng.randf() * TAU, rng.randf()))
	return root


# ------------------------------------------------------------------ château
## Origine = centre de la cour, au sol. Porte au sud (+Z). Environ 90 m x 90 m.
static func make_castle(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.name = "Castle"
	var stone_m: Material = mat(Color(0.56, 0.55, 0.52))
	var dark_m: Material = mat(Color(0.42, 0.41, 0.40))
	var roof_m: Material = mat(Color(0.25, 0.28, 0.38))
	var red_m := mat(Color(0.6, 0.1, 0.1))
	if VillageKit.available():
		stone_m = VillageKit.tex_mat("T_Brick", 0.22, Color(0.95, 0.94, 0.92))
		dark_m = VillageKit.tex_mat("T_Brick", 0.22, Color(0.72, 0.72, 0.74))
		roof_m = VillageKit.tex_mat("T_RoundTiles", 0.5, Color(0.55, 0.62, 0.8))
	var body := _body(root)
	var H := 42.0
	var wall_h := 9.0
	var wall_t := 3.0

	# Courtines
	_castle_wall(root, body, Vector3(2.0 * H + 6.0, wall_h, wall_t), Vector3(0, wall_h * 0.5, -H), stone_m)   # nord
	_castle_wall(root, body, Vector3(wall_t, wall_h, 2.0 * H), Vector3(H, wall_h * 0.5, 0), stone_m)           # est
	_castle_wall(root, body, Vector3(wall_t, wall_h, 2.0 * H), Vector3(-H, wall_h * 0.5, 0), stone_m)          # ouest
	var seg_len := H - 2.0
	var seg_x := (H + 3.0 + 5.0) * 0.5
	_castle_wall(root, body, Vector3(seg_len, wall_h, wall_t), Vector3(-seg_x, wall_h * 0.5, H), stone_m)     # sud gauche
	_castle_wall(root, body, Vector3(seg_len, wall_h, wall_t), Vector3(seg_x, wall_h * 0.5, H), stone_m)      # sud droite
	# Linteau au-dessus de la porte
	_box(root, Vector3(10.0, 3.0, wall_t), Vector3(0, wall_h - 1.5, H), dark_m)
	_col_box(body, Vector3(10.0, 3.0, wall_t), Vector3(0, wall_h - 1.5, H))

	# Tours d'angle + tours de porte
	for corner in [Vector2(-H, -H), Vector2(H, -H), Vector2(-H, H), Vector2(H, H)]:
		_castle_tower(root, body, Vector3(corner.x, 0, corner.y), 5.5, 15.0, dark_m, roof_m)
	for gx in [-9.0, 9.0]:
		_castle_tower(root, body, Vector3(gx, 0, H), 4.0, 12.0, dark_m, roof_m)

	# Donjon
	var kc := Vector3(0, 0, -16)
	_box(root, Vector3(24, 26, 22), kc + Vector3(0, 13, 0), stone_m)
	_col_box(body, Vector3(24, 26, 22), kc + Vector3(0, 13, 0))
	for t in [Vector2(-12, -11), Vector2(12, -11), Vector2(-12, 11), Vector2(12, 11)]:
		_castle_tower(root, body, kc + Vector3(t.x, 0, t.y), 3.2, 32.0, dark_m, roof_m)
	var roof := CylinderMesh.new()
	roof.top_radius = 0.0
	roof.bottom_radius = 19.0
	roof.height = 9.0
	roof.radial_segments = 4
	roof.rings = 1
	_mesh(root, roof, kc + Vector3(0, 30.5, 0), roof_m, Vector3(0, PI * 0.25, 0))
	# Bannières
	for bx in [-5.0, 5.0]:
		_box(root, Vector3(2.2, 7.0, 0.12), kc + Vector3(bx, 15.0, 11.1), red_m)

	# Bâtiments de la cour
	var spots := [Vector3(-26, 0, 10), Vector3(26, 0, 10), Vector3(28, 0, -22), Vector3(-28, 0, -22)]
	for i in spots.size():
		var house := make_house(rng, "castle_h%d" % i)
		house.position = spots[i]
		house.rotation.y = rng.randf_range(-0.3, 0.3) + (PI if spots[i].x < 0.0 and i > 1 else 0.0)
		house.name = "CourtHouse%d" % i
		root.add_child(house)
	var well := make_well()
	well.position = Vector3(0, 0, 14)
	root.add_child(well)
	for tp in [Vector3(-6, 0, H + 3), Vector3(6, 0, H + 3), Vector3(-6, 0, 24), Vector3(6, 0, 24)]:
		var torch := make_torch_post(true)
		torch.position = tp
		root.add_child(torch)
	root.set_meta("gate_local", Vector3(0, 0, H + 6.0))
	root.set_meta("radius", 60.0)
	return root


static func _castle_wall(root: Node3D, body: StaticBody3D, size: Vector3, pos: Vector3, material: Material) -> void:
	_box(root, size, pos, material)
	_col_box(body, size, pos)
	# Créneaux : une rangée de merlons sur le dessus
	var along_x := size.x > size.z
	var length := size.x if along_x else size.z
	var count := int(length / 2.4)
	for i in count:
		var off := -length * 0.5 + (float(i) + 0.5) * (length / count)
		var p := pos + Vector3(off if along_x else 0.0, size.y * 0.5 + 0.5, 0.0 if along_x else off)
		_box(root, Vector3(1.0, 1.0, size.z * 0.9) if along_x else Vector3(size.x * 0.9, 1.0, 1.0), p, material)


static func _castle_tower(root: Node3D, body: StaticBody3D, base: Vector3, radius: float, height: float, wall_m: Material, roof_m: Material) -> void:
	_cyl(root, radius, radius * 1.05, height, base + Vector3(0, height * 0.5, 0), wall_m, 14)
	_col_cyl(body, radius, height, base + Vector3(0, height * 0.5, 0))
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius * 1.25
	cone.height = radius * 1.6
	cone.radial_segments = 14
	cone.rings = 1
	_mesh(root, cone, base + Vector3(0, height + radius * 0.8, 0), roof_m)
