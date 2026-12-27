class_name UndercroftTorch
extends Node
## The player's torch in the Undercroft, and its battery.
##
## The torch switches itself on whenever the player stands somewhere unlit in the car park
## and drains while it is on (only during a shift: between shifts nothing is at stake). It
## charges at the charging points on lit pillars. Charging time is "break time" on Prop's
## payslip (see Undercroft._on_clocked_out).
##
## Under 10% the beam flickers and the gauge beeps. At 0% in the dark the beam dies and
## `died_in_dark` fires: TorchRule gives a short grace to reach light before the dark takes
## you. Reaching light in time fires `rescued`.
##
## `area` is anything with is_dark_point(pos), charger_near(pos) and owns_point(pos).

signal died_in_dark
signal rescued
signal low_battery
signal charging_changed(on: bool)

const BASE_CAPACITY := 70.0  # seconds of light
const PER_LEVEL := 35.0      # each "Torch battery" level
const CHARGE_RATE := 14.0    # seconds of light per second at a charger
const LOW := 0.1
const BEAM_ENERGY := 2.6

var area: Node
var player: Node3D
## Seconds of light left.
var battery := BASE_CAPACITY
var is_on := false
var is_dead := false
var charging := false
## Seconds spent at a charger this shift (Prop docks it as a break).
var break_time := 0.0
## For tests: when set, used instead of asking the area where the player is.
var force_dark: Variant = null

var beam: SpotLight3D
var spill: OmniLight3D
var gauge: TorchGauge
var _flicker := 0.0
var _beep := 0.0
var _warned_low := false


func _ready() -> void:
	name = "Torch"
	GameState.shift_started.connect(func(_d):
		break_time = 0.0
		battery = capacity()
		is_dead = false)
	GameState.item_bought.connect(func(id):
		if id == &"torch_battery":
			battery = capacity())
	gauge = TorchGauge.new()
	gauge.torch = self
	add_child(gauge)


## Hooks the torch onto the player's camera. Call once the player exists.
func attach(p_player: Node3D) -> void:
	player = p_player
	var cam: Node3D = player.camera if "camera" in player and player.camera else player
	beam = SpotLight3D.new()
	beam.name = "TorchBeam"
	beam.light_color = Color(1.0, 0.95, 0.82)
	beam.light_energy = BEAM_ENERGY
	beam.spot_range = 18.0
	beam.spot_angle = 24.0
	beam.spot_angle_attenuation = 1.6
	beam.spot_attenuation = 0.9
	beam.shadow_enabled = false
	beam.position = Vector3(0.18, -0.12, 0.0)
	beam.visible = false
	cam.add_child(beam)
	# A faint glow round the player so the floor at your feet never goes pitch black.
	spill = OmniLight3D.new()
	spill.name = "TorchSpill"
	spill.light_color = Color(1.0, 0.9, 0.75)
	spill.light_energy = 0.35
	spill.omni_range = 3.2
	spill.visible = false
	cam.add_child(spill)


func capacity() -> float:
	return BASE_CAPACITY + PER_LEVEL * GameState.level(&"torch_battery")


func fraction() -> float:
	return clampf(battery / capacity(), 0.0, 1.0)


func in_area() -> bool:
	return player != null and area != null and area.owns_point(player.global_position)


func in_dark() -> bool:
	if force_dark != null:
		return bool(force_dark)
	return in_area() and area.is_dark_point(player.global_position)


func _process(delta: float) -> void:
	if player == null:
		return
	var dark := in_dark()
	var at_charger: bool = in_area() and not dark and area.charger_near(player.global_position)
	if at_charger != charging:
		charging = at_charger
		charging_changed.emit(charging)
		if charging:
			Sfx.play_3d(&"terminal_beep", player.global_position, -10.0, 0.7, 0.0)
	if charging:
		var before := battery
		battery = minf(battery + CHARGE_RATE * delta, capacity())
		if GameState.shift_active and battery > before:
			break_time += delta
		if battery >= capacity() and before < capacity():
			Sfx.play_3d(&"terminal_beep", player.global_position, -8.0, 1.3, 0.0)
	tick(delta, dark)


