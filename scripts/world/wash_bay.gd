class_name WashBay
extends WreckArea
## Area 3: the Wash Bay. A huge tiled car wash under teal fluorescent light: three wash lanes
## running north-south with three cars in each, a brush gantry parked at the north end of
## every lane, drains, steam, and a flooded fourth lane on the west side with a wreck sunk in
## it. Reached through a gate in the Back Lot's south fence once the Wash Bay key is bought.
##
## The cars here are older and rusted: some bolts are rusted solid and need the angle
## grinder. Some have a note from a past worker tucked on the dash (WorkerNote).
##
## Layout, in this node's space (+Z is south, the cars face north):
##   - lanes at x = -11, 0, 11, each 4.2 m wide, from z = -16 to z = 6.5
##   - bays at z = -12, -5, 2 in each lane
##   - a cross aisle at z = 9, and the hub (Chute, board, clock, catalogue) on the south wall
##   - the door back to the Back Lot on the east wall, near the hub
##   - the flooded lane along the west wall
## The lane rule (WashRule) runs the gantries; is_in_lane() says who's in the way.

const ORIGIN := Vector3(0, 0, -300)
const HALL := Vector2(20.0, 17.5)  # half-extents x, z (the hall runs z -17.5 .. 17.5)
const HEIGHT := 7.0
const LANES := [-11.0, 0.0, 11.0]
const LANE_HALF := 2.1
const LANE_NORTH := -16.0
const LANE_SOUTH := 6.5
const BAY_Z := [-12.0, -5.0, 2.0]
const AISLE_Z := 9.0
const GANTRY_PARK := -16.6
const CHUTE_POS := Vector3(0, 0, 16.9)
const DOOR_POS := Vector3(19.94, 0, 12.0)
## Where the gate in the Back Lot's south fence is (Back Lot space), and where you arrive
## back there.
const BACK_LOT_DOOR := Vector3(-18.0, 0, 17.85)
const BACK_LOT_ARRIVE := Vector3(-18.0, 0.1, 16.4)
const COLORS := [Color(0.45, 0.4, 0.33), Color(0.5, 0.3, 0.2), Color(0.35, 0.42, 0.42), Color(0.55, 0.52, 0.45),
	Color(0.32, 0.33, 0.3), Color(0.48, 0.22, 0.18), Color(0.3, 0.36, 0.45), Color(0.62, 0.58, 0.48)]
## The flooded lane: x range and z range, and the water level.
const POOL := Rect2(-19.6, -15.5, 5.2, 21.0)
const WATER_Y := 0.32

## One gantry per lane (Node3D with "Brushes" children that spin while running).
var gantries: Array[Node3D] = []
## The amber lamps for each lane: Array of Arrays of MeshInstance3D.
var lane_lamps: Array = []
var lane_lights: Array[OmniLight3D] = []
var door: AreaDoor
var back_door: AreaDoor
var _mats := {}


func _init() -> void:
	area_id = &"wash_bay"
	display_name = "Wash Bay"
	stat_prefix = "wash"
	origin = ORIGIN
	extent = HALL + Vector2(2, 2)
	key_id = &"wash_bay_key"
	car_mix = {&"estate": 0.6, &"pickup": 0.4}
	car_colors = COLORS
	respawn_delay_base = 10.0
	respawn_upgrade = &"wash_feeder"
	gofer_upgrade = &"wash_gofer"
	arm_upgrade = &"wash_arm"
	arrive_pos = Vector3(18.4, 0.1, 12.0)
	arrive_yaw = PI / 2
	grade = {"shadow_tone": Vector3(0.86, 1.0, 0.98), "highlight_tone": Vector3(0.94, 1.02, 1.0),
		"saturation": 0.8, "contrast": 1.06}
	for z in BAY_Z:
		for x in LANES:
			bays.append({"pos": Vector3(x, 0, z), "yaw": PI / 2})


