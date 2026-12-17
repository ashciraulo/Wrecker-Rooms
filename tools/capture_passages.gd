extends Node
## Renders the hallways between the Workshop and the areas to PNG, for review. Needs a
## display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_passages.tscn -- out=/tmp/passages [id=wash_bay]
## For each hallway: the Workshop door open, down the leg, both sides of the seam (they
## should look the same), and the area door from inside the area.

var out_dir := "/tmp/passages"
var only := ""
var ws: Workshop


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


## Stands the player at a point in a frame's space, looking along local `look`.
func _view(xf: Transform3D, local: Vector3, look: Vector3, pitch := 0.0) -> void:
	var p: Player = ws.player
	var d := xf.basis * look
	p.global_position = xf * local + Vector3(0, 0.05, 0)
	p.rotation.y = atan2(-d.x, -d.z)
	p.camera.rotation.x = deg_to_rad(pitch)
	p.velocity = Vector3.ZERO
	ws.sync_areas()


func _shot(shot_name: String) -> void:
	await _frames(12)
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out_dir, shot_name])
	print("saved ", shot_name)


func _run() -> void:
	ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	ws.hud.visible = false
	var wh: WorkshopHorror = ws.get_node("Horror")
	wh.director.auto_scares = false
	ws.back_lot.open_shelf(false)
	# The whole room from the middle, every door open.
	for id in ws.passages:
		var p: Passage = ws.passages[id]
		GameState.owned[p.key_id] = 1
		p.near_door.open(p.near_xf * Vector3(0, 0, 2), false)
		p.far_door.open(p.far_xf * Vector3(0, 0, 2), false)
	for id in ws.passages:
		if only != "" and String(id) != only:
			continue
		var p: Passage = ws.passages[id]
		var t := p.turn
		_view(p.near_xf, Vector3(0, 0, 4.0), Vector3(0, 0, -1))
		await _shot("%s_1_workshop_door" % id)
		_view(p.near_xf, Vector3(0, 0, -0.5), Vector3(0, 0, -1))
		await _shot("%s_2_leg" % id)
		_view(p.near_xf, Vector3(t * 0.2, 0, -p.near_leg), Vector3(t, 0, 0))
		await _shot("%s_3_before_seam" % id)
		# Same view from the far copy: just short of the seam, looking the same way.
		var s := p.seam_frame(false)
		_view(s, Vector3(0, 0, -(Passage.RUN - 0.2)), Vector3(0, 0, 1))
		await _shot("%s_4_after_seam_far_copy" % id)
		_view(p.far_xf, Vector3(0, 0, -p.far_leg + 0.5), Vector3(0, 0, 1))
		await _shot("%s_5_to_area_door" % id)
		_view(p.far_xf, Vector3(0, 0, 4.0), Vector3(0, 0, -1))
		await _shot("%s_6_area_side" % id)
	get_tree().quit()
