class_name OvertimeFigure
extends Node3D
## The very tall employee who turns into the Gullet, one stage for each stage of the workshop's
## takeover. Early on they only watch and walk. Once the change is plain to see, they charge.
const Takeover := preload("res://scripts/world/takeover.gd")

signal caught
## Walked all the way to where walk_to() sent it.
signal arrived

const HEIGHT := 2.45
## The takeover stage from which it charges: by now nobody would take it for a person.
const CHARGE_STAGE := 4
## Its light: a colour from nowhere on earth. Everything that lights the Gullet uses this.
const GLOW := Color(0.86, 0.05, 1.0)
const WALK_SPEED := 1.15
## Seconds it will stand and wait, in all, for a player blocking its way.
const PATIENCE := 4.0
const CATCH_RADIUS := 0.95

## Metres per second: start, top speed, and seconds to reach the top.
var speed_range := Vector2(1.3, 3.9)
var ramp_time := 28.0
var target: Node3D
var hunting := false
var age := 0.0
## How far the change has gone (0 to 8). Set before it enters the tree to override the room's.
var stage := -1
var route: Array[Vector3] = []

var _step_dist := 0.0
var _waited := 0.0
var _body: Node3D
var rig: Skeleton3D
var _motion := 0.0
var _stride := 0.0
var _eye_light: OmniLight3D


func _ready() -> void:
	_body = Node3D.new()
	add_child(_body)
	if stage < 0:
		stage = Takeover.reached
	rig = preload("res://scripts/visual/figures.gd").overtime(_body, stage)
	_eye_light = OmniLight3D.new()
	_eye_light.position = Vector3(0, 2.25, -0.6)
	_eye_light.light_color = GLOW
	_eye_light.light_energy = 0.6 * change()
	_eye_light.omni_range = 2.6
	add_child(_eye_light)
	# Faces -Z like the player; look_at points it at its target.
	for m in _body.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Whether it runs at people yet.
func charges() -> bool:
	return stage >= CHARGE_STAGE


static func charging_begun() -> bool:
	return Takeover.reached >= CHARGE_STAGE


## The light that gives it away. Dull and ordinary round the person, magenta as the change shows.
static func glow() -> Color:
	return Color(0.9, 0.8, 0.66).lerp(GLOW, minf(Takeover.reached / float(CHARGE_STAGE), 1.0))


## 0 for the person, 1 for the Gullet.
func change() -> float:
	return stage / 8.0


func _pose(bone: String, angles: Vector3) -> void:
	var i := rig.find_bone(bone)
	var rest := rig.get_bone_rest(i).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(i, Quaternion.from_euler(angles)*rest)


func _process(delta: float) -> void:
	var time := GameState.play_time
	var breath := sin(time * (5.4 if hunting else 2.75))
	_motion = move_toward(_motion,0.,delta*3.)
	var swing := sin(_stride)*_motion
	# A person stands still. The sway comes with the change.
	var sway := lerpf(.15,1.,change())
	_pose("spine",Vector3((-.105+.05*breath)*sway,.12*swing,.04*sin(time*1.6)*sway))
	_pose("throat",Vector3((.09+.035*breath)*sway,-.11*swing+.105*sin(time*2.24)*sway,.09*sin(time*1.3)*sway))
	for side in ["L","R"]:
		var sign_x := -1. if side == "L" else 1.
		var step := sign_x*swing
		var bend := maxf(0.,cos(_stride)*sign_x)*_motion
		_pose("leg"+side,Vector3(.34*step+.17*bend,0,0))
		_pose("knee"+side,Vector3(-.49*bend,0,0))
		_pose("heel"+side,Vector3(-.34*step+.19*bend,0,0))
		_pose("arm"+side,Vector3(-.39*step,-.1*sign_x,sign_x*(.058+.035*breath)*sway))
		_pose("elbow"+side,Vector3(.08+.16*maxf(0.,-step),0,0))
		_pose("wrist"+side,Vector3((-.11+.09*sin(time*3.2+sign_x))*sway,.14*step,-sign_x*.15*sway))


func stride(step: float) -> void:
	_stride += step * 3.7
	_motion = 1.


func current_speed() -> float:
	return lerpf(speed_range.x, speed_range.y, clampf(age / ramp_time, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	if not route.is_empty():
		_walk(delta)
		return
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
	stride(step)
	_step_dist += step
	_body.position.y = absf(sin(_step_dist * 2.4)) * 0.05
	_body.rotation.z = sin(_step_dist * 2.4) * 0.05
	if _step_dist >= 1.3:
		_step_dist -= 1.3
		Sfx.play_3d(&"step", global_position, 6.0, 0.55, 0.05)
		if randf() < 0.3 * change():
			Sfx.play_3d(&"chute_swallow", global_position + Vector3.UP * 1.2, -4.0, 0.5, 0.1)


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


## Walks calmly along these floor points, then turns to face `target` and says it arrived.
func walk_to(points: Array[Vector3], watch: Node3D) -> void:
	route = points.duplicate()
	target = watch


func _walk(delta: float) -> void:
	# Polite enough to wait a moment for someone in the way.
	if is_instance_valid(target) and _waited < PATIENCE:
		var gap := target.global_position - global_position
		gap.y = 0.0
		if gap.length() < 1.0 and gap.dot(route[0] - global_position) > 0.0:
			_waited += delta
			return
	var to := route[0] - global_position
	to.y = 0.0
	var step := minf(WALK_SPEED * delta, to.length())
	if to.length() > 0.01:
		_face(global_position + to)
		global_position += to.normalized() * step
	stride(step)
	_step_dist += step
	if _step_dist >= 0.8:
		_step_dist -= 0.8
		Sfx.play_3d(&"step", global_position, 2.0, 0.8, 0.05)
	if to.length() <= step + 0.01:
		route.pop_front()
		if route.is_empty():
			if is_instance_valid(target):
				_face(target.global_position)
			arrived.emit()


## Gone between one frame and the next.
func vanish() -> void:
	hunting = false
	visible = false
	queue_free()
