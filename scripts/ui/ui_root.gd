class_name UIRoot
extends CanvasLayer
## Conteneur de toute l'interface en jeu : HUD, fenêtres, overlays, et raccourcis globaux.

signal quit_to_title_requested
signal host_session_requested(opts: Dictionary)
signal join_session_requested(address: String, port: int, password: String, player_name: String, kind: String)

var hud: Hud
var inventory: InventoryPanel
var quests: QuestPanel
var dialogue: DialoguePanel
var shop: ShopPanel
var pause: PauseMenu
var invite_panel: InvitePanel
var join_panel: JoinPanel
var overlays: Overlays
var map: MapPanel


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	hud = Hud.new()
	inventory = InventoryPanel.new()
	quests = QuestPanel.new()
	dialogue = DialoguePanel.new()
	shop = ShopPanel.new()
	pause = PauseMenu.new()
	invite_panel = InvitePanel.new()
	join_panel = JoinPanel.new()
	overlays = Overlays.new()
	map = MapPanel.new()
	for c in [hud, inventory, quests, dialogue, shop, map, pause, invite_panel, join_panel, overlays]:
		root.add_child(c)
	root.add_child(NetHud.new())     # liste des joueurs (visible seulement en ligne)
	root.add_child(ChatBox.new())    # chat (T / Entrée)

	pause.quit_to_title_requested.connect(func(): quit_to_title_requested.emit())
	# Pause > Inviter / Rejoindre : on ouvre le panneau avant de fermer la pause (le blocage des entrées ne retombe jamais à 0)
	pause.invite_requested.connect(func():
		invite_panel.open()
		pause.close())
	pause.join_requested.connect(func():
		join_panel.open()
		pause.close())
	invite_panel.back_requested.connect(func():
		pause.open()
		invite_panel.close())
	join_panel.back_requested.connect(func():
		pause.open()
		join_panel.close())
	invite_panel.host_requested.connect(func(opts: Dictionary): host_session_requested.emit(opts))
	join_panel.join_requested.connect(func(address: String, port: int, password: String, player_name: String, kind: String):
		join_session_requested.emit(address, port, password, player_name, kind))
	EventBus.ui_state_changed.connect(_on_ui_state)


func _on_ui_state(open: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


func _any_modal_open() -> bool:
	return dialogue.is_open or shop.is_open or pause.is_open or invite_panel.is_open or join_panel.is_open or inventory.is_open or quests.is_open or map.is_open


func _unhandled_input(event: InputEvent) -> void:
	if not GameState.in_game:
		return
	var player: PlayerController = GameState.player as PlayerController
	if player != null and player.health.is_dead:
		return
	if event.is_action_pressed("pause"):
		if dialogue.is_open:
			dialogue.close()
		elif shop.is_open:
			shop.close()
		elif inventory.is_open:
			inventory.close()
		elif quests.is_open:
			quests.close()
		elif map.is_open:
			map.close()
		elif invite_panel.is_open:
			invite_panel.close()
		elif join_panel.is_open:
			if not join_panel.is_busy():      # pas de fermeture pendant une tentative de connexion
				join_panel.close()
		elif pause.is_open:
			pause.close()
		else:
			pause.open()
	elif event.is_action_pressed("inventory"):
		if inventory.is_open:
			inventory.close()
		elif not _any_modal_open():
			inventory.open()
	elif event.is_action_pressed("quest_log"):
		if quests.is_open:
			quests.close()
		elif not _any_modal_open():
			quests.open()
	elif event.is_action_pressed("map"):
		if map.is_open:
			map.close()
		elif not _any_modal_open():
			map.open()
	elif event.is_action_pressed("quick_save") and not _any_modal_open():
		SaveManager.save_game("manual")
	elif event.is_action_pressed("quick_load") and not dialogue.is_open:
		SaveManager.load_latest()
