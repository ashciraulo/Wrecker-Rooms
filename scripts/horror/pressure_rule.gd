class_name PressureRule
extends AreaRule
## The Pipeworks' rule: IF A PIPE KNOCKS, TURN ITS VALVE BEFORE IT BURSTS.
##
## Three or four times a shift (while the player is in the Pipeworks) a pipe starts knocking:
## heavy clanks from one valve somewhere down the corridors, its red lamp flashing and its
## gauge climbing to the red. The player has WINDOW seconds to find it and hold E on the
## wheel. If it reaches the red, the pipe bursts and the steam takes you.
## Leaving the Pipeworks while it knocks lets it vent on its own: nobody's there to scald.

const WINDOW := 25.0
const FIRST_WINDOW := 35.0
const SETTLE_TIME := 15.0
## The knocking valve is this far away (straight line) when one can be.
const NEAR := 12.0
const FAR := 32.0

var pipeworks: Pipeworks
var player: Node3D
var valve: PipeValve
var time_left := 0.0
var window := WINDOW
var _previous: PipeValve
var _strikes: Array[AudioStreamPlayer3D] = []
var _junctions: Array[Vector3] = []
var _costs: Array[float] = []
var _refresh := 0.0
var _guide := Vector3.ZERO
var _distance := 0.0
var _knock_t := 0.0
var _inside_time := 0.0


func _init() -> void:
	name = "PressureRule"
	reason_id = &"steam"
	fail_text = "The pipe knocked and knocked, and then it didn't. The steam takes you."
	first_day = 1
	min_delay = 32.0
	end_margin = 40.0
	rearm_gap = 32.0


func setup(p_pipeworks: Pipeworks, p_player: Node3D) -> void:
	pipeworks = p_pipeworks
	player = p_player
	for v in pipeworks.valves:
		v.bled.connect(_on_bled)


func _on_shift_started(day: int) -> void:
	super(day)
	_schedule.clear()
	_inside_time = 0
	# Stagger three opportunities across even the shortest shift. Longer shifts
	# have a fourth. The base rule still waits for active powerups and dialogue.
	var length := GameState.shift_length()
	var count := 4 if length >= 300 else 3
	for i in count:
		_schedule.append(min_delay + i * (length - min_delay - 75.0) / (count - 1) + _rng.randf_range(0, 8))


func _in_pipeworks() -> bool:
	return player != null and pipeworks.owns_point(player.global_position)


func _can_trigger() -> bool:
	if pipeworks == null or not _in_pipeworks() or _inside_time < SETTLE_TIME or GameState.shift_time_left < 45:
		return false
	# Do not start a timed search in the looping hall or behind the boiler.
	return pipeworks.to_local(player.global_position).z >= Pipeworks.LONG_START


func pick_valve() -> PipeValve:
	var good: Array = []
	var best: PipeValve = null
	var best_d := INF
	for v in pipeworks.valves:
		var d: float = v.global_position.distance_to(player.global_position)
		if d >= NEAR and d <= FAR:
			good.append(v)
		if absf(d - (NEAR + FAR) / 2.0) < best_d:
			best_d = absf(d - (NEAR + FAR) / 2.0)
			best = v
	if good.size() > 1:
		good.erase(_previous)
	return good[_rng.randi() % good.size()] if not good.is_empty() else best


func _trigger() -> void:
	start_knock(pick_valve())


func start_knock(v: PipeValve) -> void:
	var first: bool = not GameState.flags.get("pressure_rule.seen", false)
	GameState.flags["pressure_rule.seen"] = true
	valve = v
	_previous = v
	_map_junctions()
	_locate()
	window = FIRST_WINDOW if first else WINDOW
	time_left = window
	_knock_t = 0.0
	valve.start_knocking()
	Sfx.focus_sighting(1.8)
	Sfx.play_2d(&"terminal_beep", -9.0, 0.72)
	_strike(0.0)
	warn()
	if first:
		Prop.event("pressure_rule_intro")


func _process(delta: float) -> void:
	_inside_time = _inside_time + delta if _in_pipeworks() else 0.0
	super(delta)
	if not active or not is_instance_valid(valve):
		_silence()
		return
	if not _in_pipeworks():
		valve.stop()
		_silence()
		valve = null
		Sfx.tension = 0.0
		resolve()
		return
	Sfx.focus_valve()
	time_left -= delta
	_refresh -= delta
	if _refresh <= 0:
		_locate()
	for sound in _strikes:
		if is_instance_valid(sound):
			_position_sound(sound)
	var urgency := 1.0 - time_left / window
	valve.set_pressure(urgency)
	Sfx.tension = maxf(Sfx.tension, clampf(urgency * 0.85, 0.0, 0.85))
	_knock_t -= delta
	if _knock_t <= 0.0 and time_left > 0.0:
		_strike(urgency)
	if time_left <= 0.0:
		_burst()


