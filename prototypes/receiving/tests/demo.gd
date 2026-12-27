extends SceneTree

# Scripted camera run. Use Godot Movie Maker with --fixed-fps 24.
var game

func _initialize():
	call_deferred("run")

func run():
	game = load("res://main.tscn").instantiate()
	game.save_path = "user://demo.json"
	root.add_child(game)
	game.start()
	game.player.rotation.y = 0
	game.player.position = Vector3(-1.08,.01,1.7)
	game.camera.look_at(Vector3(-1.91,.46,1.23))
	await create_timer(.65).timeout
	Input.action_press("strip")
	await create_timer(5.92).timeout
	Input.action_release("strip")
	await create_timer(.4).timeout
	game.use_requested = true
	await physics_frame
	await physics_frame
	if not game.s.cargo:
		printerr("Demo could not collect wheel")
		quit(1)
		return
	var initial = game.camera.quaternion
	var dest := Vector3(0,.01,-2.65)
	var start = game.player.position
	var facing = Basis.looking_at(Vector3(0,.07,-3.3)).get_rotation_quaternion()
	for i in 38:
		var t = smoothstep(0,1,(i+1)/38.0)
		game.camera.quaternion = initial.slerp(facing,t)
		game.player.position = start.lerp(dest,t)
		await process_frame
	await create_timer(.5).timeout
	game.toss_requested = 2
	await create_timer(2.1).timeout
	print("Demo bank ",game.s.bank)
	quit(int(game.s.bank!=[0]))
