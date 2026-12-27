extends Node

func _ready():
	run.call_deferred()

func shot(label):
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/"+label+".png")

func run():
	GameState.autosave_enabled = false
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	for id in GameState.FLEET_KEYS:
		GameState.owned[id] = 1
	GameState.owned[&"gofer"] = 8
	GameState.cash = 24000
	ws.sync_gofers()
	for i in 8:
		GameState.fit(i, ["Heavy","Wreck","Warp","Courier"][i%4])
	GameState.quota_index = 3
	ws.hud.open_shop()
	ws.hud.show_shop_tab(&"fleet")
	Prop.say("You have enough hands to do the work now. I kept the originals on file.")
	await shot("fleet")
	GameState.owned[&"gofer"] = 16
	ws.sync_gofers()
	ws.hud.show_shop_tab(&"fleet")
	await get_tree().process_frame
	await get_tree().process_frame
	ws.hud.shop_scroll.scroll_vertical = 9999
	await shot("fleet-full")
	ws.hud.show_shop_tab(&"items")
	await shot("items")
	ws.hud.show_shop_tab(&"skills")
	await shot("skills")
	ws.hud.close_shop()
	Prop.clear()
	ws.hud.subtitle_panel.hide()
	ws.hud.toggle_pause()
	await shot("pause")
	ws.hud._show_controls(true)
	await shot("controls")
	ws.hud.toggle_pause()
	var room := ws.get_area(&"pipeworks") as Pipeworks
	GameState.quota_index = GameState.area_first_set("pipeworks")+3
	GameState.quotas_changed.emit()
	ws.player.global_position = room.to_global(room.arrive_pos)
	ws.player.rotation.y = room.arrive_yaw
	ws.sync_areas()
	GameState.owned[&"coffee"] = 1
	GameState.owned[&"overdrive"] = 1
	GameState.start_shift()
	GameState.use_powerup(&"coffee")
	var rule := ws.find_children("*","PressureRule",true,false)[0] as PressureRule
	Prop.clear()
	ws.hud.subtitle_panel.hide()
	GameState.flags["pressure_rule.seen"] = true
	rule.start_knock(rule.pick_valve())
	await shot("pressure")
	rule._cancel()
	var hall: Passage = ws.passages[&"wash_bay"]
	hall.far_door.open(hall.far_xf * Vector3(0,0,2),false)
	ws.player.global_position = hall.far_xf * Vector3(0,.05,-3)
	ws.player.rotation.y = hall.far_xf.basis.get_euler().y + PI
	ws.player.camera.rotation.x = -.26
	ws.sync_areas()
	await shot("threshold")
	ws.queue_free()
	await get_tree().create_timer(4.5).timeout
	get_tree().quit()
