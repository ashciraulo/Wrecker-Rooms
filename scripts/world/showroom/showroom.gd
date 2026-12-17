class_name Showroom
extends WreckArea
## Area 3: the Showroom. A car dealership that never ends: damp mono-yellow carpet, yellowed
## wallpaper, a low drop ceiling of buzzing panels. The floor is a grid of rooms (CELL m
## square) with a doorway in most walls, so it reads as one big maze. Display cars sit on
## turntable plinths in some rooms; sales offices with desk phones fill others; the rest are
## empty, which is the point.
##
## What's special here:
##   - display cars: nearly new, with trim glued down for the floor (CarDef.glue), so the
##     crowbar matters. Untouched cars turn slowly on their plinths.
##   - the walls move. Some walls are "loose" (ShowroomMaze.loose) and flip between solid
##     and doorway while nobody is looking (try_shift). The maze always stays connected.
##   - phones (ShowroomPhone): the area's rule (PhoneRule) rings one; the player answers it.
##   - the same office three times: three offices share one dressing, down to the mug.
##   - exit signs that point at walls; an Employee of the Week board that changes its mind.
##
## Layout, in this node's space: cells COLS x ROWS, cell (c, r) centred at cell_center().
## The entrance is in the south wall (+Z) of cell ENTRY_CELL. Parts go back to the Workshop
## Chute by hand or Gofer; there is no hub here.

const ORIGIN := Vector3(-300, 0, -300)
const CELL := 8.0
const COLS := 6
const ROWS := 5
const HEIGHT := 3.0
const WALL := 0.16
const DOOR_W := 1.8
const DOOR_H := 2.4
const ENTRY_CELL := Vector2i(2, 4)
## Cells with a car on a plinth, in bay order.
const CAR_CELLS: Array[Vector2i] = [Vector2i(1, 3), Vector2i(3, 3), Vector2i(0, 1), Vector2i(2, 2),
	Vector2i(4, 1), Vector2i(5, 3), Vector2i(1, 0), Vector2i(3, 0)]
## Cells with a sales office (desk, phone). The first three share a dressing.
const OFFICE_CELLS: Array[Vector2i] = [Vector2i(0, 2), Vector2i(4, 2), Vector2i(2, 0), Vector2i(0, 4),
	Vector2i(5, 1), Vector2i(4, 4), Vector2i(5, 0)]
const SAME_OFFICE := 3
const PLINTH_R := 3.1
const PLINTH_H := 0.14
## Untouched display cars turn this fast (rad/s) while the player is further than this.
const TURN_SPEED := 0.08
const TURN_CLEAR := 7.0
const COLORS := [Color(0.62, 0.12, 0.1), Color(0.9, 0.88, 0.82), Color(0.12, 0.2, 0.42), Color(0.1, 0.1, 0.11),
	Color(0.7, 0.7, 0.72), Color(0.2, 0.36, 0.22), Color(0.75, 0.55, 0.12)]
const GRADE := {"shadow_tone": Vector3(1.0, 0.92, 0.7), "highlight_tone": Vector3(1.06, 1.0, 0.78),
	"saturation": 0.75, "contrast": 1.04}

var maze: ShowroomMaze
var phones: Array = []  # of ShowroomPhone
var cell_lights: Dictionary = {}  # Vector2i -> Array[OmniLight3D]
var eotw: MeshInstance3D
var eotw_wrong := false
## Edge key -> the Node3D holding that wall's pieces (rebuilt when the wall flips).
var _wall_nodes: Dictionary = {}
var _mats := {}
var _turning: Array[bool] = []


