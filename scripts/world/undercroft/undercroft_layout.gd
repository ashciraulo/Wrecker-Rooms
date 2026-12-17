class_name UndercroftLayout
extends RefCounted
## Builds the Undercroft's car park geometry into a node: floor, low ceiling, walls, the
## pillar grid, sodium lights per section, charging points, the stairs down from the Wash Bay
## and the ramp that keeps going down. Kept apart from Undercroft so the area class stays
## about gameplay. Distances are metres; +Z is south, +X east (the dark end).
##
## Plan view (x from -30 to 30, z from -17 to 17):
##   x < -11.25          HUB: always lit. Chute, quota board, clock, catalogue, stairs up.
##   -11.25 .. 3.75      SECTION A: lit sodium bays. Its bank can fail (TorchRule).
##   3.75 .. 18.75       SECTION B: unlit, two lit pillars with chargers (islands of light).
##   18.75 .. 30         THE DEEP: unlit, no chargers. The ramp down opens off its east wall.
## Parking rows: north (z = -12) and south (z = 12); the aisle runs between them.

const HALF := Vector2(30.0, 17.0)
const CEIL := 3.0
const PILLAR_X := [-26.25, -18.75, -11.25, -3.75, 3.75, 11.25, 18.75, 26.25]
const PILLAR_Z := [-7.0, 7.0]
const PILLAR := 0.6
const ROW_Z := 12.0
const BAY_X := [-15.0, -7.5, 0.0, 7.5, 15.0, 22.5]

const SODIUM := Color(1.0, 0.55, 0.18)

## Sections: rect in local XZ (x, z, w, d) or a circle (centre x, z, radius) for a lit pillar.
## "lit": has lamps; "fails": TorchRule can switch it off for a while.
const SECTIONS := {
	"hub": {"rect": Rect2(-30.0, -17.0, 18.75, 34.0), "lit": true, "fails": false, "label": "P1  STAFF"},
	"a": {"rect": Rect2(-11.25, -17.0, 15.0, 34.0), "lit": true, "fails": true, "label": "P1  A"},
	"b": {"rect": Rect2(3.75, -17.0, 15.0, 34.0), "lit": false, "fails": false, "label": "P1  B"},
	"deep": {"rect": Rect2(18.75, -17.0, 11.25, 34.0), "lit": false, "fails": false, "label": "P1  C"},
	"pillar_bn": {"circle": Vector3(11.25, -7.0, 2.8), "lit": true, "fails": false},
	"pillar_bs": {"circle": Vector3(11.25, 7.0, 2.8), "lit": true, "fails": false},
}
## Lamps (ceiling positions, x z) per lit section.
const LAMPS := {
	"hub": [Vector2(-22.5, -3.0), Vector2(-22.5, 3.0), Vector2(-15.0, -12.0), Vector2(-15.0, 12.0), Vector2(-15.0, 0.0), Vector2(-26.0, -12.5), Vector2(-26.0, 12.5)],
	"a": [Vector2(-7.5, -12.0), Vector2(0.0, -12.0), Vector2(-7.5, 12.0), Vector2(0.0, 12.0), Vector2(-3.75, 0.0)],
	"pillar_bn": [Vector2(11.25, -7.0)],
	"pillar_bs": [Vector2(11.25, 7.0)],
}
## Charging points on pillars: (x, z, face) where face is the side of the pillar it's on (+1
## south, -1 north, facing the aisle).
const CHARGERS := [Vector3(-18.75, -7.0, 1.0), Vector3(-18.75, 7.0, -1.0), Vector3(-3.75, -7.0, 1.0),
	Vector3(-3.75, 7.0, -1.0), Vector3(11.25, -7.0, 1.0), Vector3(11.25, 7.0, -1.0)]

## The ramp: a corridor off the east wall going down forever (see Undercroft._update_ramp).
const RAMP_X0 := 30.0
const RAMP_LEN := 96.0
const RAMP_W := 6.0
const RAMP_SLOPE := 0.125
## The ramp's pattern repeats every PERIOD m; past LOOP_AT, the player is moved back
## LOOP_SHIFT m (and up LOOP_SHIFT * slope), which looks the same.
const RAMP_PERIOD := 12.0
const LOOP_AT := 72.0
const LOOP_SHIFT := 24.0

