class_name OvertimeFigure
extends Node3D
## "The Overtime": what comes onto the floor when you stay past the bell. Too tall, too thin,
## in work overalls and a hi-vis vest that catches what little light there is, with a blank
## time card where its face should be. It walks through cars and benches as if they
## weren't there, and it gets faster the longer you stay.
##
## It never runs the first few seconds, so the player always sees it coming.

signal caught

const HEIGHT := 2.3
const CATCH_RADIUS := 0.95

## Metres per second: start, top speed, and seconds to reach the top.
var speed_range := Vector2(1.3, 3.9)
var ramp_time := 28.0
var target: Node3D
var hunting := false
var age := 0.0

var _step_dist := 0.0
var _body: Node3D
var _eye_light: OmniLight3D


func _ready() -> void:
	_body = Node3D.new()
	add_child(_body)
	var overalls := Greybox.mat(Color(0.05, 0.055, 0.06), 0.0, true)
	var vest := Greybox.mat(Color(0.32, 0.36, 0.06), 0.04, false)
	var skin := Greybox.mat(Color(0.28, 0.25, 0.22), 0.0, true)
	var card := Greybox.mat(Color(0.5, 0.48, 0.42), 0.0, false)
	# Legs, long and close together.
	for x in [-0.1, 0.1]:
		Art.box(_body, Vector3(x, 0.55, 0), Vector3(0.13, 1.1, 0.15), overalls)
		Art.box(_body, Vector3(x, 0.04, -0.05), Vector3(0.14, 0.08, 0.26), Greybox.mat(Color(0.03, 0.03, 0.03)))
	# Torso and the vest over it, with two reflective strips.
	Art.box(_body, Vector3(0, 1.45, 0), Vector3(0.42, 0.75, 0.22), overalls)
	Art.box(_body, Vector3(0, 1.48, -0.005), Vector3(0.44, 0.6, 0.235), vest)
	for y in [1.32, 1.6]:
		Art.box(_body, Vector3(0, y, -0.125), Vector3(0.45, 0.04, 0.01), Greybox.mat(Color(0.6, 0.6, 0.55), 0.15, false))
	# Arms that hang past the knees.
	for x in [-0.27, 0.27]:
		Art.box(_body, Vector3(x, 1.12, 0), Vector3(0.1, 1.05, 0.12), overalls)
		Art.box(_body, Vector3(x, 0.52, 0), Vector3(0.09, 0.2, 0.1), skin)
	# Neck and a head that is a blank time card, punched where the eyes should be.
	Art.box(_body, Vector3(0, 1.9, 0), Vector3(0.09, 0.14, 0.09), skin)
	Art.box(_body, Vector3(0, 2.1, 0), Vector3(0.26, 0.34, 0.03), card)
	for x in [-0.055, 0.055]:
		Art.box(_body, Vector3(x, 2.14, -0.02), Vector3(0.035, 0.025, 0.01), Greybox.mat(Color(1.0, 0.25, 0.12), 3.0, false))
	for i in 5:
		Art.box(_body, Vector3(-0.08 + i * 0.04, 2.0, -0.017), Vector3(0.02, 0.01, 0.005), Greybox.mat(Color(0.2, 0.18, 0.15), 0.0, false))
	_eye_light = OmniLight3D.new()
	_eye_light.position = Vector3(0, 2.1, -0.6)
	_eye_light.light_color = Color(1.0, 0.3, 0.15)
	_eye_light.light_energy = 0.08
	_eye_light.omni_range = 2.2
	add_child(_eye_light)
	# Faces -Z like the player; look_at points it at its target.
	for m in _body.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func current_speed() -> float:
	return lerpf(speed_range.x, speed_range.y, clampf(age / ramp_time, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	if not hunting or target == null or not is_instance_valid(target):
		return
	age += delta
	var to := target.global_position - global_position
	to.y = 0.0
	var d := to.length()
	if d <= CATCH_RADIUS:
		hunting = false
		caught.emit()
		return
	var step := minf(current_speed() * delta, d)
	global_position += to / d * step
	_face(target.global_position)
	# A slight lurch as it walks.
	_step_dist += step
	_body.position.y = absf(sin(_step_dist * 2.4)) * 0.05
	_body.rotation.z = sin(_step_dist * 2.4) * 0.05
	if _step_dist >= 1.3:
		_step_dist -= 1.3
		Sfx.play_3d(&"step", global_position, 6.0, 0.55, 0.05)
		if randf() < 0.3:
			Sfx.play_3d(&"ratchet_click", global_position + Vector3.UP * 1.2, -4.0, 0.5, 0.1)


func _face(p: Vector3) -> void:
	var flat := Vector3(p.x, global_position.y, p.z)
	if flat.distance_to(global_position) > 0.01:
		look_at(flat, Vector3.UP)


## Tilts the whole body sideways from the feet, so the head comes out round a corner.
## Positive leans towards the figure's own left (local -X).
func set_lean(angle: float) -> void:
	if _body:
		_body.rotation.z = angle


func get_lean() -> float:
	return _body.rotation.z if _body else 0.0


## Turns to face a point (on the floor plane).
func face(p: Vector3) -> void:
	_face(p)


## Turns up at a spot, facing the target.
func appear(at: Vector3, face: Vector3) -> void:
	global_position = Vector3(at.x, 0.0, at.z)
	_face(face)
	visible = true


func start_hunt(t: Node3D) -> void:
	target = t
	age = 0.0
	hunting = true


## Gone between one frame and the next.
func vanish() -> void:
	hunting = false
	visible = false
	queue_free()
