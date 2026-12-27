extends Node
## Headless tests for the Back Lot (area 2). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_back_lot_tests.tscn

const YARD_CARS := ["res://data/cars/saloon.tres", "res://data/cars/ute.tres"]

var gs: Node
var failures := 0
var checks := 0
var current := ""
var failed_reasons: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	gs = GameState
	Prop.muted = true
	GameState.shift_failed.connect(func(_d, r): failed_reasons.append(r))
	for t in [&"test_yard_car_data", &"test_bolts_reachable", &"test_quota_sets", &"test_stretch_targets",
			&"test_shop_gating", &"test_shelf_blocks_door", &"test_unlock_and_travel", &"test_yard_strip_and_deliver", &"test_crane_respawn",
			&"test_fence_loop", &"test_yard_gofer", &"test_save_roundtrip", &"test_siren_shelter",
			&"test_siren_caught_in_open", &"test_overtime_in_yard", &"test_yard_scares"]:
		current = t
		gs.reset()
		failed_reasons.clear()
		await call(t)
	# Let the audio thread release the last workshop ambience streams before shutdown.
	await get_tree().create_timer(3.0, true, false, true).timeout
	print("\n%d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func _workshop(save_path := "") -> Node:
	var ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = save_path != ""
	if save_path != "":
		ws.save_path = save_path
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	gs.start_shift()
	return ws


func _free(ws: Node) -> void:
	gs.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


func _unbolt(p: Part) -> void:
	for b in p.remaining_bolts():
		b.work(1.0)


# --- Data ------------------------------------------------------------------------------

func test_yard_car_data() -> void:
	for path in YARD_CARS:
		var car: CarDef = load(path)
		check(car != null and not car.body.is_empty(), "%s loads with body dimensions" % path)
		check(car.total_value() >= 700, "%s is worth at least $700 (got %d)" % [car.id, car.total_value()])
		var ids := {}
		for p in car.parts:
			check(not ids.has(p.id), "%s: part id %s is unique" % [car.id, p.id])
			ids[p.id] = true
			check(p.bolts.size() > 0 and p.value > 0, "%s: %s has bolts and a value" % [car.id, p.id])
		for p in car.parts:
			for r in p.requires:
				check(ids.has(StringName(r)), "%s: %s requires a real part (%s)" % [car.id, p.id, r])
		check(ids.has(&"cat") and ids.has(&"alternator"), "%s has a catalytic converter and an alternator" % car.id)
		var exhaust := car.get_part(&"exhaust")
		check(exhaust.bolts.size() == 1, "%s: the exhaust has one bolt" % car.id)
		# The bonnet stops short of the windscreen, so its hinge bolts are outside the cabin.
		var bonnet := car.get_part(&"bonnet")
		var rear_edge := bonnet.position.x - bonnet.size.x / 2
		check(rear_edge > float(car.body.cabin_front), "%s: bonnet ends in front of the windscreen" % car.id)
		var left := car.parts.duplicate()
		var gone := {}
		for _i in 30:
			for p in left.duplicate():
				if Array(p.requires).all(func(r): return gone.has(StringName(r))):
					gone[p.id] = true
					left.erase(p)
		check(left.is_empty(), "%s: every part can be removed in some order" % car.id)


## Every bolt can be seen from somewhere a player could stand, once the parts in front of it
## are off: a ray from eye height hits the bolt before anything else.
func test_bolts_reachable() -> void:
	var ws = await _workshop()
	for path in YARD_CARS:
		var def: CarDef = load(path)
		var car := Car.new()
		ws.add_child(car)
		car.global_position = Vector3(0, 0, 40)
		car.build(def)
		await get_tree().physics_frame
		var order: Array = []
		var left := def.parts.duplicate()
		while not left.is_empty():
			for p in left.duplicate():
				if Array(p.requires).all(func(r): return not car.has_part(StringName(r))):
					order.append(p.id)
					left.erase(p)
			# Remove this round's parts after checking them, so blockers come off in order.
			for id in order:
				if not car.has_part(id):
					continue
				var part: Part = car.parts[id]
				for b in part.remaining_bolts():
					check(_can_see(ws, b), "%s: a bolt on the %s can be reached" % [def.id, id])
				_unbolt(part)
				if is_instance_valid(part):
					part.global_position += Vector3(0, -50, 0)
					part.freeze = true
				await get_tree().physics_frame
		car.queue_free()
	await _free(ws)


func _can_see(ws: Node, b: Bolt) -> bool:
	var space: PhysicsDirectSpaceState3D = ws.get_world_3d().direct_space_state
	var target := b.global_position + b.global_basis.y * 0.02
	for eye_h in [1.6, 1.1]:
		for i in 24:
			var a := TAU * i / 24.0
			for r in [1.0, 1.6]:
				var flat: Vector3 = Vector3(target.x, 0, target.z) + Vector3(cos(a), 0, sin(a)) * r
				var eye: Vector3 = Vector3(flat.x, eye_h, flat.z)
				# Standing spots must be outside the car's footprint.
				var l: Vector3 = b.part.car.to_local(eye) if b.part.car else eye
				var half: Dictionary = b.part.car.def.body if b.part.car else {}
				if not half.is_empty() and absf(l.x) < float(half.length) / 2 + 0.25 and absf(l.z) < float(half.width) / 2 + 0.25:
					continue
				if eye.distance_to(target) > 2.4:
					continue
				var q := PhysicsRayQueryParameters3D.create(eye, target + (target - eye).normalized() * 0.1,
					Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE | Greybox.LAYER_BOLTS)
				var hit := space.intersect_ray(q)
				if not hit.is_empty() and hit.collider == b:
					return true
	return false


# --- Quotas and shop ---------------------------------------------------------------------

func test_quota_sets() -> void:
	var areas := {}
	for q in gs.quota_sets:
		areas[q.area] = areas.get(q.area, 0) + 1
	check(areas.get("workshop", 0) == 5 and areas.get("back_lot", 0) == 5, "5 Workshop and 5 Back Lot quota sets (got %s)" % areas)
	gs.quota_index = 5
	check(gs.current_area() == "back_lot", "set 6 is the Back Lot's")
	check(gs.current_quota().tasks[0].stat == "owned.back_lot_key", "the first Back Lot task is opening it")
	for q in gs.quota_sets:
		check(Prop.lines.has(q.done_event), "Prop has lines for %s" % q.done_event)
		for t in q.tasks:
			if t.has("stretch"):
				check(Prop.lines.has(t.get("stretch_event", "stretch")), "Prop has a stretch line for %s" % t.label)


func test_stretch_targets() -> void:
	gs.quota_index = 6
	var task: Dictionary = gs.current_quota().tasks[3]
	check(gs.task_target(task) == 5000, "earn target starts at 5,000")
	check(gs.task_label(task) == "Earn $5,000 in the yard", "label shows the target (got %s)" % gs.task_label(task))
	gs.owned[&"dual_ratchets"] = 1
	gs.owned[&"gofer"] = 1
	gs.bump_stat(&"yard_crushed", 4)
	gs.bump_stat(&"owned.dual_ratchets")
	gs.bump_stat(&"owned.gofer",3)
	gs.bump_stat(&"yard_earned", 5000)
	check(gs.quota_index == 6, "hitting 5,000 doesn't finish the set: the goalposts move")
	check(gs.task_target(task) == 6000, "the target moved to 6,000")
	gs.bump_stat(&"yard_earned", 1000)
	check(gs.quota_index == 7, "the set finishes at the stretched target")


func test_shop_gating() -> void:
	var ids: Array = gs.shop_items().map(func(i): return i.id)
	check(not ids.has(&"dual_ratchets") and not ids.has(&"back_lot_key"), "no Back Lot items at the start")
	gs.quota_index = 5
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"back_lot_key"), "the key shows once the Workshop is done")
	check(not ids.has(&"dual_ratchets") and not ids.has(&"yard_gofer"), "yard items wait for the key")
	gs.owned[&"back_lot_key"] = 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"dual_ratchets") and gs.can_fit("Heavy") and gs.fleet_limit()==4, "yard items show once the key is owned")
	gs.owned[&"sack_trolley"] = 1
	gs.owned[&"flatbed_cart"] = 1
	check(gs.carry_slots() == 6, "the flatbed carries six")


