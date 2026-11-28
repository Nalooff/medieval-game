extends Node
## Horloge du monde. 1 journée de jeu = DAY_LENGTH_SECONDS secondes réelles (20 min par défaut).
## hour : 0.0 .. 24.0

const DAY_LENGTH_SECONDS := 1200.0

var hour := 9.0
var day := 1
var time_scale := 1.0
var running := false


func _process(delta: float) -> void:
	if not running:
		return
	var previous := int(hour)
	hour += delta * time_scale * 24.0 / DAY_LENGTH_SECONDS
	if hour >= 24.0:
		hour -= 24.0
		day += 1
		EventBus.day_changed.emit(day)
	if int(hour) != previous:
		EventBus.hour_changed.emit(hour)

	if not GameState.is_ui_open() and not NetManager.is_client():     # en ligne : le temps est celui de l'hôte
		if Input.is_action_pressed("time_faster"):
			time_scale = minf(time_scale + delta * 20.0, 300.0)
		elif Input.is_action_pressed("time_slower"):
			time_scale = maxf(time_scale - delta * 20.0, 1.0)


func set_time(new_hour: float, new_day: int = -1) -> void:
	hour = fposmod(new_hour, 24.0)
	if new_day > 0:
		day = new_day


## Élévation du soleil : 1 à midi, -1 à minuit, 0 à 6h et 18h.
func sun_elevation() -> float:
	return sin((hour - 6.0) / 24.0 * TAU)


func is_night() -> bool:
	return hour < 5.5 or hour >= 20.5


func time_string() -> String:
	var h := int(hour)
	var m := int((hour - h) * 60.0)
	return "%02d:%02d" % [h, m]