## Drains and flickers. Split out so tests can step it with a chosen light state.
func tick(delta: float, dark: bool) -> void:
	if is_dead:
		if not dark:
			is_dead = false
			rescued.emit()
		_show(false)
		return
	is_on = dark
	if dark and GameState.shift_active:
		battery = maxf(battery - delta, 0.0)
		if fraction() <= LOW and not _warned_low:
			_warned_low = true
			low_battery.emit()
		if battery <= 0.0:
			is_dead = true
			is_on = false
			_show(false)
			Sfx.play_3d(&"clunk", player.global_position, -6.0, 1.8, 0.0)
			died_in_dark.emit()
			return
	if fraction() > LOW + 0.05:
		_warned_low = false
	_show(is_on)
	if is_on and fraction() <= LOW:
		# Flicker harder the closer it gets to empty, and beep.
		_flicker -= delta
		if _flicker <= 0.0:
			var f := fraction() / LOW
			_flicker = randf_range(0.04, 0.12 + 0.5 * f)
			beam.light_energy = BEAM_ENERGY * (randf_range(0.05, 0.4) if randf() < 0.55 - 0.3 * f else 1.0)
		_beep -= delta
		if _beep <= 0.0:
			_beep = lerpf(0.5, 1.6, fraction() / LOW)
			Sfx.play_2d(&"terminal_beep", -14.0, 1.6)
	elif beam:
		beam.light_energy = BEAM_ENERGY


## Refills the battery (tests, and leaving the area between shifts).
func refill() -> void:
	battery = capacity()
	is_dead = false


func _show(on: bool) -> void:
	if beam:
		beam.visible = on
		spill.visible = on


## The battery gauge, bottom left, shown only while the player is in the Undercroft.
class TorchGauge extends CanvasLayer:
	const SEGMENTS := 10
	var torch: UndercroftTorch
	var box: Control
	var segs: Array[ColorRect] = []
	var label: Label
	var _t := 0.0

	func _ready() -> void:
		layer = 2
		box = Control.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.anchor_top = 1.0
		box.anchor_bottom = 1.0
		box.offset_left = 14
		box.offset_top = -70
		box.offset_right = 170
		box.offset_bottom = -44
		add_child(box)
		label = Label.new()
		label.text = "TORCH"
		label.add_theme_font_size_override("font_size", 11)
		label.add_theme_color_override("font_color", Color(0.95, 0.7, 0.3))
		label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		label.position = Vector2(0, -16)
		box.add_child(label)
		var frame := ColorRect.new()
		frame.color = Color(0.05, 0.04, 0.03, 0.8)
		frame.size = Vector2(4 + SEGMENTS * 12, 16)
		box.add_child(frame)
		for i in SEGMENTS:
			var s := ColorRect.new()
			s.position = Vector2(3 + i * 12, 3)
			s.size = Vector2(10, 10)
			box.add_child(s)
			segs.append(s)
		var nub := ColorRect.new()
		nub.color = frame.color
		nub.position = Vector2(4 + SEGMENTS * 12, 4)
		nub.size = Vector2(4, 8)
		box.add_child(nub)
		box.visible = false

	func _process(delta: float) -> void:
		_t += delta
		box.visible = torch.in_area()
		if not box.visible:
			return
		var f := torch.fraction()
		var lit := ceili(f * SEGMENTS - 0.001)
		var low := f <= UndercroftTorch.LOW
		var blink := low and fmod(_t, 0.5) < 0.25
		for i in SEGMENTS:
			var c := Color(0.95, 0.62, 0.18) if f > 0.3 else (Color(0.9, 0.2, 0.1) if f > 0.0 else Color(0.2, 0.05, 0.03))
			segs[i].color = c if i < lit and not blink else Color(0.16, 0.13, 0.1)
		if torch.charging:
			label.text = "TORCH  CHARGING" if f < 1.0 else "TORCH  FULL"
		elif torch.is_dead:
			label.text = "TORCH  DEAD"
		elif low:
			label.text = "TORCH  LOW"
		else:
			label.text = "TORCH  ON" if torch.is_on else "TORCH"
