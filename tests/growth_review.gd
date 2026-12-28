extends Node
## Screenshots of the takeover from fixed spots. Needs a display:
##   godot --rendering-driver opengl3 --audio-driver Dummy --fixed-fps 60 res://tests/growth_review.tscn -- out=DIR stages=0,3,8 views=front,left
const VIEWS := {
	"front": [Vector3(0, 1.68, 5), Vector3(0, 1.7, -8)], "back": [Vector3(0, 1.68, -.4), Vector3(0, 1.8, 8)],
	"left": [Vector3(1.5, 1.68, 0), Vector3(-10, 2.4, -1.5)], "right": [Vector3(-1.5, 1.68, .5), Vector3(10, 2.4, -1)],
	"rib": [Vector3(-5.6, 1.6, .2), Vector3(-9.6, 3.2, -2.2)], "roof": [Vector3(-2.5, 1.6, 2.5), Vector3(-6.5, 4.9, -2.5)],
	"chute": [Vector3(-6.2, 1.68, 4.3), Vector3(-6.5, 1.7, 8)], "mouth": [Vector3(-1, 1.68, -4.6), Vector3(-4.2, 2.3, -8)],
	"centre": [Vector3(0, 1.68, -3.6), Vector3(0, 2.2, -8)], "sac": [Vector3(-5, 1.6, 3.4), Vector3(-8, 3.2, 5.2)],
	"floor": [Vector3(4.5, 1.68, 6), Vector3(0, 0, 0)], "car": [Vector3(-3.2, 1.6, .9), Vector3(-6, .7, -2.9)],
	"radio": [Vector3(7.7, 1.6, 2.1), Vector3(9.6, 1.1, 1.75)], "bench": [Vector3(5.6, 1.68, 2.6), Vector3(9.6, 1.2, 2.5)],
	"board": [Vector3(.6, 1.68, 4.4), Vector3(.2, 1.7, 8)], "shop": [Vector3(6.1, 1.68, 5.2), Vector3(6.5, 1.1, 7.6)],
	"clock": [Vector3(1.7, 1.6, 6.5), Vector3(1.85, 1.45, 8)],
	"carside": [Vector3(-3.3, 1.5, -3), Vector3(-6, .7, -3)], "bonnet": [Vector3(-6, 1.8, -7), Vector3(-6, .6, -3)],
}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"out": "build", "stages": "0,2,4,6,8", "views": "front", "size": "", "models": "", "open": ""}
	for a in OS.get_cmdline_user_args():
		args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	GameState.autosave_enabled = false
	Prop.muted = true
	# Nothing here depends on drawn frames, so only draw what gets saved.
	RenderingServer.render_loop_enabled = false
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	ws.hud.hide()
	ws.player.tool_view.hide()
	ws.get_node("Horror").director.auto_scares = false
	var cam := Camera3D.new()
	cam.fov = 75
	ws.add_child(cam)
	cam.make_current()
	for s in args.stages.split(","):
		var stage := int(s)
		GameState.quota_index = mini(stage * 2, 16)
		GameState.quotas_changed.emit()
		for j in 3:
			ws.cars[j].free()
			ws.spawn_car(j, [], Workshop.CAR_COLORS[j], false)
		var takeover := ws.get_node("Takeover")
		takeover._advance(-1)
		if args.open != "":
			GameState.quota_index = 17
			takeover._check_gate(-1)
		for v in args.views.split(","):
			cam.position = VIEWS[v][0]
			cam.look_at(VIEWS[v][1])
			await get_tree().process_frame
			RenderingServer.render_loop_enabled = true
			for i in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/s%d_%s.png" % [args.out, stage, v])
			RenderingServer.render_loop_enabled = false
	get_tree().quit()
