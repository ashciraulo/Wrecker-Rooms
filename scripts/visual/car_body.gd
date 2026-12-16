class_name CarBody
extends RefCounted
## Builds the visible body of a car from its CarDef.body dimensions: shaped side panels with
## real wheel cutouts, arch lips, sloped pillars, roof, glass, lights and front/rear panels.
## One builder for every body so they share proportions and finish. Visual only: the shell
## boxes in the CarDef still provide collision (their outer meshes are hidden, see
## PartLook.drawn_by_body). Car space: +X front, +Y up, Z across, wheels on the floor at y = 0.
##
## Body keys: style ("hatch", "saloon" or "ute"), length, width, cabin_front (A-pillar base),
## cabin_rear, floor_y, belt_y, roof_y, wheelbase (wheel x = +/-), wheel_r.

const PANEL := 0.06        # side panel thickness
const ARCH_GAP := 0.05     # cutout radius beyond the tyre
const LIP := 0.045         # arch lip width
const SEG := 10            # arc segments


## Everything about a body that the builder and the part looks share.
class Dims:
	var style := "saloon"
	var nose := 2.0
	var tail := -2.0
	var side_z := 0.85     # outer face of the side panels
	var sill_y := 0.3
	var floor_top := 0.4
	var belt := 0.95
	var roof := 1.44
	var cf := 0.9          # A-pillar base
	var cr := -1.0         # rear of the cabin
	var roof_front := 0.62
	var roof_back := -0.75
	var wb := 1.4
	var wr := 0.32
	var arch_r := 0.37
	var doors: Array[Vector2] = []   # x ranges of the doors on one side, front first
	var door_bottom := 0.45
	var grille_half := 0.6           # half-width of the radiator opening
	var rear_open_y := 99.0          # bottom of a rear hatch/tailgate opening


static func dims(def: CarDef) -> Dims:
	var b: Dictionary = def.body
	var d := Dims.new()
	d.style = b.get("style", "saloon")
	var L: float = b.length
	d.nose = L / 2 - 0.12
	d.tail = -L / 2 + 0.12
	d.belt = b.belt_y
	d.roof = b.roof_y
	d.cf = b.cabin_front
	d.cr = b.cabin_rear
	d.floor_top = float(b.floor_y) + 0.05
	d.sill_y = float(b.floor_y) - 0.05
	d.wb = b.wheelbase
	d.wr = b.wheel_r
	d.arch_r = d.wr + ARCH_GAP
	# Side panel face: the outermost thin side box of the shell.
	d.side_z = 0.0
	for i in range(0, def.shell_boxes.size(), 2):
		var c := def.shell_boxes[i]
		var s := def.shell_boxes[i + 1]
		if s.z <= 0.1 and absf(c.z) > 0.5:
			d.side_z = maxf(d.side_z, absf(c.z) + s.z / 2)
	if d.side_z == 0.0:
		d.side_z = float(b.width) / 2
	d.door_bottom = 99.0
	for p in def.parts:
		if p.category == &"doors" and p.position.z > 0:
			d.doors.append(Vector2(p.position.x - p.size.x / 2, p.position.x + p.size.x / 2))
			d.door_bottom = minf(d.door_bottom, p.position.y - p.size.y / 2)
		elif String(p.id).contains("radiator"):
			d.grille_half = p.size.z / 2
		elif p.id == &"front_bumper":
			d.nose = p.position.x - p.size.x / 2
		elif p.id == &"rear_bumper":
			d.tail = p.position.x + p.size.x / 2
		elif p.id == &"tailgate" or (p.id == &"boot_lid" and p.size.x < 0.2):
			d.rear_open_y = p.position.y - p.size.y / 2
	d.doors.sort_custom(func(a, c): return a.y > c.y)
	# Panels sit flush with the doors' outer face, a hair behind so pillar and sill edges that
	# tuck under a door don't z-fight with it.
	for p in def.parts:
		if p.category == &"doors":
			d.side_z = maxf(d.side_z, absf(p.position.z) + p.size.z / 2 - 0.005)
	match d.style:
		"ute":
			d.roof_front = d.cf - 0.08
			d.roof_back = d.cr + 0.03
		"hatch":
			d.roof_front = d.cf - 0.28
			d.roof_back = d.tail + 0.6
		_:
			d.roof_front = d.cf - 0.28
			d.roof_back = d.cr + 0.3
	return d