# --- The area ----------------------------------------------------------------------------

## Before the key, the shelf hides the door: no look-through gap between the shelves reaches it.
func test_shelf_blocks_door() -> void:
	var ws = await _workshop()
	var door: AreaDoor = ws.passages[&"back_lot"].near_door
	check(not ws.get_node("BackLotDoorLamp/Light").visible, "the lamp over the door is dark before the key")
	var space: PhysicsDirectSpaceState3D = ws.get_world_3d().direct_space_state
	var reached := 0
	for z in [-4.4, -4.2, -4.0, -3.8, -3.6]:
		for y in [0.2, 0.8, 1.0, 1.6, 1.8, 2.4]:
			var from: Vector3 = ws.to_global(Vector3(-8.6, y, z))
			var to: Vector3 = ws.to_global(Vector3(-10.1, y, -4.0))
			var q := PhysicsRayQueryParameters3D.create(from, to, Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE | Greybox.LAYER_BOLTS, [ws.player.get_rid()])
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and hit.collider.has_meta(&"interact_target") and hit.collider.get_meta(&"interact_target") == door:
				reached += 1
	check(reached == 0, "no ray through the shelf reaches the door (%d did)" % reached)
	await _free(ws)


func test_unlock_and_travel() -> void:
	var ws = await _workshop()
	var bl: BackLot = ws.back_lot
	var shelf: Node3D = ws.get_node("PartsShelf")
	check(shelf.position == Vector3.ZERO, "the shelf covers the door at first")
	var door: AreaDoor = ws.passages[&"back_lot"].near_door
	check(door.is_locked() and door.get_prompt(ws.player) == "Locked.", "the door is locked before the key")
	door.interact(ws.player)
	check(not door.is_open, "a locked door doesn't open")
	gs.quota_index = 5
	check(door.is_locked(), "the door stays locked once the key is in the catalogue")
	gs.add_cash(500)
	ws.hud.open_shop()
	check(gs.buy(&"back_lot_key"), "can buy the key for $500")
	await get_tree().create_timer(2.0).timeout
	check(shelf.position == Vector3.ZERO, "the shelf waits until the catalogue is closed")
	check(door.is_locked(), "the door waits for the shelf")
	# Shop closed but looking away from the shelf (east, at the radio wall): it waits.
	ws.player.global_position = Vector3(-2.0, 0.05, -4.0)
	ws.player.rotation.y = -PI / 2
	ws.player.camera.rotation.x = 0.0
	ws.hud.close_shop()
	await get_tree().create_timer(3.0).timeout
	check(bl.shelf_waiting and not bl.player_sees_shelf(), "the shelf waits while the player looks away")
	check(shelf.position == Vector3.ZERO, "the shelf hasn't moved behind the player's back")
	check(door.is_locked(), "the door is still locked while the shelf waits")
	# Turn round to face it.
	ws.player.rotation.y = PI / 2
	await get_tree().create_timer(2.0).timeout
	check(not bl.shelf_waiting, "looking at the shelf starts the slide")
	check(shelf.position.z > 0.3 and shelf.position.z < 3.3, "the shelf is sliding once the player looks (z %.2f)" % shelf.position.z)
	await get_tree().create_timer(3.5).timeout
	check(shelf.position.z > 3.5, "the shelf slid aside (z %.2f)" % shelf.position.z)
	check(ws.get_node("BackLotDoorLamp/Light").visible, "the lamp over the door is on")
	check(door.get_prompt(ws.player).contains("Back Lot"), "the door offers the Back Lot")
	ws.player.global_position = ws.to_global(Vector3(-8.6, 0.05, -4.0))
	door.interact(ws.player)
	await get_tree().create_timer(AreaDoor.SWING_TIME + 0.2).timeout
	check(door.is_open, "the door swings open")
	await TestWalk.through(get_tree(), ws, ws.passages[&"back_lot"], true)
	check(bl.player_inside, "the player walked through to the Back Lot")
	check(bl.owns_point(ws.player.global_position) or BackLot.is_back_lot_point(ws.player.global_position), "the player stands in the yard")
	var we: WorldEnvironment = null
	for c in ws.get_children():
		if c is WorldEnvironment:
			we = c
	check(we.environment == bl.env, "the sky is the yard's")
	await TestWalk.through(get_tree(), ws, ws.passages[&"back_lot"], false)
	check(not bl.player_inside and we.environment != bl.env, "back in the Workshop with its own sky")
	await _free(ws)


