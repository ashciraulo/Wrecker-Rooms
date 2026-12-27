extends Node
## Headless tests for the Assembly (area 5): the line, its rule, the arms, the endings.
## Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_assembly_tests.tscn

var failures := 0
var checks := 0
var current := ""
var failed_reasons: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Prop.muted = true
	GameState.autosave_enabled = false
	GameState.shift_failed.connect(func(_d, r): failed_reasons.append(r))
	for t in [&"test_scripts_load", &"test_line_car_data", &"test_area_gating", &"test_line_rule_resolved",
			&"test_line_rule_fails", &"test_line_rule_waits_outside", &"test_endless_sets", &"test_automation_flag",
			&"test_speaker_box_strips", &"test_area_built", &"test_door_and_travel", &"test_strip_ship_and_close_gap",
			&"test_send_lever", &"test_arm_keeps_line_moving", &"test_gofer_route_avoids_cars", &"test_save_roundtrip",
			&"test_rush_in_the_world", &"test_overtime_in_assembly", &"test_scares_run", &"test_reveal",
			&"test_employee_of_the_month", &"test_clock_out_ending", &"test_takeover_ending"]:
		current = t
		GameState.reset()
		failed_reasons.clear()
		await call(t)
	await get_tree().create_timer(3.0).timeout
	print("\n%d assembly checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Index of the first Assembly quota set.
func _first_assembly_set() -> int:
	for i in GameState.quota_sets.size():
		if GameState.quota_sets[i].get("area", "") == "assembly":
			return i
	return -1


# --- A stand-in line for the rule ---------------------------------------------------------

class FakeLine extends Node3D:
	signal car_shipped(car)
	var inside := true
	var rush := false

	func is_player_inside() -> bool:
		return inside

	func set_rush(on: bool) -> void:
		rush = on

	func crusher_point() -> Vector3:
		return Vector3(5, 0, 0)


func _rule_setup() -> Array:
	var director := HorrorDirector.new()
	director.auto_scares = false
	director.failure_hold = -1.0
	add_child(director)
	var line := FakeLine.new()
	add_child(line)
	var player := Node3D.new()
	add_child(player)
	var rule := LineRule.new()
	add_child(rule)
	rule.setup(line, player)
	await get_tree().process_frame
	return [director, line, player, rule]


func _rule_free(objs: Array) -> void:
	GameState.shift_active = false
	for o in objs:
		if is_instance_valid(o):
			o.queue_free()
	await get_tree().process_frame


# --- Tests -------------------------------------------------------------------------------

func test_scripts_load() -> void:
	for p in ["res://scripts/world/assembly.gd", "res://scripts/world/assembly_line.gd",
			"res://scripts/world/finale.gd", "res://scripts/world/root_knot.gd", "res://scripts/ui/ending_screen.gd",
			"res://scripts/horror/line_rule.gd", "res://scripts/horror/assembly_horror.gd"]:
		var s: Script = load(p)
		check(s != null and s.can_instantiate(), "%s compiles" % p)


func test_line_car_data() -> void:
	for id in ["line_saloon", "line_ute"]:
		var d: CarDef = load("res://data/cars/%s.tres" % id)
		check(d != null and d.parts.size() >= 15, "%s has parts" % id)
		check(d.total_value() > 10000, "%s is worth more than a yard car ($%d)" % [id, d.total_value()])
		check(not d.body.is_empty(), "%s has a body for CarBody" % id)
		var car := Car.new()
		add_child(car)
		car.build(d)
		var line := AssemblyLine.new()
		if id == "line_ute":
			line.set_meta(&"bloom", true)
		line.infest(car)
		line.free()
		var organ := car.get_node("Prop") as PropBody
		var dims := CarBody.dims(d)
		var mount := organ.transform
		check(is_equal_approx(mount.origin.y, dims.roof + .03) and mount.basis.z.normalized().is_equal_approx(Vector3.UP), id + " growth faces up on the roof")
		check(organ.scale.x > .33, id + " crown larger than wall growth")
		var coils := organ.get_node("CabinCoils") as MeshInstance3D
		var bounds := (mount * coils.transform) * coils.get_aabb()
		check(bounds.position.z < -dims.side_z and bounds.end.z > dims.side_z and bounds.position.y < dims.belt, id + " coils reach over both rails and into cabin")
		for door_id in [&"front_door_l", &"front_door_r"]:
			var door: Part = car.parts[door_id]
			for bolt in door.remaining_bolts():
				bolt.work(1.0)
			check(not door.attached, id + " door detaches")
			door.queue_free()
		await get_tree().physics_frame
		check(is_instance_valid(organ) and organ.get_parent() == car and organ.transform == mount, id + " growth remains on stripped roof")
		car.queue_free()


func test_area_gating() -> void:
	var first := _first_assembly_set()
	check(first > 0, "assembly quota sets come after the others (first at %d)" % first)
	GameState.quota_index = first - 1
	var ids: Array = GameState.shop_items().map(func(i): return i.id)
	check(not &"assembly_key" in ids, "the key isn't for sale before the Assembly's sets")
	GameState.quota_index = first
	ids = GameState.shop_items().map(func(i): return i.id)
	check(&"assembly_key" in ids, "the key is for sale once the board reaches the Assembly")
	check(not &"line_arm" in ids, "arms need the key")
	GameState.owned[&"assembly_key"] = 1
	ids = GameState.shop_items().map(func(i): return i.id)
	check(&"line_arm" not in ids and &"line_gofer" not in ids and GameState.fleet_limit()==4, "key expands shared fleet")


func test_line_rule_resolved() -> void:
	var o := await _rule_setup()
	var line: FakeLine = o[1]
	var rule: LineRule = o[3]
	GameState.start_shift()
	rule._inside_time = 100.0
	rule.schedule_in(0.05)
	await _wait(0.2)
	check(rule.active, "a rush starts when scheduled")
	check(line.rush, "the line shows the rush")
	check(rule.needed == 1, "the first rush needs one car")
	rule._process(rule.fill_time * 0.8)
	check(rule.klaxon_on, "the klaxon sounds past the red mark")
	line.car_shipped.emit(null)
	check(not rule.active, "shipping a car ends the first rush")
	check(not line.rush, "the line calms down")
	check(failed_reasons.is_empty(), "no failure")
	await _rule_free(o)


func test_line_rule_fails() -> void:
	var o := await _rule_setup()
	var rule: LineRule = o[3]
	GameState.flags["line_rule.seen"] = true
	GameState.stats[&"line_days"] = 4
	GameState.start_shift()
	rule._inside_time = 100.0
	rule.schedule_in(0.01)
	await _wait(0.1)
	check(rule.active and rule.needed == 2, "later rushes need two cars")
	o[1].car_shipped.emit(null)
	check(rule.active and rule.backlog == 0.0, "one car isn't enough, but it takes the meter down")
	rule._process(rule.fill_time + 1.0)
	await _wait(3.0)
	check(failed_reasons.has("line"), "a full backlog ends the shift (%s)" % [failed_reasons])
	await _rule_free(o)


func test_line_rule_waits_outside() -> void:
	var o := await _rule_setup()
	var line: FakeLine = o[1]
	var rule: LineRule = o[3]
	GameState.start_shift()
	rule._inside_time = 100.0
	rule.schedule_in(0.01)
	await _wait(0.1)
	line.inside = false
	rule._process(rule.fill_time * 2.0)
	check(rule.active and rule.backlog < 0.05, "the meter doesn't fill while you're in another area")
	check(failed_reasons.is_empty(), "no failure from another area")
	GameState.clock_out()
	check(not rule.active and not line.rush, "clocking out calls off the rush")
	await _rule_free(o)


func test_endless_sets() -> void:
	var fin := Finale.new()
	add_child(fin)
	await get_tree().process_frame
	var base := GameState.quota_sets.size()
	var fi := Finale.final_index()
	check(fi == base - 1, "the final set is the last one shipped")
	GameState.quota_index = fi
	check(Finale.at_final(), "at the final set")
	GameState.quota_index = fi + 1
	GameState.stats[&"line_shipped"] = 50
	fin.ensure_endless_sets()
	check(GameState.quota_sets.size() == base + 1, "an endless set appears after the final one")
	var q := GameState.current_quota()
	check(q.get("endless", false) and q.title == Finale.ENDLESS_TITLE, "it's an OBLIGATIONS set")
	check(int(q.tasks[0].target) > 50, "its targets are ahead of where you are")
	var saved: Array = GameState.flags.endless_sets.duplicate(true)
	# A reload rebuilds the same board.
	while GameState.quota_sets.size() > base:
		GameState.quota_sets.pop_back()
	fin.ensure_endless_sets()
	check(GameState.quota_sets.size() == base + 1 and int(GameState.current_quota().tasks[0].target) == int(saved[0][0]), "reload rebuilds the same endless set")
	while GameState.quota_sets.size() > base:
		GameState.quota_sets.pop_back()
	fin.queue_free()
	await get_tree().process_frame


func test_automation_flag() -> void:
	check(not Finale.automation_complete(), "nothing automated at the start")
	for u in GameState.upgrades:
		if u.automation:
			GameState.owned[u.id] = u.max_level
	check(Finale.automation_complete(), "every automation upgrade maxed counts as full automation")
	check(is_equal_approx(Finale.automation_fraction(), 1.0), "automation fraction reads 100%")
	var ids := []
	for u in GameState.upgrades:
		if u.automation:
			ids.append(u.id)
	check(&"gofer" in ids and &"line_arm" not in ids and &"line_gofer" not in ids, "shared fleet counts as automation (%s)" % [ids])


func test_speaker_box_strips() -> void:
	var d := Finale.speaker_box_def()
	var car := Car.new()
	add_child(car)
	car.build(d)
	check(car.parts.size() == d.parts.size(), "the speaker box builds")
	var guard := 0
	while not car.is_stripped() and guard < 20:
		guard += 1
		for id in car.parts.keys():
			var p: Part = car.parts.get(id)
			if p and p.blocked_by().is_empty():
				for b in p.remaining_bolts():
					b.work(1.0)
		await get_tree().physics_frame
	check(car.is_stripped(), "every part of the speaker box can come off")
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.queue_free()
	car.queue_free()
	await get_tree().process_frame


# --- In the world ------------------------------------------------------------------------

func _workshop() -> Workshop:
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	return ws


func _free(ws: Node) -> void:
	GameState.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame
	while GameState.quota_sets.size() > 0 and GameState.quota_sets[-1].get("endless", false):
		GameState.quota_sets.pop_back()


func _asm(ws: Workshop) -> Assembly:
	return ws.get_area(&"assembly") as Assembly


func _go_in(ws: Workshop) -> void:
	var a := _asm(ws)
	ws.player.global_position = a.to_global(a.arrive_pos)
	ws.sync_areas()
	await get_tree().physics_frame


func _strip(car: Car) -> void:
	GameState.owned[&"engine_hoist"] = 1
	var guard := 0
	while not car.parts.is_empty() and guard < 40:
		guard += 1
		for id in car.parts.keys():
			var p: Part = car.parts.get(id)
			if p and p.blocked_by().is_empty():
				for b in p.remaining_bolts():
					b.work(1.0)
		await get_tree().physics_frame


func test_area_built() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	check(a != null, "the Assembly is in the world")
	check(Workshop.area_id_at(a.global_position) == &"assembly", "it's out in the Assembly's spot")
	check(a.cars.size() == 2 and a.cars.all(func(c): return c is Car), "a car at each of the two stations")
	check(a.cars.all(func(c): return c.def.id in [&"line_saloon", &"line_ute"]), "line cars only")
	check(a.cars.all(func(c): return c.get_node_or_null("Prop") is PropBody), "every car has a living aperture")
	check(a.find_children("*", "Chute", true, false).is_empty() and a.find_children("*", "TimeClock", true, false).is_empty(), "no Chute or clock on the island: everything goes back to the Workshop")
	check(a.finale != null and a.finale.screen != null, "the endings are set up")
	check(get_tree().get_nodes_in_group(&"roots").size() == 8, "one attachment in each area")
	var h := ws.get_node_or_null("AssemblyHorror") as AssemblyHorror
	check(h != null and h.rule != null, "the Assembly's horror and its rule are set up")
	check(get_tree().get_nodes_in_group(&"overtime_entries").filter(func(m): return a.is_ancestor_of(m)).size() == 4, "four Overtime entries")
	await _free(ws)


func test_door_and_travel() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	var p: Passage = ws.passages.get(&"assembly")
	check(p != null and p.near_door.is_locked(), "the hallway to the Assembly is locked until the key")
	await TestWalk.through(get_tree(), ws, p, true)
	check(ws.player_area() == &"assembly" and a.player_inside, "through the door into the Assembly")
	check(ws.world_environment().environment == a.env, "the Assembly's sky")
	await TestWalk.through(get_tree(), ws, p, false)
	check(ws.player_area() == &"workshop", "and back to the Workshop")
	await _free(ws)


func test_strip_ship_and_close_gap() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	GameState.start_shift()
	var head: Car = a.cars[0]
	var second: Car = a.cars[1]
	await _strip(head)
	check(head.is_stripped(), "the head car can be stripped")
	var cash := GameState.cash
	var shell: int = head.def.shell_value
	head.interact(ws.player)
	await _wait(1.6)
	check(GameState.get_stat(&"line_shipped") == 1, "crushing it ships it")
	check(GameState.get_stat(&"line_crushed") == 1 and GameState.get_stat(&"line_earned") >= shell, "line stats count it")
	check(GameState.cash > cash, "the shell paid")
	check(a.cars[0] == second, "the next car moved up to the head")
	await _wait(Assembly.MOVE_TIME + 0.2)
	check(second.position.distance_to(a.bays[0].pos) < 0.05, "and it's in place")
	await _wait(Assembly.ARRIVE_TIME * 1.2 + 0.8)
	check(a.cars.all(func(c): return c is Car and is_instance_valid(c)), "a new car rolled in at the back")
	check(a.cars[1].position.distance_to(a.bays[1].pos) < 0.05, "the new car reached the back station")
	await _free(ws)


func test_send_lever() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	GameState.start_shift()
	var head: Car = a.cars[0]
	var lever = a.line.get_node("SendLever")
	check(lever.get_prompt(ws.player).contains("lost"), "the lever warns that parts are lost")
	lever.interact(ws.player)
	check(GameState.get_stat(&"line_shipped") == 1 and GameState.get_stat(&"line_sent") == 1, "SEND ships the head car")
	check(a.cars[0] != head, "the head station moved on")
	check(GameState.cash == head.def.shell_value, "only the shell pays")
	await _wait(3.0)
	check(not is_instance_valid(head), "the sent car went into the crusher")
	await _free(ws)


func test_arm_keeps_line_moving() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	GameState.owned[&"engine_hoist"] = 1
	GameState.owned[&"assembly_key"] = 1
	GameState.owned[&"gofer"] = 1
	GameState.owned[&"wash_bay_key"] = 1
	GameState.cash = 1200
	ws.sync_gofers()
	GameState.fit(0, "Wreck")
	await _go_in(ws)
	GameState.start_shift()
	var unit := ws.gofers[0]
	unit._find_work()
	check(unit._car == a.cars[0], "priority goes to the Assembly head")
	for i in 2000:
		if unit.state != Gofer.State.STRIP:
			break
		unit._physics_process(.15 if not unit._path.is_empty() else 6.0)
	await _wait(1.6)
	check(GameState.get_stat(&"line_shipped") == 1, "the arm stripped and shipped the head car on its own")
	await _free(ws)


func test_gofer_route_avoids_cars() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	var from := a.to_global(Vector3(5, 0, -2.5))   # beside station 2, far side
	var to: Vector3 = ws.passages[&"assembly"].far_points()[0]
	var route := a.gofer_route(from, to)
	var prev := from
	var ok := true
	for p in route:
		for i in 10:
			var q := prev.lerp(p, i / 10.0)
			if a.is_inside_car_footprint(q):
				ok = false
		prev = p
	check(route.size() >= 2 and ok, "the Gofer crosses the belt between cars")
	GameState.owned[&"assembly_key"] = 1
	GameState.owned[&"gofer"] = 1
	ws.sync_gofers()
	check(ws.gofers.size() == 1, "one shared Gofer")
	await _free(ws)


func test_save_roundtrip() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	GameState.start_shift()
	var car: Car = a.cars[1]
	for b in car.parts[&"wheel_fl"].remaining_bolts():
		b.work(1.0)
	var kind := car.def.id
	GameState.shift_active = false
	var d := ws.get_save_state()
	check(d.has("assembly") and d.assembly.bays.size() == 2, "the Assembly saves its stations")
	await _free(ws)
	var ws2 := await _workshop()
	var a2 := _asm(ws2)
	for c in a2.cars:
		c.free()
	a2.cars.fill(null)
	a2.restore(d.assembly)
	check(a2.cars[1].def.id == kind and not a2.cars[1].has_part(&"wheel_fl"), "the car at station 2 comes back as it was")
	check(a2.cars[1].has_node("Prop"), "with its aperture")
	await _free(ws2)


func test_rush_in_the_world() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	var h: AssemblyHorror = ws.get_node("AssemblyHorror")
	await _go_in(ws)
	GameState.start_shift()
	h.rule._inside_time = 100.0
	h.rule.schedule_in(0.01)
	await _wait(0.1)
	check(h.rule.active and a.line.rush, "a rush order starts on the line")
	h.rule._process(h.rule.fill_time * 0.5)
	check(a.line._gauge_fill.scale.x > 0.4, "the gauge over the line shows the backlog")
	a.send()
	check(not h.rule.active and not a.line.rush, "sending the head car clears the first rush")
	await _free(ws)


func test_overtime_in_assembly() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	await _go_in(ws)
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.start_shift()
	GameState.shift_time_left = 0.01
	await _wait(0.2)
	check(h.overtime.active and h.overtime.clock == ws.get_node("TimeClock"), "the Overtime rings the Workshop's clock")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and a.owns_point(fig.global_position), "it walks in out of the Assembly's fog")
	ws.get_node("TimeClock").interact(ws.player)
	await get_tree().process_frame
	check(not h.overtime.active and not GameState.shift_active, "punching the clock ends it")
	await _free(ws)


