extends Node
## Renders the backrooms layer to PNG for review. Needs a display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_backrooms.tscn -- out=/tmp/backrooms

var out_dir := "/tmp/backrooms"
var ws
var br: Backrooms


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


func _look_at(target: Vector3) -> void:
	var p: Player = ws.player
	var v := target - p.global_position
	p.rotation.y = atan2(-v.x, -v.z)
	var c := p.global_position + Vector3.UP * 1.6
	p.camera.rotation.x = atan2(target.y - c.y, Vector2(v.x, v.z).length())


func _shot(shot_name: String) -> void:
	await _frames(10)
	get_viewport().get_texture().get_image().save_png("%s/br_%s.png" % [out_dir, shot_name])
	print("saved ", shot_name)


func _run() -> void:
	ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	ws.hud.visible = false
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	br = ws.get_node("Backrooms")
	GameState.day = 4
	GameState.start_shift()

	# The roller door opening, from the Workshop floor.
	_view(Vector3(-3.0, 0.05, 4.0), 0.0, 2.0)
	_look_at(Vector3(-6, 1.8, -8))
	br.exit_hallway.open(999.0)
	await get_tree().create_timer(1.6).timeout
	await _shot("exit_door_rolling")
	await get_tree().create_timer(2.2).timeout
	await _shot("exit_door_open")
	# Inside, looking down the hallway at the fire doors.
	_view(Vector3(-6.0, 0.05, -12.0), 0.0, 2.0)
	await _frames(3)
	await _shot("exit_hall")
	_view(Vector3(-6.5, 0.05, -45.0), 0.0, 4.0)
	await _frames(3)
	await _shot("exit_hall_deep")
	# Looking back: the Workshop is right there.
	_view(Vector3(-6.0, 0.05, -40.0), 180.0, 0.0)
	await _frames(3)
	await _shot("exit_hall_back")
	br.exit_hallway.close()
	_view(Vector3(0, 0.05, 4.0), 0.0, 0.0)
	await get_tree().create_timer(3.0).timeout

	# Floating parts.
	for i in 3:
		var car: Car = ws.cars[i]
		for id in [&"front_bumper", &"left_front_door", &"bonnet"]:
			if car.parts.has(id):
				for b in car.parts[id].remaining_bolts():
					b.work(1.0)
	await get_tree().create_timer(2.5).timeout
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.linear_velocity = Vector3.ZERO
	_view(Vector3(0, 0.05, 6.0), 0.0, -6.0)
	await _frames(3)
	br.levitation.float_all()
	await get_tree().create_timer(2.4).timeout
	await _shot("float_all")
	br.levitation.drop_all()
	await get_tree().create_timer(2.0).timeout

	# The door that isn't there.
	_view(Vector3(0, 0.05, 0.0), 0.0, 0.0)
	await _frames(2)
	if br.oddities.phantom_door():
		var d: Node3D = br.oddities.door
		var at := d.global_position + d.global_basis.z * 5.0
		ws.player.global_position = Vector3(at.x, 0.05, at.z)
		_look_at(d.global_position + Vector3.UP * 1.3)
		br.oddities.set_process(false)
		await _shot("phantom_door")
		br.oddities.set_process(true)
		br.oddities.remove_door()

	# Backrooms pockets in the areas: the doorway from the area, then inside.
	var n := 0
	for pk in br.look.pockets:
		var node: Node3D = pk.node
		var door: Vector3 = pk.door
		var out := -node.global_basis.z
		ws.player.global_position = door - out * 6.0 + Vector3.UP * 0.05
		_look_at(door + Vector3.UP * 1.3)
		ws.sync_areas()
		await _frames(4)
		await _shot("pocket_%s_%d_door" % [pk.area, n])
		ws.player.global_position = door + out * 1.2 + Vector3.UP * 0.05
		_look_at(door + out * 6.0 + Vector3.UP * 1.4)
		await _frames(4)
		await _shot("pocket_%s_%d_inside" % [pk.area, n])
		n += 1

	# A detour: the winding hallway.
	ws.player.global_position = Vector3(0, 0.05, 4.0)
	ws.sync_areas()
	var det := br.detours
	det.active = false
	det.build(RandomNumberGenerator.new())
	det.active = true
	_view(det.hallway.global_position + Vector3(0, 0.05, 0.6), 0.0, 0.0)
	ws.sync_areas()
	await _frames(4)
	await _shot("detour_start")
	var cells: Array = det.cells
	var mid: Vector2i = cells[cells.size() / 2]
	_view(det.hallway.global_position + Vector3(mid.x * Detours.CELL, 0.05, mid.y * Detours.CELL), 90.0, 0.0)
	await _frames(4)
	await _shot("detour_mid")
	var tip: Vector2i = cells[cells.size() - 1]
	var tip_pos: Vector3 = det.hallway.global_position + Vector3(tip.x * Detours.CELL, 0.05, tip.y * Detours.CELL)
	var dir: Vector3 = det.exit_pos - tip_pos
	dir.y = 0
	ws.player.global_position = tip_pos - dir.normalized() * 1.0
	_look_at(det.exit_pos + Vector3.UP * 1.2)
	det.active = false
	await _frames(4)
	await _shot("detour_exit")
	get_tree().quit()
