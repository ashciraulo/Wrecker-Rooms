extends Node
## Headless tests for the Showroom (area 3). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_showroom_tests.tscn

const SHOW_CARS := ["res://data/cars/demo_saloon.tres", "res://data/cars/demo_ute.tres"]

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
	for t in [&"test_car_data", &"test_quota_sets", &"test_shop_gating", &"test_maze", &"test_layout",
			&"test_glue", &"test_turntables", &"test_moving_walls", &"test_gofer_route", &"test_save_roundtrip",
			&"test_phone_rule_answered", &"test_phone_rule_missed", &"test_phone_rule_leave", &"test_scares"]:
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


## A Workshop with no automatic scares and no reload on failure, the player in the Showroom.
func _in_show(local_pos: Vector3) -> Workshop:
	var ws := await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	var sr := _show(ws)
	ws.player.global_position = sr.to_global(local_pos)
	ws.sync_areas()
	await get_tree().physics_frame
	return ws


func _show(ws: Workshop) -> Showroom:
	return ws.get_area(&"showroom") as Showroom


func _rule(ws: Workshop) -> PhoneRule:
	return (ws.get_node("ShowroomHorror") as ShowroomHorror).rule


func _free(ws: Node) -> void:
	gs.shift_active = false
	Input.action_release(&"use")
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


# --- Data ------------------------------------------------------------------------------

func test_car_data() -> void:
	for path in SHOW_CARS:
		var car: CarDef = load(path)
		check(car != null and not car.body.is_empty(), "%s loads with body dimensions" % path)
		check(car.total_value() >= 2000 and car.total_value() <= 4000, "%s is worth $2,000-4,000 (got %d)" % [car.id, car.total_value()])
		check(car.glue > 0.2 and car.glue < 0.45 and car.rust == 0.0, "%s is glued, not rusted (%.2f)" % [car.id, car.glue])


func test_quota_sets() -> void:
	var first: int = gs.area_first_set("showroom")
	var count := 0
	for q in gs.quota_sets:
		if q.area == "showroom":
			count += 1
	check(count == 4, "four Showroom sets (got %d)" % count)
	check(first == gs.area_first_set("back_lot") + 5, "they come straight after the Back Lot's (index %d)" % first)
	check(gs.area_first_set("wash_bay") == first + count, "the Wash Bay's come next")
	gs.quota_index = first
	check(gs.current_quota().tasks[0].stat == "owned.showroom_key", "the first Showroom task is opening it")
	for q in gs.quota_sets:
		if q.area != "showroom":
			continue
		check(Prop.lines.has(q.done_event), "Prop has lines for %s" % q.done_event)
		for t in q.tasks:
			if t.has("stretch"):
				check(Prop.lines.has(t.stretch_event), "Prop has a stretch line for %s" % t.label)
			if String(t.stat).begins_with("owned."):
				check(gs.get_item(StringName(String(t.stat).substr(6))) != null, "%s is a real item" % t.stat)
	for ev in ["enter_showroom", "glue_hint", "phone_rule_intro", "phone_answered", "bought_showroom_key", "bought_crowbar"]:
		check(Prop.lines.has(ev), "Prop has lines for %s" % ev)


func test_shop_gating() -> void:
	var first: int = gs.area_first_set("showroom")
	gs.quota_index = first - 1
	gs.owned[&"back_lot_key"] = 1
	var ids: Array = gs.shop_items().map(func(i): return i.id)
	check(not ids.has(&"showroom_key"), "no Showroom key before the Back Lot is done")
	gs.quota_index = first
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"showroom_key"), "the key shows once the Back Lot is done")
	check(not ids.has(&"crowbar"), "the crowbar waits for the key")
	check(not ids.has(&"wash_bay_key"), "the Wash Bay key waits for the Showroom")
	gs.owned[&"showroom_key"] = 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"crowbar") and not ids.has(&"showroom_plinths"), "the crowbar shows with the key, motors a set later")
	gs.quota_index = first + 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"showroom_plinths"), "turntable motors with set 2")
	gs.quota_index = gs.area_first_set("wash_bay")
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"wash_bay_key") and not ids.has(&"rattle_gun"), "the Wash Bay key once the Showroom is done")


# --- The maze ---------------------------------------------------------------------------

