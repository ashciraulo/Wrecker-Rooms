class_name PartLook
extends RefCounted
## How cars and their parts look: materials per part, and visual-only extras (glass, lights,
## wheel faces, engine details). Nothing here adds collision or changes how parts behave.

static var _glass: StandardMaterial3D


## Car glass: dark, see-through, a little greasy.
static func glass() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.albedo_color = Color(0.12, 0.17, 0.17, 0.5)
		_glass.roughness = 0.15
		_glass.metallic_specular = 0.8
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass


static func material_for(def: PartDef, color: Color, painted: bool) -> Material:
	if painted:
		return Art.paint(color)
	var id := String(def.id)
	if def.shape == "wheel":
		return Art.surface("tyre")
	if id.contains("bumper"):
		return Art.surface("plastic_dark")
	if id.contains("radiator"):
		return Art.surface("grille")
	if id.contains("engine"):
		return Art.surface("engine")
	if id.contains("seat"):
		return Art.surface("seat")
	if id.contains("exhaust"):
		return Art.paint(Color(0.5, 0.45, 0.4), "painted_metal", 4.0)
	if id.contains("battery"):
		return Art.surface("plastic_dark")
	if id == "cat":
		return Art.paint(Color(0.6, 0.58, 0.54), "steel", 3.0)
	if id.contains("alternator"):
		return Art.surface("steel")
	if id.contains("bull_bar") or id.contains("toolbox"):
		return Art.surface("diamond_plate") if id.contains("toolbox") else Art.surface("steel")
	return Greybox.mat(color)


