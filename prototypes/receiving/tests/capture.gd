extends SceneTree

func _initialize():
	call_deferred("capture")

func shot(name):
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/"+name+".png")

func capture():
	var game = load("res://main.tscn").instantiate()
	game.save_path = "user://capture.json"
	root.add_child(game)
	await shot("title")
	game.start()
	await shot("start")
	game.speech_time = 0
	game.player.position = Vector3(-1.1,.01,1.65)
	game.camera.look_at(Vector3(-1.91,.46,1.23))
	await physics_frame
	Input.action_press("strip")
	game.interact(1.45)
	game.interact(.56)
	await shot("wheel")
	for i in 3:
		game.interact(1.45)
	Input.action_release("strip")
	await physics_frame
	await shot("release")
	game.speech_time = 0
	await create_timer(.32).timeout
	game.camera.look_at(game.world.parts[0].global_position)
	game.use_requested = true
	await physics_frame
	await physics_frame
	assert(game.s.cargo==[0])
	game.player.position = Vector3(0,.01,-2.65)
	game.camera.look_at(Vector3(0,1.67,-5.95))
	await create_timer(.4).timeout
	await shot("carry")
	game.toss_requested = 2
	await create_timer(.64).timeout
	await shot("payout")
	game.player.position = Vector3(0,.01,1.3)
	game.camera.look_at(Vector3(0,1,-6))
	await physics_frame
	await shot("hopper")
	await create_timer(2).timeout
	quit()