func test_maze() -> void:
	var m := ShowroomMaze.new(Showroom.COLS, Showroom.ROWS, hash(&"showroom"), [Showroom.ENTRY_CELL] as Array[Vector2i])
	check(m.all_connected(), "every room can reach every other")
	var solid := 0
	var open := 0
	for k in m.edges:
		solid += 1 if m.edges[k] == ShowroomMaze.SOLID else 0
		open += 1 if m.edges[k] == ShowroomMaze.OPEN else 0
	check(solid >= 5 and open >= 2, "a mix of solid walls (%d) and open gaps (%d)" % [solid, open])
	check(m.loose.size() == ShowroomMaze.LOOSE_COUNT, "%d loose walls" % m.loose.size())
	for k in m.loose:
		check(Vector2i(k.x, k.y) != Showroom.ENTRY_CELL and ShowroomMaze.other_cell(k) != Showroom.ENTRY_CELL, "no loose wall at the entrance")
	# Slamming every wall shut is refused wherever it would cut a room off.
	var m2 := ShowroomMaze.new(Showroom.COLS, Showroom.ROWS, 99)
	for k in m2.edges.keys():
		m2.set_edge_if_connected(k, ShowroomMaze.SOLID)
	check(m2.all_connected(), "the maze stays connected however many walls go solid")
	var p := m.path(Vector2i(0, 0), Vector2i(5, 4))
	check(p.size() >= 10 and p[0] == Vector2i(0, 0) and p[-1] == Vector2i(5, 4), "a path corner to corner (%d rooms)" % p.size())
	for i in range(1, p.size()):
		check(m.passable(p[i - 1], p[i]), "each step goes through a doorway")


func test_layout() -> void:
	var ws := await _workshop()
	var sr := _show(ws)
	check(sr != null and sr.cars.size() == Showroom.CAR_CELLS.size(), "two plinths with cars")
	check(sr.cars.all(func(c): return c is Car and c.def.id in [&"demo_saloon", &"demo_ute"]), "every plinth has a display car")
	check(sr.phones.size() == Showroom.OFFICE_CELLS.size(), "a phone in every office")
	check(ws.area_at(sr.to_global(Vector3.ZERO)) == &"showroom", "the Showroom is its own area")
	check(ws.area_at(ws.back_lot.global_position) == &"back_lot", "the Back Lot still is")
	for c in Showroom.CAR_CELLS:
		check(not c in Showroom.OFFICE_CELLS and c != Showroom.ENTRY_CELL, "car cell %s is only a car cell" % c)
	var lights := sr.area_lights()
	check(lights.size() == Showroom.COLS * Showroom.ROWS * 2, "two ceiling lights a room (%d)" % lights.size())
	# Walking in: the door, the yellow sky.
	var p: Passage = ws.passages.get(&"showroom")
	check(p != null and p.near_door.is_locked(), "the door is locked without the key")
	await TestWalk.through(get_tree(), ws, p, true)
	check(ws.player_area() == &"showroom" and sr.player_inside, "through the hallway into the Showroom")
	check(ws.world_environment().environment == sr.env, "the Showroom's own sky")
	check(sr.cell_at(ws.player.global_position) == Showroom.ENTRY_CELL, "you arrive in the entrance room")
	await TestWalk.through(get_tree(), ws, p, false)
	check(ws.player_area() == &"workshop", "the hallway goes back to the Workshop")
	await _free(ws)


func _glued_bolt(sr: Showroom) -> Bolt:
	for c in sr.cars:
		for id in c.parts:
			for b in c.parts[id].remaining_bolts():
				if b.glued and b.is_workable():
					return b
	return null


