class_name WorkshopHorror
extends Node3D
## The Workshop's horror: sets up the director, the blackout, the clock-out threat (the
## Overtime), the radio rule, and the area's ambient scares. Added by Workshop after the
## room, props, player and ambience exist.
##
## Ambient scares escalate by day. Day 1 is nearly normal; the oddities pile up after.
##   day 1+  radio skip, lights stutter, a bang on a roller door
##   day 2+  a car horn from a stripped car, footsteps behind you, a part moved while you
##           weren't looking, the Gofers stop and watch you, a PA line meant for someone else
##   day 3+  the wall clock moves off 7:58, someone standing outside a high window
##
## The Overtime is seen on the floor too, from day 2, but never touches anyone during a
## shift (OvertimeLurker): peeking round a car or shelf, standing at the far end of the room,
## walking between cover. Looked at, it ducks back or is just gone. From day 3 it sometimes
## runs at the player instead, and vanishes right in front of them.
##
## From day 2 every shift has at least one sighting: one is booked somewhere in the middle
## of the shift and played when it's due (if the random pick hasn't already shown one).
##
## Timing: ambient scares come every 40-85 s of calm shift time, the same one never twice
## in a row, each sighting has its own cooldown, and after the radio has been switched
## back on there's a breather (no ambient scare for a while, no radio skips for 90 s, and
## the radio can't cut out again for RadioRule.REARM_GAP seconds).

const ENTRIES := [Vector3(-6, 0, -7.2), Vector3(0, 0, -7.2), Vector3(6, 0, -7.2)]
const WINDOWS := [Vector3(-9.9, 3.45, -5), Vector3(-9.9, 3.45, -1), Vector3(-9.9, 3.45, 3),
	Vector3(9.9, 3.45, -5), Vector3(9.9, 3.45, -1), Vector3(9.9, 3.45, 3)]
const FOOTSTEP_SPOTS := [Vector3(-8.5, 0, -6.5), Vector3(8.5, 0, -6.5), Vector3(-8.5, 0, 5.5),
	Vector3(0, 0, -7), Vector3(-3, 0, -6.8), Vector3(3, 0, -6.8)]

## Seconds of calm shift time between ambient scares.
const SCARE_GAP := Vector2(40.0, 85.0)
## No radio skips this soon after the radio rule was dealt with.
const RADIO_SKIP_CALM := 90.0
const SIGHTINGS := [&"overtime_peek", &"overtime_stand", &"overtime_cross", &"overtime_charge"]
## Where in the shift the booked sighting falls (fraction of shift length).
const SIGHTING_WINDOW := Vector2(0.2, 0.65)

var workshop: Node3D
var director: HorrorDirector
var blackout: Blackout
var overtime: OvertimeThreat
var radio_rule: RadioRule
var radio: WorkshopRadio
var lurker: OvertimeLurker
## Shift seconds until the booked sighting; INF when there isn't one (day 1, or done).
var sighting_due := INF
var sightings_this_shift := 0
var _shift_clock := 0.0
var _rng := RandomNumberGenerator.new()


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "Horror"


func _ready() -> void:
	_rng.randomize()
	if workshop == null:
		workshop = get_parent()
	director = HorrorDirector.new()
	director.name = "Director"
	director.scare_gap = SCARE_GAP
	add_child(director)

	blackout = Blackout.new()
	blackout.name = "Blackout"
	add_child(blackout)
	_tag_lights()
	blackout.collect(workshop)
	blackout.add_emissive(Art.surface("window"))

	var clock: Node3D = workshop.get_node_or_null("TimeClock")
	if clock:
		clock.add_to_group(&"time_clock")
	overtime = OvertimeThreat.new()
	overtime.name = "Overtime"
	add_child(overtime)
	overtime.setup(director, blackout, workshop.player, clock if clock else self)
	for e in ENTRIES:
		overtime.entries.append(e)

	var ambience: WorkshopAmbience = workshop.get_node_or_null("Ambience")
	radio = ambience.radio if ambience else null
	if radio:
		radio_rule = RadioRule.new()
		add_child(radio_rule)
		radio_rule.setup(radio, workshop.player)
		for s in FOOTSTEP_SPOTS:
			radio_rule.footstep_spots.append(s)
		_rule_sign()

	for s in FOOTSTEP_SPOTS:
		director.register_spot(&"footsteps", s)
	for w in WINDOWS:
		director.register_spot(&"glimpse", w)
	_register_events()

	GameState.shift_started.connect(_on_shift_started)
	director.scare_played.connect(func(id):
		if id in SIGHTINGS:
			sightings_this_shift += 1)


