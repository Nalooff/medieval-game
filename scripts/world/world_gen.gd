class_name WorldGen
extends RefCounted
## Génération procédurale DÉTERMINISTE du monde. Source de vérité du relief :
##  - height_at(x, z) : altitude en mètres (utilisée pour générer la heightmap Terrain3D ET pour
##    placer arbres, PNJ, bâtiments dans des threads, sans toucher à l'API du terrain).
##  - sites : villages, château, ruines (position, rayon, altitude aplanie).
##  - roads : routes (polylignes) qui traversent la rivière aux gués.
##
## Les instances sont en LECTURE SEULE après _init : on peut donc les partager entre threads.
##
## Repère : le monde couvre x,z ∈ [WORLD_MIN, WORLD_MAX] = [-1024, 1280] (2304 m = 9 régions de 256 m).

const WORLD_MIN := -1024.0
const WORLD_SIZE := 2304
const WORLD_MAX := 1280.0
const WORLD_CENTER := 128.0
const WATER_LEVEL := 10.0
const RIVER_HALF_WIDTH := 9.0
const FORDS: Array[float] = [-15.0, 300.0]   # z des gués (points de passage de la rivière)
const ROAD_CELL := 2.0

const SITE_DEFS: Array[Dictionary] = [
	{"id": "aldermere", "name": "Aldermere", "type": "village", "pos": Vector2(60, 90), "radius": 75.0, "min_h": 14.0, "houses": 14},
	{"id": "castle", "name": "Château de Roderick", "type": "castle", "pos": Vector2(560, -260), "radius": 120.0, "min_h": 36.0, "houses": 0},
	{"id": "brookham", "name": "Brookham", "type": "village", "pos": Vector2(560, 520), "radius": 65.0, "min_h": 14.0, "houses": 10},
	{"id": "stonefield", "name": "Stonefield", "type": "village", "pos": Vector2(-520, 380), "radius": 60.0, "min_h": 14.0, "houses": 9},
	{"id": "ravenhollow", "name": "Ravenhollow", "type": "hamlet", "pos": Vector2(-380, -620), "radius": 45.0, "min_h": 14.0, "houses": 5},
	{"id": "ruins_1", "name": "Ruines de Vaelmor", "type": "ruins", "pos": Vector2(-640, -150), "radius": 40.0, "min_h": 14.0, "houses": 0},
	{"id": "ruins_2", "name": "Ruines de la Tour Brisée", "type": "ruins", "pos": Vector2(850, 100), "radius": 35.0, "min_h": 14.0, "houses": 0},
	{"id": "ruins_3", "name": "Ruines du Pont", "type": "ruins", "pos": Vector2(200, 900), "radius": 35.0, "min_h": 14.0, "houses": 0},
]

## Points d'intérêt générés (types, nombre, rayon, noms). Placés de façon déterministe par _define_pois().
const POI_TYPES: Array[Dictionary] = [
	{"type": "lookout", "count": 3, "radius": 8.0, "names": ["Belvédère du Corbeau", "Poste de guet de la Crête", "Belvédère des Trois Vallées"]},
	{"type": "stones", "count": 3, "radius": 14.0, "names": ["Cercle des Veilleurs", "Pierres de la Lune", "Menhirs d'Ormeval"]},
	{"type": "shrine", "count": 3, "radius": 9.0, "names": ["Sanctuaire de la Dame Grise", "Sanctuaire du Pèlerin", "Chapelle des Brumes"]},
	{"type": "farm", "count": 2, "radius": 18.0, "names": ["Ferme abandonnée des Marais", "Ferme du Vieux Gaspard"]},
	{"type": "camp", "count": 3, "radius": 10.0, "names": ["Camp du Voyageur", "Halte des Colporteurs", "Feu de l'Étape"]},
	{"type": "bandits", "count": 2, "radius": 14.0, "names": ["Repaire des Loups Gris", "Camp des Coupe-Jarrets"]},
	{"type": "treasure", "count": 3, "radius": 6.0, "names": ["Cache oubliée", "Trésor du Contrebandier", "Coffre sous le chêne"]},
]