## Lane of each bay (bays are listed row by row, lanes west to east).
static func lane_of_bay(i: int) -> int:
	return i % LANES.size()


func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.04, 0.07, 0.07)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.75, 0.72)
	e.ambient_light_energy = 0.5
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.05
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color(0.32, 0.46, 0.45)
	e.fog_light_energy = 1.0
	e.fog_density = 1.0
	e.fog_depth_begin = 6.0
	e.fog_depth_end = 46.0
	e.fog_depth_curve = 1.2
	e.glow_enabled = true
	e.glow_intensity = 0.4
	return e


func _build() -> void:
	_build_hall()
	_build_lanes()
	_build_pool()
	add_hub(CHUTE_POS, PI)
	_build_hub_dressing()
	_build_doors()
	_build_lights()
	_build_decor()
	ambience = WashAmbience.new()
	ambience.name = "Ambience"
	add_child(ambience)
	ambience.set_active(false)


func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match key:
		"wall": m = Art.make("tile_wall", Color(1, 1, 1), {"scale": 0.5, "world": true, "rough": 0.35, "spec": 0.6})
		"wall_low": m = Art.make("tile_wall", Color(0.55, 0.78, 0.76), {"scale": 0.5, "world": true, "rough": 0.35, "spec": 0.6})
		"floor": m = Art.make("tile_floor", Color(1, 1, 1), {"scale": 0.5, "world": true, "rough": 0.25, "spec": 0.7})
		"lane": m = Art.make("tile_floor", Color(0.62, 0.7, 0.7), {"scale": 0.5, "world": true, "rough": 0.15, "spec": 0.8})
		"ceiling": m = Art.surface("ceiling", Color(0.6, 0.66, 0.64))
		"gantry": m = Art.paint(Color(0.15, 0.42, 0.55), "painted_metal", 2.0)
		"brush": m = Art.make("brush", Color(1, 1, 1), {"scale": 2.0, "rough": 1.0, "spec": 0.05})
		"amber_off": m = Greybox.mat(Color(0.4, 0.28, 0.08), 0.0, false)
		"amber_on": m = Greybox.mat(Color(1.0, 0.62, 0.1), 3.5, false)
		"sign": m = Art.make("wash_sign", Color.WHITE, {"uv": true})
		"water":
			var w := StandardMaterial3D.new()
			w.albedo_color = Color(0.12, 0.22, 0.2, 0.82)
			w.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			w.roughness = 0.05
			w.metallic_specular = 1.0
			m = w
		"grate": m = Greybox.mat(Color(0.05, 0.06, 0.06), 0.0, false)
		"rail": m = Art.surface("steel")
		"rust": m = Art.paint(Color(0.45, 0.22, 0.1), "car_paint", 1.0)
	_mats[key] = m
	return m


# --- Building: the hall ------------------------------------------------------------------

func _build_hall() -> void:
	var W := HALL.x
	var D := HALL.y
	var H := HEIGHT
	Art.solid(self, Vector3(0, -0.1, 0), Vector3(W * 2 + 1, 0.2, D * 2 + 1), _mat("floor"))
	Art.solid(self, Vector3(0, H + 0.1, 0), Vector3(W * 2 + 1, 0.2, D * 2 + 1), _mat("ceiling"))
	for w in [[Vector3(0, H / 2, -D - 0.1), Vector3(W * 2, H, 0.2)], [Vector3(0, H / 2, D + 0.1), Vector3(W * 2, H, 0.2)],
			[Vector3(-W - 0.1, H / 2, 0), Vector3(0.2, H, D * 2)], [Vector3(W + 0.1, H / 2, 0), Vector3(0.2, H, D * 2)]]:
		Art.solid(self, w[0], w[1], _mat("wall"))
		var band: Vector3 = w[1] + Vector3(0.04, 0, 0.04)
		band.y = 1.2
		Art.box(self, Vector3(w[0].x, 0.6, w[0].z), band, _mat("wall_low"))
	# Roof beams across the hall, and the roller doors at the north end of each lane, where
	# the cars would leave if they ever left.
	for z in range(-15, 17, 5):
		Art.box(self, Vector3(0, H - 0.3, z), Vector3(W * 2, 0.5, 0.3), _mat("gantry"))
	for x in LANES:
		Art.box(self, Vector3(x, 2.0, -D + 0.05), Vector3(4.0, 4.0, 0.08), Art.surface("roller_door", Color(0.55, 0.62, 0.62)))
		Art.box(self, Vector3(x, 4.25, -D + 0.25), Vector3(4.4, 0.5, 0.4), _mat("gantry"))


