extends Node3D
## Repeatable stress scene. Capture the mixed stereo output with a real listener.
## Run with --audio-driver Dummy tests/mix_probe.tscn -- before (or after).
func _ready() -> void:
	run.call_deferred()


func run() -> void:
	var listener := Camera3D.new()
	add_child(listener)
	listener.make_current()
	for bus in [&"SFX",&"Ambience",&"Voice",&"UI",&"Music",&"Master"]:
		Sfx.set_volume(bus, .8 if bus in [&"Master",&"Music"] else 1.0, false)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 8.0
	AudioServer.add_bus_effect(0,capture)
	await get_tree().create_timer(.25).timeout
	var args := OS.get_cmdline_user_args()
	var tag := args[0].validate_filename() if args.size() else "probe"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	for mode in ["busy","cue","mix"]:
		seed(974)
		Sfx._last_variant.clear()
		var bed := Sfx.make_loop_2d(&"amb_room_tone",-14)
		add_child(bed)
		if mode != "cue":
			bed.play()
		capture.clear_buffer()
		var rate := AudioServer.get_mix_rate()
		for i in 50:
			while capture.get_frames_available() < i * rate / 10.0:
				await get_tree().process_frame
			seed(974+i)
			if i == 15 and mode == "busy":
				Sfx.focus_sighting()
			if i == 15 and mode != "busy":
				ScareSpot.draw_attention(self,Vector3.ZERO,Vector3(7,-1.65,-9.75))
			if mode == "cue":
				continue
			seed(325+i)
			var bolt := Vector3(.2,-.3,-1.4)
			Sfx.play_3d(&"ratchet_click",bolt,-9,1.6,.1)
			if i%3 == 0:
				Sfx.play_3d(&"pop",bolt,-4)
			if i%9 == 0:
				Sfx.play_3d(&"part_detach",bolt,-2)
			for j in 3:
				Sfx.gofer_sound(&"ratchet_click",Vector3(j*3-3,0,-4),-15,1.25)
			if i%8 == 0:
				Sfx.gofer_sound(&"scrap_charge",Vector3(-3,0,-1),-6,1.4,.1)
			if i%5 == 0:
				Sfx.play_3d(&"clang",Vector3(-2,0,-5),-6)
				Sfx.play_2d(&"cash_tick",-16)
		while capture.get_frames_available() < rate * 5:
			await get_tree().process_frame
		var data := capture.get_buffer(capture.get_frames_available())
		print(mode," frames ",data.size()," rate ",AudioServer.get_mix_rate()," dropped ",capture.get_discarded_frames())
		var file := FileAccess.open("res://build/"+tag+"-"+mode+".f32",FileAccess.WRITE)
		file.store_buffer(data.to_byte_array())
		file.close()
		bed.queue_free()
		await get_tree().create_timer(1.6).timeout
	get_tree().quit()