static func build(shell: Node3D, def: CarDef, color: Color) -> void:
	var d := dims(def)
	var paint := Art.paint(color)
	var lip := Art.paint(color.darkened(0.12))
	var dark := Art.surface("rubber")
	var trim := Art.surface("plastic_dark")
	var front_door: Vector2 = d.doors[0]
	var rear_door: Vector2 = d.doors[d.doors.size() - 1]
	var quarter_top := d.belt - (0.12 if d.style == "ute" else 0.0)
	for side in [-1.0, 1.0]:
		var z0: float = side * d.side_z
		var z1: float = side * (d.side_z - PANEL)
		var zlo := minf(z0, z1)
		var zhi := maxf(z0, z1)
		# Front and rear quarters with the wheel cutouts.
		Art.extrude(shell, _arch_panel(front_door.y + 0.005, d.nose, d.sill_y, d.belt, d.wb, d.wr, d.arch_r), zlo, zhi, paint)
		Art.extrude(shell, _arch_panel(d.tail, rear_door.x - 0.005, d.sill_y, quarter_top, -d.wb, d.wr, d.arch_r), zlo, zhi, paint)
		# Arch lips standing proud, and dark wells behind the tyres.
		for wx in [d.wb, -d.wb]:
			var lo: float = front_door.y + 0.01 if wx > 0 else d.tail
			var hi: float = d.nose if wx > 0 else rear_door.x - 0.01
			var lz0: float = side * (d.side_z + 0.035)
			var lz1: float = side * (d.side_z - 0.02)
			Art.extrude(shell, _arch_ring(wx, d.wr, d.arch_r, d.arch_r + LIP, d.sill_y, lo, hi), minf(lz0, lz1), maxf(lz0, lz1), lip)
			var wz0: float = side * (d.side_z - 0.24)
			var wz1: float = side * (d.side_z - 0.22)
			Art.extrude(shell, _arch_well(wx, d.wr, d.arch_r, d.sill_y), minf(wz0, wz1), maxf(wz0, wz1), dark)
		# Sill under the doors.
		Art.box(shell, Vector3((rear_door.x + front_door.y) / 2, (d.sill_y + d.door_bottom) / 2, side * (d.side_z - PANEL / 2)),
			Vector3(front_door.y - rear_door.x + 0.01, d.door_bottom - d.sill_y, PANEL), paint)
		# A-pillar along the windscreen rake.
		_pillar(shell, Vector2(d.cf, d.belt), Vector2(d.roof_front, d.roof), 0.09, zlo, zhi, paint)
		# B-pillar between two doors, from the sill to the roof.
		if d.doors.size() >= 2:
			var seam: float = (d.doors[0].x + d.doors[1].y) / 2
			Art.box(shell, Vector3(seam, (d.sill_y + d.roof) / 2, side * (d.side_z - PANEL / 2)), Vector3(0.08, d.roof - d.sill_y, PANEL), paint)
		match d.style:
			"saloon":
				# C-pillar down to the boot deck, behind the rear door.
				_pillar(shell, Vector2(d.cr - 0.02, d.belt), Vector2(d.roof_back, d.roof), -0.14, zlo, zhi, paint)
			"hatch":
				# Upright C-pillar behind the rear door, a quarter window, and a wide D-pillar
				# down the line of the hatch.
				var c_x := rear_door.x
				Art.box(shell, Vector3(c_x - 0.04, (d.belt + d.roof) / 2, side * (d.side_z - PANEL / 2)), Vector3(0.08, d.roof - d.belt, PANEL), paint)
				var d_base := Vector2(d.tail + 0.02, d.belt)
				var d_top := Vector2(d.roof_back, d.roof)
				var dp := PackedVector2Array([d_base, d_top + Vector2(0, 0.03), d_top + Vector2(0.12, 0.03), d_base + Vector2(0.25, 0)])
				Art.extrude(shell, dp, zlo, zhi, paint)
				var qg := PackedVector2Array([Vector2(c_x - 0.08, d.belt), Vector2(d_base.x + 0.25, d.belt), Vector2(d_top.x + 0.12, d.roof - 0.02), Vector2(c_x - 0.08, d.roof - 0.02)])
				var gz: float = side * (d.side_z - 0.02)
				Art.extrude(shell, qg, minf(gz, gz - side * 0.01), maxf(gz, gz - side * 0.01), PartLook.glass())
			"ute":
				# Cab back corner, up to the roof.
				Art.box(shell, Vector3(d.cr, (d.belt + d.roof) / 2, side * (d.side_z - PANEL / 2)), Vector3(0.1, d.roof - d.belt, PANEL), paint)
				# Tray rail along the top of the tray side.
				Art.box(shell, Vector3((d.tail + rear_door.x) / 2, quarter_top + 0.015, side * (d.side_z - PANEL / 2)), Vector3(rear_door.x - d.tail, 0.03, PANEL + 0.02), trim)
	_roof(shell, d, paint)
	_glass(shell, d)
	_front(shell, d, paint, trim)
	_rear(shell, d, paint, trim)
	# Steering wheel on the driver's side.
	var sx := d.cf - 0.25
	var col := Art.cylinder(shell, Vector3(sx + 0.1, d.belt, -0.4), 0.02, 0.3, trim, 6, Vector3(0, 0, deg_to_rad(60)))
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Art.cylinder(shell, Vector3(sx, d.belt + 0.07, -0.4), 0.17, 0.03, trim, 10, Vector3(0, 0, deg_to_rad(60)))


