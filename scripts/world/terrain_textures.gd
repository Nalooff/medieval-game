class_name TerrainTextures
extends RefCounted
## Construit les Terrain3DTextureAsset à partir de textures PBR trouvées dans
##   res://assets/textures/terrain/<grass|rock|dirt|sand>/
## Formats reconnus (ambientCG et Poly Haven) : *_Color / *_diff / *_albedo,
## *_NormalGL / *_NormalDX / *_nor_gl / *_nor_dx, *_Roughness / *_rough, *_Displacement / *_disp.
## Si aucun fichier n'est trouvé pour un emplacement, une texture procédurale de secours est générée,
## donc le jeu démarre toujours (aspect "placeholder").
##
## Terrain3D attend des textures "packées" :
##   albedo.rgb + hauteur dans l'alpha,   normale.rgb + rugosité dans l'alpha.
## Le packing est fait ici au chargement (une seule fois).
##
## IMPORTANT : le dossier assets/textures/terrain contient un fichier .gdignore pour que Godot n'importe
## pas ces fichiers en textures GPU (inutile). Ils sont lus directement comme images.

const FOLDER := "res://assets/textures/terrain/"
const TEX_SIZE := 1024
## Terrain3D attend des normales DirectX (Y-). Les cartes OpenGL (Y+) ont leur canal vert inversé.
## Si le relief des textures te semble inversé (creux <-> bosses), passe cette constante à false.
const FLIP_GREEN_FOR_OPENGL := true

const SLOTS := [
	{"id": 0, "name": "Herbe", "folder": "grass", "uv": 0.10, "dark": Color(0.13, 0.24, 0.07), "light": Color(0.30, 0.42, 0.14), "rough": 0.9, "freq": 0.03},
	{"id": 1, "name": "Roche", "folder": "rock", "uv": 0.06, "dark": Color(0.30, 0.29, 0.28), "light": Color(0.55, 0.53, 0.50), "rough": 0.85, "freq": 0.02},
	{"id": 2, "name": "Chemin", "folder": "dirt", "uv": 0.12, "dark": Color(0.28, 0.20, 0.12), "light": Color(0.46, 0.35, 0.22), "rough": 0.95, "freq": 0.04},
	{"id": 3, "name": "Berge", "folder": "sand", "uv": 0.12, "dark": Color(0.45, 0.40, 0.30), "light": Color(0.66, 0.60, 0.46), "rough": 0.95, "freq": 0.04},
]


## Retourne un Array de Terrain3DTextureAsset (objets natifs de l'addon).
func build_all(host: Node, progress: Callable = Callable()) -> Array:
	var out: Array = []
	for slot in SLOTS:
		if progress.is_valid():
			progress.call("Textures : %s" % slot.name, 0.6 + 0.05 * float(slot.id))
		var packed := _load_folder(slot.folder)
		var used_files := not packed.is_empty()
		if packed.is_empty():
			packed = _procedural(slot)
		var ta = ClassDB.instantiate("Terrain3DTextureAsset")
		ta.name = slot.name
		ta.albedo_texture = ImageTexture.create_from_image(packed.alb)
		ta.normal_texture = ImageTexture.create_from_image(packed.nrm)
		ta.uv_scale = slot.uv
		ta.detiling_rotation = 0.1
		out.append(ta)
		if not used_files:
			print("[TerrainTextures] '%s' : aucune texture trouvée dans %s%s -> texture procédurale." % [slot.name, FOLDER, slot.folder])
		await host.get_tree().process_frame
	return out


# ------------------------------------------------------------------ chargement fichiers

func _load_folder(folder_name: String) -> Dictionary:
	var da := DirAccess.open(FOLDER + folder_name)
	if da == null:
		return {}
	var found := {}
	for f in da.get_files():
		var lower := f.to_lower()
		if not (lower.ends_with(".jpg") or lower.ends_with(".jpeg") or lower.ends_with(".png") or lower.ends_with(".webp") or lower.ends_with(".tga")):
			continue
		var key := _classify(lower)
		if key != "" and not found.has(key):
			found[key] = FOLDER + folder_name + "/" + f
	if not found.has("alb") or not (found.has("nrm_dx") or found.has("nrm_gl")):
		return {}   # il faut au minimum albedo + normale
	var alb := _load_image(found["alb"])
	var flip := false
	var nrm_path: String = ""
	if found.has("nrm_dx"):
		nrm_path = found["nrm_dx"]
	else:
		nrm_path = found["nrm_gl"]
		flip = FLIP_GREEN_FOR_OPENGL
	var nrm := _load_image(nrm_path)
	if alb == null or nrm == null:
		return {}
	var rough: Image = _load_image(found["rough"]) if found.has("rough") else null
	var disp: Image = _load_image(found["disp"]) if found.has("disp") else null
	return _pack(alb, nrm, rough, disp, flip)


func _classify(lower: String) -> String:
	if "normaldx" in lower or "nor_dx" in lower or "nrm_dx" in lower:
		return "nrm_dx"
	if "normalgl" in lower or "nor_gl" in lower or "nrm_gl" in lower:
		return "nrm_gl"
	if "normal" in lower or "_nor" in lower or "_nrm" in lower:
		return "nrm_gl"
	if "rough" in lower:
		return "rough"
	if "disp" in lower or "height" in lower:
		return "disp"
	if "color" in lower or "albedo" in lower or "diff" in lower or "basecolor" in lower or "base_color" in lower:
		return "alb"
	return ""


