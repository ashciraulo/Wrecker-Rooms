extends Node

var checks := 0
var failures := 0


func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",msg)


func _ready() -> void:
	run.call_deferred()


## Each place shows its newest growth and nothing older, so no two ages overlap.
func check_growth(takeover: Node) -> void:
	var newest := {}
	for mesh in takeover.get_child(0).get_children():
		var slot: String = mesh.get_meta("slot")
		if slot != "":
			newest[slot] = maxi(newest.get(slot,0),mesh.get_meta("wave"))
	for mesh in takeover.get_child(0).get_children():
		var slot: String = mesh.get_meta("slot")
		check(mesh.visible == (slot == "" or newest[slot] == mesh.get_meta("wave")),"one age showing at "+mesh.name)


## Every vehicle has growths for each thickness, and each belongs to a part the vehicle has.
func check_cars() -> void:
	for file in DirAccess.get_files_at("res://data/cars"):
		var def: CarDef = load("res://data/cars/"+file.trim_suffix(".remap"))
		var name: String = CarGrowth.SAME_BODY.get(def.id,String(def.id))
		var path := "res://assets/takeover/cars/%s.glb" % name
		check(ResourceLoader.exists(path),"growths for "+name)
		if not ResourceLoader.exists(path):
			continue
		var model: Node = load(path).instantiate()
		var levels := {}
		var owners := ["shell"]
		for part in def.parts:
			owners.append(String(part.id))
		for mesh in model.get_children():
			var fields := String(mesh.name).split("--")
			levels[fields[0]] = true
			check(fields[1] in owners,"%s grows on %s" % [name,fields[1]])
		check(levels.size() == 3,"three thicknesses on "+name)
		model.free()


## A tall person at first, then a little less of one at each stage, always on the same bones.
func check_gullet() -> void:
	var human_before := 2.0
	for at in 9:
		var host := Node3D.new()
		add_child(host)
		var rig: Skeleton3D = preload("res://scripts/visual/figures.gd").overtime(host,at)
		check(rig.get_bone_count() == 15,"Gullet rig at stage %d" % at)
		for mesh: MeshInstance3D in host.find_children("*","MeshInstance3D",true,false):
			check(mesh.skin != null,"skinned "+mesh.name)
			if mesh.name != "hide":
				continue
			var size := mesh.mesh.get_aabb().size
			check(size.y > 2.3 and size.y < 2.8,"very tall at stage %d (%.2f m)" % [at,size.y])
			var kinds: PackedVector2Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
			var left := 0
			for kind in kinds:
				left += int(kind.y > .5)
			var human := left / float(kinds.size())
			check(human < human_before + .001,"less of a person at stage %d (%.2f)" % [at,human])
			check(at > 0 or human > .97,"an ordinary person to begin with (%.2f)" % human)
			check(at < 8 or human < .03,"nothing human left at the end (%.2f)" % human)
			human_before = human
		host.free()


## The growths close in round what the player uses, but never over it or in front of it.
func check_fittings(ws: Workshop) -> void:
	await get_tree().physics_frame
	var space := ws.get_world_3d().direct_space_state
	# [name, a point on its face, an eye in front of it]
	for f in [["QuotaBoard",Vector3(-1.5,2.3,7.9),Vector3(-1.4,1.65,6.4)],["TimeClock",Vector3(1.8,1.5,7.72),Vector3(1.9,1.65,6.4)],
			["ShopTerminal",Vector3(6.5,1.15,7.2),Vector3(6.4,1.65,5.9)],["Radio",Vector3(9.37,1.03,1.6),Vector3(8.1,1.65,1.7)]]:
		var way: Vector3 = (f[1]-f[2]).normalized()
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(f[2],f[1]+way*.1,Greybox.LAYER_WORLD))
		check(not hit.is_empty() and hit.collider.has_meta(&"interact_target"),"%s can be reached (hit %s)" % [f[0],hit.get("collider")])
		var covered := 0
		for mesh: MeshInstance3D in ws.get_node("Takeover").get_child(0).get_children():
			if not mesh.visible or not mesh.get_aabb().grow(.1).intersects_segment(f[2],f[1]):
				continue
			var tris := mesh.mesh.get_faces()
			for i in range(0,tris.size(),3):
				if Geometry3D.segment_intersects_triangle(f[2],f[1]-way*.03,tris[i],tris[i+1],tris[i+2]) != null:
					covered += 1
		check(covered == 0,"%s is not grown over" % f[0])


## Working only two bays still brings up every model in the intake, in turn.
func check_intake(ws: Workshop) -> void:
	GameState.quota_index = 8
	var seen: Array[StringName] = []
	for n in 6:
		GameState.stats[&"crushed"] = n + 1
		ws.cars[n % 2].queue_free()
		seen.append(ws.spawn_car(n % 2, [], null, false).def.id)
	for n in 5:
		check(seen[n] != seen[n + 1],"two bays alternate models: %s" % [seen])
	GameState.reset()
	for bay in 2:
		ws.cars[bay].queue_free()
		ws.spawn_car(bay, [], null, false)


