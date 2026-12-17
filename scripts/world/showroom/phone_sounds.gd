class_name PhoneSounds
extends RefCounted
## The Showroom's phone sounds, made in code: a UK-style double ring (400 + 450 Hz, two
## bursts then a pause) that loops, and a dial tone.

const RATE := 22050

static var _ring: AudioStreamWAV
static var _dial: AudioStreamWAV


static func ring() -> AudioStreamWAV:
	if _ring == null:
		var n := int(RATE * 3.0)
		var out := PackedFloat32Array()
		out.resize(n)
		for i in n:
			var t := float(i) / RATE
			var on := (t < 0.4) or (t > 0.6 and t < 1.0)
			if not on:
				continue
			var s := sin(TAU * 400.0 * t) + sin(TAU * 450.0 * t)
			# The bell clapper: a fast tremolo makes it sound like a real ringer.
			var trem := 0.6 + 0.4 * signf(sin(TAU * 25.0 * t))
			out[i] = tanh(s * 1.5) * 0.3 * trem
		_ring = _to_wav(out)
		_ring.loop_mode = AudioStreamWAV.LOOP_FORWARD
		_ring.loop_begin = 0
		_ring.loop_end = n
	return _ring


static func dial() -> AudioStreamWAV:
	if _dial == null:
		var n := int(RATE * 1.5)
		var out := PackedFloat32Array()
		out.resize(n)
		for i in n:
			var t := float(i) / RATE
			var env := minf(t / 0.02, 1.0) * clampf((1.5 - t) / 0.1, 0.0, 1.0)
			out[i] = (sin(TAU * 350.0 * t) + sin(TAU * 440.0 * t)) * 0.18 * env
		_dial = _to_wav(out)
	return _dial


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