func _init() -> void:
	area_id = &"showroom"
	display_name = "Showroom"
	stat_prefix = "show"
	origin = ORIGIN
	extent = Vector2(COLS * CELL / 2.0 + 1.0, ROWS * CELL / 2.0 + 1.0)
	key_id = &"showroom_key"
	car_mix = {&"demo_saloon": 0.6, &"demo_ute": 0.4}
	car_colors = COLORS
	respawn_delay_base = 12.0
	respawn_upgrade = &"showroom_plinths"
	var e := entry_point()
	arrive_pos = e + Vector3(0, 0.1, -1.5)
	arrive_yaw = 0.0
	grade = GRADE
	# Hub framework: the doorway in the south wall, -Z of the basis pointing out (south).
	if &"entrance" in self:
		set(&"entrance", Transform3D(Basis(Vector3.UP, PI), e))
	if &"entrance_turn" in self:
		set(&"entrance_turn", 1.0)
	if &"bounds" in self:
		set(&"bounds", Rect2(ORIGIN.x - extent.x, ORIGIN.z - extent.y, extent.x * 2.0, extent.y * 2.0 + 12.0))
	maze = ShowroomMaze.new(COLS, ROWS, hash(&"showroom"), [ENTRY_CELL] as Array[Vector2i])
	for c in CAR_CELLS:
		bays.append({"pos": cell_center(c) + Vector3(0, PLINTH_H, 0), "yaw": 0.0})
		_turning.append(true)


static func cell_center(c: Vector2i) -> Vector3:
	return Vector3((c.x - (COLS - 1) / 2.0) * CELL, 0, (c.y - (ROWS - 1) / 2.0) * CELL)


## The doorway in the south wall, at floor level (area space).
static func entry_point() -> Vector3:
	return cell_center(ENTRY_CELL) + Vector3(0, 0, CELL / 2.0)


## Which cell an area-space point is in (clamped to the grid).
static func cell_at_local(l: Vector3) -> Vector2i:
	var cx := int(floor(l.x / CELL + COLS / 2.0))
	var cz := int(floor(l.z / CELL + ROWS / 2.0))
	return Vector2i(clampi(cx, 0, COLS - 1), clampi(cz, 0, ROWS - 1))


func cell_at(world_pos: Vector3) -> Vector2i:
	return cell_at_local(to_local(world_pos))


func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.2, 0.17, 0.08)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.75, 0.45)
	e.ambient_light_energy = 0.35
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.0
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color(0.42, 0.36, 0.17)
	e.fog_density = 1.0
	e.fog_depth_begin = 5.0
	e.fog_depth_end = 30.0
	e.fog_depth_curve = 1.3
	return e


func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match key:
		"carpet": m = Art.make("carpet", Color(1, 1, 1), {"scale": 0.5, "world": true, "rough": 1.0, "spec": 0.05})
		"wall": m = Art.make("wallpaper", Color(1, 1, 1), {"scale": 0.5, "world": true, "rough": 0.9, "spec": 0.1})
		"skirting": m = Art.paint(Color(0.55, 0.47, 0.3), "painted_metal", 3.0)
		"ceiling": m = Art.make("ceiling_panel", Color(1, 1, 1), {"scale": 1.0 / 0.6, "world": true, "rough": 0.9})
		"panel": m = Art.surface("tube", Color(1.0, 0.96, 0.78))
		"plinth": m = Art.make("steel", Color(0.82, 0.8, 0.76), {"scale": 1.0, "metal": 0.4, "rough": 0.3, "spec": 0.7})
		"desk": m = Art.surface("wood", Color(0.62, 0.5, 0.36))
		"glass":
			var g := StandardMaterial3D.new()
			g.albedo_color = Color(0.7, 0.8, 0.75, 0.22)
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.roughness = 0.05
			g.metallic_specular = 1.0
			m = g
		"phone": m = Art.surface("plastic_dark")
		"exit": m = Art.make("exit_sign", Color.WHITE, {"uv": true, "emit": Color(0.6, 1.0, 0.7), "emit_energy": 1.4, "emit_tex": true})
		"eotw_you": m = Art.make("eotw_you", Color.WHITE, {"uv": true})
		"eotw_other": m = Art.make("eotw_other", Color.WHITE, {"uv": true})
		"sign": m = Art.make("showroom_sign", Color.WHITE, {"uv": true})
		"mug": m = Art.paint(Color(0.85, 0.85, 0.8), "painted_metal", 4.0)
		"paper": m = Greybox.mat(Color(0.92, 0.9, 0.84), 0.0, false)
		"plant": m = Art.paint(Color(0.2, 0.36, 0.16), "seat_fabric", 3.0)
		"cooler": m = Art.paint(Color(0.88, 0.88, 0.86), "painted_metal", 2.0)
		"water":
			var w := StandardMaterial3D.new()
			w.albedo_color = Color(0.4, 0.6, 0.85, 0.5)
			w.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m = w
	_mats[key] = m
	return m