func test_yard_strip_and_deliver() -> void:
	var ws = await _workshop()
	var bl: BackLot = ws.back_lot
	gs.owned[&"engine_hoist"] = 1
	var car: Car = bl.cars[0]
	check(car != null and car.def.id in [&"saloon", &"ute"], "yard bays hold saloons and utes")
	var removed := 0
	for _i in 30:
		for id in car.parts.keys():
			var p: Part = car.parts[id]
			if p.blocked_by().is_empty():
				_unbolt(p)
				removed += 1
	check(car.is_stripped() and car.parts.is_empty(), "the car strips completely")
	var cat := bl.get_node("cat") as Part
	check(cat != null and not cat.attached, "the catalytic converter came off loose")
	await get_tree().physics_frame
	ws.chute.consume(cat)
	check(gs.get_stat(&"yard.cats") == 1, "the Workshop Chute counts the cat for the yard")
	check(gs.get_stat(&"yard_earned") == cat.def.value, "yard earnings count the cat's value")
	await _free(ws)


func test_crane_respawn() -> void:
	var ws = await _workshop()
	var bl: BackLot = ws.back_lot
	gs.owned[&"yard_crane"] = 2
	check(is_equal_approx(bl.respawn_delay(), BackLot.RESPAWN_DELAY / 4.0), "two levels of crane priority quarter the wait")
	var car: Car = bl.cars[1]
	for _i in 30:
		for id in car.parts.keys():
			var p: Part = car.parts[id]
			if p.blocked_by().is_empty() and p.def.needs_upgrade == &"":
				_unbolt(p)
	car.crush()
	await get_tree().create_timer(1.6).timeout
	check(bl.cars[1] == null, "the bay is empty after crushing")
	check(gs.get_stat(&"yard_crushed") == 1, "yard crush counted")
	await get_tree().create_timer(bl.respawn_delay() + BackLot.DROP_TIME + 2.0).timeout
	var fresh: Car = bl.cars[1]
	check(fresh != null and fresh.visible, "the crane dropped a new car in")
	check(fresh != null and is_equal_approx(fresh.position.y, 0.0), "it landed on the ground")
	await _free(ws)


