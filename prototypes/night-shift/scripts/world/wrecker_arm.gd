class_name WreckerArm
extends Node3D
## Automation: a fixed robot arm beside a bay that unbolts the car by itself, slowly, one
## bolt at a time, then sends the stripped shell to the crusher. Parts it frees land beside
## the car like the player's do, for Gofers (or the player) to carry. Works only on the
## clock. Built by WreckArea.sync_arms() from the area's `arm_upgrade` level; its speed comes
## from the global "arm_speed" upgrade.

## Seconds per bolt at arm_speed 0.
const BOLT_TIME := 7.0
const SPEED_PER_LEVEL := 0.5
## Pause after the last part comes off before the shell goes.
const CRUSH_DELAY := 2.0

var area: Node3D
var bay := 0
var _target: Bolt
var _crush_t := 0.0
var _base: Node3D
var _boom: Node3D
var _head: Node3D
var _light: MeshInstance3D
var _busy_mat: Material
var _idle_mat: Material
var _tick := 0.0


func _ready() -> void:
	add_to_group(&"wrecker_arms")
	var orange := Art.paint(Color(0.88, 0.45, 0.1), "painted_metal", 2.0)
	var dark := Art.surface("steel_dark")
	Art.solid(self, Vector3(0, 0.25, 0), Vector3(0.7, 0.5, 0.7), dark)
	_base = Node3D.new()
	_base.position = Vector3(0, 0.5, 0)
	add_child(_base)
	Art.cylinder(_base, Vector3(0, 0.25, 0), 0.22, 0.5, orange, 10)
	Art.box(_base, Vector3(0, 0.55, 0), Vector3(0.36, 0.2, 0.36), dark)
	_boom = Node3D.new()
	_boom.position = Vector3(0, 0.6, 0)
	_base.add_child(_boom)
	var seg := Art.box(_boom, Vector3(0, 0, -0.7), Vector3(0.16, 0.16, 1.4), orange)
	seg.name = "Boom"
	_head = Node3D.new()
	_head.position = Vector3(0, 0, -1.45)
	_boom.add_child(_head)
	Art.box(_head, Vector3.ZERO, Vector3(0.2, 0.2, 0.2), dark)
	Art.cylinder(_head, Vector3(0, 0, -0.16), 0.04, 0.16, Art.surface("steel"), 8, Vector3(PI / 2, 0, 0))
	_idle_mat = Greybox.mat(Color(0.2, 0.6, 0.25), 1.5, false)
	_busy_mat = Greybox.mat(Color(1.0, 0.6, 0.1), 2.5, false)
	_light = Art.box(_base, Vector3(0, 0.7, 0), Vector3(0.08, 0.08, 0.08), _idle_mat)


static func bolt_time() -> float:
	return BOLT_TIME / (1.0 + SPEED_PER_LEVEL * GameState.level(&"arm_speed"))


func car() -> Car:
	var c = area.cars[bay] if bay < area.cars.size() else null
	if c == null or not is_instance_valid(c) or c.is_crushed or not c.visible:
		return null
	return c


func _physics_process(delta: float) -> void:
	var c := car()
	if not GameState.shift_active or c == null or not _settled(c):
		_set_busy(false)
		_target = null
		return
	if c.parts.is_empty():
		_crush_t += delta
		_aim_at(c.global_position + Vector3.UP * 1.2, delta)
		if _crush_t >= CRUSH_DELAY:
			_crush_t = 0.0
			c.crush()
		return
	_crush_t = 0.0
	if _target == null or not is_instance_valid(_target) or not _target.is_workable():
		_target = next_bolt(c)
	if _target == null:
		_set_busy(false)
		return
	_set_busy(true)
	_aim_at(_target.global_position, delta)
	var amount := delta / bolt_time() / work_factor(_target)
	_tick += delta
	if _tick > 0.12:
		_tick = 0.0
		Sfx.play_3d(&"ratchet_click", _target.global_position, -16.0, 1.3, 0.1)
	if _target.work(amount):
		GameState.bump_stat(&"arm_bolts")
		_target = null


## How much slower a bolt is for the arm (rusted bolts take longer). Areas can change it.
func work_factor(b: Bolt) -> float:
	return b.work_factor() if b.has_method(&"work_factor") else 1.0


## Cars arriving (rising, dropping) are left alone until they're in place.
func _settled(c: Car) -> bool:
	var b: Dictionary = area.bays[bay]
	return c.position.distance_to(b.pos) < 0.05


## The workable bolt to do next: light parts first, the engine last.
func next_bolt(c: Car) -> Bolt:
	var best: Bolt = null
	var best_rank := 1e9
	for id in c.parts:
		var p: Part = c.parts[id]
		if not p.attached:
			continue
		for b in p.remaining_bolts():
			if not b.is_workable():
				continue
			var rank := float(p.def.weight) * 100.0 + b.global_position.distance_to(global_position)
			if rank < best_rank:
				best_rank = rank
				best = b
	return best


func _aim_at(world_pos: Vector3, delta: float) -> void:
	var l := to_local(world_pos)
	var yaw := atan2(-l.x, -l.z)
	_base.rotation.y = lerp_angle(_base.rotation.y, yaw, minf(delta * 4.0, 1.0))
	var flat := Vector2(l.x, l.z).length()
	var pitch := atan2(l.y - 1.1, flat)
	_boom.rotation.x = lerp_angle(_boom.rotation.x, pitch, minf(delta * 4.0, 1.0))
	var reach := clampf(Vector2(flat, l.y - 1.1).length() - 0.2, 0.6, 4.5)
	_boom.scale.z = lerpf(_boom.scale.z, reach / 1.45, minf(delta * 4.0, 1.0))
	_head.scale.z = 1.0 / _boom.scale.z


func _set_busy(on: bool) -> void:
	_light.material_override = _busy_mat if on else _idle_mat