func test_scares_run() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	var h: AssemblyHorror = ws.get_node("AssemblyHorror")
	GameState.owned[&"assembly_key"] = 1
	GameState.owned[&"gofer"] = 2
	ws.sync_gofers()
	for i in 2:
		ws.gofers[i].global_position = a.to_global(a.arrive_pos + Vector3.RIGHT * i)
	GameState.stats[&"line_days"] = 5
	GameState.day = 9
	await _go_in(ws)
	GameState.start_shift()
	ws.player.rotation.y = PI / 2  # looking towards -X, down the line into the fog
	for id in [&"line_stops", &"entry_horn", &"pulse", &"arms_watch", &"bloom"]:
		check(h.director.play(id), "%s runs in the Assembly" % id)
	await _wait(0.3)
	a.send()
	await _wait(Assembly.ARRIVE_TIME + 1.5)
	check(a.cars.any(func(c): return c is Car and is_instance_valid(c) and c.has_node("Prop") and c.get_node("Prop").is_in_group("bloom")), "the next aperture has grown")
	ws.player.global_position = Vector3(0, 0.05, 5)
	ws.sync_areas()
	check(not h.director.play(&"line_stops"), "Assembly scares don't play in the Workshop")
	await _free(ws)


func test_reveal() -> void:
	var ws := await _workshop()
	var h: AssemblyHorror = ws.get_node("AssemblyHorror")
	await _go_in(ws)
	var fi := Finale.final_index()
	GameState.quota_index = fi - 1
	GameState.quota_set_completed.emit(fi - 1)
	await _wait(0.2)
	check(GameState.flags.get("assembly.revealed", false), "finishing the second-to-last set plays the reveal")
	check(get_tree().paused, "reveal pauses the line")
	_asm(ws).finale.screen._close()
	await _wait(1.5)
	check(_asm(ws).line.is_processing(), "the line starts again after")
	await _free(ws)


