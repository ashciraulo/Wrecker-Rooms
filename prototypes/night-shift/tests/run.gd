extends Node

var checks := 0
var failures := 0
var world: Workshop

func check(ok: bool,what: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",what)

func _ready():
	run.call_deferred()

func sample(host: Node3D,kind: StringName,where: Vector3) -> Part:
	var car := world.car_def(kind)
	var p := Part.create(car.parts[0],Color.WHITE,kind)
	host.add_child(p)
	p.global_position = where
	p.source_area = Workshop.area_id_at(where)
	p.make_loose()
	return p

func run():
	GameState.autosave_enabled = false
	Prop.muted = true
	GameState.reset()
	check(GameState.quota_sets.size()==35,"seven sets of five")
	# Validate actual catalogue prerequisites as each quota is offered.
	GameState.cash = 99999999
	for index in GameState.quota_sets.size():
		GameState.quota_index = index
		var q = GameState.current_quota()
		for t in q.tasks:
			if not t.stat.begins_with("owned."):
				continue
			var id := StringName(t.stat.trim_prefix("owned."))
			var item := GameState.get_item(id)
			check(item!=null and item in GameState.shop_items(),"unlock %s at %s"%[id,index])
			while GameState.level(id)<t.target:
				if not GameState.buy(id):
					check(false,"level %s"%id)
					break
	GameState.reset()
	world = Workshop.new()
	world.use_save = false
	add_child(world)
	await get_tree().physics_frame
	await get_tree().physics_frame
	world.player._update_target()
	check(world.player.get_target() is WorkshopProps.TimeClock, "clock in from spawn")
	check(world.find_children("*","Chute",true,false).size()==1,"one intake")
	check(world.areas.size()==5,"five annex doors plus the original Back Lot")
	for i in 5:
		var door := world.get_node("Branch"+str(i+3)) as AreaDoor
		var area := world.areas[i]
		check(not door.is_open(),"locked "+str(i))
		check(world.area_at(door.target_pos)==area.area_id,"destination "+area.display_name)
		var returns := area.find_children("*","AreaDoor",true,false)
		check(returns.size()==1 and world.area_at(returns[0].target_pos)==&"workshop","return "+area.display_name)
		check(area.chute==world.chute,"no secondary receiver")
		check(area.cars.size()>0 and area.cars[0]!=null,"cars at "+area.display_name)
		var eye := door.global_position+door.global_basis.z*1.2+Vector3.UP*1.5
		var query := PhysicsRayQueryParameters3D.create(eye,eye-door.global_basis.z*1.8,Greybox.LAYER_WORLD)
		var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
		check(not hit.is_empty() and hit.collider.get_parent()==door,"door reachable "+area.display_name)
	GameState.cash = 10000000
	for id in [&"back_lot_key",&"wash_bay_key",&"undercroft_key",&"records_key",&"departures_key",&"assembly_key",&"yard_gofer",&"wash_gofer",&"under_gofer",&"line_gofer",&"annex_gofer"]:
		check(GameState.buy(id),String(id))
	GameState.start_shift()
	world.hud.refresh_directory()
	check(world.hud.rows[0].text.contains("YOU ARE HERE") and world.hud.rows[6].text.contains("OPEN"),"directory")
	var test_car: Car = world.cars[0]
	var first: Part = test_car.parts[&"wheel_fl"]
	first.bolts[0].work(1)
	first.bolts[1].work(.35)
	var before := GameState.get_stat(&"bolts")
	var copy := Car.new()
	add_child(copy)
	copy.build(test_car.def)
	copy.restore_turns(JSON.parse_string(JSON.stringify(test_car.save_state())).turns)
	var same: Part = copy.parts[&"wheel_fl"]
	check(same.bolts[0].removed and same.bolts[0].collision_layer==0 and is_equal_approx(same.bolts[1].progress,.35),"bolt restoration")
	check(GameState.get_stat(&"bolts")==before,"no duplicate bolt credit")
	copy.queue_free()
	var branch := world.get_node("Branch5") as AreaDoor
	branch.interact(world.player)
	await get_tree().create_timer(1.2).timeout
	check(world.player_area()==&"records" and world.player.input_enabled,"walk through 05")
	var parcel := sample(world,&"old_saloon",world.player.global_position+Vector3.UP*.3)
	check(world.player.pick_up(parcel),"carry home")
	world.get_area(&"records").find_children("*","AreaDoor",true,false)[0].interact(world.player)
	await get_tree().create_timer(1.2).timeout
	check(world.player_area()==&"workshop" and world.player.held.has(parcel),"carry through return")
	world.chute.interact(world.player)
	await get_tree().create_timer(.4).timeout
	check(GameState.get_stat(&"records_earned")==parcel.def.value,"manual sale credits records")
	var yard := world.back_lot
	var bots: Array = [yard.gofers[0]]
	for a in world.areas:
		bots.append(a.gofers[0])
	for g in bots:
		g.set_physics_process(false)
	for g in bots:
		var room = g.workshop
		var prefix: String = "yard" if room is BackLot else room.stat_prefix
		var origin: Vector3 = g.home+Vector3.UP*.35
		var part := sample(room,&"saloon",origin)
		var value := part.def.value
		var earnings := GameState.get_stat(prefix+"_earned")
		var money := GameState.cash
		g._find_work()
		check(g.target==part,"claim "+prefix)
		for step in 600:
			if g.state!=Gofer.State.FETCH:
				break
			g._physics_process(.05)
		check(g.state==Gofer.State.CROSS and g.cargo==part,"loaded "+prefix)
		var saw_hub := false
		for frame in 1500:
			g._physics_process(.05)
			if g.state==Gofer.State.DELIVER and world.player_area()==world.area_at(g.global_position):
				saw_hub = true
			if g.state==Gofer.State.RETURN:
				break
		check(saw_hub and g.state==Gofer.State.RETURN,"physical crossing "+prefix)
		await get_tree().create_timer(.4).timeout
		check(part.consumed and GameState.cash==money+value,"pay "+prefix)
		world.chute.consume(part)
		check(GameState.cash==money+value and GameState.get_stat(prefix+"_earned")==earnings+value,"credit once "+prefix)
		for frame in 500:
			g._physics_process(.05)
			if g.state==Gofer.State.IDLE:
				break
		check(g.state==Gofer.State.IDLE and world.area_at(g.global_position)==part.source_area,"return bot "+prefix)
	var wash := world.get_area(&"wash_bay")
	var wheel: Part = wash.cars[0].parts.values()[0]
	for b in wheel.bolts:
		b.work(1)
	check(not wheel.attached and wheel.source_area==&"wash_bay","detached part origin")
	await get_tree().create_timer(.55).timeout
	check(world.player.pick_up(wheel),"manual pickup")
	var snapshot := world.get_save_state()
	check(snapshot.loose.any(func(p):return p.source=="wash_bay"),"carried part save retains origin")
	world.player.transmit_load()
	check(world.player.held.size()==1,"warp locked")
	GameState.buy(&"relay")
	var prior := GameState.get_stat(&"wash_earned")
	world.player.transmit_load()
	check(wheel.consumed and GameState.get_stat(&"wash_earned")==prior+wheel.def.value,"manual warp")
	var g: Gofer = bots[0]
	var pkg := sample(yard,&"saloon",g.global_position+Vector3.UP*.25)
	g._find_work()
	g._physics_process(.01)
	await get_tree().create_timer(.35).timeout
	check(pkg.consumed and g.state==Gofer.State.IDLE and GameState.get_stat(&"transfers")==2,"robot warp skips journey")
	for room in world.areas:
		if room is Annex:
			world.player.global_position = room.to_global(Vector3(30.2,.05,0))
			world.sync_areas()
			room._physics_process(.05)
			check(room.crossed==1 and room.to_local(world.player.global_position).x<0,"loop "+room.stat_prefix)
			for n in 3:
				var pad = room.terminals[room.wanted()].get_meta("interact_target")
				pad.interact(world.player)
				check(room.counter()==n,"stamp waits for cleared shells")
				GameState.stats[room.stat_prefix+"_crushed"] = [1,10,23][n]
				pad.interact(world.player)
				check(room.counter()==n+1,"stamp "+room.stat_prefix)
			world.player.global_position = Vector3.ZERO
			world.sync_areas()
	var hall := world.find_children("*","TimeHall",true,false)[0] as TimeHall
	world.player.position.z = -32.5
	hall._physics_process(.01)
	check(is_equal_approx(world.player.position.z,-16.5),"repeat corridor")
	GameState.clock_out()
	check(GameState.save_game("user://night-test.json"),"save")
	var loaded := GameState.load_game("user://night-test.json")
	check(loaded.world.has("departures") and loaded.world.has("records") and GameState.owns(&"relay"),"restore night shift")
	check(GameState.get_stat(&"records_verified")==3,"persist records")
	var saved := FileAccess.get_file_as_string("user://night-test.json")
	GameState.tour = true
	GameState.reset()
	world._start_tour()
	check(GameState.shift_active and GameState.owns(&"rattle_gun"), "inspection equipment")
	GameState.save_game("user://night-test.json")
	GameState.delete_save("user://night-test.json")
	check(GameState.load_game("user://night-test.json").is_empty() and saved == FileAccess.get_file_as_string("user://night-test.json"), "inspection save isolation")
	for key in [KEY_F8,KEY_F8,KEY_F5,KEY_F6,KEY_F1]:
		var prev := GameState.owns(&"relay")
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.pressed = true
		Input.parse_input_event(ev)
		await get_tree().process_frame
		var up := ev.duplicate()
		up.pressed = false
		Input.parse_input_event(up)
		if key == KEY_F8:
			check(prev != GameState.owns(&"relay"),"tour freight toggle")
		else:
			await get_tree().create_timer(1.25).timeout
			check(world.player_area()=={KEY_F5:&"records", KEY_F6:&"departures", KEY_F1:&"workshop"}[key],"tour travel "+str(key))
	print("%d checks, %d failures"%[checks,failures])
	get_tree().quit(int(failures>0))
