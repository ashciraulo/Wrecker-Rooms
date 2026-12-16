class_name LineArm
extends Node3D
## A wrecker arm beside one station of the Assembly line. It reaches into whatever car is
## at its station and unbolts the next part it can get at, one bolt at a time, at a steady
## pace. Once the car is stripped it sends the shell on, so a station with an arm keeps
## the line moving on its own. Bought with the "line_arm" upgrade (one per level).
##
## Late in the game the arms are a little too human: they turn to watch the player
## (AssemblyHorror's "arms watch" scare sets watch_target).

## Seconds per bolt. Slower than the player with dual rattle guns, but it never stops.
const BOLT_TIME := 1.6
const SEND_DELAY := 2.5

var line: AssemblyLine
var station := 0
var watch_target: Node3D
var _bolt: Bolt
var _send_wait := 0.0
var _base: Node3D
var _upper: Node3D
var _head: Node3D
var _light: OmniLight3D


func _ready() -> void:
	add_to_group(&"line_arms")
	var yellow := Art.paint(Color(0.85, 0.62, 0.12), "painted_metal", 3.0)
	var dark := Art.surface("steel_dark")
	Art.cylinder(self, Vector3(0, 0.15, 0), 0.45, 0.3, dark, 12)
	_base = Node3D.new()
	_base.position = Vector3(0, 0.3, 0)
	add_child(_base)
	Art.cylinder(_base, Vector3(0, 0.35, 0), 0.25, 0.7, yellow, 10)
	_upper = Node3D.new()
	_upper.position = Vector3(0, 0.75, 0)
	_base.add_child(_upper)
	Art.box(_upper, Vector3(0, 0.6, 0.0), Vector3(0.22, 1.2, 0.22), yellow)
	_head = Node3D.new()
	_head.position = Vector3(0, 1.2, 0)
	_upper.add_child(_head)
	Art.box(_head, Vector3(0, 0, 0.45), Vector3(0.18, 0.18, 0.9), yellow)
	Art.box(_head, Vector3(0, 0, 0.95), Vector3(0.12, 0.12, 0.14), dark)  # the rattle gun on the end
	_light = OmniLight3D.new()
	_light.light_color = Color(0.9, 0.95, 0.8)
	_light.light_energy = 0.0
	_light.omni_range = 1.5
	_light.position = Vector3(0, 0, 1.05)
	_head.add_child(_light)
	# The arm stands on the near side and reaches over towards the belt (+Z).


func speed() -> float:
	return GameState.powerup_multiplier(&"overdrive")


func _physics_process(delta: float) -> void:
	if watch_target and is_instance_valid(watch_target):
		_aim_at(watch_target.global_position + Vector3.UP * 1.5, delta * 3.0)
		return
	if not GameState.shift_active or line == null:
		_light.light_energy = 0.0
		return
	var car: Car = line.cars[station] if station < line.cars.size() else null
	if car == null or not is_instance_valid(car) or car.is_crushed or line._moving > 0:
		_bolt = null
		_light.light_energy = 0.0
		return
	if car.is_stripped():
		_bolt = null
		_send_wait += delta
		if _send_wait >= SEND_DELAY:
			_send_wait = 0.0
			if car.def.id != &"speaker_box":
				car.crush()
		return
	_send_wait = 0.0
	if _bolt == null or not is_instance_valid(_bolt) or _bolt.removed or not _bolt.is_workable():
		_bolt = _next_bolt(car)
		if _bolt == null:
			return
	_aim_at(_bolt.global_position, delta * 4.0)
	_light.light_energy = 0.8
	if _bolt.work(delta * speed() / BOLT_TIME):
		Sfx.play_3d(&"bolt_pop", _bolt.global_position, -10.0, 1.1, 0.1)
		_bolt = null


## The nearest workable bolt on a part that can come off now (and can be carried).
func _next_bolt(car: Car) -> Bolt:
	var best: Bolt = null
	var best_d := INF
	for id in car.parts:
		var p: Part = car.parts[id]
		if not p.blocked_by().is_empty() or not p.can_carry():
			continue
		for b in p.remaining_bolts():
			if not b.is_workable():
				continue
			var d := b.global_position.distance_squared_to(global_position)
			if d < best_d:
				best_d = d
				best = b
	return best


func _aim_at(pos: Vector3, weight: float) -> void:
	var l := to_local(pos)
	var yaw := atan2(l.x, l.z)
	_base.rotation.y = lerp_angle(_base.rotation.y, yaw, clampf(weight, 0.0, 1.0))
	var flat := Vector2(l.x, l.z).length()
	var pitch := -atan2(l.y - 2.25, flat)
	_head.rotation.x = lerp_angle(_head.rotation.x, pitch, clampf(weight, 0.0, 1.0))
