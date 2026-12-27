extends Node

func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.autosave_enabled = false
	Prop.muted = true
	var title := preload("res://scenes/title.tscn").instantiate()
	add_child(title)
	await shot("title")
	title.queue_free()
	await get_tree().process_frame
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().create_timer(.35).timeout
	var player := ws.player
	var body := ws.get_node("Takeover")
	for i in [0,3,5,8]:
		GameState.quota_index = i * 2
		GameState.day = 1 + i * 2
		if i > 0:
			GameState.stats[&"crushed"] = [0,2,7,18,35,54,77,104,138][i]
			for j in 3:
				ws.cars[j].queue_free()
				ws.spawn_car(j, [], Workshop.CAR_COLORS[j], false)
		GameState.quotas_changed.emit()
		body._advance(-1)
		var tool := StringName(["spanner","dual_spanners","ratchet","ratchet","dual_ratchets","rattle_gun","dual_rattle_guns","dual_rattle_guns","dual_rattle_guns"][i])
		GameState.owned[tool] = 1
		GameState.equip(tool)
		for view in (["front","back"] if i in [3,8] else ["front"]):
			player.rotation.y = 0 if view == "front" else PI
			player.position = Vector3(0,.04,5 if view == "front" else .5)
			await get_tree().process_frame
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://build/w%d%s.png"%[i,view])
	player.rotation.y = PI
	player.position = Vector3(-6.5,.04,4.45)
	player.camera.rotation.x = -.18
	await shot("intake")
	player.rotation.y = 0
	player.camera.rotation.x = 0
	player.position = Vector3(0,.04,5.25)
	var beast := OvertimeFigure.new()
	ws.add_child(beast)
	beast.appear(Vector3(0,0,1.5),player.position)
	player.camera.rotation.x = -.12
	await shot("gullet")
	player.camera.rotation.x = 0
	beast.queue_free()
	GameState.quota_index = 17
	GameState.quotas_changed.emit()
	body._check_gate(-1)
	player.position = Vector3(0,.04,-2)
	await shot("mouth")
	get_tree().quit()


func shot(id: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/"+id+"17.png")
