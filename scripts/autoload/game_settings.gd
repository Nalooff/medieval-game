extends Node
## Réglages graphiques et audio (sauvegardés dans user://settings.cfg).
## Les autres systèmes lisent ces valeurs (distance de vue, ombres...) et écoutent
## EventBus.settings_changed pour se mettre à jour.

const PATH := "user://settings.cfg"

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

const SETTINGS_VERSION := 2      # incrémenté quand les préréglages changent : relance la détection automatique

var quality: int = Quality.HIGH
var fullscreen := false
var vsync := true
var render_scale := 1.0        # échelle de rendu 3D (FSR 1.0 si < 1.0, Forward+/Mobile uniquement)
var view_distance := 1.0       # multiplicateur de distance de chargement (végétation, villages...)
var shadow_distance := 200.0   # distance max des ombres directionnelles (m)
var ssao := true
var glow := true
var volumetric_fog := false
var taa := true
var mouse_sensitivity := 0.0025
var master_volume := 0.8
var dynamic_resolution := true  # baisse l'échelle de rendu quand la machine peine, la remonte sinon
var settings_version := 0

# Réglages dérivés du préréglage (pas exposés individuellement dans le menu)
var lod_scale := 1.0           # multiplicateur des distances de détail des arbres
var tree_density := 1.0        # proportion d'arbres conservés
var flowers := true
var anisotropy := 8
var shadow_atlas := 4096
var shadow_splits := 4         # 1, 2 ou 4
var shadow_filter := 3         # 0 net ... 5 très doux
var rain_amount := 3500

var _dyn_scale := 1.0          # échelle effectivement appliquée (résolution dynamique)
var _fps_acc := 0.0
var _fps_frames := 0
var _slow_checks := 0
var _fast_checks := 0


func _ready() -> void:
	var existed := load_settings()
	if not existed or settings_version < SETTINGS_VERSION:
		settings_version = SETTINGS_VERSION
		call_deferred("apply_preset", auto_quality())   # premier lancement (ou préréglages mis à jour)
		return
	_derive_from_quality()
	# On attend la fin de l'initialisation du viewport avant d'appliquer.
	call_deferred("apply")


## Choisit un préréglage d'après le renderer, le type de GPU et le nombre de cœurs.
func auto_quality() -> int:
	var method := RenderingServer.get_current_rendering_method()
	var adapter := RenderingServer.get_video_adapter_type()
	var cores := OS.get_processor_count()
	if method == "gl_compatibility" or adapter == RenderingDevice.DEVICE_TYPE_CPU or adapter == RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
		return Quality.LOW
	if adapter == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return Quality.LOW if cores <= 4 else Quality.MEDIUM
	if adapter == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		return Quality.HIGH if cores >= 6 else Quality.MEDIUM
	return Quality.MEDIUM


func apply_preset(q: int) -> void:
	quality = q
	match q:
		Quality.LOW:
			render_scale = 0.7
			view_distance = 0.5
			shadow_distance = 45.0
			ssao = false
			glow = false
			volumetric_fog = false
			taa = false
		Quality.MEDIUM:
			render_scale = 0.85
			view_distance = 0.75
			shadow_distance = 110.0
			ssao = true
			glow = false
			volumetric_fog = false
			taa = false
		Quality.HIGH:
			render_scale = 1.0
			view_distance = 1.0
			shadow_distance = 200.0
			ssao = true
			glow = true
			volumetric_fog = false
			taa = true
		Quality.ULTRA:
			render_scale = 1.0
			view_distance = 1.3
			shadow_distance = 350.0
			ssao = true
			glow = true
			volumetric_fog = true
			taa = true
	_derive_from_quality()
	apply()


func _derive_from_quality() -> void:
	match quality:
		Quality.LOW:
			lod_scale = 0.5; tree_density = 0.55; flowers = false; anisotropy = 1
			shadow_atlas = 1024; shadow_splits = 1; shadow_filter = 0; rain_amount = 1200
		Quality.MEDIUM:
			lod_scale = 0.75; tree_density = 0.8; flowers = true; anisotropy = 4
			shadow_atlas = 2048; shadow_splits = 2; shadow_filter = 2; rain_amount = 2200
		Quality.HIGH:
			lod_scale = 1.0; tree_density = 1.0; flowers = true; anisotropy = 8
			shadow_atlas = 4096; shadow_splits = 4; shadow_filter = 3; rain_amount = 3500
		_:
			lod_scale = 1.25; tree_density = 1.0; flowers = true; anisotropy = 16
			shadow_atlas = 4096; shadow_splits = 4; shadow_filter = 4; rain_amount = 4500