static func add_details(part: Node3D, def: PartDef, color: Color) -> void:
	var s := def.size
	var id := String(def.id)
	if def.shape == "wheel":
		# Steel wheel faces on both sides (the wheel's axis is local Z).
		var face := Art.surface("wheel_face")
		for side in [-1.0, 1.0]:
			Art.quad(part, Vector3(0, 0, side * (s.z * 0.5 + 0.003)), Vector2(s.x, s.y), face, Vector3(0, 0.0 if side > 0 else PI, 0))
	elif def.category == &"doors":
		# Window glass in a thin painted frame, above the door skin. Leaves with the door.
		var gh := 0.4
		var gw := s.x - 0.1
		var mi := Art.box(part, Vector3(0, s.y * 0.5 + gh * 0.5, 0), Vector3(gw, gh, 0.015), glass())
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Art.box(part, Vector3(0, s.y * 0.5 + gh, 0), Vector3(gw + 0.04, 0.035, 0.04), Art.paint(color))
		Art.box(part, Vector3(0, s.y * 0.5 + 0.01, 0), Vector3(s.x, 0.02, s.z + 0.01), Art.surface("rubber"))
		# Handle on the outside, towards the back edge.
		var out := signf(def.bolt_normal.z) if def.bolt_normal.z != 0.0 else 1.0
		Art.box(part, Vector3(-s.x * 0.5 + 0.12, s.y * 0.25, out * (s.z * 0.5 + 0.01)), Vector3(0.12, 0.025, 0.02), Art.surface("steel"))
	elif id.contains("bumper"):
		var out := signf(def.bolt_normal.x)
		Art.box(part, Vector3(out * (s.x * 0.5 + 0.004), 0.02, 0), Vector3(0.01, 0.04, s.z - 0.1), Art.surface("steel"))
		Art.quad(part, Vector3(out * (s.x * 0.5 + 0.012), -0.05, 0.35), Vector2(0.36, 0.09), Art.surface("plate"), Vector3(0, out * PI / 2, 0))
	elif id.contains("battery"):
		Art.box(part, Vector3(0, s.y * 0.5 - 0.01, 0), Vector3(s.x + 0.005, 0.02, s.z + 0.005), Art.paint(Color(0.2, 0.25, 0.45), "painted_metal", 6.0))
		Art.cylinder(part, Vector3(s.x * 0.3, s.y * 0.5 + 0.02, -s.z * 0.3), 0.018, 0.04, Greybox.mat(Color(0.7, 0.12, 0.08)), 6)
		Art.cylinder(part, Vector3(-s.x * 0.3, s.y * 0.5 + 0.02, -s.z * 0.3), 0.018, 0.04, Greybox.mat(Color(0.1, 0.1, 0.1)), 6)
	elif id.contains("engine"):
		# Rocker cover, intake runners and a front pulley.
		var cover := Art.paint(Color(0.45, 0.08, 0.06), "painted_metal", 4.0)
		Art.box(part, Vector3(0, s.y * 0.5 + 0.04, 0), Vector3(s.x * 0.75, 0.08, s.z * 0.4), cover)
		for i in 4:
			Art.box(part, Vector3(-s.x * 0.3 + i * s.x * 0.2, s.y * 0.3, s.z * 0.5 + 0.03), Vector3(0.06, 0.06, 0.06), Art.surface("steel"))
		Art.cylinder(part, Vector3(s.x * 0.5 + 0.03, -s.y * 0.15, 0), 0.08, 0.04, Art.surface("steel_dark"), 10, Vector3(0, 0, PI / 2))
	elif id.contains("exhaust"):
		# Rubber hanger up to the floor pan, and a tailpipe tip.
		Art.box(part, Vector3(s.x * 0.25, s.y * 0.5 + 0.04, 0), Vector3(0.03, 0.09, 0.03), Art.surface("rubber"))
		Art.cylinder(part, Vector3(-s.x * 0.5 - 0.03, 0, 0), s.y * 0.6, 0.08, Art.surface("steel"), 8, Vector3(0, 0, PI / 2))
	elif id.contains("radiator"):
		Art.cylinder(part, Vector3(0, s.y * 0.5 + 0.03, s.z * 0.3), 0.025, 0.05, Art.surface("steel"), 6)
	elif id == "cat":
		# Heat shield ribs and the flanges at each end.
		for x in [-s.x * 0.25, 0.0, s.x * 0.25]:
			Art.cylinder(part, Vector3(x, 0, 0), s.y * 0.53, 0.02, Art.surface("steel"), 10, Vector3(0, 0, PI / 2))
		for x in [-s.x * 0.5, s.x * 0.5]:
			Art.cylinder(part, Vector3(x, 0, 0), s.y * 0.3, 0.05, Art.surface("steel_dark"), 8, Vector3(0, 0, PI / 2))
	elif id.contains("alternator"):
		Art.cylinder(part, Vector3(s.x * 0.5 + 0.02, 0, 0), 0.05, 0.03, Art.surface("steel_dark"), 8, Vector3(0, 0, PI / 2))
	elif id.contains("bull_bar"):
		# Hoops rather than a plate: two uprights and a top rail standing proud.
		for z in [-s.z * 0.3, s.z * 0.3]:
			Art.box(part, Vector3(0.04, 0.1, z), Vector3(0.05, s.y * 0.9, 0.06), Art.surface("steel"))
		Art.box(part, Vector3(0.04, s.y * 0.5, 0), Vector3(0.06, 0.06, s.z), Art.surface("steel"))
	elif id.contains("toolbox"):
		Art.box(part, Vector3(0.0, s.y * 0.5 + 0.01, 0), Vector3(s.x + 0.01, 0.02, s.z * 0.98), Art.surface("steel"))
		Art.box(part, Vector3(-s.x * 0.5 - 0.01, s.y * 0.2, 0), Vector3(0.02, 0.06, 0.2), Art.surface("plastic_dark"))


## Shell piece materials. Index follows CarDef.shell_boxes order; the floor and the dash are dark.
static func shell_material(index: int, center: Vector3, size: Vector3, body_color: Color) -> Material:
	if index == 0:
		return Art.surface("steel_dark")
	if size.y <= 0.25 and size.x < 0.3 and center.y < 1.0:
		return Art.surface("plastic_dark")  # dash
	return Art.paint(body_color.darkened(0.08))


