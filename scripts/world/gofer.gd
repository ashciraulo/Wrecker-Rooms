class_name Gofer
extends Node3D
## A small wheeled helper that ferries loose parts to the Workshop's Chute, one at a time.
## Gofers go anywhere the player has unlocked: down the hallways into the areas and back,
## opening doors on the way (Workshop.gofer_net plans the routes). Each one prefers the area
## it was bought for (home_area) and helps out elsewhere when that's clear. With the
## Gofer warp upgrade they zap a part straight into the Chute from wherever they pick it up.
## It has no physics body: it never blocks the player or knocks parts around.

const BASE_SPEED := 2.2
const SPEED_PER_LEVEL := 0.3
const AISLE_Z := 1.2
const REACH := 0.45

enum State { IDLE, FETCH, DELIVER }

const WARP_TIME := 0.45

## The Workshop (owns the Chute and the route planner).
var workshop: Node3D
## Where it waits between shifts (in the Workshop).
var home: Vector3
## The area it was bought for; it looks for work there first.
var home_area: StringName = &"workshop"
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
		State.DELIVER:
			if _drive(delta):
				_tip_into_chute()


func _go_idle() -> void:
	state = State.IDLE
	_think = 0.2
	_set_path(home)


func _find_work() -> void:
	var best: Part = null
	var best_cost := INF
	var here: StringName = _area_of(global_position)
	for n in get_tree().get_nodes_in_group(&"loose_parts"):
		var p := n as Part
		if not can_fetch(p):
			continue
		var there: StringName = _area_of(p.global_position)
		var cost := global_position.distance_to(p.global_position)
		if there != home_area:
			cost += 1000.0  # its own area always comes first
		if there != here:
			cost += 60.0  # then whatever's closest to hand
		if cost < best_cost:
			best_cost = cost
			best = p
	if best:
		target = best
		best.set_meta(&"claimed_by", self)
		state = State.FETCH
		_set_path(best.global_position)
	elif _path.is_empty() and Vector2(global_position.x - home.x, global_position.z - home.z).length() > REACH:
		_set_path(home)


func _area_of(pos: Vector3) -> StringName:
	if workshop != null and workshop.has_method(&"area_at"):
		return workshop.area_at(pos)
	return &"workshop"


## True for a loose, settled, carryable part on the floor that nobody else is after.
func can_fetch(p: Part) -> bool:
	if p == null or not is_instance_valid(p) or p.attached or p.held or p.consumed or p.freeze:
		return false
	if p.def.weight == PartDef.Weight.HEAVY:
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
	Sfx.play_3d(&"pickup", global_position, -10.0, 1.5)
	if GameState.level(&"gofer_warp") > 0 and workshop != null and "chute" in workshop:
		_warp_to_chute()
		return
	state = State.DELIVER
	_set_path(workshop.gofer_drop_point() if workshop else home)


## The warp upgrade: the part fizzles out of the tray and drops into the Chute, wherever
## the Gofer is. The Gofer goes straight back to work.
func _warp_to_chute() -> void:
	var p := cargo
	cargo = null
	_go_idle()
	var chute: Chute = workshop.chute
	Sfx.play_3d(&"scrap_charge", global_position, -6.0, 1.4, 0.1)
	GameState.bump_stat(&"gofer_deliveries")
	GameState.bump_stat(&"gofer_warps")
	var tw := p.create_tween()
	for i in 4:
		tw.tween_callback(func(): p.visible = not p.visible)
		tw.tween_interval(WARP_TIME / 8.0)
	tw.tween_property(p, "scale", Vector3(0.05, 1.6, 0.05), WARP_TIME / 2.0)
	tw.tween_callback(func():
		p.reparent(workshop, true)
		p.held = false
		p.visible = true
		p.scale = Vector3.ONE
		p.global_position = chute.mouth.global_position + Vector3.UP * 1.2
		Sfx.play_3d(&"scrap_charge", chute.mouth.global_position, -6.0, 0.9, 0.1))
	tw.tween_property(p, "global_position", chute.mouth.global_position + Vector3.UP * 0.4, 0.25).set_ease(Tween.EASE_IN)
	tw.tween_callback(chute.consume.bind(p))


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
	Prop.event("first_gofer_delivery")
	var tw := p.create_tween()
	tw.tween_property(p, "global_position", chute.mouth.global_position + Vector3.UP * 0.4, 0.3).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(chute.consume.bind(p))


## Puts whatever it is carrying back on the floor (used when saving).
func carried_part() -> Part:
	return cargo
