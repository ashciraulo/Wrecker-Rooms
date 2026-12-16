class_name WashRule
extends AreaRule
## The Wash Bay's rule: STAY OUT OF THE WASH LANES WHILE THE CYCLE RUNS.
##
## Once or twice a shift (while the player is in the Wash Bay) one lane's cycle starts: its
## bells ring and its amber lamps light. WINDOW seconds later the brush gantry spins up and
## runs the length of the lane and back, over the cars. Anyone standing in that lane when
## the brushes reach them goes through the wash, and the shift is over. The lane picked is
## usually the one the player is working in, so the rule always matters.

const WINDOW := 10.0
## The very first cycle gives more time, while the player learns the rule.
const FIRST_WINDOW := 16.0
## Seconds for the gantry to run down the lane, and back.
const RUN_TIME := 7.0
const RETURN_TIME := 5.0
## How close (along the lane) the brushes must be to catch you.
const CATCH_DEPTH := 0.9
## Seconds the player must have been in the Wash Bay before a cycle can start.
const SETTLE_TIME := 15.0

var wash: WashBay
var player: Node3D
var lane := -1
var time_left := 0.0
var window := WINDOW
var running := false
var gantry_z := WashBay.GANTRY_PARK

var _bell_t := 0.0
var _flash_t := 0.0
var _run_t := 0.0
var _returning := false
var _inside_time := 0.0
var _motor: AudioStreamPlayer3D


func _init() -> void:
	name = "WashRule"
	reason_id = &"wash"
	fail_text = "The bells rang and you stayed in the lane. It doesn't stop for you."
	first_day = 1
	min_delay = 50.0
	end_margin = 40.0


func setup(p_wash: WashBay, p_player: Node3D) -> void:
	wash = p_wash
	player = p_player
	_motor = AudioStreamPlayer3D.new()
	_motor.name = "WashMotor"
	_motor.stream = Sfx.loop_stream(&"amb_tension_drone") if Sfx.has_sound(&"amb_tension_drone") else null
	_motor.unit_size = 10.0
	_motor.max_distance = 50.0
	_motor.pitch_scale = 1.6
	_motor.volume_db = -2.0
	_motor.bus = &"SFX"
	wash.add_child(_motor)


func _count_for_day(day: int) -> int:
	return 2 if day >= 3 and _rng.randf() < 0.6 else 1


func _in_wash() -> bool:
	return player != null and Workshop.area_id_at(player.global_position) == &"wash_bay"


func _can_trigger() -> bool:
	return wash != null and _in_wash() and _inside_time >= SETTLE_TIME


## Which lane the cycle runs: the player's own lane most of the time, else a random one.
func _pick_lane() -> int:
	var mine := wash.lane_at(player.global_position)
	if mine >= 0 and _rng.randf() < 0.75:
		return mine
	# The lane nearest the player across, so they still have to think about it.
	var l := wash.to_local(player.global_position)
	var best := 0
	for i in WashBay.LANES.size():
		if absf(l.x - WashBay.LANES[i]) < absf(l.x - WashBay.LANES[best]):
			best = i
	return best if _rng.randf() < 0.6 else _rng.randi() % WashBay.LANES.size()


func _trigger() -> void:
	start_cycle(_pick_lane())


## Starts a cycle on a lane (tests call this directly).
func start_cycle(li: int) -> void:
	var first: bool = not GameState.flags.get("wash_rule.seen", false)
	GameState.flags["wash_rule.seen"] = true
	lane = li
	window = FIRST_WINDOW if first else WINDOW
	time_left = window
	running = false
	_returning = false
	_bell_t = 0.0
	gantry_z = WashBay.GANTRY_PARK
	warn()
	if first:
		Prop.event("wash_rule_intro")
	elif not Prop.is_speaking():
		Prop.event_random("wash_warn")