## Where the stairs from the Wash Bay come down (north-west corner) and where you arrive.
const STAIRS := Vector3(-22.5, 0, -14.6)
## The Chute, in the hub, facing south (board, clock and catalogue line up beside it).
const HUB_CHUTE := Vector3(-20.0, 0, -4.0)
const ARRIVE := Vector3(-22.5, 0.05, -11.0)

var root: Node3D
## Section id -> {"lights": Array[Light3D], "lamps": Array[MeshInstance3D]}
var section_nodes: Dictionary = {}
var ramp_signs: Array[Label3D] = []
var chargers: Array[Node3D] = []
var _mats: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _init(p_root: Node3D) -> void:
	root = p_root
	_rng.seed = 7741


func build() -> void:
	for id in SECTIONS:
		section_nodes[id] = {"lights": [], "lamps": []}
	_build_shell()
	_build_pillars()
	_build_markings()
	_build_lamps()
	_build_chargers()
	_build_stairs()
	_build_ramp()
	_build_decor()


func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match key:
		"floor": m = Art.make("concrete", Color(0.62, 0.6, 0.56), {"scale": 0.35, "world": true, "rough": 0.95, "spec": 0.15})
		"ceiling": m = Art.make("concrete", Color(0.5, 0.49, 0.47), {"scale": 0.35, "world": true, "rough": 1.0, "spec": 0.05})
		"wall": m = Art.make("block_wall", Color(0.58, 0.56, 0.52), {"scale": 1.0, "world": true})
		"pillar": m = Art.make("concrete", Color(0.72, 0.7, 0.66), {"scale": 0.6, "world": true})
		"pillar_band": m = Art.make("hazard", Color(1, 1, 1), {"scale": 2.5})
		"line": m = Art.make("concrete", Color(1.1, 1.05, 0.9), {"scale": 0.5, "world": true})
		"yellow": m = Art.surface("yellow_line")
		"lamp_lit": m = Art.make("", SODIUM, {"emit": SODIUM, "emit_energy": 3.0})
		"lamp_dead": m = Art.make("", Color(0.25, 0.2, 0.15), {})
		"steel": m = Art.surface("steel_dark")
		"charger": m = Art.paint(Color(0.2, 0.32, 0.22), "painted_metal", 3.0)
		"led": m = Art.make("", Color(0.3, 1.0, 0.4), {"emit": Color(0.3, 1.0, 0.4), "emit_energy": 2.0})
		"pipe": m = Art.paint(Color(0.55, 0.15, 0.1), "painted_metal", 3.0)
		"duct": m = Art.make("steel", Color(0.6, 0.6, 0.58), {"scale": 1.5, "metal": 0.4})
		_:
			m = Art.surface("concrete")
	_mats[key] = m
	return m


## The north wall from a to b (x), less the doorway behind the stairwell.
func _north_spans(a: float, b: float) -> Array[Vector2]:
	var g := AreaDoor.DOORWAY_W / 2
	var out: Array[Vector2] = [Vector2(a, STAIRS.x - g), Vector2(STAIRS.x + g, b)]
	return out


## The doorway in the north wall (area space, local -Z out of the car park).
static func entrance() -> Transform3D:
	return Transform3D(Basis(), Vector3(STAIRS.x, 0, -HALF.y - 0.3))


func _solid(center: Vector3, size: Vector3, m: Material) -> StaticBody3D:
	return Art.solid(root, center, size, m)


# --- Shell ---------------------------------------------------------------------------------