func test_fence_loop() -> void:
	var ws = await _workshop()
	var bl: BackLot = ws.back_lot
	await TestWalk.through(get_tree(), ws, ws.passages[&"back_lot"], true)
	await get_tree().create_timer(1.3).timeout
	var p: Player = ws.player
	p.global_position = bl.to_global(Vector3(BackLot.GATE_X - BackLot.LOOP_REACH - 0.5, 0.1, BackLot.LANE_Z))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var l := bl.to_local(p.global_position)
	check(absf(l.x - (BackLot.GATE_X - BackLot.LOOP_REACH - 0.5 + BackLot.LOOP_SHIFT)) < 0.5, "walking west past the reach puts you east of the gap (x %.1f)" % l.x)
	check(bl.loops == 1, "one loop counted")
	check(fmod(BackLot.LOOP_SHIFT, BackLot.PERIOD) == 0.0, "the loop shift is a whole number of pattern periods")
	check(BackLot.LOOP_REACH > float(44.0), "the gap is out of sight (past the fog) when you loop")
	# In the yard proper, nothing happens.
	p.global_position = bl.to_global(Vector3(-20, 0.1, 0))
	await get_tree().physics_frame
	check(bl.loops == 1, "no looping inside the yard")
	await _free(ws)


func test_yard_gofer() -> void:
	var ws = await _workshop()
	var bl: BackLot = ws.back_lot
	gs.owned[&"back_lot_key"] = 1
	gs.owned[&"gofer"] = 1
	gs.owned[&"gofer_speed"] = 3
	ws.sync_gofers()
	ws.player.global_position = bl.to_global(Vector3(10,.1,0))
	var yard: Array = ws.gofers
	check(yard.size() == 1 and ws.owns_point(yard[0].home), "one Yard Gofer per level, parked in the Workshop")
	var def: CarDef = load("res://data/cars/saloon.tres")
	var near := Part.create(def.get_part(&"rear_bumper"), Color.GRAY, def.id)
	near.set_meta(&"area", &"back_lot")
	ws.add_child(near)
	near.global_position = bl.to_global(Vector3(7.0, 0.3, -6.0))  # beside the north car
	near.make_loose()
	var bumper_value := near.def.value
	# A part in the Workshop waits: the Yard Gofer does the yard first.
	var far := Part.create(def.get_part(&"front_bumper"), Color.GRAY, def.id)
	ws.add_child(far)
	far.global_position = Vector3(3.0, 0.3, -2.0)
	far.make_loose()
	gs.start_shift()
	for i in 4000:
		await get_tree().physics_frame
		if gs.get_stat(&"gofer_deliveries") >= 1:
			break
	await get_tree().create_timer(0.6).timeout  # the tip into the Chute takes a moment
	check(gs.get_stat(&"gofer_deliveries") == 1, "the Yard Gofer delivered a part (got %d)" % gs.get_stat(&"gofer_deliveries"))
	check(gs.get_stat(&"yard_earned") == bumper_value, "the yard's part first, credited to the yard (yard earnings %d)" % gs.get_stat(&"yard_earned"))
	check(is_instance_valid(far) and not far.consumed, "the Workshop's part waited")
	ws.player.global_position = Vector3(0,.05,4)
	for i in 2400:
		await get_tree().physics_frame
		if ws.area_at(yard[0].global_position) == &"back_lot":
			break
	check(gs.get_stat(&"gofer_deliveries") == 1 and ws.area_at(yard[0].global_position) == &"back_lot", "returns to the latest floor even after the player leaves")
	gs.shift_active = false
	# Out of the office door and straight over to the car: no detour past it and back.
	var from := bl.to_global(BackLot.OFFICE_DOOR_IN + Vector3(2.0, 0, 0))
	var to := bl.to_global(BackLot.BAYS[0] + Vector3(-2.2, 0, 0.5))
	var r := bl.gofer_route(from, to)
	var at := from
	var direct := true
	var length := 0.0
	for q in r:
		if not GoferPaths.clear(bl.get_world_3d().direct_space_state, at, q):
			direct = false
		length += Vector2(q.x - at.x, q.z - at.z).length()
		at = q
	check(direct, "every leg of the yard route is clear of cars and walls")
	check(length < from.distance_to(to) * 1.5, "the route is close to straight (%.1f m for %.1f m)" % [length, from.distance_to(to)])
	await _free(ws)


