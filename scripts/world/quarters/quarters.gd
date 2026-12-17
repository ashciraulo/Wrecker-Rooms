class_name Quarters
extends WreckArea
## Area 5: the Staff Quarters. Locker rooms, showers and dormitories for a staff far bigger
## than one workshop. A long locker corridor runs north from the entrance, with three rooms
## either side of it:
##
##   west                      corridor      east
##   Showers (pool)               |          Laundry                  z -36 .. -18
##   Dorm A (bunks)               |          Dorm B (bunks)           z -18 .. 0
##   Locker room (1 car)          |          Canteen (1 car)          z   0 .. 18
##                              lobby, entrance in the south wall       z  18 .. 24
##
## Past z = -36 the corridor keeps going north into fog, lockers on both sides. Walk it
## forwards and it never ends: past LOOP_WRAP you are carried back LOOP_SHIFT metres onto an
## identical stretch. Walk it backwards (facing south, moving north) and it lets you through
## to a small room at the end, where the Auditor left a note.
##
## Also: painted numbered spots on the floor for roll call (RollCallRule), a locker with
## "YOURS" on it, and a head-count board that always counts one more than there are bunks.

const ORIGIN := Vector3(300, 0, -300)
const HEIGHT := 3.0
const WALL := 0.2
const CORR := 1.6            # corridor half-width
const ROOM_X := 23.6         # rooms run from the corridor wall out to here
const ROWS_Z := [[0.0, 18.0], [-18.0, 0.0], [-36.0, -18.0]]
const LOBBY_Z := 24.0
const DOOR_W := 3.0
const DOOR_H := 2.4
## The endless corridor: lockers repeat every LOOP_PERIOD metres. Walking north past
## LOOP_WRAP sends you back LOOP_SHIFT (a whole number of periods).
const LOOP_START := -36.0
const LOOP_PERIOD := 12.0
const LOOP_WRAP := -66.0
const LOOP_SHIFT := 24.0
const LOOP_END := -108.0
const END_ROOM := Vector2(-114.0, -108.0)  # z range of the room at the end
const POOL := Rect2(-22.6, -34.6, 18.0, 13.2)   # x, z, w, d in area space
const WATER_Y := 0.32
const COLORS := [Color(0.3, 0.32, 0.36), Color(0.48, 0.44, 0.36), Color(0.22, 0.3, 0.26), Color(0.55, 0.53, 0.5),
	Color(0.4, 0.18, 0.16), Color(0.26, 0.28, 0.38)]
const GRADE := {"shadow_tone": Vector3(0.82, 0.95, 0.88), "highlight_tone": Vector3(0.96, 1.04, 1.0),
	"saturation": 0.78, "contrast": 1.06}
const LOCKER_GREEN := Color(0.33, 0.47, 0.36)
## Bays: (pos, yaw), cars face +X in car space. The locker room and the canteen.
const BAYS := [[Vector3(-12.6, 0, 9.0), 0.0], [Vector3(13.0, 0, 9.0), PI]]
## The corridor's doorways (z), the same on both sides.
const CORR_DOORS := [9.0, -9.0, -27.0]

## Roll-call spots, area space, each with its number. Built by _build_spots.
var spots: Array = []  # of {"pos": Vector3, "n": int}
var room_lights: Dictionary = {}  # room name -> Array[OmniLight3D]
var your_locker: Node3D
var headcount_label: Label3D
var loops := 0
var _mats := {}
var _spot_n := 1


