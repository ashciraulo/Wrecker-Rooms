class_name LineRule
extends AreaRule
## The Assembly's rule: keep the line moving.
##
## A few times a shift Prop puts a rush order on the line. The backlog meter starts to
## fill as cars stack up in the fog behind the entry. Every car that leaves the line
## (stripped and crushed, or sent on as it is with the SEND lever) knocks the meter back;
## ship enough of them and the rush is over. Past the red mark a klaxon sounds. If the meter
## fills, the shift ends: the line takes you instead.
##
## The meter only fills while the player is in the Assembly, so a rush can't be lost from
## another area. The SEND lever means it can always be won, at the cost of a car's parts.

signal backlog_changed(value: float)

## Seconds for an empty meter to fill if nothing ships: about one car stripped by hand.
const FILL_TIME := 120.0
const FIRST_FILL_TIME := 150.0
## The klaxon starts here.
const RED_MARK := 0.75
## Each car that leaves the line during a rush takes this much off the meter.
const SHIP_DRAIN := 0.45
## Time in the Assembly before a rush can start.
const SETTLE_TIME := 20.0

## The Assembly area. Duck-typed so tests can pass a stand-in: signal car_shipped,
## is_player_inside() -> bool, set_rush(on: bool), and for the failure, crusher_point() -> Vector3.
var line: Node
var player: Node3D
var backlog := 0.0
var fill_time := FILL_TIME
## Cars to ship to end this rush, and how many have gone so far.
var needed := 1
var shipped := 0
var klaxon_on := false

var _inside_time := 0.0
var _klaxon: AudioStreamPlayer
var _klaxon_pulse := 0.0
var _meter: CanvasLayer
var _meter_bar: ColorRect
var _meter_fill: ColorRect
var _meter_label: Label


func _init() -> void:
	name = "LineRule"
	reason_id = &"line"
	fail_text = "The line stopped. It found something else to put on it."
	first_day = 1
	min_delay = 50.0
	end_margin = 45.0


func setup(p_line: Node, p_player: Node3D) -> void:
	line = p_line
	player = p_player
	if line.has_signal(&"car_shipped"):
		line.car_shipped.connect(_on_car_shipped)
	_klaxon = AudioStreamPlayer.new()
	_klaxon.name = "Klaxon"
	_klaxon.stream = klaxon_stream()
	_klaxon.bus = &"SFX"
	_klaxon.volume_db = -4.0
	add_child(_klaxon)
	_build_meter()


## One rush a shift at first, two from the third day in the Assembly on.
func _count_for_day(_day: int) -> int:
	var days_here := int(GameState.get_stat(&"line_days"))
	return 2 if days_here >= 3 else 1


func _in_line() -> bool:
	return line != null and line.is_player_inside()


func _can_trigger() -> bool:
	return _in_line() and _inside_time >= SETTLE_TIME


func _trigger() -> void:
	var first: bool = not GameState.flags.get("line_rule.seen", false)
	GameState.flags["line_rule.seen"] = true
	fill_time = FIRST_FILL_TIME if first else FILL_TIME
	needed = 1 if first or GameState.get_stat(&"line_days") < 2 else 2
	shipped = 0
	backlog = 0.0
	klaxon_on = false
	line.set_rush(true)
	Sfx.play_2d(&"pa_on", -2.0, 0.8, &"SFX")
	if director and director.failure_screen:
		director.failure_screen.caption("RUSH ORDER. Ship %d %s." % [needed, "car" if needed == 1 else "cars"], 4.0)
	warn()
	_meter.visible = true
	_refresh_meter()
	if first:
		Prop.event("line_rule_intro")
	elif not Prop.is_speaking():
		Prop.event_random("line_rush")


func _process(delta: float) -> void:
	_inside_time = _inside_time + delta if _in_line() else 0.0
	super(delta)
	if not active:
		return
	if not _in_line():
		return  # the line waits for you; nothing fills while you're in another area
	set_backlog(backlog + delta / fill_time)
	if backlog >= RED_MARK and not klaxon_on:
		klaxon_on = true
		_klaxon_pulse = 0.0
		if director and director.failure_screen:
			director.failure_screen.caption("The backlog is past the red mark.", 3.0)
		if not Prop.is_speaking():
			Prop.event_random("line_red")
	if klaxon_on:
		_klaxon_pulse -= delta
		if _klaxon_pulse <= 0.0:
			_klaxon_pulse = 1.1
			_klaxon.pitch_scale = lerpf(0.95, 1.2, inverse_lerp(RED_MARK, 1.0, backlog))
			_klaxon.play()
	Sfx.tension = maxf(Sfx.tension, clampf(backlog * 0.95, 0.0, 0.95))
	if backlog >= 1.0:
		_fail()


