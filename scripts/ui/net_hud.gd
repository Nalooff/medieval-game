class_name NetHud
extends Control
## Liste des joueurs en ligne (haut à droite) : pseudo, ping, hôte.

var _box: VBoxContainer
var _title: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -270.0
	offset_right = -16.0
	offset_top = 150.0
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	_title = UIStyle.label("", 14, UIStyle.GOLD)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	NetManager.players_changed.connect(_rebuild)
	_rebuild()


func _rebuild() -> void:
	for c in _box.get_children():
		c.queue_free()
	visible = NetManager.is_online()
	if not NetManager.is_online():
		return
	var head := UIStyle.label("%s  (%d)" % [String(NetManager.lobby.get("name", "En ligne")), NetManager.players.size()], 14, UIStyle.GOLD)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_box.add_child(head)
	var ids := NetManager.players.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = NetManager.players[id]
		var txt := "%s%s" % ["★ " if id == 1 else "", String(p["name"])]
		if id == NetManager.my_id():
			txt += " (vous)"
		var ping := int(p.get("ping", 0))
		if ping > 0 and id != NetManager.my_id():
			txt += "  %d ms" % ping
		var l := UIStyle.label(txt, 14, Color(0.75, 1.0, 0.75) if bool(p.get("ready", false)) else Color(0.7, 0.7, 0.7))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_box.add_child(l)
