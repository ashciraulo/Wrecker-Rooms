class_name OvertimeThreat
extends Node
## What happens if you don't clock out when the shift timer hits zero.
##
##   0 s   The bell rings at the time clock and Prop calls clock-out. The clock gets a red
##         emergency light so you can find it in the dark.
##   4 s   Lights start failing one by one, furthest from the time clock first, so the
##         last pool of light is the way out. The daylight in the windows goes with them.
##   30 s  The Overtime walks in through the furthest roller door. While it still looks like a
##         person it strolls to the time clock and clocks out in your name. Once the change is
##         obvious (OvertimeFigure.CHARGE_STAGE) it comes for you instead, faster the longer
##         you stay. Either way, if it gets there, the shift is lost.
##
## Punching the clock at any point ends it: the figure is gone and the lights come back.

signal started
signal figure_arrived(figure: OvertimeFigure)
signal ended

const CALL_DELAY := 4.0
const BLACKOUT_TIME := 22.0
const ARRIVE_AT := 30.0

var director: HorrorDirector
var blackout: Blackout
var player: Node3D
var clock: Node3D
## Where it can come in. The one furthest from the player is used.
var entries: Array[Vector3] = []
var active := false
var t := 0.0
var figure: OvertimeFigure
var fail_text := "The Gullet caught you. Clock out before the lights go dark."
var clocked_text := "Someone else clocked out in your name. Clock out before they reach the clock."

var _emergency: OmniLight3D
var _blackout_started := false


func _ready() -> void:
	GameState.shift_time_up.connect(func(_d): begin())
	GameState.clocked_out.connect(func(_d, _s): end())
	GameState.shift_started.connect(func(_d): end())


func setup(p_director: HorrorDirector, p_blackout: Blackout, p_player: Node3D, p_clock: Node3D) -> void:
	director = p_director
	blackout = p_blackout
	player = p_player
	clock = p_clock
	_emergency = OmniLight3D.new()
	_emergency.name = "EmergencyLight"
	_emergency.light_color = Color(1.0, 0.18, 0.1)
	_emergency.light_energy = 0.0
	_emergency.omni_range = 4.5
	_emergency.visible = false
	clock.add_child(_emergency)
	_emergency.position = Vector3(0, 0.6, 0.6)


func begin() -> void:
	if active or (director and director.has_failed):
		return
	active = true
	t = 0.0
	_blackout_started = false
	_pick_clock()
	if director:
		director.begin_threat(&"overtime")
	HorrorSounds.play(&"overtime_bell", clock.global_position + Vector3.UP * 0.4, 2.0)
	# GameState has Prop call time; the first time, Prop adds a warning.
	Prop.event("overtime_first")
	_emergency.visible = true
	started.emit()


func end() -> void:
	if not active:
		return
	active = false
	if figure and is_instance_valid(figure):
		figure.vanish()
	figure = null
	if director:
		director.end_threat(&"overtime")
	if _blackout_started and blackout:
		blackout.restore()
	_emergency.visible = false
	_emergency.light_energy = 0.0
	Sfx.tension = 0.0
	ended.emit()


func _process(delta: float) -> void:
	if not active or (director and director.has_failed):
		return
	t += delta
	# The emergency light pulses like a slow alarm.
	_emergency.light_energy = 0.9 + 0.7 * sin(t * 4.0)
	Sfx.tension = clampf(t / ARRIVE_AT, 0.0, 1.0)
	if not _blackout_started and t >= CALL_DELAY:
		_blackout_started = true
		if blackout:
			blackout.sequence(BLACKOUT_TIME, clock.global_position)
	if figure == null and t >= ARRIVE_AT:
		_spawn_figure()


## Every area has its own time clock (group &"time_clock"): the bell, the red light and the
## last pool of light belong to the one nearest the player.
func _pick_clock() -> void:
	if player == null or not player.is_inside_tree():
		return
	var best := clock
	for c in get_tree().get_nodes_in_group(&"time_clock"):
		if c is Node3D and (best == null or c.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
			best = c
	if best != null and best != clock:
		clock = best
		_emergency.reparent(clock, false)
		_emergency.position = Vector3(0, 0.6, 0.6)


## Where the figure can come in: markers in the group &"overtime_entries" near the player
## (areas 3 onwards place their own), else `entries`.
func _entry_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for m in get_tree().get_nodes_in_group(&"overtime_entries"):
		if m is Node3D and m.global_position.distance_to(player.global_position) < 120.0:
			out.append(m.global_position)
	return out if not out.is_empty() else entries


## Skips ahead (tests, debugging).
func advance_to(seconds: float) -> void:
	_process(maxf(seconds - t, 0.0))


func _spawn_figure() -> void:
	figure = OvertimeFigure.new()
	figure.name = "Gullet"
	player.get_parent().add_child(figure)
	var points := _entry_points()
	var at := points[0] if not points.is_empty() else Vector3(0, 0, -7)
	for e in points:
		if e.distance_to(player.global_position) > at.distance_to(player.global_position):
			at = e
	figure.appear(at, player.global_position)
	Sfx.focus_sighting()
	if not figure.charges():
		Sfx.sighting(&"door_rattle", at + Vector3.UP * 1.5, 4.0, 0.8, 0.0)
		figure.arrived.connect(_on_clock_reached)
		figure.walk_to(_way_to_clock(at), player)
		figure_arrived.emit(figure)
		return
	Sfx.sighting(&"door_rattle", at + Vector3.UP * 1.5, 8.0, 0.6, 0.0)
	Sfx.sighting(&"thump", at + Vector3.UP, 6.0, 0.5, 0.0)
	figure.caught.connect(_on_caught)
	figure.start_hunt(player)
	figure_arrived.emit(figure)


## Down the lane between two bays, then across the open floor to the time clock.
func _way_to_clock(from: Vector3) -> Array[Vector3]:
	var front := clock.global_position + clock.global_basis.z * 0.75
	front.y = 0.0
	var lane := -3.0 if from.x < -1.0 else 3.0
	return [Vector3(lane, 0, from.z), Vector3(lane, 0, 1.2), front]


## The person has reached the clock: they punch your card, look round at you, and that's that.
func _on_clock_reached() -> void:
	if not active:
		return
	Sfx.play_3d(&"clock_punch", clock.global_position, 4.0, 0.9, 0.0)
	await get_tree().create_timer(1.3).timeout
	if active and director:
		director.fail(&"overtime", clocked_text)


func _on_caught() -> void:
	if not active:
		return
	if director:
		await director.jumpscare(player, figure)
		if active:
			director.fail(&"overtime", fail_text)
