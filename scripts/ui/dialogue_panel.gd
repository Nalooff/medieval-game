class_name DialoguePanel
extends UIPanel
## Boîte de dialogue : texte progressif + choix (clic ou touches 1-4). Les noeuds viennent de DialogueDB.

var _speaker: Label
var _text: RichTextLabel
var _choices: VBoxContainer
var _npc: Node = null
var _node: Dictionary = {}
var _tween: Tween


func _ready() -> void:
	# Centré en bas de l'écran, 30 px au-dessus du bord ; grandit vers le haut et les côtés.
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	custom_minimum_size = Vector2(760, 230)
	offset_left = 0.0
	offset_right = 0.0
	offset_top = -30.0
	offset_bottom = -30.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var root := VBoxContainer.new()
	add_child(root)
	_speaker = UIStyle.label("", 22, UIStyle.GOLD)
	root.add_child(_speaker)
	_text = RichTextLabel.new()
	_text.custom_minimum_size = Vector2(720, 70)
	_text.fit_content = true
	_text.bbcode_enabled = true
	root.add_child(_text)
	_choices = VBoxContainer.new()
	root.add_child(_choices)
	EventBus.dialogue_requested.connect(start)


func start(npc: Node) -> void:
	if is_open:
		return
	_npc = npc
	open()
	EventBus.talked_to.emit(npc.npc_id)
	_show(DialogueDB.get_dialogue(npc))


func _show(node: Dictionary) -> void:
	_node = node
	_speaker.text = node["speaker"]
	_text.text = node["text"]
	_text.visible_ratio = 0.0
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_text, "visible_ratio", 1.0, clampf(node["text"].length() * 0.018, 0.2, 2.5))
	for c in _choices.get_children():
		c.queue_free()
	var i := 1
	for choice in node["choices"]:
		var b := Button.new()
		b.text = "%d. %s" % [i, choice["text"]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_choose.bind(choice))
		_choices.add_child(b)
		i += 1


func _choose(choice: Dictionary) -> void:
	AudioManager.play("ui_click")
	if choice.has("action"):
		DialogueDB.run_action(choice["action"], _npc)
	if choice.has("next"):
		_show(choice["next"])
	else:
		close()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := event as InputEventKey
	var idx := -1
	match k.physical_keycode:
		KEY_1: idx = 0
		KEY_2: idx = 1
		KEY_3: idx = 2
		KEY_4: idx = 3
		KEY_SPACE, KEY_ENTER:
			if _text.visible_ratio < 1.0:
				_tween.kill()
				_text.visible_ratio = 1.0
				get_viewport().set_input_as_handled()
				return
	if idx >= 0 and idx < _node["choices"].size():
		_choose(_node["choices"][idx])
		get_viewport().set_input_as_handled()


func _on_close() -> void:
	_npc = null
