class_name BackLotAmbience
extends Node3D
## The Back Lot's soundscape: a thin wind with nothing for it to move, the floodlights
## buzzing in daylight, and now and then something metal far off past the fence.
## Lives under the BackLot node, so positions below are in its space. Silent (paused)
## while the player is in the Workshop.

## Where distant noises come from: out past the fences and the container wall.
const FAR := [Vector3(-34, 1.0, 6), Vector3(36, 1.5, -4), Vector3(-8, 1.0, 34), Vector3(18, 2.0, 30),
	Vector3(-20, 3.0, -30), Vector3(10, 1.0, -36)]
const EVENT_GAP := Vector2(14.0, 38.0)

var wind: AudioStreamPlayer
var _loops: Array[Node] = []
var _next_event := 8.0
var _active := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	wind = Sfx.make_loop_2d(&"amb_wind_doors", -21.0)
	wind.pitch_scale = 0.72
	add_child(wind)
	_loops.append(wind)
	var air := Sfx.make_loop_2d(&"amb_room_tone", -24.0)
	air.pitch_scale = 0.8
	add_child(air)
	_loops.append(air)
	for light in get_tree().get_nodes_in_group(&"area_lights"):
		if light is SpotLight3D and get_parent().is_ancestor_of(light):
			var buzz := Sfx.make_loop_3d(&"amb_fluoro", -18.0, 2.0, 14.0)
			buzz.pitch_scale = _rng.randf_range(0.9, 0.95)
			add_child(buzz)
			buzz.global_position = light.global_position
			_loops.append(buzz)


func set_active(on: bool) -> void:
	_active = on
	set_process(on)
	for p in _loops:
		if p.stream == null:
			continue
		if on and not p.playing:
			p.play(_rng.randf_range(0.0, p.stream.get_length() * 0.9))
		p.stream_paused = not on


func _process(delta: float) -> void:
	_next_event -= delta
	if _next_event <= 0.0:
		_next_event = _rng.randf_range(EVENT_GAP.x, EVENT_GAP.y)
		if not Prop.is_speaking():
			play_distant_event()


## One random noise from somewhere out in the fog. Returns its id.
func play_distant_event() -> StringName:
	var pos := to_global(FAR[_rng.randi() % FAR.size()])
	match _rng.randi() % 5:
		0:
			Sfx.play_3d(&"far_clang", pos, -6.0, 0.8, 0.1)
			return &"far_clang"
		1:
			Sfx.play_3d(&"building_creak", pos, -8.0, 0.7, 0.15)
			return &"building_creak"
		2:
			Sfx.play_3d(&"distant_knock", pos, -10.0, 0.9, 0.1)
			return &"distant_knock"
		3:
			Sfx.play_3d(&"door_rattle", pos, -12.0, 0.8, 0.1)
			return &"door_rattle"
		_:
			Sfx.play_3d(&"crush", pos, -14.0, 0.6, 0.1)
			return &"crush"
