class_name OvertimeLurker
extends Node3D
## The Overtime, seen during the shift rather than after it: a harmless sighting.
##
## It turns up somewhere the player isn't looking, and does nothing until they look at it.
## Then it ducks back behind whatever it was hiding behind, or is simply gone, or (once
## it no longer passes for a person) it runs straight at them and disappears just before it reaches them. It never
## catches anyone and never ends a shift: only the clock-out threat and the area rules do.
##
## Modes:
##   PEEK    leaning out from behind a car, a shelf or a bench, or watching over a roof
##   STAND   standing still out in the open at the far end of the room, facing you
##   CROSS   walking from behind one thing to behind another, across a gap you can see
##   CHARGE  behind you in the open; a noise makes you turn, and it comes for you
##
## It doesn't wait silently. While unnoticed it gives the player reasons to look its way,
## every few seconds: the ceiling light nearest it flickers, something taps or knocks or
## drops right where it is, a spanner turns where nobody is working, or the Gofers stop
## and stare at it. Sounds come from its spot, so they lead the eye to it.
##
## Spots aren't hand-placed: the lurker samples the floor and ray-casts from the player's
## camera, so it uses whatever cover is there now (cars come and go).

signal finished(how: StringName)

enum Mode { PEEK, STAND, CROSS, CHARGE }

## Head-on: how close to the centre of view counts as looking at it.
const SEEN_DOT := 0.93
## Seconds of being looked at before it reacts.
const SEEN_HOLD := 0.65
## Closer than this and it goes whether or not you've looked.
const TOO_CLOSE := 3.5
const CHARGE_SPEED := 9.5
## It vanishes this far from the player at the end of a charge.
const CHARGE_STOP := 1.4
const CROSS_SPEED := 0.9
## Seconds before the first cue, then between cues, while it waits to be noticed.
const FIRST_CUE := Vector2(0.45, 1.0)
const CUE_GAP := Vector2(2.8, 4.0)
const CUES := [&"flicker", &"knock", &"drop", &"tap", &"spanner", &"gofers", &"creak"]
## How far it walks between cover, shortest first.
const CROSS_LENGTHS := [2.4, 3.2, 4.0, 4.8, 5.6, 6.4]
const ROOM_MIN := Vector2(-9.2, -6.6)
const ROOM_MAX := Vector2(9.2, 6.6)
const GRID_STEP := 0.8

var mode := Mode.PEEK
## The floor it may use (world XZ). The Workshop's room by default; in other areas, a box
## round the player (see WorkshopHorror.lurk_in).
var room_min := ROOM_MIN
var room_max := ROOM_MAX
var grid_step := GRID_STEP
## In an area other than the Workshop: the area's id, so every spot is checked to be in it
## and to have floor under it.
var zone: StringName = &""
var player: Node3D
var director: HorrorDirector
var blackout: Blackout
var figure: OvertimeFigure
## Whether a sighting may end in a (harmless) charge.
var allow_charge := false
## Seconds it waits to be noticed before slipping away unseen.
var life := 16.0
## &"waiting" -> &"staring" -> &"charging" / &"crossing" -> &"gone"
var state := &"waiting"
var reaction := &""
var spot := Vector3.ZERO
var lean_side := Vector3.ZERO
var cross_to := Vector3.ZERO
var seen_for := 0.0
var rng := RandomNumberGenerator.new()
## Set false to keep it silent (tests of the bare behaviour).
var cues_enabled := true
## The cues played so far, in order.
var cues_played: Array[StringName] = []

var _stare_left := 0.0
var _step_dist := 0.0
var _charge_time := 0.0
var _cue_timer := 0.0
var _flicker_light: Light3D
var _flicker_energy := 0.0
var _staring_gofers: Array = []


func _init() -> void:
	name = "OvertimeLurker"


# --- Placement -----------------------------------------------------------------------------

## Finds a spot for this mode and puts the figure there. Returns false (and frees itself)
## if there's nowhere that works from where the player is standing and looking.
func begin(p_mode: Mode) -> bool:
	mode = p_mode
	var found := find_spot(mode)
	if found.is_empty():
		queue_free()
		return false
	spot = found.pos
	figure = OvertimeFigure.new()
	figure.name = "Figure"
	add_child(figure)
	figure.appear(spot, _cam_pos())
	if cues_enabled and mode != Mode.CHARGE:
		ScareSpot.draw_attention(self, _cam_pos(), spot)
	_cue_timer = rng.randf_range(FIRST_CUE.x, FIRST_CUE.y)
	match mode:
		Mode.PEEK:
			lean_side = found.lean
			life = 30.0
			if lean_side.length() > 0.01:
				figure.set_lean(_lean_angle(lean_side))
		Mode.STAND:
			life = 30.0
		Mode.CROSS:
			cross_to = found.to
			life = 30.0
			_cue_timer = 0.3
			state = &"crossing"
			figure.face(cross_to)
		Mode.CHARGE:
			life = 16.0
			# Something behind you: make the player turn round.
			Sfx.focus_sighting()
			Sfx.sighting(&"ratchet_click", spot + Vector3.UP * 1.2, 2.0, 0.5, 0.05)
			Sfx.sighting(&"step", spot, 4.0, 0.55, 0.05)
	return true


