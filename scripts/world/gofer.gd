class_name Gofer
extends Node3D
## A small wheeled helper that ferries loose parts to the Workshop's Chute, one at a time.
## Each unit has one assignment between refits.
## It has no physics body: it never blocks the player or knocks parts around.

const BASE_SPEED := 2.2
const SPEED_PER_LEVEL := 0.3
const AISLE_Z := 1.2
const REACH := 0.45

enum State { IDLE, FETCH, DELIVER, STRIP }


## The Workshop (owns the Chute and the route planner).
var workshop: Node3D
## Where it waits between shifts (in the Workshop).
var home: Vector3
var role := ""
var _index := 0
var _car: Car
var _bolt: Bolt
var _dock := Vector3.ZERO
var _start_pos := Vector3.ZERO
var _rig: Node3D
var _boom: MeshInstance3D
var _tick := 0.0
var _empty_time := 0.0
var state := State.IDLE
var target: Part
var cargo: Part
## Waypoints: {"pos": Vector3, "warp": bool, "door": AreaDoor} (see GoferNet).
var _path: Array = []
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


func configure(index: int, assignment: String) -> void:
	_index = index
	if role == assignment:
		return
	if state == State.STRIP:
		_leave_car()
	if state == State.FETCH:
		_release_claim()
		_go_idle()
	role = assignment
	if _rig:
		_rig.hide()
		_rig.queue_free()
	_rig = Node3D.new()
	add_child(_rig)
	var color: Color = {"Courier": Color("e9bd54"), "Heavy": Color("a4ce75"), "Wreck": Color("ff7640")}[role]
	Greybox.label(_rig, "%02d  %s" % [index + 1, role.to_upper()], Vector3(0,.32,.315),.002,color,25).rotation.y = 0
	Art.box(_rig,Vector3(0,.405,.23),Vector3(.46,.055,.09),Greybox.mat(color,1.1))
	if role == "Heavy":
		for x in [-.2,.2]:
			Art.box(_rig,Vector3(x,.37,-.31),Vector3(.09,.065,.6),Art.surface("steel"))
	elif role == "Wreck":
		Art.cylinder(_rig,Vector3(0,.64,0),.095,.57,Art.surface("steel"),10)
		_boom = Art.box(_rig,Vector3(0,.9,0),Vector3(.09,.09,1),Greybox.mat(color))
		_boom.hide()


func speed() -> float:
	return BASE_SPEED * (1.0 + SPEED_PER_LEVEL * GameState.level(&"gofer_speed")) * GameState.powerup_multiplier(&"overdrive")


func _physics_process(delta: float) -> void:
	# Park on the working floor while waiting for the next vehicle.
	if not GameState.shift_active and state == State.IDLE:
		_drive(delta)
		return
	match state:
		State.STRIP:
			_strip(delta)
		State.IDLE:
			# Continue to the staging point while looking for work.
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
		State.DELIVER:
			if _drive(delta):
				_tip_into_chute()


func _go_idle() -> void:
	state = State.IDLE
	_think = 0.2
	_path.clear()
	_wait_on_site()


func _latest() -> StringName:
	return &"workshop"


func _wait_on_site() -> void:
	if not _path.is_empty() or (role == "Wreck" and GameState.shift_active):
		return
	if global_position.distance_to(home) > REACH:
		_set_path(home)


func _find_work() -> void:
	if role == "Wreck":
		_find_car()
		if state == State.IDLE:
			_wait_on_site()
		return
	var priority: StringName = _latest()
	var best: Part = null
	var best_cost := INF
	var here: StringName = _area_of(global_position)
	for n in get_tree().get_nodes_in_group(&"loose_parts"):
		var p := n as Part
		if not can_fetch(p):
			continue
		var there: StringName = _area_of(p.global_position)
		var cost := global_position.distance_to(p.global_position)
		if there != priority:
			continue
		if there != here:
			cost += 60.0  # then whatever's closest to hand
		if p.def.weight == PartDef.Weight.HEAVY:
			cost -= 2200.0
		if cost < best_cost:
			best_cost = cost
			best = p
	if best:
		target = best
		best.set_meta(&"claimed_by", self)
		state = State.FETCH
		_set_path(best.global_position)
	else:
		_wait_on_site()


func _area_of(pos: Vector3) -> StringName:
	if workshop != null and workshop.has_method(&"area_at"):
		return workshop.area_at(pos)
	return &"workshop"


## True for a loose, settled, carryable part on the floor that nobody else is after.
func can_fetch(p: Part) -> bool:
	if p == null or not is_instance_valid(p) or p.attached or p.held or p.consumed or p.freeze:
		return false
	if role == "Wreck" or (p.def.weight == PartDef.Weight.HEAVY and role != "Heavy"):
		return false
	var claim = p.get_meta(&"claimed_by") if p.has_meta(&"claimed_by") else null
	if claim != null and is_instance_valid(claim) and claim != self:
		return false
	# Settled: a thin part can jitter on the floor at a few tenths of a m/s and never sleep.
	if p.linear_velocity.length() > 0.5 or p.global_position.y > 0.8:
		return false
	if workshop != null and "gofer_net" in workshop and workshop.gofer_net != null:
		return workshop.gofer_net.reachable(p.global_position)
	return workshop == null or not workshop.is_inside_car_footprint(p.global_position)


func _target_valid() -> bool:
	if target == null or not is_instance_valid(target) or target.held or target.consumed:
		return false
	if _area_of(target.global_position) != _latest():
		return false
	if _path.is_empty():
		return true
	var a := target.global_position
	var b: Vector3 = _path.back().pos
	return Vector2(a.x - b.x, a.z - b.z).length() < 0.6


