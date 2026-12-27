class_name Gofer
extends Node3D
## A small wheeled helper that ferries loose parts to the Chute, one at a time.
## It drives along the aisle in front of the bays so it doesn't cut through cars.
## It has no physics body: it never blocks the player or knocks parts around.

const BASE_SPEED := 2.2
const SPEED_PER_LEVEL := 0.3
const AISLE_Z := 1.2
const REACH := 0.45

enum State { IDLE, FETCH, DELIVER, CROSS, RETURN, TRANSMIT }

## The area this Gofer works: the Workshop or the Back Lot. It provides chute,
## gofer_drop_point() and is_inside_car_footprint(pos), and optionally owns_point(pos)
## (parts it may fetch) and gofer_route(from, dest) (its own aisle routing).
var workshop: Node3D
var home: Vector3
var state := State.IDLE
var target: Part
var cargo: Part
var _path: Array[Vector3] = []
var _wheels: Array[Node3D] = []
var _think := 0.0


func _ready() -> void:
	add_to_group(&"gofers")
	var yellow := Color(0.85, 0.65, 0.12)
	Greybox.box_mesh(self, Vector3(0, 0.22, 0), Vector3(0.5, 0.22, 0.62), yellow)
	Greybox.box_mesh(self, Vector3(0, 0.36, -0.05), Vector3(0.44, 0.06, 0.5), Color(0.2, 0.2, 0.2))  # cargo tray
	Greybox.box_mesh(self, Vector3(0, 0.3, -0.32), Vector3(0.3, 0.06, 0.02), Color(0.9, 0.95, 0.8), 2.0)  # "eye"
	for x in [-0.27, 0.27]:
		for z in [-0.2, 0.2]:
			var w := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.1
			cm.bottom_radius = 0.1
			cm.height = 0.06
			cm.radial_segments = 8
			w.mesh = cm
			w.material_override = Greybox.mat(Color(0.1, 0.1, 0.1))
			w.position = Vector3(x, 0.1, z)
			w.rotation.z = PI / 2
			add_child(w)
			_wheels.append(w)


func speed() -> float:
	return BASE_SPEED * (1.0 + SPEED_PER_LEVEL * GameState.level(&"gofer_speed")) * GameState.powerup_multiplier(&"overdrive")


func _physics_process(delta: float) -> void:
	# Gofers only work during a shift; between shifts they head home and wait.
	if not GameState.shift_active and state == State.IDLE:
		_drive(delta)
		return
	match state:
		State.IDLE:
			# Keep driving home between looks for work. (Before, it only moved one
			# frame every half second, so it looked stuck by the Chute.)
			_drive(delta)
			_think -= delta
			if _think <= 0.0:
				_think = 0.5
				_find_work()
		State.FETCH:
			if not _target_valid():
				_release_claim()
				_go_idle()
				return
			if _drive(delta):
				_pick_up()
		State.CROSS:
			if _drive(delta):
				global_position = _threshold()
				state = State.DELIVER
				_hub_path(workshop.workshop.gofer_drop_point())
		State.DELIVER:
			if _drive(delta):
				_tip_into_chute()
		State.RETURN:
			if _drive(delta):
				global_position = workshop.gofer_drop_point()
				_go_idle()


func _go_idle() -> void:
	state = State.IDLE
	_think = 0.2
	_set_path(home)


func _find_work() -> void:
	var best: Part = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group(&"loose_parts"):
		var p := n as Part
		if not can_fetch(p):
			continue
		var d := global_position.distance_squared_to(p.global_position)
		if d < best_d:
			best_d = d
			best = p
	if best:
		target = best
		best.set_meta(&"claimed_by", self)
		state = State.FETCH
		_set_path(best.global_position)
	elif _path.is_empty() and Vector2(global_position.x - home.x, global_position.z - home.z).length() > REACH:
		_set_path(home)


## True for a loose, settled, carryable part on the floor that nobody else is after.
func can_fetch(p: Part) -> bool:
	if p == null or not is_instance_valid(p) or p.attached or p.held or p.consumed or p.freeze:
		return false
	if p.def.weight == PartDef.Weight.HEAVY and not GameState.owns(&"forks"):
		return false
	var claim = p.get_meta(&"claimed_by") if p.has_meta(&"claimed_by") else null
	if claim != null and is_instance_valid(claim) and claim != self:
		return false
	# Settled: a thin part can jitter on the floor at a few tenths of a m/s and never sleep.
	if p.linear_velocity.length() > 0.5 or p.global_position.y > 0.8:
		return false
	if workshop != null and workshop.has_method(&"owns_point") and not workshop.owns_point(p.global_position):
		return false
	return workshop == null or not workshop.is_inside_car_footprint(p.global_position)


