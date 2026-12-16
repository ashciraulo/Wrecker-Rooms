class_name Part
extends RigidBody3D
## A car part. Frozen in place while bolted on; becomes a loose physics object when its last bolt goes.

signal detached(part: Part)

var def: PartDef
var car: Car
var car_def_id: StringName
var attached := true
var held := false
var consumed := false
var bolts: Array[Bolt] = []
var _clunk_cooldown := 0.0


static func create(part_def: PartDef, body_color: Color, owner_car_def: StringName) -> Part:
	var p := Part.new()
	p.def = part_def
	p.car_def_id = owner_car_def
	p.name = String(part_def.id)
	p.mass = part_def.mass()
	p._build_visual(body_color)
	return p


func _build_visual(body_color: Color) -> void:
	var color := def.color
	if def.category == &"doors" or def.category == &"panels" and def.weight != PartDef.Weight.LIGHT:
		color = body_color
	var s := def.size
	match def.shape:
		"wheel":
			_cylinder(s.x * 0.5, s.z, Basis(Vector3.RIGHT, PI / 2), color)
			var hub := MeshInstance3D.new()
			var hm := CylinderMesh.new()
			hm.top_radius = s.x * 0.24
			hm.bottom_radius = s.x * 0.24
			hm.height = s.z + 0.01
			hm.radial_segments = 10
			hub.mesh = hm
			hub.basis = Basis(Vector3.RIGHT, PI / 2)
			hub.material_override = Greybox.mat(Color(0.45, 0.45, 0.47))
			add_child(hub)
		"pipe":
			_cylinder(s.y * 0.5, s.x, Basis(Vector3.FORWARD, PI / 2), color)
		"seat":
			var base_h := s.y * 0.3
			Greybox.box_mesh(self, Vector3(0, -s.y * 0.5 + base_h * 0.5, 0), Vector3(s.x, base_h, s.z), color)
			Greybox.box_shape(self, Vector3(0, -s.y * 0.5 + base_h * 0.5, 0), Vector3(s.x, base_h, s.z))
			var back := Vector3(s.x * 0.25, s.y, s.z)
			Greybox.box_mesh(self, Vector3(-s.x * 0.5 + back.x * 0.5, 0, 0), back, color)
			Greybox.box_shape(self, Vector3(-s.x * 0.5 + back.x * 0.5, 0, 0), back)
		_:
			Greybox.box_mesh(self, Vector3.ZERO, s, color)
			Greybox.box_shape(self, Vector3.ZERO, s)


func _cylinder(radius: float, height: float, b: Basis, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 1
	mi.mesh = cm
	mi.basis = b
	mi.material_override = Greybox.mat(color)
	add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	cs.basis = b
	add_child(cs)


## Sets the part up bolted onto a car.
func attach_to(owner_car: Car) -> void:
	car = owner_car
	attached = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	collision_layer = Greybox.LAYER_WORLD
	collision_mask = 0
	position = def.position
	for b in def.bolts:
		var bolt := Bolt.new()
		add_child(bolt)
		bolt.setup(self, b, def.bolt_normal)
		bolts.append(bolt)


## Sets the part up as a loose object (used when restoring a save).
func make_loose() -> void:
	attached = false
	car = null
	_go_physical()


func blocked_by() -> Array[String]:
	var names: Array[String] = []
	if car == null:
		return names
	for req in def.requires:
		if car.has_part(StringName(req)):
			names.append(car.def.get_part(StringName(req)).display_name)
	return names


func can_carry() -> bool:
	return def.needs_upgrade == &"" or GameState.owns(def.needs_upgrade)


func remaining_bolts() -> Array[Bolt]:
	var list: Array[Bolt] = []
	for b in bolts:
		if not b.removed:
			list.append(b)
	return list


func on_bolt_removed(_bolt: Bolt) -> void:
	GameState.bump_stat(&"bolts")
	Prop.event("first_bolt")
	if remaining_bolts().is_empty():
		detach()


func detach() -> void:
	if not attached:
		return
	attached = false
	var world := car.get_parent() if car else get_tree().current_scene
	var out := (global_basis * def.bolt_normal).normalized()
	var owner_car := car
	car = null
	reparent(world, true)
	_go_physical()
	apply_central_impulse((out * 1.2 + Vector3.UP * 0.6) * mass * 0.6)
	apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * mass * 0.1)
	Sfx.play_3d(&"part_detach", global_position, -2.0, 1.25 - def.weight * 0.15)
	if owner_car:
		owner_car.on_part_detached(self)
	if def.category != &"":
		GameState.bump_stat(StringName("removed." + def.category))
	GameState.bump_stat(&"parts_removed")
	Prop.event("first_part")
	detached.emit(self)


func _go_physical() -> void:
	freeze = false
	collision_layer = Greybox.LAYER_LOOSE
	collision_mask = Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE
	contact_monitor = true
	max_contacts_reported = 2
	continuous_cd = def.weight == PartDef.Weight.LIGHT
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	add_to_group(&"loose_parts")


func _physics_process(delta: float) -> void:
	_clunk_cooldown = maxf(_clunk_cooldown - delta, 0.0)


func _on_body_entered(_body: Node) -> void:
	if held or consumed or _clunk_cooldown > 0.0:
		return
	var speed := linear_velocity.length()
	if speed > 1.2:
		_clunk_cooldown = 0.25
		var id := &"clang" if def.category in [&"doors", &"panels"] else (&"thump" if def.category in [&"wheels", &"seats"] else &"clunk")
		Sfx.play_3d(id, global_position, clampf(-14.0 + speed * 3.0, -14.0, 0.0), 1.3 - def.weight * 0.25)