## A lot's earnings goal says it is for this lot, and lasts for most of its shells without
## outlasting them.
func check_earning_goals(ws: Workshop) -> void:
	for i in range(1, GameState.quota_sets.size()):
		var shells := 0
		var goal := 0
		for task in GameState.quota_sets[i].tasks:
			if task.stat == "crushed":
				shells = task.target - GameState.quota_sets[i - 1].tasks.filter(func(t): return t.stat == "crushed").map(func(t): return t.target).max() if i > 1 else 0
			elif task.stat == "earned" and task.get("lot", false):
				goal = task.target
				check(GameState.task_label(task).ends_with("this lot"),"lot %d says its earnings are per lot" % (i + 1))
		if goal == 0:
			continue
		var worth := 0.0
		var options: Array = Workshop.INTAKE[mini(i / 2, Workshop.INTAKE.size() - 1)]
		for id in options:
			worth += float(ws.car_def(id).total_value()) / options.size()
		var share := goal / (worth * shells)
		check(share > .75 and share < .95,"lot %d earnings goal is %d%% of its shells" % [i + 1, share * 100])


## Steers the player along the tunnel with real input until `until` holds.
func walk(find: Callable, back: bool, until: Callable, seconds: float) -> bool:
	Input.action_press(&"move_forward")
	var ok := false
	for i in int(seconds * 60):
		var ws: Workshop = find.call()
		if until.call(ws):
			ok = true
			break
		var throat: Throat = ws.get_node("Takeover").throat
		if throat:
			var ahead := clampi(roundi(throat.along / throat._step) + (-3 if throat.way_out or back else 3),0,throat._path.size()-1)
			var to: Vector3 = throat._path[ahead] - ws.player.global_position
			if throat.along <= 0. or ahead == 0:
				to = Vector3(0,0,1 if throat.way_out or back else -1)
			ws.player.rotation.y = atan2(-to.x,-to.z)
		await get_tree().physics_frame
	Input.action_release(&"move_forward")
	return ok


## In at the middle mouth, through the tunnel, and out of the same mouth on the first day.
func check_loop(ws: Workshop) -> void:
	var find := func() -> Workshop: return get_tree().current_scene
	# Four times as fast, in the same steps.
	Engine.time_scale = 4.
	Engine.physics_ticks_per_second = 240
	Engine.max_physics_steps_per_frame = 32
	ws.use_save = true
	ws.save_path = "user://loop_test.json"
	GameState.day = 23
	GameState.cash = 5000
	GameState.owned[&"crowbar"] = 1
	var p := ws.player
	p.global_position = Vector3(0,.04,-5.)
	p.camera.rotation = Vector3.ZERO
	p.rotation = Vector3.ZERO
	await get_tree().physics_frame
	var takeover := ws.get_node("Takeover")
	check(takeover.throat != null and not ws.middle_door.visible,"tunnel behind the mouth")
	check(await walk(find,false,func(w): return w.get_node("Takeover").throat.along > 9.,8.),"walk into the mouth")
	check(ws.hud.in_tunnel and not ws.hud.cash_label.visible and takeover.score != null,"credits replace the counters")
	check(await walk(find,true,func(w): return w.player.global_position.z > -6.,8.),"walk back out before the turn")
	check(get_tree().current_scene == ws and GameState.day == 23 and not ws.hud.in_tunnel,"turning back changes nothing")
	p.global_position = Vector3(0,.04,-5.)
	var last := [Vector3.ZERO,0.]
	var old := ws.get_instance_id()
	check(await walk(find,false,func(w):
		if w.get_instance_id() == old:
			last[0] = w.player.global_position
			last[1] = w.player.velocity.length()
		return w.get_instance_id() != old,40.),"reach the turn")
	var next: Workshop = get_tree().current_scene
	check(next.get_instance_id() != old and get_tree().get_nodes_in_group(&"world").size() == 1,"one workshop")
	takeover = next.get_node("Takeover")
	p = next.player
	check(p.global_position.distance_to(last[0]) < .4 and p.velocity.length() > last[1]*.8,"no break in the stride")
	check(GameState.day == 1 and GameState.cash == 0 and GameState.quota_index == 0 and GameState.fleet.is_empty()
			and GameState.owned == {&"spanner":1} and GameState.flags.loop == 1,"everything starts over")
	check(takeover.stage == 0 and takeover.style == 0. and next.cars[1] == null,"clean workshop")
	for mesh in takeover.get_child(0).get_children():
		check(not mesh.visible,"no growth left")
	check(FileAccess.file_exists("user://loop_test.json"),"the new run is saved")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://loop_test.json"))
	check(saved.day == 1.0 and next.owns_point(Vector3(saved.world.player.pos[0],0,saved.world.player.pos[2])),"saved in the room")
	# Turning round past the middle only leads back here.
	var middle: Vector3 = takeover.throat.middle.origin
	p.global_position = middle - takeover.throat.middle.basis.z*.3 + Vector3.UP*.05
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(get_tree().current_scene == next and takeover.throat.along <= takeover.throat._turn,"the far side leads back")
	check(await walk(find,true,func(w): return w.get_node("Takeover").throat == null,40.),"out of the same mouth")
	check(absf(p.global_position.x) < 1.5 and p.global_position.z > -4.7 and p.input_enabled,"standing in the room")
	check(not next.hud.in_tunnel and is_zero_approx(p.wading),"back to normal")
	for i in 60*8:
		await get_tree().physics_frame
	check(next.middle_door.visible and next.cars[1] != null and takeover.find_child("Throat*",false,false) == null,"the mouth has gone")
	GameState.start_shift()
	check(GameState.shift_active and GameState.day == 1,"clock in again")
	GameState.clock_out()
	check(get_tree().root.find_child("TunnelScore",false,false) == null,"the music has ended")
	Engine.time_scale = 1.
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	next.use_save = false
	GameState.delete_save("user://loop_test.json")


