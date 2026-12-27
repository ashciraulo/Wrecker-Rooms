class_name Bolt
extends StaticBody3D
## A bolt on a part. Hold the use button on it to wind it out; progress is kept if you stop.

const COLOR := Color(0.62, 0.6, 0.52)
const HIGHLIGHT := Color(1.0, 0.82, 0.3)
const BLOCKED := Color(0.55, 0.25, 0.2)
const RUST := Color(0.5, 0.26, 0.12)
## Cutting a rusted bolt with the angle grinder takes this many times as long as unbolting
## a clean one; each "grinder discs" level takes off a quarter of the extra.
const RUST_FACTOR := 2.5

var part: Part
var progress := 0.0
var removed := false
## Rusted solid: only the angle grinder (or a wrecker arm) gets it off. See Car rust.
var rusted := false
var _head: MeshInstance3D
var _mat: StandardMaterial3D
var _base_offset := 0.0


func setup(owner_part: Part, local_pos: Vector3, normal: Vector3) -> void:
	part = owner_part
	position = local_pos
	# Point this node's +Y along the bolt normal.
	var n := normal.normalized()
	var ref := Vector3.FORWARD if absf(n.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var x := ref.cross(n).normalized()
	basis = Basis(x, n, x.cross(n)).orthonormalized()
	collision_layer = Greybox.LAYER_BOLTS
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.06
	cs.shape = sphere
	cs.position = Vector3(0, 0.02, 0)
	add_child(cs)
	_head = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.03
	cyl.bottom_radius = 0.03
	cyl.height = 0.04
	cyl.radial_segments = 6
	cyl.rings = 1
	_head.mesh = cyl
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = COLOR
	_mat.metallic = 0.6
	_mat.roughness = 0.4
	_head.material_override = _mat
	_base_offset = 0.02
	_head.position = Vector3(0, _base_offset, 0)
	add_child(_head)


func set_rusted(on: bool) -> void:
	rusted = on
	if _mat:
		_mat.albedo_color = RUST if on else COLOR
		_mat.metallic = 0.1 if on else 0.6
		_mat.roughness = 0.95 if on else 0.4


## True if the player can't touch this bolt yet: rusted, and no angle grinder.
func needs_grinder() -> bool:
	return rusted and not removed and not GameState.owns(&"angle_grinder")


## How many times longer this bolt takes than a clean one.
static func rust_factor() -> float:
	return 1.0 + (RUST_FACTOR - 1.0) * pow(0.75, GameState.level(&"grinder_discs"))


func work_factor() -> float:
	return rust_factor() if rusted else 1.0


func is_workable() -> bool:
	return not removed and part != null and part.attached and part.blocked_by().is_empty()


## Adds removal progress (0..1 scale). Returns true when the bolt has just come free.
func work(amount: float) -> bool:
	if removed:
		return false
	progress = minf(progress + amount, 1.0)
	# Wind out: spin and rise a little as it loosens.
	_head.rotation.y = -progress * TAU * 3.0
	_head.position.y = _base_offset + progress * 0.025
	if progress >= 1.0:
		_unscrew()
		return true
	return false


func set_highlight(state: int) -> void:
	## 0 = none, 1 = target, 2 = blocked
	if _mat == null:
		return
	match state:
		1:
			_mat.albedo_color = HIGHLIGHT
			_mat.emission_enabled = true
			_mat.emission = HIGHLIGHT
			_mat.emission_energy_multiplier = 0.5
		2:
			_mat.albedo_color = BLOCKED
			_mat.emission_enabled = false
		_:
			_mat.albedo_color = RUST if rusted else COLOR
			_mat.emission_enabled = false


func _unscrew() -> void:
	removed = true
	collision_layer = 0
	set_highlight(0)
	Sfx.play_3d(&"pop", global_position, -4.0)
	# Pop the head off as a tiny loose bolt that clinks on the floor.
	var world := get_tree().current_scene
	var loose := RigidBody3D.new()
	loose.collision_layer = 0
	loose.collision_mask = Greybox.LAYER_WORLD
	loose.mass = 0.1
	loose.contact_monitor = true
	loose.max_contacts_reported = 1
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.03
	shape.height = 0.04
	cs.shape = shape
	loose.add_child(cs)
	var mesh := _head.duplicate() as MeshInstance3D
	mesh.position = Vector3.ZERO
	mesh.rotation = Vector3.ZERO
	loose.add_child(mesh)
	if world:
		world.add_child(loose)
		loose.global_transform = _head.global_transform
		var n := global_basis.y.normalized()
		loose.linear_velocity = n * 1.6 + Vector3(randf_range(-0.4, 0.4), 1.2, randf_range(-0.4, 0.4))
		loose.angular_velocity = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
		var clinked := [false]
		loose.body_entered.connect(func(_b):
			if not clinked[0]:
				clinked[0] = true
				Sfx.play_3d(&"clink", loose.global_position, -10.0, 1.0, 0.2))
		get_tree().create_timer(5.0).timeout.connect(loose.queue_free)
	_head.visible = false
	if rusted:
		GameState.bump_stat(&"rust_cut")
	if part:
		part.on_bolt_removed(self)


# Restoring a popped bolt must not replay its sound, physics or quota credit.
func restore_progress(value: float) -> void:
	if value >= 1.0:
		progress = 1.0
		removed = true
		collision_layer = 0
		_head.hide()
	elif value > 0.0:
		work(value)
