class_name AuditorClue
extends Node3D
## One of the Auditor's notes: an optional clue, one per area, for the Clock Out ending.
## The Auditor was a worker who tried to leave. The notes are scratched on a time card left
## somewhere out of the way. Reading one sets GameState flag "clue.<area>".
##
## Place one per area with AuditorClue.place(parent, area_id, text, position, yaw).
## Finale counts the clues that exist in the world, so an area without one never blocks
## the ending.

signal read(area: String)

var area := ""
var text := ""
var _card: MeshInstance3D


static func place(parent: Node3D, p_area: String, p_text: String, pos: Vector3, yaw := 0.0) -> AuditorClue:
	var c := AuditorClue.new()
	c.area = p_area
	c.text = p_text
	c.name = "AuditorClue_" + p_area
	parent.add_child(c)
	c.position = pos
	c.rotation.y = yaw
	return c


static func flag_key(p_area: String) -> String:
	return "clue." + p_area


func is_found() -> bool:
	return GameState.flags.get(flag_key(area), false)


func _ready() -> void:
	add_to_group(&"auditor_clues")
	# A time card pinned at an angle, with scratched tally marks round it.
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.set_meta(&"interact_target", self)
	add_child(body)
	Greybox.box_shape(body, Vector3(0, 0, 0.02), Vector3(0.3, 0.36, 0.06))
	_card = Art.box(body, Vector3(0, 0, 0.012), Vector3(0.12, 0.2, 0.004), Greybox.mat(Color(0.86, 0.8, 0.62), 0.0, false))
	_card.rotation.z = 0.18
	Art.box(body, Vector3(0.01, 0.07, 0.016), Vector3(0.03, 0.03, 0.004), Art.surface("steel_dark"))  # the pin
	var scratch := Greybox.mat(Color(0.75, 0.73, 0.68), 0.15, false)
	for i in 5:
		Art.box(body, Vector3(-0.13 + i * 0.012, -0.12, 0.004), Vector3(0.004, 0.07, 0.003), scratch)
	Art.box(body, Vector3(-0.106, -0.12, 0.005), Vector3(0.07, 0.004, 0.003), scratch).rotation.z = 0.6
	var l := Greybox.label(body, "R.", Vector3(0.005, -0.04, 0.016), 0.0025, Color(0.25, 0.08, 0.05), 32)
	l.rotation.z = 0.18
	_refresh()


func _refresh() -> void:
	if _card:
		_card.transparency = 0.35 if is_found() else 0.0


func get_prompt(_player) -> String:
	return "[E] Read the time card" if not is_found() else "[E] Read the time card again"


func interact(_player) -> void:
	var first := not is_found()
	GameState.flags[flag_key(area)] = true
	Sfx.play_3d(&"pickup", global_position, -6.0, 0.7, 0.05)
	ClueNote.show_note(get_tree(), text, first)
	_refresh()
	if first:
		GameState.bump_stat(&"clues_found")
		read.emit(area)


## A note pinned over the screen while you read it. Any key or a few seconds closes it.
class ClueNote extends CanvasLayer:
	var _age := 0.0

	static func show_note(tree: SceneTree, note: String, first: bool) -> void:
		for old in tree.get_nodes_in_group(&"clue_note"):
			old.queue_free()
		var n := ClueNote.new()
		n.add_to_group(&"clue_note")
		tree.root.add_child(n)
		n._build(note, first)

	func _build(note: String, first: bool) -> void:
		layer = 6
		var paper := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.86, 0.8, 0.62)
		sb.set_content_margin_all(14)
		paper.add_theme_stylebox_override("panel", sb)
		paper.set_anchors_preset(Control.PRESET_CENTER)
		paper.custom_minimum_size = Vector2(300, 0)
		paper.position = Vector2(-150, -70)
		paper.rotation = -0.03
		add_child(paper)
		var box := VBoxContainer.new()
		paper.add_child(box)
		var head := Label.new()
		head.text = "TIME CARD  -  NAME: R." + ("" if first else "   (read)")
		head.add_theme_font_size_override("font_size", 9)
		head.add_theme_color_override("font_color", Color(0.35, 0.3, 0.22))
		box.add_child(head)
		var body := Label.new()
		body.text = note
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size = Vector2(272, 0)
		body.add_theme_font_size_override("font_size", 12)
		body.add_theme_color_override("font_color", Color(0.3, 0.07, 0.04))
		box.add_child(body)
		var found := int(GameState.get_stat(&"clues_found"))
		var foot := Label.new()
		foot.text = "Cards found: %d" % found
		foot.add_theme_font_size_override("font_size", 9)
		foot.add_theme_color_override("font_color", Color(0.35, 0.3, 0.22))
		box.add_child(foot)

	func _process(delta: float) -> void:
		_age += delta
		if _age > 9.0:
			queue_free()

	func _input(event: InputEvent) -> void:
		if _age > 0.4 and (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
			queue_free()
