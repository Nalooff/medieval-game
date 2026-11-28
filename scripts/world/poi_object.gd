class_name PoiObject
extends Node3D
## Objet interactif d'un point d'intérêt (touche E).
##   shrine    : prier -> soins + régénération (1 fois par jour)
##   menhir    : toucher la pierre -> légende + récompense unique
##   telescope : observer -> révèle les points d'intérêt alentour sur la carte
##   signpost  : panneau -> distances et directions des lieux proches
##   rest      : se reposer au coin du feu (1 fois par jour)
## Les autoloads sont lus dynamiquement : ce script est compilé très tôt (avant leur enregistrement).

const LORE := [
	"Les pierres murmurent le nom de ceux qui les ont dressées, il y a mille ans.",
	"Une chaleur douce monte de la pierre. Vous vous sentez observé, sans crainte.",
	"Des runes presque effacées forment un cercle : « Ici dort la mémoire de la vallée. »",
	"Le vent s'arrête un instant. Quelque chose, très loin sous vos pieds, vous répond.",
]

var kind := ""
var poi_id := ""
var _prompt := ""


func setup(object_kind: String, id: String, prompt: String) -> void:
	kind = object_kind
	poi_id = id
	_prompt = prompt


func _ready() -> void:
	add_to_group("interactable")


func can_interact(_player: Node) -> bool:
	return true


func get_prompt() -> String:
	return _prompt


static func _auto(autoload_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(autoload_name) if tree != null else null


static func _say(text: String, seconds: float = 4.0) -> void:
	var bus := _auto("EventBus")
	if bus != null:
		bus.notify.emit(text, seconds)


static func _sound(sound_name: String) -> void:
	var am := _auto("AudioManager")
	if am != null:
		am.play(sound_name)


func interact(player: Node) -> void:
	var gs := _auto("GameState")
	if gs == null:
		return
	var clock := _auto("WorldClock")
	var day: int = clock.day if clock != null else 1
	match kind:
		"shrine":
			var key := "poi_%s_day" % poi_id
			if int(gs.flags.get(key, 0)) == day:
				_say("Le sanctuaire reste silencieux aujourd'hui. Revenez demain.")
				return
			gs.flags[key] = day
			player.health.heal(player.health.max_health)
			player.stamina = player.max_stamina
			player.add_regen(1.5, 60.0)
			_sound("pickup")
			_say("Vous priez. Une lumière douce vous enveloppe : vous êtes soigné et bénit (régénération 1 min).", 5.0)
		"menhir":
			var line: String = LORE[absi(poi_id.hash()) % LORE.size()]
			var key2 := "poi_%s_touched" % poi_id
			if not bool(gs.flags.get(key2, false)):
				gs.flags[key2] = true
				var rng := RandomNumberGenerator.new()
				rng.seed = hash(poi_id)
				var gold := rng.randi_range(35, 80)
				var inv := _auto("Inventory")
				if inv != null:
					inv.add_gold(gold)
					inv.add("healing_potion", 1)
				_sound("pickup")
				_say("%s\nUne offrande oubliée : %d or et une potion de soin." % [line, gold], 6.0)
			else:
				_say(line, 5.0)
		"telescope":
			var wg = gs.worldgen
			if wg == null:
				return
			var here := Vector2(global_position.x, global_position.z)
			var found := 0
			for s in wg.sites:
				if not bool(s.get("poi", false)):
					continue
				if here.distance_to(s["pos"]) < 520.0 and not gs.flags.has("poi_reveal_" + String(s["id"])) and not gs.flags.has("visited_" + String(s["id"])):
					gs.flags["poi_reveal_" + String(s["id"])] = true
					found += 1
			_sound("pickup")
			if found > 0:
				_say("Vous scrutez l'horizon : %d lieu(x) d'intérêt repéré(s) ! (voir la carte, touche M)" % found, 5.0)
			else:
				_say("Vous contemplez le paysage. Rien de nouveau à l'horizon.")
		"signpost":
			_say(_signpost_text(gs), 7.0)
		"rest":
			var key3 := "poi_%s_rest" % poi_id
			if int(gs.flags.get(key3, 0)) == day:
				_say("Vous vous êtes déjà reposé ici aujourd'hui.")
				return
			gs.flags[key3] = day
			player.health.heal(40.0)
			player.stamina = player.max_stamina
			_sound("pickup")
			_say("Vous vous réchauffez près du feu. (+40 vie, endurance rétablie)")


func _signpost_text(gs: Node) -> String:
	var wg = gs.worldgen
	if wg == null:
		return "Le panneau est illisible."
	var here := Vector2(global_position.x, global_position.z)
	var list: Array = []
	for s in wg.sites:
		var t: String = s["type"]
		if t == "village" or t == "hamlet" or t == "castle":
			list.append([here.distance_to(s["pos"]), s])
	list.sort_custom(func(a, b): return a[0] < b[0])
	var lines: PackedStringArray = ["Panneau :"]
	for i in mini(3, list.size()):
		var d: float = list[i][0]
		var s2: Dictionary = list[i][1]
		lines.append("%s — %d m (%s)" % [s2["name"], int(round(d / 10.0)) * 10, compass(here, s2["pos"])])
	return "\n".join(lines)


## Direction cardinale de `to` vu depuis `from` (nord = -z).
static func compass(from: Vector2, to: Vector2) -> String:
	var d := to - from
	var ang := fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)
	var names := ["nord", "nord-est", "est", "sud-est", "sud", "sud-ouest", "ouest", "nord-ouest"]
	return names[int(round(ang / 45.0)) % 8]