func _init() -> void:
	area_id = &"quarters"
	display_name = "Staff Quarters"
	stat_prefix = "quarters"
	origin = ORIGIN
	extent = Vector2(ROOM_X + 1.0, -END_ROOM.x + 2.0)
	key_id = &"quarters_key"
	car_mix = {&"staff_saloon": 0.55, &"staff_ute": 0.45}
	car_colors = COLORS
	respawn_delay_base = 12.0
	respawn_upgrade = &"night_porters"
	arrive_pos = Vector3(0, 0.1, LOBBY_Z - 1.5)
	arrive_yaw = 0.0
	grade = GRADE
	arrive_event = "enter_quarters"
	entrance = Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, LOBBY_Z + WALL / 2.0))
	bounds = Rect2(ORIGIN.x - extent.x, ORIGIN.z + END_ROOM.x - 2.0, extent.x * 2.0, LOBBY_Z - END_ROOM.x + 14.0)
	# Bays: (pos, yaw). Cars face +X in car space.
	# Two cars, in the first rooms off the corridor (Ash, 2026-12-17: no area needs more than
	# two; the rest of the Quarters stays empty).
	for b in BAYS:
		bays.append({"pos": b[0], "yaw": b[1]})


func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.04, 0.06, 0.05)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.72, 0.66)
	e.ambient_light_energy = 0.42
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color(0.16, 0.22, 0.2)
	e.fog_density = 1.0
	e.fog_depth_begin = 6.0
	e.fog_depth_end = 28.0
	e.fog_depth_curve = 1.3
	return e


func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match key:
		"wall": m = Art.surface("wall", Color(0.78, 0.8, 0.72))
		"wall_low": m = Art.surface("wall_lower", Color(0.3, 0.42, 0.34))
		"floor": m = Art.make("linoleum", Color(1, 1, 1), {"scale": 0.5, "world": true, "rough": 0.5, "spec": 0.4})
		"tile_wall": m = Art.make("tile_wall", Color(0.75, 0.88, 0.95), {"scale": 0.5, "world": true, "rough": 0.3, "spec": 0.6})
		"tile_floor": m = Art.make("tile_floor", Color(0.7, 0.85, 0.95), {"scale": 0.5, "world": true, "rough": 0.2, "spec": 0.7})
		"ceiling": m = Art.surface("ceiling", Color(0.7, 0.72, 0.68))
		"tube": m = Art.surface("tube", Color(0.85, 1.0, 0.92))
		"locker":
			m = Art.make("locker", LOCKER_GREEN, {"uv": true, "mask": true, "rough": 0.6, "spec": 0.35})
		"locker_side": m = Art.paint(LOCKER_GREEN, "painted_metal", 3.0)
		"bunk": m = Art.paint(Color(0.3, 0.32, 0.34), "painted_metal", 3.0)
		"mattress": m = Art.surface("seat", Color(0.7, 0.68, 0.6))
		"blanket": m = Art.make("blanket", Color(1, 1, 1), {"scale": 1.2})
		"water":
			var w := StandardMaterial3D.new()
			w.albedo_color = Color(0.25, 0.55, 0.7, 0.55)
			w.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			w.roughness = 0.05
			w.metallic_specular = 1.0
			w.emission_enabled = true
			w.emission = Color(0.1, 0.3, 0.4)
			w.emission_energy_multiplier = 0.3
			m = w
		"spot": m = Greybox.mat(Color(0.95, 0.78, 0.15), 0.0, false)
		"table": m = Art.surface("wood", Color(0.7, 0.66, 0.6))
		"machine": m = Art.paint(Color(0.88, 0.88, 0.86), "painted_metal", 2.0)
		"vending": m = Art.paint(Color(0.6, 0.12, 0.1), "painted_metal", 2.0)
		"glass_dark": m = Greybox.mat(Color(0.05, 0.08, 0.1), 0.2, false)
		"sign": m = Art.make("roll_call_sign", Color.WHITE, {"uv": true})
	_mats[key] = m
	return m


# --- Build --------------------------------------------------------------------------------

func _build() -> void:
	_build_shell()
	_build_corridor()
	_build_loop()
	_build_locker_room()
	_build_dorm(-1.0, ROWS_Z[1], "dorm_a")
	_build_dorm(1.0, ROWS_Z[1], "dorm_b")
	_build_showers()
	_build_canteen()
	_build_laundry()
	_build_spots()
	_build_signs()


