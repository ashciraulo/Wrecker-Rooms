extends Node
## Procedurally generated placeholder sounds, so the prototype has feedback with zero assets.
## Swap any of these for a recorded AudioStream later by assigning into `sounds`.

const RATE := 22050

var sounds: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	sounds[&"tick"] = _make(0.02, func(t): return _noise() * exp(-t * 400.0) * 0.6 + sin(TAU * 4200.0 * t) * exp(-t * 300.0) * 0.4)
	sounds[&"creak"] = _make(0.09, func(t): return (sin(TAU * (520.0 + 90.0 * sin(TAU * 60.0 * t)) * t) * 0.35 + _noise() * 0.25) * exp(-t * 30.0))
	sounds[&"pop"] = _make(0.12, func(t): return (sin(TAU * (900.0 - 3000.0 * t) * t) * 0.5 + _noise() * 0.4 * exp(-t * 80.0)) * exp(-t * 35.0))
	sounds[&"clink"] = _make(0.25, func(t): return (sin(TAU * 2800.0 * t) * 0.4 + sin(TAU * 4130.0 * t) * 0.3 + sin(TAU * 6020.0 * t) * 0.15) * exp(-t * 22.0))
	sounds[&"clunk"] = _make(0.35, func(t): return (sin(TAU * (75.0 - 40.0 * t) * t) * 0.8 + _lp_noise(0.15) * 0.5 * exp(-t * 30.0)) * exp(-t * 11.0))
	sounds[&"clang"] = _make(0.6, func(t): return (sin(TAU * 220.0 * t) * 0.35 + sin(TAU * 571.0 * t) * 0.3 + sin(TAU * 1137.0 * t) * 0.2 + _noise() * 0.3 * exp(-t * 90.0)) * exp(-t * 7.0))
	sounds[&"cash"] = _make(0.7, func(t): return _bell(t, 1320.0, 0.0) + _bell(t, 1760.0, 0.09))
	sounds[&"pa_chime"] = _make(1.4, func(t): return _bell(t, 659.0, 0.0, 4.0) + _bell(t, 523.0, 0.45, 4.0))
	sounds[&"crush"] = _make(1.1, func(t): return (_lp_noise(0.08) * 0.7 + sin(TAU * 48.0 * t) * 0.5 + sin(TAU * (300.0 + 200.0 * sin(TAU * 3.0 * t)) * t) * 0.12) * min(1.0, t * 20.0) * exp(-t * 2.5))
	sounds[&"step"] = _make(0.09, func(t): return _lp_noise(0.25) * exp(-t * 45.0) * 0.6)
	sounds[&"deny"] = _make(0.22, func(t): return signf(sin(TAU * 140.0 * t)) * 0.25 * exp(-t * 6.0))
	sounds[&"pickup"] = _make(0.12, func(t): return _lp_noise(0.2) * exp(-t * 30.0) * 0.5 + sin(TAU * 180.0 * t) * exp(-t * 40.0) * 0.4)
	var hum := _make(1.0, func(t): return sin(TAU * 100.0 * t) * 0.25 + sin(TAU * 200.0 * t) * 0.12 + sin(TAU * 300.0 * t) * 0.05 + _noise() * 0.02)
	hum.loop_mode = AudioStreamWAV.LOOP_FORWARD
	hum.loop_end = RATE
	sounds[&"hum"] = hum


func _noise() -> float:
	return _rng.randf_range(-1.0, 1.0)


var _lp := 0.0
func _lp_noise(k: float) -> float:
	_lp += (_noise() - _lp) * k
	return _lp * 2.0


func _bell(t: float, freq: float, start: float, decay: float = 6.0) -> float:
	if t < start:
		return 0.0
	var u := t - start
	return (sin(TAU * freq * u) * 0.3 + sin(TAU * freq * 2.76 * u) * 0.08) * exp(-u * decay)


func _make(seconds: float, gen: Callable) -> AudioStreamWAV:
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var fade := int(0.004 * RATE)
	for i in n:
		var v: float = gen.call(float(i) / RATE)
		if i > n - fade:
			v *= float(n - i) / fade
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s


func _host() -> Node:
	var scene := get_tree().current_scene
	return scene if scene else self


func play_3d(id: StringName, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0, pitch_jitter: float = 0.08) -> void:
	if not sounds.has(id):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = sounds[id]
	p.volume_db = volume_db
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter))
	p.unit_size = 4.0
	p.max_distance = 40.0
	_host().add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


func play_2d(id: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not sounds.has(id):
		return
	var p := AudioStreamPlayer.new()
	p.stream = sounds[id]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	_host().add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