var seed_value: int = 0
var poi_ids: Array[String] = []
var sites: Array[Dictionary] = []
var site_by_id: Dictionary = {}
var roads: Array[PackedVector2Array] = []

var _site_pos := PackedVector2Array()
var _site_radius := PackedFloat32Array()
var _site_height := PackedFloat32Array()

var _base: FastNoiseLite
var _hills: FastNoiseLite
var _detail: FastNoiseLite
var _forest: FastNoiseLite
var _patch: FastNoiseLite
var house_plans: Dictionary = {}          # id de site -> Array (voir VillageLayout.plan)
var _road_grid := PackedByteArray()
var _grid_n := 0


func _init(new_seed: int = 20260) -> void:
	seed_value = new_seed
	_base = _make_noise(new_seed, 0.0011, 4)
	_hills = _make_noise(new_seed + 1, 0.0032, 3)
	_detail = _make_noise(new_seed + 2, 0.03, 2)
	_forest = _make_noise(new_seed + 3, 0.0035, 2)
	_patch = _make_noise(new_seed + 4, 0.02, 2)
	_define_sites()
	_build_roads()
	_build_road_grid()
	_define_pois()
	for site in sites:
		if site.get("poi", false):
			house_plans[String(site["id"])] = _poi_house_plan(site)
		else:
			house_plans[String(site["id"])] = VillageLayout.plan(self, site)


