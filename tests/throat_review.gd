extends Node
## Screenshots of the walk through the middle mouth, from the taken-over workshop to the clean one.
## Needs a display:
##   godot --rendering-driver opengl3 --audio-driver Dummy --fixed-fps 60 res://tests/throat_review.tscn -- out=DIR
## The turn is shot on the frame either side, which should be the same picture.
const STOPS := [2., 6., 12., 20., 24., 31., 38., 46.]
var out := "build"
var ws: Workshop


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.trim_prefix("out=")
	GameState.autosave_enabled = false
	Prop.muted = true
	ws = Workshop.new()
	ws.use_save = false
	get_tree().root.add_child(ws)
	GameState.quota_index = 17
	var takeover := ws.get_node("Takeover")
	takeover._advance(-1)
	takeover._check_gate(-1)
	ws.player.set_physics_process(false)
	await get_tree().process_frame
	_stand(Vector3(0, .05, -2.6), 0.)
	await _shot("00_mouth")
	_stand(Vector3(0, .05, -5.6), 0.)
	await _shot("01_threshold")
	for s in STOPS:
		await _go(s, false)
		await _shot("in_%02d" % s)
	await _go(2., true)
	await _shot("look_back")
	await _go(53.9, false)
	await _shot("turn_a")
	var t := Time.get_ticks_usec()
	var throat: Throat = takeover.throat
	ws.player.global_position += -throat.middle.basis.z * .2
	throat.follow(ws.player)
	await get_tree().process_frame
	for n in get_tree().root.get_children():
		if n is Workshop:
			ws = n
	print("new workshop in one frame, %.0f ms" % ((Time.get_ticks_usec() - t) / 1000.))
	ws.player.set_physics_process(false)
	await get_tree().process_frame
	await _shot("turn_b")
	for s in [30., 14., 8., 3.]:
		await _go(s, true)
		await _shot("out_%02d" % s)
	_stand(Vector3(0, .05, -5.4), PI)
	await _shot("out_room")
	# Look back at the mouth before stepping clear of it.
	_stand(Vector3(0, .05, -4.7), 0.)
	await _shot("out_mouth")
	_stand(Vector3(0, .05, 0.), 0.)
	await _wait(2)
	RenderingServer.render_loop_enabled = false
	for k in [.6, 1.9, 3.4, 9.]:
		await get_tree().create_timer(k if k == .6 else 1.3 if k < 8 else 6.).timeout
		await _shot("shut_%.1f" % k)
	get_tree().quit()


func _stand(at: Vector3, yaw: float) -> void:
	ws.player.global_position = at
	ws.player.rotation.y = yaw
	ws.player.camera.rotation.x = 0.


func _go(s: float, back: bool) -> void:
	var throat: Throat = ws.get_node("Takeover").throat
	var i := roundi(s / throat._step)
	_stand(throat._path[i], throat._yaw[i] + (PI if back else 0.))


func _wait(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _shot(id: String) -> void:
	# Only what gets saved is drawn, so it needs --fixed-fps.
	RenderingServer.render_loop_enabled = false
	await _wait(6)
	ws.player._update_camera_feel(0.)
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, id])
	RenderingServer.render_loop_enabled = false
