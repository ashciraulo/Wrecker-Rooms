class_name GoferNet
extends RefCounted
## How Gofers get around now that every area hangs off the Workshop: which area a spot is
## in, whether a Gofer may go there, and the route between any two spots (through the
## hallways, across their seams). Owned by the Workshop (Workshop.gofer_net).
##
## A route is an Array of Dictionaries: {"pos": Vector3 (world, floor), "warp": bool, "door": AreaDoor}.
## "warp": jump straight to pos (the hallway seam: the same spot in the other copy).
## "door": open this door (if it's shut) on the way past.

var workshop: Workshop


func _init(p_workshop: Workshop) -> void:
	workshop = p_workshop


## The area node for an id: the Workshop, the Back Lot, or a WreckArea.
func area_node(id: StringName) -> Node3D:
	if id == &"workshop":
		return workshop
	if id == &"back_lot":
		return workshop.back_lot
	return workshop.get_area(id)


## True if Gofers may go to (and fetch from) this spot: the Workshop, or an area whose
## hallway door has been unlocked. Never in a hallway itself, and never under a car.
func reachable(pos: Vector3) -> bool:
	var id := workshop.area_at(pos)
	if id == &"passage":
		return false
	if id != &"workshop":
		var p: Passage = workshop.passages.get(id)
		if p == null or p.near_door.is_locked():
			return false
	var a := area_node(id)
	if a == null:
		return false
	if a.has_method(&"is_inside_car_footprint") and a.is_inside_car_footprint(pos):
		return false
	return true


## Route from one world spot to another, through hallways if they're in different areas.
func route(from: Vector3, dest: Vector3) -> Array:
	var a := workshop.area_at(from)
	var b := workshop.area_at(dest)
	var out: Array = []
	from.y = 0.0
	dest.y = 0.0
	if a == &"passage":
		# Mid-hallway (a Gofer that was interrupted): back out the way it's facing the Workshop.
		var p := _passage_at(from)
		if p == null:
			_add(out, dest)
			return out
		if p.copy_of(from) == 2:
			_add(out, p.far_points()[3])
			_add(out, p.near_points()[3], true)
		var near := p.near_points()
		for i in [2, 1, 0]:
			_add(out, near[i], false, p.near_door if i == 1 else null)
		from = near[0]
		a = &"workshop"
	if a == b:
		_inside(out, a, from, dest)
		return out
	if a != &"workshop":
		var p: Passage = workshop.passages.get(a)
		if p == null:
			_add(out, dest)
			return out
		var far := p.far_points()
		_inside(out, a, from, far[0])
		_add(out, far[1], false, p.far_door)
		_add(out, far[2])
		_add(out, far[3])
		var near := p.near_points()
		_add(out, near[3], true)
		_add(out, near[2])
		_add(out, near[1], false, p.near_door)
		_add(out, near[0])
		from = near[0]
	if b != &"workshop":
		var p: Passage = workshop.passages.get(b)
		if p == null:
			_add(out, dest)
			return out
		var near := p.near_points()
		_inside(out, &"workshop", from, near[0])
		_add(out, near[1], false, p.near_door)
		_add(out, near[2])
		_add(out, near[3])
		var far := p.far_points()
		_add(out, far[3], true)
		_add(out, far[2])
		_add(out, far[1], false, p.far_door)
		_add(out, far[0])
		_inside(out, b, far[0], dest)
	else:
		_inside(out, &"workshop", from, dest)
	return out


## Rough length of a route (for picking the nearest job). Warps cost nothing.
func route_length(from: Vector3, r: Array) -> float:
	var total := 0.0
	var at := from
	for wp in r:
		if not wp.warp:
			total += Vector2(wp.pos.x - at.x, wp.pos.z - at.z).length()
		at = wp.pos
	return total


func _passage_at(pos: Vector3) -> Passage:
	for id in workshop.passages:
		var p: Passage = workshop.passages[id]
		if p.contains(pos):
			return p
	return null


## Waypoints inside one area, using its own aisle routing if it has one.
func _inside(out: Array, id: StringName, from: Vector3, dest: Vector3) -> void:
	var a := area_node(id)
	if a != null and a.has_method(&"gofer_route"):
		for q in a.gofer_route(from, dest):
			_add(out, q)
	else:
		_add(out, dest)


func _add(out: Array, pos: Vector3, warp := false, door: AreaDoor = null) -> void:
	out.append({"pos": Vector3(pos.x, 0.0, pos.z), "warp": warp, "door": door})
