class_name VillageLayout
extends RefCounted
## Plan déterministe des maisons d'un village : positions, orientations, variantes.
## Calculé une fois par WorldGen (avant tout spawn) afin que le générateur d'herbe sache où sont les maisons
## (pas d'herbe à travers les sols intérieurs) et que SiteManager place exactement les mêmes maisons.
## Chaque entrée : {"local": Vector2, "pos": Vector2, "yaw": float, "variant": int, "hw": float, "hd": float}
## hw/hd = demi-dimensions de l'emprise (en mètres, marge comprise) dans le repère de la maison.

const MARGIN := 1.6      # marge autour des murs (avant-toit, seuil)


static func plan(wg: WorldGen, site: Dictionary) -> Array:
	var out: Array = []
	var count: int = site["houses"]
	if count <= 0:
		return out
	var center: Vector2 = site["pos"]
	var radius: float = site["radius"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(site["id"])) + wg.seed_value * 31 + 4242
	var placed: Array[Vector2] = []
	var attempts := 0
	while placed.size() < count and attempts < 500:
		attempts += 1
		var ang := rng.randf() * TAU
		var r := rng.randf_range(17.0, radius * 0.88)
		var local := Vector2(cos(ang), sin(ang)) * r
		var gp := center + local
		if wg.is_near_road(gp.x, gp.y):
			continue
		var ok := true
		for q in placed:
			if q.distance_to(local) < 14.0:
				ok = false
				break
		if not ok:
			continue
		placed.append(local)
		var variant := rng.randi() % VillageKit.HOUSE_PLANS.size()
		var vp: Array = VillageKit.HOUSE_PLANS[variant]
		out.append({
			"local": local,
			"pos": gp,
			"yaw": atan2(-local.x, -local.y),     # la porte (+Z) regarde le centre
			"variant": variant,
			"hw": float(vp[1]) + MARGIN,
			"hd": float(vp[2]) + MARGIN,
		})
	return out


## Vrai si (x, z) est dans l'emprise d'une maison de la liste `houses` (résultat de plan()).
static func inside_any(houses: Array, x: float, z: float) -> bool:
	for h in houses:
		var p: Vector2 = h["pos"]
		var dx := x - p.x
		var dz := z - p.y
		if dx * dx + dz * dz > 400.0:       # > 20 m : trop loin pour toucher cette maison
			continue
		var yaw: float = h["yaw"]
		var c := cos(yaw)
		var s := sin(yaw)
		# inverse de la rotation Y(yaw) : monde -> repère de la maison
		var lx := dx * c - dz * s
		var lz := dx * s + dz * c
		if absf(lx) <= float(h["hw"]) and absf(lz) <= float(h["hd"]):
			return true
	return false