func test_save_roundtrip() -> void:
	var path := "user://test_back_lot_save.json"
	GameState.delete_save(path)
	var ws = await _workshop()
	var bl: BackLot = ws.back_lot
	gs.quota_index = 5
	gs.owned[&"back_lot_key"] = 1
	var car: Car = bl.cars[1]
	var kind := car.def.id
	_unbolt(car.parts[&"front_bumper"])
	await TestWalk.through(get_tree(), ws, ws.passages[&"back_lot"], true)
	await get_tree().create_timer(1.3).timeout
	gs.save_game(path)
	await _free(ws)
	gs.reset()
	var ws2 = await _workshop(path)
	var bl2: BackLot = ws2.back_lot
	check(bl2.cars[1].def.id == kind, "bay 2 keeps its car type")
	check(not bl2.cars[1].has_part(&"front_bumper"), "removed parts stay removed")
	check(bl2.player_inside, "loading a save made in the yard puts you back in the yard, with its sky")
	check(ws2.get_node("PartsShelf").position.z > 3.0, "the shelf stays open")
	await _free(ws2)
	GameState.delete_save(path)


# --- Horror: the siren rule, the Overtime and scares in the yard --------------------------

## A Workshop with no automatic scares and no reload on failure, the player out in the yard.
func _yard_horror(local_pos: Vector3) -> Node:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	var bl: BackLot = ws.back_lot
	ws.player.global_position = bl.to_global(local_pos)
	bl.sync_player_area()
	await get_tree().physics_frame
	return ws