func _build_lanes() -> void:
	var len := LANE_SOUTH - LANE_NORTH
	var mid := (LANE_SOUTH + LANE_NORTH) / 2
	for li in LANES.size():
		var x: float = LANES[li]
		# The lane floor: darker, wetter tile, with hazard edges and a drain down the middle.
		Art.box(self, Vector3(x, 0.004, mid), Vector3(LANE_HALF * 2, 0.008, len), _mat("lane"))
		for sx in [-LANE_HALF, LANE_HALF]:
			Art.box(self, Vector3(x + sx, 0.01, mid), Vector3(0.14, 0.01, len), Art.surface("hazard"))
			# Guide rail: knee-high tubes along each edge, visual only (step over it).
			var rail := Art.cylinder(self, Vector3(x + sx * 0.86, 0.12, mid), 0.035, len, _mat("rail"), 6, Vector3(PI / 2, 0, 0))
			rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for z in range(int(LANE_NORTH) + 2, int(LANE_SOUTH), 3):
			Art.box(self, Vector3(x, 0.012, z), Vector3(0.5, 0.01, 0.9), _mat("grate"))
		# Lane number painted at the south end.
		var n := Greybox.label(self, "LANE %d" % (li + 1), Vector3(x, 0.02, LANE_SOUTH - 0.7), 0.012, Color(0.95, 0.85, 0.3), 48)
		n.rotation = Vector3(-PI / 2, 0, 0)
		_build_gantry(li, x)
		_build_lane_lamps(li, x)


## The brush gantry: a steel portal spanning the lane, with two upright brushes and one across
## the top. Parked at the north end; WashRule drives it down the lane and back.
func _build_gantry(li: int, x: float) -> void:
	var g := Node3D.new()
	g.name = "Gantry%d" % li
	g.position = Vector3(x, 0, GANTRY_PARK)
	add_child(g)
	var frame := _mat("gantry")
	for sx in [-LANE_HALF - 0.15, LANE_HALF + 0.15]:
		Art.box(g, Vector3(sx, 1.8, 0), Vector3(0.25, 3.6, 0.5), frame)
		Art.box(g, Vector3(sx, 0.08, 0), Vector3(0.4, 0.16, 0.9), Art.surface("steel_dark"))  # wheel trucks
	Art.box(g, Vector3(0, 3.7, 0), Vector3(LANE_HALF * 2 + 0.6, 0.35, 0.6), frame)
	var brushes := Node3D.new()
	brushes.name = "Brushes"
	g.add_child(brushes)
	for sx in [-1.45, 1.45]:
		var b := Node3D.new()
		b.position = Vector3(sx, 1.65, 0)
		brushes.add_child(b)
		Art.cylinder(b, Vector3.ZERO, 0.45, 2.7, _mat("brush"), 10)
		Art.cylinder(g, Vector3(sx, 3.2, 0), 0.06, 0.9, Art.surface("steel"), 6)
	var top := Node3D.new()
	top.position = Vector3(0, 2.45, 0)
	brushes.add_child(top)
	Art.cylinder(top, Vector3.ZERO, 0.4, 2.4, _mat("brush"), 10, Vector3(0, 0, PI / 2))
	# Amber beacon on top.
	var beacon := Art.box(g, Vector3(0, 3.98, 0), Vector3(0.22, 0.2, 0.22), _mat("amber_off"))
	beacon.name = "Beacon"
	gantries.append(g)