# --- Build ------------------------------------------------------------------------------

func _build() -> void:
	for r in ROWS:
		for c in COLS:
			_build_cell(Vector2i(c, r))
	_build_outer_walls()
	for k in maze.edges:
		_build_edge(k)
	for i in CAR_CELLS.size():
		_build_plinth(CAR_CELLS[i])
	for i in OFFICE_CELLS.size():
		_build_office(OFFICE_CELLS[i], 7 if i < SAME_OFFICE else 100 + i)
	_build_empty_rooms()
	_build_signs()


## Floor, ceiling and lights for one cell. Split per cell so no mesh has more lights on it
## than the Compatibility renderer allows.
func _build_cell(c: Vector2i) -> void:
	var p := cell_center(c)
	var floor := Art.solid(self, p + Vector3(0, -0.1, 0), Vector3(CELL, 0.2, CELL), _mat("carpet"))
	floor.name = "Floor_%d_%d" % [c.x, c.y]
	Art.box(self, p + Vector3(0, HEIGHT + 0.05, 0), Vector3(CELL, 0.1, CELL), _mat("ceiling"))
	var lights: Array[OmniLight3D] = []
	for off in [Vector3(-2, 0, -2), Vector3(2, 0, 2)]:
		var panel := Art.box(self, p + off + Vector3(0, HEIGHT - 0.01, 0), Vector3(1.2, 0.02, 0.6), _mat("panel"))
		var l := OmniLight3D.new()
		l.position = p + off + Vector3(0, HEIGHT - 0.35, 0)
		l.light_color = Color(1.0, 0.94, 0.72)
		l.light_energy = 0.75
		l.omni_range = 7.5
		l.omni_attenuation = 1.3
		l.add_to_group(&"area_lights")
		l.set_meta(&"fixture_meshes", [panel])
		add_child(l)
		lights.append(l)
	cell_lights[c] = lights


func _build_outer_walls() -> void:
	var hx := COLS * CELL / 2.0
	var hz := ROWS * CELL / 2.0
	var e := entry_point()
	# North, east, west: solid. South: solid apart from the entrance doorway.
	_wall_segment(Vector3(0, 0, -hz), COLS * CELL, true)
	_wall_segment(Vector3(-hx, 0, 0), ROWS * CELL, false)
	_wall_segment(Vector3(hx, 0, 0), ROWS * CELL, false)
	var left := (e.x - DOOR_W / 2.0) - (-hx)
	var right := hx - (e.x + DOOR_W / 2.0)
	_wall_segment(Vector3(-hx + left / 2.0, 0, hz), left, true)
	_wall_segment(Vector3(hx - right / 2.0, 0, hz), right, true)
	Art.solid(self, Vector3(e.x, (DOOR_H + HEIGHT) / 2.0, hz), Vector3(DOOR_W, HEIGHT - DOOR_H, WALL), _mat("wall"))


## A straight piece of wall centred at `center`, `length` long, along X (or Z).
func _wall_segment(center: Vector3, length: float, along_x: bool, parent: Node3D = null) -> void:
	if length <= 0.01:
		return
	var host := parent if parent else self
	var size := Vector3(length, HEIGHT, WALL) if along_x else Vector3(WALL, HEIGHT, length)
	Art.solid(host, center + Vector3(0, HEIGHT / 2.0, 0), size, _mat("wall"))
	var sk := Vector3(length, 0.12, WALL + 0.03) if along_x else Vector3(WALL + 0.03, 0.12, length)
	Art.box(host, center + Vector3(0, 0.06, 0), sk, _mat("skirting"))


