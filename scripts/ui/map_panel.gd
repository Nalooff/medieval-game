class_name MapPanel
extends UIPanel
## Carte du monde (touche Verr. Maj.). L'image (relief ombré, eau, routes) est calculée UNE fois
## dans un thread à partir de WorldGen ; les marqueurs (joueur, cheval, sites) sont dessinés en direct.

const MAP_PX := 256          # résolution de l'image (≈ 9 m par pixel)
const VIEW_PX := 600.0       # taille affichée
const MIN_VIEW := 360.0      # taille minimale si la fenêtre est petite

var _image: Image = null
var _texture: ImageTexture = null
var _task_id := -1
var _ready_flag := false
var _canvas: Control
var _status: Label


class MapCanvas extends Control:
	var panel: MapPanel

	func _draw() -> void:
		if panel != null:
			panel.draw_map(self)


func _ready() -> void:
	center_with_size(Vector2(VIEW_PX + 28.0, VIEW_PX + 70.0))
	var v := VBoxContainer.new()
	add_child(v)
	var title := UIStyle.label("Carte du royaume", 22, UIStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_canvas = MapCanvas.new()
	(_canvas as MapCanvas).panel = self
	_canvas.custom_minimum_size = Vector2(VIEW_PX, VIEW_PX)
	v.add_child(_canvas)
	_status = UIStyle.label("Verr. Maj. ou Échap : fermer      Nord = haut", 13, Color(0.75, 0.75, 0.7))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_status)
	# Calcul de l'image en tâche de fond (WorldGen est en lecture seule : thread-safe)
	_task_id = WorkerThreadPool.add_task(_generate, false, "map_image")


func _exit_tree() -> void:
	if _task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


func _generate() -> void:
	var wg: WorldGen = GameState.worldgen
	if wg == null:
		return
	var n := MAP_PX
	var step := float(WorldGen.WORLD_SIZE) / float(n)
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for y in n:
		for x in n:
			heights[y * n + x] = wg.height_at(WorldGen.WORLD_MIN + (x + 0.5) * step, WorldGen.WORLD_MIN + (y + 0.5) * step)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var h := heights[y * n + x]
			var hl := heights[y * n + maxi(x - 1, 0)]
			var hr := heights[y * n + mini(x + 1, n - 1)]
			var hu := heights[maxi(y - 1, 0) * n + x]
			var hd := heights[mini(y + 1, n - 1) * n + x]
			# Éclairage rasant depuis le nord-ouest
			var shade := clampf(0.5 + ((hl - hr) + (hu - hd)) * 0.018, 0.25, 1.0)
			var c: Color
			if h < WorldGen.WATER_LEVEL:
				c = Color(0.20, 0.38, 0.58).lerp(Color(0.12, 0.25, 0.45), clampf((WorldGen.WATER_LEVEL - h) / 8.0, 0.0, 1.0))
			elif h < WorldGen.WATER_LEVEL + 1.5:
				c = Color(0.76, 0.70, 0.52)
			else:
				var t := clampf((h - 12.0) / 60.0, 0.0, 1.0)
				c = Color(0.40, 0.55, 0.26).lerp(Color(0.50, 0.42, 0.28), clampf(t * 1.6, 0.0, 1.0))
				c = c.lerp(Color(0.85, 0.85, 0.85), clampf((t - 0.75) * 4.0, 0.0, 1.0))
				c *= (0.65 + 0.7 * shade)
			img.set_pixel(x, y, c)
	# Routes
	var road_col := Color(0.62, 0.48, 0.28)
	for poly in wg.roads:
		for i in poly.size() - 1:
			var a := _to_px(poly[i])
			var b := _to_px(poly[i + 1])
			var seg := maxi(int(a.distance_to(b)), 1)
			for k in seg + 1:
				var p := a.lerp(b, float(k) / float(seg))
				var px := clampi(int(p.x), 0, n - 1)
				var py := clampi(int(p.y), 0, n - 1)
				img.set_pixel(px, py, road_col)
	_image = img
	_ready_flag = true


