class_name BackroomsKit
extends RefCounted
## The backrooms art kit: mono-yellow wallpaper, damp carpet, drop ceilings, buzzing light
## panels and exit signs, plus a builder for hallways laid out on a grid of square cells.
## Textures come from tools/make_backrooms_textures.py. All surfaces repeat every 2 m in
## world space, so a hallway shifted by a whole number of cells looks exactly the same
## (ExitHallway's endless loop relies on that).

const LIGHT_COLOR := Color(1.0, 0.95, 0.74)
## The backrooms glow a little on their own: that flat, shadowless, everywhere-lit look, and
## they still read in dark areas where real lights run out (Compatibility caps lights per mesh).
const SELF_LIT := 0.22

static var _cache: Dictionary = {}


static func mat(mat_name: String) -> ShaderMaterial:
	if _cache.has(mat_name):
		return _cache[mat_name]
	var m: ShaderMaterial
	match mat_name:
		"wallpaper":
			m = Art.make("wallpaper", Color(1.0, 0.97, 0.86), {"scale": 0.5, "world": true, "rough": 0.95, "spec": 0.15,
				"emit": Color(1.0, 0.92, 0.6), "emit_energy": SELF_LIT, "emit_tex": true})
		"carpet":
			m = Art.make("carpet", Color(0.95, 0.92, 0.82), {"scale": 0.5, "world": true, "rough": 1.0, "spec": 0.05,
				"emit": Color(1.0, 0.92, 0.6), "emit_energy": SELF_LIT * 0.6, "emit_tex": true})
		"ceiling":
			m = Art.make("drop_ceiling", Color(0.95, 0.93, 0.86), {"scale": 0.5, "world": true,
				"emit": Color(1.0, 0.95, 0.75), "emit_energy": SELF_LIT * 0.8, "emit_tex": true})
		"panel":
			m = Art.make("light_panel", Color.WHITE, {"uv": true, "emit": Color(1.0, 0.96, 0.8), "emit_energy": 2.4, "emit_tex": true})
		"panel_dead":
			m = Art.make("light_panel", Color(0.45, 0.44, 0.4), {"uv": true})
		"exit":
			m = Art.make("exit_sign", Color.WHITE, {"uv": true, "emit": Color(0.7, 1.0, 0.75), "emit_energy": 1.6, "emit_tex": true})
		"skirting":
			m = Art.paint(Color(0.48, 0.4, 0.24), "painted_metal", 3.0)
		"door":
			m = Art.paint(Color(0.5, 0.46, 0.34), "painted_metal", 2.0)
		_:
			m = Art.surface("steel")
	_cache[mat_name] = m
	return m


## Builds a hallway out of square cells (Vector2i(x, z), each `cell` metres) under `parent`,
## in parent-local space with cell (0, 0) centred on the origin. Walls go wherever a cell has
## no neighbour, except the openings listed as {Vector2i cell: [Vector2i dir, ...]}.
## Every cell gets a light panel; every `light_every`-th (by x + z) gets a real light too.
## Returns the lights so callers can flicker or kill them.
static func build_cells(parent: Node3D, cells: Array, cell: float, height: float,
		openings: Dictionary = {}, light_every := 2, light_energy := 1.2) -> Array[OmniLight3D]:
	var lights: Array[OmniLight3D] = []
	var has := {}
	for c in cells:
		has[c] = true
	var half := cell * 0.5
	for c in cells:
		var centre := Vector3(c.x * cell, 0, c.y * cell)
		Art.solid(parent, centre + Vector3(0, -0.1, 0), Vector3(cell, 0.2, cell), mat("carpet"))
		Art.solid(parent, centre + Vector3(0, height + 0.1, 0), Vector3(cell, 0.2, cell), mat("ceiling"))
		var panel := Art.quad(parent, centre + Vector3(0, height - 0.01, 0), Vector2(1.2, 0.6), mat("panel"), Vector3(PI / 2, 0, 0))
		panel.name = "Panel"
		panel.add_to_group(&"backrooms_panels")
		if (abs(c.x) + abs(c.y)) % maxi(light_every, 1) == 0:
			var l := OmniLight3D.new()
			l.position = centre + Vector3(0, height - 0.5, 0)
			l.light_color = LIGHT_COLOR
			l.light_energy = light_energy
			l.omni_range = cell * 2.2
			l.omni_attenuation = 1.2
			parent.add_child(l)
			l.set_meta(&"panel", panel)
			l.set_meta(&"energy", light_energy)
			lights.append(l)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if has.has(c + d) or d in openings.get(c, []):
				continue
			var off := Vector3(d.x, 0, d.y) * (half + 0.1)
			var size := Vector3(0.2, height, cell + 0.2) if d.x != 0 else Vector3(cell + 0.2, height, 0.2)
			Art.solid(parent, centre + off + Vector3(0, height * 0.5, 0), size, mat("wallpaper"))
			var skirt := Vector3(0.06, 0.14, cell) if d.x != 0 else Vector3(cell, 0.14, 0.06)
			Art.box(parent, centre + Vector3(d.x, 0, d.y) * (half - 0.03) + Vector3(0, 0.07, 0), skirt, mat("skirting"))
	return lights


## A green exit sign hanging from the ceiling at `pos` (its bottom edge), facing +Z.
static func exit_sign(parent: Node3D, pos: Vector3, yaw := 0.0) -> Node3D:
	var n := Node3D.new()
	n.name = "ExitSign"
	n.set_meta(&"exit_sign", true)
	n.position = pos
	n.rotation.y = yaw
	parent.add_child(n)
	Art.box(n, Vector3(0, 0.22, 0), Vector3(0.9, 0.44, 0.08), mat("skirting"))
	Art.quad(n, Vector3(0, 0.22, 0.045), Vector2(0.84, 0.4), mat("exit"))
	Art.quad(n, Vector3(0, 0.22, -0.045), Vector2(0.84, 0.4), mat("exit"), Vector3(0, PI, 0))
	for sx in [-0.3, 0.3]:
		Art.box(n, Vector3(sx, 0.6, 0), Vector3(0.02, 0.32, 0.02), Art.surface("steel_dark"))
	return n


## A pair of push-bar fire doors (closed, no collision of their own) filling a doorway
## `width` wide, facing +Z, centred on `pos` at floor level.
static func fire_doors(parent: Node3D, pos: Vector3, width := 2.0, height := 2.3) -> Node3D:
	var n := Node3D.new()
	n.name = "FireDoors"
	n.position = pos
	parent.add_child(n)
	var leaf := width * 0.5 - 0.03
	for side in [-1.0, 1.0]:
		var x: float = side * (leaf * 0.5 + 0.015)
		Art.box(n, Vector3(x, height * 0.5, 0), Vector3(leaf, height, 0.06), mat("door"))
		Art.box(n, Vector3(x, 1.0, 0.07), Vector3(leaf * 0.8, 0.06, 0.05), Art.surface("steel"))
		Art.box(n, Vector3(x, 1.6, 0.035), Vector3(0.3, 0.4, 0.01), Art.surface("window"))
	Art.box(n, Vector3(0, height + 0.06, 0), Vector3(width + 0.16, 0.12, 0.1), Art.surface("steel_dark"))
	for side in [-1.0, 1.0]:
		Art.box(n, Vector3(side * (width * 0.5 + 0.04), height * 0.5, 0), Vector3(0.08, height, 0.1), Art.surface("steel_dark"))
	return n