## A floor slab, ceiling slab and lights for one rectangle (x0..x1, z0..z1).
func _slab(x0: float, x1: float, z0: float, z1: float, floor_mat: Material, room: String, lights_x: Array, lights_z: Array) -> void:
	var c := Vector3((x0 + x1) / 2.0, 0, (z0 + z1) / 2.0)
	var s := Vector3(x1 - x0, 0, z1 - z0)
	Art.solid(self, c + Vector3(0, -0.1, 0), Vector3(s.x, 0.2, s.z), floor_mat)
	Art.box(self, c + Vector3(0, HEIGHT + 0.1, 0), Vector3(s.x, 0.2, s.z), _mat("ceiling"))
	var list: Array = room_lights.get(room, [])
	for lx in lights_x:
		for lz in lights_z:
			var m := Art.box(self, Vector3(lx, HEIGHT - 0.03, lz), Vector3(0.14, 0.05, 1.6), _mat("tube"))
			var l := OmniLight3D.new()
			l.position = Vector3(lx, HEIGHT - 0.4, lz)
			l.light_color = Color(0.85, 1.0, 0.92)
			l.light_energy = 1.0
			l.omni_range = 8.0
			l.omni_attenuation = 1.3
			l.add_to_group(&"area_lights")
			l.set_meta(&"fixture_meshes", [m])
			add_child(l)
			list.append(l)
	room_lights[room] = list


func _wall(center: Vector3, size: Vector3, tiled := false) -> void:
	Art.solid(self, center, size, _mat("tile_wall") if tiled else _mat("wall"))
	# The green lower band only on pieces that reach the floor: never across a doorway
	# under a lintel.
	if not tiled and center.y - size.y / 2.0 < 0.05:
		var band := size + Vector3(0.04 if size.x < 1.0 else 0.0, 0, 0.04 if size.z < 1.0 else 0.0)
		band.y = 1.1
		Art.box(self, Vector3(center.x, 0.55, center.z), band, _mat("wall_low"))


## A wall along Z at x, from z0 to z1, with doorways (z centres) cut in it.
func _wall_z(x: float, z0: float, z1: float, doors: Array = [], tiled := false) -> void:
	var cuts := doors.duplicate()
	cuts.sort()
	var at := z0
	for dz in cuts:
		var a: float = dz - DOOR_W / 2.0
		if a > at:
			_wall(Vector3(x, HEIGHT / 2.0, (at + a) / 2.0), Vector3(WALL, HEIGHT, a - at), tiled)
		_wall(Vector3(x, (DOOR_H + HEIGHT) / 2.0, dz), Vector3(WALL, HEIGHT - DOOR_H, DOOR_W), tiled)
		at = dz + DOOR_W / 2.0
	if z1 > at:
		_wall(Vector3(x, HEIGHT / 2.0, (at + z1) / 2.0), Vector3(WALL, HEIGHT, z1 - at), tiled)


func _wall_x(z: float, x0: float, x1: float, tiled := false) -> void:
	_wall(Vector3((x0 + x1) / 2.0, HEIGHT / 2.0, z), Vector3(x1 - x0, HEIGHT, WALL), tiled)


func _build_shell() -> void:
	# Outer walls of the rooms block, and the walls between rooms.
	_wall_z(-ROOM_X, LOOP_START, LOBBY_Z)
	_wall_z(ROOM_X, LOOP_START, LOBBY_Z)
	_wall_x(LOOP_START, -ROOM_X, -CORR)
	_wall_x(LOOP_START, CORR, ROOM_X)
	for zr in [0.0, -18.0]:
		_wall_x(zr, -ROOM_X, -CORR, zr == -18.0)
		_wall_x(zr, CORR, ROOM_X)
	_wall_x(18.0, -ROOM_X, -CORR)
	_wall_x(18.0, CORR, ROOM_X)
	# Lobby: the south wall with the entrance gap, and the lobby's side walls.
	_wall_x(LOBBY_Z, -ROOM_X, -AreaDoor.DOORWAY_W / 2.0)
	_wall_x(LOBBY_Z, AreaDoor.DOORWAY_W / 2.0, ROOM_X)
	_wall(Vector3(0, (AreaDoor.DOORWAY_H + HEIGHT) / 2.0, LOBBY_Z), Vector3(AreaDoor.DOORWAY_W, HEIGHT - AreaDoor.DOORWAY_H, WALL))
	_slab(-ROOM_X, ROOM_X, 18.0, LOBBY_Z, _mat("floor"), "lobby", [-12.0, 0.0, 12.0], [21.0])