func _process(delta: float) -> void:
	if not GameState.shift_active or director == null or director.is_quiet():
		return
	_shift_clock += delta
	if _shift_clock < sighting_due:
		return
	if sightings_this_shift > 0:
		sighting_due = INF
		return
	if Prop.is_speaking() or not _player_in_workshop():
		return
	play_sighting()


## Shows the Overtime now, in whichever way fits where the player is. Retries a few
## seconds later if nothing fits.
func play_sighting() -> bool:
	var ids: Array = SIGHTINGS.filter(func(id): return GameState.day >= director.events[id].min_day)
	ids.shuffle()
	for id in ids:
		if director.play(id):
			sighting_due = INF
			director.tension = 0.0
			return true
	sighting_due = _shift_clock + 3.0
	return false


func _on_shift_started(day: int) -> void:
	sightings_this_shift = 0
	_shift_clock = 0.0
	sighting_due = INF
	if day >= 2:
		sighting_due = GameState.shift_length() * _rng.randf_range(SIGHTING_WINDOW.x, SIGHTING_WINDOW.y)
	if day == 2:
		later(3.0, func(): Prop.event("radio_rule_intro"))


## Puts the ceiling lights in the blackout group, with their tubes and their hum.
func _tag_lights() -> void:
	var meshes: Array[MeshInstance3D] = []
	for c in workshop.get_children():
		if c is MeshInstance3D and c.position.y > 4.6 and c.position.y < 4.72:
			meshes.append(c)
	var buzzes: Array[AudioStreamPlayer3D] = []
	var ambience := workshop.get_node_or_null("Ambience")
	if ambience:
		for c in ambience.get_children():
			if c is AudioStreamPlayer3D and c.global_position.y > 4.0:
				buzzes.append(c)
	for c in workshop.get_children():
		if c is OmniLight3D and c.position.y > 3.5:
			c.add_to_group(&"area_lights")
			var own_meshes := []
			for m in meshes:
				if Vector2(m.position.x, m.position.z).distance_to(Vector2(c.position.x, c.position.z)) < 0.5:
					own_meshes.append(m)
			c.set_meta(&"fixture_meshes", own_meshes)
			var own_buzz := []
			for b in buzzes:
				if b.global_position.distance_to(c.global_position) < 1.2:
					own_buzz.append(b)
			c.set_meta(&"buzz", own_buzz)
		elif c is OmniLight3D:
			# The Chute's lamp goes too.
			c.add_to_group(&"area_lights")


## A printed notice taped above the radio. One Label3D per line (multi-line Label3D draws
## stray glyphs in the Compatibility renderer).
func _rule_sign() -> void:
	var base := Vector3(9.97, 1.72, 0.95)
	var rot := Vector3(0, -PI / 2, 0)
	Art.quad(workshop, base, Vector2(0.58, 0.36), Greybox.mat(Color(0.93, 0.9, 0.8), 0.0, false), rot)
	var lines := [["HOUSE RULE", 0.002, Color(0.7, 0.1, 0.08), 0.11], ["KEEP THE RADIO ON", 0.0017, Color(0.08, 0.08, 0.08), 0.03],
		["It's for morale.", 0.0013, Color(0.25, 0.25, 0.25), -0.05], ["- Prop :)", 0.0013, Color(0.25, 0.25, 0.25), -0.11]]
	for line in lines:
		var l := Greybox.label(workshop, line[0], base + Vector3(-0.01, line[3], 0), line[1], line[2], 48)
		l.rotation = rot


# --- Ambient scares ---------------------------------------------------------------------

