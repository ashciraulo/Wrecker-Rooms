class_name Throat
extends Node3D
## The tunnel behind the middle mouth, modelled by art_src/throat.py. The player walks in, and at
## the turn, halfway along, is rotated half a turn about the vertical, so they are walking back up
## to the mouth they came in by. The tunnel is the same either way from there, so nothing shows.

## The player has reached the turn.
signal turned
## The mouth has shut and the wall is whole again.
signal closed

const FOG := Color(.1, .024, .028)
const AMBIENT := Color(1.0, .66, .62)
## Distances from the turn where a light hangs. Those in sight of the turn come in pairs.
const LIGHTS := [-49., -42., -34.5, -27., -20., -13., -6., 6., 13.]
const LIGHT_COLORS := [Color(1., .62, .5), Color(1., .74, .5), Color(1., .5, .48)]
## Walls either side of the mouth, so nobody slips in behind the lips.
const JAMBS := [Vector3(2.35, 1.8, -7.35), Vector3(-2.35, 1.8, -7.35)]

const MIDDLE_OF_LIPS := Vector3(0, 2.4, -7.9)

## What the next workshop needs to put the player where they were. Empty except during the turn.
static var carried := {}

## True in the workshop the player comes out into. The lips are then a growth of their own.
var way_out := false
## Metres in from the mouth, 0 in the room.
var along := 0.
var middle: Transform3D
var _path: Array[Vector3] = []
var _yaw: Array[float] = []
var _step := .5
var _turn := 54.
var _lights: Array[OmniLight3D] = []
var _lips: Array[MeshInstance3D] = []
var _shutting := false
var _age := 0.


func _init(p_way_out := false) -> void:
	way_out = p_way_out
	name = "Throat"


func _ready() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/throat.json"))
	_step = data.step
	_turn = data.turn
	for q in data.path:
		_path.append(Vector3(q[0], q[1], q[2]))
		_yaw.append(q[3])
	var at := roundi(_turn / _step)
	middle = Transform3D(Basis(Vector3.UP, _yaw[at]), _path[at])
	_build()
	for u in LIGHTS:
		var light := OmniLight3D.new()
		var i := roundi((_turn + u) / _step)
		var side := .55 * sin(absf(u) * 1.7) * -signf(u)
		light.position = _path[i] + Basis(Vector3.UP, _yaw[i]) * Vector3(side, 2.1, 0)
		light.light_color = LIGHT_COLORS[roundi(absf(u)) % 3]
		light.omni_range = 8.5
		light.omni_attenuation = .8
		light.set_meta("far", absf(u))
		add_child(light)
		_lights.append(light)


func _build() -> void:
	var model: Node = preload("res://assets/takeover/throat.glb").instantiate()
	add_child(model)
	var shared := {}
	for mesh: MeshInstance3D in model.get_children():
		var fields := String(mesh.name).split("_")
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if fields[0] == "walk":
			_solid(mesh.mesh.create_trimesh_shape(), Vector3.ZERO)
			mesh.queue_free()
			continue
		if fields[0] == "lips" and not way_out:
			mesh.queue_free()
			continue
		var kind := fields[fields.size() - 1]
		var key := fields[0] + kind if fields[0] != "tube" else "tube"
		if not shared.has(key):
			shared[key] = _material(fields[0], kind)
		mesh.material_override = shared[key]
		if fields[0] == "lips":
			_lips.append(mesh)
	for at in JAMBS:
		var box := BoxShape3D.new()
		box.size = Vector3(1.9, 3.6, 1.3)
		_solid(box, at)
	set_gape(1.)


func _material(group: String, kind: String) -> ShaderMaterial:
	var mat: ShaderMaterial = preload("res://scripts/world/takeover.gd").flesh_material(kind)
	mat.set_shader_parameter("elder", 1.)
	if group == "tube":
		mat.shader = preload("res://scripts/visual/throat.gdshader")
	if group != "lips":
		mat.set_shader_parameter("moves", 0.)
		mat.set_shader_parameter("turned", true)
		mat.set_shader_parameter("pivot", Vector2(middle.origin.x, middle.origin.z))
	if kind == "eye":
		mat.set_shader_parameter("ball", .26)
		mat.set_shader_parameter("facing", Vector3(0, .01, 0))
	return mat


func _solid(shape: Shape3D, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.position = at
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	return body


## Opens the lips: 1 is wide enough to walk through.
func set_gape(value: float) -> void:
	for mesh in _lips:
		mesh.material_override.set_shader_parameter("gape", value)


## Draws the lips in towards the middle of the shutter: 1 is full size, 0 a point.
func _pucker(size: float) -> void:
	for mesh in _lips:
		mesh.transform = Transform3D(Basis.from_scale(Vector3.ONE * size), MIDDLE_OF_LIPS * (1. - size))


## 0 in the room, 1 well inside.
func depth() -> float:
	return smoothstep(1.5, 13., along)


## Metres walked, of the whole way through.
func progress() -> float:
	return (2. * _turn - along if way_out else along) / (2. * _turn)


func _process(delta: float) -> void:
	_age += delta
	for light in _lights:
		var far: float = light.get_meta("far")
		light.light_energy = 2.3 + .7 * sin(_age * 1.15 + far * .42) + .12 * sin(_age * 7.1 + far)


## Works out how far in the player is, and turns them at the middle.
func follow(player: Player) -> void:
	var pos := player.global_position
	if pos.z > -8. or _shutting:
		along = 0.
		return
	var best := INF
	for i in _path.size():
		var d := Vector2(pos.x - _path[i].x, pos.z - _path[i].z).length_squared()
		if d < best:
			best = d
			along = i * _step
	if absf(along - _turn) < 6. and (pos - middle.origin).dot(-middle.basis.z) > 0.:
		player.global_position = Vector3(2. * middle.origin.x - pos.x, pos.y, 2. * middle.origin.z - pos.z)
		player.rotate_y(PI)
		player.velocity *= Vector3(-1, 1, -1)
		player.reset_physics_interpolation()
		along = 2. * _turn - along
		turned.emit()


## The mouth closes over the tunnel, then draws itself in until there is only the shutter.
func shut(workshop: Workshop) -> void:
	if _shutting:
		return
	_shutting = true
	along = 0.
	var box := BoxShape3D.new()
	box.size = Vector3(4., 3.6, 1.2)
	_solid(box, Vector3(0, 1.8, -7.4))
	Sfx.play_3d(&"chute_swallow", Vector3(0, 1.8, -7.), 0., .5)
	var tw := create_tween()
	tw.tween_method(set_gape, 1., 0., 1.7).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		workshop.open_middle_door(false)
		Sfx.play_3d(&"door_rattle", Vector3(0, 1.6, -7.9), -2., .8)
		for mesh in find_children("tube_*", "MeshInstance3D", true, false) + find_children("set_*", "MeshInstance3D", true, false):
			mesh.queue_free())
	tw.tween_method(_pucker, 1., .92, .5).set_trans(Tween.TRANS_SINE)
	tw.tween_method(_pucker, .92, .001, 1.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		closed.emit()
		queue_free())
