extends Node
## Headless tests for the Wash Bay (area 3). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_wash_bay_tests.tscn

const WASH_CARS := ["res://data/cars/estate.tres", "res://data/cars/pickup.tres"]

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
	for t in [&"test_car_data", &"test_quota_sets", &"test_shop_gating", &"test_gate_and_travel",
			&"test_rust", &"test_rattle_gun_chains", &"test_arms", &"test_gofer_route", &"test_notes",
			&"test_save_roundtrip", &"test_wash_rule_out_of_lane", &"test_wash_rule_caught",
			&"test_overtime_in_wash", &"test_scares"]:
		current = t
		gs.reset()
		failed_reasons.clear()
		await call(t)
	print("\n%d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func _workshop(save_path := "") -> Workshop:
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = save_path != ""
	if save_path != "":
		ws.save_path = save_path
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	return ws


## A Workshop with no automatic scares and no reload on failure, the player in the Wash Bay.
func _in_wash(local_pos: Vector3) -> Workshop:
	var ws := await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	var wb := _wash(ws)
	ws.player.global_position = wb.to_global(local_pos)
	ws.sync_areas()
	await get_tree().physics_frame
	return ws


func _wash(ws: Workshop) -> WashBay:
	return ws.get_area(&"wash_bay") as WashBay


func _free(ws: Node) -> void:
	gs.shift_active = false
	Input.action_release(&"use")
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


# --- Data ------------------------------------------------------------------------------

func test_car_data() -> void:
	for path in WASH_CARS:
		var car: CarDef = load(path)
		check(car != null and not car.body.is_empty(), "%s loads with body dimensions" % path)
		check(car.total_value() >= 6000 and car.total_value() <= 9000, "%s is worth $6,000-9,000 (got %d)" % [car.id, car.total_value()])
		check(car.rust > 0.2 and car.rust < 0.5, "%s is rusted (%.2f)" % [car.id, car.rust])
	var ws := await _workshop()
	check(ws.car_def(&"estate").id == &"estate", "the Workshop loads area cars by id")
	check(ws.car_def(&"no_such_car").id == &"hatchback", "unknown ids fall back to the hatchback")
	await _free(ws)


func test_quota_sets() -> void:
	var first := -1
	var count := 0
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].area == "wash_bay":
			count += 1
			if first < 0:
				first = i
	check(count == 5, "five Wash Bay sets (got %d)" % count)
	check(first == gs.area_first_set("showroom") + 4, "they come straight after the Showroom's (index %d)" % first)
	gs.quota_index = first
	check(gs.current_quota().tasks[0].stat == "owned.wash_bay_key", "the first Wash Bay task is opening it")
	for q in gs.quota_sets:
		if q.area != "wash_bay":
			continue
		check(Prop.lines.has(q.done_event), "Prop has lines for %s" % q.done_event)
		for t in q.tasks:
			if t.has("stretch"):
				check(Prop.lines.has(t.stretch_event), "Prop has a stretch line for %s" % t.label)
			if String(t.stat).begins_with("owned."):
				check(gs.get_item(StringName(String(t.stat).substr(6))) != null, "%s is a real item" % t.stat)


func test_shop_gating() -> void:
	var first: int = gs.area_first_set("wash_bay")
	gs.quota_index = first - 1
	gs.owned[&"back_lot_key"] = 1
	var ids: Array = gs.shop_items().map(func(i): return i.id)
	check(not ids.has(&"wash_bay_key"), "no Wash Bay key before the Showroom is done")
	gs.quota_index = first
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"wash_bay_key"), "the key shows once the Showroom is done")
	check(not ids.has(&"angle_grinder") and not ids.has(&"wash_gofer"), "Wash Bay items wait for the key")
	gs.owned[&"wash_bay_key"] = 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"angle_grinder") and ids.has(&"wash_gofer"), "Wash Bay items show with the key")
	gs.quota_index = first + 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"rattle_gun") and ids.has(&"wash_arm"), "the rattle gun and arms come with the second set")


# --- The area ---------------------------------------------------------------------------

