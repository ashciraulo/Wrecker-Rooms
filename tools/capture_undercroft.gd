extends Node
## Renders the Undercroft to PNG for review. Needs a display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_undercroft.tscn -- out=/tmp/undercroft

var out_dir := "/tmp/undercroft"
var ws: Workshop
var u: Undercroft
var h: UndercroftHorror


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


## Puts the player at a point in Undercroft space, facing yaw (degrees, 0 = north).
func _view(pos: Vector3, yaw: float, pitch: float) -> void:
	var p: Player = ws.player
	p.global_position = u.to_global(pos)
	p.rotation.y = deg_to_rad(yaw)
	p.camera.rotation.x = deg_to_rad(pitch)
	p.velocity = Vector3.ZERO
	ws.sync_areas()


func _shot(name: String) -> void:
	await _frames(12)
	get_viewport().get_texture().get_image().save_png("%s/undercroft_%s.png" % [out_dir, name])
	print("saved ", name)


func _run() -> void:
	ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	u = ws.get_area(&"undercroft")
	h = ws.get_node("UndercroftHorror")
	var wh: WorkshopHorror = ws.get_node("Horror")
	wh.director.auto_scares = false
	wh.director.failure_hold = -1.0
	GameState.owned[&"undercroft_key"] = 1
	GameState.day = 3
	GameState.start_shift()

	# Arriving at the foot of the stairs, looking down the car park.
	_view(Vector3(-22.5, 0.05, -11.0), -110.0, -4.0)
	await _shot("arrival")
	# The hub: Chute, board, clock, catalogue under the sodium lamps.
	_view(Vector3(-20.0, 0.05, 3.0), 0.0, -6.0)
	await _shot("hub")
	# Looking east from section A into the dark, torch off.
	ws.hud.visible = true
	_view(Vector3(-4.0, 0.05, 0.0), -90.0, -3.0)
	await _shot("into_the_dark")
	# In the dark with the torch, at a car in section B.
	_view(Vector3(15.0, 0.05, 5.5), 180.0, -12.0)
	await _frames(4)
	await _shot("torch_car")
	# The lit pillar island and its charger.
	_view(Vector3(9.0, 0.05, -3.0), 45.0, -8.0)
	await _shot("lit_pillar")
	# Torch low: flickering, gauge red.
	u.torch.battery = u.torch.capacity() * 0.06
	_view(Vector3(24.0, 0.05, 4.0), -90.0, -4.0)
	await _shot("torch_low")
	u.torch.refill()
	# A section failing.
	_view(Vector3(-12.0, 0.05, 2.0), -90.0, -4.0)
	u.fail_section("a", 0.2)
	await get_tree().create_timer(0.8).timeout
	await _shot("section_out")
	u.restore_section("a")
	await get_tree().create_timer(2.0).timeout
	# The ramp down, and the level signs.
	_view(Vector3(34.0, -0.4, 0.0), -90.0, -6.0)
	await _shot("ramp")
	# A close look at an old car's belongings.
	var car: Car = u.cars[3]
	_view(Vector3(car.position.x + 1.8, 0.05, car.position.z - 4.0), 150.0, -22.0)
	await _shot("old_car")
	# The Auditor at the edge of the beam.
	var fig := h._silhouette(u.to_global(Vector3(26.5, 0, -12.0)))
	_view(Vector3(14.0, 0.05, -4.0), -70.0, -2.0)
	await _shot("glimpse")
	fig.queue_free()
	get_tree().quit()
