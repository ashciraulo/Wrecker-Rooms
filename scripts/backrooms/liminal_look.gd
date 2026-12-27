class_name LiminalLook
extends Node3D
## Makes the areas feel like the backrooms. Every area past the Back Lot gets one or two
## "pockets": a narrow doorway cut into one of its walls, and behind it a little maze of
## mono-yellow rooms (wallpaper, damp carpet, drop ceiling, buzzing panels, an exit sign
## pointing at a dead end) that goes nowhere. A few of their lights flicker.
##
## Doorways are found, not placed by hand: from inside the area, rays look for a thin,
## axis-aligned wall box near the area's edge with empty space behind it, and the wall
## (plus any trim boxes over it) is split round the opening. A spot that doesn't fit is
## skipped, so area layouts can change without breaking this. An area can veto spots with
## liminal_ok(local_pos) -> bool (loop corridors, walls that move).

const CELL := 3.0
const HEIGHT := 2.7
const DOOR_W := 1.2
const DOOR_H := 2.2
## How many pockets each area tries for.
const PER_AREA := 2
## Pocket footprint in cells: x from -HALF_W..HALF_W, z from -DEPTH+1..0 (local -Z is away
## from the area).
const HALF_W := 3
const DEPTH := 5

var workshop: Node3D
## Every pocket built: {"area": id, "node": Node3D, "door": Vector3 (world)}.
var pockets: Array = []
var _flicker: Array[OmniLight3D] = []
var _rng := RandomNumberGenerator.new()


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "LiminalLook"


func _ready() -> void:
	# Areas finish building in their own _ready; wait a physics frame so their walls are in
	# the physics space before the rays go looking.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var areas: Array = workshop.areas if workshop and "areas" in workshop else []
	for a in areas:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(String(a.area_id) + "liminal")
		add_pockets(a, rng)


func _process(_delta: float) -> void:
	for l in _flicker:
		if not is_instance_valid(l):
			continue
		var base: float = l.get_meta(&"energy", 1.0)
		var on := _rng.randf() > 0.06
		l.light_energy = base if on else base * 0.15
		var panel: MeshInstance3D = l.get_meta(&"panel", null)
		if panel:
			panel.material_override = BackroomsKit.mat("panel" if on else "panel_dead")


## Tries spots round the area's edge until PER_AREA pockets are built.
func add_pockets(area: Node3D, rng: RandomNumberGenerator) -> int:
	var extent: Vector2 = area.extent if "extent" in area else Vector2(20, 20)
	var spots := []
	for side in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var along := Vector2(side.y, side.x)
		var span: float = extent.y if side.x != 0 else extent.x
		for f in [-0.6, -0.3, 0.0, 0.3, 0.6]:
			spots.append([side, along * span * f, extent.x if side.x != 0 else extent.y])
	_shuffle(spots, rng)
	var built := 0
	for s in spots:
		if built >= PER_AREA:
			break
		var side: Vector2 = s[0]
		var from: Vector3 = area.to_global(Vector3(s[1].x, 1.1, s[1].y))
		var out := (area.global_basis * Vector3(side.x, 0, side.y)).normalized()
		if try_pocket(area, from, out, s[2] + 12.0, rng):
			built += 1
	# No walls to cut into (the Assembly's open floor): a lone block of yellow rooms standing
	# out in the open instead, its doorway facing the middle.
	if built == 0:
		var start := rng.randf() * TAU
		for i in 12:
			var ang := start + i * TAU / 12.0
			var r := minf(extent.x, extent.y) * rng.randf_range(0.35, 0.6)
			var out := Vector3(sin(ang), 0, cos(ang))
			if try_freestanding(area, area.to_global(out * r), (area.global_basis * out).normalized(), rng):
				built += 1
				if built >= PER_AREA:
					break
	return built


## A pocket standing on open floor at `door` (its open end), running away along `out`.
func try_freestanding(area: Node3D, door: Vector3, out: Vector3, rng: RandomNumberGenerator) -> bool:
	if _too_close_to_pockets(door):
		return false
	var space := get_world_3d().direct_space_state
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(door + Vector3.UP * 2.0, door + Vector3.DOWN * 2.0, Greybox.LAYER_WORLD))
	if down.is_empty():
		return false
	door.y = down.position.y
	if not _area_allows(area, door):
		return false
	var basis := Basis.looking_at(out, Vector3.UP)
	if not _space_free(door - out * 3.0, basis, 6.0):
		return false
	_build_pocket(area, door, basis, rng)
	return true


