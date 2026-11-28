extends Node
## Météo dynamique : machine à états (clair, nuageux, pluie, orage, brouillard).
## Les valeurs "cloud / rain / fog_mult / wind / dark" sont lissées et lues par SkyController.
## Expose aussi des paramètres globaux de shader (wind_strength) utilisés par la végétation.

enum State { CLEAR, CLOUDY, RAIN, STORM, FOG }

const NAMES := {
	State.CLEAR: "Dégagé", State.CLOUDY: "Nuageux", State.RAIN: "Pluie",
	State.STORM: "Orage", State.FOG: "Brouillard",
}

const PRESETS := {
	State.CLEAR: {"cloud": 0.25, "rain": 0.0, "fog": 1.0, "wind": 0.25, "dark": 0.0},
	State.CLOUDY: {"cloud": 0.65, "rain": 0.0, "fog": 1.3, "wind": 0.45, "dark": 0.25},
	State.RAIN: {"cloud": 0.85, "rain": 0.6, "fog": 2.2, "wind": 0.6, "dark": 0.5},
	State.STORM: {"cloud": 1.0, "rain": 1.0, "fog": 3.0, "wind": 1.0, "dark": 0.75},
	State.FOG: {"cloud": 0.5, "rain": 0.0, "fog": 6.0, "wind": 0.1, "dark": 0.3},
}

# Probabilités de transition (état courant -> {état suivant: poids})
const TRANSITIONS := {
	State.CLEAR: {State.CLEAR: 0.4, State.CLOUDY: 0.4, State.FOG: 0.1, State.RAIN: 0.1},
	State.CLOUDY: {State.CLEAR: 0.3, State.CLOUDY: 0.2, State.RAIN: 0.35, State.FOG: 0.05, State.STORM: 0.1},
	State.RAIN: {State.CLOUDY: 0.45, State.RAIN: 0.2, State.STORM: 0.2, State.CLEAR: 0.15},
	State.STORM: {State.RAIN: 0.6, State.CLOUDY: 0.4},
	State.FOG: {State.CLEAR: 0.5, State.CLOUDY: 0.5},
}

var state: int = State.CLEAR
var enabled := false

# Valeurs lissées courantes
var cloud := 0.25
var rain := 0.0
var fog_mult := 1.0
var wind := 0.25
var dark := 0.0
var lightning := 0.0   # 0..1, éclair actuel (décroît vite)

var _timer := 200.0
var _lightning_timer := 6.0
var _cam: Camera3D = null
var _rain_node: GPUParticles3D = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	# Déjà déclaré dans project.godot ([shader_globals]). (global_shader_parameter_get_list() est réservé à
	# l'éditeur : l'appeler en jeu produit une erreur.) On ne crée la variable que si le projet ne la déclare pas.
	if not ProjectSettings.has_setting("shader_globals/wind_strength"):
		RenderingServer.global_shader_parameter_add("wind_strength", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, wind)


func attach_to_camera(cam: Camera3D) -> void:
	_cam = cam
	if _rain_node == null:
		_rain_node = _make_rain()
		add_child(_rain_node)


func set_state(new_state: int, instant: bool = false) -> void:
	state = new_state
	_timer = _rng.randf_range(150.0, 360.0)
	if instant:
		var p: Dictionary = PRESETS[state]
		cloud = p.cloud
		rain = p.rain
		fog_mult = p.fog
		wind = p.wind
		dark = p.dark
	EventBus.weather_changed.emit(NAMES[state])


func state_name() -> String:
	return NAMES[state]


func next_state() -> void:
	set_state((state + 1) % State.size())


func _process(delta: float) -> void:
	if not enabled:
		return
	var client := NetManager.is_client()      # en ligne, la météo est décidée par l'hôte
	if Input.is_action_just_pressed("weather_next") and not GameState.is_ui_open() and not client:
		next_state()

	_timer -= delta
	if _timer <= 0.0:
		if client:
			_timer = 999.0
		else:
			set_state(_pick_next())

	var p: Dictionary = PRESETS[state]
	var k := 1.0 - exp(-delta * 0.12)
	cloud = lerpf(cloud, p.cloud, k)
	rain = lerpf(rain, p.rain, k)
	fog_mult = lerpf(fog_mult, p.fog, k)
	wind = lerpf(wind, p.wind, k)
	dark = lerpf(dark, p.dark, k)

	# Éclairs pendant l'orage
	lightning = maxf(0.0, lightning - delta * 4.0)
	if state == State.STORM:
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			lightning = 1.0
			_lightning_timer = _rng.randf_range(4.0, 14.0)

	RenderingServer.global_shader_parameter_set("wind_strength", wind)

	if _rain_node != null and _cam != null and is_instance_valid(_cam):
		_rain_node.global_position = _cam.global_position + Vector3(0.0, 14.0, 0.0)
		_rain_node.emitting = rain > 0.03
		_rain_node.amount_ratio = clampf(rain, 0.05, 1.0)


func _pick_next() -> int:
	var table: Dictionary = TRANSITIONS[state]
	var total := 0.0
	for w in table.values():
		total += w
	var r := _rng.randf() * total
	for s in table.keys():
		r -= table[s]
		if r <= 0.0:
			return s
	return State.CLEAR


func _make_rain() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Rain"
	p.amount = GameSettings.rain_amount
	p.lifetime = 1.1
	p.local_coords = false
	p.top_level = true
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-30, -35, -30), Vector3(60, 45, 60))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22.0, 0.5, 22.0)
	pm.direction = Vector3(0.15, -1.0, 0.05)
	pm.spread = 2.0
	pm.initial_velocity_min = 26.0
	pm.initial_velocity_max = 32.0
	pm.gravity = Vector3(0.0, -9.8, 0.0)
	p.process_material = pm
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.012, 0.55, 0.012)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.8, 0.9, 0.4)
	mesh.material = mat
	p.draw_pass_1 = mesh
	return p


func to_dict() -> Dictionary:
	return {"state": state, "timer": _timer}


func from_dict(d: Dictionary) -> void:
	set_state(int(d.get("state", State.CLEAR)), true)
	_timer = float(d.get("timer", 200.0))
