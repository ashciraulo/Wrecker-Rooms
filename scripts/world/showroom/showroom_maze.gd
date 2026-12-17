class_name ShowroomMaze
extends RefCounted
## The Showroom's walls as a grid graph. Every inner wall between two neighbouring cells is
## OPEN (no wall), DOOR (a wall with a doorway) or SOLID. Edge keys are Vector3i(c, r, dir):
## dir 0 is the wall between (c, r) and (c + 1, r); dir 1 between (c, r) and (c, r + 1).
## The layout comes from a fixed seed, so every save sees the same maze apart from the loose
## walls, which the save keeps. Any change goes through set_edge_if_connected(), so every
## cell can always reach every other.

enum { OPEN, DOOR, SOLID }

## Share of walls made solid, and opened right up, when the maze is laid out.
const SOLID_SHARE := 0.22
const OPEN_SHARE := 0.12
## How many walls can move.
const LOOSE_COUNT := 7

var cols: int
var rows: int
var edges: Dictionary = {}  # Vector3i -> state
var loose: Array[Vector3i] = []


func _init(p_cols: int, p_rows: int, seed: int, keep_clear: Array[Vector2i] = []) -> void:
	cols = p_cols
	rows = p_rows
	for r in rows:
		for c in cols:
			if c < cols - 1:
				edges[Vector3i(c, r, 0)] = DOOR
			if r < rows - 1:
				edges[Vector3i(c, r, 1)] = DOOR
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var keys := edges.keys()
	keys.sort()
	for k in keys:
		var roll := rng.randf()
		if roll < SOLID_SHARE:
			set_edge_if_connected(k, SOLID)
		elif roll < SOLID_SHARE + OPEN_SHARE:
			edges[k] = OPEN
	# Loose walls: doors and solid walls away from the cells kept clear (the entrance).
	var pool: Array[Vector3i] = []
	for k in keys:
		if edges[k] == OPEN:
			continue
		var a := Vector2i(k.x, k.y)
		var b := other_cell(k)
		if a in keep_clear or b in keep_clear:
			continue
		pool.append(k)
	for i in mini(LOOSE_COUNT, pool.size()):
		var j := rng.randi_range(i, pool.size() - 1)
		var t := pool[i]
		pool[i] = pool[j]
		pool[j] = t
		loose.append(pool[i])


static func edge_key(a: Vector2i, b: Vector2i) -> Vector3i:
	if a.y == b.y:
		return Vector3i(mini(a.x, b.x), a.y, 0)
	return Vector3i(a.x, mini(a.y, b.y), 1)


static func other_cell(k: Vector3i) -> Vector2i:
	return Vector2i(k.x + 1, k.y) if k.z == 0 else Vector2i(k.x, k.y + 1)


func passable(a: Vector2i, b: Vector2i) -> bool:
	return edges.get(edge_key(a, b), SOLID) != SOLID


func neighbours(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = c + d
		if n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows:
			continue
		if passable(c, n):
			out.append(n)
	return out


## Shortest list of cells from a to b, both included (empty if unreachable).
func path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var prev := {a: a}
	var queue: Array[Vector2i] = [a]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		if c == b:
			break
		for n in neighbours(c):
			if not prev.has(n):
				prev[n] = c
				queue.append(n)
	var out: Array[Vector2i] = []
	if not prev.has(b):
		return out
	var c := b
	while c != a:
		out.push_front(c)
		c = prev[c]
	out.push_front(a)
	return out


## Steps from a to b through the maze, or -1.
func distance(a: Vector2i, b: Vector2i) -> int:
	return path(a, b).size() - 1


func all_connected() -> bool:
	var seen := {Vector2i.ZERO: true}
	var queue: Array[Vector2i] = [Vector2i.ZERO]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		for n in neighbours(c):
			if not seen.has(n):
				seen[n] = true
				queue.append(n)
	return seen.size() == cols * rows


## Sets a wall's state unless that would cut any cell off. Returns true if it changed.
func set_edge_if_connected(k: Vector3i, state: int) -> bool:
	if not edges.has(k) or edges[k] == state:
		return false
	var was: int = edges[k]
	edges[k] = state
	if state == SOLID and not all_connected():
		edges[k] = was
		return false
	return true
