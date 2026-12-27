extends Node
## Records the workshop at each takeover stage, first with the radio on and then with it off, so
## GrowthSounds' two loudness tables can be checked against the music. Runs in real time:
##   godot --headless --audio-driver Dummy res://tests/growth_mix.tscn -- only=all
## only=all is the mix (walking a lap of the floor), growths, music and room are one layer each,
## and steps is the footsteps. Writes build/growth-mix-<only>.f32 (stereo). tools/audio/check_growth_mix.py
## reads them and prints the levels.
const SECONDS := 4.0
const LAP := [Vector3(-3, 0, 5), Vector3(-3, 0, 0.6), Vector3(3, 0, 0.6), Vector3(3, 0, 5)]
const MUTED := {"all": [], "growths": [&"Music", &"SFX"], "music": [&"Ambience", &"SFX"],
	"room": [&"Music", &"SFX"], "steps": [&"Music", &"Ambience"]}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var only := "all"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.trim_prefix("only=")
	GameState.autosave_enabled = false
	Prop.muted = true
	seed(5)
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	ws.player.set_physics_process(false)
	ws.get_node("Horror").director.auto_scares = false
	var ambience: WorkshopAmbience = ws.get_node("Ambience")
	var growths := ambience.growths
	ambience._next_event = INF
	for bus in [&"Master", &"SFX", &"Ambience", &"Music"]:
		Sfx.set_volume(bus, 0.8 if bus in [&"Master", &"Music"] else 1.0, false)
	for bus in MUTED[only]:
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), _silence())
	if only == "growths":
		for p in ambience.get_children():
			if p != growths and "volume_db" in p:
				p.stop()
	elif only == "room":
		AudioServer.add_bus_effect(AudioServer.get_bus_index(&"Growths"), _silence())
	var capture := AudioEffectCapture.new()
	capture.buffer_length = SECONDS + 1.0
	AudioServer.add_bus_effect(0, capture)
	var file := FileAccess.open("res://build/growth-mix-%s.f32" % only, FileAccess.WRITE)
	for stage in 9:
		GameState.quota_index = mini(stage * 2, 16)
		ws.get_node("Takeover")._advance(-1)
		for on in [true, false]:
			if on:
				ambience.radio.power_on()
			else:
				ambience.radio.power_off()
			while growths.map == null or not growths.map.is_ready():
				await get_tree().process_frame
			growths.level = stage
			growths.cover = 1.0 if on else 0.0
			await get_tree().create_timer(0.6).timeout
			capture.clear_buffer()
			var rate := AudioServer.get_mix_rate()
			var walked := 0
			while capture.get_frames_available() < rate * SECONDS:
				if only in ["all", "steps"] and capture.get_frames_available() > walked * 0.5 * rate:
					var t := fposmod((walked + (0 if on else 8)) / 4.0, 4.0)
					var at: Vector3 = LAP[int(t)].lerp(LAP[(int(t) + 1) % 4], fmod(t, 1.0))
					ws.player.global_position = at
					Sfx.footstep(at, -14.0, 1.0, 0.15)
					walked += 1
				await get_tree().process_frame
			file.store_buffer(capture.get_buffer(int(rate * SECONDS)).to_byte_array())
	print("recorded ", only, " at ", AudioServer.get_mix_rate(), " Hz")
	file.close()
	get_tree().quit()


func _silence() -> AudioEffectAmplify:
	var fx := AudioEffectAmplify.new()
	fx.volume_db = -80.0
	return fx