static func _make_noise(noise_seed: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = noise_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	return n


# ------------------------------------------------------------------ rivière

static func river_x(z: float) -> float:
	return 100.0 + 230.0 * sin(z * 0.0031 + 0.4) + 70.0 * sin(z * 0.0097 + 2.0)


static func river_slope(z: float) -> float:
	return 230.0 * 0.0031 * cos(z * 0.0031 + 0.4) + 70.0 * 0.0097 * cos(z * 0.0097 + 2.0)


## Distance approximative (m) à l'axe de la rivière.
static func river_dist(x: float, z: float) -> float:
	var s := river_slope(z)
	return absf(x - river_x(z)) / sqrt(1.0 + s * s)


static func ford_factor(z: float) -> float:
	var best := 0.0
	for fz in FORDS:
		best = maxf(best, 1.0 - smoothstep(10.0, 28.0, absf(z - fz)))
	return best


static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


# ------------------------------------------------------------------ relief

func _natural_height(x: float, z: float) -> float:
	var h := 22.0 + _base.get_noise_2d(x, z) * 16.0
	var hl := _hills.get_noise_2d(x, z)
	if hl > 0.0:
		h += hl * hl * 45.0
	h += _detail.get_noise_2d(x, z) * 1.2

	# Anneau de montagnes : mur naturel autour du monde
	var e := maxf(absf(x - WORLD_CENTER), absf(z - WORLD_CENTER)) / 1152.0
	if e > 0.72:
		var t := smoothstep(0.72, 1.0, e)
		h += t * t * 140.0 + t * 30.0

	# Vallée + lit de la rivière (plus peu profond aux gués)
	var d := river_dist(x, z)
	if d < 140.0:
		var valley := WATER_LEVEL + 1.5 + d * 0.18
		h = _smin(h, valley, 6.0)
		var bed := lerpf(WATER_LEVEL - 2.5, WATER_LEVEL - 0.45, ford_factor(z))
		var w := 1.0 - smoothstep(RIVER_HALF_WIDTH * 0.4, RIVER_HALF_WIDTH * 1.1, d)
		h = lerpf(h, bed, w)
	return h


## Altitude finale (avec plateformes aplanies sous villages / château / ruines).
func height_at(x: float, z: float) -> float:
	var h := _natural_height(x, z)
	for i in _site_pos.size():
		var dx := x - _site_pos[i].x
		var dz := z - _site_pos[i].y
		var r := _site_radius[i]
		var outer := r * 1.7
		if dx * dx + dz * dz < outer * outer:
			var d := sqrt(dx * dx + dz * dz)
			var w := 1.0 - smoothstep(r, outer, d)
			h = lerpf(h, _site_height[i], w)
	return h


## Pente (montée / distance) autour d'un point.
func slope_at(x: float, z: float) -> float:
	var dx := height_at(x + 2.0, z) - height_at(x - 2.0, z)
	var dz := height_at(x, z + 2.0) - height_at(x, z - 2.0)
	return sqrt(dx * dx + dz * dz) / 4.0


func forest_density(x: float, z: float) -> float:
	return smoothstep(0.02, 0.35, _forest.get_noise_2d(x, z))


func grass_density(x: float, z: float) -> float:
	return clampf(0.78 + 0.35 * _patch.get_noise_2d(x, z), 0.0, 1.0)


func in_bounds(x: float, z: float, margin: float = 0.0) -> bool:
	return x > WORLD_MIN + margin and x < WORLD_MAX - margin and z > WORLD_MIN + margin and z < WORLD_MAX - margin


# ------------------------------------------------------------------ sites

func _define_sites() -> void:
	for def in SITE_DEFS:
		var s: Dictionary = def.duplicate()
		var p: Vector2 = s["pos"]
		# Altitude du plateau = moyenne du relief naturel autour du centre (au moins min_h)
		var sum := _natural_height(p.x, p.y)
		for off in [Vector2(20, 0), Vector2(-20, 0), Vector2(0, 20), Vector2(0, -20)]:
			sum += _natural_height(p.x + off.x, p.y + off.y)
		s["height"] = maxf(sum / 5.0, float(s["min_h"]))
		sites.append(s)
		site_by_id[s["id"]] = s
		_site_pos.append(p)
		_site_radius.append(float(s["radius"]))
		_site_height.append(float(s["height"]))


# ------------------------------------------------------------------ points d'intérêt

## Ajoute des points d'intérêt (sanctuaires, cercles de pierres, camps, fermes, belvédères, caches, repaires de
## bandits) à `sites`. Déterministe (graine du monde) ; ils sont traités comme des sites : aplanissement du terrain,
## pas d'arbres / d'herbe dans leur emprise, chargement par distance, découverte, marqueur sur la carte.
func _define_pois() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 777
	var taken: Array[Vector2] = []
	var by_type_taken := {}
	for def in POI_TYPES:
		var typ: String = def["type"]
		var r: float = def["radius"]
		var names: Array = def["names"]
		by_type_taken[typ] = []
		for i in int(def["count"]):
			var spot := Vector2(INF, INF)
			for attempt in 3000:
				var cand := _poi_candidate(rng, typ)
				if cand.x == INF:
					continue
				if _poi_ok(cand, typ, r, taken, by_type_taken[typ]):
					spot = cand
					break
			if spot.x == INF:
				continue
			taken.append(spot)
			by_type_taken[typ].append(spot)
			var id := "poi_%s_%d" % [typ, i]
			var s := {"id": id, "name": names[i % names.size()], "type": typ, "poi": true, "pos": spot, "radius": r,
				"min_h": 14.0, "houses": 1 if typ == "farm" else 0}
			var sum := _natural_height(spot.x, spot.y)
			for off in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
				sum += _natural_height(spot.x + off.x, spot.y + off.y)
			s["height"] = maxf(sum / 5.0, float(s["min_h"]))
			sites.append(s)
			site_by_id[id] = s
			poi_ids.append(id)
			_site_pos.append(spot)
			_site_radius.append(r)
			_site_height.append(float(s["height"]))


## Position candidate selon le type (zone de recherche) ; (INF, INF) si rejetée d'emblée.
func _poi_candidate(rng: RandomNumberGenerator, typ: String) -> Vector2:
	if typ == "shrine" and not roads.is_empty():
		# Chapelle au bord d'une route : un point de la route décalé de ~14 m
		var road: PackedVector2Array = roads[rng.randi() % roads.size()]
		var k := rng.randi_range(8, road.size() - 9)
		var a := road[k]
		var dir := (road[k + 1] - road[k - 1]).normalized()
		var perp := Vector2(-dir.y, dir.x) * (14.0 if rng.randf() < 0.5 else -14.0)
		return a + perp
	return Vector2(rng.randf_range(WORLD_MIN + 150.0, WORLD_MAX - 150.0), rng.randf_range(WORLD_MIN + 150.0, WORLD_MAX - 150.0))


func _poi_ok(p: Vector2, typ: String, r: float, taken: Array[Vector2], same_type: Array) -> bool:
	if not in_bounds(p.x, p.y, 130.0):
		return false
	var h := _natural_height(p.x, p.y)
	var fd := forest_density(p.x, p.y)
	# Altitude et végétation attendues selon le type
	match typ:
		"lookout":
			if h < 48.0 or h > 82.0:
				return false
		"stones":
			if h < 20.0 or h > 48.0 or fd > 0.25:
				return false
		"farm":
			if h < 18.0 or h > 40.0 or fd > 0.3:
				return false
		"camp":
			if h < 18.0 or h > 52.0 or fd < 0.25 or fd > 0.85:
				return false
		"bandits":
			if h < 18.0 or h > 55.0 or fd < 0.3:
				return false
		"treasure":
			if h < 18.0 or h > 60.0 or fd < 0.35:
				return false
		_:
			if h < 16.0 or h > 60.0:
				return false
	if river_dist(p.x, p.y) < 50.0:
		return false
	# Terrain à peu près plat sous l'emprise
	for off in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		if absf(_natural_height(p.x + off.x, p.y + off.y) - h) > 3.5:
			return false
	# Loin des sites existants et des autres points d'intérêt
	for i in _site_pos.size():
		var min_d := _site_radius[i] * 1.7 + r * 1.7 + 50.0
		if typ == "farm":
			pass
		if bool(sites[i].get("poi", false)):
			min_d = 110.0 + r
		if p.distance_to(_site_pos[i]) < min_d:
			return false
	for q in same_type:
		if p.distance_to(q) < 280.0:       # répartis sur la carte : pas deux du même type côte à côte
			return false
	# Pas sur une route (centre + anneau)
	var ring := r * 1.7 if typ != "shrine" else r
	if is_near_road(p.x, p.y):
		return false
	for k in 8:
		var a := float(k) / 8.0 * TAU
		if is_near_road(p.x + cos(a) * ring, p.y + sin(a) * ring):
			return false
	# Distance aux villages selon le type
	var nearest_village := 99999.0
	for i in _site_pos.size():
		var t: String = sites[i]["type"]
		if t == "village" or t == "hamlet":
			nearest_village = minf(nearest_village, p.distance_to(_site_pos[i]))
	match typ:
		"farm":
			if nearest_village < 150.0 or nearest_village > 480.0:
				return false
		"bandits":
			if nearest_village < 300.0:
				return false
		"treasure":
			if nearest_village < 150.0:
				return false
	return true


## Une ferme = une maison du kit au centre (orientation tirée de l'identifiant).
func _poi_house_plan(site: Dictionary) -> Array:
	if String(site["type"]) != "farm":
		return []
	var h := absi(String(site["id"]).hash())
	var variant: int = [0, 1, 2][h % 3]
	var vp: Array = VillageKit.HOUSE_PLANS[variant]
	var p: Vector2 = site["pos"]
	return [{
		"local": Vector2.ZERO, "pos": p, "yaw": float(h % 628) / 100.0, "variant": variant,
		"hw": float(vp[1]) + VillageLayout.MARGIN, "hd": float(vp[2]) + VillageLayout.MARGIN,
	}]


func site_pos(id: String) -> Vector2:
	return site_by_id[id]["pos"]


## Retourne l'id du site si (x,z) est dans son rayon (x marge), sinon "".
func site_at(x: float, z: float, margin: float = 1.0) -> String:
	for i in _site_pos.size():
		var d := Vector2(x, z).distance_to(_site_pos[i])
		if d < _site_radius[i] * margin:
			return String(sites[i]["id"])
	return ""


# ------------------------------------------------------------------ routes

func _ford_point(i: int) -> Vector2:
	return Vector2(river_x(FORDS[i]), FORDS[i])


func _build_roads() -> void:
	var ald := site_pos("aldermere")
	var cas := site_pos("castle")
	var bro := site_pos("brookham")
	var sto := site_pos("stonefield")
	var rav := site_pos("ravenhollow")
	var f0 := _ford_point(0)
	var f1 := _ford_point(1)
	roads.append(_make_road([ald, f0 + Vector2(-55, 0), f0, f0 + Vector2(55, 0), cas]))
	roads.append(_make_road([ald, f1 + Vector2(-55, 0), f1, f1 + Vector2(55, 0), bro]))
	roads.append(_make_road([ald, Vector2(-200, 250), sto]))
	roads.append(_make_road([ald, Vector2(-120, -250), rav]))
	roads.append(_make_road([cas, Vector2(640, 100), bro]))


func _make_road(waypoints: Array[Vector2]) -> PackedVector2Array:
	var out := PackedVector2Array()
	var phase := waypoints[0].x * 0.01 + waypoints.size() * 1.7
	for i in waypoints.size() - 1:
		var a := waypoints[i]
		var b := waypoints[i + 1]
		var seg_len := a.distance_to(b)
		var dir := (b - a) / seg_len
		var perp := Vector2(-dir.y, dir.x)
		var steps := int(seg_len / 2.0)
		for s in steps:
			var t := float(s) * 2.0
			var taper := minf(1.0, minf(t / 40.0, (seg_len - t) / 40.0))
			var wob := (sin(t * 0.018 + phase + i) * 7.0 + sin(t * 0.047 + phase * 2.0) * 2.5) * taper
			out.append(a + dir * t + perp * wob)
	out.append(waypoints[waypoints.size() - 1])
	return out


func _build_road_grid() -> void:
	_grid_n = int(WORLD_SIZE / ROAD_CELL)
	_road_grid.resize(_grid_n * _grid_n)
	_road_grid.fill(0)
	for poly in roads:
		for p in poly:
			var cx := int((p.x - WORLD_MIN) / ROAD_CELL)
			var cy := int((p.y - WORLD_MIN) / ROAD_CELL)
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var gx := cx + dx
					var gy := cy + dy
					if gx >= 0 and gy >= 0 and gx < _grid_n and gy < _grid_n:
						_road_grid[gy * _grid_n + gx] = 1


## Vrai si (x, z) est dans l'emprise d'une maison de village (sert à ne pas faire pousser d'herbe dans les maisons).
func in_house(x: float, z: float) -> bool:
	for i in _site_pos.size():
		if Vector2(x, z).distance_to(_site_pos[i]) < _site_radius[i]:
			var houses: Array = house_plans.get(String(sites[i]["id"]), [])
			if not houses.is_empty() and VillageLayout.inside_any(houses, x, z):
				return true
	return false


## Vrai si (x,z) est sur/près d'une route (≈ 4 m).
func is_near_road(x: float, z: float) -> bool:
	var gx := int((x - WORLD_MIN) / ROAD_CELL)
	var gy := int((z - WORLD_MIN) / ROAD_CELL)
	if gx < 0 or gy < 0 or gx >= _grid_n or gy >= _grid_n:
		return false
	return _road_grid[gy * _grid_n + gx] == 1