func _load_image(path: String) -> Image:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		var tex := load(path) as Texture2D
		if tex == null:
			return null
		img = tex.get_image()
	if img.is_compressed():
		img.decompress()
	return img


func _pack(alb: Image, nrm: Image, rough: Image, disp: Image, flip_green: bool) -> Dictionary:
	alb.convert(Image.FORMAT_RGBA8)
	alb.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_LANCZOS)
	nrm.convert(Image.FORMAT_RGBA8)
	nrm.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_LANCZOS)
	var rd := PackedByteArray()
	var dd := PackedByteArray()
	if rough != null:
		rough.convert(Image.FORMAT_L8)
		rough.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_BILINEAR)
		rd = rough.get_data()
	if disp != null:
		disp.convert(Image.FORMAT_L8)
		disp.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_BILINEAR)
		dd = disp.get_data()
	var a := alb.get_data()
	var n := nrm.get_data()
	var px := TEX_SIZE * TEX_SIZE
	var has_r := not rd.is_empty()
	var has_d := not dd.is_empty()
	for i in px:
		var o := i * 4
		if has_d:
			a[o + 3] = dd[i]
		else:
			a[o + 3] = (a[o] * 77 + a[o + 1] * 150 + a[o + 2] * 29) >> 8   # luminance
		n[o + 3] = rd[i] if has_r else 200
		if flip_green:
			n[o + 1] = 255 - n[o + 1]
	var out_alb := Image.create_from_data(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8, a)
	var out_nrm := Image.create_from_data(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8, n)
	out_alb.generate_mipmaps()
	out_nrm.generate_mipmaps()
	return {"alb": out_alb, "nrm": out_nrm}


# ------------------------------------------------------------------ texture de secours

func _procedural(slot: Dictionary) -> Dictionary:
	var S := 512 if int(slot.id) == 0 else 256   # l'herbe (le plus visible) est plus détaillée
	var noise := FastNoiseLite.new()
	noise.seed = 100 + int(slot.id)
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.frequency = slot.freq * 4.0
	var base: Image = noise.get_seamless_image(S, S, false)
	var h := base.get_data()   # L8 : 1 octet par pixel
	# Détail fin (brins, cailloux) + variations de teinte (herbe sèche, trèfles)
	var fine := FastNoiseLite.new()
	fine.seed = 300 + int(slot.id)
	fine.noise_type = FastNoiseLite.TYPE_PERLIN
	fine.fractal_type = FastNoiseLite.FRACTAL_FBM
	fine.fractal_octaves = 3
	fine.frequency = 0.09 if int(slot.id) == 0 else 0.05
	var fh: PackedByteArray = fine.get_seamless_image(S, S, false).get_data()
	var tint_noise := FastNoiseLite.new()
	tint_noise.seed = 500 + int(slot.id)
	tint_noise.frequency = 0.012
	var th: PackedByteArray = tint_noise.get_seamless_image(S, S, false).get_data()
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + int(slot.id)
	var dark: Color = slot.dark
	var light: Color = slot.light
	var rough_val := int(float(slot.rough) * 255.0)
	var a := PackedByteArray()
	a.resize(S * S * 4)
	var n := PackedByteArray()
	n.resize(S * S * 4)
	for y in S:
		for x in S:
			var i := y * S + x
			var v := float(h[i]) / 255.0 * 0.5 + float(fh[i]) / 255.0 * 0.5
			var c := dark.lerp(light, clampf((v - 0.5) * 1.5 + 0.5, 0.0, 1.0))
			if int(slot.id) == 0:
				# Plaques d'herbe sèche jaunâtre + brins clairs épars
				var dry := clampf((float(th[i]) / 255.0 - 0.55) * 3.0, 0.0, 1.0)
				c = c.lerp(Color(0.48, 0.45, 0.18), dry * 0.45)
				if rng.randf() < 0.035:
					c = c.lerp(Color(0.55, 0.72, 0.25), 0.6)
			var o := i * 4
			a[o] = int(c.r * 255.0)
			a[o + 1] = int(c.g * 255.0)
			a[o + 2] = int(c.b * 255.0)
			a[o + 3] = int(v * 255.0)
			# Normale approchée par différences finies (wrap : texture seamless)
			var hx := float(h[y * S + (x + 1) % S]) - float(h[y * S + (x + S - 1) % S])
			var hy := float(h[((y + 1) % S) * S + x]) - float(h[((y + S - 1) % S) * S + x])
			var nv := Vector3(-hx * 0.02, -hy * 0.02, 1.0).normalized()
			n[o] = int((nv.x * 0.5 + 0.5) * 255.0)
			n[o + 1] = int((nv.y * 0.5 + 0.5) * 255.0)
			n[o + 2] = int((nv.z * 0.5 + 0.5) * 255.0)
			n[o + 3] = rough_val
	var ia := Image.create_from_data(S, S, false, Image.FORMAT_RGBA8, a)
	var inn := Image.create_from_data(S, S, false, Image.FORMAT_RGBA8, n)
	ia.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_BILINEAR)
	inn.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_BILINEAR)
	ia.generate_mipmaps()
	inn.generate_mipmaps()
	return {"alb": ia, "nrm": inn}
