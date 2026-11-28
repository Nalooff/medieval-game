class_name VegBuilder
extends RefCounted
## Calcul (THREAD-SAFE) de la végétation d'un chunk. N'appelle que WorldGen (lecture seule) :
## aucun accès au SceneTree ni à Terrain3D. Retourne des buffers de transformations prêts pour
## MultiMesh.buffer (12 floats par instance) afin que le thread principal n'ait presque rien à faire.

const CHUNK := 128.0
const GRASS_CELL := 32.0
## Espacement moyen des touffes d'herbe (m) : plus petit = plus dense. Réglé par ChunkManager selon la qualité.
static var grass_step := 0.55
## Vrai si les modèles Quaternius sont présents (fixé par ChunkManager sur le thread principal).
static var use_nature := false
## Réglages de qualité (fixés par ChunkManager) : proportion d'arbres conservés, fleurs activées.
static var density_scale := 1.0
static var flowers_enabled := true


static func chunk_origin(cell: Vector2i, size: float) -> Vector2:
	return Vector2(WorldGen.WORLD_MIN + cell.x * size, WorldGen.WORLD_MIN + cell.y * size)


## Écrit une instance (rotation yaw, échelle s horizontale, sy verticale) dans le buffer.
static func _push(buf: PackedFloat32Array, pos: Vector3, yaw: float, s: float, sy: float) -> void:
	var c := cos(yaw)
	var sn := sin(yaw)
	buf.append(c * s)
	buf.append(0.0)
	buf.append(sn * s)
	buf.append(pos.x)
	buf.append(0.0)
	buf.append(sy)
	buf.append(0.0)
	buf.append(pos.y)
	buf.append(-sn * s)
	buf.append(0.0)
	buf.append(c * s)
	buf.append(pos.z)


## Ajoute une instance à la variante `kind`_N (choisie au hasard) du dictionnaire de groupes.
static func _push_variant(groups: Dictionary, kind: String, rng: RandomNumberGenerator, pos: Vector3, yaw: float, s: float, sy: float) -> void:
	var key := "%s_%d" % [kind, rng.randi() % NatureLib.variant_count(kind)]
	var arr: PackedFloat32Array = groups.get(key, PackedFloat32Array())
	_push(arr, pos, yaw, s, sy)
	groups[key] = arr


## Arbres + rochers (+ buissons et fleurs avec les modèles Quaternius) d'un chunk de 128 m.
## Retourne soit {"pine","oak","rock","positions"} (placeholders procéduraux), soit
## {"groups": {"pine_0": buf, ...}, "far_pine", "far_oak", "positions"} (modèles Quaternius).
static func build_veg(wg: WorldGen, cell: Vector2i) -> Dictionary:
	if use_nature:
		return _build_veg_nature(wg, cell)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cell.x, cell.y, wg.seed_value))
	var o := chunk_origin(cell, CHUNK)
	var pine := PackedFloat32Array()
	var oak := PackedFloat32Array()
	var rock := PackedFloat32Array()
	var positions := PackedVector3Array()
	var step := 7.0
	var n := int(CHUNK / step) + 1

	for gz in n:
		for gx in n:
			var x := o.x + gx * step + rng.randf_range(-3.0, 3.0)
			var z := o.y + gz * step + rng.randf_range(-3.0, 3.0)
			if x < o.x or z < o.y or x >= o.x + CHUNK or z >= o.y + CHUNK:
				continue
			if not wg.in_bounds(x, z, 12.0):
				continue
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			var h := wg.height_at(x, z)
			if h < WorldGen.WATER_LEVEL + 1.2:
				continue
			if wg.is_near_road(x, z) or wg.site_at(x, z, 1.3) != "":
				continue
			var slope := wg.slope_at(x, z)
			var dens := wg.forest_density(x, z)
			if slope < 0.85 and h < 72.0 and roll < (dens * 0.9 + 0.025) * density_scale:
				var s := rng.randf_range(0.8, 1.45)
				var pos := Vector3(x, h - 0.15, z)
				var is_pine := h > 32.0 or rng.randf() < 0.3
				if is_pine:
					_push(pine, pos, yaw, s, s * rng.randf_range(0.9, 1.15))
				else:
					_push(oak, pos, yaw, s, s * rng.randf_range(0.9, 1.1))
				positions.append(pos)
			elif rng.randf() < (0.06 if slope > 0.5 else 0.015):
				var rs := rng.randf_range(0.5, 2.2)
				_push(rock, Vector3(x, h - 0.1, z), yaw, rs, rs * rng.randf_range(0.7, 1.1))
	return {"pine": pine, "oak": oak, "rock": rock, "positions": positions}


