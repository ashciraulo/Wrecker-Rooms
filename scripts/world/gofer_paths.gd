class_name GoferPaths
extends RefCounted
## Gofer routing for areas with walls and a few cars in the way: go straight when the way is
## clear, otherwise through the fewest hand-placed waypoints (doorways, corridor junctions,
## the corners round a car) that have a clear line between them. "Clear" is ray-cast
## through the world at the Gofer's height, so walls, cars and props all count, and a Gofer
## never cuts through a wall the player can't (Ash's playtest, 2026-12-17).

## Heights (above the floor) and half-width of the Gofer's body for the clear-line test.
const RAY_HEIGHTS := [0.3, 0.55]
const HALF_W := 0.32
## Nodes whose line to `from`/`dest` is longer than this aren't tried (keeps it cheap).
const MAX_LINK := 60.0
const END_TRIM := 0.35


## Route (world points, floor level) from `from` to `dest` inside one area. `nodes` are world
## floor points. Falls back to straight there if no path is found.
static func route(space: PhysicsDirectSpaceState3D, from: Vector3, dest: Vector3, nodes: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	from.y = 0.0
	dest.y = 0.0
	if space == null or clear(space, from, dest):
		out.append(dest)
		return out
	# Dijkstra over [from] + nodes + [dest], edges tested lazily.
	var pts: Array[Vector3] = [from]
	for n in nodes:
		pts.append(Vector3(n.x, 0.0, n.z))
	pts.append(dest)
	var goal := pts.size() - 1
	var dist: Array[float] = []
	var prev: Array[int] = []
	var done: Array[bool] = []
	for i in pts.size():
		dist.append(INF)
		prev.append(-1)
		done.append(false)
	dist[0] = 0.0
	while true:
		var u := -1
		var best := INF
		for i in pts.size():
			if not done[i] and dist[i] < best:
				best = dist[i]
				u = i
		if u < 0 or u == goal:
			break
		done[u] = true
		for v in pts.size():
			if done[v] or v == u:
				continue
			var d := pts[u].distance_to(pts[v])
			if d > MAX_LINK or dist[u] + d >= dist[v]:
				continue
			if clear(space, pts[u], pts[v]):
				dist[v] = dist[u] + d
				prev[v] = u
	if prev[goal] < 0:
		out.append(dest)
		return out
	var chain: Array[Vector3] = []
	var at := goal
	while at > 0:
		chain.push_front(pts[at])
		at = prev[at]
	return chain


## True if a Gofer can drive straight from a to b (floor points) without hitting anything.
static func clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	if flat.length() < 0.05:
		return true
	var side := Vector3(-flat.z, 0, flat.x).normalized() * HALF_W
	# The ends are where the Gofer already is, or a part it will stop just short of: don't
	# let something it's already beside block the line.
	var trim := flat.normalized() * minf(END_TRIM, flat.length() * 0.25)
	var a0 := Vector3(a.x, 0, a.z) + trim
	var b0 := Vector3(b.x, 0, b.z) - trim
	for h in RAY_HEIGHTS:
		for s in [-1.0, 0.0, 1.0]:
			var off: Vector3 = side * s + Vector3.UP * h
			var q := PhysicsRayQueryParameters3D.create(a0 + off, b0 + off, Greybox.LAYER_WORLD)
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and not _is_loose(hit.collider):
				return false
	return true


## Car parts still bolted on are on the world layer; a part sitting loose isn't in the way.
static func _is_loose(c: Object) -> bool:
	return c is Part and not (c as Part).freeze


## Four floor points round a car's footprint (car centre, yaw, half-size along and across),
## `margin` metres out, in the space of `pos`.
static func car_corners(pos: Vector3, yaw: float, half: Vector2, margin := 0.9) -> Array[Vector3]:
	var b := Basis(Vector3.UP, yaw)
	var out: Array[Vector3] = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			out.append(pos + b * Vector3(sx * (half.x + margin), 0, sz * (half.y + margin)))
	return out
