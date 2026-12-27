extends Node
## Record the real Pipeworks warning approaching, turning away, retreating and returning.
func _ready() -> void:
	run.call_deferred()


func run() -> void:
	GameState.autosave_enabled = false
	Prop.muted = true
	seed(342)
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	var room := ws.get_area(&"pipeworks") as Pipeworks
	var rule := (ws.get_node("PipeworksHorror") as PipeworksHorror).rule
	var player := ws.player
	player.global_position = room.to_global(Vector3(Pipeworks.ENTRY_X,.1,Pipeworks.OUTER - 1.5))
	ws.sync_areas()
	ws.get_node("Horror").director.auto_scares = false
	GameState.start_shift()
	await get_tree().create_timer(.8).timeout
	var chosen: PipeValve
	for v in room.valves:
		if v.position.distance_to(Vector3(-5.22,1.3,0)) < .1:
			chosen = v
	assert(chosen)
	player.set_physics_process(false)
	player.rotation.y = 0
	player.camera.rotation.x = 0
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 22
	AudioServer.add_bus_effect(0,capture)
	var rate := AudioServer.get_mix_rate()
	for i in 171:
		while capture.get_frames_available() < rate*i/10.0:
			await get_tree().process_frame
		var seconds := i/10.0
		var z := 21.0 - 3.2 * minf(seconds,6) + 3.2 * clampf(seconds-7,0,4) - 3.2 * clampf(seconds-12,0,4.5)
		player.global_position = room.to_global(Vector3(-7,.04,z))
		player.rotation.y = PI * (smoothstep(6,7,seconds)-smoothstep(11,12,seconds))
		if i == 4:
			rule.start_knock(chosen)
		if i%10 == 0 and rule.active:
			print(seconds,"s  route ",rule._distance,"m  gain ",rule._strikes[-1].volume_db if not rule._strikes.is_empty() and is_instance_valid(rule._strikes[-1]) else -100)
	var data := capture.get_buffer(capture.get_frames_available())
	print(data.size()," frames at ",rate," dropped ",capture.get_discarded_frames()," active ",rule.active)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	var file := FileAccess.open("res://build/valve.f32",FileAccess.WRITE)
	file.store_buffer(data.to_byte_array())
	file.close()
	ws.queue_free()
	await get_tree().create_timer(1.6).timeout
	get_tree().quit()
