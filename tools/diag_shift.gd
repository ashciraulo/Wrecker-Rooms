extends Node
## Plays whole shifts at 6x speed with the player standing at a car, and logs every
## scare and how each Overtime sighting ended.
## Run: godot --headless res://tools/diag_shift.tscn

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	Prop.muted = true
	GameState.autosave_enabled = false
	var ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	for i in 3: await get_tree().physics_frame
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.failure_hold = -1.0
	h.radio_rule._schedule.clear()
	var log := []
	h.director.scare_played.connect(func(id):
		log.append("%5.0f %s" % [GameState.shift_length() - GameState.shift_time_left, id])
		if String(id).begins_with("overtime") and h.lurker:
			var lk = h.lurker
			lk.finished.connect(func(how): log.append("      -> %s ended: %s, cues %s" % [id, how, lk.cues_played])))
	Engine.time_scale = 6.0
	for day in [2, 3, 4]:
		GameState.shift_active = false
		GameState.day = day
		GameState.start_shift()
		h.radio_rule._schedule.clear()
		log.append("-- day %d, shift %.0f s" % [day, GameState.shift_length()])
		ws.player.global_position = Vector3(0, 0.05, 0.5)
		ws.player.rotation.y = 0.0
		ws.player.camera.rotation.x = -0.45
		while GameState.shift_time_left > 1.0:
			await get_tree().create_timer(1.0).timeout
			h.radio_rule._schedule.clear()
	for l in log: print(l)
	get_tree().quit()