func find_spot(m: Mode) -> Dictionary:
	if player == null or not is_inside_tree():
		return {}
	var cam := _cam_pos()
	var fwd := _cam_fwd()
	var options: Array[Dictionary] = []
	var x := room_min.x
	while x <= room_max.x + 0.001:
		var z := room_min.y
		while z <= room_max.y + 0.001:
			var p := Vector3(x, 0.0, z)
			var o := _try_spot(m, p, cam, fwd)
			if not o.is_empty():
				options.append(o)
			z += grid_step
		x += grid_step
	if options.is_empty():
		return {}
	if m != Mode.CHARGE:
		var heading := -player.global_basis.z
		var edge := options.filter(func(o):
			var offset: Vector3 = o.pos - player.global_position
			return heading.dot(offset.normalized()) > 0.62)
		if not edge.is_empty():
			return edge.pick_random()
	return options[rng.randi() % options.size()]


func _try_spot(m: Mode, p: Vector3, cam: Vector3, fwd: Vector3) -> Dictionary:
	var flat := Vector2(p.x - player.global_position.x, p.z - player.global_position.z)
	var d := flat.length()
	var head := p + Vector3.UP * 2.2
	# Looking down at a wheel shouldn't disqualify a whole room.
	var direction := fwd if m == Mode.CHARGE else -player.global_basis.z
	var dot := direction.dot((head - cam).normalized())
	match m:
		Mode.PEEK:
			if d < 5.0 or d > 14.0 or dot < -0.4 or dot > 0.8:
				return {}
		Mode.STAND:
			if d < 8.0 or d > 16.0 or dot < 0.2 or dot > 0.93:
				return {}
		Mode.CROSS:
			if d < 6.0 or d > 15.0 or dot < 0.3 or dot > 0.9:
				return {}
		Mode.CHARGE:
			if d < 7.5 or d > 12.0 or dot > -0.2:
				return {}
	if not _body_fits(p) or not _on_floor(p):
		return {}
	match m:
		Mode.PEEK:
			# Hidden from the hips to the chest; only the head shows, leaning out or over.
			if _clear(cam, p + Vector3.UP * 0.8) or _clear(cam, p + Vector3.UP * 1.3):
				return {}
			if _clear(cam, head):
				return {"pos": p, "lean": Vector3.ZERO}
			# Only lean around cover within arm's reach, never a distant obstruction.
			if _clear(p + Vector3.UP * 1.3, p + Vector3.UP * 1.3 + (cam-p).normalized()*1.25):
				return {}
			var side := Vector3(-(p - cam).z, 0, (p - cam).x).normalized()
			for lean in [side * 0.45, -side * 0.45, Vector3.ZERO]:
				if _clear(cam, head + lean):
					return {"pos": p, "lean": lean}
			return {}
		Mode.STAND, Mode.CHARGE:
			for h in [0.3, 1.3, 2.2]:
				if not _clear(cam, p + Vector3.UP * h):
					return {}
			return {"pos": p}
		Mode.CROSS:
			if _clear(cam, p + Vector3.UP * 1.3):
				return {}
			var side := Vector3(-(p - cam).z, 0, (p - cam).x).normalized()
			for dir in [side, -side]:
				for length in CROSS_LENGTHS:
					var to: Vector3 = p + dir * length
					var mid: Vector3 = p + dir * (length * 0.5)
					if not _in_room(to) or not _body_fits(to) or not _body_fits(mid):
						continue
					if _clear(cam, to + Vector3.UP * 1.3) or not _clear(cam, mid + Vector3.UP * 1.3):
						continue
					if not _path_free(p, to):
						continue
					return {"pos": p, "to": to}
			return {}
	return {}


func _in_room(p: Vector3) -> bool:
	return p.x >= room_min.x and p.x <= room_max.x and p.z >= room_min.y and p.z <= room_max.y and _on_floor(p)