func _register_events() -> void:
	director.register_event(&"radio_skip", _radio_skip, 0.6, 1, 90.0)
	director.register_event(&"lights_stutter", _lights_stutter, 1.0, 1)
	director.register_event(&"door_bang", _door_bang, 0.8, 1)
	director.register_event(&"car_horn", _car_horn, 1.0, 2)
	director.register_event(&"footsteps_behind", _footsteps_behind, 1.0, 2)
	director.register_event(&"part_moved", _part_moved, 0.8, 2)
	director.register_event(&"gofers_watch", _gofers_watch, 0.8, 2)
	director.register_event(&"prop_wrong_channel", _prop_wrong_channel, 0.6, 2, 600.0)
	director.register_event(&"wall_clock", _wall_clock, 0.6, 3, 400.0)
	director.register_event(&"window_glimpse", _window_glimpse, 0.7, 3, 300.0)
	director.register_event(&"overtime_peek", func(): return _lurk(OvertimeLurker.Mode.PEEK), 1.6, 2, 90.0)
	director.register_event(&"overtime_stand", func(): return _lurk(OvertimeLurker.Mode.STAND), 1.0, 2, 150.0)
	director.register_event(&"overtime_cross", func(): return _lurk(OvertimeLurker.Mode.CROSS), 1.0, 2, 150.0)
	director.register_event(&"overtime_charge", func(): return _lurk(OvertimeLurker.Mode.CHARGE), 0.6, 3, 300.0)
	# These all happen in the Workshop: skip them while the player is out in the Back Lot
	# (BackLotHorror registers the yard's own).
	for id in director.events:
		var fn: Callable = director.events[id].fn
		# And nothing else while the Overtime is out: the room's cues should all point at it.
		director.events[id].fn = func() -> bool: return _player_in_workshop() and not _lurker_out() and fn.call()


func _lurker_out() -> bool:
	return lurker != null and is_instance_valid(lurker) and lurker.state != &"gone"


func _player_in_workshop() -> bool:
	var p := _player()
	return p != null and Workshop.area_id_at(p.global_position) == &"workshop"


func _player() -> Node3D:
	return workshop.player


func _view_dot(pos: Vector3) -> float:
	var p := _player()
	if p == null or not ("camera" in p) or p.camera == null:
		return 0.0
	var cam: Camera3D = p.camera
	return (-cam.global_basis.z).dot((pos - cam.global_position).normalized())


func _radio_skip() -> bool:
	if radio == null or not radio.is_on:
		return false
	if radio_rule and radio_rule.since_resolved() < RADIO_SKIP_CALM:
		return false
	radio.skip()
	later(0.7, radio.skip)
	return true


func _lights_stutter() -> bool:
	if blackout.is_dark:
		return false
	blackout.stutter(_rng.randf_range(0.8, 1.8))
	Sfx.play_3d(&"pipe_tick", Vector3(0, 4.6, 0), -4.0, 0.7, 0.1)
	return true


func _door_bang() -> bool:
	var door: Vector3 = ENTRIES.pick_random() + Vector3(0, 1.6, -0.6)
	Sfx.play_3d(&"thump", door, 8.0, 0.55, 0.05)
	Sfx.play_3d(&"door_rattle", door, 4.0, 0.9, 0.05)
	var p := _player()
	if p and p.global_position.distance_to(door) < 10.0 and p.has_method(&"add_shake"):
		p.add_shake(0.25)
	return true


func _car_horn() -> bool:
	# Only from a car whose battery is already out: it shouldn't be able to.
	var best: Node3D = null
	for c in workshop.cars:
		if c == null or not is_instance_valid(c):
			continue
		if "parts" in c and c.parts.has(&"battery") and c.parts[&"battery"].attached:
			continue
		best = c
	if best == null:
		return false
	var h := HorrorSounds.play(&"car_horn", best.global_position + Vector3.UP * 0.8, 0.0, _rng.randf_range(0.92, 1.0))
	if h:
		# Held a bit too long, then cut.
		later(_rng.randf_range(0.5, 1.0), func(): if is_instance_valid(h): h.stop())
	return true


func _footsteps_behind() -> bool:
	var p := _player()
	if p == null:
		return false
	var steps := _rng.randi_range(3, 5)
	for i in steps:
		later(0.55 * i, func():
			if p == null or not is_instance_valid(p):
				return
			var back: Vector3 = p.camera.global_basis.z if "camera" in p else Vector3.BACK
			back.y = 0.0
			var pos: Vector3 = p.global_position + back.normalized() * (3.5 - i * 0.4)
			# They stop when you turn round.
			if _view_dot(pos) < 0.3:
				Sfx.play_3d(&"step", pos, -2.0, 0.8, 0.06))
	return true


func _part_moved() -> bool:
	var p := _player()
	for part in get_tree().get_nodes_in_group(&"loose_parts"):
		if not is_instance_valid(part) or part.held or part.consumed or not workshop.is_ancestor_of(part):
			continue
		if _view_dot(part.global_position) > 0.2 or part.global_position.distance_to(p.global_position) < 4.0:
			continue
		# Stood up neatly in the middle of the aisle, somewhere you'll walk past.
		var spot := Vector3(_rng.randf_range(-7.0, 7.0), 0.6, _rng.randf_range(0.8, 1.6))
		if _view_dot(spot) > 0.2:
			spot.x = -spot.x
		part.global_position = spot
		part.global_rotation = Vector3(0, _rng.randf() * TAU, 0)
		if part is RigidBody3D:
			part.linear_velocity = Vector3.ZERO
			part.angular_velocity = Vector3.ZERO
		return true
	return false