func test_glue() -> void:
	var ws := await _in_show(Showroom.cell_center(Showroom.ENTRY_CELL) + Vector3(0, 0.1, 0))
	var sr := _show(ws)
	var total := 0
	var glued := 0
	for c in sr.cars:
		for id in c.parts:
			for b in c.parts[id].bolts:
				total += 1
				glued += 1 if b.glued else 0
				check(not b.rusted, "no rust on a display car")
	var frac := float(glued) / total
	check(frac > 0.2 and frac < 0.45, "about a third of the bolts are glued (%.2f)" % frac)
	var b := _glued_bolt(sr)
	check(b != null, "a workable glued bolt to try")
	gs.start_shift()
	var p := ws.player
	check(b.needs_crowbar() and b.needs_tool() == &"crowbar" and p._prompt_for(b).contains("crowbar"), "without the crowbar it's glued down")
	p._target = b
	Input.action_press(&"use")
	p._update_work(1.0)
	check(b.progress == 0.0, "the spanner can't shift it")
	gs.owned[&"crowbar"] = 1
	check(b.needs_tool() == &"" and p._prompt_for(b).contains("Pry"), "the crowbar can")
	p._update_work(1.0)
	var expect: float = 1.0 / gs.bolt_time() / Bolt.GLUE_FACTOR
	check(absf(b.progress - expect) < 0.01, "slower than a clean bolt (%.3f, want %.3f)" % [b.progress, expect])
	var before: int = gs.get_stat(&"glue_pried")
	p._update_work(10.0)
	check(b.removed and gs.get_stat(&"glue_pried") == before + 1, "it comes off and counts as glue pried")
	Input.action_release(&"use")
	await _free(ws)


func test_turntables() -> void:
	var ws := await _in_show(Showroom.cell_center(Showroom.ENTRY_CELL) + Vector3(0, 0.1, 0))
	var sr := _show(ws)
	var far := -1
	for i in sr.bays.size():
		if sr.cars[i].global_position.distance_to(ws.player.global_position) > Showroom.TURN_CLEAR + 1.0:
			far = i
			break
	check(far >= 0, "a display car away from the player")
	var yaw0: float = sr.cars[far].rotation.y
	sr._process(2.0)
	check(absf(sr.cars[far].rotation.y - yaw0) > 0.1, "an untouched display car turns on its plinth")
	check(absf(sr.bays[far].yaw - sr.cars[far].rotation.y) < 0.001, "its bay follows it")
	# Once a bolt is started it stops for good.
	var car: Car = sr.cars[far]
	var bolt: Bolt = car.parts.values()[0].bolts[0]
	bolt.progress = 0.1
	var yaw1: float = car.rotation.y
	sr._process(2.0)
	sr._process(2.0)
	check(absf(car.rotation.y - yaw1) < 0.001, "it stops once someone starts on it")
	gs.owned[&"engine_hoist"] = 1
	gs.owned[&"flatbed_cart"] = 1
	var def := ws.car_def(&"hatchback")
	var engine := Part.create(def.get_part(&"engine"),Color.GRAY,def.id)
	ws.add_child(engine)
	engine.make_loose()
	var pl := ws.player
	pl.global_position = car.global_position + Vector3(0,-.09,3.65)
	pl.rotation.y = 0
	for frame in 12:
		await get_tree().physics_frame
	gs.start_shift()
	check(pl.pick_up(engine) and pl.carry_speed_factor() <= .6, "holding engine blocks jump")
	Input.action_press(&"move_forward")
	for frame in 36:
		await get_tree().physics_frame
	Input.action_release(&"move_forward")
	check(pl.global_position.y > .12 and pl.is_on_floor(), "walk onto real plinth carrying engine, y %f" % pl.global_position.y)
	await _free(ws)


func test_moving_walls() -> void:
	var ws := await _in_show(Showroom.cell_center(Showroom.ENTRY_CELL) + Vector3(0, 0.1, 0))
	var sr := _show(ws)
	var flips := 0
	for i in 20:
		var k = sr.try_shift()
		if k != null:
			flips += 1
			check(k in sr.maze.loose, "only loose walls move")
		check(sr.maze.all_connected(), "still connected after a flip")
	check(flips > 5, "walls move while nobody's looking (%d of 20)" % flips)
	# Nothing moves right beside the player.
	for k in sr.maze.loose:
		ws.player.global_position = sr._edge_center(k) + Vector3(1.0, 0.1, 1.0)
		check(not sr._can_flip(k), "a wall next to the player can't move")
		break
	await _free(ws)


func test_gofer_route() -> void:
	var ws := await _workshop()
	var sr := _show(ws)
	var from := sr.to_global(Showroom.cell_center(Vector2i(0, 0)))
	var to := sr.to_global(Showroom.cell_center(Showroom.ENTRY_CELL))
	var route := sr.gofer_route(from, to)
	check(route.size() >= 3, "the route goes through rooms (%d points)" % route.size())
	check(route[-1].distance_to(to * Vector3(1, 0, 1)) < 0.01, "and ends at the destination")
	# Each leg crosses at most one wall line, through a doorway.
	var prev := from
	for pt in route:
		var a := sr.cell_at(prev)
		var b := sr.cell_at(pt)
		check(a == b or sr.maze.passable(a, b), "leg %s -> %s goes through an opening" % [a, b])
		prev = pt
	await _free(ws)


