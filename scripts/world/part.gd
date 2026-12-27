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
var _rest_check := 0.0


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
	var painted: bool = def.category == &"doors" or def.category == &"panels" and def.weight != PartDef.Weight.LIGHT
	if painted:
		color = body_color
	var s := def.size
	var look := PartLook.material_for(def, color, painted)
	match def.shape:
		"wheel":
			_cylinder(s.x * 0.5, s.z, Basis(Vector3.RIGHT, PI / 2), look)
		"pipe":
			_cylinder(s.y * 0.5, s.x, Basis(Vector3.FORWARD, PI / 2), look)
		"seat":
			var base_h := s.y * 0.3
			Art.box(self, Vector3(0, -s.y * 0.5 + base_h * 0.5, 0), Vector3(s.x, base_h, s.z), look)
			Greybox.box_shape(self, Vector3(0, -s.y * 0.5 + base_h * 0.5, 0), Vector3(s.x, base_h, s.z))
			var back := Vector3(s.x * 0.25, s.y, s.z)
			Art.box(self, Vector3(-s.x * 0.5 + back.x * 0.5, 0, 0), back, look)
			Greybox.box_shape(self, Vector3(-s.x * 0.5 + back.x * 0.5, 0, 0), back)
		_:
			Art.box(self, Vector3.ZERO, s, look)
			Greybox.box_shape(self, Vector3.ZERO, s)
	PartLook.add_details(self, def, color)


func _cylinder(radius: float, height: float, b: Basis, material: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 1
	mi.mesh = cm
	mi.basis = b
	mi.material_override = material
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
	var rust: float = owner_car.def.rust if owner_car.def else 0.0
	var glue: float = owner_car.def.glue if owner_car.def else 0.0
	for i in def.bolts.size():
		var bolt := Bolt.new()
		add_child(bolt)
		bolt.setup(self, def.bolts[i], def.bolt_normal)
		# Which bolts are rusted is fixed by the car's colour and the bolt, so a saved car
		# comes back with the same ones.
		if rust > 0.0 and posmod(hash("%s|%s|%d" % [owner_car.body_color.to_html(false), def.id, i]), 1000) < int(rust * 1000.0):
			bolt.set_rusted(true)
		elif glue > 0.0 and posmod(hash("%s|%s|%d|glue" % [owner_car.body_color.to_html(false), def.id, i]), 1000) < int(glue * 1000.0):
			bolt.set_glued(true)
		bolts.append(bolt)


## The part's own share of the car's growth. It stays on when the part comes off.
func infest(stage: int, live := false) -> void:
	CarGrowth.dress(self, String(def.id), car_def_id, def.position, stage, live)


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
	if def.weight != PartDef.Weight.HEAVY and owner_car != null:
		_pop_clear_of(owner_car)
	else:
		_go_physical()
		apply_central_impulse((out * 1.2 + Vector3.UP * 0.6) * mass * 0.6)
		apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * mass * 0.1)
	Sfx.play_3d(&"part_detach", global_position, -2.0, 1.25 - def.weight * 0.15)
	if owner_car:
		owner_car.on_part_detached(self)
	if def.category != &"":
		GameState.bump_stat(StringName("removed." + def.category))
	GameState.bump_stat(&"parts_removed")
	Playtest.journal.event("detach",{"part":def.id,"model":car_def_id})
	Prop.event("first_part")
	detached.emit(self)


## How far from the car's centre line a popped-off part lands (car-local Z).
const POP_SIDE_DISTANCE := 1.6
const POP_TIME := 0.5


## Flies the part in an arc to the floor beside the car, then hands it to physics.
## Scripted rather than simulated so parts never wedge inside the shell or tunnel
## into the floor, and always land where a Gofer can reach them.
func _pop_clear_of(owner_car: Car) -> void:
	var side := signf(def.position.z)
	if absf(def.position.z) < 0.2:
		var player := get_tree().get_first_node_in_group(&"player") as Node3D
		side = signf(owner_car.to_local(player.global_position).z) if player else 1.0
		if side == 0.0:
			side = 1.0
	var s := def.size
	var rest := minf(s.x, minf(s.y, s.z)) * 0.5 + 0.12
	# Fan successive parts out into rows so they don't pile up and roll back under the car.
	var row := owner_car.pop_count % 3
	owner_car.pop_count += 1
	var land_local := Vector3(clampf(def.position.x + randf_range(-0.25, 0.25), -1.8, 1.8), rest,
		side * (POP_SIDE_DISTANCE + 0.4 * row + randf_range(0.0, 0.15)))
	var start := global_position
	var land := owner_car.to_global(land_local)
	land.y = rest
	var peak := maxf(start.y, land.y) + 0.6
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0
	add_to_group(&"loose_parts")  # so a save mid-flight keeps it
	var spin := Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2))
	if spin.length() < 0.5:
		spin = Vector3(0, 2, 0)
	var start_basis := global_basis
	var tw := create_tween()
	var lift := peak - maxf(start.y, land.y)
	tw.tween_method(func(t: float):
		var p := start.lerp(land, t)
		p.y += lift * 4.0 * t * (1.0 - t)
		global_position = p
		global_basis = start_basis.rotated(spin.normalized(), spin.length() * t),
		0.0, 1.0, POP_TIME)
	tw.tween_callback(func():
		if held or consumed:
			return
		_go_physical()
		linear_velocity = (land - start).normalized() * 0.8 + Vector3.DOWN * 1.0)


func _go_physical() -> void:
	freeze = false
	collision_layer = Greybox.LAYER_LOOSE
	collision_mask = Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE
	contact_monitor = true
	max_contacts_reported = 2
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	continuous_cd = true
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	add_to_group(&"loose_parts")


func _physics_process(delta: float) -> void:
	_clunk_cooldown = maxf(_clunk_cooldown - delta, 0.0)
	# Safety net: a loose part that has sunk into the floor pops back up onto it.
	if not attached and not held and not freeze and global_position.y < 0.0:
		global_position.y = def.size.y * 0.5 + 0.1
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	# A part that has come to rest under a car (rolled back, or knocked there) is moved
	# out beside it, so Gofers and the player can always reach it.
	_rest_check -= delta
	if _rest_check <= 0.0:
		_rest_check = 1.0
		# Slow is enough: a round part (an exhaust, a wheel) can creep under a car for seconds.
		if not attached and not held and not freeze and not consumed and linear_velocity.length() < 0.6:
			var world := get_tree().get_first_node_in_group(&"world")
			if world and world.has_method(&"clear_of_cars"):
				var out: Vector3 = world.clear_of_cars(global_position)
				if out != global_position:
					global_position = out + Vector3.UP * 0.2
					linear_velocity = Vector3.ZERO


func _on_body_entered(_body: Node) -> void:
	if held or consumed or _clunk_cooldown > 0.0:
		return
	var speed := linear_velocity.length()
	if speed > 1.2:
		_clunk_cooldown = 0.25
		var id := &"clang" if def.category in [&"doors", &"panels"] else (&"thump" if def.category in [&"wheels", &"seats"] else &"clunk")
		Sfx.play_3d(id, global_position, clampf(-14.0 + speed * 3.0, -14.0, 0.0), 1.3 - def.weight * 0.25)
