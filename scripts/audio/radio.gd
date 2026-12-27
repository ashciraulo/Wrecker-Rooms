class_name WorkshopRadio
extends Node3D
## The bench radio. Prop's station plays hold music all day, with a little static between
## tracks and the odd skip. The music carries to every corner of the workshop at one level,
## because covering the sound of the growths (GrowthSounds) is what it is for. `warp` (0..1) slows and detunes it for later scares.

const TRACKS: Array[StringName] = [&"hold_music_1", &"hold_music_2", &"hold_music_3"]
const VOLUME_DB := -9.0
## The music's level, the same wherever the player stands.
const MUSIC_DB := -8.0
## Seconds of static between tracks: long enough to hear what the music was hiding.
const TRACK_GAP := Vector2(3.0, 6.0)
## Average seconds between random skips while a track plays.
const SKIP_EVERY := 240.0

## 0 = normal, 1 = slowed down and drifting out of tune.
var warp := 0.0
var music: AudioStreamPlayer3D
var static_noise: AudioStreamPlayer3D
var _order: Array[StringName] = []
var _skip_dip := 0.0
var _rng := RandomNumberGenerator.new()
var current_track: StringName
## False while the radio is dead (the Workshop's rule: keep it on).
var is_on := true
## 1 = heard as normal, 0 = left behind. The tunnel behind the mouth turns it down.
var presence := 1.0


func _ready() -> void:
	_rng.randomize()
	music = AudioStreamPlayer3D.new()
	music.bus = &"Music"
	music.volume_db = -60.0  # until _process knows where the player is
	music.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	music.max_distance = 0.0
	music.attenuation_filter_cutoff_hz = 20500.0
	# Still a little to the side the radio is on.
	music.panning_strength = 0.35
	add_child(music)
	music.finished.connect(_between_tracks)
	static_noise = Sfx.make_loop_3d(&"amb_radio_static", VOLUME_DB - 6.0, 2.0, 18.0, &"Music")
	add_child(static_noise)
	_next_track(true)


func _process(delta: float) -> void:
	music.volume_db = MUSIC_DB + linear_to_db(maxf(presence, 0.001))
	static_noise.volume_db = VOLUME_DB - 6.0 + linear_to_db(maxf(presence, 0.001))
	if not is_on:
		return
	if music.playing and _rng.randf() < delta / SKIP_EVERY:
		skip()
	_skip_dip = move_toward(_skip_dip, 0.0, delta * 2.0)
	var wobble := sin(Time.get_ticks_msec() * 0.0011) * 0.02 * warp
	music.pitch_scale = maxf(1.0 - 0.18 * warp + wobble - 0.25 * _skip_dip, 0.3)


## True while a song is playing, which is when the growths are hard to hear.
func is_covering() -> bool:
	return is_on and music.playing


## A quick dropout: a burst of static and the tape-like pitch sag. Ambient scare, tier 1.
func skip() -> void:
	_skip_dip = 1.0
	Sfx.play_3d(&"radio_skip", global_position, VOLUME_DB - 2.0, 1.0, 0.1, &"Music")


## Cuts out: a last burst of static, then nothing.
func power_off() -> void:
	if not is_on:
		return
	is_on = false
	Sfx.play_3d(&"radio_skip", global_position, VOLUME_DB + 2.0, 0.7, 0.0, &"Music")
	music.stop()
	static_noise.stop()


## Back on, mid-song, as if it never stopped.
func power_on() -> void:
	if is_on:
		return
	is_on = true
	Sfx.play_3d(&"radio_skip", global_position, VOLUME_DB, 1.2, 0.0, &"Music")
	_next_track(true)


func _next_track(start_midway := false) -> void:
	if not is_on:
		return
	if _order.is_empty():
		_order = TRACKS.duplicate()
		_order.shuffle()
		if _order[0] == current_track and _order.size() > 1:
			_order.reverse()
	current_track = _order.pop_front()
	music.stream = Sfx.stream(current_track)
	if music.stream == null:
		return
	static_noise.stop()
	music.play(_rng.randf_range(0.0, music.stream.get_length() * 0.6) if start_midway else 0.0)


func _between_tracks() -> void:
	if not is_on:
		return
	if static_noise.stream:
		static_noise.play(_rng.randf_range(0.0, 3.0))
	get_tree().create_timer(_rng.randf_range(TRACK_GAP.x, TRACK_GAP.y)).timeout.connect(_next_track)