func test_gate_and_travel() -> void:
	var ws := await _workshop()
	var wb := _wash(ws)
	check(wb != null and wb.cars.size() == 9, "nine bays (got %d)" % (wb.cars.size() if wb else 0))
	check(wb.cars.all(func(c): return c is Car and c.def.id in [&"estate", &"pickup"]), "every bay has a Wash Bay car")
	var gate: AreaDoor = ws.back_lot.get_node("WashBayDoor")
	check(not gate.is_open(), "the gate is locked without the key")
	gs.owned[&"wash_bay_key"] = 1
	gate.interact(ws.player)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() == &"wash_bay" and wb.player_inside, "through the gate into the Wash Bay")
	check(ws.world_environment().environment == wb.env, "the Wash Bay's own sky")
	check(wb.lane_at(ws.player.global_position) == -1, "you arrive on a walkway, not in a lane")
	wb.door.interact(ws.player)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() == &"back_lot" and ws.back_lot.player_inside, "the door goes back to the yard")
	check(ws.world_environment().environment == ws.back_lot.env, "with the yard's sky")
	await _free(ws)


func _rusted_bolt(wb: WashBay) -> Bolt:
	for c in wb.cars:
		for id in c.parts:
			for b in c.parts[id].remaining_bolts():
				if b.rusted and b.is_workable():
					return b
	return null


func test_rust() -> void:
	var ws := await _in_wash(Vector3(0, 0.1, 8))
	var wb := _wash(ws)
	var total := 0
	var rusted := 0
	for c in wb.cars:
		for id in c.parts:
			for b in c.parts[id].bolts:
				total += 1
				rusted += 1 if b.rusted else 0
	var frac := float(rusted) / total
	check(frac > 0.2 and frac < 0.5, "about a third of the bolts are rusted (%.2f)" % frac)
	var b := _rusted_bolt(wb)
	check(b != null, "a workable rusted bolt to try")
	gs.start_shift()
	var p := ws.player
	check(b.needs_grinder() and p._prompt_for(b).contains("angle grinder"), "without the grinder it's rusted solid")
	p._target = b
	Input.action_press(&"use")
	p._update_work(1.0)
	check(b.progress == 0.0, "the spanner can't shift it")
	gs.owned[&"angle_grinder"] = 1
	check(not b.needs_grinder() and p._prompt_for(b).contains("Grind"), "the grinder can")
	p._update_work(1.0)
	var expect: float = 1.0 / gs.bolt_time() / Bolt.rust_factor()
	check(absf(b.progress - expect) < 0.01, "slower than a clean bolt (%.3f, want %.3f)" % [b.progress, expect])
	check(p._sparks != null and p._sparks.emitting, "sparks fly")
	var before: int = gs.get_stat(&"rust_cut")
	p._update_work(10.0)
	check(b.removed and gs.get_stat(&"rust_cut") == before + 1, "it comes off and counts as rust cut")
	gs.owned[&"grinder_discs"] = 3
	check(Bolt.rust_factor() < 1.7, "better discs cut faster (%.2f)" % Bolt.rust_factor())
	Input.action_release(&"use")
	# The same car rebuilt from a save has the same rusted bolts.
	var car: Car = wb.cars[4]
	var pattern := []
	for id in car.parts:
		for x in car.parts[id].bolts:
			pattern.append(x.rusted)
	var again := Car.new()
	wb.add_child(again)
	again.build(car.def, [], car.body_color)
	var pattern2 := []
	for id in again.parts:
		for x in again.parts[id].bolts:
			pattern2.append(x.rusted)
	check(pattern == pattern2, "rust is the same when the car is rebuilt")
	await _free(ws)


func test_rattle_gun_chains() -> void:
	var ws := await _in_wash(Vector3(0, 0.1, 8))
	var wb := _wash(ws)
	gs.owned[&"rattle_gun"] = 1
	gs.owned[&"angle_grinder"] = 1
	gs.equip(&"rattle_gun")
	check(gs.get_tool().chains and gs.get_tool().speed == 6.0, "the rattle gun is fast and chains")
	gs.start_shift()
	var car: Car = wb.cars[0]
	var wheel: Part = car.parts[&"wheel_fl"]
	var p := ws.player
	p._target = wheel.remaining_bolts()[0]
	Input.action_press(&"use")
	p._update_work(0.05)
	# Aim away: the gun carries on through the wheel's bolts by itself.
	p._target = null
	for i in 200:
		p._update_work(0.1)
		if not wheel.attached:
			break
	check(not wheel.attached, "holding the trigger took the whole wheel off")
	Input.action_release(&"use")
	p._update_work(0.1)
	check(p._chain_part == null, "letting go ends the chain")
	await _free(ws)


