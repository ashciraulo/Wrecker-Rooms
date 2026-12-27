extends Node

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	run.call_deferred()

func shot(label):
	if DisplayServer.get_name() == "headless":
		return
	for i in 5:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/"+label+".png")

func run():
	GameState.reset()
	GameState.autosave_enabled = false
	var ws := Workshop.new()
	ws.use_save = false
	get_tree().root.add_child(ws)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert(not ws.chute.throat.visible)
	assert(not ws.get_node("Root_workshop").organ.visible)
	GameState.quota_index = 1
	GameState.quota_set_completed.emit(0)
	assert(ws.get_node("Root_workshop").organ.visible)
	assert(ws.chute.throat.visible)
	Prop.clear()
	ws.hud.subtitle_panel.hide()
	var player := ws.player
	for site in get_tree().get_nodes_in_group(&"roots"):
		var point: Vector3 = site.global_position
		var eye: Vector3 = point + site.global_basis.z * 1.6
		eye.y = 1.58
		var hit := ws.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye,point))
		var ok: bool = hit.has("collider") and hit.collider.get_meta("interact_target",null) == site
		print(site.name," reachable ",ok)
		assert(ok)
		player.global_position = eye - Vector3.UP * 1.54
		player.camera.look_at(point)
		player._update_target()
		assert(player.get_target() == site)
		if site.area == "workshop":
			await shot("root")
	GameState.stats[&"delivered"] = 8
	ws.chute._wake()
	assert(ws.chute.throat.visible)
	player.global_position = ws.chute.to_global(Vector3(0,.05,2.9))
	player.camera.look_at(ws.chute.to_global(Vector3(0,1.47,0)))
	await shot("feeding")
	var area := ws.get_area(&"assembly") as Assembly
	var car := area.head_car()
	player.global_position = car.to_global(Vector3(0,.05,-3.5))
	ws.sync_areas()
	player.camera.look_at(car.get_node("Prop").global_position)
	await shot("infested")
	ws.get_node("AssemblyHorror").reveal()
	assert(get_tree().paused and area.source.visible)
	await shot("prop-reveal")
	area.finale.screen._next_beat()
	area.finale.screen._next_beat()
	await get_tree().create_timer(1.4).timeout
	assert(not get_tree().paused)
	print("Story review complete")
	ws.queue_free()
	await get_tree().create_timer(3).timeout
	get_tree().quit()