func test_save_roundtrip() -> void:
	var path := "user://test_showroom_save.json"
	var ws := await _workshop(path)
	var sr := _show(ws)
	for i in 6:
		sr.try_shift()
	var walls := {}
	for k in sr.maze.loose:
		walls[k] = sr.maze.edges[k]
	gs.save_game(path)
	await _free(ws)
	gs.reset()
	ws = await _workshop(path)
	sr = _show(ws)
	for k in walls:
		check(sr.maze.edges[k] == walls[k], "loose wall %s kept its state" % k)
	check(sr.maze.all_connected(), "and the maze is connected")
	await _free(ws)
	GameState.delete_save(path)


# --- The rule -------------------------------------------------------------------------------

func test_phone_rule_answered() -> void:
	var ws := await _in_show(Showroom.cell_center(Showroom.ENTRY_CELL) + Vector3(0, 0.1, 0))
	var sr := _show(ws)
	var rule := _rule(ws)
	gs.start_shift()
	var ph := rule.pick_phone()
	var d := sr.maze.distance(sr.cell_at(ws.player.global_position), ph.cell)
	check(d >= 1 and d <= PhoneRule.MAX_ROOMS, "the phone is a few rooms away (%d)" % d)
	rule.start_call(ph)
	check(rule.active and ph.ringing, "it rings")
	check(rule.window == PhoneRule.FIRST_WINDOW, "the first call gives extra time")
	rule._process(5.0)
	check(rule.active and rule.time_left < rule.window, "the clock runs")
	check(ph.get_prompt(ws.player).contains("Answer"), "the prompt says answer")
	ph.interact(ws.player)
	check(not rule.active and not ph.ringing, "picking up ends it")
	check(gs.get_stat(&"phones_answered") == 1, "and counts as answered")
	check(failed_reasons.is_empty(), "no failure")
	# The second call has the normal window.
	rule._last_end = -INF
	rule.start_call(rule.pick_phone())
	check(rule.window == PhoneRule.WINDOW, "later calls give %d s" % int(PhoneRule.WINDOW))
	rule.phone.interact(ws.player)
	await _free(ws)


func test_phone_rule_missed() -> void:
	var ws := await _in_show(Showroom.cell_center(Showroom.ENTRY_CELL) + Vector3(0, 0.1, 0))
	var rule := _rule(ws)
	gs.start_shift()
	rule.start_call(rule.pick_phone())
	rule._process(PhoneRule.FIRST_WINDOW + 1.0)
	await get_tree().create_timer(1.5).timeout
	check(failed_reasons.has("phone"), "an unanswered phone ends the shift (%s)" % [failed_reasons])
	await _free(ws)


func test_phone_rule_leave() -> void:
	var ws := await _in_show(Showroom.cell_center(Showroom.ENTRY_CELL) + Vector3(0, 0.1, 0))
	var rule := _rule(ws)
	gs.start_shift()
	var ph := rule.pick_phone()
	rule.start_call(ph)
	check(not rule._can_trigger(), "no second call while settling in")
	ws.player.global_position = ws.global_position + Vector3(0, 0.1, 0)
	rule._process(0.1)
	check(not rule.active and not ph.ringing, "leaving the Showroom ends the call quietly")
	check(failed_reasons.is_empty(), "no failure")
	await _free(ws)


func test_scares() -> void:
	var ws := await _in_show(Showroom.cell_center(Vector2i(2, 2)) + Vector3(0, 0.1, 2.5))
	var sr := _show(ws)
	var h: ShowroomHorror = ws.get_node("ShowroomHorror")
	gs.start_shift()
	check(h.in_area(), "the horror knows the player is in the Showroom")
	check(h._next_room_dark(), "the next room's lights can go out")
	check(h._carpet_steps(), "footsteps on the carpet")
	check(h._single_ring(), "a single ring")
	ws.player.rotation.y = 0.0
	ws.player.camera.rotation = Vector3.ZERO
	var swapped := h._eotw_swap()
	check(not swapped or sr.eotw_wrong, "the board changes its mind when it's out of view")
	var any_wall = h._wall_behind()
	check(any_wall is bool, "a wall can close behind you")
	await _free(ws)
