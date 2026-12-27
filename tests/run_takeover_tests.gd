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
			and not GameState.shift_active and not takeover.finale.visible, "last lot opens the passage")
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
	p.global_position = Vector3(0,.04,-5.5)
	p.camera.rotation = Vector3.ZERO
	p.rotation = Vector3.ZERO
	await get_tree().physics_frame
	Input.action_press(&"move_forward")
	for i in 50:
		await get_tree().physics_frame
		if get_tree().paused:
			break
	Input.action_release(&"move_forward")
	takeover = ws.get_node("Takeover")
	check(get_tree().paused and takeover.entering and takeover.finale.visible,"walk into the mouth")
	if takeover.entering:
		var screen: EndingScreen = takeover.finale
		screen._next_beat()
		screen._start_credits()
		screen._credits.position.y = -10000
		screen._process(.016)
		await get_tree().process_frame
		await get_tree().process_frame
		check(not get_tree().paused and get_tree().current_scene != null
				and get_tree().current_scene.scene_file_path == "res://scenes/title.tscn","credits to title")
	if get_tree().current_scene != null:
		get_tree().current_scene.queue_free()
	await get_tree().create_timer(3.).timeout
	print(checks," checks, ",failures," failed")
	get_tree().quit(int(failures > 0))