## Builds (or rebuilds) one inner wall from its state in the maze.
func _build_edge(k: Vector3i) -> void:
	if _wall_nodes.has(k):
		var old: Node3D = _wall_nodes[k]
		old.queue_free()
		remove_child(old)
	var holder := Node3D.new()
	holder.name = "Wall_%d_%d_%d" % [k.x, k.y, k.z]
	add_child(holder)
	_wall_nodes[k] = holder
	var state: int = maze.edges[k]
	if state == ShowroomMaze.OPEN:
		return
	var a := Vector2i(k.x, k.y)
	var vertical: bool = k.z == 0  # wall between (c, r) and (c+1, r), running along Z
	var center := cell_center(a) + (Vector3(CELL / 2.0, 0, 0) if vertical else Vector3(0, 0, CELL / 2.0))
	if state == ShowroomMaze.SOLID:
		_wall_segment(center, CELL, not vertical, holder)
		return
	# A doorway in the middle (offset a little per wall so the rooms don't line up).
	var off := (posmod(k.x * 7 + k.y * 13 + k.z * 3, 5) - 2) * 0.6
	var side := (CELL - DOOR_W) / 2.0
	var l1 := side + off
	var l2 := side - off
	var axis := Vector3(0, 0, 1) if vertical else Vector3(1, 0, 0)
	_wall_segment(center - axis * (CELL / 2.0 - l1 / 2.0), l1, not vertical, holder)
	_wall_segment(center + axis * (CELL / 2.0 - l2 / 2.0), l2, not vertical, holder)
	var lintel := Vector3(DOOR_W, HEIGHT - DOOR_H, WALL) if not vertical else Vector3(WALL, HEIGHT - DOOR_H, DOOR_W)
	Art.solid(holder, center + axis * off + Vector3(0, (DOOR_H + HEIGHT) / 2.0, 0), lintel, _mat("wall"))


func _build_plinth(c: Vector2i) -> void:
	var p := cell_center(c)
	Art.cylinder(self, p + Vector3(0, PLINTH_H / 2.0, 0), PLINTH_R, PLINTH_H, _mat("plinth"), 24)
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.position = p + Vector3(0, PLINTH_H / 2.0, 0)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = PLINTH_R
	shape.height = PLINTH_H
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	# A price stand by the plinth, the price crossed out and written smaller underneath.
	var stand := p + Vector3(PLINTH_R + 0.5, 0, 1.6)
	Art.cylinder(self, stand + Vector3(0, 0.55, 0), 0.03, 1.1, Art.surface("steel"), 6)
	Art.box(self, stand + Vector3(0, 1.15, 0), Vector3(0.04, 0.3, 0.42), _mat("paper"))
	var lab := Greybox.label(self, "DRIVE AWAY", stand + Vector3(0.03, 1.22, 0), 0.0025, Color(0.6, 0.1, 0.08), 32)
	lab.rotation.y = PI / 2
	var lab2 := Greybox.label(self, "NO DEPOSIT", stand + Vector3(0.03, 1.1, 0), 0.002, Color(0.1, 0.1, 0.1), 32)
	lab2.rotation.y = PI / 2