func _build_lane_lamps(li: int, x: float) -> void:
	var lamps: Array = []
	# A post at the south end of the lane with two amber lamps and a bell, and lamps along
	# the wall at the north end.
	for sx in [-LANE_HALF - 0.4, LANE_HALF + 0.4]:
		var post := Vector3(x + sx, 0, LANE_SOUTH + 0.4)
		Art.solid(self, post + Vector3(0, 1.3, 0), Vector3(0.12, 2.6, 0.12), Art.surface("steel_dark"))
		lamps.append(Art.box(self, post + Vector3(0, 2.7, 0), Vector3(0.26, 0.26, 0.26), _mat("amber_off")))
		Art.cylinder(self, post + Vector3(0, 2.95, 0), 0.16, 0.1, Art.surface("steel"), 8)
		lamps.append(Art.box(self, Vector3(x + sx, 3.0, -HALL.y + 0.15), Vector3(0.3, 0.3, 0.2), _mat("amber_off")))
	lane_lamps.append(lamps)
	var l := OmniLight3D.new()
	l.name = "LaneWarning%d" % li
	l.light_color = Color(1.0, 0.6, 0.15)
	l.light_energy = 0.0
	l.omni_range = 9.0
	l.position = Vector3(x, 3.2, (LANE_NORTH + LANE_SOUTH) / 2)
	add_child(l)
	lane_lights.append(l)


## Lights a lane's warning lamps (on) or puts them out.
func set_lane_warning(li: int, on: bool, energy := 1.0) -> void:
	for m in lane_lamps[li]:
		m.material_override = _mat("amber_on") if on else _mat("amber_off")
	lane_lights[li].light_energy = 1.6 * energy if on else 0.0
	var beacon := gantries[li].get_node_or_null("Beacon") as MeshInstance3D
	if beacon:
		beacon.material_override = _mat("amber_on") if on else _mat("amber_off")


## Which lane a world position is in (-1 if none). Only the lane floor counts, out to its
## hazard edges.
func lane_at(pos: Vector3) -> int:
	var l := to_local(pos)
	if l.z < LANE_NORTH - 1.0 or l.z > LANE_SOUTH:
		return -1
	for i in LANES.size():
		if absf(l.x - LANES[i]) <= LANE_HALF:
			return i
	return -1


# --- Building: the flooded lane -------------------------------------------------------------

func _build_pool() -> void:
	var x0 := POOL.position.x
	var z0 := POOL.position.y
	var w := POOL.size.x
	var d := POOL.size.y
	var c := Vector3(x0 + w / 2, 0, z0 + d / 2)
	# A knee-high tiled kerb round it: you can't walk in.
	var kerb := _mat("wall_low")
	Art.solid(self, Vector3(x0 + w + 0.15, 0.45, c.z), Vector3(0.3, 0.9, d), kerb)
	Art.solid(self, Vector3(c.x, 0.45, z0 - 0.15), Vector3(w + 0.6, 0.9, 0.3), kerb)
	Art.solid(self, Vector3(c.x, 0.45, z0 + d + 0.15), Vector3(w + 0.6, 0.9, 0.3), kerb)
	var water := Art.box(self, Vector3(c.x, WATER_Y, c.z), Vector3(w, 0.02, d), _mat("water"))
	water.name = "Water"
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Murky bottom so the water reads as deep.
	Art.box(self, Vector3(c.x, 0.02, c.z), Vector3(w, 0.02, d), Greybox.mat(Color(0.03, 0.05, 0.045), 0.0, false))
	Greybox.label(self, "LANE 0  -  OUT OF SERVICE", Vector3(x0 + w + 0.31, 0.72, c.z + 5.0), 0.006, Color(0.9, 0.15, 0.1), 32).rotation.y = PI / 2
	# Two cars sunk in it, nose down, roofs and boots out of the water.
	for s in [[Vector3(c.x, -0.25, z0 + 5.0), 0.22, 0.08, Color(0.42, 0.2, 0.12)], [Vector3(c.x + 0.3, -0.45, z0 + 14.0), -0.15, -0.1, Color(0.3, 0.34, 0.32)]]:
		var wreck := Node3D.new()
		wreck.position = s[0]
		wreck.rotation = Vector3(s[1], PI / 2 + s[2], 0.05)
		add_child(wreck)
		var paint := Art.paint(s[3], "car_paint", 1.0)
		Art.box(wreck, Vector3(0, 0.55, 0), Vector3(4.4, 0.7, 1.7), paint)
		Art.box(wreck, Vector3(-0.3, 1.15, 0), Vector3(2.2, 0.55, 1.55), paint)
		Art.box(wreck, Vector3(-0.3, 1.15, 0), Vector3(2.0, 0.45, 1.58), PartLook.glass())
		Art.cylinder(wreck, Vector3(-1.4, 0.25, 0.86), 0.3, 0.2, Art.surface("tyre"), 8, Vector3(PI / 2, 0, 0))


