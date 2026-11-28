extends Node
## Suivi des quêtes actives / terminées. Réagit aux événements du jeu via EventBus.

var active: Dictionary = {}      # quest_id -> {"step": int, "progress": int}
var completed: Array = []


func _ready() -> void:
	EventBus.npc_killed.connect(_on_npc_killed)
	EventBus.item_added.connect(_on_item_added)
	EventBus.location_entered.connect(_on_location_entered)


func reset() -> void:
	active.clear()
	completed.clear()
	QuestDB.reset()      # les quêtes dépendent des lieux générés (graine du monde)


## "available" | "active" | "done" | "locked" (prérequis non remplis)
func status(quest_id: String) -> String:
	if completed.has(quest_id):
		return "done"
	if active.has(quest_id):
		return "active"
	var q := QuestDB.get_quest(quest_id)
	for req in q.get("requires", []):
		if not completed.has(req):
			return "locked"
	return "available"


## Vrai si la quête peut être prise maintenant (non commencée, prérequis remplis).
func is_available(quest_id: String) -> bool:
	return status(quest_id) == "available"


func start(quest_id: String) -> bool:
	var q := QuestDB.get_quest(quest_id)
	if q.is_empty() or status(quest_id) != "available":
		return false
	active[quest_id] = {"step": 0, "progress": 0}
	var start_items: Dictionary = q.get("start_items", {})
	for item_id in start_items.keys():
		Inventory.add(item_id, int(start_items[item_id]))
	EventBus.quest_started.emit(quest_id)
	if q.has("chapter"):
		EventBus.notify.emit("— %s —" % q["chapter"], 6.0)
	EventBus.notify.emit("Nouvelle quête : %s" % q.title, 4.0)
	_enter_step(quest_id)
	return true


func current_objective(quest_id: String) -> Dictionary:
	if not active.has(quest_id):
		return {}
	var q := QuestDB.get_quest(quest_id)
	var step: int = active[quest_id].step
	var objectives: Array = q.objectives
	if step >= objectives.size():
		return {}
	return objectives[step]


func objective_text(quest_id: String) -> String:
	var obj := current_objective(quest_id)
	if obj.is_empty():
		return ""
	var text: String = obj.text
	if obj.type == "kill":
		text += " (%d/%d)" % [active[quest_id].progress, obj.count]
	elif obj.type == "collect":
		text += " (%d/%d)" % [mini(Inventory.count(obj.target), obj.count), obj.count]
	return text


## Texte affiché dans le HUD : jusqu'à 3 quêtes actives, intrigue principale d'abord.
func tracked_text() -> String:
	var ids: Array = active.keys()
	ids.sort_custom(func(x, y): return int(bool(QuestDB.get_quest(x).get("main", false))) > int(bool(QuestDB.get_quest(y).get("main", false))))
	var lines: PackedStringArray = []
	for id in ids.slice(0, 3):
		var q := QuestDB.get_quest(id)
		lines.append("%s%s\n  - %s" % ["★ " if q.get("main", false) else "", q.title, objective_text(id)])
	return "\n".join(lines)


## Sites à signaler sur la carte pour l'objectif courant d'une quête (ids de sites).
func objective_sites(quest_id: String) -> Array:
	var obj := current_objective(quest_id)
	var out: Array = []
	if obj.is_empty():
		return out
	var wg = GameState.worldgen
	match String(obj.type):
		"goto":
			out.append(String(obj.target))
		"talk":
			var sid := NpcDB.site_of(String(obj.target))
			if sid != "":
				out.append(sid)
		"collect":
			out.append_array(QuestDB.pickup_sites(String(obj.target)))
			if obj.target == "herb_bundle":
				out.append("brookham")
			elif obj.target == "bandit_insignia":
				out.append_array(["ruins_1", "ruins_2", "ruins_3"])
		"kill":
			if obj.target == "raven_chief":
				out.append(QuestDB.chief_camp())
			elif obj.target == "bandit" and wg != null:
				for s in wg.sites:
					if String(s["type"]) in ["ruins", "bandits"]:
						out.append(String(s["id"]))
	return out


## Retourne l'id de la quête qui attend qu'on parle à ce PNJ (objectif "talk"), sinon "".
func waiting_for_talk(npc_id: String) -> String:
	for id in active.keys():
		var obj := current_objective(id)
		if not obj.is_empty() and obj.type == "talk" and obj.target == npc_id:
			return id
	return ""