## True if the pocket's footprint behind `door` (plus `margin` metres in front) is empty.
func _space_free(door: Vector3, basis: Basis, margin := 0.0) -> bool:
	var depth := DEPTH * CELL + 0.6 + margin
	var width := (HALF_W * 2 + 1) * CELL + 0.6
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, HEIGHT, depth)
	q.shape = shape
	var out := -basis.z
	q.transform = Transform3D(basis, door + Vector3.UP * (HEIGHT * 0.5 + 0.15) + out * (depth * 0.5 + 0.15))
	q.collision_mask = Greybox.LAYER_WORLD
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _too_close_to_pockets(pos: Vector3) -> bool:
	for p in pockets:
		if (p.door as Vector3).distance_to(pos) < 14.0:
			return true
	return false


## Walks a ray from `from` (inside the area, ~1 m up) along `out`, past cars and props, to
## the first wall that a doorway can be cut in, and builds a pocket behind it.
func try_pocket(area: Node3D, from: Vector3, out: Vector3, reach: float, rng: RandomNumberGenerator) -> bool:
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	for i in 12:
		var q := PhysicsRayQueryParameters3D.create(from, from + out * reach, Greybox.LAYER_WORLD, exclude)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return false
		var wall := hit.collider as StaticBody3D
		# A wall that won't take a doorway (vetoed, blocked, rooms behind it) doesn't end the
		# search: look past it for the next one (the Staff Quarters' corridor, the Showroom's
		# inner maze walls).
		if wall != null and _usable_wall(wall, hit.normal, out) and _try_wall(area, wall, hit.position, out, rng):
			return true
		exclude.append(hit.rid)
	return false


## A thin, upright, axis-aligned box wall, wide and tall enough, facing back along `out`.
func _usable_wall(wall: StaticBody3D, normal: Vector3, out: Vector3) -> bool:
	var box := _box_of(wall)
	if box.is_empty() or absf(normal.dot(-out)) < 0.95:
		return false
	var size: Vector3 = box.size
	var axis := 0 if absf(normal.x) > 0.5 else 2
	return size[axis] <= 1.2 and size.y >= DOOR_H + 0.3 and size[2 - axis] >= 6.0


func _try_wall(area: Node3D, wall: StaticBody3D, face: Vector3, out: Vector3, rng: RandomNumberGenerator) -> bool:
	var space := get_world_3d().direct_space_state
	var size: Vector3 = _box_of(wall).size
	var axis := 0 if absf(out.x) > 0.5 else 2
	var thick: float = size[axis]
	if _too_close_to_pockets(face):
		return false
	# Stand the doorway on the floor in front of the wall.
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(face - out * 0.6, face - out * 0.6 + Vector3.DOWN * 3.0, Greybox.LAYER_WORLD))
	if down.is_empty():
		return false
	var floor_y: float = down.position.y
	var top := wall.global_position.y + size.y * 0.5
	var bottom := wall.global_position.y - size.y * 0.5
	if bottom > floor_y + 0.05 or top < floor_y + DOOR_H + 0.1:
		return false
	# Not too near the wall's ends.
	var lat := 2 - axis
	if absf(face[lat] - wall.global_position[lat]) > size[lat] * 0.5 - DOOR_W * 0.5 - 0.6:
		return false
	# The doorway's centre on the floor at the wall's outer face.
	var door := Vector3(face.x, floor_y, face.z) + out * thick
	# The way in must be clear: nothing but this wall (and its trim) in the doorway or just
	# in front of it.
	var way := PhysicsShapeQueryParameters3D.new()
	var way_shape := BoxShape3D.new()
	var way_len := thick + 3.0
	way_shape.size = Vector3(2.0, DOOR_H - 0.2, way_len)
	way.shape = way_shape
	way.transform = Transform3D(Basis.looking_at(out, Vector3.UP), door + Vector3.UP * (DOOR_H * 0.5 + 0.1) - out * (way_len * 0.5))
	way.collision_mask = Greybox.LAYER_WORLD
	for r in space.intersect_shape(way, 16):
		# Cars come and go; a car parked in front is fine.
		if r.collider != wall and not _is_car(r.collider):
			return false
	# The area can veto a spot (seamless loop corridors, walls that move): liminal_ok(local).
	if not _area_allows(area, door) or not _area_allows(area, door - out * (thick + 1.0)):
		return false
	# Never at the end of a Wash Bay lane: the way in would be through the lane.
	if area.has_method(&"lane_at"):
		var side := Vector3(out.z, 0, -out.x)
		for d in [0.5, 2.0, 4.0]:
			for w in [-2.5, 0.0, 2.5]:
				if area.lane_at(door - out * (thick + d) + side * w) >= 0:
					return false
	# Space behind the wall must be empty.
	var basis := Basis.looking_at(out, Vector3.UP)  # -Z along out
	if not _space_free(door, basis):
		return false
	_cut_doorway(area, door, out, thick)
	_build_pocket(area, door, basis, rng)
	return true


