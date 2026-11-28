class_name ChatBox
extends Control
## Chat en ligne : T / Entrée pour écrire, Échap pour annuler. Les derniers messages restent visibles ~12 s.

const MAX_LINES := 9
const VISIBLE_FOR := 12.0

var _lines: VBoxContainer
var _edit: LineEdit
var _items: Array = []       # [Label, âge en secondes]
var _open := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 20.0
	offset_right = 560.0
	offset_top = -330.0
	offset_bottom = -92.0
	_lines = VBoxContainer.new()
	_lines.alignment = BoxContainer.ALIGNMENT_END
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lines.offset_bottom = -34.0
	add_child(_lines)
	_edit = LineEdit.new()
	_edit.visible = false
	_edit.max_length = 200
	_edit.placeholder_text = "Message... (Entrée pour envoyer, Échap pour annuler)"
	_edit.anchor_top = 1.0
	_edit.anchor_bottom = 1.0
	_edit.anchor_right = 1.0
	_edit.offset_top = -30.0
	_edit.text_submitted.connect(_submit)
	add_child(_edit)
	NetManager.chat_message.connect(_on_message)
	visible = NetManager.is_online()
	NetManager.players_changed.connect(func(): visible = NetManager.is_online())


func _exit_tree() -> void:
	if _open:
		GameState.pop_ui()
		_open = false


func _on_message(sender: String, text: String, system: bool) -> void:
	var l := UIStyle.label(text if system else "%s : %s" % [sender, text], 16, Color(0.75, 0.9, 1.0) if system else Color(1, 1, 1))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 520
	_lines.add_child(l)
	_items.append([l, 0.0])
	while _items.size() > MAX_LINES:
		var old: Array = _items.pop_front()
		(old[0] as Label).queue_free()


func _process(delta: float) -> void:
	for it in _items:
		it[1] += delta
		var a := 1.0
		if not _open and it[1] > VISIBLE_FOR:
			a = clampf(1.0 - (it[1] - VISIBLE_FOR) / 2.0, 0.0, 1.0)
		(it[0] as Label).modulate.a = a


func _unhandled_input(event: InputEvent) -> void:
	if not _open and event.is_action_pressed("chat") and NetManager.is_online() and not GameState.is_ui_open():
		_open_input()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _open and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_close_input()
		get_viewport().set_input_as_handled()


func _open_input() -> void:
	_open = true
	GameState.push_ui()
	_edit.visible = true
	_edit.text = ""
	_edit.call_deferred("grab_focus")


func _close_input() -> void:
	if not _open:
		return
	_open = false
	_edit.release_focus()
	_edit.visible = false
	GameState.pop_ui()


func _submit(text: String) -> void:
	NetManager.send_chat(text)
	_close_input()
