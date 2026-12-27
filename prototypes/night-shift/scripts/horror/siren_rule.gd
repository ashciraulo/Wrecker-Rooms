class_name SirenRule
extends AreaRule
## The Back Lot's rule: WHEN THE SIREN SOUNDS, GET UNDER A ROOF.
##
## Once or twice a shift (while the player is out in the yard) the yard siren wails. The
## crane lowers a big electromagnet and, when the countdown runs out, sweeps it right round
## the yard, following the player's distance from the mast. Anyone out in the open when it
## passes overhead is lifted off their feet. Roofed spots are the BackLot's shelters: the
## site office, the lean-to, the crane's generator shed and the container canopy. Going
## back into the Workshop is safe too.

const WINDOW := 20.0
## The very first siren gives more time, while the player learns the rule.
const FIRST_WINDOW := 30.0
const SWEEP_TIME := 8.0
const MAGNET_DROP := 10.0  # how far the magnet comes down under the trolley
const CATCH_ANGLE := 0.14  # radians either side of the jib
const CATCH_RADIUS := 2.6
## Seconds the player must have been in the yard before a siren can start.
const SETTLE_TIME := 15.0

var back_lot: BackLot
var player: Node3D
var time_left := 0.0
var window := WINDOW
var sweeping := false
var magnet: Node3D

var _siren: AudioStreamPlayer3D
var _hum: AudioStreamPlayer3D
var _yard_time := 0.0
var _sweep_t := 0.0
var _sweep_from := 0.0
var _magnet_cable: MeshInstance3D
var _pulse := 0.0


func _init() -> void:
	name = "SirenRule"
	reason_id = &"siren"
	fail_text = "The siren sounded and you stayed out in the open."
	first_day = 1
	min_delay = 60.0
	end_margin = 45.0


func setup(p_back_lot: BackLot, p_player: Node3D) -> void:
	back_lot = p_back_lot
	player = p_player
	# The electromagnet hangs under the trolley, out of sight up in the fog until needed.
	magnet = Node3D.new()
	magnet.name = "Magnet"
	back_lot.hook.add_child(magnet)
	magnet.position = Vector3(0, -2.6, 0)
	Art.cylinder(magnet, Vector3.ZERO, 1.25, 0.35, Art.surface("steel_dark"), 14)
	Art.cylinder(magnet, Vector3(0, 0.25, 0), 0.5, 0.2, Art.paint(Color(0.86, 0.66, 0.12), "painted_metal"), 10)
	Art.box(magnet, Vector3(0, -0.19, 0), Vector3(1.6, 0.02, 0.12), Art.surface("hazard"))
	_magnet_cable = Art.cylinder(back_lot.hook, Vector3(0, -1.3, 0), 0.03, 1.0, Art.surface("steel_dark"), 4)
	_set_magnet_drop(0.0)
	_siren = AudioStreamPlayer3D.new()
	_siren.name = "Siren"
	_siren.stream = siren_stream()
	_siren.unit_size = 30.0
	_siren.max_distance = 140.0
	_siren.volume_db = -2.0
	_siren.bus = &"SFX"
	back_lot.add_child(_siren)
	_siren.position = Vector3(BackLot.OFFICE.position.x + 2.7, 4.2, 0)
	# Siren horn on the office roof.
	var pole := Art.cylinder(back_lot, _siren.position + Vector3(0, -0.6, 0), 0.05, 1.2, Art.surface("steel_dark"), 6)
	pole.name = "SirenPole"
	Art.cylinder(back_lot, _siren.position + Vector3(0, 0.15, 0), 0.22, 0.3, Art.paint(Color(0.75, 0.12, 0.08), "painted_metal"), 10)
	_hum = AudioStreamPlayer3D.new()
	_hum.name = "MagnetHum"
	_hum.stream = Sfx.loop_stream(&"amb_tension_drone") if Sfx.has_sound(&"amb_tension_drone") else null
	_hum.unit_size = 8.0
	_hum.max_distance = 40.0
	_hum.pitch_scale = 0.5
	_hum.bus = &"SFX"
	magnet.add_child(_hum)


func _count_for_day(day: int) -> int:
	return 2 if day >= 3 and _rng.randf() < 0.5 else 1


func _in_yard() -> bool:
	return player != null and BackLot.is_back_lot_point(player.global_position)


func _can_trigger() -> bool:
	return back_lot != null and _in_yard() and _yard_time >= SETTLE_TIME and not back_lot.is_dropping()


func _trigger() -> void:
	var first: bool = not GameState.flags.get("siren_rule.seen", false)
	GameState.flags["siren_rule.seen"] = true
	window = FIRST_WINDOW if first else WINDOW
	time_left = window
	sweeping = false
	back_lot.crane_locked = true
	_siren.play()
	if _hum.stream:
		_hum.play()
	# The magnet comes down while the siren winds up.
	var tw := create_tween()
	tw.tween_method(_set_magnet_drop, 0.0, MAGNET_DROP, window * 0.6).set_trans(Tween.TRANS_SINE)
	warn()
	if first:
		Prop.event("siren_intro")
	elif not Prop.is_speaking():
		Prop.event_random("siren_warn")