func test_arms() -> void:
	var ws := await _in_wash(Vector3(0, 0.1, 8))
	var wb := _wash(ws)
	gs.owned[&"wash_arm"] = 3
	wb.sync_arms()
	check(wb.arms.size() == 3, "three arms")
	for arm in wb.arms:
		check(wb.lane_at(arm.global_position) == -1, "%s stands on the walkway, out of the lane" % arm.name)
		check(not wb.is_inside_car_footprint(arm.global_position), "%s is clear of the cars" % arm.name)
	gs.start_shift()
	var arm: WreckerArm = wb.arms[1]
	var car: Car = wb.cars[1]
	for i in 400:
		if car.parts.is_empty():
			break
		arm._physics_process(WreckerArm.bolt_time() * 2.6)
	check(car.parts.is_empty(), "an arm strips a rusted car too")
	check(gs.get_stat(&"arm_bolts") >= car.def.total_bolts(), "arm bolts counted")
	await _free(ws)


func test_gofer_route() -> void:
	var ws := await _workshop()
	var wb := _wash(ws)
	var from := wb.to_global(Vector3(-13.0, 0, -12.0))
	var route := wb.gofer_route(from, wb.gofer_drop_point())
	var prev := from
	for pt in route:
		# Each leg runs along a walkway or the cross aisle: never through a car.
		for k in 20:
			var q := prev.lerp(pt, k / 20.0)
			check(not wb.is_inside_car_footprint(q), "route point %s is clear of cars" % wb.to_local(q))
		prev = pt
	check(route.back().distance_to(wb.gofer_drop_point() * Vector3(1, 0, 1)) < 0.1, "it ends at the Chute")
	await _free(ws)


func test_notes() -> void:
	var ws := await _in_wash(Vector3(0, 0.1, 8))
	var wb := _wash(ws)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var note: WorkerNote = null
	for i in 40:
		note = WorkerNote.maybe_place(wb.cars[2], rng)
		if note:
			break
	check(note != null, "notes turn up in Wash Bay cars")
	var idx := note.index
	check(not note.is_corrected() and note.lines() == WorkerNote.NOTES[idx].text, "the first read is the worker's own words")
	note.interact(ws.player)
	await get_tree().process_frame
	check(gs.get_stat(&"notes_read") == 1 and gs.flags.get("note.%d.read" % idx, false), "reading counts")
	check(get_tree().root.get_node_or_null("NoteReader") != null, "the note shows on screen")
	var again := WorkerNote.new()
	again.index = idx
	wb.cars[2].add_child(again)
	check(again.is_corrected() and again.lines() == WorkerNote.NOTES[idx].prop, "found again, Prop has corrected it")
	again.interact(ws.player)
	check(gs.get_stat(&"notes_read") == 1, "a corrected note doesn't count twice")
	var r := get_tree().root.get_node_or_null("NoteReader")
	if r:
		r.queue_free()
	await _free(ws)


func test_save_roundtrip() -> void:
	var path := "user://test_wash_save.json"
	GameState.delete_save(path)
	var ws := await _workshop()
	var wb := _wash(ws)
	gs.owned[&"back_lot_key"] = 1
	gs.owned[&"wash_bay_key"] = 1
	gs.owned[&"wash_arm"] = 2
	wb.sync_arms()
	var car: Car = wb.cars[5]
	var kind := car.def.id
	for b in car.parts[&"front_bumper"].remaining_bolts():
		b.work(1.0)
	ws.player.global_position = wb.to_global(Vector3(5.5, 0.1, 8))
	ws.sync_areas()
	gs.save_game(path)
	await _free(ws)
	gs.reset()
	var ws2 := await _workshop(path)
	var wb2 := _wash(ws2)
	check(wb2.cars[5].def.id == kind, "bay 6 keeps its car type")
	check(not wb2.cars[5].has_part(&"front_bumper"), "removed parts stay removed")
	check(wb2.arms.size() == 2, "arms come back")
	check(wb2.player_inside and ws2.world_environment().environment == wb2.env, "loading in the Wash Bay puts you back there, with its sky")
	await _free(ws2)
	GameState.delete_save(path)