func apply() -> void:
	var vp := get_viewport()
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	if vp != null:
		_dyn_scale = render_scale
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if (render_scale < 0.99 and not compat) else Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = render_scale
		vp.use_taa = taa and not compat
		# Niveaux de détail des maillages : seuil en pixels d'erreur toléré (plus haut = LOD plus agressifs)
		vp.mesh_lod_threshold = [4.0, 2.0, 1.0, 0.6][clampi(quality, 0, 3)]
		vp.positional_shadow_atlas_size = 1024 if quality == Quality.LOW else 2048
		vp.anisotropic_filtering_level = {1: Viewport.ANISOTROPY_DISABLED, 4: Viewport.ANISOTROPY_4X, 8: Viewport.ANISOTROPY_8X, 16: Viewport.ANISOTROPY_16X}.get(anisotropy, Viewport.ANISOTROPY_4X)
	# Ombres directionnelles : taille d'atlas et douceur du filtre selon le préréglage
	RenderingServer.directional_shadow_atlas_set_size(shadow_atlas, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(shadow_filter as RenderingServer.ShadowQuality)
	if not compat:
		var ssao_q: int = [RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, RenderingServer.ENV_SSAO_QUALITY_LOW, RenderingServer.ENV_SSAO_QUALITY_MEDIUM, RenderingServer.ENV_SSAO_QUALITY_HIGH][clampi(quality, 0, 3)]
		RenderingServer.environment_set_ssao_quality(ssao_q as RenderingServer.EnvironmentSSAOQuality, quality <= Quality.MEDIUM, 0.5, 2, 50.0, 300.0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	EventBus.settings_changed.emit()
	save_settings()


## Fenêtre en arrière-plan : on ralentit le jeu (économise CPU/GPU, batterie, chaleur).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Engine.max_fps = 15
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Engine.max_fps = 0


## Résolution dynamique : mesure les FPS chaque seconde et ajuste l'échelle de rendu 3D.
func _process(delta: float) -> void:
	if not dynamic_resolution or not GameState.in_game:
		return
	_fps_acc += delta
	_fps_frames += 1
	if _fps_acc < 1.0:
		return
	var fps := float(_fps_frames) / _fps_acc
	_fps_acc = 0.0
	_fps_frames = 0
	if not get_window().has_focus():
		return
	var vp := get_viewport()
	var target := 40.0                     # en dessous : on réduit ; vsync plafonne souvent à 60
	if fps < target:
		_slow_checks += 1
		_fast_checks = 0
		if _slow_checks >= 2:
			_slow_checks = 0
			_dyn_scale = maxf(0.5, _dyn_scale - (0.15 if fps < 20.0 else 0.08))
			_set_dyn_scale(vp)
	elif fps > 55.0 and _dyn_scale < render_scale - 0.01:
		_fast_checks += 1
		_slow_checks = 0
		if _fast_checks >= 6:
			_fast_checks = 0
			_dyn_scale = minf(render_scale, _dyn_scale + 0.05)
			_set_dyn_scale(vp)
	else:
		_slow_checks = 0
		_fast_checks = 0


func _set_dyn_scale(vp: Viewport) -> void:
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	# La mise à l'échelle 3D n'existe pas en Compatibilité (seulement bilinéaire, sans gain réel sur certaines puces)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if (_dyn_scale < 0.99 and not compat) else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = _dyn_scale


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in ["quality", "fullscreen", "vsync", "render_scale", "view_distance", "shadow_distance",
			"ssao", "glow", "volumetric_fog", "taa", "mouse_sensitivity", "master_volume", "dynamic_resolution", "settings_version"]:
		cfg.set_value("settings", key, get(key))
	cfg.save(PATH)


## Retourne faux s'il n'y a pas de fichier de réglages (premier lancement).
func load_settings() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return false
	for key in cfg.get_section_keys("settings"):
		if key in self:
			set(key, cfg.get_value("settings", key))
	return true