## In its area, with floor under it (always true in the Workshop's own room).
func _on_floor(p: Vector3) -> bool:
	if zone == &"":
		return true
	if Workshop.area_id_at(p) != zone:
		return false
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.4, p + Vector3.DOWN * 0.4, Greybox.LAYER_WORLD)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Nothing solid where the figure would stand.
func _body_fits(p: Vector3) -> bool:
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.5, 2.0, 0.45)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), p + Vector3.UP * 1.15)
	q.collision_mask = Greybox.LAYER_WORLD
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _path_free(a: Vector3, b: Vector3) -> bool:
	var steps := maxi(2, ceili(a.distance_to(b) / 0.8))
	for i in range(1, steps):
		if not _body_fits(a.lerp(b, float(i) / steps)):
			return false
	return true


## Line of sight from `from` to `to` through the world (cars, shelves, walls).
func _clear(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, Greybox.LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or (hit.position as Vector3).distance_to(to) < 0.2


## Body tilt that moves the head by `offset` (sideways, in world space).
func _lean_angle(offset: Vector3) -> float:
	var amount := clampf(offset.length() / OvertimeFigure.HEIGHT, 0.0, 0.5)
	var a := asin(amount)
	# Positive rotation.z moves the head towards local -X.
	return a if offset.dot(figure.global_basis.x) < 0.0 else -a


# --- Being seen ---------------------------------------------------------------------------

func _cam() -> Node3D:
	if player and "camera" in player and player.camera:
		return player.camera
	return player


func _cam_pos() -> Vector3:
	var c := _cam()
	return c.global_position if c else Vector3.ZERO


func _cam_fwd() -> Vector3:
	var c := _cam()
	return -c.global_basis.z if c else Vector3.FORWARD


## Where the eye goes: its head, wherever it's leaning.
func look_point() -> Vector3:
	if figure == null:
		return spot
	var off := Vector3.ZERO
	if mode == Mode.PEEK:
		off = lean_side
	return figure.global_position + Vector3.UP * 2.2 + off


## The player is looking right at it, and nothing is in the way.
func is_seen() -> bool:
	if figure == null or not figure.visible or player == null:
		return false
	var cam := _cam_pos()
	var p := look_point()
	if _cam_fwd().dot((p - cam).normalized()) < SEEN_DOT:
		return false
	return _clear(cam, p)


func _player_dist() -> float:
	var a := player.global_position
	var b := figure.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()


func _process(delta: float) -> void:
	if state == &"gone" or figure == null:
		return
	if player == null or not is_instance_valid(player) or not is_instance_valid(figure):
		_end(&"cancelled")
		return
	# A rule threat, the bell or a failure: it isn't needed any more.
	if director and (not director.threats.is_empty() or director.has_failed or not GameState.shift_active or GameState.shift_time_left <= 0.0):
		_end(&"cancelled")
		return
	if mode == Mode.PEEK and lean_side.length() > .01 and state in [&"waiting",&"staring"]:
		if _clear(_cam_pos(), figure.global_position + Vector3.UP * 1.3):
			lean_side = Vector3.ZERO
			figure.set_lean(0)
			mode = Mode.STAND
	match state:
		&"waiting":
			_wait(delta)
		&"crossing":
			_cross(delta)
			if state == &"crossing":
				_wait(delta)
		&"staring":
			figure.face(player.global_position)
			_stare_left -= delta
			if _stare_left <= 0.0:
				_act()
		&"charging":
			_charge(delta)


func _wait(delta: float) -> void:
	life -= delta
	if cues_enabled:
		_cue_timer -= delta
		if _cue_timer <= 0.0:
			_cue_timer = rng.randf_range(CUE_GAP.x, CUE_GAP.y)
			play_cue()
	if is_seen():
		seen_for += delta
	else:
		seen_for = maxf(seen_for - delta * 0.5, 0.0)
	if seen_for >= SEEN_HOLD:
		_noticed()
	elif _player_dist() < TOO_CLOSE:
		_slip_away()
	elif life <= 0.0:
		_slip_away()


## The player has looked straight at it. Decide what it does.
func _noticed() -> void:
	reaction = pick_reaction()
	match mode:
		Mode.PEEK:
			# It holds your gaze for a beat, unless it's about to duck.
			_stare_left = 0.0 if reaction == &"duck" else rng.randf_range(0.3, 0.7)
		Mode.STAND, Mode.CROSS:
			_stare_left = rng.randf_range(0.9, 1.8)
		Mode.CHARGE:
			_stare_left = rng.randf_range(0.35, 0.6)
	state = &"staring"
	if mode == Mode.PEEK and reaction == &"duck":
		_act()


func pick_reaction() -> StringName:
	if mode == Mode.CHARGE:
		return &"charge"
	var r := rng.randf()
	match mode:
		Mode.PEEK:
			if allow_charge and r < 0.2:
				return &"charge"
			return &"duck" if rng.randf() < 0.55 else &"vanish"
		_:
			if allow_charge and r < 0.3:
				return &"charge"
			return &"vanish"


func _act() -> void:
	match reaction:
		&"duck":
			_duck()
		&"charge":
			_start_charge()
		_:
			_vanish()


## Unseen: it just isn't there any more next time they look.
func _slip_away() -> void:
	if mode == Mode.PEEK:
		reaction = &"duck"
		_duck()
	else:
		figure.visible = false
		_end(&"unseen")


## Back behind its cover, quick, and a single quiet step.
func _duck() -> void:
	state = &"ducking"
	var away := (figure.global_position - _cam_pos())
	away.y = 0.0
	away = away.normalized() * 0.6 - lean_side * 0.8
	var tw := create_tween().set_parallel()
	tw.tween_method(figure.set_lean, figure.get_lean(), 0.0, 0.16)
	tw.tween_property(figure, "global_position", figure.global_position + away, 0.18)
	tw.chain().tween_callback(func():
		figure.visible = false
		Sfx.play_3d(&"step", spot, -6.0, 0.7, 0.05)
		_end(&"ducked"))


## Gone between one frame and the next; sometimes the lights blink as it goes.
func _vanish() -> void:
	figure.visible = false
	if blackout and not blackout.is_dark and rng.randf() < 0.5:
		blackout.stutter(0.35)
	_end(&"vanished")


func _start_charge() -> void:
	state = &"charging"
	_charge_time = 0.0
	figure.set_lean(0.0)
	Sfx.tension = maxf(Sfx.tension, 0.7)


func _charge(delta: float) -> void:
	_charge_time += delta
	var to := player.global_position - figure.global_position
	to.y = 0.0
	var d := to.length()
	if d <= CHARGE_STOP or _charge_time > 3.0:
		_charge_hit()
		return
	var step := minf(CHARGE_SPEED * delta, d - CHARGE_STOP * 0.5)
	figure.global_position += to / d * step
	figure.face(player.global_position)
	_lurch(step, 1.6, -0.25)


## Right on top of you, then nothing: a bite, a red flash, a jolt. No harm done.
func _charge_hit() -> void:
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.25, 0.12)
	flash.light_energy = 3.0
	flash.omni_range = 4.0
	add_child(flash)
	flash.global_position = figure.global_position + Vector3(0, 2.0, 0) + (_cam_pos() - figure.global_position).normalized() * 0.6
	Sfx.play_2d(&"gullet_bite", 1.0, 1.0, &"SFX")
	if player.has_method(&"add_shake"):
		player.add_shake(0.8)
	figure.visible = false
	if blackout and not blackout.is_dark:
		blackout.stutter(0.4)
	state = &"gone"
	_cleanup_cues()
	var tw := flash.create_tween()
	tw.tween_property(flash, "light_energy", 0.0, 0.6)
	tw.tween_callback(func():
		Sfx.tension = 0.0
		finished.emit(&"charged")
		queue_free())