func test_employee_of_the_month() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	var fi := Finale.final_index()
	GameState.quota_index = fi
	for t in GameState.current_quota().tasks:
		GameState.stats[StringName(t.stat)] = int(t.target) - 1
	GameState.owned[&"assembly_key"] = 1
	var last: Dictionary = GameState.current_quota().tasks[-1]
	GameState.bump_stat(StringName(last.stat), 1)
	for t in GameState.current_quota().tasks:
		if not GameState.is_task_done(t):
			GameState.bump_stat(StringName(t.stat), 1)
	await get_tree().process_frame
	check(Finale.ending_seen(&"employee"), "finishing the final set is Employee of the Month")
	check(a.finale.screen.visible, "full ending visible")
	check(GameState.current_quota().get("endless", false), "and a new obligation is on the board")
	check(not ws.player.input_enabled and get_tree().paused, "final words stop play")
	var left := GameState.shift_time_left
	var screen := a.finale.screen
	while screen._caption.visible:
		screen._next_beat()
	check(screen.is_showing and not screen._scroll,"epilogue precedes the credits")
	await _wait(.3)
	check(GameState.shift_time_left == left and get_tree().paused,"clock stays frozen during epilogue")
	a.finale.screen.skip()
	a.finale.screen._close()
	await _wait(1.5)
	check(not get_tree().paused and ws.player.input_enabled,"resume after credits")
	await _free(ws)


