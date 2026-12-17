class_name HorrorSounds
extends RefCounted
## Sounds the horror needs that aren't in the audio manifest yet, made in code so they work
## with either sound set. Swap for recorded files later by adding manifest entries with the
## same ids: play() prefers Sfx's version when it has one.

const RATE := 22050

static var _cache: Dictionary = {}


## Plays a horror sound in 3D. Returns the player (or null).
static func play(id: StringName, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if Sfx.has_sound(id):
		return Sfx.play_3d(id, pos, volume_db, pitch, 0.05)
	var s := stream(id)
	if s == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.unit_size = 5.0
	p.max_distance = 45.0
	p.bus = &"SFX"
	var host: Node = Sfx.get_tree().current_scene if Sfx.get_tree().current_scene else Sfx
	host.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	return p


static func play_2d(id: StringName, volume_db := 0.0) -> AudioStreamPlayer:
	if Sfx.has_sound(id):
		return Sfx.play_2d(id, volume_db, 1.0, &"SFX")
	var p := AudioStreamPlayer.new()
	p.stream = stream(id)
	p.volume_db = volume_db
	p.bus = &"SFX"
	Sfx.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	return p


## A looping 2D player the caller adds to the tree and owns.
static func play_loop_2d(id: StringName, volume_db := 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream(id)
	p.volume_db = volume_db
	p.bus = &"SFX"
	p.autoplay = true
	return p


static func stream(id: StringName) -> AudioStream:
	if _cache.has(id):
		return _cache[id]
	var data: PackedFloat32Array
	match id:
		&"car_horn": data = _horn()
		&"stinger": data = _stinger()
		&"overtime_bell": data = _bell()
		&"dread_swell": data = _swell()
		&"dial_tone":
			_cache[id] = PhoneSounds.dial()
			return _cache[id]
		&"whistle": data = _whistle()
		&"phone_ring":
			_cache[id] = PhoneSounds.ring()
			return _cache[id]
		_: return null
	var s := _to_wav(data)
	if id == &"dread_swell":
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = data.size()
	_cache[id] = s
	return s


# Two detuned square-ish tones, like a tired old hatchback horn, with a sticky tail.
static func _horn() -> PackedFloat32Array:
	var n := int(RATE * 1.1)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.02, 1.0) * clampf((1.1 - t) / 0.15, 0.0, 1.0)
		var a := tanh(4.0 * sin(TAU * 392.0 * t)) + tanh(4.0 * sin(TAU * 494.0 * t))
		out[i] = a * 0.22 * env
	return out


# A hit for the jumpscare: noise burst, a falling low tone and a screech of detuned partials.
static func _stinger() -> PackedFloat32Array:
	var n := int(RATE * 1.6)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var hit := exp(-t * 7.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.25)
		var low := sin(TAU * (70.0 - 30.0 * t) * t) * exp(-t * 1.6)
		var screech := 0.0
		for k in [1.0, 1.059, 1.414, 1.498]:
			screech += sin(TAU * 880.0 * k * t + sin(t * 37.0 * k) * 2.0)
		screech *= 0.12 * exp(-t * 2.2)
		out[i] = clampf(lp * hit * 0.9 + low * 0.7 + screech, -1.0, 1.0) * 0.8
	return out


# The end-of-shift bell: a cheap electric school-style ring.
static func _bell() -> PackedFloat32Array:
	var n := int(RATE * 1.8)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var gate := 1.0 if fmod(t, 0.05) < 0.03 else 0.35
		var env := minf(t / 0.01, 1.0) * clampf((1.8 - t) / 0.3, 0.0, 1.0)
		var s := sin(TAU * 1180.0 * t) + 0.6 * sin(TAU * 2360.0 * t + 0.5) + 0.3 * sin(TAU * 3170.0 * t)
		out[i] = s * gate * env * 0.25
	return out


# A seamless 4 s loop for rising dread: a low cluster with slow beating and a breathy hiss.
# Every frequency is a whole number of cycles in 4 s, so it loops without a click.
static func _swell() -> PackedFloat32Array:
	var n := RATE * 4
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var s := sin(TAU * 55.0 * t) + 0.8 * sin(TAU * 58.25 * t) + 0.6 * sin(TAU * 82.5 * t)
		s += 0.35 * sin(TAU * 110.5 * t) + 0.25 * sin(TAU * 164.75 * t)
		var throb := 0.75 + 0.25 * sin(TAU * 0.5 * t)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.06)
		out[i] = (s * 0.18 * throb + lp * 0.25)
	return out


# A pea whistle: two long blasts, the pea rattling the tone.
static func _whistle() -> PackedFloat32Array:
	var n := int(RATE * 1.6)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var on := (t < 0.55) or (t > 0.75 and t < 1.5)
		if not on:
			continue
		var trill := 1.0 + 0.04 * sin(TAU * 34.0 * t)
		ph += TAU * 2900.0 * trill / RATE
		var env := minf(fmod(t, 0.75) / 0.02, 1.0)
		out[i] = (sin(ph) + 0.25 * sin(ph * 2.0)) * 0.3 * env
	return out


static func _to_wav(data: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w