static func _roof(shell: Node3D, d: Dims, paint: Material) -> void:
	var len := d.roof_front - d.roof_back
	Art.box(shell, Vector3((d.roof_front + d.roof_back) / 2, d.roof, 0), Vector3(len + 0.02, 0.06, d.side_z * 2 - 0.02), paint)
	# Drip rails along the roof edges.
	for side in [-1.0, 1.0]:
		Art.box(shell, Vector3((d.roof_front + d.roof_back) / 2, d.roof + 0.02, side * (d.side_z - 0.02)), Vector3(len, 0.03, 0.03), Art.surface("plastic_dark"))


static func _glass(shell: Node3D, d: Dims) -> void:
	var g := PartLook.glass()
	var w := d.side_z * 2 - 0.12
	_slab(shell, Vector2(d.cf, d.belt), Vector2(d.roof_front, d.roof), w, 0.015, g)
	match d.style:
		"saloon":
			_slab(shell, Vector2(d.cr - 0.02, d.belt), Vector2(d.roof_back, d.roof), w, 0.015, g)
		"ute":
			Art.box(shell, Vector3(d.cr - 0.035, (d.belt + d.roof) / 2 + 0.04, 0), Vector3(0.01, (d.roof - d.belt) * 0.55, w * 0.6), g).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _front(shell: Node3D, d: Dims, paint: Material, trim: Material) -> void:
	var x := d.nose
	var inner := d.grille_half + 0.03
	var outer := d.side_z
	var hl_top := d.belt - 0.04
	var hl_bot := d.belt - 0.17
	# Slam panel above the grille, under the bonnet's front edge.
	Art.box(shell, Vector3(x - 0.03, d.belt - 0.025, 0), Vector3(0.06, 0.05, outer * 2), paint)
	for side in [-1.0, 1.0]:
		var zc: float = side * (inner + outer) / 2
		var zw := outer - inner
		# Headlight in a dark bezel, then the valance down to the sill.
		Art.box(shell, Vector3(x - 0.03, (hl_top + hl_bot) / 2, zc), Vector3(0.06, hl_top - hl_bot, zw), trim)
		Art.box(shell, Vector3(x + 0.005, (hl_top + hl_bot) / 2, zc), Vector3(0.02, hl_top - hl_bot - 0.03, zw - 0.05), Art.surface("headlight"))
		Art.box(shell, Vector3(x - 0.03, (d.sill_y + hl_bot) / 2, zc), Vector3(0.06, hl_bot - d.sill_y, zw), paint)
		Art.box(shell, Vector3(x + 0.004, hl_bot - 0.03, side * (outer - 0.06)), Vector3(0.02, 0.04, 0.09), Greybox.mat(Color(0.85, 0.5, 0.1), 0.1, false))


