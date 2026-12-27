class_name Pipeworks
extends WreckArea
## Area 7: the Pipeworks. The building's insides: narrow boiler corridors between brick
## blocks of machinery, lagged pipes along every wall and ceiling, steam, valve wheels.
## Corridors run along four lines each way (LINES), so the floor is a 3 x 3 grid of
## blocks with corridors round and between them. Each block has a notch in one face with a
## service rail; two of them (CAR_BLOCKS) have a car wedged in.
##
## What's special here:
##   - valves (PipeValve) on the block faces: the area's rule (PressureRule) makes one knock;
##     the player finds it and turns it.
##   - the long way: a corridor off the north wall to a boiler room. Every time you go in
##     it is LONG_STEP metres longer than last time (it carries you back on itself), and
##   - room numbers on the junctions that don't follow, and change between shifts; a shift
##     log by the entrance that rewrites itself.

const ORIGIN := Vector3(300, 0, 300)
const HEIGHT := 3.4
const LINES := [-21.0, -7.0, 7.0, 21.0]
const CORR := 1.8            # corridor half-width
const OUTER := 22.8          # outer wall line
const NOTCH_W := 6.6
const NOTCH_D := 3.6
## Each block (by its centre) and the face its notch opens on: 0 +Z, 1 -Z, 2 +X, 3 -X.
const BLOCKS := [[Vector2(-14, -14), 0], [Vector2(0, -14), 1], [Vector2(14, -14), 0],
	[Vector2(-14, 0), 2], [Vector2(0, 0), 0], [Vector2(14, 0), 3],
	[Vector2(-14, 14), 1], [Vector2(0, 14), 2], [Vector2(14, 14), 1]]
## The blocks (indices into BLOCKS) with a car in their notch: two, both opening onto the
## corridor that runs north from the entrance (Ash, 2026-12-17: no area needs more than two
## cars). The other notches stand empty, their rails running into the wall.
const CAR_BLOCKS := [7, 5]
## The long way: north from the outer wall at x = LONG_X.
const LONG_X := -7.0
## The entrance, in the south wall, at the foot of a north-south corridor.
const ENTRY_X := 7.0
## Thickness of the outer brick walls.
const WALL_T := 0.4
const LONG_START := -22.8
const LONG_PERIOD := 10.0
const LONG_LEN := 60.0        # its real length (the first time), to the boiler room
const LONG_STEP := 20.0       # how much longer it gets each visit (whole periods)
const LONG_WRAP := -50.0
const COLORS := [Color(0.4, 0.3, 0.26), Color(0.5, 0.36, 0.28), Color(0.3, 0.3, 0.3), Color(0.55, 0.45, 0.35),
	Color(0.35, 0.22, 0.2)]
const GRADE := {"shadow_tone": Vector3(0.92, 0.76, 0.7), "highlight_tone": Vector3(1.05, 0.95, 0.9),
	"saturation": 0.8, "contrast": 1.1}

var valves: Array = []  # of PipeValve
var room_signs: Array[Label3D] = []
var shift_log: Label3D
## Visits to the long way, and how many wraps are left on this visit.
var long_visits := 0
var long_wraps_left := 0
var _in_long := false
var _mats := {}


func _init() -> void:
	area_id = &"pipeworks"
	display_name = "Pipeworks"
	stat_prefix = "pipe"
	origin = ORIGIN
	extent = Vector2(OUTER + 1.0, OUTER + LONG_LEN + 10.0)
	key_id = &"pipeworks_key"
	car_mix = {&"boiler_saloon": 0.55, &"boiler_ute": 0.45}
	car_colors = COLORS
	respawn_delay_base = 12.0
	respawn_upgrade = &"service_rails"
	arrive_pos = Vector3(ENTRY_X, 0.1, OUTER - 1.5)
	arrive_yaw = 0.0
	grade = GRADE
	arrive_event = "enter_pipeworks"
	entrance = Transform3D(Basis(Vector3.UP, PI), Vector3(ENTRY_X, 0, OUTER + WALL_T))
	bounds = Rect2(ORIGIN.x - OUTER - 1.0, ORIGIN.z - OUTER - LONG_LEN - 12.0, (OUTER + 1.0) * 2.0, OUTER * 2.0 + LONG_LEN + 26.0)
	for i in CAR_BLOCKS:
		var t := bay_transform(BLOCKS[i][0], BLOCKS[i][1])
		bays.append({"pos": t.origin, "yaw": t.basis.get_euler().y})