# --- Building: hub, doors, lights, decor ----------------------------------------------------

func _build_hub_dressing() -> void:
	# Raised dry platform in front of the Chute, a mat and the rules sign.
	Art.box(self, CHUTE_POS + Vector3(0, 0.01, -2.2), Vector3(9.0, 0.02, 3.6), Art.surface("diamond_plate"))
	Art.quad(self, Vector3(-5.6, 1.7, HALL.y - 0.02), Vector2(0.9, 0.6), _mat("sign"), Vector3(0, PI, 0))
	# Prop's PA horn above the board.
	var horn := Art.cylinder(self, CHUTE_POS + Vector3(-2.9, 4.4, -0.3), 0.08, 0.5, Art.paint(Color(0.85, 0.82, 0.7), "painted_metal"), 8, Vector3(PI / 2 - 0.3, 0, 0), 0.28)
	horn.name = "PAHorn"
	# A lamp over the hub.
	var l := OmniLight3D.new()
	l.position = CHUTE_POS + Vector3(0, 3.6, -1.8)
	l.light_color = Color(1.0, 0.78, 0.5)
	l.light_energy = 1.2
	l.omni_range = 6.0
	l.add_to_group(&"area_lights")
	add_child(l)
	# Rule signs on the lane posts too.
	for x in LANES:
		Art.quad(self, Vector3(x + LANE_HALF + 0.4, 1.7, LANE_SOUTH + 0.47), Vector2(0.45, 0.3), _mat("sign"), Vector3(0, 0, 0))


func _build_doors() -> void:
	door = AreaDoor.new()
	door.name = "BackLotDoor"
	door.workshop = workshop
	door.label_text = "BACK LOT"
	door.prompt_text = "[E] Back out to the yard"
	door.leaf_color = Color(0.3, 0.45, 0.48)
	add_child(door)
	door.position = DOOR_POS
	door.rotation.y = -PI / 2
	door.target_pos = workshop.back_lot.to_global(BACK_LOT_ARRIVE)
	door.target_yaw = 0.0