func _area_allows(area: Node3D, world_pos: Vector3) -> bool:
	return not area.has_method(&"liminal_ok") or area.liminal_ok(area.to_local(world_pos))


func _is_car(n: Node) -> bool:
	while n:
		if n is Car or n is Part:
			return true
		n = n.get_parent()
	return false


## {"size": Vector3} for a StaticBody3D with one unrotated BoxShape3D, else {}.
func _box_of(body: StaticBody3D) -> Dictionary:
	if not body.global_basis.is_equal_approx(Basis.IDENTITY):
		return {}
	var shapes := body.get_children().filter(func(c): return c is CollisionShape3D)
	if shapes.size() != 1 or not (shapes[0].shape is BoxShape3D) or shapes[0].position.length() > 0.01:
		return {}
	return {"size": (shapes[0].shape as BoxShape3D).size}


## Splits every box (collider or trim) that covers the doorway into pieces round the hole.
func _cut_doorway(area: Node3D, door: Vector3, out: Vector3, thick: float) -> void:
	var axis := 0 if absf(out.x) > 0.5 else 2
	var lat := 2 - axis
	var hole_min := door - out * (thick + 0.5)
	var hole_max := door + out * 0.05
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	lo[axis] = minf(hole_min[axis], hole_max[axis])
	hi[axis] = maxf(hole_min[axis], hole_max[axis])
	lo[lat] = door[lat] - DOOR_W * 0.5
	hi[lat] = door[lat] + DOOR_W * 0.5
	lo.y = door.y + 0.02
	hi.y = door.y + DOOR_H
	var hole := AABB(lo, hi - lo)
	var meshes: Array = []
	_collect_boxes(area, hole, meshes)
	# A tiled wall has two meshes sharing its collider. Split both before
	# detaching the parent so the upper and lower wall retain their transforms.
	var originals := {}
	for mi in meshes:
		var body := mi.get_parent() as StaticBody3D
		if body != null and not _box_of(body).is_empty():
			originals[body] = true
		_split(mi, hole, lat)
	for body in originals:
		body.get_parent().remove_child(body)
		body.queue_free()


func _collect_boxes(node: Node, hole: AABB, out: Array) -> void:
	for c in node.get_children():
		if c is MeshInstance3D and c.mesh is BoxMesh and c.global_basis.is_equal_approx(Basis.IDENTITY):
			var size: Vector3 = c.mesh.size
			var aabb := AABB(c.global_position - size * 0.5, size)
			if aabb.intersects(hole):
				out.append(c)
		if c is Node3D and not (c is Part) and not (c is Car):
			_collect_boxes(c, hole, out)


## Replaces a box mesh (and its StaticBody3D, if it's an Art.solid) with up to four boxes
## round the hole: either side of it, above it and below it.
func _split(mi: MeshInstance3D, hole: AABB, lat: int) -> void:
	var size: Vector3 = mi.mesh.size
	var c := mi.global_position
	var bmin := c - size * 0.5
	var bmax := c + size * 0.5
	var pieces := []
	var hmin := hole.position
	var hmax := hole.end
	# Left and right of the hole, full height.
	if hmin[lat] > bmin[lat] + 0.01:
		var a := bmin
		var b := bmax
		b[lat] = hmin[lat]
		pieces.append([a, b])
	if hmax[lat] < bmax[lat] - 0.01:
		var a := bmin
		var b := bmax
		a[lat] = hmax[lat]
		pieces.append([a, b])
	var mid_a := bmin
	var mid_b := bmax
	mid_a[lat] = maxf(bmin[lat], hmin[lat])
	mid_b[lat] = minf(bmax[lat], hmax[lat])
	if hmax.y < bmax.y - 0.01:
		var a := mid_a
		a.y = maxf(hmax.y, bmin.y)
		pieces.append([a, mid_b])
	if hmin.y > bmin.y + 0.01:
		var b := mid_b
		b.y = minf(hmin.y, bmax.y)
		pieces.append([mid_a, b])
	var body := mi.get_parent() as StaticBody3D
	var solid := body != null and not _box_of(body).is_empty()
	var parent: Node3D = body.get_parent() if solid else mi.get_parent()
	var mat := mi.material_override
	for p in pieces:
		var a: Vector3 = p[0]
		var b: Vector3 = p[1]
		var piece_size := b - a
		if piece_size.x < 0.005 or piece_size.y < 0.005 or piece_size.z < 0.005:
			continue
		var centre := parent.to_local((a + b) * 0.5)
		var made: Node3D = Art.solid(parent, centre, piece_size, mat) if solid else Art.box(parent, centre, piece_size, mat)
		if solid:
			made.collision_layer = body.collision_layer
			var vis := made.get_child(0) as MeshInstance3D
			if vis:
				vis.cast_shadow = mi.cast_shadow
		else:
			made.cast_shadow = mi.cast_shadow
	if not solid:
		mi.get_parent().remove_child(mi)
		mi.queue_free()