## Valide un objectif "talk" (choix de dialogue "turn_in").
func talk(npc_id: String) -> bool:
	var id := waiting_for_talk(npc_id)
	if id == "":
		return false
	_advance(id)
	return true


func _advance(quest_id: String) -> void:
	var q := QuestDB.get_quest(quest_id)
	# objets rendus à la validation de cette étape (ex. colis livré)
	var done_obj := current_objective(quest_id)
	var take: Dictionary = done_obj.get("take_items", {})
	for item_id in take.keys():
		Inventory.remove(item_id, int(take[item_id]))
	active[quest_id].step += 1
	active[quest_id].progress = 0
	if active[quest_id].step >= q.objectives.size():
		_complete(quest_id)
		return
	EventBus.quest_updated.emit(quest_id)
	EventBus.notify.emit("Objectif : %s" % objective_text(quest_id), 4.0)
	_enter_step(quest_id)


## À l'entrée d'une étape : validations immédiates (objets déjà possédés, cible déjà tuée).
func _enter_step(quest_id: String) -> void:
	var obj := current_objective(quest_id)
	if obj.is_empty():
		return
	if obj.type == "kill" and GameState.dead_npcs.has(String(obj.target)):
		active[quest_id].progress = int(obj.count)
		_advance(quest_id)
		return
	_check_collect(quest_id)


func _complete(quest_id: String) -> void:
	var q := QuestDB.get_quest(quest_id)
	var rewards: Dictionary = q.get("rewards", {})
	var take: Dictionary = rewards.get("take_items", {})
	for item_id in take.keys():
		Inventory.remove(item_id, int(take[item_id]))
	var gold := int(rewards.get("gold", 0))
	var items: Dictionary = rewards.get("items", {}).duplicate()
	# récompenses dépendant d'un choix fait plus tôt dans l'histoire
	var by_flag: Dictionary = q.get("rewards_by_flag", {})
	for flag in by_flag.keys():
		if GameState.flags.get(flag, false):
			var r: Dictionary = by_flag[flag]
			gold += int(r.get("gold", 0))
			var extra: Dictionary = r.get("items", {})
			for item_id in extra.keys():
				items[item_id] = int(items.get(item_id, 0)) + int(extra[item_id])
	Inventory.add_gold(gold)
	for item_id in items.keys():
		Inventory.add(item_id, int(items[item_id]))
	if rewards.has("flag"):
		GameState.set_flag(rewards.flag)
	var extra_text := ""
	var hp := int(rewards.get("max_hp", 0))
	if hp > 0:
		GameState.flags["bonus_hp"] = int(GameState.flags.get("bonus_hp", 0)) + hp
		if GameState.player != null and GameState.player.has_method("apply_hp_bonus"):
			GameState.player.apply_hp_bonus(true)
		extra_text = ", +%d vie max" % hp
	active.erase(quest_id)
	completed.append(quest_id)
	EventBus.quest_completed.emit(quest_id)
	EventBus.notify.emit("Quête terminée : %s (+%d or%s)" % [q.title, gold, extra_text], 5.0)


func _check_collect(quest_id: String) -> void:
	var obj := current_objective(quest_id)
	if obj.is_empty() or obj.type != "collect":
		return
	if Inventory.count(obj.target) >= int(obj.count):
		_advance(quest_id)
	else:
		EventBus.quest_updated.emit(quest_id)


func _on_item_added(_item_id: String, _count: int) -> void:
	for id in active.keys():
		_check_collect(id)


func _on_npc_killed(npc_id: String, faction: String) -> void:
	for id in active.keys():
		var obj := current_objective(id)
		if obj.is_empty() or obj.type != "kill":
			continue
		if obj.target == faction or obj.target == npc_id:
			active[id].progress += 1
			if active[id].progress >= int(obj.count):
				_advance(id)
			else:
				EventBus.quest_updated.emit(id)


func _on_location_entered(site_id: String) -> void:
	for id in active.keys():
		var obj := current_objective(id)
		if not obj.is_empty() and obj.type == "goto" and obj.target == site_id:
			_advance(id)


func to_dict() -> Dictionary:
	return {"active": active.duplicate(true), "completed": completed.duplicate()}


func from_dict(d: Dictionary) -> void:
	active = {}
	var a: Dictionary = d.get("active", {})
	for id in a.keys():
		active[id] = {"step": int(a[id].get("step", 0)), "progress": int(a[id].get("progress", 0))}
	completed = d.get("completed", []).duplicate()
	EventBus.quest_updated.emit("")
