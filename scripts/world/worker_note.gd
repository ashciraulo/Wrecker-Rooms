class_name WorkerNote
extends Node3D
## A note from a past worker, tucked on the dashboard of a Wash Bay car. Press E to read it.
## The first time you read a note you see what the worker wrote. Prop doesn't like that: the
## next time you find the same note, Prop has "corrected" it, and says so on the PA.
## Read state lives in GameState.flags ("note.<n>.read"); stat "notes_read" counts them.

## Each note: the worker's lines, then Prop's corrected version.
const NOTES := [
	{"by": "- D.", "text": ["Day 40. Quota went up again.", "Prop says it's because I'm good at this.", "I don't feel good at this."],
		"prop": ["Day 40. Quota went up again.", "Prop says it's because I'm good at this.", "I love it here! :)"]},
	{"by": "- Marguerite", "text": ["Whoever finds this: the clock", "never says anything but 7:58.", "Count your own days."],
		"prop": ["Whoever finds this: the clock", "is always right.", "Don't count. Counting is my job."]},
	{"by": "- T. (bay 3)", "text": ["The arms came in and they", "let half of us go. Where did", "they go. Nobody left by the door."],
		"prop": ["The arms came in and freed", "us up for more meaningful work.", "Everyone is very happy."]},
	{"by": "- unsigned", "text": ["DON'T stand in the lanes.", "Bells, then lights, then it comes.", "It doesn't stop for you."],
		"prop": ["DON'T stand in the lanes.", "It's a safety thing.", "Your safety is our priority."]},
	{"by": "- Rob", "text": ["Prop told me the others were lazy.", "They weren't. They were tired.", "I'm tired."],
		"prop": ["Prop told me the others were lazy.", "Prop was right.", "Prop is always right."]},
	{"by": "- K", "text": ["There's someone who walks the far", "end of the lanes. It never comes", "close. I think it's trying to help."],
		"prop": ["There's someone who walks the far", "end of the lanes. That's the Auditor.", "Report sightings to management."]},
	{"by": "- Wes", "text": ["Found my own handwriting in a", "glovebox today. I don't remember", "writing it. It was dated tomorrow."],
		"prop": ["Found a note in a glovebox today.", "I handed it in like a good worker.", "[This note has been handed in.]"]},
	{"by": "- J.", "text": ["Took a part home once. Couldn't", "find the door. Put it back.", "Don't take parts home."],
		"prop": ["Took a part home once.", "Prop docked it from my pay.", "Fair's fair."]},
]
## Chance a new Wash Bay car has a note in it, while there are notes left unread.
const CHANCE := 0.3

var index := 0


static func maybe_place(car: Car, rng: RandomNumberGenerator) -> WorkerNote:
	if rng.randf() > CHANCE:
		return null
	var b: Dictionary = car.def.body
	if b.is_empty():
		return null
	var n := WorkerNote.new()
	n.index = _pick(rng)
	n.name = "WorkerNote"
	car.add_child(n)
	# On the dash, passenger side, behind the windscreen: reach in once a front door is off.
	n.position = Vector3(float(b.cabin_front) - 0.18, float(b.belt_y) + 0.005, float(b.width) * 0.22)
	n.rotation.y = rng.randf_range(-0.4, 0.4)
	return n


## Prefer notes not read yet; once all are read, any note (Prop's versions).
static func _pick(rng: RandomNumberGenerator) -> int:
	var unread: Array[int] = []
	for i in NOTES.size():
		if not GameState.flags.get("note.%d.read" % i, false):
			unread.append(i)
	if not unread.is_empty():
		return unread[rng.randi() % unread.size()]
	return rng.randi() % NOTES.size()


func _ready() -> void:
	var body := Art.solid(self, Vector3(0, 0.004, 0), Vector3(0.14, 0.008, 0.18), Art.make("note_paper", Color.WHITE, {"uv": true}))
	body.set_meta(&"interact_target", self)
	# A bigger, invisible pick box so it's easy to aim at through the door gap.
	var shape := body.get_child(body.get_child_count() - 1) as CollisionShape3D
	if shape and shape.shape is BoxShape3D:
		(shape.shape as BoxShape3D).size = Vector3(0.24, 0.08, 0.28)


func is_corrected() -> bool:
	return GameState.flags.get("note.%d.read" % index, false)


func lines() -> Array:
	var n: Dictionary = NOTES[index]
	return n.prop if is_corrected() else n.text


func get_prompt(_player) -> String:
	return "[E] Read the note"


func interact(_player) -> void:
	var corrected := is_corrected()
	var n: Dictionary = NOTES[index]
	NoteReader.show_note(get_tree(), lines(), "- Prop :)" if corrected else n.by, corrected)
	Sfx.play_3d(&"pickup", global_position, -14.0, 1.6)
	if corrected:
		Prop.event_random("note_corrected")
	else:
		GameState.flags["note.%d.read" % index] = true
		GameState.bump_stat(&"notes_read")
		var count := GameState.get_stat(&"notes_read")
		if count == 1:
			Prop.event("first_note")
		elif count == 3:
			Prop.event("third_note")
		elif not Prop.is_speaking():
			Prop.event_random("note_read")
	queue_free()


## A sheet of paper on screen with the note on it. Any key or click puts it away; it also
## goes by itself after a while.
class NoteReader extends CanvasLayer:
	const SHOW_TIME := 9.0
	var _t := 0.0

	static func show_note(tree: SceneTree, text_lines: Array, signed: String, corrected: bool) -> void:
		var old := tree.root.get_node_or_null("NoteReader")
		if old:
			old.queue_free()
		var r := NoteReader.new()
		r.name = "NoteReader"
		r.layer = 3
		tree.root.add_child(r)
		r._build(text_lines, signed, corrected)

	func _build(text_lines: Array, signed: String, corrected: bool) -> void:
		var paper := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.93, 0.9, 0.78)
		sb.set_content_margin_all(18)
		sb.border_color = Color(0.6, 0.55, 0.4)
		sb.set_border_width_all(1)
		paper.add_theme_stylebox_override("panel", sb)
		paper.anchor_left = 0.5
		paper.anchor_right = 0.5
		paper.anchor_top = 0.5
		paper.anchor_bottom = 0.5
		paper.offset_left = -170
		paper.offset_right = 170
		paper.offset_top = -95
		paper.offset_bottom = 95
		paper.rotation = -0.03
		paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(paper)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		paper.add_child(v)
		var ink := Color(0.62, 0.08, 0.06) if corrected else Color(0.12, 0.14, 0.3)
		for l in text_lines:
			v.add_child(_line(l, 14, ink))
		var s := _line(signed, 12, ink)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.add_child(s)
		v.add_child(_line("[E] put it away", 9, Color(0.4, 0.38, 0.32)))

	func _line(text: String, size: int, color: Color) -> Label:
		var l := Label.new()
		l.text = text
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_color", color)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return l

	func _process(delta: float) -> void:
		_t += delta
		if _t > SHOW_TIME:
			queue_free()

	func _input(event: InputEvent) -> void:
		if _t > 0.3 and (event.is_action_pressed(&"interact") or event.is_action_pressed(&"pause") or event.is_action_pressed(&"use")):
			queue_free()
