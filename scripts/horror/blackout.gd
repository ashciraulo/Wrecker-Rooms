class_name Blackout
extends Node
## Turns an area's lights off and back on. Works on every light in the group &"area_lights".
##
## A light can carry metadata so its fixture goes dark with it:
##   &"fixture_meshes": Array of MeshInstance3D (glowing tubes) to swap to an unlit material
##   &"buzz": Array of AudioStreamPlayer3D (hum) to stop
## The area's WorldEnvironment ambient light, and any registered emissive materials (daylight
## windows), fade down too.

signal light_out(index: int)
signal all_out
signal restored

const DARK_AMBIENT := 0.04
## sequence() only puts out lights this close to its `near` point (one area's worth).
const NEAR_RADIUS := 120.0

var lights: Array[Light3D] = []
var env: Environment
var emissive: Array = []  # [{mat, energy}]
var is_dark := false

var _base_energy: Dictionary = {}
var _base_ambient := 0.4
var _dark_tube: StandardMaterial3D
var _tween: Tween


func _ready() -> void:
	_dark_tube = StandardMaterial3D.new()
	_dark_tube.albedo_color = Color(0.22, 0.22, 0.2)
	_dark_tube.roughness = 0.6


## Call once the area is built.
func collect(area: Node) -> void:
	lights.clear()
	for n in get_tree().get_nodes_in_group(&"area_lights"):
		if n is Light3D and area.is_ancestor_of(n):
			lights.append(n)
			_base_energy[n] = n.light_energy
	if area.has_method(&"base_environment"):
		# The Workshop: its own sky, not whatever hallway blend is showing.
		env = area.base_environment()
		if env:
			_base_ambient = env.ambient_light_energy
		return
	for c in area.get_children():
		if c is WorldEnvironment and c.environment:
			env = c.environment
			_base_ambient = env.ambient_light_energy


func add_emissive(mat: ShaderMaterial) -> void:
	emissive.append({"mat": mat, "energy": float(mat.get_shader_parameter("emission_energy"))})


## Lights go out one after another over `duration` seconds, furthest from `near` first,
## so the dark closes in on the player.
func sequence(duration: float, near: Vector3) -> void:
	_kill_tween()
	# Only the lights of the area around `near`: the others are hundreds of metres away.
	var order := lights.filter(func(l): return is_instance_valid(l) and l.is_inside_tree() and l.global_position.distance_to(near) < NEAR_RADIUS)
	order.sort_custom(func(a, b): return a.global_position.distance_to(near) > b.global_position.distance_to(near))
	_tween = create_tween()
	var step := duration / maxf(order.size(), 1)
	_tween.tween_method(_set_ambient_t, 0.0, 1.0, duration)
	for i in order.size():
		var l: Light3D = order[i]
		_tween.parallel().tween_callback(func():
			_stutter_out(l)
			light_out.emit(i)).set_delay(step * (i + 0.6))
	_tween.tween_callback(func():
		is_dark = true
		all_out.emit())


## Everything off at once, with a single breaker clunk.
func all_off() -> void:
	_kill_tween()
	for l in lights:
		_set_light(l, false)
	_set_ambient_t(1.0)
	if not lights.is_empty():
		Sfx.play_3d(&"clunk", lights[0].global_position, 4.0, 0.5, 0.0)
	is_dark = true
	all_out.emit()


func restore(fade := 1.2) -> void:
	_kill_tween()
	is_dark = false
	_tween = create_tween()
	_tween.tween_method(_set_ambient_t, 1.0, 0.0, fade)
	for i in lights.size():
		var l: Light3D = lights[i]
		_tween.parallel().tween_callback(func():
			if not is_instance_valid(l) or not l.is_inside_tree():
				return
			_set_light(l, true)
			Sfx.play_3d(&"pipe_tick", l.global_position, -10.0, 1.4, 0.2)).set_delay(fade * i / maxf(lights.size(), 1))
	_tween.tween_callback(func(): restored.emit())


## A quick stutter of every light. Ambient scare; they come back on.
func stutter(seconds := 1.4) -> void:
	if is_dark:
		return
	var tw := create_tween()
	var t := 0.0
	while t < seconds:
		var off := randf_range(0.04, 0.18)
		var on := randf_range(0.03, 0.22)
		tw.tween_callback(func():
			for l in lights:
				l.light_energy = _base_energy.get(l, 1.0) * 0.1)
		tw.tween_interval(off)
		tw.tween_callback(func():
			for l in lights:
				l.light_energy = _base_energy.get(l, 1.0))
		tw.tween_interval(on)
		t += off + on


func _stutter_out(l: Light3D) -> void:
	var tw := create_tween()
	for i in 3:
		tw.tween_callback(func(): _set_light(l, false))
		tw.tween_interval(randf_range(0.04, 0.12))
		tw.tween_callback(func(): _set_light(l, true))
		tw.tween_interval(randf_range(0.05, 0.15))
	tw.tween_callback(func():
		_set_light(l, false)
		Sfx.play_3d(&"clunk", l.global_position, -2.0, 0.6, 0.1))


func _set_light(l: Light3D, on: bool) -> void:
	if not is_instance_valid(l):
		return
	l.visible = on
	for m in l.get_meta(&"fixture_meshes", []):
		if is_instance_valid(m):
			if not m.has_meta(&"lit_material"):
				m.set_meta(&"lit_material", m.material_override)
			m.material_override = m.get_meta(&"lit_material") if on else _dark_tube
	for b in l.get_meta(&"buzz", []):
		if is_instance_valid(b) and b.is_inside_tree() and b.stream:
			if on and not b.playing:
				b.play(randf() * b.stream.get_length())
			elif not on:
				b.stop()


## 0 = normal, 1 = dark.
func _set_ambient_t(t: float) -> void:
	if env:
		env.ambient_light_energy = lerpf(_base_ambient, DARK_AMBIENT, t)
	for e in emissive:
		e.mat.set_shader_parameter("emission_energy", lerpf(e.energy, e.energy * 0.04, t))


func _kill_tween() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