func _build_corridor() -> void:
	var doors := CORR_DOORS
	_wall_z(-CORR, LOOP_START, 18.0, doors)
	_wall_z(CORR, LOOP_START, 18.0, doors)
	var z := 18.0
	while z > LOOP_START:
		_slab(-CORR, CORR, z - 6.0, z, _mat("floor"), "corridor", [0.0], [z - 3.0])
		z -= 6.0
	# Lockers along the corridor walls between the doorways.
	for side in [-1.0, 1.0]:
		for seg in [[9.0 + DOOR_W / 2.0 + 0.3, 18.0 - 0.5], [-9.0 + DOOR_W / 2.0 + 0.3, 9.0 - DOOR_W / 2.0 - 0.3],
				[-27.0 + DOOR_W / 2.0 + 0.3, -9.0 - DOOR_W / 2.0 - 0.3], [LOOP_START + 0.3, -27.0 - DOOR_W / 2.0 - 0.3]]:
			_locker_row(Vector3(side * (CORR - 0.28), 0, 0), seg[0], seg[1], -side)


## A row of lockers along Z from z0 to z1 at x, doors facing `face` (+1: +X, -1: -X).
func _locker_row(at: Vector3, z0: float, z1: float, face: float, parent: Node3D = null) -> void:
	var host := parent if parent else self
	var z := minf(z0, z1) + 0.3
	while z < maxf(z0, z1) - 0.29:
		var c := Vector3(at.x, 1.0, z)
		Art.solid(host, c, Vector3(0.5, 2.0, 0.58), _mat("locker_side"))
		Art.quad(host, c + Vector3(face * 0.252, 0, 0), Vector2(0.56, 1.96), _mat("locker"), Vector3(0, face * PI / 2.0, 0))
		z += 0.6


## The endless corridor north of the rooms: lockers both sides, a light every period.
func _build_loop() -> void:
	var z := LOOP_START
	while z > LOOP_END:
		_slab(-CORR, CORR, z - LOOP_PERIOD, z, _mat("floor"), "loop", [0.0], [z - 3.0, z - 9.0])
		_wall_z(-CORR, z - LOOP_PERIOD, z)
		_wall_z(CORR, z - LOOP_PERIOD, z)
		for side in [-1.0, 1.0]:
			_locker_row(Vector3(side * (CORR - 0.28), 0, 0), z - LOOP_PERIOD, z, -side)
		z -= LOOP_PERIOD
	# The room at the end: one bunk, the note. Only walking backwards gets you here.
	_slab(-4.0, 4.0, END_ROOM.x, END_ROOM.y, _mat("floor"), "end", [0.0], [-111.0])
	_wall_z(-4.0, END_ROOM.x, END_ROOM.y)
	_wall_z(4.0, END_ROOM.x, END_ROOM.y)
	_wall_x(END_ROOM.x, -4.0, 4.0)
	_wall_x(END_ROOM.y, -4.0, -CORR)
	_wall_x(END_ROOM.y, CORR, 4.0)
	_bunk(Vector3(-2.6, 0, -112.0), PI / 2, true)
	AuditorClue.place(self, "quarters", "You found the way out of the corridor. Backwards. Everything here works backwards. Prop says you live here now. You don't. Keep walking. R.",
		Vector3(0, 1.2, END_ROOM.x + 0.15), 0.0)