func _release_claim() -> void:
	if target and is_instance_valid(target) and target.has_meta(&"claimed_by") and target.get_meta(&"claimed_by") == self:
		target.remove_meta(&"claimed_by")
	target = null


## Plans a route there (through the hallways if it's in another area).
func _set_path(dest: Vector3) -> void:
	_path.clear()
	dest.y = 0.0
	if workshop != null and "gofer_net" in workshop and workshop.gofer_net != null:
		_path = workshop.gofer_net.route(global_position, dest)
		return
	if workshop != null and workshop.has_method(&"gofer_route"):
		for q in workshop.gofer_route(global_position, dest):
			_path.append({"pos": q, "warp": false, "door": null})
		return
	_path.append({"pos": dest, "warp": false, "door": null})


## Moves along the path. Returns true on reaching the end.
func _drive(delta: float) -> bool:
	if _path.is_empty():
		return true
	var wp: Dictionary = _path[0]
	if wp.warp:
		# The hallway seam: the same spot in the other copy.
		global_position = Vector3(wp.pos.x, global_position.y, wp.pos.z)
		_path.pop_front()
		return _path.is_empty()
	var door: AreaDoor = wp.door
	if door != null and is_instance_valid(door) and not door.is_open and not door.is_locked():
		if global_position.distance_to(door.global_position) < 3.0:
			door.open(global_position)
	var goal: Vector3 = wp.pos
	goal.y = global_position.y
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
	Sfx.gofer_sound(&"pickup", global_position, -10.0, 1.5)
	state = State.DELIVER
	_set_path(workshop.gofer_drop_point() if workshop else home)


func _tip_into_chute() -> void:
	var p := cargo
	cargo = null
	_go_idle()
	if p == null or not is_instance_valid(p):
		return
	var chute: Chute = workshop.chute
	p.reparent(workshop, true)
	p.held = false
	GameState.bump_stat(&"gofer_deliveries")
	p.set_meta("courier",_index+1)
	Prop.event("first_gofer_delivery")
	var tw := p.create_tween()
	tw.tween_property(p, "global_position", chute.mouth.global_position + Vector3.UP * 0.4, 0.3).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(chute.consume.bind(p))


## Puts whatever it is carrying back on the floor (used when saving).
func carried_part() -> Part:
	return cargo


# Work a single car to completion. Recheck the claim, bay and tool gates
# because the player or the Assembly can move or dismantle it at any time.
func _next_bolt(car: Car) -> Bolt:
	var best: Bolt
	var distance := INF
	for part: Part in car.parts.values():
		if not part.attached or not part.blocked_by().is_empty():
			continue
		for b in part.remaining_bolts():
			if not b.is_workable() or b.needs_tool() != &"":
				continue
			if workshop.gofers.any(func(g): return g != self and g._bolt == b):
				continue
			var d := global_position.distance_squared_to(b.global_position)
			if d < distance:
				best = b
				distance = d
	return best


func _find_car() -> void:
	# Loose engines can remain indefinitely without a Heavy. They must never
	# prevent a wrecker from claiming another car or crushing an empty shell.
	var room: Node3D = workshop
	for i in room.cars.size():
		var car: Car = room.cars[i]
		if not is_instance_valid(car) or car.is_crushed or not car.visible or car.def.id == &"speaker_box":
			continue
		if absf(car.global_position.y) > .025:
			continue
		if not car.parts.is_empty() and not _next_bolt(car):
			continue
		for x in [0.0, -1.05, 1.05]:
			for side in [-1, 1]:
				var dock := car.to_global(Vector3(x,0,side * 1.78))
				if not workshop.gofer_net.reachable(dock):
					continue
				if workshop.gofers.any(func(g): return g != self and g._car == car and g._dock.distance_to(dock) < .7):
					continue
				_car = car
				_start_pos = car.global_position
				_dock = dock
				_set_path(dock)
				state = State.STRIP
				return


func _leave_car() -> void:
	_car = null
	_bolt = null
	_empty_time = 0
	_boom.hide()
	_go_idle()


func _strip(delta: float) -> void:
	if not GameState.shift_active:
		return
	if not is_instance_valid(_car) or _area_of(_start_pos) != _latest() or _car.is_crushed or _car.global_position.distance_to(_start_pos) > .12:
		_leave_car()
		return
	if not _drive(delta):
		return
	if global_position.distance_to(_dock) > .8:
		_leave_car()
		return
	if _car.parts.is_empty():
		_boom.hide()
		_empty_time += delta
		if _empty_time >= 1.4:
			var shell := _car
			_leave_car()
			shell.crush()
		return
	if not is_instance_valid(_bolt) or not _bolt.is_workable():
		_bolt = _next_bolt(_car)
	if not _bolt:
		_leave_car()
		return
	var origin := to_global(Vector3(0,.9,0))
	var tip := _bolt.global_position
	_boom.show()
	_boom.global_position = origin.lerp(tip,.5)
	_boom.look_at(tip, Vector3.UP)
	_boom.scale.z = origin.distance_to(tip)
	_tick -= delta
	if _tick <= 0:
		_tick = .32
		Sfx.gofer_sound(&"ratchet_click", tip, -15, 1.25)
	var rate := (1.0 + .5 * GameState.level(&"arm_speed")) * GameState.powerup_multiplier(&"overdrive")
	if _bolt.work(delta * rate / (3.5 * _bolt.work_factor())):
		GameState.bump_stat(&"arm_bolts")
		_bolt = null
