class_name GrinderSound
extends RefCounted
## The angle grinder's whine, made in code: a high motor tone with a scratchy band of noise
## that wavers as the disc bites. Loops.

static var _stream: AudioStreamWAV


static func stream() -> AudioStreamWAV:
	if _stream:
		return _stream
	var rate := 22050
	var n := int(rate * 1.0)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		# Exactly 7 wobbles a loop, so the loop point is seamless.
		var bite := 0.5 + 0.5 * sin(TAU * 7.0 * t)
		var f := 2600.0 - 300.0 * bite
		phase += TAU * f / rate
		var noise := rng.randf_range(-1.0, 1.0)
		lp += (noise - lp) * 0.35
		var s := sin(phase) * 0.22 + sin(phase * 0.5) * 0.12 + (noise - lp) * (0.25 + 0.3 * bite)
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 20000.0))
	_stream = AudioStreamWAV.new()
	_stream.format = AudioStreamWAV.FORMAT_16_BITS
	_stream.mix_rate = rate
	_stream.data = data
	_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_stream.loop_end = n
	return _stream
