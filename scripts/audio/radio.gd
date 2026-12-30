class_name WorkshopRadio
extends Node3D
## The bench radio. Prop's station plays hold music all day, with a little static between
## tracks and the odd skip. The music carries to every corner of the workshop at one level,
## because covering the sound of the growths (GrowthSounds) is what it is for.
##
## The songs turn with the takeover. tools/audio/age_music.py made four older versions of each
## one: worn, then in the minor with something humming along, then sticking and doubled, and at
## last mostly the humming. Between those, `warp` (0..1) drags the pitch down a little further.

const TRACKS: Array[StringName] = [&"hold_music_1", &"hold_music_2", &"hold_music_3"]
const VOLUME_DB := -9.0
## The music's level, the same wherever the player stands.
const MUSIC_DB := -8.0
## Seconds of static between tracks: long enough to hear what the music was hiding.
const TRACK_GAP := Vector2(3.0, 6.0)
## Average seconds between random skips while a track plays.
const SKIP_EVERY := 240.0
## The same at the last stage, when the station can hardly hold on.
const SKIP_EVERY_LATE := 80.0
## For takeover stages 0 to 8: which version of the songs plays (0 is the original), and `warp`.
const AGE := [0, 0, 1, 1, 2, 2, 3, 3, 4]
const DRAG := [0.0, 0.08, 0.0, 0.2, 0.0, 0.2, 0.0, 0.2, 0.0]

## 0 = normal, 1 = slowed down and drifting out of tune.
var warp := 0.0
## The takeover stage being played. GrowthSounds passes it on through set_stage().
var stage := 0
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
	if music.playing and _rng.randf() < delta / lerpf(SKIP_EVERY, SKIP_EVERY_LATE, stage / 8.0):
		skip()
	_skip_dip = move_toward(_skip_dip, 0.0, delta * 2.0)
	var wobble := sin(Time.get_ticks_msec() * 0.0011) * 0.02 * warp
	music.pitch_scale = maxf(1.0 - 0.18 * warp + wobble - 0.25 * _skip_dip, 0.3)


## Moves the station on to a takeover stage. `live` is a stage arriving in play: the song drops
## out for a moment and comes back as the next version of itself, from the same bar.
func set_stage(value: int, live := false) -> void:
	value = clampi(value, 0, 8)
	if value == stage:
		return
	var turns: bool = AGE[value] != AGE[stage]
	stage = value
	warp = DRAG[stage]
	if live and is_on:
		skip()
	if turns and music.playing:
		var through := music.get_playback_position() / music.stream.get_length()
		music.stream = _version(current_track)
		music.play(through * music.stream.get_length())


## A song as it sounds at this stage.
func _version(track: StringName) -> AudioStream:
	var age: int = AGE[stage]
	return Sfx.stream(track if age == 0 else StringName("%s_age%d" % [track, age]))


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
	music.stream = _version(current_track)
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
