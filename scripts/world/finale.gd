class_name Finale
extends Node
## The endings, all decided at the Assembly's final quota set (see the plan's Endings).
##
## 1. Employee of the Month: finish the final set. Prop thanks you, the credits roll up the
##    screen while you keep working, and a new quota appears. It never stops: endless
##    "OBLIGATIONS" sets follow, each a little bigger.
## 2. Clock Out: read every Auditor time card (one per area, optional) and, once the final
##    set is on the board, a second, older time clock is standing at the end of the line.
##    Punch your card backwards. The doors open on a normal morning at 7:58.
## 3. Hostile Takeover (secret): own every automation upgrade at its top level. Once the
##    final set is on the board, the next thing down the line is Prop's own speaker box.
##    Strip it like a car.
##
## Endings are flags ("ending.<id>"), so they can all be seen in one save; the game always
## carries on afterwards.

signal ending_played(id: StringName)

const ENDLESS_TITLE := "OBLIGATIONS"

## The Assembly. Duck-typed: is_player_inside(), queue_special(kind) to send a special car
## down the line, auditor_clock_spot() -> Vector3 (local to the area) for the old clock.
var assembly: Node3D
var screen: EndingScreen
var auditor_clock: Node3D
var _takeover_queued := false


func _init(p_assembly: Node3D = null) -> void:
	assembly = p_assembly
	name = "Finale"


func _ready() -> void:
	screen = EndingScreen.new()
	screen.name = "EndingScreen"
	add_child(screen)
	ensure_endless_sets()
	GameState.quota_set_completed.connect(_on_set_completed)
	GameState.item_bought.connect(func(_id): _check_unlocks())
	GameState.stats_changed.connect(_check_unlocks)
	GameState.shift_started.connect(func(_d): _check_unlocks())
	_check_unlocks.call_deferred()


# --- The final set -----------------------------------------------------------------------

## Index of the last quota set that ships with the game (the last Assembly set).
static func final_index() -> int:
	var last := -1
	for i in GameState.quota_sets.size():
		var q: Dictionary = GameState.quota_sets[i]
		if q.get("area", "") == "assembly" and not q.get("endless", false):
			last = i
	return last


## True once the final set is on the board (or done).
static func at_final() -> bool:
	var i := final_index()
	return i >= 0 and GameState.quota_index >= i


static func ending_seen(id: StringName) -> bool:
	return GameState.flags.get("ending." + String(id), false)


func _on_set_completed(index: int) -> void:
	if index == final_index():
		employee_of_the_month()
	elif GameState.quota_sets[index].get("endless", false):
		Prop.event_random("endless_done")
	ensure_endless_sets()


func employee_of_the_month() -> void:
	if ending_seen(&"employee"):
		return
	GameState.flags["ending.employee"] = true
	Prop.event("as_finale")  # the final set's done_event; plays here too if it hasn't
	screen.play_over("EMPLOYEE OF THE MONTH")
	ending_played.emit(&"employee")


# --- Endless sets --------------------------------------------------------------------------
# Each endless set is made when the one before it is done, from the stats at that moment,
# and its targets are kept in flags so a reload builds the same board.

static func make_endless_set(n: int, from: Dictionary) -> Dictionary:
	var grow := pow(1.35, n)
	return {
		"title": ENDLESS_TITLE,
		"area": "assembly",
		"endless": true,
		"done_event": "endless_done",
		"tasks": [
			{"stat": "line_shipped", "target": int(from.get("line_shipped", 0)) + int(round(12 * grow)),
				"label": "Ship {target} cars, total"},
			{"stat": "line_earned", "target": int(from.get("line_earned", 0)) + int(round(4000000 * grow / 1000.0)) * 1000,
				"label": "Earn ${target} on the line, total"},
		],
	}


func ensure_endless_sets() -> void:
	var fi := final_index()
	if fi < 0 or GameState.quota_index <= fi:
		return
	var made: Array = GameState.flags.get("endless_sets", [])
	# Rebuild the ones made before (after a reload) ...
	var have := 0
	for q in GameState.quota_sets:
		if q.get("endless", false):
			have += 1
	for i in range(have, made.size()):
		GameState.quota_sets.append(_set_from_saved(made[i]))
	# ... and add one if the board has run out.
	while GameState.quota_index >= GameState.quota_sets.size():
		var n := made.size()
		var q := make_endless_set(n, {"line_shipped": GameState.get_stat(&"line_shipped"),
			"line_earned": GameState.get_stat(&"line_earned")})
		made.append(q.tasks.map(func(t): return int(t.target)))
		GameState.quota_sets.append(q)
	GameState.flags["endless_sets"] = made
	GameState.quotas_changed.emit()