func _build_office(c: Vector2i, seed: int) -> void:
	var p := cell_center(c)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var yaw := float(rng.randi() % 4) * PI / 2.0
	var b := Basis(Vector3.UP, yaw)
	var desk := p + b * Vector3(0, 0, -1.6)
	var turned := absf(sin(yaw)) > 0.5
	Art.solid(self, desk + Vector3(0, 0.72, 0), _rot_size(Vector3(1.8, 0.05, 0.8), turned), _mat("desk"))
	for sx in [-0.8, 0.8]:
		Art.box(self, desk + b * Vector3(sx, 0.36, 0), _rot_size(Vector3(0.05, 0.72, 0.7), turned), _mat("desk"))
	# Monitor, keyboard, a mug, a sticky note.
	Art.box(self, desk + b * Vector3(-0.3, 0.95, -0.2), _rot_size(Vector3(0.45, 0.35, 0.05), turned), Art.surface("plastic_dark"))
	Art.box(self, desk + b * Vector3(-0.3, 0.76, 0.15), _rot_size(Vector3(0.4, 0.02, 0.14), turned), Art.surface("plastic_dark"))
	Art.cylinder(self, desk + b * Vector3(0.35 + rng.randf_range(-0.05, 0.05), 0.8, 0.1), 0.045, 0.1, _mat("mug"), 8)
	Art.box(self, desk + b * Vector3(-0.05, 0.751, 0.25), Vector3(0.08, 0.002, 0.08), Greybox.mat(Color(0.95, 0.85, 0.3), 0.0, false))
	# Chair.
	var chair := p + b * Vector3(0, 0, -0.6)
	Art.box(self, chair + Vector3(0, 0.45, 0), Vector3(0.5, 0.08, 0.5), Art.surface("seat"))
	Art.box(self, chair + b * Vector3(0, 0.8, 0.24), _rot_size(Vector3(0.5, 0.6, 0.06), turned), Art.surface("seat"))
	Art.cylinder(self, chair + Vector3(0, 0.22, 0), 0.03, 0.44, Art.surface("steel"), 6)
	# Filing cabinet in a corner.
	Art.solid(self, p + b * Vector3(2.9, 0.65, -3.3), Vector3(0.5, 1.3, 0.6), Art.paint(Color(0.5, 0.5, 0.46), "painted_metal", 3.0))
	# The phone, with its lamp.
	var phone := ShowroomPhone.new()
	phone.name = "Phone_%d_%d" % [c.x, c.y]
	phone.cell = c
	phone.mats = {"phone": _mat("phone")}
	add_child(phone)
	phone.position = desk + b * Vector3(0.55, 0.75, -0.15)
	phone.rotation.y = yaw
	phones.append(phone)


static func _rot_size(size: Vector3, turned: bool) -> Vector3:
	return Vector3(size.z, size.y, size.x) if turned else size


## Empty rooms get one lonely thing each, or nothing.
func _build_empty_rooms() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for r in ROWS:
		for c in COLS:
			var cell := Vector2i(c, r)
			if cell in CAR_CELLS or cell in OFFICE_CELLS or cell == ENTRY_CELL:
				continue
			var p := cell_center(cell) + Vector3(rng.randf_range(-2.0, 2.0), 0, rng.randf_range(-2.0, 2.0))
			match rng.randi() % 5:
				0:  # water cooler
					Art.solid(self, p + Vector3(0, 0.5, 0), Vector3(0.36, 1.0, 0.36), _mat("cooler"))
					Art.cylinder(self, p + Vector3(0, 1.22, 0), 0.15, 0.44, _mat("water"), 10)
				1:  # potted plant
					Art.cylinder(self, p + Vector3(0, 0.22, 0), 0.22, 0.44, Art.surface("plastic_dark"), 8)
					Art.cylinder(self, p + Vector3(0, 0.85, 0), 0.4, 0.9, _mat("plant"), 7, Vector3.ZERO, 0.08)
				2:  # one chair, facing the wall
					Art.box(self, p + Vector3(0, 0.45, 0), Vector3(0.5, 0.08, 0.5), Art.surface("seat"))
					Art.box(self, p + Vector3(0, 0.8, 0.24), Vector3(0.5, 0.6, 0.06), Art.surface("seat"))
				_:
					pass