# Sound reaches the listener via open corridors. Each of the 16 junctions
# connects to its neighbours on the grid. Ignore transient obstructions like cars.
func _clear(a: Vector3, b: Vector3) -> bool:
	var half: float = 7.0 - Pipeworks.CORR
	for block in Pipeworks.BLOCKS:
		var centre: Vector2 = block[0]
		var box := AABB(Vector3(centre.x-half,-2,centre.y-half), Vector3(2*half,6,2*half))
		if box.intersects_segment(a,b) != null:
			return false
	return true


func _map_junctions() -> void:
	_junctions.clear()
	_costs.clear()
	var dest := valve.position
	for x in Pipeworks.LINES:
		for z in Pipeworks.LINES:
			var j := Vector3(x, dest.y, z)
			_junctions.append(j)
			_costs.append(j.distance_to(dest) if _clear(j,dest) else INF)
	for i in _junctions.size():
		for k in _junctions.size():
			var diff := (_junctions[i] - _junctions[k]).abs()
			_costs[i] = minf(_costs[i], diff.x + diff.z + _costs[k])


func _locate() -> void:
	_refresh = .09
	var here := pipeworks.to_local(player.global_position)
	var dest := valve.position
	here.y = dest.y
	var source := dest
	_distance = here.distance_to(dest)
	if here.z < Pipeworks.LONG_START:
		source = Vector3(Pipeworks.LONG_X, dest.y, -21)
		_distance = here.distance_to(source) + _costs[4]
	elif not _clear(here,dest):
		# From a recessed car bay, lead the player out to its open face first.
		var start := here
		for block in Pipeworks.BLOCKS:
			var centre: Vector2 = block[0]
			if maxf(absf(here.x-centre.x),absf(here.z-centre.y)) < 7.0 - Pipeworks.CORR:
				start = Vector3(centre.x, dest.y, centre.y) + Pipeworks._notch_out(block[1])*7
				break
		var best := INF
		for i in _junctions.size():
			var j := _junctions[i]
			var cost := start.distance_to(j) + _costs[i]
			if cost < best and start.distance_to(j) > .6 and _clear(start,j):
				best = cost
				source = j
		if best < INF:
			_distance = here.distance_to(start) + best
			if start != here:
				source = start
	_guide = pipeworks.to_global(source)


func _position_sound(sound: AudioStreamPlayer3D) -> void:
	var delta_pos := _guide - player.global_position
	delta_pos.y = 0
	var facing := -player.global_basis.z.dot(delta_pos.normalized())
	Sfx.position_valve(sound, _guide, _distance, facing)


func _strike(urgency: float) -> void:
	_knock_t = lerpf(1.13, .46, urgency)
	_strikes = _strikes.filter(func(p): return is_instance_valid(p))
	var sound := Sfx.valve_knock(_guide, player.global_position, urgency)
	if sound:
		_position_sound(sound)
		_strikes.append(sound)


func _silence() -> void:
	for sound in _strikes:
		if is_instance_valid(sound):
			sound.stop()
			sound.queue_free()
	_strikes.clear()


func _on_bled(v: PipeValve) -> void:
	if not active or v != valve:
		return
	_silence()
	valve = null
	Sfx.tension = 0.0
	GameState.bump_stat(&"valves_bled")
	resolve()
	if not Prop.is_speaking():
		Prop.event_random("pressure_bled")


## The pipe bursts: a roar and the screen goes white.
func _burst() -> void:
	var v := valve
	_silence()
	valve = null
	v.stop()
	Sfx.tension = 0.0
	Sfx.play_3d(&"far_clang", v.global_position, 8.0, 0.5, 0.0)
	Sfx.play_2d(&"gullet_bite", -2.0, 1.0, &"SFX")
	var steam := ColorRect.new()
	steam.color = Color(0.95, 0.95, 0.93, 0.0)
	steam.set_anchors_preset(Control.PRESET_FULL_RECT)
	steam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layer := CanvasLayer.new()
	layer.layer = 3
	layer.add_child(steam)
	add_child(layer)
	if player and player.has_method(&"add_shake"):
		player.add_shake(0.8)
	var tw := create_tween()
	tw.tween_property(steam, "color:a", 0.97, 0.9)
	tw.tween_callback(func():
		layer.queue_free()
		break_rule())


func _cancel() -> void:
	if valve:
		valve.stop()
	_silence()
	valve = null
	Sfx.tension = 0.0
	super()
