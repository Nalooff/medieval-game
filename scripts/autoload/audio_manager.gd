extends Node
## Audio : effets, musique, ambiances. TOUT est optionnel : si un fichier n'existe pas, rien ne se joue
## (aucune erreur). Dépose simplement des fichiers .ogg / .wav / .mp3 aux bons noms :
##   assets/audio/sfx/       sword_swing, hit, bow_shot, ui_click, footstep ...
##   assets/audio/music/     day, night, combat
##   assets/audio/ambience/  wind, rain, crickets, birds

const EXTS := ["ogg", "wav", "mp3"]

var _cache: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _music: AudioStreamPlayer
var _music_name := ""
var _loops: Dictionary = {}     # nom -> AudioStreamPlayer (ambiances en boucle)
var _timer := 0.0


func _ready() -> void:
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)
	_music = AudioStreamPlayer.new()
	_music.volume_db = -8.0
	add_child(_music)
	for n in ["wind", "rain", "crickets", "birds"]:
		var p2 := AudioStreamPlayer.new()
		p2.volume_db = -80.0
		add_child(p2)
		_loops[n] = p2
		var stream := _load_stream("ambience", n)
		if stream != null:
			p2.stream = stream
			p2.play()


func _load_stream(folder: String, sound_name: String) -> AudioStream:
	var key := folder + "/" + sound_name
	if _cache.has(key):
		return _cache[key]
	var stream: AudioStream = null
	for ext in EXTS:
		var path := "res://assets/audio/%s/%s.%s" % [folder, sound_name, ext]
		if ResourceLoader.exists(path):
			stream = load(path)
			break
	if stream != null and "loop" in stream and folder != "sfx":
		stream.loop = true
	_cache[key] = stream
	return stream


func play(sfx_name: String, volume_db: float = 0.0) -> void:
	var stream := _load_stream("sfx", sfx_name)
	if stream == null:
		return
	for p in _sfx_players:
		if not p.playing:
			p.stream = stream
			p.volume_db = volume_db
			p.pitch_scale = randf_range(0.95, 1.05)
			p.play()
			return


func play_music(music_name: String) -> void:
	if music_name == _music_name:
		return
	_music_name = music_name
	var stream := _load_stream("music", music_name)
	if stream == null:
		_music.stop()
		return
	_music.stream = stream
	_music.play()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 or not GameState.in_game:
		return
	_timer = 0.5
	# Ambiances pilotées par la météo et l'heure
	_set_loop("wind", lerpf(-30.0, -6.0, WeatherManager.wind))
	_set_loop("rain", lerpf(-40.0, -4.0, WeatherManager.rain) if WeatherManager.rain > 0.03 else -80.0)
	var night := WorldClock.is_night()
	_set_loop("crickets", -12.0 if night else -80.0)
	_set_loop("birds", -14.0 if (not night and WeatherManager.rain < 0.1) else -80.0)
	play_music("night" if night else "day")


func _set_loop(loop_name: String, target_db: float) -> void:
	var p: AudioStreamPlayer = _loops[loop_name]
	if p.stream == null:
		return
	p.volume_db = lerpf(p.volume_db, target_db, 0.4)