func _build_signs() -> void:
	var e := entry_point()
	# The rules sign and the Employee of the Week board, either side of the entrance.
	Art.quad(self, e + Vector3(-2.2, 1.6, -WALL / 2.0 - 0.01), Vector2(0.9, 0.6), _mat("sign"), Vector3(0, PI, 0))
	eotw = Art.quad(self, e + Vector3(2.0, 1.6, -WALL / 2.0 - 0.01), Vector2(0.55, 0.7), _mat("eotw_you"), Vector3(0, PI, 0))
	# The one real exit sign: over the way back.
	_exit_sign(e + Vector3(0, DOOR_H + 0.25, -WALL / 2.0 - 0.02), PI)
	# The others point at walls. Over solid stretches, at the ends of corridors.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for k in maze.edges:
		if maze.edges[k] != ShowroomMaze.SOLID or rng.randf() > 0.6:
			continue
		var a := Vector2i(k.x, k.y)
		var vertical: bool = k.z == 0
		var center := cell_center(a) + (Vector3(CELL / 2.0, 0, 0) if vertical else Vector3(0, 0, CELL / 2.0))
		var face := Vector3(-1, 0, 0) if vertical else Vector3(0, 0, -1)
		_exit_sign(center + face * (WALL / 2.0 + 0.02) + Vector3(0, 2.4, 0), atan2(face.x, face.z))
	# Glimpse spots for the director: far corners.
	for c in [Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 4), Vector2i(0, 3)]:
		var m := Marker3D.new()
		m.position = cell_center(c) + Vector3(0, 0, -2.5)
		m.add_to_group(&"glimpse_spots")
		add_child(m)


func _exit_sign(pos: Vector3, yaw: float) -> void:
	Art.quad(self, pos, Vector2(0.5, 0.19), _mat("exit"), Vector3(0, yaw, 0))


# --- Doors (until the Workshop hub's passages land) ------------------------------------

## A door on the Workshop's left wall (hub slot z = 5.5) and one back, both with a fade.
## Workshop._add_areas calls this while areas still use AreaDoor.
func build_temp_doors() -> void:
	var into := AreaDoor.new()
	into.name = "ShowroomDoor"
	into.workshop = workshop
	into.key_id = key_id
	into.label_text = "SHOWROOM"
	into.locked_text = "Locked. The key is in the catalogue once the Back Lot's done."
	into.leaf_color = Color(0.7, 0.6, 0.3)
	into.arrive_event = "enter_showroom"
	workshop.add_child(into)
	into.position = Vector3(-9.97, 0, 5.5)
	into.rotation.y = PI / 2
	into.target_pos = to_global(arrive_pos)
	into.target_yaw = arrive_yaw
	var back := AreaDoor.new()
	back.name = "ShowroomBackDoor"
	back.workshop = workshop
	back.label_text = "WORKSHOP"
	back.leaf_color = Color(0.7, 0.6, 0.3)
	add_child(back)
	back.position = entry_point() + Vector3(0, 0, -0.1)
	back.rotation.y = PI
	back.target_pos = workshop.to_global(Vector3(-8.6, 0.1, 5.5))
	back.target_yaw = -PI / 2


# --- Cars on plinths ----------------------------------------------------------------------

func _on_car_spawned(_car: Car, bay: int) -> void:
	_turning[bay] = true


func _process(delta: float) -> void:
	if workshop == null or workshop.player == null:
		return
	var pp := workshop.player.global_position
	for i in bays.size():
		var car: Car = cars[i]
		if car == null or not is_instance_valid(car) or not _turning[i]:
			continue
		if _car_touched(car):
			_turning[i] = false
			continue
		if car.global_position.distance_to(pp) < TURN_CLEAR:
			continue
		bays[i].yaw = wrapf(bays[i].yaw + TURN_SPEED * delta, -PI, PI)
		car.rotation.y = bays[i].yaw


func _car_touched(car: Car) -> bool:
	if not car.removed.is_empty():
		return true
	for p in car.parts.values():
		for b in p.bolts:
			if b.removed or b.progress > 0.0:
				return true
	return false


# --- Moving walls -------------------------------------------------------------------------

## Tries to flip one loose wall that nobody can see. Returns the edge flipped, or null.
## `force_near` picks a wall close to the player (behind them) for the director's scare.
func try_shift(force_near := false) -> Variant:
	var p := workshop.player if workshop else null
	var candidates := maze.loose.duplicate()
	candidates.shuffle()
	if force_near and p:
		candidates.sort_custom(func(a, b): return _edge_center(a).distance_to(p.global_position) < _edge_center(b).distance_to(p.global_position))
	for k in candidates:
		if not _can_flip(k):
			continue
		var to := ShowroomMaze.DOOR if maze.edges[k] == ShowroomMaze.SOLID else ShowroomMaze.SOLID
		if not maze.set_edge_if_connected(k, to):
			continue
		_build_edge(k)
		return k
	return null