static func _build_veg_nature(wg: WorldGen, cell: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cell.x, cell.y, wg.seed_value))
	var o := chunk_origin(cell, CHUNK)
	var groups := {}
	var far_pine := PackedFloat32Array()
	var far_oak := PackedFloat32Array()
	var positions := PackedVector3Array()
	var step := 7.0
	var n := int(CHUNK / step) + 1
	var k_pine: float = NatureLib.base_scale("pine")
	var k_oak: float = NatureLib.base_scale("oak")
	var k_birch: float = NatureLib.base_scale("birch")
	var k_dead: float = NatureLib.base_scale("dead")
	var k_rock: float = NatureLib.base_scale("rock")
	var k_bush: float = NatureLib.base_scale("bush")
	var k_flower: float = NatureLib.base_scale("flower")

	for gz in n:
		for gx in n:
			var x := o.x + gx * step + rng.randf_range(-3.0, 3.0)
			var z := o.y + gz * step + rng.randf_range(-3.0, 3.0)
			if x < o.x or z < o.y or x >= o.x + CHUNK or z >= o.y + CHUNK:
				continue
			if not wg.in_bounds(x, z, 12.0):
				continue
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			var h := wg.height_at(x, z)
			if h < WorldGen.WATER_LEVEL + 1.2:
				continue
			if wg.is_near_road(x, z) or wg.site_at(x, z, 1.3) != "":
				continue
			var slope := wg.slope_at(x, z)
			var dens := wg.forest_density(x, z)
			if slope < 0.85 and h < 72.0 and roll < (dens * 0.9 + 0.025) * density_scale:
				var s := rng.randf_range(0.8, 1.35)
				var sy := s * rng.randf_range(0.92, 1.12)
				var pos := Vector3(x, h - 0.15, z)
				var kind_roll := rng.randf()
				if h > 32.0 or kind_roll < 0.3:
					_push_variant(groups, "pine", rng, pos, yaw, s * k_pine, sy * k_pine)
					_push(far_pine, pos, yaw, s * k_pine, sy * k_pine)
				elif kind_roll < 0.45 and dens < 0.7:
					_push_variant(groups, "dead", rng, pos, yaw, s * k_dead, sy * k_dead)
				elif kind_roll < 0.62:
					_push_variant(groups, "birch", rng, pos, yaw, s * k_birch, sy * k_birch)
					_push(far_oak, pos, yaw, s * k_birch * 0.9, sy * k_birch * 0.9)
				else:
					_push_variant(groups, "oak", rng, pos, yaw, s * k_oak, sy * k_oak)
					_push(far_oak, pos, yaw, s * k_oak, sy * k_oak)
				positions.append(pos)
				# Sous-bois : un buisson près de certains arbres
				if rng.randf() < 0.35 * density_scale:
					var bp := Vector3(x + rng.randf_range(-3.0, 3.0), 0.0, z + rng.randf_range(-3.0, 3.0))
					if not wg.is_near_road(bp.x, bp.z) and wg.site_at(bp.x, bp.z, 1.0) == "":
						bp.y = wg.height_at(bp.x, bp.z) - 0.05
						if bp.y > WorldGen.WATER_LEVEL + 0.6:
							var bs := rng.randf_range(0.8, 1.4) * k_bush
							_push_variant(groups, "bush", rng, bp, rng.randf() * TAU, bs, bs * rng.randf_range(0.8, 1.2))
			elif rng.randf() < (0.06 if slope > 0.5 else 0.015):
				var rs := rng.randf_range(0.6, 2.0) * k_rock
				_push_variant(groups, "rock", rng, Vector3(x, h - 0.15, z), yaw, rs, rs * rng.randf_range(0.7, 1.1))
			elif slope < 0.5 and dens < 0.3:
				# Prairie : buissons isolés et touffes de fleurs
				if rng.randf() < 0.06:
					var bs2 := rng.randf_range(0.8, 1.3) * k_bush
					_push_variant(groups, "bush", rng, Vector3(x, h - 0.05, z), yaw, bs2, bs2)
				for i in (3 if flowers_enabled else 0):
					if rng.randf() < 0.28:
						var fx := x + rng.randf_range(-3.5, 3.5)
						var fz := z + rng.randf_range(-3.5, 3.5)
						if wg.is_near_road(fx, fz) or wg.site_at(fx, fz, 0.5) != "":
							continue
						var fh := wg.height_at(fx, fz)
						if fh < WorldGen.WATER_LEVEL + 0.6 or fh > 60.0:
							continue
						var fs := rng.randf_range(0.8, 1.4) * k_flower
						_push_variant(groups, "flower", rng, Vector3(fx, fh - 0.03, fz), rng.randf() * TAU, fs, fs)
	return {"groups": groups, "far_pine": far_pine, "far_oak": far_oak, "positions": positions}


## Touffes d'herbe d'une cellule de 32 m.
static func build_grass(wg: WorldGen, cell: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cell.x, cell.y, wg.seed_value + 99))
	var o := chunk_origin(cell, GRASS_CELL)
	var buf := PackedFloat32Array()        # touffes denses (visibles de près)
	var far_buf := PackedFloat32Array()    # 1 touffe sur 3, plus grosse (visible jusqu'au bout de la portée)
	var step := grass_step
	var n := int(GRASS_CELL / step)
	var idx := 0
	for gz in n:
		for gx in n:
			var x := o.x + gx * step + rng.randf_range(0.0, step)
			var z := o.y + gz * step + rng.randf_range(0.0, step)
			if not wg.in_bounds(x, z, 8.0):
				continue
			var h := wg.height_at(x, z)
			if h < WorldGen.WATER_LEVEL + 0.4 or h > 66.0:
				continue
			if wg.is_near_road(x, z):
				continue
			var dens := wg.grass_density(x, z) * (1.0 - 0.5 * wg.forest_density(x, z))
			if rng.randf() > dens:
				continue
			if wg.site_at(x, z, 0.5) != "":
				continue
			if wg.in_house(x, z):
				continue
			var s := rng.randf_range(0.8, 1.5)
			var yaw := rng.randf() * TAU
			var sy := s * rng.randf_range(0.8, 1.3)
			idx += 1
			if idx % 3 == 0:
				_push(far_buf, Vector3(x, h - 0.02, z), yaw, s * 1.3, sy * 1.2)   # les touffes lointaines compensent les absentes
			else:
				_push(buf, Vector3(x, h - 0.02, z), yaw, s, sy)
	return {"grass": buf, "grass_far": far_buf}