func _set_from_saved(targets: Array) -> Dictionary:
	var q := make_endless_set(0, {})
	for i in mini(targets.size(), q.tasks.size()):
		q.tasks[i].target = int(targets[i])
	return q


# --- Clock Out -----------------------------------------------------------------------------

## Area ids with a time card in the world right now.
func clue_areas() -> Array[String]:
	var out: Array[String] = []
	for c in get_tree().get_nodes_in_group(&"auditor_clues"):
		if not c.area in out:
			out.append(c.area)
	return out


func all_clues_found() -> bool:
	var areas := clue_areas()
	if areas.is_empty():
		return false
	for a in areas:
		if not GameState.flags.get(AuditorClue.flag_key(a), false):
			return false
	return true


func clock_out_ready() -> bool:
	return at_final() and all_clues_found()


func _check_unlocks() -> void:
	if clock_out_ready() and auditor_clock == null and assembly:
		_place_auditor_clock()
	if at_final() and automation_complete() and not ending_seen(&"takeover") and not _takeover_queued and assembly:
		_takeover_queued = true
		assembly.queue_special(&"speaker_box")
		if not Prop.is_speaking():
			Prop.event("takeover_warning")


func _place_auditor_clock() -> void:
	auditor_clock = AuditorClock.new()
	auditor_clock.name = "AuditorClock"
	auditor_clock.finale = self
	assembly.add_child(auditor_clock)
	auditor_clock.position = assembly.auditor_clock_spot()
	Sfx.play_3d(&"clock_punch", auditor_clock.global_position, -4.0, 0.6, 0.0)


func clock_out_ending() -> void:
	GameState.flags["ending.clock_out"] = true
	Prop.clear()
	Sfx.tension = 0.0
	var p = _player()
	if p and "input_enabled" in p:
		p.input_enabled = false
	screen.play_full("7:58 AM", [
		"The card goes in upside down. The clock thinks about it, then runs backwards.",
		"The roller doors are open. Outside it's a normal morning. Birds. Traffic.",
		"Somebody's left a kettle on.",
		"You're not sure if you're leaving, or just about to start.",
	], Color(0.93, 0.92, 0.86), Color(0.15, 0.14, 0.12))
	ending_played.emit(&"clock_out")
	await screen.finished
	if p and "input_enabled" in p:
		p.input_enabled = true


# --- Hostile Takeover ----------------------------------------------------------------------

## Every upgrade marked as automation, at its top level.
static func automation_complete() -> bool:
	var any := false
	for u in GameState.upgrades:
		if u.automation:
			any = true
			if not GameState.is_maxed(u.id):
				return false
	return any


## How much of the automation is bought, 0 to 1 (shown to players chasing the secret).
static func automation_fraction() -> float:
	var have := 0
	var total := 0
	for u in GameState.upgrades:
		if u.automation:
			total += u.max_level
			have += GameState.level(u.id)
	return float(have) / float(total) if total > 0 else 0.0


func takeover_ending() -> void:
	if ending_seen(&"takeover"):
		return
	GameState.flags["ending.takeover"] = true
	Prop.clear()
	Prop.say("No. No, wait, you can't, I made y")
	Sfx.tension = 0.0
	var p = _player()
	await get_tree().create_timer(2.2).timeout
	Prop.clear()
	if p and "input_enabled" in p:
		p.input_enabled = false
	screen.play_full("HOSTILE TAKEOVER", [
		"The PA hisses, then nothing. The line keeps running. Nobody is standing at it.",
		"The machines don't need you, and they don't need it either.",
		"The quota board goes blank for the first time since you got here.",
	], Color(0.05, 0.06, 0.05), Color(0.75, 0.95, 0.7))
	ending_played.emit(&"takeover")
	await screen.finished
	if p and "input_enabled" in p:
		p.input_enabled = true