func _build_shell() -> void:
	# The floor and ceiling in 7.5 m tiles, so no one mesh is touched by too many lights
	# (the Compatibility renderer caps lights per object).
	var tile := 7.5
	var nx := int(2.0 * HALF.x / tile)
	var nz := int(ceil(2.0 * HALF.y / tile))
	var dz := 2.0 * HALF.y / nz
	for i in nx:
		for k in nz:
			var c := Vector3(-HALF.x + tile * (i + 0.5), 0, -HALF.y + dz * (k + 0.5))
			Art.box(root, c + Vector3(0, -0.1, 0), Vector3(tile, 0.2, dz), mat("floor"))
			Art.box(root, c + Vector3(0, CEIL + 0.1, 0), Vector3(tile, 0.2, dz), mat("ceiling"))
	# One collision slab under it all, and one over it (low ceiling: no jumping on cars to escape).
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = Greybox.LAYER_WORLD
	floor_body.collision_mask = 0
	root.add_child(floor_body)
	Greybox.box_shape(floor_body, Vector3(0, -0.1, 0), Vector3(2.0 * HALF.x, 0.2, 2.0 * HALF.y))
	Greybox.box_shape(floor_body, Vector3(0, CEIL + 0.1, 0), Vector3(2.0 * HALF.x, 0.2, 2.0 * HALF.y))
	var t := 0.3
	# North and south walls.
	# North and south walls; the north one has the doorway to the Workshop's hallway, at the
	# back of the stairwell.
	_solid(Vector3(0, CEIL / 2, HALF.y + t / 2), Vector3(2.0 * HALF.x + 2.0 * t, CEIL, t), mat("wall"))
	for span in _north_spans(-HALF.x - t, HALF.x + t):
		_solid(Vector3((span.x + span.y) / 2, CEIL / 2, -HALF.y - t / 2), Vector3(span.y - span.x, CEIL, t), mat("wall"))
	_solid(Vector3(STAIRS.x, (AreaDoor.DOORWAY_H + CEIL) / 2, -HALF.y - t / 2), Vector3(AreaDoor.DOORWAY_W, CEIL - AreaDoor.DOORWAY_H, t), mat("wall"))
	# West wall, whole.
	_solid(Vector3(-HALF.x - t / 2, CEIL / 2, 0), Vector3(t, CEIL, 2.0 * HALF.y), mat("wall"))
	# East wall with the ramp mouth in the middle of the aisle.
	var gap := RAMP_W
	var seg := HALF.y - gap / 2
	for sz in [-1.0, 1.0]:
		_solid(Vector3(HALF.x + t / 2, CEIL / 2, sz * (gap / 2 + seg / 2)), Vector3(t, CEIL, seg), mat("wall"))
	# A low beam over the ramp mouth.
	_solid(Vector3(HALF.x + t / 2, CEIL - 0.25, 0), Vector3(t, 0.5, gap), mat("wall"))
	# Wall paint: a dark band at the bottom and a yellow stripe.
	for sz in [-1.0, 1.0]:
		var z: float = sz * (HALF.y - 0.01)
		var spans: Array[Vector2] = [Vector2(-HALF.x, HALF.x)]
		if sz < 0.0:
			spans = _north_spans(-HALF.x, HALF.x)
		for span in spans:
			var cx := (span.x + span.y) / 2
			var band := Art.box(root, Vector3(cx, 0.5, z), Vector3(span.y - span.x, 1.0, 0.02), Art.make("wall_scuffs", Color(0.25, 0.24, 0.22), {"scale": 1.25, "world": true, "mask": true}))
			band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			Art.box(root, Vector3(cx, 1.02, z), Vector3(span.y - span.x, 0.06, 0.025), mat("yellow"))
	# Ducts and a pipe run along the ceiling.
	for z in [-9.5, 9.5]:
		Art.box(root, Vector3(0, CEIL - 0.22, z), Vector3(2.0 * HALF.x, 0.3, 0.5), mat("duct"))
	Art.cylinder(root, Vector3(0, CEIL - 0.12, -3.2), 0.08, 2.0 * HALF.x, mat("pipe"), 8, Vector3(0, 0, PI / 2))