## Where a block's car sits: centred in the notch, side-on to the corridor.
static func bay_transform(centre: Vector2, face: int) -> Transform3D:
	var half := (LINES[1] - LINES[0]) / 2.0 - CORR  # block half-size
	var c := Vector3(centre.x, 0, centre.y)
	var inward := NOTCH_D / 2.0
	match face:
		0: return Transform3D(Basis.IDENTITY, c + Vector3(0, 0, half - inward))
		1: return Transform3D(Basis.IDENTITY, c + Vector3(0, 0, -half + inward))
		2: return Transform3D(Basis(Vector3.UP, PI / 2), c + Vector3(half - inward, 0, 0))
		_: return Transform3D(Basis(Vector3.UP, PI / 2), c + Vector3(-half + inward, 0, 0))


func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.03, 0.025)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.5, 0.4)
	e.ambient_light_energy = 0.5
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.15
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color(0.3, 0.24, 0.22)
	e.fog_density = 1.0
	e.fog_depth_begin = 4.0
	e.fog_depth_end = 24.0
	e.fog_depth_curve = 1.2
	return e


func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match key:
		"brick": m = Art.make("boiler_brick", Color(1, 1, 1), {"scale": 0.5, "world": true, "rough": 0.9})
		"floor": m = Art.surface("diamond_plate", Color(0.75, 0.72, 0.68))
		"ceiling": m = Art.surface("concrete", Color(0.62, 0.58, 0.54))
		"lagging": m = Art.make("lagging", Color(1, 1, 1), {"scale": 2.0, "rough": 0.95})
		"pipe": m = Art.surface("steel_dark")
		"pipe_red": m = Art.paint(Color(0.55, 0.12, 0.08), "painted_metal", 3.0)
		"cage": m = Art.surface("steel")
		"bulb": m = Art.surface("tube", Color(1.0, 0.85, 0.6))
		"rail": m = Art.surface("steel")
		"sign": m = Art.make("pipe_sign", Color.WHITE, {"uv": true})
		"board": m = Art.surface("chalkboard")
		"boiler": m = Art.paint(Color(0.3, 0.32, 0.3), "painted_metal", 2.0)
	_mats[key] = m
	return m


# --- Build --------------------------------------------------------------------------------

func _build() -> void:
	_build_floor()
	_build_outer()
	for b in BLOCKS:
		_build_block(b[0], b[1])
	_build_pipes()
	_build_lights()
	_build_long_way()
	_build_signs()
	_build_steam()


## Floor and ceiling in strips along the corridors, so no mesh carries too many lights.
func _build_floor() -> void:
	# Fill the threshold through the south wall, from the room slab to the passage.
	Art.solid(self, Vector3(ENTRY_X, -.1, OUTER + WALL_T/2), Vector3(1.4, .2, WALL_T), _mat("floor"))
	for x in LINES:
		Art.solid(self, Vector3(x, -0.1, 0), Vector3(CORR * 2.0, 0.2, OUTER * 2.0), _mat("floor"))
		Art.box(self, Vector3(x, HEIGHT + 0.1, 0), Vector3(CORR * 2.0, 0.2, OUTER * 2.0), _mat("ceiling"))
	for z in LINES:
		for i in 3:
			var x0: float = LINES[i] + CORR
			var x1: float = LINES[i + 1] - CORR
			Art.solid(self, Vector3((x0 + x1) / 2.0, -0.1, z), Vector3(x1 - x0, 0.2, CORR * 2.0), _mat("floor"))
			Art.box(self, Vector3((x0 + x1) / 2.0, HEIGHT + 0.1, z), Vector3(x1 - x0, 0.2, CORR * 2.0), _mat("ceiling"))


