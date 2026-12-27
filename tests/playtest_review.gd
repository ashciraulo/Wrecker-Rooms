extends Node
## Run graphically with a disposable user data directory.
func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	run.call_deferred()


func press(code: Key):
	for down in [true,false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.pressed = down
		Input.parse_input_event(k)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func run():
	GameState.autosave_enabled = false
	Prop.muted = true
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	ws.get_node("Horror").director.auto_scares = false
	Playtest.watch(ws)
	var j = Playtest.journal
	GameState.start_shift()
	GameState.add_cash(390)
	j.tick(30.)
	GameState.clock_out()
	var bought := GameState.buy(&"dual_spanners")
	assert(bought)
	GameState.start_shift()
	var wheel: Part = ws.cars[0].parts[&"wheel_fl"]
	wheel.detach()
	ws.chute.consume(wheel)
	await get_tree().create_timer(.4).timeout
	await press(KEY_F9)
	assert(Playtest.visible and get_tree().paused and Playtest.frame)
	var left := GameState.shift_time_left
	Playtest.note.text = "Left lift — floating bolt?\nCheck after crushing."
	await RenderingServer.frame_post_draw
	assert(GameState.shift_time_left == left)
	get_viewport().get_texture().get_image().save_png("res://build/field-report.png")
	await press(KEY_F9)
	assert(j.reports == 1 and not get_tree().paused)
	await press(KEY_F9)
	Playtest.include.button_pressed = false
	await press(KEY_F9)
	assert(j.reports == 1 and Playtest.visible)
	Playtest.note.text = "Note only"
	await press(KEY_F9)
	await press(KEY_F9)
	await press(KEY_F9)
	assert(j.reports == 3)
	ws.hud.toggle_pause()
	await press(KEY_F9)
	await press(KEY_ESCAPE)
	assert(j.reports == 3 and get_tree().paused and not Playtest.visible)
	ws.hud.toggle_pause()
	for i in 2:
		var saved := j.archive()
		assert(saved)
	var zip := ZIPReader.new()
	var err := zip.open(j.folder+".zip")
	assert(err == OK)
	assert(zip.get_files().size() == 5 and not zip.file_exists("report-002.png"))
	assert(zip.read_file("earnings.csv").get_string_from_utf8().contains("390,780.00"))
	assert(zip.read_file("events.jsonl").get_string_from_utf8().contains('"cost":240'))
	assert(zip.read_file("events.jsonl").get_string_from_utf8().contains('"event":"deposit"'))
	zip.close()
	ws.queue_free()
	await get_tree().create_timer(1.).timeout
	print("Field report test passed ",j.folder)
	get_tree().quit()