func _build_pillars() -> void:
	for x in PILLAR_X:
		for z in PILLAR_Z:
			var p := _solid(Vector3(x, CEIL / 2, z), Vector3(PILLAR, CEIL, PILLAR), mat("pillar"))
			p.name = "Pillar_%d_%d" % [int(x), int(z)]
			# Hazard band at bumper height.
			Art.box(p, Vector3(0, -CEIL / 2 + 0.45, 0), Vector3(PILLAR + 0.02, 0.4, PILLAR + 0.02), mat("pillar_band"))
			# The section letter on the aisle faces.
			var sec := _section_label_at(Vector2(x, z))
			for face in [-1.0, 1.0]:
				var l := Greybox.label(p, sec, Vector3(0, 0.25, face * (PILLAR / 2 + 0.012)), 0.006, Color(0.92, 0.9, 0.82), 48)
				l.rotation.y = 0.0 if face > 0 else PI
	# Pillars down the middle of the wall rows, half sunk into the walls.
	for x in PILLAR_X:
		for sz in [-1.0, 1.0]:
			_solid(Vector3(x, CEIL / 2, sz * (HALF.y - 0.2)), Vector3(PILLAR, CEIL, 0.5), mat("pillar"))


func _section_label_at(p: Vector2) -> String:
	if p.x < -11.25:
		return "S"
	if p.x < 3.75:
		return "A"
	if p.x < 18.75:
		return "B"
	return "C"


func _build_markings() -> void:
	# Bay lines: a white line between bays, and a number painted at the head of each.
	var n := 1
	for sz in [-1.0, 1.0]:
		for x in BAY_X:
			for dx in [-3.75]:
				Art.box(root, Vector3(x + dx, 0.004, sz * ROW_Z), Vector3(0.12, 0.01, 5.4), mat("line"))
			var lab := Greybox.label(root, "%02d" % n, Vector3(x, 0.006, sz * (ROW_Z + 3.2)), 0.012, Color(0.85, 0.84, 0.78), 64)
			lab.rotation = Vector3(-PI / 2, 0 if sz < 0 else PI, 0)
			n += 1
	# Aisle centre arrows pointing at the ramp.
	for x in [-6.0, 6.0, 18.0]:
		Art.box(root, Vector3(x, 0.004, 0), Vector3(3.0, 0.01, 0.16), mat("line"))
		for s in [-1.0, 1.0]:
			var head := Art.box(root, Vector3(x + 1.35, 0.004, s * 0.3), Vector3(0.9, 0.01, 0.14), mat("line"))
			head.rotation.y = s * 0.7
	# Oil and damp.
	var stain := Art.surface("oil_stain")
	for i in 26:
		var p := Vector3(_rng.randf_range(-28, 28), 0.006 + i * 0.0004, _rng.randf_range(-16, 16))
		var s := _rng.randf_range(0.7, 2.4)
		Art.floor_decal(root, p, Vector2(s, s * 0.7), stain, _rng.randf() * TAU)


# --- Lights and chargers -----------------------------------------------------------------

func _build_lamps() -> void:
	for id in LAMPS:
		for p in LAMPS[id]:
			_lamp(id, Vector3(p.x, CEIL - 0.05, p.y))
	# Dead fittings in the dark sections, so it reads as "the lights are off", not "no lights".
	for x in [7.5, 15.0, 22.5, 26.0]:
		for z in [-12.0, 0.0, 12.0]:
			if Vector2(x, z) in [Vector2(11.25, -7.0), Vector2(11.25, 7.0)]:
				continue
			var f := Art.box(root, Vector3(x, CEIL - 0.06, z), Vector3(0.22, 0.1, 1.1), mat("lamp_dead"))
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _lamp(section: String, pos: Vector3) -> void:
	var housing := Art.box(root, pos + Vector3(0, -0.02, 0), Vector3(0.28, 0.08, 1.2), mat("steel"))
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tube := Art.box(root, pos + Vector3(0, -0.07, 0), Vector3(0.16, 0.05, 1.05), mat("lamp_lit"))
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.name = "Sodium_%s_%d" % [section, section_nodes[section].lights.size()]
	light.light_color = SODIUM
	light.light_energy = 2.6 if section.begins_with("pillar") else 3.2
	light.omni_range = 5.0 if section.begins_with("pillar") else 9.5
	light.omni_attenuation = 0.9
	light.shadow_enabled = false
	light.position = pos + Vector3(0, -0.3, 0)
	light.add_to_group(&"area_lights")
	light.set_meta(&"fixture_meshes", [tube])
	light.set_meta(&"section", section)
	light.set_meta(&"base_energy", light.light_energy)
	root.add_child(light)
	section_nodes[section].lights.append(light)
	section_nodes[section].lamps.append(tube)