## Monde (x, z) -> pixel de l'image.
static func _to_px(w: Vector2) -> Vector2:
	return (w - Vector2(WorldGen.WORLD_MIN, WorldGen.WORLD_MIN)) / float(WorldGen.WORLD_SIZE) * float(MAP_PX)


func _on_open() -> void:
	set_process(true)
	_try_make_texture()
	_canvas.queue_redraw()


func _on_close() -> void:
	set_process(false)


func _try_make_texture() -> void:
	if _texture == null and _ready_flag and _image != null:
		_texture = ImageTexture.create_from_image(_image)


func _process(_delta: float) -> void:
	if is_open:
		_try_make_texture()
		_canvas.queue_redraw()


## Dessin de la carte et des marqueurs (appelé par MapCanvas).
func draw_map(c: Control) -> void:
	var csize := c.size
	var k := csize.x / float(MAP_PX)
	c.draw_rect(Rect2(Vector2.ZERO, csize), Color(0.1, 0.1, 0.12))
	if _texture == null:
		c.draw_string(ThemeDB.fallback_font, Vector2(csize.x * 0.5 - 90.0, csize.y * 0.5), "Génération de la carte...", HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
		return
	c.draw_texture_rect(_texture, Rect2(Vector2.ZERO, csize), false)
	c.draw_rect(Rect2(Vector2.ZERO, csize), Color(0.65, 0.5, 0.2), false, 2.0)
	var wg: WorldGen = GameState.worldgen
	var font := ThemeDB.fallback_font
	# Sites
	if wg != null:
		for s in wg.sites:
			var p := _to_px(s["pos"]) * k
			var kind: String = s["type"]
			if bool(s.get("poi", false)):
				_draw_poi(c, s, p)
				continue
			var col := Color(0.95, 0.9, 0.7)
			match kind:
				"castle":
					c.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color(0.85, 0.2, 0.2))
					c.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color.BLACK, false, 1.5)
				"ruins":
					c.draw_circle(p, 4.5, Color(0.55, 0.55, 0.6))
					c.draw_arc(p, 4.5, 0.0, TAU, 12, Color.BLACK, 1.5)
				_:
					c.draw_circle(p, 5.5 if kind == "village" else 4.0, Color(0.95, 0.8, 0.3))
					c.draw_arc(p, 5.5 if kind == "village" else 4.0, 0.0, TAU, 12, Color.BLACK, 1.5)
			var nm: String = s["name"]
			c.draw_string_outline(font, p + Vector2(8, 4), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.9))
			c.draw_string(font, p + Vector2(8, 4), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
	if wg != null and not wg.poi_ids.is_empty():
		var seen := 0
		for pid in wg.poi_ids:
			if GameState.flags.has("visited_" + pid):
				seen += 1
		c.draw_string_outline(font, Vector2(10.0, csize.y - 12.0), "Lieux d'intérêt : %d / %d" % [seen, wg.poi_ids.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.9))
		c.draw_string(font, Vector2(10.0, csize.y - 12.0), "Lieux d'intérêt : %d / %d" % [seen, wg.poi_ids.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.95, 0.9, 0.7))
	# Objectifs des quêtes actives : anneau doré autour des lieux concernés
	if wg != null:
		var marked := {}
		for qid in QuestManager.active.keys():
			for sid in QuestManager.objective_sites(qid):
				if wg.site_by_id.has(sid) and not marked.has(sid):
					marked[sid] = true
					var qp: Vector2 = _to_px(wg.site_by_id[sid]["pos"]) * k
					var main := bool(QuestDB.get_quest(qid).get("main", false))
					var col := Color(1.0, 0.85, 0.25) if main else Color(0.55, 0.9, 1.0)
					c.draw_arc(qp, 13.0, 0.0, TAU, 24, Color(0, 0, 0, 0.8), 4.0)
					c.draw_arc(qp, 13.0, 0.0, TAU, 24, col, 2.2)
					c.draw_string(ThemeDB.fallback_font, qp + Vector2(-4.0, -17.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
	# Cheval
	var horse := GameState.horse
	if horse != null and is_instance_valid(horse) and GameState.player != null and (GameState.player as PlayerController).mounted_horse == null:
		var hp := _to_px(Vector2(horse.global_position.x, horse.global_position.z)) * k
		c.draw_circle(hp, 4.0, Color(0.6, 0.35, 0.15))
		c.draw_arc(hp, 4.0, 0.0, TAU, 10, Color.BLACK, 1.5)
	# Joueur : flèche orientée selon la caméra
	var pl := GameState.player
	if pl != null and is_instance_valid(pl):
		var pp := _to_px(Vector2(pl.global_position.x, pl.global_position.z)) * k
		var dir := Vector2(0, -1)
		var rig: CameraRig = (pl as PlayerController).camera_rig
		if rig != null and rig.camera != null:
			var f := -rig.camera.global_transform.basis.z
			dir = Vector2(f.x, f.z).normalized()
		var side := Vector2(-dir.y, dir.x)
		var tri := PackedVector2Array([pp + dir * 11.0, pp - dir * 7.0 + side * 6.0, pp - dir * 7.0 - side * 6.0])
		c.draw_colored_polygon(tri, Color(0.95, 0.15, 0.15))
		c.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color.WHITE, 1.5)


## Point d'intérêt : invisible tant qu'il n'est ni découvert ni repéré (longue-vue, voyageur) ; « ? » si repéré seulement.
func _draw_poi(c: Control, s: Dictionary, p: Vector2) -> void:
	var id: String = s["id"]
	var visited := GameState.flags.has("visited_" + id)
	if not visited and not GameState.flags.has("poi_reveal_" + id):
		return
	var font := ThemeDB.fallback_font
	if not visited:
		c.draw_circle(p, 6.0, Color(0.15, 0.15, 0.2, 0.85))
		c.draw_arc(p, 6.0, 0.0, TAU, 12, Color(0.9, 0.85, 0.5), 1.5)
		c.draw_string(font, p + Vector2(-4.0, 5.0), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.95, 0.6))
		return
	var col := Color(0.9, 0.9, 0.9)
	match String(s["type"]):
		"shrine":
			col = Color(0.85, 0.75, 1.0)
			c.draw_line(p + Vector2(0, -6), p + Vector2(0, 6), col, 2.5)
			c.draw_line(p + Vector2(-4, -2), p + Vector2(4, -2), col, 2.5)
		"stones":
			col = Color(0.5, 0.9, 1.0)
			c.draw_arc(p, 5.0, 0.0, TAU, 14, col, 2.5)
		"camp":
			col = Color(1.0, 0.65, 0.3)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(6, 5), p + Vector2(-6, 5)]), col)
		"farm":
			col = Color(0.8, 0.6, 0.38)
			c.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), col)
		"lookout":
			col = Color(0.5, 0.8, 1.0)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -7), p + Vector2(6, 0), p + Vector2(0, 7), p + Vector2(-6, 0)]), col)
		"treasure":
			col = Color(1.0, 0.85, 0.2)
			c.draw_line(p + Vector2(-5, -5), p + Vector2(5, 5), col, 2.5)
			c.draw_line(p + Vector2(-5, 5), p + Vector2(5, -5), col, 2.5)
		"bandits":
			col = Color(0.95, 0.25, 0.25)
			c.draw_circle(p, 5.0, col)
			c.draw_line(p + Vector2(-3, -3), p + Vector2(3, 3), Color.BLACK, 1.5)
			c.draw_line(p + Vector2(-3, 3), p + Vector2(3, -3), Color.BLACK, 1.5)
	var nm: String = s["name"]
	c.draw_string_outline(font, p + Vector2(9, 4), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.9))
	c.draw_string(font, p + Vector2(9, 4), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
