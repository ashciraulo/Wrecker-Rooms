extends Node

func _ready():
	run.call_deferred()

func shot(room, name, pos, look):
	room.player.global_position = pos
	room.player.rotation.y = 0
	room.player.camera.look_at(look)
	room.sync_areas()
	await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/"+name+".png")

func run():
	GameState.autosave_enabled = false
	Prop.muted = true
	var w := Workshop.new()
	w.use_save = false
	add_child(w)
	await get_tree().process_frame
	GameState.start_shift()
	GameState.bump_stat(&"delivered")
	var hall = w.find_children("*","TimeHall",true,false)[0]
	hall._physics_process(5.0)
	await shot(w,"hall",Vector3(0,.05,-6),Vector3(0,1.54,-26))
	await shot(w,"workshop",Vector3(-1,.05,5.6),Vector3(1,1,-3))
	await shot(w,"doors",Vector3(5,.05,.45),Vector3(10,1.6,-3))
	await shot(w,"chute",Vector3(-3.5,.05,2.5),Vector3(-5.75,1.45,8))
	await shot(w,"back_lot",Vector3(-284,.1,2),Vector3(-300,2,0))
	for a in w.areas:
		var pos := Vector3(-2.4,.06,13)
		var target := Vector3(1,1.55,-3)
		match a.area_id:
			&"wash_bay": pos = Vector3(6,.05,10)
			&"undercroft":
				pos = Vector3(-14,.05,0)
				target = Vector3(4,1.5,2)
			&"assembly": pos = Vector3(-6,.05,6)
		await shot(w,a.area_id,a.to_global(pos),a.to_global(target))
		if a is Annex:
			await shot(w,a.stat_prefix+"_aisle",a.to_global(Vector3(-14,.05,-.6)),a.to_global(Vector3(12,1.5,1.25)))
	var terminal := w.get_area(&"departures") as Annex
	terminal.call_train()
	await get_tree().create_timer(3.65).timeout
	await shot(w,"platform",terminal.to_global(Vector3(-3,.05,-9)),terminal.to_global(Vector3(0,2.65,-17)))
	Input.action_release(&"interact")
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	Input.parse_input_event(key)
	await shot(w,"register",Vector3(-1,.05,5.6),Vector3(1,1,-3))
	get_tree().quit()