static func _rear(shell: Node3D, d: Dims, paint: Material, trim: Material) -> void:
	var x := d.tail
	var outer := d.side_z
	match d.style:
		"saloon":
			# Full rear panel under the boot lid, tail lights across the top corners.
			Art.box(shell, Vector3(x + 0.02, (d.sill_y + d.belt) / 2, 0), Vector3(0.04, d.belt - d.sill_y, outer * 2), paint)
			for side in [-1.0, 1.0]:
				Art.box(shell, Vector3(x - 0.005, d.belt - 0.1, side * (outer - 0.2)), Vector3(0.02, 0.12, 0.34), Art.surface("taillight"))
		"hatch":
			# Valance under the hatch opening, and tail-light columns either side of it.
			var hb := minf(d.rear_open_y, d.belt)
			Art.box(shell, Vector3(x + 0.02, (d.sill_y + hb) / 2, 0), Vector3(0.04, hb - d.sill_y, outer * 2), paint)
			var open_half := outer - 0.17
			for side in [-1.0, 1.0]:
				var zc: float = side * (open_half + outer) / 2
				Art.box(shell, Vector3(x + 0.02, (hb + d.belt) / 2, zc), Vector3(0.04, d.belt - hb, outer - open_half), paint)
				Art.box(shell, Vector3(x - 0.005, (hb + d.belt) / 2 + 0.02, zc), Vector3(0.02, d.belt - hb - 0.1, outer - open_half - 0.04), Art.surface("taillight"))
		"ute":
			# Tail lights on the tray corners.
			for side in [-1.0, 1.0]:
				Art.box(shell, Vector3(x - 0.005, d.floor_top + 0.2, side * (outer - 0.04)), Vector3(0.03, 0.22, 0.07), Art.surface("taillight"))


# --- Shapes ------------------------------------------------------------------------------

## A side panel from x0 to x1 (x0 < x1), y0 to y1, with a half-round wheel cutout from the bottom.
static func _arch_panel(x0: float, x1: float, y0: float, y1: float, cx: float, cy: float, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(Vector2(x0, y0))
	var arc := _arc(cx, cy, r, y0)
	for p in arc:
		pts.append(Vector2(clampf(p.x, x0, x1), maxf(p.y, y0)))
	pts.append(Vector2(x1, y0))
	pts.append(Vector2(x1, y1))
	pts.append(Vector2(x0, y1))
	return _dedupe(pts)


## The lip around a cutout: a ring between radius r0 and r1, clipped to [lo, hi] along X.
static func _arch_ring(cx: float, cy: float, r0: float, r1: float, y0: float, lo: float, hi: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in _arc(cx, cy, r1, y0):
		pts.append(Vector2(clampf(p.x, lo, hi), p.y))
	var inner := _arc(cx, cy, r0, y0)
	inner.reverse()
	for p in inner:
		pts.append(Vector2(clampf(p.x, lo, hi), p.y))
	return _dedupe(pts)


## The dark well behind a wheel: the cutout's half-disc.
static func _arch_well(cx: float, cy: float, r: float, y0: float) -> PackedVector2Array:
	return _dedupe(_arc(cx, cy, r, y0))


## Points of a circle of radius r around (cx, cy) over the top, from where it meets y = y0 on
## the left round to the right.
static func _arc(cx: float, cy: float, r: float, y0: float) -> PackedVector2Array:
	var s := clampf((y0 - cy) / r, -1.0, 1.0)
	var a0 := PI - asin(s)
	var a1 := asin(s)
	var pts := PackedVector2Array()
	for i in SEG + 1:
		var a := lerpf(a0, a1, float(i) / SEG)
		pts.append(Vector2(cx + cos(a) * r, cy + sin(a) * r))
	return pts


## A pillar: a band of `width` (negative = behind the line) from base to top, as a side panel.
static func _pillar(shell: Node3D, base: Vector2, top: Vector2, width: float, zlo: float, zhi: float, mat: Material) -> void:
	var poly := PackedVector2Array([base, top + Vector2(0, 0.03), top + Vector2(-width, 0.03), base + Vector2(-width, 0)])
	Art.extrude(shell, poly, zlo, zhi, mat)


## A thin slab across the car (glass) from a point at the belt to a point at the roof.
static func _slab(shell: Node3D, a: Vector2, b: Vector2, width: float, thick: float, mat: Material) -> void:
	var e := b - a
	var mi := Art.box(shell, Vector3((a.x + b.x) / 2, (a.y + b.y) / 2, 0), Vector3(thick, e.length(), width), mat)
	mi.rotation.z = atan2(-e.x, e.y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _dedupe(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > 0.002:
			out.append(p)
	if out.size() > 2 and out[0].distance_to(out[out.size() - 1]) < 0.002:
		out.remove_at(out.size() - 1)
	return out