## The gate in the Back Lot's south fence. Called by the Workshop once the Back Lot exists.
func build_back_lot_door() -> void:
	var bl := workshop.back_lot
	back_door = AreaDoor.new()
	back_door.name = "WashBayDoor"
	back_door.workshop = workshop
	back_door.key_id = key_id
	back_door.label_text = "WASH BAY"
	back_door.prompt_text = "[E] Go through to the Wash Bay"
	back_door.locked_text = "WASH BAY. Locked. The key's in the catalogue."
	back_door.leaf_color = Color(0.3, 0.45, 0.48)
	back_door.arrive_event = "enter_wash_bay"
	bl.add_child(back_door)
	back_door.position = BACK_LOT_DOOR
	back_door.rotation.y = PI
	back_door.target_pos = to_global(arrive_pos)
	back_door.target_yaw = arrive_yaw
	# A breeze-block surround so the door reads as a way through, not a door in a fence.
	var block := Art.surface("wall", Color(0.7, 0.72, 0.68))
	for sx in [-1.3, 1.3]:
		Art.solid(bl, BACK_LOT_DOOR + Vector3(sx, 1.4, 0.3), Vector3(1.4, 2.8, 0.5), block)
	Art.solid(bl, BACK_LOT_DOOR + Vector3(0, 2.55, 0.3), Vector3(1.2, 0.5, 0.5), block)
	Art.box(bl, BACK_LOT_DOOR + Vector3(0, 3.0, 0.3), Vector3(4.2, 0.12, 0.7), Art.surface("steel_dark"))
	Greybox.label(bl, "WASH BAY", BACK_LOT_DOOR + Vector3(0, 2.6, 0.04), 0.008, Color(0.1, 0.35, 0.38), 48).rotation.y = PI


func _build_lights() -> void:
	# Tube lights in rows over each lane and walkway: cold white-teal.
	var tube := Art.surface("tube", Color(0.85, 1.0, 0.98))
	for x in [-15.5, -11.0, -5.5, 0.0, 5.5, 11.0, 15.5]:
		for z in [-11.0, -2.0, 7.0]:
			var m := Art.box(self, Vector3(x, HEIGHT - 0.55, z), Vector3(0.14, 0.06, 2.4), tube)
			var on_lane: bool = x in LANES
			if not on_lane and absf(x) > 12.0 and z > 6.0:
				continue
			var l := OmniLight3D.new()
			l.position = Vector3(x, HEIGHT - 1.0, z)
			l.light_color = Color(0.82, 0.98, 0.95)
			l.light_energy = 1.1 if on_lane else 0.7
			l.omni_range = 9.5
			l.omni_attenuation = 1.2
			l.add_to_group(&"area_lights")
			l.set_meta(&"fixture_meshes", [m])
			add_child(l)


func _build_decor() -> void:
	# Spare brushes hanging from the roof along the east wall, a hose reel, a mop bucket.
	for i in 3:
		var p := Vector3(18.2, 4.6, -12.0 + i * 3.0)
		Art.cylinder(self, p + Vector3(0, 1.4, 0), 0.02, 1.6, Art.surface("steel_dark"), 4)
		Art.cylinder(self, p, 0.42, 2.2, _mat("brush"), 10)
	Art.cylinder(self, Vector3(19.6, 1.4, -2.0), 0.5, 0.25, Art.paint(Color(0.75, 0.2, 0.12), "painted_metal"), 12, Vector3(0, 0, PI / 2))
	Art.solid(self, Vector3(16.5, 0.25, 4.5), Vector3(0.5, 0.5, 0.5), Art.paint(Color(0.85, 0.7, 0.1), "painted_metal"))
	# Drain channel along the south cross aisle.
	Art.box(self, Vector3(0, 0.012, AISLE_Z + 1.2), Vector3(36.0, 0.01, 0.3), _mat("grate"))
	# Puddles everywhere.
	var wet := Art.surface("oil_stain", Color(0.6, 0.85, 0.85))
	for i in 18:
		var p := Vector3(_rng.randf_range(-12, 18), 0.006 + i * 0.0004, _rng.randf_range(-15, 12))
		var s := _rng.randf_range(0.6, 1.8)
		Art.floor_decal(self, p, Vector2(s, s * 0.7), wet, _rng.randf() * TAU)
	# Steam from the drains between the lanes.
	for p in [Vector3(-5.5, 0, -8.0), Vector3(5.5, 0, 0.0), Vector3(-15.5, 0, 10.0), Vector3(5.5, 0, -14.0)]:
		add_child(_steam(p))
	# Lockers by the hub: past workers' names on them, taped over.
	for i in 4:
		var lp := Vector3(-14.0 + i * 0.62, 1.0, HALL.y - 0.32)
		Art.solid(self, lp, Vector3(0.6, 2.0, 0.5), Art.paint(Color(0.35, 0.45, 0.42), "painted_metal", 3.0))
		Art.box(self, lp + Vector3(0, 0.6, -0.26), Vector3(0.3, 0.06, 0.01), Greybox.mat(Color(0.9, 0.88, 0.8), 0.0, false))
	# The Auditor's time card, taped to the last locker.
	AuditorClue.place(self, "wash_bay", "Every name on these lockers is taped over. Mine too, soon. The water doesn't wash anything off. It only makes it shine for the next one. R.",
		Vector3(-12.14, 1.15, HALL.y - 0.58), PI)
	# Glimpse spots for the horror director: the far ends of the walkways and the pool.
	for p in [Vector3(-5.5, 0, -16.5), Vector3(5.5, 0, -16.5), Vector3(18.5, 0, -14.0), Vector3(-17.0, 0, -16.8)]:
		var m := Marker3D.new()
		m.position = p
		m.add_to_group(&"glimpse_spots")
		add_child(m)


