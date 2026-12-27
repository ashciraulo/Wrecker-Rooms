class_name WorkshopAmbience
extends Node3D
## The Workshop's soundscape: room tone, a buzz at every fluorescent fixture, wind on the
## locked roller doors, the radio, the growths, distant noises from outside the room, and a tension
## drone that stays silent until Sfx.tension rises.
##
## Add it as a child of the Workshop after the room is built; it finds the ceiling lights
## itself, so moving fixtures moves their buzz too.

const DOORS := [Vector3(-6, 1.6, -7.9), Vector3(0, 1.6, -7.9), Vector3(6, 1.6, -7.9)]
const RADIO_POS := Vector3(9.5, 1.1, 1.6)
## Where distant noises come from: just outside each wall and up in the roof.
const OUTSIDE := [Vector3(-12, 1.5, -2), Vector3(12, 1.5, -4), Vector3(0, 1.5, -10.5),
	Vector3(-6, 2.0, 10.5), Vector3(6, 1.0, 10.5), Vector3(-11, 0.5, 6)]
const ROOF := [Vector3(-5, 5.3, -2), Vector3(4, 5.3, 3), Vector3(0, 5.3, -6), Vector3(7, 5.3, -1)]
## Seconds between distant noises.
const EVENT_GAP := Vector2(16.0, 42.0)

var radio: WorkshopRadio
var growths: GrowthSounds
var drone: AudioStreamPlayer
var room_tone: AudioStreamPlayer
var _next_event := 10.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	room_tone = Sfx.make_loop_2d(&"amb_room_tone", -14.0)
	add_child(room_tone)
	_start(room_tone)

	for light in _ceiling_lights():
		var buzz := Sfx.make_loop_3d(&"amb_fluoro", -24.0, 1.2, 10.0)
		buzz.pitch_scale = _rng.randf_range(0.995, 1.005)
		add_child(buzz)
		buzz.global_position = light.global_position + Vector3.UP * 0.3
		_start(buzz)

	for door in DOORS:
		var wind := Sfx.make_loop_3d(&"amb_wind_doors", -15.0, 3.0, 22.0)
		wind.pitch_scale = _rng.randf_range(0.92, 1.05)
		add_child(wind)
		wind.global_position = door
		_start(wind)

	radio = WorkshopRadio.new()
	radio.name = "Radio"
	add_child(radio)
	radio.global_position = RADIO_POS

	growths = GrowthSounds.new(radio)
	add_child(growths)

	drone = Sfx.make_loop_2d(&"amb_tension_drone", -80.0)
	add_child(drone)


func _process(delta: float) -> void:
	# The drone fades in with tension and stops entirely at zero, so it costs nothing early on.
	var target := linear_to_db(clampf(Sfx.tension, 0.0, 1.0) * 0.7) if Sfx.tension > 0.01 else -80.0
	if drone.stream:
		drone.volume_db = move_toward(drone.volume_db, target, delta * 12.0)
		if drone.volume_db > -60.0 and not drone.playing:
			drone.play()
		elif drone.volume_db <= -79.0 and drone.playing:
			drone.stop()

	_next_event -= delta
	if _next_event <= 0.0:
		_next_event = _rng.randf_range(EVENT_GAP.x, EVENT_GAP.y)
		# Prop never talks over a noise, and a noise never talks over Prop.
		if not Prop.is_speaking():
			play_distant_event()


## One random noise from outside the room. Returns its id.
func play_distant_event() -> StringName:
	var pick := _rng.randi() % 6
	match pick:
		0:
			Sfx.play_3d(&"distant_knock", OUTSIDE.pick_random(), -8.0, 1.0, 0.1)
			return &"distant_knock"
		1:
			Sfx.play_3d(&"door_rattle", DOORS.pick_random(), -10.0, 1.0, 0.1)
			return &"door_rattle"
		2, 3:
			Sfx.play_3d(&"building_creak", ROOF.pick_random(), -12.0, 1.0, 0.15)
			return &"building_creak"
		4:
			Sfx.play_3d(&"pipe_tick", ROOF.pick_random(), -14.0, 1.0, 0.1)
			return &"pipe_tick"
		_:
			Sfx.play_3d(&"far_clang", OUTSIDE.pick_random(), -6.0, 1.0, 0.1)
			return &"far_clang"


func _ceiling_lights() -> Array[Node3D]:
	var out: Array[Node3D] = []
	var parent := get_parent()
	if parent == null:
		return out
	for c in parent.get_children():
		if c is OmniLight3D and c.position.y > 3.5:
			out.append(c)
	return out


func _start(p: Node) -> void:
	if p.stream == null:
		return
	p.play(_rng.randf_range(0.0, p.stream.get_length() * 0.9))