func _build_chargers() -> void:
	for c in CHARGERS:
		var face: float = c.z
		var base := Vector3(c.x, 0, c.y + face * (PILLAR / 2 + 0.06))
		var node := Node3D.new()
		node.name = "Charger_%d_%d" % [int(c.x), int(c.y)]
		node.position = base
		root.add_child(node)
		Art.box(node, Vector3(0, 1.25, 0), Vector3(0.34, 0.5, 0.1), mat("charger"))
		var led := Art.box(node, Vector3(0, 1.42, face * 0.052), Vector3(0.06, 0.06, 0.01), mat("led"))
		led.name = "LED"
		var plate := Greybox.label(node, "CHARGE", Vector3(0, 1.18, face * 0.053), 0.0028, Color(0.9, 0.95, 0.85), 32)
		plate.rotation.y = 0.0 if face > 0 else PI
		Art.cylinder(node, Vector3(0, 0.6, face * 0.02), 0.02, 1.0, mat("steel"), 5)
		chargers.append(node)


# --- Stairs up and the ramp down ----------------------------------------------------------

func _build_stairs() -> void:
	# A concrete stairwell box in the north-west corner; the doorway at its back leads to
	# the hallway up to the Workshop.
	var s := STAIRS
	_solid(s + Vector3(-2.2, CEIL / 2, 0.6), Vector3(0.25, CEIL, 4.0), mat("wall"))
	_solid(s + Vector3(2.2, CEIL / 2, 0.6), Vector3(0.25, CEIL, 4.0), mat("wall"))
	Greybox.label(root, "STAIRS  UP", s + Vector3(0, 2.55, 2.0), 0.006, Color(0.95, 0.9, 0.7), 48)
	Greybox.label(root, "P1", s + Vector3(-1.4, 2.55, 2.0), 0.01, Color(0.95, 0.6, 0.2), 64)


func _build_ramp() -> void:
	var holder := Node3D.new()
	holder.name = "Ramp"
	root.add_child(holder)
	var ang := atan(RAMP_SLOPE)
	var len := RAMP_LEN / cos(ang)
	var mid := Vector3(RAMP_X0 + RAMP_LEN / 2, -RAMP_LEN / 2 * RAMP_SLOPE, 0)
	# Floor and ceiling as tilted slabs, in 12 m pieces (light limits again).
	var pieces := int(RAMP_LEN / RAMP_PERIOD)
	for i in pieces:
		var x := RAMP_X0 + RAMP_PERIOD * (i + 0.5)
		var y := -(x - RAMP_X0) * RAMP_SLOPE
		var f := Art.box(holder, Vector3(x, y - 0.1, 0), Vector3(RAMP_PERIOD / cos(ang) + 0.02, 0.2, RAMP_W), mat("floor"))
		f.rotation.z = -ang
		var c := Art.box(holder, Vector3(x, y + CEIL + 0.1, 0), Vector3(RAMP_PERIOD / cos(ang) + 0.02, 0.2, RAMP_W), mat("ceiling"))
		c.rotation.z = -ang
		for sz in [-1.0, 1.0]:
			var w := Art.box(holder, Vector3(x, y + CEIL / 2, sz * (RAMP_W / 2 + 0.15)), Vector3(RAMP_PERIOD / cos(ang) + 0.02, CEIL + 0.6, 0.3), mat("wall"))
			w.rotation.z = -ang
			# Kerb and a yellow stripe, repeating exactly every period.
			var k := Art.box(holder, Vector3(x, y + 0.1, sz * (RAMP_W / 2 - 0.2)), Vector3(RAMP_PERIOD / cos(ang), 0.2, 0.4), mat("pillar"))
			k.rotation.z = -ang
			var stripe := Art.box(holder, Vector3(x, y + 1.0, sz * (RAMP_W / 2 - 0.01)), Vector3(RAMP_PERIOD / cos(ang), 0.06, 0.02), mat("yellow"))
			stripe.rotation.z = -ang
		# A level sign on the wall at the start of each period; Undercroft renumbers them.
		var sx := RAMP_X0 + RAMP_PERIOD * i + 1.0
		var sign := Greybox.label(holder, "P%d" % (i + 2), Vector3(sx, -(sx - RAMP_X0) * RAMP_SLOPE + 2.0, -RAMP_W / 2 + 0.02), 0.012, Color(0.95, 0.6, 0.2), 64)
		sign.name = "LevelSign%d" % i
		ramp_signs.append(sign)
		var arrow := Greybox.label(holder, "DOWN", Vector3(sx, -(sx - RAMP_X0) * RAMP_SLOPE + 1.6, -RAMP_W / 2 + 0.02), 0.005, Color(0.85, 0.84, 0.78), 48)
		arrow.name = "DownSign%d" % i
		# Dead lamp every period.
		var dl := Art.box(holder, Vector3(x, y + CEIL - 0.06, 0), Vector3(0.22, 0.1, 1.1), mat("lamp_dead"))
		dl.rotation.z = -ang
	# Collision: one tilted floor, ceiling and two walls for the whole ramp.
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.position = mid
	body.rotation.z = -ang
	holder.add_child(body)
	Greybox.box_shape(body, Vector3(0, -0.1, 0), Vector3(len, 0.2, RAMP_W))
	Greybox.box_shape(body, Vector3(0, CEIL + 0.1, 0), Vector3(len, 0.2, RAMP_W))
	for sz in [-1.0, 1.0]:
		Greybox.box_shape(body, Vector3(0, CEIL / 2, sz * (RAMP_W / 2 + 0.15)), Vector3(len, CEIL + 0.6, 0.3))
	# The far end is capped (never reached: the loop turns you round first).
	var end_x := RAMP_X0 + RAMP_LEN
	_solid(Vector3(end_x + 0.2, -RAMP_LEN * RAMP_SLOPE + CEIL / 2, 0), Vector3(0.4, CEIL + 1.0, RAMP_W), mat("wall"))
	# Sign over the mouth.
	Greybox.label(root, "TO P2  >", Vector3(HALF.x - 0.02, 2.5, 0), 0.008, Color(0.95, 0.6, 0.2), 64).rotation.y = -PI / 2


