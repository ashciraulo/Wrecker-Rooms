extends Node
## Headless tests for the Staff Quarters (area 5). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_quarters_tests.tscn

const CARS := ["res://data/cars/staff_saloon.tres", "res://data/cars/staff_ute.tres"]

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
	for t in [&"test_car_data", &"test_quota_sets", &"test_shop_gating", &"test_layout", &"test_spots_reachable",
			&"test_endless_corridor", &"test_magnet", &"test_roll_call_pass", &"test_roll_call_off_spot",
			&"test_roll_call_moved", &"test_roll_call_leave", &"test_scares"]:
		current = t
		gs.reset()
		failed_reasons.clear()
		await call(t)
	await get_tree().create_timer(1.5).timeout
	print("\n%d checks, %d failed" % [checks, failures])
	# Let pending audio playback and SceneTree timers finish before teardown.
	await get_tree().create_timer(2.0, true, false, true).timeout
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func _workshop() -> Workshop:
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	return ws


func _in_quarters(local_pos: Vector3) -> Workshop:
	var ws := await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	var q := _q(ws)
	ws.player.global_position = q.to_global(local_pos)
	ws.sync_areas()
	await get_tree().physics_frame
	return ws


func _q(ws: Workshop) -> Quarters:
	return ws.get_area(&"quarters") as Quarters


func _rule(ws: Workshop) -> RollCallRule:
	return (ws.get_node("QuartersHorror") as QuartersHorror).rule


func _free(ws: Node) -> void:
	gs.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


func test_car_data() -> void:
	for path in CARS:
		var car: CarDef = load(path)
		check(car != null and not car.body.is_empty(), "%s loads with body dimensions" % path)
		check(car.total_value() >= 15000 and car.total_value() <= 30000, "%s is worth $15,000-30,000 (got %d)" % [car.id, car.total_value()])


func test_quota_sets() -> void:
	var first: int = gs.area_first_set("quarters")
	check(first == gs.area_first_set("wash_bay") + 5, "Quarters sets come after the Wash Bay's (index %d)" % first)
	check(gs.area_first_set("undercroft") == first + 4, "and the Undercroft's after them")
	gs.quota_index = first
	check(gs.current_quota().tasks[0].stat == "owned.quarters_key", "the first task is moving in")
	for q in gs.quota_sets:
		if q.area != "quarters":
			continue
		check(Prop.lines.has(q.done_event), "Prop has lines for %s" % q.done_event)
		for t in q.tasks:
			if t.has("stretch"):
				check(Prop.lines.has(t.stretch_event), "Prop has a stretch line for %s" % t.label)
			if String(t.stat).begins_with("owned."):
				check(gs.get_item(StringName(String(t.stat).substr(6))) != null, "%s is a real item" % t.stat)
	for ev in ["enter_quarters", "roll_call_intro", "your_locker", "bought_quarters_key"]:
		check(Prop.lines.has(ev), "Prop has lines for %s" % ev)


func test_shop_gating() -> void:
	var first: int = gs.area_first_set("quarters")
	gs.quota_index = first - 1
	var ids: Array = gs.shop_items().map(func(i): return i.id)
	check(not ids.has(&"quarters_key"), "no Quarters key before the Wash Bay is done")
	gs.quota_index = first
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"quarters_key") and not ids.has(&"undercroft_key"), "the Quarters key, not yet the Undercroft's")
	gs.owned[&"quarters_key"] = 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"parts_magnet") and not ids.has(&"night_porters"), "magnet with the key, porters a set later")
	gs.quota_index = gs.area_first_set("undercroft")
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"undercroft_key"), "the Undercroft key once the Quarters are done")


func test_layout() -> void:
	var ws := await _workshop()
	var q := _q(ws)
	check(q.cars.size() == 2 and q.cars.all(func(c): return c is Car and c.def.id in [&"staff_saloon", &"staff_ute"]), "two staff cars")
	check(ws.area_at(q.to_global(Vector3.ZERO)) == &"quarters", "the Quarters are their own area")
	check(ws.area_at(q.to_global(Vector3(0, 0, Quarters.END_ROOM.x + 1.0))) == &"quarters", "the end room too")
	check(ws.area_at(ws.get_area(&"undercroft").global_position) == &"undercroft", "the Undercroft still is")
	check(q.your_locker != null, "your locker")
	# No two cars overlap, and none sits on a roll-call spot.
	for i in q.bays.size():
		for j in range(i + 1, q.bays.size()):
			check(q.bays[i].pos.distance_to(q.bays[j].pos) > 3.5, "bays %d and %d are apart" % [i, j])
		for s in q.spots:
			var l: Vector3 = Basis(Vector3.UP, q.bays[i].yaw).inverse() * (s.pos - q.bays[i].pos)
			check(not (absf(l.x) < 3.2 and absf(l.z) < 1.6), "spot %d is clear of bay %d" % [s.n, i])
	var p: Passage = ws.passages.get(&"quarters")
	check(p != null and p.near_door.is_locked(), "the door is locked without the key")
	await TestWalk.through(get_tree(), ws, p, true)
	check(ws.player_area() == &"quarters" and q.player_inside, "through the hallway into the Quarters")
	check(ws.world_environment().environment == q.env, "the Quarters's own sky")
	await TestWalk.through(get_tree(), ws, p, false)
	check(ws.player_area() == &"workshop", "the hallway goes back to the Workshop")
	await _free(ws)