func _build_outer() -> void:
	var t := WALL_T
	Art.solid(self, Vector3(-OUTER - t / 2.0, HEIGHT / 2.0, 0), Vector3(t, HEIGHT, OUTER * 2.0 + t * 2.0), _mat("brick"))
	Art.solid(self, Vector3(OUTER + t / 2.0, HEIGHT / 2.0, 0), Vector3(t, HEIGHT, OUTER * 2.0 + t * 2.0), _mat("brick"))
	# North: a gap for the long way. South: a gap for the entrance.
	var gap_n := LONG_X
	Art.solid(self, Vector3((-OUTER + gap_n - 1.2) / 2.0, HEIGHT / 2.0, -OUTER - t / 2.0), Vector3(gap_n - 1.2 + OUTER, HEIGHT, t), _mat("brick"))
	Art.solid(self, Vector3((gap_n + 1.2 + OUTER) / 2.0, HEIGHT / 2.0, -OUTER - t / 2.0), Vector3(OUTER - gap_n - 1.2, HEIGHT, t), _mat("brick"))
	var e0 := ENTRY_X - 0.7
	var e1 := ENTRY_X + 0.7
	Art.solid(self, Vector3((-OUTER + e0) / 2.0, HEIGHT / 2.0, OUTER + t / 2.0), Vector3(e0 + OUTER, HEIGHT, t), _mat("brick"))
	Art.solid(self, Vector3((e1 + OUTER) / 2.0, HEIGHT / 2.0, OUTER + t / 2.0), Vector3(OUTER - e1, HEIGHT, t), _mat("brick"))
	Art.solid(self, Vector3(ENTRY_X, (2.4 + HEIGHT) / 2.0, OUTER + t / 2.0), Vector3(1.4, HEIGHT - 2.4, t), _mat("brick"))
	Art.solid(self, Vector3(gap_n, (2.4 + HEIGHT) / 2.0, -OUTER - t / 2.0), Vector3(2.4, HEIGHT - 2.4, t), _mat("brick"))


## A brick block with a notch for a car on one face, a valve on another.
func _build_block(centre: Vector2, face: int) -> void:
	var half: float = (LINES[1] - LINES[0]) / 2.0 - CORR
	var c := Vector3(centre.x, HEIGHT / 2.0, centre.y)
	var full := Vector3(half * 2.0, HEIGHT, half * 2.0)
	# Split the block into the part behind the notch and the two shoulders either side.
	var along_z := face <= 1
	var sgn := 1.0 if face == 0 or face == 2 else -1.0
	var back_depth := half * 2.0 - NOTCH_D
	var shoulder := (half * 2.0 - NOTCH_W) / 2.0
	if along_z:
		Art.solid(self, c + Vector3(0, 0, -sgn * NOTCH_D / 2.0), Vector3(full.x, HEIGHT, back_depth), _mat("brick"))
		for sx in [-1.0, 1.0]:
			Art.solid(self, c + Vector3(sx * (half - shoulder / 2.0), 0, sgn * (half - NOTCH_D / 2.0)), Vector3(shoulder, HEIGHT, NOTCH_D), _mat("brick"))
	else:
		Art.solid(self, c + Vector3(-sgn * NOTCH_D / 2.0, 0, 0), Vector3(back_depth, HEIGHT, full.z), _mat("brick"))
		for sz in [-1.0, 1.0]:
			Art.solid(self, c + Vector3(sgn * (half - NOTCH_D / 2.0), 0, sz * (half - shoulder / 2.0)), Vector3(NOTCH_D, HEIGHT, shoulder), _mat("brick"))
	# The service rail the car came in on.
	var bt := bay_transform(centre, face)
	# The notch's own floor and ceiling.
	var nsize := Vector3(NOTCH_W, 0.2, NOTCH_D) if along_z else Vector3(NOTCH_D, 0.2, NOTCH_W)
	Art.solid(self, bt.origin + Vector3(0, -0.1, 0), nsize, _mat("floor"))
	Art.box(self, bt.origin + Vector3(0, HEIGHT + 0.1, 0), nsize, _mat("ceiling"))
	for off in [-0.75, 0.75]:
		Art.box(self, bt.origin + bt.basis * Vector3(0, 0.02, off), Vector3(NOTCH_W - 0.2, 0.04, 0.08) if along_z else Vector3(0.08, 0.04, NOTCH_W - 0.2), _mat("rail"))
	# Valves: on the two faces that aren't the notch's, at chest height.
	var faces := [0, 1, 2, 3]
	faces.erase(face)
	faces.erase(face ^ 1)
	for f in faces:
		var n := [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)][f] as Vector3
		var v := PipeValve.new()
		v.name = "Valve_%d_%d_%d" % [int(centre.x), int(centre.y), f]
		v.mats = {"pipe": _mat("pipe"), "red": _mat("pipe_red")}
		add_child(v)
		v.position = Vector3(centre.x, 0, centre.y) + n * (half + 0.02) + Vector3(0, 1.3, 0)
		v.rotation.y = atan2(n.x, n.z)
		valves.append(v)