func _edge_center(k: Vector3i) -> Vector3:
	var vertical: bool = k.z == 0
	var c := cell_center(Vector2i(k.x, k.y)) + (Vector3(CELL / 2.0, 0, 0) if vertical else Vector3(0, 0, CELL / 2.0))
	return to_global(c)


## A wall can flip when no one is near it or looking at it, and nothing is in the doorway.
func _can_flip(k: Vector3i) -> bool:
	var c := _edge_center(k)
	var p := workshop.player if workshop else null
	if p:
		var d := c.distance_to(p.global_position)
		if d < 4.5:
			return false
		if p.camera and d < 26.0:
			var to := (c + Vector3.UP * 1.2 - p.camera.global_position).normalized()
			if (-p.camera.global_basis.z).dot(to) > 0.25:
				return false
	for g in get_tree().get_nodes_in_group(&"gofers"):
		if g is Node3D and g.global_position.distance_to(c) < 3.0:
			return false
	for part in get_tree().get_nodes_in_group(&"loose_parts"):
		if part is Node3D and part.global_position.distance_to(c) < 1.5:
			return false
	return true


# --- Gofer routing --------------------------------------------------------------------------

## Through the doorways, cell by cell (BFS over the maze), then to the destination.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var a := cell_at(from)
	var b := cell_at(dest)
	var path := maze.path(a, b)
	for i in range(1, path.size()):
		out.append(to_global(_door_between(path[i - 1], path[i])) * Vector3(1, 0, 1))
		out.append(to_global(cell_center(path[i])) * Vector3(1, 0, 1))
	if not out.is_empty():
		out.pop_back()
	out.append(dest * Vector3(1, 0, 1))
	return out


## The middle of the doorway between two neighbouring cells (area space).
func _door_between(a: Vector2i, b: Vector2i) -> Vector3:
	var k := ShowroomMaze.edge_key(a, b)
	var vertical: bool = k.z == 0
	var center := cell_center(Vector2i(k.x, k.y)) + (Vector3(CELL / 2.0, 0, 0) if vertical else Vector3(0, 0, CELL / 2.0))
	if maze.edges.get(k, ShowroomMaze.OPEN) == ShowroomMaze.DOOR:
		var off := (posmod(k.x * 7 + k.y * 13 + k.z * 3, 5) - 2) * 0.6
		center += (Vector3(0, 0, 1) if vertical else Vector3(1, 0, 0)) * off
	return center


# --- The Employee of the Week ----------------------------------------------------------------

func set_eotw_wrong(on: bool) -> void:
	eotw_wrong = on
	if eotw:
		eotw.material_override = _mat("eotw_other" if on else "eotw_you")


## Where the backrooms pockets may cut a doorway (LiminalLook): only the outer walls (the
## inner ones move and are rebuilt), and not the entrance wall.
func liminal_ok(local_pos: Vector3) -> bool:
	var hx := COLS * CELL / 2.0
	var hz := ROWS * CELL / 2.0
	var on_outer := absf(absf(local_pos.x) - hx) < 1.0 or absf(local_pos.z + hz) < 1.0
	return on_outer


# --- Save -------------------------------------------------------------------------------------

func _save_extra() -> Dictionary:
	var walls := {}
	for k in maze.loose:
		walls["%d,%d,%d" % [k.x, k.y, k.z]] = maze.edges[k]
	return {"walls": walls}


func _restore_extra(d: Dictionary) -> void:
	var walls: Dictionary = d.get("walls", {})
	var before := maze.edges.duplicate()
	for key in walls:
		var parts: PackedStringArray = String(key).split(",")
		if parts.size() != 3:
			continue
		var k := Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
		if maze.loose.has(k):
			maze.edges[k] = int(walls[key])
	if not maze.all_connected():
		maze.edges = before
	for k in maze.loose:
		_build_edge(k)
