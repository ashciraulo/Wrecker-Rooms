class_name PartLook
extends RefCounted
## How cars and their parts look: materials per part, and extras (glass, lights, wheel faces,
## engine details). Most extras are visual only. The exceptions are door and hatch glass and the
## exhaust's muffler: they get collision too, so aiming at them picks the part up.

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
		_door_window(part, def, color)
		Art.box(part, Vector3(0, s.y * 0.5 + 0.01, 0), Vector3(s.x, 0.02, s.z + 0.01), Art.surface("rubber"))
		# Handle on the outside, towards the back edge.
		var out := signf(def.bolt_normal.z) if def.bolt_normal.z != 0.0 else 1.0
		Art.box(part, Vector3(-s.x * 0.5 + 0.12, s.y * 0.25, out * (s.z * 0.5 + 0.01)), Vector3(0.12, 0.025, 0.02), Art.surface("steel"))
	elif id == "boot_lid" and s.x < 0.2:
		_hatch_glass(part, def, color)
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
		_muffler(part, def)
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
	return Art.paint(body_color)


## True for shell boxes whose look CarBody draws instead (side panels, pillars, the roof).
## Those boxes stay for collision only.
static func drawn_by_body(def: CarDef, center: Vector3, size: Vector3) -> bool:
	if def.body.is_empty():
		return false
	if size.z <= 0.1 and absf(center.z) > 0.5:
		return true
	return size.y <= 0.1 and center.y > float(def.body.belt_y) + 0.2


static func dress_shell(shell: Node3D, def: CarDef, body_color: Color) -> void:
	if not def.body.is_empty():
		CarBody.build(shell, def, body_color)


static func _car_def(part: Node) -> CarDef:
	var id: StringName = part.get(&"car_def_id") if part.get(&"car_def_id") != null else &""
	var path := "res://data/cars/%s.tres" % id
	return load(path) if id != &"" and ResourceLoader.exists(path) else null


## Door glass shaped to the pillars around it, up to the roof. Leaves with the door.
static func _door_window(part: Node3D, def: PartDef, color: Color) -> void:
	var cd := _car_def(part)
	# Leave both front windows open for the Assembly growth.
	if cd and cd.id in [&"line_saloon",&"line_ute"] and def.position.x > 0:
		return
	var s := def.size
	var x0 := def.position.x - s.x / 2 + 0.03
	var x1 := def.position.x + s.x / 2 - 0.03
	var y0 := def.position.y + s.y / 2
	var y1 := y0 + 0.4
	var front := func(_y: float) -> float: return x1
	var rear := func(_y: float) -> float: return x0
	if cd != null and not cd.body.is_empty():
		var d := CarBody.dims(cd)
		y1 = d.roof - 0.04
		var t := func(y: float) -> float: return clampf((y - d.belt) / (d.roof - d.belt), 0.0, 1.0)
		if absf(x1 + 0.03 - d.doors[0].y) < 0.01:
			front = func(y: float) -> float: return minf(x1, lerpf(d.cf, d.roof_front, t.call(y)) - 0.1)
		else:
			front = func(_y: float) -> float: return x1 - 0.02
		if d.doors.size() == 1 or absf(x0 - 0.03 - d.doors[d.doors.size() - 1].x) < 0.01:
			match d.style:
				"saloon":
					rear = func(y: float) -> float: return maxf(x0, lerpf(d.cr - 0.02, d.roof_back, t.call(y)) + 0.15)
				"ute":
					rear = func(_y: float) -> float: return maxf(x0, d.cr + 0.06)
				_:
					rear = func(_y: float) -> float: return x0
		else:
			rear = func(_y: float) -> float: return x0 + 0.02
	var poly := PackedVector2Array([Vector2(rear.call(y0), y0), Vector2(front.call(y0), y0), Vector2(front.call(y1), y1), Vector2(rear.call(y1), y1)])
	for i in poly.size():
		poly[i] -= Vector2(def.position.x, def.position.y)
	var zin := -signf(def.bolt_normal.z) * (s.z / 2 - 0.01)
	var mi := Art.extrude(part, poly, zin - 0.008, zin + 0.008, glass())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if part is CollisionObject3D:
		var cs := CollisionShape3D.new()
		cs.shape = mi.mesh.create_convex_shape()
		cs.transform = mi.transform
		part.add_child(cs)


## A hatchback's hatch: the lower panel is the part's box; the sloped rear window and its frame
## go up to the roof and leave with it.
static func _hatch_glass(part: Node3D, def: PartDef, color: Color) -> void:
	var cd := _car_def(part)
	if cd == null or cd.body.is_empty():
		return
	var d := CarBody.dims(cd)
	var s := def.size
	var a := Vector2(0, s.y / 2)
	var b := Vector2(d.roof_back - def.position.x, d.roof - def.position.y)
	var e := b - a
	var rot := atan2(-e.x, e.y)
	var w := s.z
	var g := Art.box(part, Vector3((a.x + b.x) / 2, (a.y + b.y) / 2, 0), Vector3(0.015, e.length(), w - 0.12), glass())
	g.rotation.z = rot
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if part is CollisionObject3D:
		var cs := Greybox.box_shape(part, g.position, Vector3(0.04, e.length(), w - 0.06))
		cs.rotation.z = rot
	var paint := Art.paint(color)
	for side in [-1.0, 1.0]:
		var f := Art.box(part, Vector3((a.x + b.x) / 2 - 0.01, (a.y + b.y) / 2, side * (w / 2 - 0.03)), Vector3(0.04, e.length(), 0.06), paint)
		f.rotation.z = rot
	Art.box(part, Vector3(b.x - 0.02, b.y - 0.02, 0), Vector3(0.08, 0.04, w), paint)
	Art.box(part, Vector3(-0.035, -s.y * 0.1, 0), Vector3(0.01, 0.06, 0.3), Art.surface("steel"))


## The exhaust's silencer box: an oval drum about twice the pipe's height, part way along it.
## It has collision, so the exhaust is a bigger target to grab (and rolls less).
static func _muffler(part: Node3D, def: PartDef) -> void:
	var s := def.size
	var length := minf(0.5, s.x * 0.42)
	var height := s.y * 1.9
	var depth := s.z * 2.8
	var center := Vector3(s.x * 0.12, 0, 0)
	var drum := Art.cylinder(part, center, height * 0.5, length, Art.paint(Color(0.42, 0.38, 0.34), "painted_metal", 4.0), 12, Vector3(0, 0, PI / 2))
	drum.scale = Vector3(1, 1, depth / height)
	for side in [-1.0, 1.0]:
		var cap := Art.cylinder(part, center + Vector3(side * (length * 0.5 + 0.005), 0, 0), height * 0.5 - 0.01, 0.02, Art.surface("steel_dark"), 12, Vector3(0, 0, PI / 2))
		cap.scale = Vector3(1, 1, depth / height)
	if part is CollisionObject3D:
		Greybox.box_shape(part, center, Vector3(length, height, depth))