# --- Horror ------------------------------------------------------------------------------

func test_wash_rule_out_of_lane() -> void:
	var ws := await _in_wash(Vector3(5.5, 0.1, -4.0))
	var wb := _wash(ws)
	var rule: WashRule = ws.get_node("WashBayHorror/WashRule")
	gs.start_shift()
	rule._inside_time = 30.0
	check(rule._can_trigger(), "a cycle can start once you've been in a while")
	rule.start_cycle(1)
	check(rule.active and rule.lane == 1, "lane 2's cycle is on")
	check(not rule.player_in_danger(), "on the walkway you're safe")
	rule.time_left = 0.05
	await get_tree().create_timer(WashRule.RUN_TIME + 0.6).timeout
	check(failed_reasons.is_empty(), "the brushes went by: no failure (got %s)" % [failed_reasons])
	check(not rule.active, "the rule resolved")
	await get_tree().create_timer(WashRule.RETURN_TIME + 0.6).timeout
	check(rule.lane == -1 and absf(wb.gantries[1].position.z - WashBay.GANTRY_PARK) < 0.01, "the gantry is parked again")
	await _free(ws)


func test_wash_rule_caught() -> void:
	var ws := await _in_wash(Vector3(0.0, 0.1, -8.6))
	var wb := _wash(ws)
	var rule: WashRule = ws.get_node("WashBayHorror/WashRule")
	gs.start_shift()
	check(wb.lane_at(ws.player.global_position) == 1, "standing in lane 2")
	rule.start_cycle(1)
	check(rule.player_in_danger(), "in the lane when the bells ring is danger")
	rule.time_left = 0.05
	await get_tree().create_timer(WashRule.RUN_TIME + 2.0).timeout
	check(failed_reasons == ["wash"], "through the wash: shift failed with reason wash (got %s)" % [failed_reasons])
	await _free(ws)


func test_overtime_in_wash() -> void:
	var ws := await _in_wash(Vector3(5.5, 0.1, 0.0))
	var wb := _wash(ws)
	var h: WorkshopHorror = ws.get_node("Horror")
	var sky := wb.env.ambient_light_energy
	gs.start_shift()
	gs.shift_time_left = 0.01
	await get_tree().create_timer(0.2).timeout
	check(h.overtime.active and h.overtime.clock == wb.clock, "the Overtime rings the Wash Bay's clock")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and Workshop.area_id_at(fig.global_position) == &"wash_bay", "the figure comes into the Wash Bay")
	check(fig != null and wb.to_local(fig.global_position).z < -15.0, "through a lane's roller door")
	await get_tree().create_timer(OvertimeThreat.CALL_DELAY + 3.0).timeout
	check(wb.env.ambient_light_energy < sky - 0.05, "the hall is going dark")
	wb.clock.interact(ws.player)
	await get_tree().create_timer(1.8).timeout
	check(not h.overtime.active and absf(wb.env.ambient_light_energy - sky) < 0.01, "clocking out brings the light back")
	await _free(ws)


func test_scares() -> void:
	var ws := await _in_wash(Vector3(-5.5, 0.1, 6.0))
	var h: WorkshopHorror = ws.get_node("Horror")
	ws.player.rotation.y = 0.0
	gs.day = 3
	for id in [&"brushes_turn", &"false_alarm", &"pool_ripple", &"echo_steps", &"wash_glimpse"]:
		check(h.director.events.has(id), "%s is registered" % id)
	check(h.director.play(&"brushes_turn"), "brushes turn")
	check(h.director.play(&"false_alarm"), "a false alarm")
	# The ripple lands at a random spot along the pool and skips spots too far away: try a few.
	var rippled := false
	for i in 6:
		rippled = rippled or h.director.play(&"pool_ripple")
	check(rippled, "something in the pool")
	check(h.director.play(&"echo_steps"), "echoing steps")
	ws.player.global_position = Vector3(0, 0.05, 5)
	ws.sync_areas()
	check(not h.director.play(&"brushes_turn"), "Wash Bay scares don't play in the Workshop")
	await get_tree().create_timer(3.0).timeout
	await _free(ws)