func _build_locker_room() -> void:
	_slab(-ROOM_X, -CORR, 0.0, 18.0, _mat("floor"), "locker_room", [-18.0, -7.0], [4.5, 13.5])
	for z in [3.0, 15.0]:
		_locker_row(Vector3(-ROOM_X + 0.3, 0, 0), z - 2.5, z + 2.5, 1.0)
	# One bench, by the far wall: nothing between the doorway and the car.
	Art.solid(self, Vector3(-20.0, 0.42, 15.0), Vector3(0.4, 0.06, 3.0), _mat("table"))
	# Your locker: next to the door, with your name on it. Well. With "YOURS" on it.
	your_locker = Node3D.new()
	your_locker.name = "YourLocker"
	add_child(your_locker)
	your_locker.position = Vector3(-CORR - 0.3, 0, 12.5)
	var body := Art.solid(your_locker, Vector3(0, 1.0, 0), Vector3(0.5, 2.0, 0.58), _mat("locker_side"))
	Art.quad(your_locker, Vector3(-0.252, 1.0, 0), Vector2(0.56, 1.96), _mat("locker"), Vector3(0, -PI / 2.0, 0))
	var tag := Greybox.label(your_locker, "YOURS", Vector3(-0.26, 1.63, 0), 0.0028, Color(0.1, 0.1, 0.1), 32)
	tag.rotation.y = -PI / 2
	body.set_meta(&"interact_target", self)


func _bunk(at: Vector3, yaw: float, occupied := false) -> void:
	var b := Basis(Vector3.UP, yaw)
	for sx in [-0.95, 0.95]:
		for sz in [-0.42, 0.42]:
			Art.box(self, at + b * Vector3(sx, 0.95, sz), Vector3(0.05, 1.9, 0.05), _mat("bunk"))
	for y in [0.42, 1.45]:
		var size := Vector3(2.0, 0.16, 0.86) if absf(sin(yaw)) < 0.5 else Vector3(0.86, 0.16, 2.0)
		Art.solid(self, at + Vector3(0, y, 0), size, _mat("mattress"))
		var bl := Vector3(1.4, 0.06, 0.88) if absf(sin(yaw)) < 0.5 else Vector3(0.88, 0.06, 1.4)
		Art.box(self, at + b * Vector3(-0.25, y + 0.1, 0), bl, _mat("blanket"))
	if occupied:
		# Somebody under the lower blanket. Somebody's shape, anyway.
		var sz := Vector3(1.0, 0.18, 0.4) if absf(sin(yaw)) < 0.5 else Vector3(0.4, 0.18, 1.0)
		Art.box(self, at + b * Vector3(-0.2, 0.62, 0), sz, _mat("blanket"))


func _build_dorm(side: float, zr: Array, room: String) -> void:
	var x0 := -ROOM_X if side < 0 else CORR
	var x1 := -CORR if side < 0 else ROOM_X
	_slab(x0, x1, zr[0], zr[1], _mat("floor"), room, [side * 7.0, side * 18.0], [zr[0] + 4.5, zr[1] - 4.5])
	# Bunks along the outer wall and in a row by the corridor wall, cars in between.
	var outer := side * (ROOM_X - 0.6)
	var z: float = zr[0] + 1.4
	var i := 0
	while z < zr[1] - 1.0:
		_bunk(Vector3(outer, 0, z), PI / 2, i == 2 and side < 0)
		z += 2.2
		i += 1
	for zz in [zr[0] + 3.0, zr[1] - 3.0]:
		_bunk(Vector3(side * 4.2, 0, zz), PI / 2)


func _build_showers() -> void:
	var zr: Array = ROWS_Z[2]
	_slab(-ROOM_X, -CORR, zr[0], zr[1], _mat("tile_floor"), "showers", [-18.0, -7.0], [zr[0] + 4.5, zr[1] - 4.5])
	# Tiled walls inside (a skin over the plain ones).
	Art.box(self, Vector3(-ROOM_X + 0.15, HEIGHT / 2.0, (zr[0] + zr[1]) / 2.0), Vector3(0.05, HEIGHT, 18.0), _mat("tile_wall"))
	# The flooded floor: knee-deep blue water over most of it.
	var w := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(POOL.size.x, POOL.size.y)
	w.mesh = pm
	w.material_override = _mat("water")
	w.position = Vector3(POOL.position.x + POOL.size.x / 2.0, WATER_Y, POOL.position.y + POOL.size.y / 2.0)
	add_child(w)
	# Shower heads along the outer wall, dripping.
	for z in range(int(zr[0]) + 2, int(zr[1]) - 1, 3):
		Art.box(self, Vector3(-ROOM_X + 0.4, 2.2, z), Vector3(0.3, 0.06, 0.12), Art.surface("steel"))
		Art.cylinder(self, Vector3(-ROOM_X + 0.25, 1.6, z), 0.02, 1.2, Art.surface("steel"), 5)