func _steam(p: Vector3) -> CPUParticles3D:
	var s := CPUParticles3D.new()
	s.position = p + Vector3(0, 0.1, 0)
	s.amount = 10
	s.lifetime = 5.0
	s.preprocess = 5.0
	s.direction = Vector3.UP
	s.spread = 15.0
	s.initial_velocity_min = 0.25
	s.initial_velocity_max = 0.5
	s.gravity = Vector3(0, 0.02, 0)
	s.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	s.emission_sphere_radius = 0.4
	s.scale_amount_min = 0.8
	s.scale_amount_max = 1.6
	var q := QuadMesh.new()
	q.size = Vector2(1.2, 1.2)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(0.8, 0.9, 0.88, 0.07)
	m.vertex_color_use_as_albedo = true
	q.material = m
	s.mesh = q
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.3, Color(1, 1, 1, 1))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	s.color_ramp = ramp
	return s


# --- Cars, arms and Gofers --------------------------------------------------------------------

func _on_car_spawned(car: Car, _bay: int) -> void:
	WorkerNote.maybe_place(car, _rng)


## Where the door down to the Undercroft goes (area space, facing +Z into the hall): the
## north wall, east of lane 3. The Undercroft builds it there.
func undercroft_door_spot() -> Transform3D:
	return Transform3D(Basis(), Vector3(16.5, 0, -HALL.y + 0.06))


## Arms stand on the walkway to the west of their car, clear of the lane and the gantry.
func arm_mount(i: int) -> Transform3D:
	var b: Dictionary = bays[i]
	return Transform3D(Basis(Vector3.UP, -PI / 2), b.pos + Vector3(-LANE_HALF - 0.85, 0, 0))


## Down the walkway beside the lane to the cross aisle, along it, then up to the target.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var a := to_local(from)
	var d := to_local(dest)
	var pts: Array[Vector3] = []
	if absf(a.x - d.x) > 0.5:
		if a.z < AISLE_Z - 0.5:
			pts.append(Vector3(a.x, 0, AISLE_Z))
		pts.append(Vector3(d.x, 0, AISLE_Z))
	pts.append(Vector3(d.x, 0, d.z))
	var out: Array[Vector3] = []
	for p in pts:
		out.append(to_global(p) * Vector3(1, 0, 1) + Vector3(0, global_position.y, 0))
	return out


func gofer_home(i: int) -> Vector3:
	return Vector3(-3.0 + i * 0.9, 0, AISLE_Z + 2.4)


func _on_part_consumed(part: Part, value: int) -> void:
	super(part, value)
	if part.def.category == &"cats":
		Prop.event("wash_first_cat")


func _on_item_bought(id: StringName) -> void:
	super(id)
	if id == &"angle_grinder":
		Prop.event("bought_angle_grinder")


func _restore_extra(_d: Dictionary) -> void:
	for i in gantries.size():
		set_lane_warning(i, false)
