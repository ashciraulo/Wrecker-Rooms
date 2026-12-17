extends SceneTree
## Builds the parametric car bodies in data/cars/ (everything but the hand-made hatchback).
## Run after changing a body or its prices:
##   godot --headless -s res://tools/make_cars.gd
## Car space: +X is the front, +Y up, Z across (left is -Z). Wheels sit on the floor at y = 0.

const BODIES := {
	&"saloon": {
		"display_name": "Saloon", "style": "saloon", "color": Color(0.42, 0.45, 0.5),
		"length": 4.6, "width": 1.76, "cabin_front": 0.85, "cabin_rear": -1.05,
		"floor_y": 0.35, "belt_y": 0.95, "roof_y": 1.42,
		"wheelbase": 1.4, "wheel_r": 0.32, "wheel_w": 0.22, "lugs": 4,
		"engine": Vector3(0.6, 0.45, 0.7),
		"shell_value": 60,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 20, "radiator": 35, "battery": 30, "alternator": 45, "engine": 160,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120},
	},
	&"ute": {
		"display_name": "Ute", "style": "ute", "color": Color(0.7, 0.66, 0.55),
		"length": 5.1, "width": 1.84, "cabin_front": 1.05, "cabin_rear": -0.35,
		"floor_y": 0.45, "belt_y": 1.05, "roof_y": 1.62,
		"wheelbase": 1.6, "wheel_r": 0.38, "wheel_w": 0.26, "lugs": 5,
		"engine": Vector3(0.7, 0.5, 0.8),
		"shell_value": 90,
		"values": {"wheel": 40, "front_door": 35, "tailgate": 40, "bonnet": 45, "bumper": 25,
			"bull_bar": 60, "radiator": 45, "battery": 35, "alternator": 55, "engine": 240,
			"bench": 60, "exhaust": 30, "cat": 150, "toolbox": 80},
	},
	# Area 3, the Showroom: display cars, nearly new, trim glued down for the floor.
	&"demo_saloon": {
		"display_name": "Demo saloon", "style": "saloon", "color": Color(0.62, 0.12, 0.1), "value_scale": 3.0, "glue": 0.3,
		"length": 4.7, "width": 1.78, "cabin_front": 0.9, "cabin_rear": -1.0,
		"floor_y": 0.33, "belt_y": 0.93, "roof_y": 1.4,
		"wheelbase": 1.45, "wheel_r": 0.33, "wheel_w": 0.23, "lugs": 5,
		"engine": Vector3(0.6, 0.45, 0.7),
		"shell_value": 60,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 20, "radiator": 35, "battery": 30, "alternator": 45, "engine": 160,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120},
	},
	&"demo_ute": {
		"display_name": "Demo ute", "style": "ute", "color": Color(0.9, 0.88, 0.82), "value_scale": 2.6, "glue": 0.3,
		"length": 5.15, "width": 1.85, "cabin_front": 1.05, "cabin_rear": -0.33,
		"floor_y": 0.46, "belt_y": 1.06, "roof_y": 1.64,
		"wheelbase": 1.62, "wheel_r": 0.38, "wheel_w": 0.26, "lugs": 5,
		"engine": Vector3(0.7, 0.5, 0.8),
		"shell_value": 90,
		"values": {"wheel": 40, "front_door": 35, "tailgate": 40, "bonnet": 45, "bumper": 25,
			"bull_bar": 60, "radiator": 45, "battery": 35, "alternator": 55, "engine": 240,
			"bench": 60, "exhaust": 30, "cat": 150, "toolbox": 80},
	},
	# Area 3, the Wash Bay: the saloon and ute shapes, older, rusted, worth about eight times as much.
	&"estate": {
		"display_name": "Estate", "style": "saloon", "color": Color(0.45, 0.4, 0.33), "value_scale": 8.0, "rust": 0.3,
		"length": 4.8, "width": 1.78, "cabin_front": 0.95, "cabin_rear": -1.12,
		"floor_y": 0.36, "belt_y": 0.96, "roof_y": 1.46,
		"wheelbase": 1.5, "wheel_r": 0.32, "wheel_w": 0.22, "lugs": 4,
		"engine": Vector3(0.6, 0.45, 0.7),
		"shell_value": 60,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 20, "radiator": 35, "battery": 30, "alternator": 45, "engine": 160,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120},
	},
	&"pickup": {
		"display_name": "Pickup", "style": "ute", "color": Color(0.5, 0.3, 0.2), "value_scale": 6.5, "rust": 0.4,
		"length": 5.2, "width": 1.86, "cabin_front": 1.1, "cabin_rear": -0.3,
		"floor_y": 0.47, "belt_y": 1.07, "roof_y": 1.66,
		"wheelbase": 1.65, "wheel_r": 0.39, "wheel_w": 0.26, "lugs": 5,
		"engine": Vector3(0.7, 0.5, 0.8),
		"shell_value": 90,
		"values": {"wheel": 40, "front_door": 35, "tailgate": 40, "bonnet": 45, "bumper": 25,
			"bull_bar": 60, "radiator": 45, "battery": 35, "alternator": 55, "engine": 240,
			"bench": 60, "exhaust": 30, "cat": 150, "toolbox": 80},
	},
	# Area 5, the Staff Quarters: the staff's own cars, parked where they sleep.
	&"staff_saloon": {
		"display_name": "Staff car", "style": "saloon", "color": Color(0.3, 0.32, 0.36), "value_scale": 24.0,
		"length": 4.5, "width": 1.74, "cabin_front": 0.85, "cabin_rear": -1.0,
		"floor_y": 0.34, "belt_y": 0.94, "roof_y": 1.42,
		"wheelbase": 1.4, "wheel_r": 0.32, "wheel_w": 0.21, "lugs": 4,
		"engine": Vector3(0.6, 0.45, 0.7),
		"shell_value": 60,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 20, "radiator": 35, "battery": 30, "alternator": 45, "engine": 160,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120},
	},
	&"staff_ute": {
		"display_name": "Staff ute", "style": "ute", "color": Color(0.48, 0.44, 0.36), "value_scale": 21.0,
		"length": 5.05, "width": 1.82, "cabin_front": 1.0, "cabin_rear": -0.38,
		"floor_y": 0.45, "belt_y": 1.04, "roof_y": 1.6,
		"wheelbase": 1.58, "wheel_r": 0.37, "wheel_w": 0.25, "lugs": 5,
		"engine": Vector3(0.7, 0.5, 0.8),
		"shell_value": 90,
		"values": {"wheel": 40, "front_door": 35, "tailgate": 40, "bonnet": 45, "bumper": 25,
			"bull_bar": 60, "radiator": 45, "battery": 35, "alternator": 55, "engine": 240,
			"bench": 60, "exhaust": 30, "cat": 150, "toolbox": 80},
	},
	# Area 7, the Pipeworks: wedged into the service corridors, scalded, worth a fortune.
	&"boiler_saloon": {
		"display_name": "Scalded saloon", "style": "saloon", "color": Color(0.4, 0.3, 0.26), "value_scale": 140.0, "rust": 0.15,
		"length": 4.7, "width": 1.78, "cabin_front": 0.9, "cabin_rear": -1.05,
		"floor_y": 0.34, "belt_y": 0.94, "roof_y": 1.42,
		"wheelbase": 1.45, "wheel_r": 0.32, "wheel_w": 0.22, "lugs": 4,
		"engine": Vector3(0.6, 0.45, 0.7),
		"shell_value": 60,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 20, "radiator": 35, "battery": 30, "alternator": 45, "engine": 160,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120},
	},
	&"boiler_ute": {
		"display_name": "Scalded ute", "style": "ute", "color": Color(0.5, 0.36, 0.28), "value_scale": 120.0, "rust": 0.15,
		"length": 5.0, "width": 1.82, "cabin_front": 1.0, "cabin_rear": -0.36,
		"floor_y": 0.45, "belt_y": 1.05, "roof_y": 1.6,
		"wheelbase": 1.58, "wheel_r": 0.37, "wheel_w": 0.25, "lugs": 5,
		"engine": Vector3(0.7, 0.5, 0.8),
		"shell_value": 90,
		"values": {"wheel": 40, "front_door": 35, "tailgate": 40, "bonnet": 45, "bumper": 25,
			"bull_bar": 60, "radiator": 45, "battery": 35, "alternator": 55, "engine": 240,
			"bench": 60, "exhaust": 30, "cat": 150, "toolbox": 80},
	},
	# The Assembly's cars: the same bodies, worn and personal, worth far more. value_scale
	# multiplies every value (shell included). The area adds the name tags and lanyards.
	&"line_saloon": {
		"display_name": "Line saloon", "style": "saloon", "color": Color(0.5, 0.5, 0.48),
		"length": 4.6, "width": 1.76, "cabin_front": 0.85, "cabin_rear": -1.05,
		"floor_y": 0.35, "belt_y": 0.95, "roof_y": 1.42,
		"wheelbase": 1.4, "wheel_r": 0.32, "wheel_w": 0.22, "lugs": 4,
		"engine": Vector3(0.6, 0.45, 0.7),
		"shell_value": 60, "value_scale": 400.0,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 20, "radiator": 35, "battery": 30, "alternator": 45, "engine": 160,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120},
	},
	&"line_ute": {
		"display_name": "Line ute", "style": "ute", "color": Color(0.62, 0.6, 0.55),
		"length": 5.1, "width": 1.84, "cabin_front": 1.05, "cabin_rear": -0.35,
		"floor_y": 0.45, "belt_y": 1.05, "roof_y": 1.62,
		"wheelbase": 1.6, "wheel_r": 0.38, "wheel_w": 0.26, "lugs": 5,
		"engine": Vector3(0.7, 0.5, 0.8),
		"shell_value": 90, "value_scale": 400.0,
		"values": {"wheel": 40, "front_door": 35, "tailgate": 40, "bonnet": 45, "bumper": 25,
			"bull_bar": 60, "radiator": 45, "battery": 35, "alternator": 55, "engine": 240,
			"bench": 60, "exhaust": 30, "cat": 150, "toolbox": 80},
	},
	# The Undercroft's cars: older and stranger, with someone's things left inside.
	&"old_saloon": {
		"display_name": "Old saloon", "style": "saloon", "color": Color(0.36, 0.3, 0.22),
		"length": 4.85, "width": 1.8, "cabin_front": 0.8, "cabin_rear": -1.15,
		"floor_y": 0.33, "belt_y": 0.92, "roof_y": 1.38,
		"wheelbase": 1.5, "wheel_r": 0.33, "wheel_w": 0.2, "lugs": 4,
		"engine": Vector3(0.7, 0.5, 0.72), "bumper_color": Color(0.7, 0.7, 0.68),
		"shell_value": 60, "value_scale": 50.0,
		"values": {"wheel": 30, "front_door": 25, "rear_door": 22, "bonnet": 35, "boot_lid": 30,
			"bumper": 25, "radiator": 35, "battery": 30, "alternator": 45, "engine": 170,
			"seat": 20, "rear_seat": 30, "exhaust": 25, "cat": 120, "belongings": 90},
	},
	&"old_ute": {
		"display_name": "Old ute", "style": "ute", "color": Color(0.45, 0.42, 0.3),
		"length": 5.0, "width": 1.8, "cabin_front": 1.0, "cabin_rear": -0.4,
		"floor_y": 0.47, "belt_y": 1.05, "roof_y": 1.6,
		"wheelbase": 1.55, "wheel_r": 0.37, "wheel_w": 0.24, "lugs": 5,
		"engine": Vector3(0.72, 0.52, 0.8), "bumper_color": Color(0.7, 0.7, 0.68),
		"shell_value": 80, "value_scale": 50.0,
		"values": {"wheel": 38, "front_door": 32, "tailgate": 38, "bonnet": 42, "bumper": 25,
			"bull_bar": 55, "radiator": 42, "battery": 32, "alternator": 50, "engine": 230,
			"bench": 55, "exhaust": 28, "cat": 140, "toolbox": 75, "belongings": 90},
	},
}


