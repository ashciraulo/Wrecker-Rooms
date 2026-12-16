class_name Assembly
extends Node3D
## Area 5: the Assembly. A production line in a space with no walls or ceiling, conveyors
## running into fog in every direction. Cars come down the line endlessly; the player strips
## them at four stations and keeps the line moving. The reveal and the endings happen here.
##
## Built far off from the Workshop at ORIGIN, like the other areas. Area space: the line runs
## along +X through the middle; the foreman's island (Chute, board, clock, catalogue) sits on
## the +Z side, facing the line.

const ORIGIN := Vector3(0, 0, 300)
const ISLAND_Z := 9.0
const FLOOR_HALF := 70.0
## The Auditor's old clock shows up out here, at the end of a dim walkway, once it's time.
const AUDITOR_CLOCK_SPOT := Vector3(-30, 0, 20)
const GLIMPSE_SPOTS := [Vector3(-30, 0, 22), Vector3(36, 0, -16), Vector3(-42, 0, -18), Vector3(8, 0, -36), Vector3(44, 0, 14)]
## Where the Overtime walks in from, out of the fog.
const OVERTIME_ENTRIES := [Vector3(-40, 0, 6), Vector3(40, 0, 6), Vector3(0, 0, -30), Vector3(0, 0, 34)]
const SKY := Color(0.05, 0.05, 0.055)

var workshop: Node3D
var player: Node3D
var line: AssemblyLine
var finale: Finale
var horror: AssemblyHorror
var env: Environment
var _rng := RandomNumberGenerator.new()


# --- Queries used by the line, the rule, the horror and the endings ----------------------

static func is_assembly_point(pos: Vector3) -> bool:
	return pos.z > 140.0


func is_player_inside() -> bool:
	return player != null and is_assembly_point(player.global_position)


func auditor_clock_spot() -> Vector3:
	return AUDITOR_CLOCK_SPOT


func queue_special(kind: StringName) -> void:
	line.queue_special(kind)


func glimpse_spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for s in GLIMPSE_SPOTS:
		out.append(to_global(s))
	return out


func overtime_entries() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for s in OVERTIME_ENTRIES:
		out.append(to_global(s))
	return out


# --- Building ------------------------------------------------------------------------------

func build_assembly() -> void:
	_rng.seed = 5150
	line = AssemblyLine.new()
	line.name = "Line"
	line.area = self
	add_child(line)
	_build_floor()
	_build_island()
	_build_lamps()
	_build_far_lines()
	_build_walkway()
	AuditorClue.place(self, "assembly", "They put my card back in the rack face down so I'd stop looking at it. Turn yours over. Punch it the other way. The clock remembers when you came in. R.",
		Vector3(AssemblyLine.CRUSHER_X + 2.61, 1.3, -2.4), PI / 2)
	line.car_shipped.connect(func(_c): Prop.event("first_line_car"))
	line.car_arrived.connect(_on_car_arrived)


func _on_car_arrived(car: Car, _station: int) -> void:
	if is_player_inside() and car.get_meta(&"name_tag", "") != "" and GameState.get_stat(&"line_shipped") >= 2:
		Prop.event("first_name_tag")


## The Assembly's sky: near-black, with thick grey fog that hides where the floor ends.
func make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.56, 0.6)
	e.ambient_light_energy = 0.32
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.1
	e.fog_enabled = true
	e.fog_light_color = Color(0.16, 0.16, 0.17)
	e.fog_density = 0.045
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = 1.1
	env = e
	return e


func _build_floor() -> void:
	# Dark steel floor plates to the edge of the fog. No walls. No ceiling.
	var plate := Art.paint(Color(0.24, 0.24, 0.25), "diamond_plate", 0.5)
	Art.solid(self, Vector3(0, -0.1, 0), Vector3(FLOOR_HALF * 2.0, 0.2, FLOOR_HALF * 2.0), Art.surface("concrete", Color(0.36, 0.36, 0.38)))
	for z in [-4.0, 4.0]:
		Art.box(self, Vector3(0, 0.003, z), Vector3(80.0, 0.006, 3.0), plate)
	# Walkway lines painted out from the island into the dark.
	var yellow := Art.surface("yellow_line")
	for x in [-2.0, 2.0]:
		Art.box(self, Vector3(x, 0.006, ISLAND_Z + 15.0), Vector3(0.12, 0.012, 24.0), yellow)


func _build_island() -> void:
	# A free-standing back panel with the board and the clock on it, the Chute in front.
	var panel := Art.paint(Color(0.35, 0.36, 0.34), "painted_metal", 2.0)
	var back_z := ISLAND_Z + 1.6
	Art.solid(self, Vector3(0, 2.0, back_z), Vector3(14.0, 4.0, 0.25), panel)
	Art.box(self, Vector3(0, 0.6, back_z - 0.14), Vector3(14.0, 1.2, 0.04), Art.surface("wall_lower"))
	Art.box(self, Vector3(0, 4.05, back_z), Vector3(14.4, 0.15, 0.4), Art.surface("steel_dark"))
	Art.sign_text(self, "ASSEMBLY", Vector3(0, 3.55, back_z - 0.14), 0.02, Color(0.88, 0.85, 0.7), 64).rotation.y = PI
	# Platform under the island.
	Art.solid(self, Vector3(0, 0.05, ISLAND_Z), Vector3(14.0, 0.1, 3.4), Art.surface("diamond_plate"))
	Art.box(self, Vector3(0, 0.11, ISLAND_Z - 1.72), Vector3(14.0, 0.02, 0.1), Art.surface("hazard"))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 4.6, ISLAND_Z - 1.0)
	lamp.light_color = Color(1.0, 0.86, 0.62)
	lamp.light_energy = 1.4
	lamp.omni_range = 9.0
	lamp.add_to_group(&"area_lights")
	add_child(lamp)


