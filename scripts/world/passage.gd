class_name Passage
extends Node3D
## The hallway between the Workshop and one area. The areas are built far apart in world
## space, so each Passage is built twice: one copy outside a Workshop wall (its "near" copy)
## and one outside the area's doorway (its "far" copy). Halfway along the hallway there is a
## seam: walking past it moves you into the same spot in the other copy, so the walk from
## the Workshop's door to the area's door is one unbroken stroll. Gofers cross it too.
##
## Shape, in a copy's own frame (door at the origin, local -Z pointing out of the room into
## the hallway, +X x `turn` the way it bends):
##   leg:  from the door straight out LEG m (each end has its own leg length)
##   run:  a right-angle turn, then 2 x RUN m; the seam is in the middle of it
##   then: another right-angle turn (always the same way, so the hallway is a Z) and the
##         other end's leg back to the other door. Each copy only builds STUB m of the other
##         end's leg: that's all you can see of it from your side of the seam.
##
## Hooks for other systems:
##   seam_crossed(passage, body, toward_area): after something crosses the seam.
##   detour_provider: Callable(passage, player, toward_area) -> bool, asked before the
##     player is moved across; return true to take the player yourself, then call
##     finish_detour(player, toward_area) (or place them with seam_transform()).

signal seam_crossed(passage: Passage, body: Node3D, toward_area: bool)

const WIDTH := 2.4
const HEIGHT := 2.6
const RUN := 5.0
const WALL := 0.15
const STUB := 2.4
const DEFAULT_LEG := 4.0

var workshop: Workshop
var area_id: StringName
var display_name := "AREA"
var key_id: StringName = &""
## World transforms of the two doorways (local -Z = out of the room, into the hallway).
var near_xf := Transform3D.IDENTITY
var far_xf := Transform3D.IDENTITY
var turn := 1.0
var near_leg := DEFAULT_LEG
var far_leg := DEFAULT_LEG
## Moves a point from the near copy to the same spot in the far copy.
var shift := Transform3D.IDENTITY
var near_copy: Node3D
var far_copy: Node3D
## The Workshop's door and the area's door.
var near_door: AreaDoor
var far_door: AreaDoor
var detour_provider: Callable = Callable()
## Wall/floor look; the backrooms pass can swap these before the Passage enters the tree.
var wall_mat: Material
var floor_mat: Material
var ceiling_mat: Material
var _player_last_side := 0


## Fills in the geometry numbers. Call before adding to the tree.
func setup(p_workshop: Workshop, p_area_id: StringName, p_near_xf: Transform3D, p_turn: float, p_near_leg: float,
		p_far_xf: Transform3D, p_far_leg: float = DEFAULT_LEG) -> Passage:
	workshop = p_workshop
	area_id = p_area_id
	near_xf = p_near_xf
	turn = signf(p_turn) if p_turn != 0.0 else 1.0
	near_leg = p_near_leg
	far_xf = p_far_xf
	far_leg = p_far_leg
	shift = seam_frame(false) * Transform3D(Basis(Vector3.UP, PI)) * seam_frame(true).affine_inverse()
	name = "Passage" + String(area_id).to_pascal_case()
	return self


func _ready() -> void:
	add_to_group(&"passages")
	if wall_mat == null:
		wall_mat = Art.surface("wall", Color(0.86, 0.8, 0.52))
	if floor_mat == null:
		floor_mat = Art.surface("concrete", Color(0.62, 0.58, 0.46))
	if ceiling_mat == null:
		ceiling_mat = Art.surface("ceiling", Color(0.9, 0.88, 0.75))
	near_copy = _build_copy("Near", near_xf, near_leg, far_leg)
	far_copy = _build_copy("Far", far_xf, far_leg, near_leg)
	near_door = _add_door(near_copy, true)
	far_door = _add_door(far_copy, false)


# --- Geometry -----------------------------------------------------------------------------

## The seam's frame in world space, in one copy: origin on the seam, -Z pointing along the
## run towards the other end.
func seam_frame(in_near: bool) -> Transform3D:
	var base := near_xf if in_near else far_xf
	var leg := near_leg if in_near else far_leg
	var dir := Vector3(turn, 0, 0)
	return base * Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3(turn * RUN, 0, -leg))


## Where a body ends up after crossing the seam: world transform on the seam in the copy
## it is going into, facing along the run the way it was going.
func seam_transform(toward_area: bool) -> Transform3D:
	if toward_area:
		return seam_frame(false) * Transform3D(Basis(Vector3.UP, PI))
	return seam_frame(true) * Transform3D(Basis(Vector3.UP, PI))


## Corridor-local bounds of one copy (own leg + the run + the stub), in that copy's frame.
func _local_bounds(leg: float) -> AABB:
	var h := WIDTH / 2 + WALL
	var x0 := -h if turn > 0 else -(2 * RUN + h)
	return AABB(Vector3(x0, -0.5, -(leg + h + STUB)), Vector3(2 * RUN + 2 * h, HEIGHT + 1.0, leg + h + STUB + 0.12))