## Visual-only shell extras for the hatchback body: windscreens, lights, a rear panel and plate,
## a steering wheel. Placed from the hatchback's known dimensions; other bodies get none yet.
static func dress_shell(shell: Node3D, def: CarDef, body_color: Color) -> void:
	if not def.body.is_empty():
		_dress_body(shell, def.body, body_color)
		return
	if def.id != &"hatchback":
		return
	var g := glass()
	# Windscreen, raked back, and the rear screen.
	var ws := Art.box(shell, Vector3(0.95, 1.2, 0), Vector3(0.02, 0.44, 1.62), g)
	ws.rotation.z = deg_to_rad(16)
	ws.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rs := Art.box(shell, Vector3(-1.02, 1.2, 0), Vector3(0.02, 0.44, 1.62), g)
	rs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Scuttle panel between the bonnet's back edge and the windscreen.
	Art.box(shell, Vector3(0.97, 0.985, 0), Vector3(0.08, 0.03, 1.62), Art.surface("plastic_dark"))
	# Headlights between the radiator and the wings; indicators below.
	for z in [-0.71, 0.71]:
		Art.box(shell, Vector3(1.99, 0.82, z), Vector3(0.04, 0.14, 0.2), Art.surface("headlight"))
		Art.box(shell, Vector3(1.99, 0.71, z), Vector3(0.035, 0.05, 0.2), Greybox.mat(Color(0.85, 0.5, 0.1), 0.1, false))
	# Rear panel with tail lights (no collision, so the boot and exhaust stay reachable).
	Art.box(shell, Vector3(-1.98, 0.66, 0), Vector3(0.04, 0.56, 1.56), Art.paint(body_color.darkened(0.08)))
	for z in [-0.62, 0.62]:
		Art.box(shell, Vector3(-2.005, 0.82, z), Vector3(0.02, 0.14, 0.26), Art.surface("taillight"))
	# Steering wheel and column on the driver's side.
	var col := Art.cylinder(shell, Vector3(0.75, 0.95, -0.4), 0.02, 0.3, Art.surface("plastic_dark"), 6, Vector3(0, 0, deg_to_rad(60)))
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Art.cylinder(shell, Vector3(0.63, 1.02, -0.4), 0.17, 0.03, Art.surface("plastic_dark"), 10, Vector3(0, 0, deg_to_rad(60)))
	# Arches stop short of the doors (front door ends at 0.89, rear door starts at -0.99).
	for side in [-1.0, 1.0]:
		_wheel_arch(shell, 1.3, 0.32, side, 0.85, 0.4, body_color, 0.9, INF)
		_wheel_arch(shell, -1.3, 0.32, side, 0.85, 0.4, body_color, -INF, -1.0)