## Lagged pipes along the corridor ceilings and walls.
func _build_pipes() -> void:
	for x in LINES:
		for sx in [-1.0, 1.0]:
			var y := HEIGHT - 0.35 if sx < 0 else HEIGHT - 0.6
			Art.cylinder(self, Vector3(x + sx * (CORR - 0.3), y, 0), 0.16 if sx < 0 else 0.1, OUTER * 2.0, _mat("lagging") if sx < 0 else _mat("pipe_red"), 8, Vector3(PI / 2, 0, 0))
	for z in LINES:
		Art.cylinder(self, Vector3(0, HEIGHT - 0.25, z + CORR - 0.3), 0.12, OUTER * 2.0, _mat("pipe"), 8, Vector3(0, 0, PI / 2))


func _build_lights() -> void:
	# Caged bulbs along the corridors, one every 7 m: warm, a bit weak.
	for x in LINES:
		for z in [-17.5, -10.5, -3.5, 3.5, 10.5, 17.5]:
			_bulb(Vector3(x, HEIGHT - 0.3, z))
	for z in LINES:
		for x in [-14.0, 0.0, 14.0]:
			_bulb(Vector3(x, HEIGHT - 0.3, z))


func _bulb(p: Vector3) -> void:
	var m := Art.cylinder(self, p, 0.08, 0.14, _mat("bulb"), 6)
	Art.cylinder(self, p, 0.12, 0.22, _mat("cage"), 6)
	var l := OmniLight3D.new()
	l.position = p - Vector3(0, 0.2, 0)
	l.light_color = Color(1.0, 0.75, 0.5)
	l.light_energy = 1.5
	l.omni_range = 9.0
	l.omni_attenuation = 1.4
	l.add_to_group(&"area_lights")
	l.set_meta(&"fixture_meshes", [m])
	add_child(l)