func test_clock_out_ending() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	GameState.quota_index = Finale.final_index()
	GameState.quota_set_completed.emit(0)
	a.finale._check_unlocks()
	check(a.finale.exit_seam == null,"sealed until all roots cut")
	for c in get_tree().get_nodes_in_group(&"roots"):
		c.interact(ws.player)
		c.interact(ws.player)
	check(GameState.get_stat(&"roots_cut") == 8,"each cut counts once")
	check(a.finale.all_roots_cut(),"every room disconnected")
	a.finale._check_unlocks()
	check(a.finale.exit_seam != null,"exit at end of walkway")
	check(a.finale.exit_seam.get_hold_time() >= 2.0, "escape needs a long hold")
	a.finale.exit_seam.interact(ws.player)
	await _wait(0.2)
	check(Finale.ending_seen(&"clock_out") and a.finale.screen.is_showing, "Clock Out plays")
	check(not ws.player.input_enabled, "the player waits for the ending")
	a.finale.screen.skip()
	a.finale.screen._close()
	await _wait(1.5)
	check(ws.player.input_enabled, "and gets control back after it")
	await _free(ws)


func test_takeover_ending() -> void:
	var ws := await _workshop()
	var a := _asm(ws)
	GameState.quota_index = Finale.final_index()
	for u in GameState.upgrades:
		if u.automation:
			GameState.owned[u.id] = u.max_level
	a.finale._check_unlocks()
	check(a.specials.has(&"speaker_box"), "full automation sends Prop's speaker box down the line")
	GameState.start_shift()
	a.send()
	await _wait(Assembly.ARRIVE_TIME * 1.3 + 1.0)
	var box: Car = null
	for c in a.cars:
		if c is Car and is_instance_valid(c) and c.def.id == &"speaker_box":
			box = c
	check(box != null, "the speaker box is on the line")
	if box:
		check(not a.send(box), "SEND cannot bypass the speaker scene")
		for arm in a.arms:
			arm.set_physics_process(false)
		var player := ws.player
		player.global_position = box.to_global(Vector3(2.1, 0.05, 0))
		ws.sync_areas()
		await _wait(0.3)
		if a.finale.screen._caption.visible:
			a.finale.screen._next_beat()
		await _wait(1.5)
		var coil: Part = box.parts[&"voice_coil"]
		check(not coil.remaining_bolts()[0].is_workable(), "the cabinet still blocks the coil")
		for id in [&"grille", &"cone", &"panel_left", &"panel_right", &"amplifier"]:
			var part: Part = box.parts[id]
			for bolt in part.remaining_bolts():
				bolt.work(1.0)
			part.queue_free()
		await _wait(0.1)
		# Aim and hold Use. Calling Bolt.work directly would bypass the player's lock checks.
		for bolt in coil.remaining_bolts():
			player.camera.look_at(bolt.global_position)
			player._update_target()
			check(player.get_target() == bolt, "the exposed coil bolt is reachable")
			Input.action_press(&"use")
			var duration := GameState.bolt_time(GameState.get_tool()) * bolt.work_factor()
			player._update_work(duration * 0.5)
			check(bolt.progress > 0 and not bolt.removed, "holding Use turns the coil bolt")
			player._update_work(duration * 0.51)
			Input.action_release(&"use")
			check(bolt.removed, "the player can remove the coil bolt")
			await _wait(0.1)
		await _wait(2.5)
		check(Finale.ending_seen(&"takeover"), "stripping it is the Hostile Takeover")
	a.finale.screen.skip()
	a.finale.screen._close()
	await _wait(1.5)
	check(not get_tree().paused and ws.player.input_enabled,"resume after credits")
	await _free(ws)