func _process(delta: float) -> void:
	_yard_time = _yard_time + delta if _in_yard() else 0.0
	super(delta)
	if not active:
		return
	if not sweeping:
		time_left -= delta
		var urgency := 1.0 - time_left / window
		Sfx.tension = maxf(Sfx.tension, clampf(urgency * 0.9, 0.0, 0.9))
		_siren.pitch_scale = lerpf(0.9, 1.15, urgency)
		if time_left <= 0.0:
			_start_sweep()
		return
	_sweep_t += delta
	var yaw := _sweep_from + TAU * clampf(_sweep_t / SWEEP_TIME, 0.0, 1.0)
	back_lot.jib.rotation.y = yaw
	# The trolley rides out to wherever the player is.
	var r := _player_radius()
	back_lot.hook.position.x = move_toward(back_lot.hook.position.x, clampf(r, 3.0, BackLot.JIB_LENGTH), delta * 6.0)
	_pulse -= delta
	if _pulse <= 0.0:
		_pulse = 0.5
		Sfx.play_3d(&"building_creak", magnet.global_position, 2.0, 0.6, 0.1)
	if is_exposed() and _over_player(yaw):
		_caught()
		return
	if _sweep_t >= SWEEP_TIME:
		_finish(true)


## True if the player is out in the open in the yard (within the crane's reach).
func is_exposed() -> bool:
	if not _in_yard():
		return false
	if back_lot.is_sheltered(player.global_position):
		return false
	return _player_radius() <= BackLot.JIB_LENGTH + 2.0


func _player_radius() -> float:
	var l := back_lot.to_local(player.global_position) - BackLot.CRANE_POS
	return Vector2(l.x, l.z).length()


func _player_yaw() -> float:
	var l := back_lot.to_local(player.global_position) - BackLot.CRANE_POS
	return atan2(-l.z, l.x)


func _over_player(yaw: float) -> bool:
	var diff := absf(angle_difference(yaw, _player_yaw()))
	var r := _player_radius()
	return diff < CATCH_ANGLE or (r < CATCH_RADIUS)


func _start_sweep() -> void:
	sweeping = true
	_sweep_t = 0.0
	# Start opposite the player, so the magnet comes round to them halfway through.
	_sweep_from = _player_yaw() + PI
	back_lot.jib.rotation.y = _sweep_from
	_siren.pitch_scale = 1.2
	Sfx.play_3d(&"far_clang", magnet.global_position, 6.0, 0.5, 0.0)


## Lifts the player towards the magnet, then ends the shift.
func _caught() -> void:
	var p := player
	sweeping = false
	active = false
	_siren.stop()
	if "input_enabled" in p:
		p.input_enabled = false
	p.set_physics_process(false)
	Sfx.play_3d(&"clang", p.global_position + Vector3.UP, 8.0, 0.5, 0.0)
	if p.has_method(&"add_shake"):
		p.add_shake(1.0)
	var tw := p.create_tween()
	tw.tween_property(p, "global_position", p.global_position + Vector3.UP * 3.0, 1.1).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	await tw.finished
	if director:
		director.end_threat(name)
		director.fail(reason_id, fail_text)
	broken.emit()


## The sweep is over (or the shift ended): siren off, magnet back up, the crane is free.
func _finish(survived: bool) -> void:
	sweeping = false
	_siren.stop()
	_hum.stop()
	Sfx.tension = 0.0
	var tw := create_tween()
	tw.tween_method(_set_magnet_drop, MAGNET_DROP, 0.0, 3.0).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): back_lot.crane_locked = false)
	if active:
		resolve()
	if survived and not Prop.is_speaking():
		Prop.event_random("siren_clear")


func _cancel() -> void:
	super()
	if _siren and (_siren.playing or sweeping):
		_finish(false)


func _set_magnet_drop(d: float) -> void:
	magnet.position.y = -2.6 - d
	_magnet_cable.scale.y = 2.4 + d
	_magnet_cable.position.y = -0.2 - (2.4 + d) / 2.0


## A wind-up air-raid style wail, made in code: a rising and falling tone with a growl.
static var _stream: AudioStreamWAV


static func siren_stream() -> AudioStreamWAV:
	if _stream:
		return _stream
	var rate := 22050
	var seconds := 4.0
	var n := int(rate * seconds)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / rate
		var cycle := 0.5 - 0.5 * cos(TAU * t / seconds)  # 0 -> 1 -> 0 over the loop
		var f := lerpf(260.0, 760.0, cycle)
		phase += TAU * f / rate
		var s := sin(phase) * 0.6 + sin(phase * 2.0) * 0.18 + sin(phase * 3.0) * 0.08
		s *= 0.55 + 0.45 * cycle
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 26000.0))
	_stream = AudioStreamWAV.new()
	_stream.format = AudioStreamWAV.FORMAT_16_BITS
	_stream.mix_rate = rate
	_stream.data = data
	_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_stream.loop_end = n
	return _stream