## The long way: a corridor north off the outer wall, with a boiler room at the end.
func _build_long_way() -> void:
	var z := LONG_START
	var end := LONG_START - LONG_LEN
	while z > end + 0.01:
		var c := Vector3(LONG_X, 0, z - LONG_PERIOD / 2.0)
		Art.solid(self, c + Vector3(0, -0.1, 0), Vector3(CORR * 2.0, 0.2, LONG_PERIOD), _mat("floor"))
		Art.box(self, c + Vector3(0, HEIGHT + 0.1, 0), Vector3(CORR * 2.0, 0.2, LONG_PERIOD), _mat("ceiling"))
		for sx in [-1.0, 1.0]:
			Art.solid(self, c + Vector3(sx * (CORR + 0.2), HEIGHT / 2.0, 0), Vector3(0.4, HEIGHT, LONG_PERIOD), _mat("brick"))
		Art.cylinder(self, c + Vector3(-CORR + 0.3, HEIGHT - 0.35, 0), 0.16, LONG_PERIOD, _mat("lagging"), 8, Vector3(PI / 2, 0, 0))
		_bulb(c + Vector3(0, HEIGHT - 0.3, 0))
		z -= LONG_PERIOD
	# The boiler room at the real end: it only lets you reach it when the corridor does.
	var room_z := LONG_START - LONG_LEN
	var rc := Vector3(LONG_X, 0, room_z - 4.0)
	Art.solid(self, rc + Vector3(0, -0.1, 0), Vector3(8.0, 0.2, 8.0), _mat("floor"))
	Art.solid(self, rc + Vector3(-4.2, HEIGHT / 2.0, 0), Vector3(0.4, HEIGHT, 8.0), _mat("brick"))
	Art.solid(self, rc + Vector3(4.2, HEIGHT / 2.0, 0), Vector3(0.4, HEIGHT, 8.0), _mat("brick"))
	Art.solid(self, rc + Vector3(0, HEIGHT / 2.0, -4.2), Vector3(8.8, HEIGHT, 0.4), _mat("brick"))
	Art.solid(self, rc + Vector3(-2.6, HEIGHT / 2.0, 4.2), Vector3(3.2, HEIGHT, 0.4), _mat("brick"))
	Art.solid(self, rc + Vector3(2.6, HEIGHT / 2.0, 4.2), Vector3(3.2, HEIGHT, 0.4), _mat("brick"))
	Art.box(self, rc + Vector3(0, HEIGHT + 0.1, 0), Vector3(8.0, 0.2, 8.0), _mat("ceiling"))
	Art.cylinder(self, rc + Vector3(0, 1.4, -1.6), 1.3, 2.8, _mat("boiler"), 14)
	_bulb(rc + Vector3(2.0, HEIGHT - 0.3, 2.0))
	RootKnot.place(self, "pipeworks",
		rc + Vector3(3.95, 1.3, 0.0), -PI / 2)


func _build_signs() -> void:
	Art.quad(self, Vector3(ENTRY_X - 2.6, 1.6, OUTER - 0.21), Vector2(0.9, 0.6), _mat("sign"), Vector3(0, PI, 0))
	# The shift log, by the entrance.
	var lp := Vector3(ENTRY_X + 2.6, 0, OUTER)
	Art.box(self, lp + Vector3(0, 1.6, -0.24), Vector3(1.4, 0.9, 0.04), _mat("board"))
	var head := Greybox.label(self, "SHIFT LOG", lp + Vector3(0, 1.92, -0.27), 0.0035, Color(0.9, 0.9, 0.85), 32)
	head.rotation.y = PI
	shift_log = Greybox.label(self, "", lp + Vector3(0, 1.66, -0.27), 0.0026, Color(0.9, 0.9, 0.85), 32)
	shift_log.rotation.y = PI
	var note := Greybox.label(self, "NO CHANGES REPORTED", lp + Vector3(0, 1.42, -0.27), 0.0026, Color(0.9, 0.9, 0.85), 32)
	note.rotation.y = PI
	# Room numbers at each junction, facing the four ways.
	for x in LINES:
		for z in LINES:
			var lab := Greybox.label(self, "", Vector3(x, HEIGHT - 0.5, z), 0.006, Color(0.95, 0.85, 0.3), 40)
			lab.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			room_signs.append(lab)
	renumber_rooms(1)
	for m in [Vector3(-21.0, 0, -21.0), Vector3(21.0, 0, -21.0), Vector3(21.0, 0, 21.0), Vector3(LONG_X, 0, LONG_START - 15.0)]:
		var mk := Marker3D.new()
		mk.position = m
		mk.add_to_group(&"glimpse_spots")
		add_child(mk)