func _gofers_watch() -> bool:
	var gofers := get_tree().get_nodes_in_group(&"gofers")
	var p := _player()
	if gofers.is_empty() or p == null:
		return false
	for g in gofers:
		g.set_physics_process(false)
		var flat := Vector3(p.global_position.x, g.global_position.y, p.global_position.z)
		if flat.distance_to(g.global_position) > 0.1:
			g.look_at(flat, Vector3.UP)
	later(_rng.randf_range(3.0, 4.5), func():
		for g in gofers:
			if is_instance_valid(g):
				g.set_physics_process(true))
	return true


func _prop_wrong_channel() -> bool:
	if Prop.is_speaking():
		return false
	Prop.event_random("wrong_channel")
	return true


func _wall_clock() -> bool:
	var wc: Label3D = workshop.get_node_or_null("WallClock")
	if wc == null or wc.text != "7:58":
		return false
	if _view_dot(wc.global_position) > 0.5:
		return false
	wc.text = ["7:59", "3:33", "8:00", "0:00"].pick_random()
	later(_rng.randf_range(20.0, 35.0), func():
		if is_instance_valid(wc):
			wc.text = "7:58")
	return true


func _window_glimpse() -> bool:
	# A window at the edge of view, so it's there when you glance across.
	var options: Array = []
	for w in director.spots_of(&"glimpse"):
		var d := _view_dot(w)
		if d > 0.3 and d < 0.85:
			options.append(w)
	if options.is_empty():
		return false
	var w: Vector3 = options.pick_random()
	var sil := Node3D.new()
	sil.name = "Glimpse"
	workshop.add_child(sil)
	sil.position = w + Vector3(0.05 * signf(w.x), 0, 0)
	var black := Greybox.mat(Color(0.015, 0.015, 0.015), 0.0, false)
	Art.box(sil, Vector3(0, 0.55, 0), Vector3(0.06, 0.5, 0.3), black)   # shoulders
	Art.box(sil, Vector3(0, 0.92, 0), Vector3(0.06, 0.24, 0.19), black)  # head
	var tw := sil.create_tween()
	tw.tween_interval(6.0)
	tw.tween_callback(sil.queue_free)
	# Gone the moment you look straight at it.
	var watch := Timer.new()
	watch.wait_time = 0.1
	watch.autostart = true
	sil.add_child(watch)
	var seen := [0.0]
	watch.timeout.connect(func():
		if _view_dot(sil.global_position + Vector3.UP * 0.7) > 0.96:
			seen[0] += 0.1
			if seen[0] >= 0.3:
				sil.queue_free())
	return true


## The Overtime, somewhere on the floor (see OvertimeLurker). One at a time.
func _lurk(mode: OvertimeLurker.Mode) -> bool:
	return lurk_in(mode, &"")


## The same sighting in another area (zone = its id): it picks its spot from the floor round
## the player, LURK_REACH metres each way, so it's always somewhere the player is working
## (Ash, 2026-12-17: in the big areas the scares were happening where nobody looks).
const LURK_REACH := 16.0

func lurk_in(mode: OvertimeLurker.Mode, zone: StringName) -> bool:
	if lurker and is_instance_valid(lurker):
		return false
	var p := _player()
	if p == null:
		return false
	var l := OvertimeLurker.new()
	l.player = p
	l.director = director
	l.blackout = blackout
	l.allow_charge = GameState.day >= 3
	l.rng.randomize()
	if zone != &"":
		l.zone = zone
		var c := Vector2(p.global_position.x, p.global_position.z)
		l.room_min = c - Vector2(LURK_REACH, LURK_REACH)
		l.room_max = c + Vector2(LURK_REACH, LURK_REACH)
		l.grid_step = 1.0
	workshop.add_child(l)
	if not l.begin(mode):
		return false
	lurker = l
	return true


## True while a sighting is out (anywhere).
func lurker_out() -> bool:
	return _lurker_out()


## Runs fn after a delay, unless this node is gone by then.
func later(seconds: float, fn: Callable) -> void:
	var tw := create_tween()
	tw.tween_interval(seconds)
	tw.tween_callback(fn)