## True if a world position is inside either copy of the hallway.
func contains(pos: Vector3) -> bool:
	return copy_of(pos) != 0


## 1 if pos is in the near copy, 2 if in the far copy, 0 if in neither.
func copy_of(pos: Vector3) -> int:
	if _local_bounds(near_leg).has_point(near_xf.affine_inverse() * pos):
		return 1
	if _local_bounds(far_leg).has_point(far_xf.affine_inverse() * pos):
		return 2
	return 0


## How far along the hallway a world position is: 0 at the Workshop's door, 1 at the
## area's door, and the same number on both sides of the seam (it matches at the seam), so
## it runs smoothly from one end of the walk to the other. Used to blend the sky and light.
func progress(pos: Vector3) -> float:
	var total := near_leg + far_leg + 2.0 * RUN
	match copy_of(pos):
		1:
			return _along(near_xf.affine_inverse() * pos, near_leg) / total
		2:
			return 1.0 - _along(far_xf.affine_inverse() * pos, far_leg) / total
	return 0.0


## Metres walked from a copy's door, for a point in that copy's frame: down the leg, then
## along the run (each part clamped, so it never jumps).
func _along(l: Vector3, leg: float) -> float:
	return clampf(-l.z, 0.0, leg) + clampf(l.x * turn, 0.0, RUN)


## World AABBs of both copies (for Workshop.area_at).
func world_bounds() -> Array[AABB]:
	return [near_xf * _local_bounds(near_leg), far_xf * _local_bounds(far_leg)]


func _build_copy(copy_name: String, xf: Transform3D, own_leg: float, other_leg: float) -> Node3D:
	var root := Node3D.new()
	root.name = copy_name
	add_child(root)
	root.global_transform = xf
	# Bridge the wall thickness between the two floor slabs.
	var sill := .2 if copy_name == "Near" else .3 if area_id == &"undercroft" else 0.0
	if sill > 0:
		Art.solid(root, Vector3(0,-.082,sill/2), Vector3(AreaDoor.DOORWAY_W,.2,sill), floor_mat)
	var t := turn
	var h := WIDTH / 2
	var w := WALL
	var H := HEIGHT
	var A := own_leg
	var L := 2 * RUN
	var stub := minf(STUB, other_leg)
	# Boxes are laid out with the run going +u; x = u * turn.
	var boxes := []  # [center(u, y, z), size(u, y, z), material, solid]
	# Stop the leg at the near edge of the run, including its wall thickness.
	for y in [-0.082, H + 0.1]:
		var m: Material = floor_mat if y < 0.5 else ceiling_mat
		boxes.append([Vector3(0, y, -(A - h - w) / 2), Vector3(WIDTH + 2 * w, 0.2, A - h - w), m])
		boxes.append([Vector3(L / 2, y, -A), Vector3(L + WIDTH + 2 * w, 0.2, WIDTH + 2 * w), m])
		boxes.append([Vector3(L, y, -A - h - w - stub / 2), Vector3(WIDTH + 2 * w, 0.2, stub), m])
	# Leg walls: the outer one runs to the corner; the inner one stops at the run.
	boxes.append([Vector3(-h - w / 2, H / 2, -(A + h + w) / 2), Vector3(w, H, A + h + w), wall_mat])
	boxes.append([Vector3(h + w / 2, H / 2, -(A - h) / 2), Vector3(w, H, A - h), wall_mat])
	# Run walls: the near side (towards the door) and the far side, which opens onto the stub.
	boxes.append([Vector3((h + L + h + w) / 2, H / 2, -A + h + w / 2), Vector3(L + w, H, w), wall_mat])
	boxes.append([Vector3((-h - w + L - h) / 2, H / 2, -A - h - w / 2), Vector3(L - h + h + w, H, w), wall_mat])
	# Far corner: end wall of the run, carried on as the stub's outer wall, and its inner wall.
	boxes.append([Vector3(L + h + w / 2, H / 2, -A - stub / 2), Vector3(w, H, stub + 2 * h + 2 * w), wall_mat])
	boxes.append([Vector3(L - h - w / 2, H / 2, -A - h - w - stub / 2), Vector3(w, H, stub), wall_mat])
	# The stub's blank end: past here you're always in the other copy.
	boxes.append([Vector3(L, H / 2, -A - h - w - stub - w / 2), Vector3(WIDTH + 2 * w, H, w), wall_mat])
	# The facade around the doorway (just behind the room's own wall face).
	var side := (WIDTH + 2 * w - AreaDoor.DOORWAY_W) / 2
	for s in [-1.0, 1.0]:
		boxes.append([Vector3(s * (AreaDoor.DOORWAY_W / 2 + side / 2), H / 2, -0.022), Vector3(side, H, 0.044), wall_mat])
	boxes.append([Vector3(0, (AreaDoor.DOORWAY_H + H) / 2, -0.022), Vector3(AreaDoor.DOORWAY_W, H - AreaDoor.DOORWAY_H, 0.044), wall_mat])
	for b in boxes:
		var c: Vector3 = b[0]
		Art.solid(root, Vector3(c.x * t, c.y, c.z), b[1], b[2])
	# A skirting stripe along the walls, and ceiling panels with their lights.
	var panel := Art.surface("tube", Color(1.0, 0.97, 0.82))
	var spots := [Vector3(0, 0, -A * 0.45), Vector3(0, 0, -A), Vector3(RUN * 0.5, 0, -A), Vector3(RUN * 1.5, 0, -A), Vector3(L, 0, -A)]
	for i in spots.size():
		var p: Vector3 = spots[i]
		p.x *= t
		Art.box(root, p + Vector3(0, H - 0.02, 0), Vector3(0.6, 0.03, 0.6), panel)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, H - 0.35, 0)
		l.light_color = Color(1.0, 0.93, 0.72)
		l.light_energy = 0.9
		l.omni_range = 5.5
		l.omni_attenuation = 1.4
		root.add_child(l)
	# Exit-style sign over the doorway, on the hallway side.
	var sign_text := (display_name if copy_name == "Far" else "WORKSHOP")
	Greybox.label(root, sign_text, Vector3(0, AreaDoor.DOORWAY_H + 0.1, -0.06), 0.005, Color(0.25, 0.22, 0.12), 32).rotation.y = PI
	return root