## Prop's speaker box, sent down the line like a car. Built in code: a cabinet shell with its
## grille, cone, magnet, amplifier and side panels bolted on.
static func speaker_box_def() -> CarDef:
	var d := CarDef.new()
	d.id = &"speaker_box"
	d.display_name = "Prop's speaker box"
	d.body_color = Color(0.32, 0.2, 0.12)
	d.shell_value = 1
	d.shell_boxes = PackedVector3Array([Vector3(0, 1.1, 0), Vector3(1.4, 1.6, 1.2)])
	var parts: Array[PartDef] = []
	parts.append(_part(&"grille", "Grille", "box", Vector3(0.06, 1.3, 1.0), Vector3(0.73, 1.15, 0), Color(0.15, 0.13, 0.1),
		PackedVector3Array([Vector3(0.03, 0.6, 0.45), Vector3(0.03, 0.6, -0.45), Vector3(0.03, -0.6, 0.45), Vector3(0.03, -0.6, -0.45)]), Vector3.RIGHT, []))
	parts.append(_part(&"cone", "Speaker cone", "wheel", Vector3(0.8, 0.8, 0.2), Vector3(0.62, 1.2, 0), Color(0.55, 0.5, 0.42),
		PackedVector3Array([Vector3(0.0, 0.36, 0.1), Vector3(0.0, -0.36, 0.1), Vector3(0.36, 0.0, 0.1)]), Vector3.BACK, ["grille"]))
	parts.append(_part(&"voice_coil", "Voice coil", "box", Vector3(0.3, 0.3, 0.3), Vector3(0.75, 0.5, 0), Color(0.6, 0.35, 0.15),
		PackedVector3Array([Vector3(0.15, 0.1, 0.1), Vector3(0.15, -0.1, -0.1)]), Vector3.RIGHT, ["cone"]))
	for side in [-1.0, 1.0]:
		var sid := StringName("panel_" + ("left" if side < 0 else "right"))
		parts.append(_part(sid, "Cabinet panel", "box", Vector3(1.2, 1.4, 0.05), Vector3(0, 1.1, side * 0.63), Color(0.32, 0.2, 0.12),
			PackedVector3Array([Vector3(0.5, 0.6, side * 0.03), Vector3(-0.5, 0.6, side * 0.03), Vector3(0.5, -0.6, side * 0.03), Vector3(-0.5, -0.6, side * 0.03)]),
			Vector3(0, 0, side), []))
	parts.append(_part(&"amplifier", "Amplifier", "box", Vector3(0.5, 0.25, 0.6), Vector3(-0.3, 1.98, 0), Color(0.2, 0.2, 0.22),
		PackedVector3Array([Vector3(0.2, 0.13, 0.25), Vector3(-0.2, 0.13, 0.25), Vector3(0.2, 0.13, -0.25), Vector3(-0.2, 0.13, -0.25)]), Vector3.UP, []))
	d.parts = parts
	return d


static func _part(id: StringName, label: String, shape: String, size: Vector3, pos: Vector3, color: Color,
		bolts: PackedVector3Array, normal: Vector3, requires: Array) -> PartDef:
	var p := PartDef.new()
	p.id = id
	p.display_name = label
	p.shape = shape
	p.size = size
	p.position = pos
	p.color = color
	p.weight = PartDef.Weight.LIGHT
	p.value = 1
	p.bolts = bolts
	p.bolt_normal = normal
	p.requires = PackedStringArray(requires)
	p.category = &"prop"
	return p


func _player() -> Node3D:
	var w := get_tree().get_first_node_in_group(&"world")
	return w.player if w and "player" in w else null


## The other time clock: older, rusted, its card already in the slot, face down.
class AuditorClock extends Node3D:
	var finale: Finale

	func _ready() -> void:
		var rust := Art.paint(Color(0.38, 0.24, 0.16), "painted_metal", 5.0)
		Art.solid(self, Vector3(0, 0.6, 0), Vector3(0.12, 1.2, 0.12), Art.surface("steel_dark"))
		var body := Art.solid(self, Vector3(0, 1.45, 0), Vector3(0.42, 0.56, 0.26), rust)
		body.set_meta(&"interact_target", self)
		Art.box(self, Vector3(0, 1.55, 0.135), Vector3(0.3, 0.16, 0.01), Greybox.mat(Color(0.05, 0.04, 0.03), 0.0, false))
		Greybox.label(self, "7:58", Vector3(0, 1.55, 0.142), 0.006, Color(0.6, 0.9, 1.0), 32, 0.27)
		Art.box(self, Vector3(0, 1.3, 0.15), Vector3(0.1, 0.16, 0.004), Greybox.mat(Color(0.86, 0.8, 0.62), 0.0, false))
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(0.75, 0.9, 1.0)
		lamp.light_energy = 1.2
		lamp.omni_range = 4.0
		lamp.position = Vector3(0, 2.2, 0.4)
		add_child(lamp)

	func get_prompt(_player) -> String:
		return "[Hold E] Punch your card backwards"

	func get_hold_time() -> float:
		return 3.0

	func interact(_player) -> void:
		Sfx.play_3d(&"clock_punch", global_position + Vector3.UP * 1.4, 0.0, 0.5, 0.0)
		finale.clock_out_ending()