func _build_canteen() -> void:
	var zr: Array = ROWS_Z[0]
	_slab(CORR, ROOM_X, zr[0], zr[1], _mat("floor"), "canteen", [7.0, 18.0], [4.5, 13.5])
	for x in [6.0, 20.0]:
		for z in [3.0, 15.0]:
			Art.solid(self, Vector3(x, 0.74, z), Vector3(1.8, 0.06, 0.9), _mat("table"))
			Art.box(self, Vector3(x, 0.37, z), Vector3(0.1, 0.74, 0.1), Art.surface("steel"))
	# Vending machine, one light in it.
	var vm := Vector3(ROOM_X - 0.6, 0.95, 16.5)
	Art.solid(self, vm, Vector3(0.9, 1.9, 1.0), _mat("vending"))
	Art.box(self, vm + Vector3(-0.46, 0.2, 0), Vector3(0.02, 1.1, 0.7), _mat("glass_dark"))
	# The head-count board.
	var board := Vector3(CORR + 0.12, 1.7, 4.0)
	Art.box(self, board, Vector3(0.04, 0.9, 1.4), Art.surface("chalkboard"))
	var head := Greybox.label(self, "HEADCOUNT", board + Vector3(0.03, 0.28, 0), 0.004, Color(0.9, 0.9, 0.85), 32)
	head.rotation.y = PI / 2
	headcount_label = Greybox.label(self, "ON SITE: 2   BUNKS: 1", board + Vector3(0.03, 0.0, 0), 0.0035, Color(0.9, 0.9, 0.85), 32)
	headcount_label.rotation.y = PI / 2


func _build_laundry() -> void:
	var zr: Array = ROWS_Z[2]
	_slab(CORR, ROOM_X, zr[0], zr[1], _mat("floor"), "laundry", [7.0, 18.0], [zr[0] + 4.5, zr[1] - 4.5])
	var z: float = zr[0] + 1.0
	while z < zr[1] - 1.0:
		var m := Vector3(ROOM_X - 0.5, 0.45, z)
		Art.solid(self, m, Vector3(0.8, 0.9, 0.8), _mat("machine"))
		Art.cylinder(self, m + Vector3(-0.41, 0.05, 0), 0.24, 0.02, _mat("glass_dark"), 12, Vector3(0, 0, PI / 2))
		z += 1.0


## Painted numbered squares for roll call: in the corridor, each room, the lobby and the
## endless stretch (one a period, so the pattern still repeats).
func _build_spots() -> void:
	for z in [21.0, 13.0, 3.0, -9.0, -21.0, -33.0]:
		_spot(Vector3(0, 0, z))
	for p in [Vector3(-9.0, 0, 9.0), Vector3(-20.0, 0, 2.0), Vector3(9.0, 0, 9.0), Vector3(17.0, 0, 1.5),
			Vector3(-7.0, 0, -9.0), Vector3(-19.0, 0, -9.0), Vector3(7.0, 0, -9.0), Vector3(19.0, 0, -9.0),
			Vector3(-4.0, 0, -27.0), Vector3(-19.5, 0, -19.5), Vector3(7.0, 0, -22.0), Vector3(18.0, 0, -33.0)]:
		_spot(p)
	var z := LOOP_START - LOOP_PERIOD / 2.0
	while z > LOOP_END:
		_spot(Vector3(0, 0, z), 7)
		z -= LOOP_PERIOD
	_spot(Vector3(0, 0, -111.0), 0)