## Lays out a branching maze of cells behind the doorway and builds it.
func _build_pocket(area: Node3D, door: Vector3, basis: Basis, rng: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.name = "BackroomsPocket%d" % pockets.size()
	area.add_child(root)
	root.global_transform = Transform3D(basis, door)
	var inner := Node3D.new()
	inner.position = Vector3(0, 0.012, -CELL * 0.5 - 0.02)
	root.add_child(inner)
	var cells := maze(rng, 7 + rng.randi_range(0, 5))
	# Brighter in dark areas (the Undercroft's ambient is almost nothing), so the yellow reads.
	var ambient: float = area.env.ambient_light_energy if "env" in area and area.env else 0.3
	var energy := 0.9 + clampf((0.3 - ambient) * 8.0, 0.0, 1.6)
	var lights := BackroomsKit.build_cells(inner, cells, CELL, HEIGHT, {Vector2i(0, 0): [Vector2i(0, 1)]}, 2, energy)
	# A frame round the doorway on the pocket side.
	Art.box(root, Vector3(0, DOOR_H + 0.05, -0.05), Vector3(DOOR_W + 0.2, 0.1, 0.1), BackroomsKit.mat("skirting"))
	# An exit sign just inside, pointing on into the maze, and the odd dead or flickering panel.
	BackroomsKit.exit_sign(inner, Vector3(0, HEIGHT - 0.75, -CELL * 0.85))
	for l in lights:
		var roll := rng.randf()
		if l == lights[0]:
			continue  # the room by the doorway is always lit
		if roll < 0.2:
			l.light_energy = 0.0
			var panel: MeshInstance3D = l.get_meta(&"panel", null)
			if panel:
				panel.material_override = BackroomsKit.mat("panel_dead")
		elif roll < 0.45:
			_flicker.append(l)
	var hum := Sfx.make_loop_3d(&"amb_fluoro", -8.0, 3.0, 18.0)
	if hum:
		inner.add_child(hum)
		hum.position = Vector3(0, HEIGHT - 0.4, -CELL)
		hum.autoplay = true
		if hum.is_inside_tree():
			hum.play()
	pockets.append({"area": area.area_id if "area_id" in area else &"", "node": root, "door": door})


## A random branching set of cells starting at (0, 0) and growing away (local -Z) within the
## pocket's footprint. The last cell is the end of the longest corridor.
static func maze(rng: RandomNumberGenerator, count: int) -> Array:
	var cells: Array = [Vector2i(0, 0)]
	var has := {Vector2i(0, 0): true}
	var tip := Vector2i(0, 0)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
	var guard := 0
	while cells.size() < count and guard < 400:
		guard += 1
		# Mostly extend the main corridor; sometimes branch off an earlier cell.
		var from: Vector2i = tip if rng.randf() < 0.7 else cells[rng.randi() % cells.size()]
		var d: Vector2i = dirs[rng.randi() % dirs.size()]
		if rng.randf() < 0.15:
			d = Vector2i(0, 1)
		var c := from + d
		if has.has(c) or absi(c.x) > HALF_W or c.y > 0 or c.y <= -DEPTH:
			continue
		# Corridors, not open halls: a new cell may touch only the cell it grew from.
		var touching := 0
		for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if has.has(c + n):
				touching += 1
		if touching > 1:
			continue
		cells.append(c)
		has[c] = true
		if from == tip:
			tip = c
	# Keep the tip last.
	cells.erase(tip)
	cells.append(tip)
	return cells


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t