func run() -> void:
	check_cars()
	GameState.reset()
	GameState.autosave_enabled = false
	Prop.muted = true
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	var takeover := ws.get_node("Takeover")
	check(ws.areas.is_empty() and ws.passages.is_empty() and not ws.back_lot,"one room")
	check(takeover.stage == 0 and get_tree().get_nodes_in_group("roots").is_empty(),"no roots")
	for mesh in takeover.get_child(0).get_children():
		check(not mesh.visible,"no early growth")
	ws.get_node("Horror").director.auto_scares = false
	check_intake(ws)
	check_earning_goals(ws)
	GameState.start_shift()
	var previous := -1
	for n in 195:
		if GameState.all_quotas_done():
			break
		if previous != GameState.quota_index:
			previous = GameState.quota_index
			print("Lot ",previous+1," shell ",n," cash ",GameState.cash)
			check(GameState.shop_items().all(func(item): return not String(item.id).ends_with("_key")), "no travel unlocks")
		for item in GameState.shop_items():
			if item.id in [&"dual_spanners",&"engine_hoist",&"crowbar",&"angle_grinder"] and GameState.can_buy(item.id):
				GameState.buy(item.id)
		var bay := n % 3
		var car: Car = ws.cars[bay]
		for pass_index in 16:
			for part: Part in car.parts.values():
				if not part.blocked_by().is_empty():
					continue
				for bolt in part.remaining_bolts():
					if bolt.is_workable() and bolt.needs_tool() == &"":
						bolt.work(1.)
				if not part.attached:
					if part.can_carry():
						ws.chute.consume(part)
					part.queue_free()
			if car.parts.is_empty():
				break
		check(car.parts.is_empty(),"strip %s in lot %d" % [car.def.id,previous+1])
		if not car.parts.is_empty():
			break
		car.crush()
		# Accelerate only the press animation and the delay between cars.
		car.queue_free()
		ws.spawn_car(bay, [], null, false)
		await get_tree().process_frame
		await get_tree().physics_frame
		check(takeover.stage == mini(8,(GameState.quota_index+1)/2),"correct stage")
	print("Shells processed: ", GameState.get_stat(&"crushed"))
	check(GameState.all_quotas_done(),"all lots achievable")
	check(GameState.fleet_limit()==8 and GameState.can_fit("Wreck"),"full fleet")
	check(takeover.stage == 8,"full takeover")
	check_growth(takeover)
	check(takeover.style > .8,"the style has aged")
	for car in ws.cars.filter(func(c): return is_instance_valid(c)):
		check(not car.shell.find_children("Growth*","MeshInstance3D",false,false).is_empty(),"growth on "+car.def.id)
	check_gullet()
	await get_tree().process_frame
	await get_tree().process_frame
	check(not get_tree().paused and ws.player.input_enabled and takeover.passage_open
			and not GameState.shift_active and takeover.throat.along == 0., "last lot opens the passage")
	check(ws.chute.swallowed,"living intake")
	var state := ws.get_save_state()
	var model: StringName = ws.cars[0].def.id
	ws.queue_free()
	await get_tree().process_frame
	ws = Workshop.new()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	for car in ws.cars:
		car.queue_free()
	ws._restore_world(state)
	check(ws.cars[0].def.id == model and ws.get_node("Takeover").stage == 8,"restores cars and takeover")
	await check_fittings(ws)
	await get_tree().physics_frame
	var p := ws.player
	var radio: RadioRule = ws.get_node("Horror").radio_rule
	for pair in [[Vector3(7.7,.04,1.6),Vector3(9.5,1.05,1.6),radio],
			[Vector3(6.5,.04,5.55),Vector3(6.5,1.15,7.45),ws.shop_terminal],
			[Vector3(1.8,.04,6),Vector3(1.8,1.45,7.88),ws.get_node("TimeClock")],
			[Vector3(-6.5,.04,5.42),Vector3(-6.5,.6,6.75),ws.chute]]:
		p.global_position = pair[0]
		await get_tree().physics_frame
		p.camera.look_at(pair[1])
		p._update_target()
		check(p.get_target() == pair[2],"accessible after takeover " + str(pair[2]))
	await check_loop(ws)
	if get_tree().current_scene != null:
		get_tree().current_scene.queue_free()
	await get_tree().create_timer(3.).timeout
	print(checks," checks, ",failures," failed")
	get_tree().quit(int(failures > 0))