func _spot(p: Vector3, number := -1) -> void:
	var n := number if number >= 0 else _spot_n
	if number < 0:
		_spot_n += 1
	var at := p + Vector3(0, 0.007 + (WATER_Y if POOL.has_point(Vector2(p.x, p.z)) else 0.0), 0)
	Art.floor_decal(self, at, Vector2(0.9, 0.9), _mat("spot"), 0.0)
	var lab := Greybox.label(self, str(n), at + Vector3(0, 0.003, 0), 0.012, Color(0.12, 0.1, 0.06), 48)
	lab.rotation.x = -PI / 2
	spots.append({"pos": p, "n": n})


func _build_signs() -> void:
	Art.quad(self, Vector3(-2.6, 1.6, LOBBY_Z - WALL / 2.0 - 0.01), Vector2(0.9, 0.6), _mat("sign"), Vector3(0, PI, 0))
	for m in [Vector3(-12.0, 0, -16.0), Vector3(12.0, 0, -16.0), Vector3(0, 0, LOOP_END + 6.0), Vector3(-20.0, 0, -33.0)]:
		var mk := Marker3D.new()
		mk.position = m
		mk.add_to_group(&"glimpse_spots")
		add_child(mk)


# --- Doors (until the Workshop hub's passages land) ------------------------------------

# --- Gofers --------------------------------------------------------------------------------

## Through the doorways and down the corridor, never through a wall (GoferPaths): the lobby,
## the corridor at each doorway, and a point either side of every doorway.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var nodes: Array = [to_global(Vector3(0, 0, 21.0)), to_global(Vector3(0, 0, 16.0))]
	for dz in CORR_DOORS:
		nodes.append(to_global(Vector3(0, 0, dz)))
		for side in [-1.0, 1.0]:
			nodes.append(to_global(Vector3(side * (CORR + 1.4), 0, dz)))
			nodes.append(to_global(Vector3(side * (CORR + 6.0), 0, dz)))
	for b in BAYS:
		for c in GoferPaths.car_corners(b[0], b[1], Vector2(2.75, 1.1)):
			nodes.append(to_global(c))
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	return GoferPaths.route(space, from, dest, nodes)


# --- The nearest roll-call spot ---------------------------------------------------------------

## The nearest spot to a world position (world space), and its distance.
func nearest_spot(world_pos: Vector3) -> Dictionary:
	var l := to_local(world_pos)
	var best := {}
	var best_d := INF
	for s in spots:
		var d := Vector2(s.pos.x - l.x, s.pos.z - l.z).length()
		if d < best_d:
			best_d = d
			best = s
	return {"spot": best, "dist": best_d}


# --- The endless corridor -------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if workshop == null or workshop.player == null or not player_inside:
		return
	var p := workshop.player
	var l := to_local(p.global_position)
	if l.z > LOOP_WRAP or absf(l.x) > CORR + 0.5:
		return
	var moving_north: bool = p.velocity.dot(global_basis * Vector3(0, 0, -1)) > 0.05
	var facing_north: bool = (-p.global_basis.z).dot(global_basis * Vector3(0, 0, -1)) > 0.0
	if moving_north and facing_north:
		p.global_position += global_basis * Vector3(0, 0, LOOP_SHIFT)
		loops += 1


## Where the backrooms pockets may cut a doorway (LiminalLook): anywhere but the endless
## corridor and its end room, which must stay seamless.
func liminal_ok(local_pos: Vector3) -> bool:
	return not (local_pos.z < LOOP_START + 1.0 and absf(local_pos.x) < CORR + 3.0)


# --- Your locker ----------------------------------------------------------------------------

func get_prompt(_player) -> String:
	return "[E] Open your locker"


func interact(_player) -> void:
	Sfx.play_3d(&"door_rattle", your_locker.global_position + Vector3.UP, -8.0, 1.4)
	Prop.event("your_locker")


func set_headcount(on_site: int, bunks: int) -> void:
	if headcount_label:
		headcount_label.text = "ON SITE: %d   BUNKS: %d" % [on_site, bunks]
