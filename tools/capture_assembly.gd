extends Node
## Renders the Assembly to PNG for review. Needs a display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_assembly.tscn -- out=/tmp/assembly

var out_dir := "/tmp/assembly"
var ws
var a: Assembly


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			out_dir = arg.substr(4)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Prop.muted = true
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _view(local: Vector3, yaw: float, pitch: float) -> void:
	var p: Player = ws.player
	p.global_position = a.to_global(local)
	p.rotation.y = deg_to_rad(yaw)
	p.camera.rotation.x = deg_to_rad(pitch)
	p.velocity = Vector3.ZERO
	ws.sync_areas()


func _shot(shot_name: String) -> void:
	await _frames(12)
	get_viewport().get_texture().get_image().save_png("%s/assembly_%s.png" % [out_dir, shot_name])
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
	a = ws.get_area(&"assembly")
	GameState.owned[&"assembly_key"] = 1
	GameState.owned[&"line_arm"] = 2
	GameState.owned[&"line_gofer"] = 2
	a.sync_arms()
	ws.sync_gofers()
	await _frames(10)
	# Arriving through the door, looking down the line.
	_view(a.arrive_pos, -60.0, -4.0)
	await _shot("arrival")
	# Standing at the island, looking across at the line and the gauge.
	_view(Vector3(-3, 0.15, 6.0), 20.0, 4.0)
	await _shot("island_view")
	# The island itself: Chute, board, clock, catalogue, rule sign.
	_view(Vector3(-1.5, 0.15, 4.5), 180.0, 2.0)
	await _shot("island")
	# Down the line from the entry towards the crusher.
	_view(Vector3(-24, 0.05, 3.0), -100.0, -6.0)
	await _shot("down_the_line")
	# The head station, the SEND lever and the crusher.
	_view(Vector3(12, 0.05, 6.0), -30.0, -4.0)
	await _shot("head_and_crusher")
	# Close up of a car's name tag and lanyard through the windscreen.
	var c: Car = a.cars[1]
	var b: Dictionary = c.def.body
	_view(Vector3(c.position.x + float(b.cabin_front) + 1.0, 0.05, -0.38), -90.0, -18.0)
	await _shot("name_tag")
	# The Workshop's door to the Assembly hallway (back wall).
	ws.player.global_position = Vector3(3.2, 0.05, -4.5)
	ws.player.rotation.y = 0.0
	ws.player.camera.rotation.x = 0.0
	ws.sync_areas()
	await _shot("workshop_door")
	# A rush order: lamps and gauge.
	var h: AssemblyHorror = ws.get_node("AssemblyHorror")
	_view(Vector3(-3, 0.15, 6.0), 20.0, 8.0)
	GameState.start_shift()
	h.rule._inside_time = 100.0
	h.rule.schedule_in(0.01)
	await _frames(5)
	h.rule.set_backlog(0.8)
	await _shot("rush")
	get_tree().quit()