func _initialize() -> void:
	# Pass ids after "--" to build only those (e.g. -- line_saloon line_ute, or only=estate,pickup).
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only.append_array(a.substr(5).split(","))
		else:
			only.append(a)
	for id in BODIES:
		if not only.is_empty() and not String(id) in only:
			continue
		var def := build(id, BODIES[id])
		var path := "res://data/cars/%s.tres" % id
		var err := ResourceSaver.save(def, path)
		print("%s: %d parts, %d bolts, $%d  -> %s (%s)" % [id, def.parts.size(), def.total_bolts(), def.total_value(), path, error_string(err)])
	quit()


static func build(id: StringName, b: Dictionary) -> CarDef:
	var def := CarDef.new()
	def.id = id
	def.display_name = b.display_name
	def.body_color = b.color
	var scale: float = b.get("value_scale", 1.0)
	def.shell_value = int(round(b.shell_value * scale))
	## Fraction of bolts rusted solid (they need the angle grinder; see Bolt.rusted).
	def.rust = b.get("rust", 0.0)
	def.glue = b.get("glue", 0.0)
	var L: float = b.length
	var W: float = b.width
	var cf: float = b.cabin_front
	var cr: float = b.cabin_rear
	var fy: float = b.floor_y
	var by: float = b.belt_y
	var ry: float = b.roof_y
	var wr: float = b.wheel_r
	var ute: bool = b.style == "ute"
	def.body = {"style": b.style, "length": L, "width": W, "cabin_front": cf, "cabin_rear": cr,
		"floor_y": fy, "belt_y": by, "roof_y": ry, "wheelbase": b.wheelbase, "wheel_r": wr}
	var v: Dictionary = {}
	for k in b.values:
		v[k] = int(round(b.values[k] * scale))

	# --- Shell: floor first (PartLook paints index 0 dark), then the dash, then panels. ---
	var shell := PackedVector3Array()
	var add := func(c: Vector3, s: Vector3) -> void:
		shell.append(c)
		shell.append(s)
	add.call(Vector3(0, fy, 0), Vector3(L - 0.2, 0.1, W - 0.06))
	add.call(Vector3(cf - 0.15, by - 0.1, 0), Vector3(0.15, 0.2, W - 0.2))  # dash
	add.call(Vector3(cf, (fy + by) / 2, 0), Vector3(0.06, by - fy, W - 0.12))  # firewall
	if ute:
		add.call(Vector3(cr, (fy + ry) / 2, 0), Vector3(0.06, ry - fy, W - 0.12))  # cab back
	else:
		add.call(Vector3(cr, (fy + by) / 2, 0), Vector3(0.06, by - fy, W - 0.12))  # rear seat bulkhead
	var roof_front := cf - (0.08 if ute else 0.28)
	var roof_back := cr + (0.03 if ute else 0.3)
	add.call(Vector3((roof_front + roof_back) / 2, ry, 0), Vector3(roof_front - roof_back, 0.06, W - 0.1))
	var wing_bottom := 2.0 * wr + 0.02
	for side in [-1.0, 1.0]:
		var z: float = side * (W / 2 - 0.04)
		# Front wings, above the wheel arches.
		var fx0 := cf
		var fx1 := L / 2 - 0.12
		add.call(Vector3((fx0 + fx1) / 2, (wing_bottom + by) / 2, z), Vector3(fx1 - fx0, by - wing_bottom, 0.06))
		# Rear quarters, or the tray sides on a ute.
		var rx0 := -L / 2 + 0.12
		var rx1 := cr - 0.03
		var top := by - 0.12 if ute else by
		add.call(Vector3((rx0 + rx1) / 2, (wing_bottom + top) / 2, z), Vector3(rx1 - rx0, top - wing_bottom, 0.06))
		# Sill under the doors.
		add.call(Vector3((cf + cr) / 2, fy + 0.06, z), Vector3(cf - cr, 0.12, 0.06))
		# Pillars: A, (B on a saloon), C.
		var pillars := [cf - (0.1 if ute else 0.2), cr + (0.02 if ute else 0.2)]
		for px in pillars:
			add.call(Vector3(px, (by + ry) / 2, z), Vector3(0.08, ry - by, 0.06))
		if not ute:
			# B-pillar: from the sill up to the roof, between the front and rear doors.
			var b0 := fy + 0.12
			add.call(Vector3((cf + cr) / 2, (b0 + ry) / 2, z), Vector3(0.08, ry - b0, 0.06))
	def.shell_boxes = shell

	# --- Parts ---
	var parts: Array[PartDef] = []
	var wb: float = b.wheelbase
	var ww: float = b.wheel_w
	var lugs: int = b.lugs
	for wx in [[wb, "f"], [-wb, "r"]]:
		for wz in [[-1.0, "l"], [1.0, "r"]]:
			var bolts := PackedVector3Array()
			for i in lugs:
				var a := TAU * i / lugs + PI / 4
				bolts.append(Vector3(cos(a) * 0.1, sin(a) * 0.1, wz[0] * ww / 2))
			parts.append(_part("wheel_%s%s" % [wx[1], wz[1]], "Wheel", "wheel", Vector3(2 * wr, 2 * wr, ww),
				Vector3(wx[0], wr, wz[0] * (W / 2 + 0.01)), Color(0.12, 0.12, 0.13), PartDef.Weight.MEDIUM,
				v.wheel, bolts, Vector3(0, 0, wz[0]), [], &"wheels"))

	var door_bottom := fy + 0.1
	var door_h := by - door_bottom
	var door_y := (door_bottom + by) / 2
	var door_spans := [["front_door", "Front door", cf - 0.02, cr + 0.02 if ute else (cf + cr) / 2 + 0.01]]
	if not ute:
		door_spans.append(["rear_door", "Rear door", (cf + cr) / 2 - 0.01, cr + 0.02])
	for d in door_spans:
		var len: float = d[2] - d[3]
		for side in [[-1.0, "l"], [1.0, "r"]]:
			var s: float = side[0]
			parts.append(_part("%s_%s" % [d[0], side[1]], d[1], "box", Vector3(len, door_h, 0.06),
				Vector3((d[2] + d[3]) / 2, door_y, s * (W / 2 + 0.03)), b.color, PartDef.Weight.MEDIUM,
				v[d[0]], PackedVector3Array([Vector3(len / 2 - 0.06, door_h * 0.3, s * 0.03), Vector3(len / 2 - 0.06, -door_h * 0.3, s * 0.03)]),
				Vector3(0, 0, s), [], &"doors"))

	# Bonnet: stops short of the windscreen so its hinge bolts are outside the car.
	var bon0 := cf + 0.06
	var bon1 := L / 2 - 0.08
	var bl := bon1 - bon0
	parts.append(_part("bonnet", "Bonnet", "box", Vector3(bl, 0.05, W - 0.12), Vector3((bon0 + bon1) / 2, by + 0.025, 0),
		b.color, PartDef.Weight.MEDIUM, v.bonnet,
		PackedVector3Array([Vector3(-bl / 2 + 0.1, 0.025, -(W / 2 - 0.2)), Vector3(-bl / 2 + 0.1, 0.025, W / 2 - 0.2)]),
		Vector3.UP, [], &"panels"))
	if ute:
		var th := by - 0.12 - (fy + 0.05)
		parts.append(_part("tailgate", "Tailgate", "box", Vector3(0.06, th, W - 0.16), Vector3(-L / 2 + 0.09, fy + 0.05 + th / 2, 0),
			b.color, PartDef.Weight.MEDIUM, v.tailgate,
			PackedVector3Array([Vector3(-0.03, -th / 2 + 0.08, -(W / 2 - 0.25)), Vector3(-0.03, -th / 2 + 0.08, W / 2 - 0.25)]),
			Vector3(-1, 0, 0), [], &"panels"))
		parts.append(_part("toolbox", "Tray toolbox", "box", Vector3(0.45, 0.4, W - 0.36), Vector3(cr - 0.3, fy + 0.25, 0),
			Color(0.62, 0.64, 0.66), PartDef.Weight.MEDIUM, v.toolbox,
			PackedVector3Array([Vector3(0.12, 0.2, -(W / 2 - 0.35)), Vector3(0.12, 0.2, W / 2 - 0.35)]),
			Vector3.UP, [], &"boxes"))
	else:
		var bt0 := -L / 2 + 0.1
		var bt1 := cr - 0.04
		var btl := bt1 - bt0
		parts.append(_part("boot_lid", "Boot lid", "box", Vector3(btl, 0.05, W - 0.12), Vector3((bt0 + bt1) / 2, by + 0.025, 0),
			b.color, PartDef.Weight.MEDIUM, v.boot_lid,
			PackedVector3Array([Vector3(btl / 2 - 0.1, 0.025, -(W / 2 - 0.2)), Vector3(btl / 2 - 0.1, 0.025, W / 2 - 0.2)]),
			Vector3.UP, [], &"panels"))

	for end in [[1.0, "front_bumper", "Front bumper"], [-1.0, "rear_bumper", "Rear bumper"]]:
		var e: float = end[0]
		var bz := W / 2 - 0.12
		var reqs := ["bull_bar"] if ute and e > 0 else []
		parts.append(_part(end[1], end[2], "box", Vector3(0.15, 0.25, W + 0.06), Vector3(e * (L / 2 + 0.05), fy + 0.15, 0),
			b.get("bumper_color", Color(0.2, 0.2, 0.2)), PartDef.Weight.LIGHT, v.bumper,
			PackedVector3Array([Vector3(e * 0.075, 0, -bz), Vector3(e * 0.075, 0, -bz / 3), Vector3(e * 0.075, 0, bz / 3), Vector3(e * 0.075, 0, bz)]),
			Vector3(e, 0, 0), reqs, &"panels"))
	if ute:
		parts.append(_part("bull_bar", "Bull bar", "box", Vector3(0.1, 0.6, W - 0.2), Vector3(L / 2 + 0.23, fy + 0.4, 0),
			Color(0.55, 0.56, 0.58), PartDef.Weight.MEDIUM, v.bull_bar,
			PackedVector3Array([Vector3(0.05, -0.2, -0.6), Vector3(0.05, -0.2, 0.6), Vector3(0.05, 0.2, -0.6), Vector3(0.05, 0.2, 0.6)]),
			Vector3(1, 0, 0), [], &"panels"))

	var es: Vector3 = b.engine
	var ex := (cf + L / 2) / 2 - 0.05
	parts.append(_part("radiator", "Radiator", "box", Vector3(0.1, 0.4, W - 0.5), Vector3(L / 2 - 0.15, by - 0.25, 0),
		Color(0.3, 0.3, 0.3), PartDef.Weight.LIGHT, v.radiator,
		PackedVector3Array([Vector3(0.05, 0.15, -0.45), Vector3(0.05, 0.15, 0.45), Vector3(0.05, -0.15, -0.45), Vector3(0.05, -0.15, 0.45)]),
		Vector3(1, 0, 0), ["front_bumper", "bonnet"], &"engine_bay"))
	parts.append(_part("battery", "Battery", "box", Vector3(0.25, 0.2, 0.2), Vector3(ex + 0.1, fy + 0.2, W / 2 - 0.33),
		Color(0.15, 0.15, 0.15), PartDef.Weight.LIGHT, v.battery,
		PackedVector3Array([Vector3(-0.08, 0.1, 0), Vector3(0.08, 0.1, 0)]), Vector3.UP, ["bonnet"], &"engine_bay"))
	parts.append(_part("alternator", "Alternator", "box", Vector3(0.18, 0.16, 0.14), Vector3(ex + es.x / 2 - 0.12, fy + es.y * 0.75, -0.15 + es.z / 2 + 0.08),
		Color(0.55, 0.55, 0.5), PartDef.Weight.LIGHT, v.alternator,
		PackedVector3Array([Vector3(-0.05, 0.08, 0), Vector3(0.05, 0.08, 0)]), Vector3.UP, ["bonnet"], &"engine_bay"))
	parts.append(_part("cat", "Catalytic converter", "pipe", Vector3(0.42, 0.17, 0.17), Vector3(ex, fy + 0.22, -0.15 - es.z / 2 - 0.13),
		Color(0.62, 0.6, 0.56), PartDef.Weight.LIGHT, v.cat,
		PackedVector3Array([Vector3(-0.13, 0.085, 0), Vector3(0.13, 0.085, 0)]), Vector3.UP, ["bonnet"], &"cats"))
	var eng := _part("engine", "Engine block", "box", es, Vector3(ex, fy + 0.05 + es.y / 2, -0.15),
		Color(0.35, 0.33, 0.3), PartDef.Weight.HEAVY, v.engine, PackedVector3Array(), Vector3.UP,
		["bonnet", "radiator", "battery", "alternator", "cat"], &"engines")
	var eb := PackedVector3Array()
	for i in 4:
		var x := -es.x / 2 + 0.08 + i * (es.x - 0.16) / 3.0
		for z in [-es.z / 2 + 0.1, es.z / 2 - 0.1]:
			eb.append(Vector3(x, es.y / 2, z))
	eng.bolts = eb
	eng.needs_upgrade = &"engine_hoist"
	parts.append(eng)

	var seat_bolts := PackedVector3Array([Vector3(0.18, -0.15, -0.18), Vector3(0.18, -0.15, 0.18), Vector3(-0.05, -0.15, -0.18), Vector3(-0.05, -0.15, 0.18)])
	if ute:
		var bw := W - 0.4
		parts.append(_part("bench", "Bench seat", "seat", Vector3(0.5, 0.75, bw), Vector3(cr + 0.4, fy + 0.05 + 0.375, 0),
			Color(0.3, 0.27, 0.22), PartDef.Weight.MEDIUM, v.bench,
			PackedVector3Array([Vector3(0.18, -0.15, -bw / 2 + 0.15), Vector3(0.18, -0.15, bw / 2 - 0.15), Vector3(-0.05, -0.15, -bw / 2 + 0.15), Vector3(-0.05, -0.15, bw / 2 - 0.15)]),
			Vector3.UP, ["front_door_l"], &"seats"))
	else:
		for side in [[-1.0, "l"], [1.0, "r"]]:
			parts.append(_part("seat_" + side[1], "Seat", "seat", Vector3(0.5, 0.75, 0.5), Vector3(cf - 0.6, fy + 0.05 + 0.375, side[0] * 0.4),
				Color(0.3, 0.27, 0.22), PartDef.Weight.MEDIUM, v.seat, seat_bolts, Vector3.UP, ["front_door_" + side[1]], &"seats"))
		var rw := W - 0.4
		parts.append(_part("rear_seat", "Rear seat", "seat", Vector3(0.5, 0.7, rw), Vector3(cr + 0.4, fy + 0.05 + 0.35, 0),
			Color(0.3, 0.27, 0.22), PartDef.Weight.MEDIUM, v.rear_seat,
			PackedVector3Array([Vector3(0.18, -0.15, -rw / 2 + 0.15), Vector3(0.18, -0.15, rw / 2 - 0.15)]),
			Vector3.UP, ["rear_door_l"], &"seats"))

	# Exhaust: one hanger bolt on top, right under the back edge of the body.
	var pipe_len := 1.2
	var px := -L / 2 + pipe_len / 2 - 0.1
	parts.append(_part("exhaust", "Exhaust", "pipe", Vector3(pipe_len, 0.1, 0.1), Vector3(px, 0.18 + (fy - 0.35), 0.45),
		Color(0.5, 0.45, 0.4), PartDef.Weight.MEDIUM, v.exhaust,
		PackedVector3Array([Vector3(-pipe_len / 2 + 0.06, 0.05, 0)]), Vector3.UP, ["rear_bumper"], &"exhaust"))
	if v.has("belongings"):
		# Someone's things in a cardboard box: on the back seat, or in the ute's tray.
		var bpos := Vector3(cr - 0.95, fy + 0.25, 0.35) if ute else Vector3(cr + 0.35, fy + 0.62, -0.35)
		var breq := ["tailgate"] if ute else ["rear_door_l"]
		parts.append(_part("belongings", "Box of belongings", "box", Vector3(0.42, 0.3, 0.34), bpos,
			Color(0.55, 0.42, 0.28), PartDef.Weight.LIGHT, v.belongings,
			PackedVector3Array([Vector3(0, 0.15, 0)]), Vector3.UP, breq, &"belongings"))
	def.parts = parts
	return def


static func _part(id: String, display: String, shape: String, size: Vector3, pos: Vector3, color: Color,
		weight: int, value: int, bolts: PackedVector3Array, normal: Vector3, requires: Array, category: StringName) -> PartDef:
	var p := PartDef.new()
	p.id = StringName(id)
	p.display_name = display
	p.shape = shape
	p.size = size
	p.position = pos
	p.color = color
	p.weight = weight
	p.value = value
	p.bolts = bolts
	p.bolt_normal = normal
	p.requires = PackedStringArray(requires)
	p.category = category
	return p
