class_name WashAmbience
extends Node3D
## The Wash Bay's soundscape: a big wet tiled room. A low hum of pumps, the tubes buzzing,
## water dripping from somewhere you can't see, and the occasional far clang that echoes a
## beat too long. Lives under the WashBay node, so positions are in its space. Paused while
## the player is anywhere else.

const DRIP_SPOTS := [Vector3(-16, 5.5, -14), Vector3(-5.5, 6.0, -6), Vector3(5.5, 6.0, 3), Vector3(16, 5.5, -10),
	Vector3(-17, 1.0, 0), Vector3(0, 6.5, 12), Vector3(11, 6.0, -15)]
const FAR := [Vector3(-19, 2, -17), Vector3(19, 2, -17), Vector3(0, 4, -17), Vector3(-19, 1, 8)]

var _loops: Array[Node] = []
var _active := false
var _next_drip := 1.0
var _next_far := 20.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	var pumps := Sfx.make_loop_2d(&"amb_room_tone", -19.0)
	pumps.pitch_scale = 0.62
	add_child(pumps)
	_loops.append(pumps)
	var air := Sfx.make_loop_2d(&"amb_wind_doors", -30.0)
	air.pitch_scale = 0.55
	add_child(air)
	_loops.append(air)
	for light in get_tree().get_nodes_in_group(&"area_lights"):
		if light is OmniLight3D and get_parent().is_ancestor_of(light) and light.position.y > 5.0 and _loops.size() < 10:
			var buzz := Sfx.make_loop_3d(&"amb_fluoro", -20.0, 2.0, 12.0)
			buzz.pitch_scale = _rng.randf_range(1.02, 1.08)
			add_child(buzz)
			buzz.position = light.position
			light.set_meta(&"buzz", [buzz])
			_loops.append(buzz)


func set_active(on: bool) -> void:
	_active = on
	for l in _loops:
		if l is AudioStreamPlayer or l is AudioStreamPlayer3D:
			if on and not l.playing:
				l.play(_rng.randf() * 2.0)
			l.stream_paused = not on


func _process(delta: float) -> void:
	if not _active:
		return
	_next_drip -= delta
	if _next_drip <= 0.0:
		_next_drip = _rng.randf_range(0.6, 2.8)
		var p: Vector3 = DRIP_SPOTS[_rng.randi() % DRIP_SPOTS.size()]
		Sfx.play_3d(&"pipe_tick", to_global(p), -14.0, _rng.randf_range(1.6, 2.2), 0.1)
	_next_far -= delta
	if _next_far <= 0.0:
		_next_far = _rng.randf_range(18.0, 45.0)
		var p: Vector3 = FAR[_rng.randi() % FAR.size()]
		# The echo: the same clang again, quieter, a beat too late.
		Sfx.play_3d(&"far_clang", to_global(p), -8.0, 0.8, 0.05)
		var tw := create_tween()
		tw.tween_interval(_rng.randf_range(0.7, 1.3))
		tw.tween_callback(func(): Sfx.play_3d(&"far_clang", to_global(p), -15.0, 0.78, 0.0))