func _cross(delta: float) -> void:
	var to := cross_to - figure.global_position
	to.y = 0.0
	var d := to.length()
	if d < 0.05:
		figure.visible = false
		_end(&"unseen")
		return
	var step := minf(CROSS_SPEED * delta, d)
	figure.global_position += to / d * step
	_lurch(step, 1.3, -4.0)


## A slight lurch as it walks, and its footsteps.
func _lurch(step: float, stride: float, volume_db: float) -> void:
	_step_dist += step
	figure.stride(step)
	figure.set_lean(sin(_step_dist * 2.4) * 0.05)
	if _step_dist >= stride:
		_step_dist -= stride
		Sfx.play_3d(&"step", figure.global_position, volume_db, 0.6, 0.05)


func _end(how: StringName) -> void:
	if state == &"gone" and how != &"cancelled":
		return
	state = &"gone"
	_cleanup_cues()
	finished.emit(how)
	queue_free()


# --- Cues: getting the player to look ----------------------------------------------------

## Plays the next cue: never the same one twice running, and the light flickers first
## more often than not, because it's the one you can see from anywhere.
func play_cue(id: StringName = &"") -> StringName:
	var pool: Array = CUES.duplicate()
	if cues_played.is_empty() and id == &"":
		pool.erase(&"knock")  # The opening knock is still ringing.
	if not cues_played.is_empty():
		pool.erase(cues_played[-1])
	if id == &"":
		if cues_played.is_empty() and rng.randf() < 0.6:
			id = &"flicker"
		else:
			id = pool[rng.randi() % pool.size()]
	# Not every cue is possible right now (no light near, no Gofers): try the others.
	while not _run_cue(id):
		pool.erase(id)
		id = &"knock" if pool.is_empty() else pool[rng.randi() % pool.size()]
		if pool.is_empty():
			_run_cue(id)
			break
	if id not in [&"flicker", &"gofers"]:
		Sfx.focus_sighting(1.55 if id == &"tap" else .95)
	cues_played.append(id)
	return id