## Dresses a body made by tools/make_cars.gd from its dimensions: raked screens, lights, a
## rear panel (or the ute's tray), steering wheel and arch shadows. Visual only.
static func _dress_body(shell: Node3D, b: Dictionary, body_color: Color) -> void:
	var g := glass()
	var L: float = b.length
	var W: float = b.width
	var cf: float = b.cabin_front
	var cr: float = b.cabin_rear
	var fy: float = b.floor_y
	var by: float = b.belt_y
	var ry: float = b.roof_y
	var ute: bool = b.style == "ute"
	var paint := Art.paint(body_color.darkened(0.08))
	# Windscreen from the scuttle up to the roof's front edge.
	var roof_front := cf - (0.08 if ute else 0.28)
	var rise := ry - by
	var run := cf - roof_front
	var ws := Art.box(shell, Vector3((cf + roof_front) / 2, (by + ry) / 2, 0), Vector3(0.02, sqrt(rise * rise + run * run), W - 0.16), g)
	ws.rotation.z = atan2(run, rise)
	ws.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ute:
		# Small rear window in the cab back; the tray floor gets a ribbed liner.
		var rw := Art.box(shell, Vector3(cr - 0.035, by + rise * 0.5, 0), Vector3(0.01, rise * 0.6, W * 0.6), g)
		rw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Art.box(shell, Vector3((cr - L / 2) / 2, fy + 0.055, 0), Vector3(-L / 2 - cr + 0.25, 0.01, W - 0.2), Art.surface("diamond_plate"))
	else:
		var roof_back := cr + 0.3
		var rrun := roof_back - cr
		var rs := Art.box(shell, Vector3((cr + roof_back) / 2, (by + ry) / 2, 0), Vector3(0.02, sqrt(rise * rise + rrun * rrun), W - 0.16), g)
		rs.rotation.z = -atan2(rrun, rise)
		rs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Rear panel under the boot lid, with the tail lights (no collision).
		Art.box(shell, Vector3(-L / 2 + 0.12, (fy + by) / 2, 0), Vector3(0.04, by - fy, W - 0.2), paint)
	for z in [-(W / 2 - 0.2), W / 2 - 0.2]:
		Art.box(shell, Vector3(L / 2 - 0.1, by - 0.12, z), Vector3(0.04, 0.14, 0.24), Art.surface("headlight"))
		Art.box(shell, Vector3(-L / 2 + 0.09, by - 0.15 - (0.1 if ute else 0.0), z), Vector3(0.03, 0.14, 0.2), Art.surface("taillight"))
	# Front panel between the headlights, behind where the grille sits.
	Art.box(shell, Vector3(L / 2 - 0.11, by - 0.06, 0), Vector3(0.03, 0.1, W - 0.7), Art.surface("plastic_dark"))
	# Steering wheel and column on the driver's side.
	var sx := cf - 0.25
	var col := Art.cylinder(shell, Vector3(sx + 0.1, by, -0.4), 0.02, 0.3, Art.surface("plastic_dark"), 6, Vector3(0, 0, deg_to_rad(60)))
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Art.cylinder(shell, Vector3(sx, by + 0.07, -0.4), 0.17, 0.03, Art.surface("plastic_dark"), 10, Vector3(0, 0, deg_to_rad(60)))
	# Lower front and rear quarters: body panel from the floor up to the wings, around the
	# wheels, so the sides are closed (the wings in the shell data stop above the tyres).
	var wb: float = b.wheelbase
	var wr: float = b.wheel_r
	var wing_bottom := 2.0 * wr + 0.02
	var gap := wr + 0.1
	var spans := [[cf, wb - gap], [wb + gap, L / 2 - 0.12], [-L / 2 + 0.12, -wb - gap], [-wb + gap, cr - 0.03]]
	for side in [-1.0, 1.0]:
		var z: float = side * (W / 2 - 0.04)
		for sp in spans:
			var x0: float = sp[0]
			var x1: float = sp[1]
			if x1 - x0 > 0.02:
				Art.box(shell, Vector3((x0 + x1) / 2, (fy - 0.05 + wing_bottom) / 2, z), Vector3(x1 - x0, wing_bottom - fy + 0.05, 0.06), paint)
		_wheel_arch(shell, wb, wr, side, W / 2 - 0.01, fy - 0.05, body_color, cf + 0.01, INF)
		_wheel_arch(shell, -wb, wr, side, W / 2 - 0.01, fy - 0.05, body_color, -INF, cr - 0.01)


## A wheel arch: a flared lip standing out from the body over the tyre, legs down each side
## to the sill, and a dark well behind the wheel so you can't see into the car. The arch is
## clipped to [lo, hi] along X so it never sits over a door.
static func _wheel_arch(shell: Node3D, x: float, r: float, side: float, body_z: float, bottom_y: float, body_color: Color, lo: float, hi: float) -> void:
	var lip := Art.paint(body_color.darkened(0.25))
	var top := 2.0 * r + 0.03
	var half := r + 0.1
	var x0 := maxf(x - half, lo)
	var x1 := minf(x + half, hi)
	var zc := side * (body_z + 0.05)
	Art.box(shell, Vector3((x0 + x1) / 2, top + 0.03, zc), Vector3(x1 - x0, 0.06, 0.12), lip)
	for lx in [x - half, x + half]:
		if lx >= lo and lx <= hi:
			Art.box(shell, Vector3(lx, (bottom_y + top + 0.06) / 2, zc), Vector3(0.05, top + 0.06 - bottom_y, 0.12), lip)
	Art.box(shell, Vector3((x0 + x1) / 2, (bottom_y + top) / 2, side * (body_z - 0.12)), Vector3(x1 - x0, top - bottom_y, 0.02), Art.surface("rubber"))