func _process(delta: float) -> void:
	_inside_time = _inside_time + delta if _in_wash() else 0.0
	super(delta)
	if lane < 0:
		return
	var g := wash.gantries[lane]
	if not running:
		if not active:
			return
		time_left -= delta
		var urgency := 1.0 - time_left / window
		Sfx.tension = maxf(Sfx.tension, clampf(urgency * 0.85, 0.0, 0.85)) if _in_wash() else Sfx.tension
		_bell_t -= delta
		if _bell_t <= 0.0:
			_bell_t = lerpf(1.2, 0.45, urgency)
			HorrorSounds.play(&"overtime_bell", wash.to_global(Vector3(WashBay.LANES[lane], 3.0, WashBay.LANE_SOUTH + 0.4)), -4.0, 1.5)
		_flash_t += delta
		wash.set_lane_warning(lane, fmod(_flash_t, 0.6) < 0.35)
		if time_left <= 0.0:
			_start_run()
		return
	# The gantry runs down the lane, brushes spinning, then back to its park.
	_run_t += delta
	var brushes := g.get_node("Brushes") as Node3D
	for b in brushes.get_children():
		if b.position.y > 2.0:
			b.rotation.x += delta * 14.0
		else:
			b.rotation.y += delta * (14.0 if b.position.x < 0 else -14.0)
	if not _returning:
		var t := clampf(_run_t / RUN_TIME, 0.0, 1.0)
		var prev := gantry_z
		gantry_z = lerpf(WashBay.GANTRY_PARK, WashBay.LANE_SOUTH, t)
		g.position.z = gantry_z
		if active and _caught_between(prev, gantry_z):
			_caught()
			return
		if t >= 1.0:
			_returning = true
			_run_t = 0.0
			if active:
				resolve()
				if not Prop.is_speaking() and _in_wash():
					Prop.event_random("wash_clear")
	else:
		var t := clampf(_run_t / RETURN_TIME, 0.0, 1.0)
		gantry_z = lerpf(WashBay.LANE_SOUTH, WashBay.GANTRY_PARK, t)
		g.position.z = gantry_z
		if t >= 1.0:
			_finish()


## True if the player is in the running lane and the brushes passed them this frame.
func _caught_between(z0: float, z1: float) -> bool:
	if player == null or wash.lane_at(player.global_position) != lane:
		return false
	var pz := wash.to_local(player.global_position).z
	return pz >= z0 - CATCH_DEPTH and pz <= z1 + CATCH_DEPTH


## Is the player standing in the lane that's about to run (for the HUD and tests)?
func player_in_danger() -> bool:
	return active and player != null and wash.lane_at(player.global_position) == lane


func _start_run() -> void:
	running = true
	_run_t = 0.0
	wash.set_lane_warning(lane, true)
	_motor.position = Vector3(WashBay.LANES[lane], 2.0, (WashBay.LANE_NORTH + WashBay.LANE_SOUTH) / 2)
	if _motor.stream:
		_motor.play()
	Sfx.play_3d(&"far_clang", wash.to_global(Vector3(WashBay.LANES[lane], 3.0, WashBay.GANTRY_PARK)), 4.0, 0.7, 0.0)


## Through the wash: dragged along with the brushes, spun, the screen full of foam.
func _caught() -> void:
	var p := player
	active = false
	if "input_enabled" in p:
		p.input_enabled = false
	p.set_physics_process(false)
	Sfx.play_3d(&"clang", p.global_position + Vector3.UP, 6.0, 0.6, 0.0)
	if p.has_method(&"add_shake"):
		p.add_shake(1.0)
	var foam := ColorRect.new()
	foam.color = Color(0.75, 0.88, 0.95, 0.0)
	foam.set_anchors_preset(Control.PRESET_FULL_RECT)
	foam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layer := CanvasLayer.new()
	layer.layer = 3
	layer.add_child(foam)
	add_child(layer)
	var end := p.global_position + wash.global_basis * Vector3(0, 0.4, 3.0)
	var tw := p.create_tween().set_parallel(true)
	tw.tween_property(p, "global_position", end, 1.2).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "rotation:y", p.rotation.y + TAU * 1.5, 1.2)
	tw.tween_property(foam, "color:a", 0.95, 1.0)
	await tw.finished
	layer.queue_free()
	if director:
		director.end_threat(name)
		director.fail(reason_id, fail_text)
	broken.emit()


func _finish() -> void:
	running = false
	_returning = false
	wash.set_lane_warning(lane, false)
	wash.gantries[lane].position.z = WashBay.GANTRY_PARK
	_motor.stop()
	Sfx.tension = 0.0
	lane = -1


func _cancel() -> void:
	super()
	if lane >= 0 and not running:
		# Shift ended during the warning: put the lamps out, nothing runs.
		wash.set_lane_warning(lane, false)
		lane = -1