func _add_door(copy: Node3D, is_near: bool) -> AreaDoor:
	var d := AreaDoor.new()
	d.name = "Door"
	if is_near:
		d.key_id = key_id
		d.label_text = display_name
		d.back_label_text = "WORKSHOP"
		d.prompt_text = "[E] Open the door to %s" % display_name.capitalize()
		d.locked_text = "%s. Locked. The key's in the catalogue." % display_name
	else:
		d.label_text = "WORKSHOP"
		d.back_label_text = display_name
		d.prompt_text = "[E] Open the door"
	copy.add_child(d)
	# In the wall's thickness, label facing out of the room (+Z in the copy is the room).
	d.position = Vector3(0, 0, 0.06)
	return d


# --- Crossing the seam ------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	var p := workshop.player if workshop else null
	if p == null or not is_instance_valid(p):
		return
	var crossing := crossing_for(p.global_position)
	if crossing == 0:
		return
	var toward_area := crossing > 0
	if detour_provider.is_valid() and bool(detour_provider.call(self, p, toward_area)):
		return
	carry(p, toward_area)


## +1 if pos is past the seam on the near copy's far side (should move to the far copy),
## -1 if past the seam on the far copy's near side, 0 otherwise.
func crossing_for(pos: Vector3) -> int:
	for in_near in [true, false]:
		var l: Vector3 = seam_frame(in_near).affine_inverse() * pos
		if l.z < 0.0 and l.z > -(RUN + WIDTH / 2 + STUB) and absf(l.x) < WIDTH / 2 + 0.6 and l.y > -1.0 and l.y < HEIGHT + 1.0:
			return 1 if in_near else -1
	return 0


## Moves a body across the seam into the other copy, keeping its place and heading.
func carry(body: Node3D, toward_area: bool) -> void:
	var xf := shift if toward_area else shift.affine_inverse()
	body.global_transform = xf * body.global_transform
	if body is CharacterBody3D:
		body.velocity = xf.basis * body.velocity
	elif body is RigidBody3D:
		body.linear_velocity = xf.basis * body.linear_velocity
	if workshop and body == workshop.player:
		workshop.sync_areas()
	seam_crossed.emit(self, body, toward_area)


## For a detour provider: puts the player just past the seam in the copy they were heading to.
func finish_detour(player: Node3D, toward_area: bool) -> void:
	var xf := seam_transform(toward_area)
	player.global_position = xf.origin + Vector3(0, 0.05, 0) - xf.basis.z * 0.3
	player.rotation.y = xf.basis.get_euler().y
	if player is CharacterBody3D:
		player.velocity = Vector3.ZERO
	if workshop and player == workshop.player:
		workshop.sync_areas()
	seam_crossed.emit(self, player, toward_area)


# --- Gofer routes -----------------------------------------------------------------------------

## Waypoints from the Workshop doorway to the seam in the near copy (world, y = floor).
func near_points() -> Array[Vector3]:
	return _points(near_xf, near_leg)


## Waypoints from the area doorway to the seam in the far copy.
func far_points() -> Array[Vector3]:
	return _points(far_xf, far_leg)


func _points(xf: Transform3D, leg: float) -> Array[Vector3]:
	var out: Array[Vector3] = [xf * Vector3(0, 0, 0.9), xf * Vector3(0, 0, -0.6), xf * Vector3(0, 0, -leg),
		xf * Vector3(turn * (RUN - 0.05), 0, -leg)]
	return out
