extends Node

func _ready():
	run.call_deferred()

func shot(label):
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/"+label+".png")

func run():
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.autosave_enabled = false
	seed(43)
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	for id in GameState.FLEET_KEYS:
		GameState.owned[id] = 1
	var a := ws.get_area(&"assembly") as Assembly
	var car := a.head_car()
	ws.player.global_position = car.to_global(Vector3(0,.1,-2.8))
	ws.sync_areas()
	GameState.day = 3
	GameState.start_shift()
	await get_tree().create_timer(.95).timeout
	await shot("line-story")
	var screen := a.finale.screen
	if screen.is_showing:
		screen._close()
		await get_tree().create_timer(1.5).timeout
	ws.player.global_position = Vector3(0,.05,6)
	ws.player.rotation.y = 0
	ws.sync_areas()
	var ot := OvertimeFigure.new()
	ws.add_child(ot)
	ot.appear(Vector3(-1.1,0,2),ws.player.global_position)
	await shot("overtime")
	ot.queue_free()
	if "--cast" in OS.get_cmdline_user_args():
		ws.queue_free()
		await get_tree().create_timer(2.5).timeout
		get_tree().quit()
		return
	ws.player.global_position = a.to_global(a.arrive_pos)
	ws.sync_areas()
	a.finale.employee_of_the_month()
	var left := GameState.shift_time_left
	for i in 4:
		await get_tree().create_timer(.95).timeout
		advance()
	await get_tree().create_timer(11.4).timeout
	await shot("end-card")
	print("Frozen ",left == GameState.shift_time_left,"  credits started ",screen._scroll)
	await get_tree().create_timer(6.0).timeout
	advance()
	await get_tree().process_frame
	print("Awaiting return ",screen._waiting)
	advance()
	await get_tree().create_timer(1.6).timeout
	print("Control restored ",ws.player.input_enabled and not get_tree().paused)
	ws.queue_free()
	await get_tree().create_timer(.7).timeout
	get_tree().quit()


func advance():
	var key := InputEventKey.new()
	key.keycode = KEY_E
	key.physical_keycode = KEY_E
	key.pressed = true
	get_viewport().push_input(key)
	key.pressed = false
	get_viewport().push_input(key)
