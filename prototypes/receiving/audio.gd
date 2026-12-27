extends Node

var cues := {}

func _ready():
	var rng := RandomNumberGenerator.new()
	rng.seed = 74
	var specs := {"contact":[221,.17,.23],"pop":[480,.105,.36],"ping":[2050,.27,.14],"tick":[1030,.045,.46],"thump":[83,.49,.18],"release":[1180,.29,.33],"tyre":[77,.28,.11],
			"clank":[325,.4,.48],"cash":[1530,.28,.01],"door":[59,1.6,.38],
			"pa":[615,.38,.02],"step":[85,.15,.52],"pickup":[395,.12,.08]}
	for cue in specs:
		var spec = specs[cue]
		var samples := PackedFloat32Array()
		var phase := 0.0
		for i in int(22050*spec[1]):
			var t := i/22050.0
			var p: float = t/spec[1]
			var pitch = spec[0]
			if cue == "pa" or cue == "cash":
				pitch *= 1.34 if p>.47 else 1.0
			if cue in ["step","tyre","pop","thump"]:
				pitch *= 1.6-p
			if cue=="contact":
				pitch *= 1.0+p*.8+.07*sin(t*210)
			phase += TAU*pitch/22050
			var wave = .47*sin(phase)+.18*sin(phase*2.52)+rng.randf_range(-1,1)*spec[2]
			var env = sin(PI*p)*(.5+.2*sin(90*t)) if cue=="door" else exp(-5*p)
			samples.append(wave*env*min(1,t*350))
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = 22050
		var bytes := PackedByteArray()
		bytes.resize(samples.size()*2)
		for j in samples.size():
			bytes.encode_s16(j*2,int(clampf(samples[j],-1,1)*31000))
		stream.data = bytes
		cues[cue] = stream

func play(cue,volume=-9):
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.volume_db = volume
	player.stream = cues[cue]
	player.finished.connect(player.queue_free)
	player.play()

func spatial(cue,where,volume=-10,pitch=1.0):
	var player := AudioStreamPlayer3D.new()
	add_child(player)
	player.global_position = where
	player.unit_size = 2.2
	player.volume_db = volume
	player.pitch_scale = pitch*randf_range(.95,1.05)
	player.stream = cues[cue]
	player.finished.connect(player.queue_free)
	player.play()
