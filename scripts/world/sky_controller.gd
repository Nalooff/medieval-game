class_name SkyController
extends Node3D
## Ciel, soleil/lune, ambiance, brouillard. Pilote tout à partir de WorldClock (heure) et
## WeatherManager (nuages, pluie, brouillard, orage).

var env: Environment
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial

## Facteur jour (0 nuit .. 1 plein jour), lisible par d'autres systèmes (lampes des PNJ, etc.)
var day_factor := 1.0
var sun_direction := Vector3.UP

const FOG_BASE_DENSITY := 0.0009


func _ready() -> void:
	# Variables déclarées dans project.godot ([shader_globals]) ; get_list() est réservé à l'éditeur.
	if not ProjectSettings.has_setting("shader_globals/day_level"):
		RenderingServer.global_shader_parameter_add("day_level", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0)
	if not ProjectSettings.has_setting("shader_globals/sky_reflect"):
		RenderingServer.global_shader_parameter_add("sky_reflect", RenderingServer.GLOBAL_VAR_TYPE_COLOR, Color(0.55, 0.68, 0.88))
	_build()
	EventBus.settings_changed.connect(_apply_settings)
	_apply_settings()
	_update(0.0)


func _build() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	# Étalonnage léger : contraste et saturation pour un rendu plus « peint »
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.07
	env.adjustment_saturation = 1.15
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.9
	env.ssil_enabled = false
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.02
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.8
	env.fog_enabled = true
	env.fog_density = FOG_BASE_DENSITY
	env.fog_aerial_perspective = 0.5
	env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.12
	env.volumetric_fog_enabled = false
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_albedo = Color(0.85, 0.88, 0.95)

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.light_angular_distance = 0.4          # ombres douces (pénombre)
	sun.shadow_normal_bias = 1.6
	sun.shadow_blur = 1.3
	add_child(sun)


func _apply_settings() -> void:
	if sun == null:
		return
	sun.directional_shadow_max_distance = GameSettings.shadow_distance
	sun.directional_shadow_mode = {1: DirectionalLight3D.SHADOW_ORTHOGONAL, 2: DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS}.get(GameSettings.shadow_splits, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	sun.shadow_blur = 1.3 if GameSettings.quality >= GameSettings.Quality.MEDIUM else 0.8
	env.ssao_enabled = GameSettings.ssao
	env.ssil_enabled = GameSettings.ssao and GameSettings.quality >= GameSettings.Quality.HIGH   # éclairage indirect écran
	env.glow_enabled = GameSettings.glow
	env.volumetric_fog_enabled = GameSettings.volumetric_fog


func _process(delta: float) -> void:
	_update(delta)


func _update(_delta: float) -> void:
	var a := (WorldClock.hour - 6.0) / 24.0 * TAU
	sun_direction = Vector3(cos(a), sin(a), 0.35).normalized()
	var elev := sun_direction.y
	day_factor = smoothstep(-0.14, 0.2, elev)
	var twilight := 1.0 - smoothstep(0.0, 0.38, absf(elev + 0.03))
	var dark := WeatherManager.dark
	var flash := WeatherManager.lightning

	# --- Lumière directionnelle : soleil le jour, lune la nuit ---
	var sun_e := smoothstep(-0.05, 0.2, elev)
	var moon_e := 1.0 - smoothstep(-0.25, -0.05, elev)
	var light_dir := sun_direction if elev > -0.05 else -sun_direction
	sun.basis = Basis.looking_at(-light_dir, Vector3.UP)
	var sun_color := Color(1.0, 0.55, 0.3).lerp(Color(1.0, 0.97, 0.9), smoothstep(0.0, 0.4, elev))
	var moon_color := Color(0.55, 0.65, 1.0)
	sun.light_color = sun_color if elev > -0.05 else moon_color
	sun.light_energy = 1.4 * sun_e * (1.0 - 0.75 * dark) + 0.14 * moon_e * (1.0 - 0.5 * dark)

	# --- Ambiance ---
	var amb_night := Color(0.05, 0.07, 0.15)
	var amb_day := Color(0.50, 0.58, 0.72)
	var amb := amb_night.lerp(amb_day, day_factor)
	amb = amb.lerp(amb * 0.6, dark)
	amb += Color(0.5, 0.55, 0.7) * flash * 0.5
	env.ambient_light_color = amb
	env.ambient_light_energy = 1.0

	# --- Brouillard ---
	var fog_night := Color(0.03, 0.04, 0.08)
	var fog_day := Color(0.66, 0.75, 0.87)
	var fog_col := fog_night.lerp(fog_day, day_factor)
	fog_col = fog_col.lerp(Color(1.0, 0.6, 0.4) * 0.8, twilight * 0.35)
	fog_col = fog_col.lerp(Color(0.36, 0.38, 0.42) * (0.25 + 0.75 * day_factor), dark * 0.7)
	env.fog_light_color = fog_col
	RenderingServer.global_shader_parameter_set("sky_reflect", fog_col.lerp(Color(0.45, 0.62, 0.95), day_factor * (1.0 - dark) * 0.5))
	env.fog_density = FOG_BASE_DENSITY * WeatherManager.fog_mult
	env.volumetric_fog_density = 0.004 * WeatherManager.fog_mult
	env.volumetric_fog_albedo = fog_col.lerp(Color.WHITE, 0.4)

	# --- Ciel ---
	sky_mat.set_shader_parameter("sun_dir", sun_direction)
	sky_mat.set_shader_parameter("cloud_coverage", WeatherManager.cloud)
	sky_mat.set_shader_parameter("cloud_dark", dark)
	sky_mat.set_shader_parameter("flash", flash)

	RenderingServer.global_shader_parameter_set("day_level", day_factor)