## Big industrial pendants over each station, on cables that go up into the dark.
func _build_lamps() -> void:
	var shade := Art.paint(Color(0.22, 0.24, 0.22), "painted_metal", 3.0)
	var bulb := Greybox.mat(Color(1.0, 0.9, 0.7), 3.0, false)
	var xs := [-25.0, -15.0, -5.0, 5.0, 15.0, 25.0]
	for x in xs:
		var top := 9.0
		Art.cylinder(self, Vector3(x, top + 6.0, 0), 0.02, 12.0, Art.surface("steel_dark"), 4)
		Art.cylinder(self, Vector3(x, top, 0), 0.25, 0.4, shade, 10, Vector3.ZERO, 0.08)
		Art.cylinder(self, Vector3(x, top - 0.28, 0), 0.7, 0.18, shade, 12, Vector3.ZERO, 0.25)
		var b := Art.cylinder(self, Vector3(x, top - 0.35, 0), 0.14, 0.1, bulb, 8)
		var l := SpotLight3D.new()
		l.position = Vector3(x, top - 0.4, 0)
		l.rotation.x = -PI / 2
		l.light_color = Color(1.0, 0.86, 0.6)
		l.light_energy = 6.0
		l.spot_range = 14.0
		l.spot_angle = 42.0
		l.spot_attenuation = 0.8
		l.shadow_enabled = absf(x) < 20.0
		l.add_to_group(&"area_lights")
		l.set_meta(&"fixture_meshes", [b])
		add_child(l)


## Other lines out in the fog, running for ever, with cars that never stop and figures
## standing at them who never move. Visual only; nothing out there can be reached.
func _build_far_lines() -> void:
	var belt := Art.surface("rubber")
	var rail := Art.surface("steel_dark")
	var body_mats := []
	for c in [Color(0.4, 0.4, 0.4), Color(0.3, 0.32, 0.35), Color(0.45, 0.2, 0.17), Color(0.6, 0.58, 0.52)]:
		body_mats.append(Art.paint(c))
	var black := Greybox.mat(Color(0.04, 0.04, 0.045), 0.0, false)
	for z in [-26.0, -48.0, 30.0, 52.0]:
		Art.box(self, Vector3(0, 0.25, z), Vector3(FLOOR_HALF * 2.0, 0.5, 2.8), belt)
		Art.box(self, Vector3(0, 0.52, z - 1.45), Vector3(FLOOR_HALF * 2.0, 0.08, 0.1), rail)
		Art.box(self, Vector3(0, 0.52, z + 1.45), Vector3(FLOOR_HALF * 2.0, 0.08, 0.1), rail)
		var flow := FarFlow.new()
		flow.name = "FarFlow"
		add_child(flow)
		flow.position = Vector3(0, 0.5, z)
		flow.speed = 1.2 + _rng.randf() * 0.8
		for i in 12:
			var car := Node3D.new()
			flow.add_child(car)
			car.position.x = -FLOOR_HALF + i * (FLOOR_HALF * 2.0 / 12.0)
			var m: Material = body_mats[_rng.randi() % body_mats.size()]
			Art.box(car, Vector3(0, 0.55, 0), Vector3(4.4, 0.7, 1.7), m)
			Art.box(car, Vector3(-0.2, 1.15, 0), Vector3(2.2, 0.55, 1.5), m)
			flow.cars.append(car)
		# Workers who stand at the far lines. They don't move. They're always facing you.
		for i in 3:
			var fig := Node3D.new()
			add_child(fig)
			fig.position = Vector3(_rng.randf_range(-40, 40), 0, z + (2.2 if z < 0 else -2.2))
			fig.add_to_group(&"assembly_watchers")
			Art.box(fig, Vector3(0, 0.9, 0), Vector3(0.45, 1.0, 0.25), black)
			Art.box(fig, Vector3(0, 1.62, 0), Vector3(0.24, 0.28, 0.22), black)
			for sx in [-0.12, 0.12]:
				Art.box(fig, Vector3(sx, 0.22, 0), Vector3(0.11, 0.44, 0.11), black)


## A dim walkway of floor lamps out to where the old clock appears.
func _build_walkway() -> void:
	var from := Vector3(-6, 0, ISLAND_Z + 2.0)
	var to := AUDITOR_CLOCK_SPOT
	var n := 6
	for i in n:
		var p := from.lerp(to, float(i + 1) / float(n + 1))
		Art.cylinder(self, p + Vector3(0, 0.5, 0), 0.04, 1.0, Art.surface("steel_dark"), 6)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 1.1, 0)
		l.light_color = Color(0.7, 0.85, 1.0)
		l.light_energy = 0.35
		l.omni_range = 3.0
		add_child(l)
		Art.cylinder(self, p + Vector3(0, 1.05, 0), 0.08, 0.1, Greybox.mat(Color(0.7, 0.85, 1.0), 1.5, false), 6)


func _process(_delta: float) -> void:
	# The far watchers always face the player.
	if player and is_player_inside():
		for w in get_tree().get_nodes_in_group(&"assembly_watchers"):
			var t := Vector3(player.global_position.x, w.global_position.y, player.global_position.z)
			if t.distance_to(w.global_position) > 0.5:
				w.look_at(t, Vector3.UP)


## Cars on a far line, sliding along for ever and wrapping round in the fog.
class FarFlow extends Node3D:
	var speed := 1.5
	var cars: Array[Node3D] = []

	func _process(delta: float) -> void:
		for c in cars:
			c.position.x += speed * delta
			if c.position.x > Assembly.FLOOR_HALF:
				c.position.x -= Assembly.FLOOR_HALF * 2.0
