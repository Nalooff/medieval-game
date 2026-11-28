class_name QuestPanel
extends UIPanel
## Journal de quêtes : quêtes actives (objectif courant) et terminées.

var _text: RichTextLabel


func _ready() -> void:
	center_with_size(Vector2(640, 440))
	var root := VBoxContainer.new()
	add_child(root)
	root.add_child(UIStyle.label("Journal de quêtes", 24, UIStyle.GOLD))
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.custom_minimum_size = Vector2(600, 340)
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_text)
	root.add_child(UIStyle.label("[J] fermer", 13, Color(0.7, 0.7, 0.7)))


func _on_open() -> void:
	var t := ""
	if QuestManager.active.is_empty():
		t += "[i]Aucune quête active. Parle aux habitants : Aldric, à Aldermere, a besoin d'aide.[/i]\n\n"
	for id in QuestManager.active.keys():
		var q := QuestDB.get_quest(id)
		t += "[b][color=#e0b94c]%s[/color][/b]\n%s\n[color=#9fd18b]-> %s[/color]\n\n" % [q.title, q.summary, QuestManager.objective_text(id)]
	if not QuestManager.completed.is_empty():
		t += "[b]Terminées[/b]\n"
		for id in QuestManager.completed:
			t += "  - %s\n" % QuestDB.get_quest(id).title
	_text.text = t