func _build_steam() -> void:
	for p in [Vector3(-21.0, 0, -7.0), Vector3(7.0, 0, -21.0), Vector3(21.0, 0, 7.0), Vector3(-7.0, 0, 21.0)]:
		var s := CPUParticles3D.new()
		s.position = p + Vector3(0, HEIGHT - 0.3, 0)
		s.amount = 12
		s.lifetime = 3.0
		s.preprocess = 3.0
		s.direction = Vector3.DOWN
		s.spread = 25.0
		s.initial_velocity_min = 0.3
		s.initial_velocity_max = 0.6
		s.gravity = Vector3(0, 0.1, 0)
		s.scale_amount_min = 0.6
		s.scale_amount_max = 1.4
		var q := QuadMesh.new()
		q.size = Vector2(0.8, 0.8)
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.85, 0.82, 0.8, 0.12)
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		q.material = sm
		s.mesh = q
		add_child(s)


## Room numbers that don't follow: a fresh, shuffled set for each day.
func renumber_rooms(day: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("rooms%d" % day)
	for lab in room_signs:
		lab.text = "%d" % (rng.randi_range(1, 9) * 100 + rng.randi_range(0, 30))
	if shift_log:
		# The log always agrees with the corridor as it is now, whatever it was yesterday.
		shift_log.text = "DAY %d   CORRIDOR 7: %d M" % [day, int(LONG_LEN + LONG_STEP * maxi(long_visits - 1, 0))]


# --- Doors (until the Workshop hub's passages land) ------------------------------------

# --- The long way -------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if workshop == null or workshop.player == null or not player_inside:
		return
	var p := workshop.player
	var l := to_local(p.global_position)
	# The entire boiler room belongs to the current visit, including the note alcove.
	var inside := l.z < LONG_START - 0.5 and absf(l.x - LONG_X) < 4.1
	if inside and not _in_long:
		long_visits += 1
		long_wraps_left = int(LONG_STEP / (LONG_PERIOD * 2.0)) * (long_visits - 1)
	_in_long = inside
	if not inside or l.z > LONG_WRAP or l.z < LONG_WRAP - 3.0 or absf(l.x - LONG_X) > CORR or long_wraps_left <= 0:
		return
	var moving_north: bool = p.velocity.dot(global_basis * Vector3(0, 0, -1)) > 0.05
	var facing_north: bool = (-p.global_basis.z).dot(global_basis * Vector3(0, 0, -1)) > 0.0
	if moving_north and facing_north:
		p.global_position += global_basis * Vector3(0, 0, LONG_PERIOD * 2.0)
		long_wraps_left -= 1


## Where the backrooms pockets may cut a doorway (LiminalLook): anywhere but the long way,
## which must stay seamless.
## Along the corridors, junction to junction, never through the brick (GoferPaths).
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var nodes: Array = []
	for x in LINES:
		for z in LINES:
			nodes.append(to_global(Vector3(x, 0, z)))
	nodes.append(to_global(Vector3(ENTRY_X, 0, OUTER - 1.0)))
	for b in BLOCKS:
		var t := bay_transform(b[0], b[1])
		var out := _notch_out(b[1])
		# The notch mouth, on the corridor's centre line.
		nodes.append(to_global(t.origin + out * (NOTCH_D / 2.0 + CORR)))
		for side in [-1.0, 1.0]:
			nodes.append(to_global(t.origin + out * (NOTCH_D / 2.0 + CORR) + Vector3(out.z, 0, out.x) * side * 3.0))
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	return GoferPaths.route(space, from, dest, nodes)


static func _notch_out(face: int) -> Vector3:
	return [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)][face]


func liminal_ok(local_pos: Vector3) -> bool:
	return not (local_pos.z < LONG_START + 1.0 and absf(local_pos.x - LONG_X) < CORR + 5.0)


# --- Save -----------------------------------------------------------------------------------

func _save_extra() -> Dictionary:
	return {"long_visits": long_visits}


func _restore_extra(d: Dictionary) -> void:
	long_visits = int(d.get("long_visits", 0))