func _cue_pos() -> Vector3:
	return figure.global_position + Vector3.UP * 1.0 if figure else spot


func _run_cue(id: StringName) -> bool:
	match id:
		&"flicker":
			return _flicker_nearest_light()
		&"knock":
			# One recorded pattern already contains all three strikes.
			Sfx.sighting(&"sighting_knock", _cue_pos(), 1.0, 1.02, 0.02)
			return true
		&"drop":
			Sfx.sighting(&"clang", _cue_pos(), 4.0, 0.85, 0.08)
			_later(0.35, func(): if figure: Sfx.sighting(&"bolt_clink", _cue_pos() - Vector3.UP * 0.9, 2.0, 0.9, 0.1))
			_later(0.7, func(): if figure: Sfx.sighting(&"bolt_clink", _cue_pos() - Vector3.UP * 0.9, -2.0, 1.1, 0.1))
			return true
		&"tap":
			for i in 4:
				_later(i * 0.5, func(): if figure: Sfx.sighting(&"ratchet_click", _cue_pos() + Vector3.UP * 0.6, 4.0, 0.55, 0.02))
			return true
		&"spanner":
			Sfx.sighting(&"spanner_turn", _cue_pos(), 4.0, 0.7, 0.05)
			_later(0.8, func(): if figure: Sfx.sighting(&"spanner_turn", _cue_pos(), 4.0, 0.65, 0.05))
			return true
		&"creak":
			Sfx.sighting(&"building_creak", _cue_pos() + Vector3.UP, 6.0, 0.8, 0.05)
			return true
		&"gofers":
			return _gofers_stare()
	return false


## The ceiling light nearest it stutters and buzzes for a couple of seconds.
func _flicker_nearest_light() -> bool:
	if blackout and blackout.is_dark:
		return false
	var best: Light3D = null
	var best_d := 7.0
	for l in get_tree().get_nodes_in_group(&"area_lights"):
		if not (l is Light3D) or not l.is_inside_tree() or not l.visible:
			continue
		var d: float = (l.global_position - figure.global_position).length()
		if d < best_d:
			best = l
			best_d = d
	if best == null:
		return false
	_restore_light()
	_flicker_light = best
	_flicker_energy = best.light_energy
	var tw := create_tween()
	var t := 0.0
	while t < 2.0:
		var off := rng.randf_range(0.05, 0.2)
		var on := rng.randf_range(0.05, 0.3)
		tw.tween_callback(func():
			if is_instance_valid(best):
				best.light_energy = _flicker_energy * 0.05
				Sfx.play_3d(&"pipe_tick", best.global_position, 0.0, rng.randf_range(0.9, 1.4), 0.1))
		tw.tween_interval(off)
		tw.tween_callback(func(): if is_instance_valid(best): best.light_energy = _flicker_energy)
		tw.tween_interval(on)
		t += off + on
	tw.tween_callback(_restore_light)
	return true


func _restore_light() -> void:
	if _flicker_light and is_instance_valid(_flicker_light):
		_flicker_light.light_energy = _flicker_energy
	_flicker_light = null


## Every Gofer stops what it's doing and turns to look at it.
func _gofers_stare() -> bool:
	var gofers := get_tree().get_nodes_in_group(&"gofers")
	if gofers.is_empty():
		return false
	for g in gofers:
		if not is_instance_valid(g):
			continue
		g.set_physics_process(false)
		_staring_gofers.append(g)
		var flat := Vector3(figure.global_position.x, g.global_position.y, figure.global_position.z)
		if flat.distance_to(g.global_position) > 0.1:
			g.look_at(flat, Vector3.UP)
	_later(3.5, _release_gofers)
	return true


func _release_gofers() -> void:
	for g in _staring_gofers:
		if is_instance_valid(g):
			g.set_physics_process(true)
	_staring_gofers.clear()


func _exit_tree() -> void:
	_cleanup_cues()


func _cleanup_cues() -> void:
	_restore_light()
	_release_gofers()


## Runs fn after a delay, unless this node is gone by then.
func _later(seconds: float, fn: Callable) -> void:
	var tw := create_tween()
	tw.tween_interval(seconds)
	tw.tween_callback(fn)