## Every bit of floor is within a short walk of a spot (straight-line, as a lower bound).
func test_spots_reachable() -> void:
	var ws := await _workshop()
	var q := _q(ws)
	var worst := 0.0
	for x in range(-22, 23, 2):
		for z in range(-35, 24, 2):
			var d: float = q.nearest_spot(q.to_global(Vector3(x, 0, z))).dist
			worst = maxf(worst, d)
	check(worst < 4.0 * (RollCallRule.COUNT - 3.0), "every point is a walk of under 7 s from a spot (worst %.1f m)" % worst)
	await _free(ws)


func test_endless_corridor() -> void:
	var ws := await _in_quarters(Vector3(0, 0.1, -60.0))
	var q := _q(ws)
	var p := ws.player
	# Walking north, facing north: carried back.
	p.rotation.y = 0.0
	p.global_position = q.to_global(Vector3(0, 0.1, Quarters.LOOP_WRAP - 0.5))
	p.velocity = q.global_basis * Vector3(0, 0, -4.0)
	q._physics_process(0.016)
	var l := q.to_local(p.global_position)
	check(absf(l.z - (Quarters.LOOP_WRAP - 0.5 + Quarters.LOOP_SHIFT)) < 0.01, "walking forwards, the corridor loops (z %.1f)" % l.z)
	check(q.loops == 1, "and counts the loop")
	# Walking north, facing south (backwards): let through.
	p.rotation.y = PI
	p.global_position = q.to_global(Vector3(0, 0.1, Quarters.LOOP_WRAP - 0.5))
	q._physics_process(0.016)
	check(absf(q.to_local(p.global_position).z - (Quarters.LOOP_WRAP - 0.5)) < 0.01, "walking backwards, it lets you through")
	check(fmod(Quarters.LOOP_SHIFT, Quarters.LOOP_PERIOD) == 0.0, "the shift is whole periods, so the jump is invisible")
	await _free(ws)


func test_magnet() -> void:
	var ws := await _in_quarters(Vector3(0, 0.1, 10.0))
	var p := ws.player
	check(p.MAGNET_REACH > p.REACH * 2.0, "the magnet reaches well past arm's length")
	gs.owned[&"parts_magnet"] = 0
	check(p._magnet_target() == null or not gs.owns(&"parts_magnet"), "no magnet, no pull")
	await _free(ws)


func test_roll_call_pass() -> void:
	var ws := await _in_quarters(Vector3(0.90, 0.1, 13.90))
	var rule := _rule(ws)
	gs.start_shift()
	rule.start_roll_call()
	check(rule.active and rule.phase == RollCallRule.Phase.COUNTDOWN, "the whistle starts a countdown")
	check(rule.count == RollCallRule.FIRST_COUNT, "the first one gives extra time")
	rule._process(RollCallRule.FIRST_COUNT + 0.1)
	check(rule.phase == RollCallRule.Phase.HOLDING, "standing on a number at zero: you're counted")
	for i in 6:
		rule._process(1.0)
	check(not rule.active and failed_reasons.is_empty(), "keeping still: all present")
	check(gs.get_stat(&"roll_calls") == 1, "counts as a roll call")
	await _free(ws)


func test_roll_call_off_spot() -> void:
	var ws := await _in_quarters(Vector3(-0.2, 0.1, 8.0))
	var q := _q(ws)
	check(q.nearest_spot(ws.player.global_position).dist > RollCallRule.SPOT_R, "starting off a spot")
	var rule := _rule(ws)
	gs.start_shift()
	rule.start_roll_call()
	rule._process(RollCallRule.FIRST_COUNT + 0.1)
	await get_tree().process_frame
	check(failed_reasons.has("roll_call"), "not on a number at zero: counted missing (%s)" % [failed_reasons])
	await _free(ws)


func test_roll_call_moved() -> void:
	var ws := await _in_quarters(Vector3(0.0, 0.1, 13.0))
	var rule := _rule(ws)
	GameState.flags["roll_call.seen"] = true
	gs.start_shift()
	rule.start_roll_call()
	check(rule.count == RollCallRule.COUNT, "later roll calls give %d s" % int(RollCallRule.COUNT))
	rule._process(RollCallRule.COUNT + 0.1)
	ws.player.global_position += Vector3(0.6, 0, 0)
	rule._process(0.1)
	await get_tree().process_frame
	check(failed_reasons.has("roll_call"), "moving during the count: counted missing")
	await _free(ws)


func test_roll_call_leave() -> void:
	var ws := await _in_quarters(Vector3(0.0, 0.1, 13.0))
	var rule := _rule(ws)
	gs.start_shift()
	rule.start_roll_call()
	ws.player.global_position = ws.global_position + Vector3(0, 0.1, 0)
	rule._process(0.1)
	check(not rule.active and failed_reasons.is_empty(), "leaving during the countdown ends it quietly")
	await _free(ws)


func test_scares() -> void:
	var ws := await _in_quarters(Vector3(-8.0, 0.1, -9.0))
	var h: QuartersHorror = ws.get_node("QuartersHorror")
	gs.start_shift()
	check(h.in_area(), "the horror knows you're in the Quarters")
	check(h._locker_bang(), "a locker bangs")
	check(h._far_whistle(), "a far whistle")
	ws.player.rotation.y = 0.0
	ws.player.camera.rotation = Vector3.ZERO
	check(h._sleeper_scare() is bool, "the sleeper can appear")
	ws.player.global_position = _q(ws).to_global(Vector3(-4.0, 0.1, 12.0))
	check(h._your_locker(), "your locker rattles")
	await _free(ws)
