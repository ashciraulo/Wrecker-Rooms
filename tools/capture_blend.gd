extends Node
## Renders a strip of views walking down each hallway (Workshop door -> area door), to check
## the sky/fog/grade blend by eye. Needs a display:
##   xvfb-run godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_blend.tscn -- out=/tmp/blend [id=back_lot]

var out_dir := "/tmp/blend"
var only := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			out_dir = arg.substr(4)
		elif arg.begins_with("id="):
			only = arg.substr(3)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Prop.muted = true
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	ws.hud.visible = false
	(ws.get_node("Horror") as WorkshopHorror).director.auto_scares = false
	for id in ws.passages:
		if only != "" and String(id) != only:
			continue
		var p: Passage = ws.passages[id]
		GameState.owned[p.key_id] = 1
		if id == &"back_lot":
			ws.back_lot.open_shelf(false)
		p.near_door.open(p.near_xf * Vector3(0, 0, 2), false)
		p.far_door.open(p.far_xf * Vector3(0, 0, 2), false)
		# Stops along the walk: in the Workshop, down the near leg, both sides of the seam,
		# the far leg, through the door into the area. Each looks the way you'd walk.
		var t := p.turn
		var stops := [
			[p.near_xf, Vector3(0, 0, 2.0), Vector3(0, 0, -1)],
			[p.near_xf, Vector3(0, 0, -p.near_leg + 0.3), Vector3(t, 0, 0)],
			[p.seam_frame(true), Vector3(0, 0, 1.5), Vector3(0, 0, -1)],
			[p.seam_frame(false), Vector3(0, 0, -1.5), Vector3(0, 0, 1)],
			[p.far_xf, Vector3(t * 1.0, 0, -p.far_leg), Vector3(-t, 0, 0)],
			[p.far_xf, Vector3(0, 0, -1.0), Vector3(0, 0, 1)],
			[p.far_xf, Vector3(0, 0, 3.0), Vector3(0, 0, 1)],
		]
		for i in stops.size():
			var xf: Transform3D = stops[i][0]
			var d: Vector3 = xf.basis * stops[i][2]
			ws.player.global_position = xf * stops[i][1] + Vector3(0, 0.05, 0)
			ws.player.rotation.y = atan2(-d.x, -d.z)
			ws.player.velocity = Vector3.ZERO
			await _frames(8)
			get_viewport().get_texture().get_image().save_png("%s/%s_%d.png" % [out_dir, id, i])
		print("saved ", id, " t-values ok")
	get_tree().quit()
