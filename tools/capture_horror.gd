extends Node
## Renders the horror beats to PNG for review. Needs a display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_horror.tscn -- out=/tmp/horror

var out_dir := "/tmp/horror"
var ws
var h: WorkshopHorror


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Prop.muted = true
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _view(pos: Vector3, yaw: float, pitch: float) -> void:
	var p: Player = ws.player
	p.global_position = pos
	p.rotation.y = deg_to_rad(yaw)
	p.camera.rotation.x = deg_to_rad(pitch)
	p.velocity = Vector3.ZERO


func _shot(name: String) -> void:
	await _frames(10)
	get_viewport().get_texture().get_image().save_png("%s/horror_%s.png" % [out_dir, name])
	print("saved ", name)


func _run() -> void:
	ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	ws.hud.visible = false
	h = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	GameState.day = 3
	GameState.start_shift()

	# The house rule above the radio.
	_view(Vector3(8.2, 0.05, 1.6), -90.0, -8.0)
	await _shot("radio_sign")

	# Someone at a high window.
	_view(Vector3(2.0, 0.05, 1.0), 0.0, 8.0)
	await _frames(3)
	h.director.play(&"window_glimpse")
	await _shot("window_glimpse")
	var g = ws.get_node_or_null("Glimpse")
	if g:
		g.queue_free()

	# Overtime: lights going out, the clock's emergency light.
	GameState.shift_time_left = 0.01
	await _frames(3)
	h.overtime.advance_to(OvertimeThreat.CALL_DELAY + 0.1)
	await get_tree().create_timer(OvertimeThreat.BLACKOUT_TIME * 0.5).timeout
	_view(Vector3(0, 0.05, 2.0), 0.0, -4.0)
	await _shot("overtime_half_dark")
	await get_tree().create_timer(OvertimeThreat.BLACKOUT_TIME * 0.5 + 0.5).timeout
	_view(Vector3(1.8, 0.05, 5.0), 180.0, 4.0)
	await _shot("overtime_clock")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig: OvertimeFigure = h.overtime.figure
	fig.hunting = false
	fig.appear(Vector3(1.0, 0, -3.5), Vector3(1.5, 0, 4))
	_view(Vector3(1.5, 0.05, 4.0), 0.0, 4.0)
	await _shot("overtime_arrives")
	fig.appear(Vector3(1.4, 0, 1.6), Vector3(1.5, 0, 4))
	await _shot("overtime_close")
	fig.hunting = true
	fig.global_position = ws.player.global_position + Vector3(0, 0, -1.0)
	await get_tree().create_timer(0.25).timeout
	await _shot("jumpscare")
	await get_tree().create_timer(4.0).timeout
	await _shot("failure_screen")
	get_tree().quit()