func test_siren_shelter() -> void:
	var office := BackLot.OFFICE
	var ws = await _yard_horror(Vector3(office.position.x + 2.5, 0.1, 0.8))
	var bl: BackLot = ws.back_lot
	var siren: SirenRule = ws.get_node("BackLotHorror/SirenRule")
	check(bl.is_sheltered(ws.player.global_position), "the site office is a shelter")
	check(not siren.is_exposed(), "the player in the office isn't exposed")
	siren._yard_time = 30.0
	check(siren._can_trigger(), "the siren can go off once you've been in the yard a while")
	siren._trigger()
	check(siren.active and bl.crane_locked, "siren on, the crane is the magnet's")
	siren.time_left = 0.05
	await get_tree().create_timer(SirenRule.SWEEP_TIME + 1.0).timeout
	check(failed_reasons.is_empty(), "sheltered: no failure (got %s)" % [failed_reasons])
	check(not siren.active, "the rule resolved after the sweep")
	await get_tree().create_timer(3.5).timeout
	check(not bl.crane_locked, "the crane is free again")
	# Every shelter really is under a roof.
	for sh in bl.shelters:
		check(bl.is_sheltered(sh.global_position), "%s counts as shelter" % sh.name)
	check(not bl.is_sheltered(bl.to_global(Vector3(8, 0.1, 4))), "the open yard isn't a shelter")
	await _free(ws)


func test_siren_caught_in_open() -> void:
	var ws = await _yard_horror(Vector3(9.0, 0.1, 4.0))
	var siren: SirenRule = ws.get_node("BackLotHorror/SirenRule")
	gs.start_shift()
	check(siren.is_exposed(), "out in the open yard you're exposed")
	siren._yard_time = 30.0
	siren._trigger()
	siren.time_left = 0.05
	await get_tree().create_timer(SirenRule.SWEEP_TIME + 2.5).timeout
	check(failed_reasons == ["siren"], "caught by the magnet: shift failed with reason siren (got %s)" % [failed_reasons])
	await _free(ws)


func test_overtime_in_yard() -> void:
	var ws = await _yard_horror(Vector3(9.0, 0.1, 4.0))
	var h: WorkshopHorror = ws.get_node("Horror")
	var bl: BackLot = ws.back_lot
	var sky := bl.env.background_color
	gs.start_shift()
	gs.shift_time_left = 0.01
	await get_tree().create_timer(0.2).timeout
	check(h.overtime.active, "the Overtime starts when the shift runs out in the yard")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and BackLot.is_back_lot_point(fig.global_position), "the figure comes out of the fog in the yard")
	await get_tree().create_timer(OvertimeThreat.CALL_DELAY + 3.0).timeout
	check(bl.env.background_color.v < sky.v - 0.05, "the white sky is going dark")
	h.overtime.end()
	await get_tree().create_timer(1.8).timeout
	check(bl.env.background_color.is_equal_approx(sky), "the sky comes back after clocking out")
	await _free(ws)


func test_yard_scares() -> void:
	var ws = await _yard_horror(Vector3(-10.0, 0.1, 4.0))
	var h: WorkshopHorror = ws.get_node("Horror")
	gs.day = 5
	gs.start_shift()
	check(not h.director.play(&"door_bang"), "Workshop scares don't play while you're in the yard")
	check(h.director.play(&"crane_turns"), "the crane turns on its own")
	check(h.director.play(&"far_horn"), "a horn past the fence")
	check(h.director.play(&"floodlight_flicker"), "the floodlights stutter")
	ws.player.rotation.y = deg_to_rad(130.0)
	ws.player.camera.rotation.x = 0.0
	await get_tree().process_frame
	check(not h.has_method("_audit"), "no visitor scheduler")
	check(not h.director.events.has(&"yard_glimpse"), "no competing random auditor")
	ws.player.global_position = ws.back_lot.to_global(Vector3(BackLot.GATE_X + 10.0, 0.1, BackLot.LANE_Z))
	await get_tree().physics_frame
	check(h.director.play(&"lane_footsteps"), "footsteps keep pace in the fence lane")
	await _free(ws)
