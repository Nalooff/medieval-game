extends Node
## Bus de signaux global. Aucun état ici : uniquement des signaux pour découpler les systèmes
## (UI, quêtes, inventaire, monde, combat...). Exemple : EventBus.notify.emit("Texte")

signal notify(text: String, duration: float)

# --- Inventaire / objets ---
signal inventory_changed
signal item_added(item_id: String, count: int)

# --- Combat ---
signal npc_killed(npc_id: String, faction: String)
signal player_damaged(amount: float)
signal player_died

# --- Quêtes / dialogues ---
signal quest_started(quest_id: String)
signal quest_updated(quest_id: String)
signal quest_completed(quest_id: String)
signal talked_to(npc_id: String)
signal location_entered(site_id: String)
signal dialogue_requested(npc: Node)
signal shop_requested(npc: Node)

# --- Temps / météo ---
signal hour_changed(hour: float)
signal day_changed(day: int)
signal weather_changed(state_name: String)

# --- Système ---
signal settings_changed
signal ui_state_changed(open: bool)
signal game_saved(ok: bool)
signal game_loaded(ok: bool)
