class_name FlickerLight
extends OmniLight3D
## Lumière de torche / feu de camp : scintillement + (option) allumée seulement la nuit.

@export var base_energy := 1.6
@export var flicker := 0.35
@export var only_at_night := false

var _t := 0.0
var _phase := 0.0


func _ready() -> void:
	_phase = randf() * 100.0
	shadow_enabled = false
	omni_range = 14.0
	light_color = Color(1.0, 0.62, 0.3)


func _process(delta: float) -> void:
	_t += delta
	if only_at_night:
		var on := WorldClock.hour < 6.5 or WorldClock.hour > 18.5
		visible = on
		if not on:
			return
	light_energy = base_energy * (1.0 + sin(_t * 11.0 + _phase) * flicker * 0.5 + sin(_t * 23.0 + _phase * 2.0) * flicker * 0.5)