func _target_valid() -> bool:
	if target == null or not is_instance_valid(target) or target.held or target.consumed:
		return false
	if _path.is_empty():
		return true
	var a := target.global_position
	var b: Vector3 = _path.back()
	return Vector2(a.x - b.x, a.z - b.z).length() < 0.6


func _release_claim() -> void:
	if target and is_instance_valid(target) and target.has_meta(&"claimed_by") and target.get_meta(&"claimed_by") == self:
		target.remove_meta(&"claimed_by")
	target = null


## Plans a route via the aisle when either end is in among the bays.
func _set_path(dest: Vector3) -> void:
	_path.clear()
	var from := global_position
	dest.y = 0.0
	if workshop != null and workshop.has_method(&"gofer_route"):
		_path.assign(workshop.gofer_route(from, dest))
		return
	if from.z < AISLE_Z - 0.3 and absf(from.x - dest.x) > 0.5:
		_path.append(Vector3(from.x, 0, AISLE_Z))
	if dest.z < AISLE_Z - 0.3 and absf(from.x - dest.x) > 0.5:
		_path.append(Vector3(dest.x, 0, AISLE_Z))
	_path.append(dest)


## Moves along the path. Returns true on reaching the end.
func _drive(delta: float) -> bool:
	if _path.is_empty():
		return true
	var goal := _path[0]
	var to := goal - global_position
	to.y = 0.0
	var dist := to.length()
	var reach := REACH if _path.size() == 1 else 0.15
	if dist <= reach:
		_path.pop_front()
		return _path.is_empty()
	var step := minf(speed() * delta, dist)
	global_position += to / dist * step
	# Face the way we're going (front is -Z), turning smoothly.
	var yaw := atan2(-to.x, -to.z)
	rotation.y = lerp_angle(rotation.y, yaw, minf(delta * 10.0, 1.0))
	for w in _wheels:
		w.rotate_object_local(Vector3.UP, step / 0.1)
	return false


func _pick_up() -> void:
	var p := target
	target = null
	if p == null or not is_instance_valid(p) or p.held or p.consumed:
		_go_idle()
		return
	cargo = p
	p.held = true
	p.freeze = true
	p.collision_layer = 0
	p.collision_mask = 0
	p.reparent(self, true)
	var tw := p.create_tween().set_parallel(true)
	tw.tween_property(p, "position", Vector3(0, 0.45 + p.def.size.y * 0.3, -0.05), 0.25).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "quaternion", Quaternion.IDENTITY, 0.25)
	Sfx.play_3d(&"pickup", global_position, -10.0, 1.5)
	if GameState.owns(&"relay"):
		tw.chain().tween_callback(_relay)
		_path.clear()
		# Keep this bot reserved through the pickup animation.
		state = State.TRANSMIT
	else:
		state = State.DELIVER if workshop is Workshop else State.CROSS
		_set_path(workshop.gofer_drop_point())


func _relay() -> void:
	var p := cargo
	cargo = null
	_go_idle()
	if is_instance_valid(p) and not p.consumed:
		GameState.bump_stat(&"gofer_deliveries")
		workshop.chute.transmit(p)


func _threshold() -> Vector3:
	return Workshop.threshold(&"back_lot" if workshop is BackLot else workshop.area_id)


# From each branch doorway, follow the clear aisle south of the three lifts.
func _hub_path(dest: Vector3) -> void:
	_path.clear()
	_path.append(Vector3(global_position.x,0,1.25))
	_path.append(Vector3(dest.x,0,1.25))
	_path.append(dest)



func _tip_into_chute() -> void:
	var p := cargo
	cargo = null
	if workshop is Workshop:
		_go_idle()
	else:
		state = State.RETURN
		_hub_path(_threshold())
	if p == null or not is_instance_valid(p):
		return
	var chute: Chute = workshop.chute
	p.reparent(chute.get_parent(), true)
	p.held = false
	GameState.bump_stat(&"gofer_deliveries")
	Prop.event("first_gofer_delivery")
	var tw := p.create_tween()
	tw.tween_property(p, "global_position", chute.mouth.global_position + Vector3.UP * 0.4, 0.3).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(chute.consume.bind(p))


## Puts whatever it is carrying back on the floor (used when saving).
func carried_part() -> Part:
	return cargo