## Sets the ramp's level numbers: sign i shows P(first + i).
func number_ramp(first: int) -> void:
	for i in ramp_signs.size():
		ramp_signs[i].text = "P%d" % (first + i)


# --- Decor ---------------------------------------------------------------------------------

func _build_decor() -> void:
	# Wheel stops at the head of every bay.
	for sz in [-1.0, 1.0]:
		for x in BAY_X:
			Art.solid(root, Vector3(x, 0.07, sz * (ROW_Z + 2.9)), Vector3(1.6, 0.14, 0.22), mat("pillar"))
	# Abandoned trolley, cones, a mattress in the dark end: someone slept down here.
	for p in [Vector3(-9.0, 0, 4.2), Vector3(14.0, 0, -4.4), Vector3(24.0, 0, 3.6)]:
		var cone := Art.cylinder(root, p + Vector3(0, 0.3, 0), 0.16, 0.6, Art.paint(Color(0.9, 0.4, 0.1), "painted_metal"), 8, Vector3.ZERO, 0.03)
		cone.name = "Cone"
	var bed := Art.box(root, Vector3(27.6, 0.1, -15.4), Vector3(1.9, 0.2, 0.9), Art.paint(Color(0.55, 0.5, 0.42), "seat_fabric", 2.0))
	bed.rotation.y = 0.15
	for i in 3:
		Art.box(root, Vector3(26.4 + i * 0.3, 0.12, -14.6), Vector3(0.24, 0.24, 0.3), Art.surface("cardboard"))
	# Glimpse spots: far ends of the dark rows and the ramp mouth.
	for p in [Vector3(26.5, 0, -12.0), Vector3(26.5, 0, 12.0), Vector3(24.0, 0, 0.0), Vector3(16.5, 0, -14.5), Vector3(16.5, 0, 14.5), Vector3(36.0, -0.75, 0.0)]:
		var m := Marker3D.new()
		m.position = p
		m.add_to_group(&"glimpse_spots")
		m.set_meta(&"area", &"undercroft")
		root.add_child(m)
