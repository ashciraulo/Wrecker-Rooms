class_name ShowroomHorror
extends AreaHorror
## The Showroom's horror, on top of the Workshop's. Adds:
##   - the Showroom's rule, PhoneRule: when a phone rings, answer it
##   - the Overtime in the maze: it comes in from the far rooms
##   - quiet moving walls: every so often a loose wall nobody is watching flips (ambient,
##     not a director scare, so the maze is never quite the one you remember)
##   - scares: a wall closing up right behind you; the Employee of the Week turning into
##     someone else with your name; a phone giving one ring and stopping; the lights in the
##     next room going out and coming back; footsteps on carpet with no one making them;
##     a display car turning on its plinth to face you

## Seconds between quiet wall flips (while the player is in the Showroom).
const SHIFT_GAP := Vector2(35.0, 70.0)

var showroom: Showroom
var rule: PhoneRule
var _shift_timer := 0.0


func _init(p_workshop: Workshop = null, p_showroom: Showroom = null) -> void:
	super(p_workshop, p_showroom)
	showroom = p_showroom
	name = "ShowroomHorror"
	dusk_bg = Color(0.03, 0.025, 0.01)


func _setup() -> void:
	rule = PhoneRule.new()
	add_child(rule)
	rule.setup(showroom, workshop.player)
	for c in [Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 4), Vector2i(0, 3)]:
		add_entry(Showroom.cell_center(c))
	_shift_timer = _rng.randf_range(SHIFT_GAP.x, SHIFT_GAP.y)
	if director == null:
		return
	register(&"wall_behind", _wall_behind, 1.2, 1, 180.0)
	register(&"eotw_swap", _eotw_swap, 0.9, 1, 400.0)
	register(&"single_ring", _single_ring, 0.8, 2, 240.0)
	register(&"next_room_dark", _next_room_dark, 1.0, 1)
	register(&"carpet_steps", _carpet_steps, 0.9, 1)
	register(&"car_faces_you", _car_faces_you, 0.7, 2, 300.0)


func _process(delta: float) -> void:
	if not in_area() or not GameState.shift_active:
		return
	_shift_timer -= delta
	if _shift_timer <= 0.0:
		_shift_timer = _rng.randf_range(SHIFT_GAP.x, SHIFT_GAP.y)
		showroom.try_shift()


# --- Scares ------------------------------------------------------------------------------------

## A loose wall near you closes (or opens) the moment you turn away, with a soft thud.
func _wall_behind() -> bool:
	var k = showroom.try_shift(true)
	if k == null:
		return false
	var at: Vector3 = showroom._edge_center(k) + Vector3.UP
	Sfx.play_3d(&"far_clang", at, -10.0, 0.6, 0.05)
	return true


## The board by the entrance shows someone else above "THAT'S YOU!", until you look away
## from it again.
func _eotw_swap() -> bool:
	if showroom.eotw_wrong or showroom.eotw == null:
		return false
	if view_dot(showroom.eotw.global_position) > 0.3:
		return false
	showroom.set_eotw_wrong(true)
	var watch := Timer.new()
	watch.wait_time = 0.25
	watch.autostart = true
	add_child(watch)
	var seen := [false]
	watch.timeout.connect(func():
		var dot := view_dot(showroom.eotw.global_position)
		if dot > 0.9 and player().global_position.distance_to(showroom.eotw.global_position) < 14.0:
			seen[0] = true
		elif seen[0] and dot < 0.2:
			showroom.set_eotw_wrong(false)
			watch.queue_free())
	later(240.0, func():
		if is_instance_valid(watch):
			showroom.set_eotw_wrong(false)
			watch.queue_free())
	return true


## One ring from a phone a few rooms off, then nothing. Not the rule; only a reminder.
func _single_ring() -> bool:
	if rule.active:
		return false
	var ph := rule.pick_phone()
	var s := HorrorSounds.play(&"phone_ring", ph.global_position, -4.0)
	if s:
		later(0.95, func():
			if is_instance_valid(s):
				s.stop()
				s.queue_free())
	return s != null


## The lights in a neighbouring room go out, then come back one at a time.
func _next_room_dark() -> bool:
	var here := showroom.cell_at(player().global_position)
	var near := showroom.maze.neighbours(here)
	if near.is_empty():
		return false
	var c: Vector2i = near.pick_random()
	var lights: Array = showroom.cell_lights.get(c, [])
	for l in lights:
		l.visible = false
	Sfx.play_3d(&"far_clang", showroom.to_global(Showroom.cell_center(c) + Vector3.UP * 2.8), -16.0, 1.6, 0.1)
	for i in lights.size():
		later(4.0 + i * 1.5, func():
			if is_instance_valid(lights[i]):
				lights[i].visible = true)
	return true


## Soft footsteps on the carpet in the next room, walking away.
func _carpet_steps() -> bool:
	var p := player()
	var back := -p.global_basis.z * -1.0
	var start := p.global_position + back * 6.0
	for i in 6:
		later(i * 0.55, func():
			Sfx.play_3d(&"step", start + back * (i * 0.7), -14.0, 0.8, 0.1))
	return true


## An untouched display car that has stopped turning is facing you when you look back.
func _car_faces_you() -> bool:
	var p := player()
	for i in showroom.bays.size():
		var car: Car = showroom.cars[i]
		if car == null or not is_instance_valid(car):
			continue
		if car.global_position.distance_to(p.global_position) > 18.0 or view_dot(car.global_position) > 0.2:
			continue
		var to := p.global_position - car.global_position
		var yaw := atan2(-to.z, to.x)  # car faces +X
		showroom.bays[i].yaw = yaw
		car.rotation.y = yaw
		return true
	return false