func set_backlog(v: float) -> void:
	backlog = clampf(v, 0.0, 1.0)
	backlog_changed.emit(backlog)
	_refresh_meter()


func _on_car_shipped(_car: Node = null) -> void:
	if not active:
		return
	shipped += 1
	set_backlog(backlog - SHIP_DRAIN)
	if backlog < RED_MARK:
		klaxon_on = false
	if shipped >= needed:
		_finish()


func _finish() -> void:
	klaxon_on = false
	line.set_rush(false)
	Sfx.tension = 0.0
	var tw := create_tween()
	tw.tween_method(set_backlog, backlog, 0.0, 1.5)
	tw.tween_callback(func(): if not active: _meter.visible = false)
	resolve()
	if not Prop.is_speaking():
		Prop.event_random("line_clear")


## The line takes the player: onto the belt, towards the crusher, then the shift ends.
func _fail() -> void:
	if not active:
		return
	active = false
	klaxon_on = false
	_klaxon.stop()
	broken.emit()
	var p := player
	if p and "input_enabled" in p:
		p.input_enabled = false
	if p:
		p.set_physics_process(false)
		if p.has_method(&"add_shake"):
			p.add_shake(0.8)
		Sfx.play_3d(&"clang", p.global_position + Vector3.UP, 6.0, 0.6, 0.0)
		var to: Vector3 = line.crusher_point() if line.has_method(&"crusher_point") else p.global_position
		var tw := p.create_tween()
		tw.tween_property(p, "global_position", p.global_position.lerp(to, 0.4) + Vector3.UP * 0.4, 0.8).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		tw.tween_property(p, "global_position", to, 1.6)
		Sfx.play_3d(&"crush", to, 4.0, 0.7, 0.0)
		await tw.finished
	if director:
		director.end_threat(name)
		director.fail(reason_id, fail_text)


func _cancel() -> void:
	super()
	klaxon_on = false
	if _klaxon:
		_klaxon.stop()
	if line:
		line.set_rush(false)
	backlog = 0.0
	if _meter:
		_meter.visible = false


# --- Meter on screen ---------------------------------------------------------------------
# The line has its own gauge in the world; this strip at the top of the screen makes sure the
# player can read it from anywhere on the floor while a rush is on.

func _build_meter() -> void:
	_meter = CanvasLayer.new()
	_meter.name = "BacklogMeter"
	_meter.layer = 3
	_meter.visible = false
	add_child(_meter)
	var box := Control.new()
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.offset_left = -130
	box.offset_right = 130
	box.offset_top = 34
	box.offset_bottom = 66
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter.add_child(box)
	_meter_label = Label.new()
	_meter_label.add_theme_font_size_override("font_size", 10)
	_meter_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	_meter_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_meter_label.add_theme_constant_override("outline_size", 3)
	_meter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_meter_label.size = Vector2(260, 14)
	box.add_child(_meter_label)
	_meter_bar = ColorRect.new()
	_meter_bar.color = Color(0.08, 0.08, 0.08, 0.85)
	_meter_bar.position = Vector2(0, 16)
	_meter_bar.size = Vector2(260, 12)
	box.add_child(_meter_bar)
	_meter_fill = ColorRect.new()
	_meter_fill.position = Vector2(2, 2)
	_meter_fill.size = Vector2(0, 8)
	_meter_bar.add_child(_meter_fill)
	var mark := ColorRect.new()
	mark.color = Color(0.9, 0.1, 0.08)
	mark.position = Vector2(2 + 256 * RED_MARK - 1, -2)
	mark.size = Vector2(2, 16)
	_meter_bar.add_child(mark)


func _refresh_meter() -> void:
	if _meter_fill == null:
		return
	_meter_fill.size.x = 256.0 * backlog
	_meter_fill.color = Color(0.9, 0.15, 0.08) if backlog >= RED_MARK else Color(0.95, 0.65, 0.15)
	_meter_label.text = "BACKLOG  -  ship %d more" % maxi(needed - shipped, 0) if active else "BACKLOG"


# --- Sound -------------------------------------------------------------------------------

static var _klaxon_cache: AudioStreamWAV


## A two-tone factory klaxon, made in code like the other horror sounds.
static func klaxon_stream() -> AudioStreamWAV:
	if _klaxon_cache:
		return _klaxon_cache
	var rate := 22050
	var n := int(rate * 0.9)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / rate
		var f := 330.0 if t < 0.45 else 262.0
		phase += TAU * f / rate
		var env := minf(t / 0.01, 1.0) * clampf((0.9 - t) / 0.05, 0.0, 1.0)
		var s := tanh(3.0 * sin(phase)) * 0.5 + tanh(3.0 * sin(phase * 2.01)) * 0.15
		data.encode_s16(i * 2, int(clampf(s * env * 0.8, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	_klaxon_cache = w
	return w
