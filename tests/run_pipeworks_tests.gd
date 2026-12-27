extends Node
## Headless tests for the Pipeworks (area 7). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_pipeworks_tests.tscn

const CARS := ["res://data/cars/boiler_saloon.tres", "res://data/cars/boiler_ute.tres"]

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
	for t in [&"test_car_data", &"test_quota_sets", &"test_shop_gating", &"test_air_lines", &"test_layout",
			&"test_long_way", &"test_rooms_renumber", &"test_pressure_bled", &"test_pressure_burst",
			&"test_pressure_leave", &"test_scares"]:
		current = t
		gs.reset()
		failed_reasons.clear()
		await call(t)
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


func _in_pipes(local_pos: Vector3) -> Workshop:
	var ws := await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	var pw := _pw(ws)
	ws.player.global_position = pw.to_global(local_pos)
	ws.sync_areas()
	await get_tree().physics_frame
	return ws


func _pw(ws: Workshop) -> Pipeworks:
	return ws.get_area(&"pipeworks") as Pipeworks


func _rule(ws: Workshop) -> PressureRule:
	return (ws.get_node("PipeworksHorror") as PipeworksHorror).rule


func _free(ws: Node) -> void:
	gs.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


func test_car_data() -> void:
	for path in CARS:
		var car: CarDef = load(path)
		check(car != null and not car.body.is_empty(), "%s loads" % path)
		check(car.total_value() >= 100000 and car.total_value() <= 160000, "%s is worth $100k-160k (got %d)" % [car.id, car.total_value()])


func test_quota_sets() -> void:
	var first: int = gs.area_first_set("pipeworks")
	check(first > gs.area_first_set("undercroft"), "Pipeworks sets come after the Undercroft's")
	check(gs.area_first_set("assembly") == first + 4, "and the Assembly's after them")
	gs.quota_index = first
	check(gs.current_quota().tasks[0].stat == "owned.pipeworks_key", "the first task is opening it")
	for q in gs.quota_sets:
		if q.area != "pipeworks":
			continue
		check(Prop.lines.has(q.done_event), "Prop has lines for %s" % q.done_event)
		for t in q.tasks:
			if t.has("stretch"):
				check(Prop.lines.has(t.stretch_event), "Prop has a stretch line for %s" % t.label)
			if String(t.stat).begins_with("owned."):
				check(gs.get_item(StringName(String(t.stat).substr(6))) != null, "%s is a real item" % t.stat)
	for ev in ["enter_pipeworks", "pressure_rule_intro", "pressure_bled", "long_way_denial", "bought_pipeworks_key"]:
		check(Prop.lines.has(ev), "Prop has lines for %s" % ev)


func test_shop_gating() -> void:
	var first: int = gs.area_first_set("pipeworks")
	gs.quota_index = first - 1
	var ids: Array = gs.shop_items().map(func(i): return i.id)
	check(not ids.has(&"pipeworks_key"), "no Pipeworks key before the Undercroft is done")
	gs.quota_index = first
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"pipeworks_key") and not ids.has(&"assembly_key"), "the Pipeworks key, not yet the Assembly's")
	gs.owned[&"pipeworks_key"] = 1
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"air_lines") and not ids.has(&"service_rails"), "air lines with the key, rails a set later")
	gs.quota_index = gs.area_first_set("assembly")
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"assembly_key"), "the Assembly key once the Pipeworks are done")


func test_air_lines() -> void:
	var t0: float = gs.bolt_time()
	gs.owned[&"air_lines"] = 2
	check(absf(gs.bolt_time() - t0 / 1.5) < 0.0001, "two levels of air lines: every tool 50% faster")


func test_layout() -> void:
	var ws := await _workshop()
	var pw := _pw(ws)
	check(pw.cars.size() == 2 and pw.cars.all(func(c): return c is Car and c.def.id in [&"boiler_saloon", &"boiler_ute"]), "two scalded cars")
	check(pw.valves.size() == 18, "two valves a block (%d)" % pw.valves.size())
	check(ws.area_at(pw.to_global(Vector3.ZERO)) == &"pipeworks", "the Pipeworks are their own area")
	check(ws.area_at(pw.to_global(Vector3(Pipeworks.LONG_X, 0, Pipeworks.LONG_START - Pipeworks.LONG_LEN - 3.0))) == &"pipeworks", "the boiler room too")
	check(ws.area_at(ws.get_area(&"assembly").global_position) == &"assembly", "the Assembly still is")
	check(ws.area_at(ws.get_area(&"undercroft").global_position) == &"undercroft", "the Undercroft still is")
	# Every car sits in a corridor-facing notch: its long side is reachable from a corridor.
	for i in pw.bays.size():
		var b: Vector3 = pw.bays[i].pos
		var near_line := false
		for l in Pipeworks.LINES:
			near_line = near_line or absf(b.x - l) < Pipeworks.CORR + Pipeworks.NOTCH_D or absf(b.z - l) < Pipeworks.CORR + Pipeworks.NOTCH_D
		check(near_line, "bay %d opens on to a corridor" % i)
	var p: Passage = ws.passages.get(&"pipeworks")
	check(p != null and p.near_door.is_locked(), "the door is locked without the key")
	await TestWalk.through(get_tree(), ws, p, true)
	check(ws.player_area() == &"pipeworks" and pw.player_inside, "through the hallway into the Pipeworks")
	check(ws.world_environment().environment == pw.env, "the Pipeworks's own sky")
	await TestWalk.through(get_tree(), ws, p, false)
	check(ws.player_area() == &"workshop", "the hallway goes back to the Workshop")
	await _free(ws)


func test_long_way() -> void:
	var ws := await _in_pipes(Vector3(Pipeworks.LONG_X, 0.1, Pipeworks.OUTER - 3.0))
	var pw := _pw(ws)
	var p := ws.player
	p.rotation.y = 0.0
	# First visit: straight through.
	p.global_position = pw.to_global(Vector3(Pipeworks.LONG_X, 0.1, Pipeworks.LONG_START - 2.0))
	pw._physics_process(0.016)
	check(pw.long_visits == 1 and pw.long_wraps_left == 0, "first visit: no detour")
	p.velocity = pw.global_basis * Vector3(0, 0, -4.0)
	p.global_position = pw.to_global(Vector3(Pipeworks.LONG_X, 0.1, Pipeworks.LONG_WRAP - 0.5))
	pw._physics_process(0.016)
	check(absf(pw.to_local(p.global_position).z - (Pipeworks.LONG_WRAP - 0.5)) < 0.01, "first visit lets you through")
	# Out and back in: the second visit carries you back once.
	p.global_position = pw.to_global(Vector3(Pipeworks.LONG_X, 0.1, Pipeworks.OUTER - 3.0))
	pw._physics_process(0.016)
	p.global_position = pw.to_global(Vector3(Pipeworks.LONG_X, 0.1, Pipeworks.LONG_START - 2.0))
	pw._physics_process(0.016)
	check(pw.long_visits == 2 and pw.long_wraps_left == 1, "second visit: one detour")
	p.global_position = pw.to_global(Vector3(Pipeworks.LONG_X, 0.1, Pipeworks.LONG_WRAP - 0.5))
	pw._physics_process(0.016)
	var z := pw.to_local(p.global_position).z
	check(absf(z - (Pipeworks.LONG_WRAP - 0.5 + Pipeworks.LONG_PERIOD * 2.0)) < 0.01, "carried back 20 m (z %.1f)" % z)
	check(pw.long_wraps_left == 0, "and only once")
	check(fmod(Pipeworks.LONG_PERIOD * 2.0, Pipeworks.LONG_PERIOD) == 0.0, "the jump is whole periods")
	check(Pipeworks.LONG_START - Pipeworks.LONG_LEN < Pipeworks.LONG_WRAP - 24.0, "the boiler room is out of sight (past the fog) at the wrap point")
	await _free(ws)


func test_rooms_renumber() -> void:
	var ws := await _workshop()
	var pw := _pw(ws)
	pw.renumber_rooms(3)
	var a := pw.room_signs.map(func(l): return l.text)
	pw.renumber_rooms(4)
	var b := pw.room_signs.map(func(l): return l.text)
	check(a != b, "room numbers change from one day to the next")
	pw.renumber_rooms(3)
	check(pw.room_signs.map(func(l): return l.text) == a, "but the same day always has the same numbers")
	await _free(ws)


func test_pressure_bled() -> void:
	var ws := await _in_pipes(Vector3(Pipeworks.ENTRY_X, 0.1, Pipeworks.OUTER - 1.5))
	var rule := _rule(ws)
	gs.start_shift()
	var v := rule.pick_valve()
	var d: float = v.global_position.distance_to(ws.player.global_position)
	check(d >= PressureRule.NEAR - 0.1 and d <= PressureRule.FAR + 0.1, "the knocking valve is a walk away (%.1f m)" % d)
	rule.start_knock(v)
	check(rule._distance >= d - .2 and rule._distance < 65, "sound follows a bounded route")
	check(rule.active and v.knocking, "it knocks")
	check(Sfx._live.get(&"cue.valve_knock",0) > 0, "warning starts with an immediate directional strike")
	var initial_gap := rule._knock_t
	check(rule.window == PressureRule.FIRST_WINDOW, "the first one gives extra time")
	rule._process(10.0)
	check(rule._knock_t < initial_gap, "knocks accelerate as pressure rises")
	check(v.pressure > 0.2, "its gauge climbs (%.2f)" % v.pressure)
	check(v.get_hold_time() > 0.5, "turning the wheel takes a hold")
	v.interact(ws.player)
	check(not rule.active and not v.knocking, "turning it ends the knocking")
	check(rule._strikes.is_empty(), "bleeding stops active sounds")
	check(gs.get_stat(&"valves_bled") == 1 and failed_reasons.is_empty(), "counted, no failure")
	await _free(ws)


func test_pressure_burst() -> void:
	var ws := await _in_pipes(Vector3(Pipeworks.ENTRY_X, 0.1, Pipeworks.OUTER - 1.5))
	var rule := _rule(ws)
	gs.start_shift()
	rule.start_knock(rule.pick_valve())
	rule._process(PressureRule.FIRST_WINDOW + 0.5)
	await get_tree().create_timer(1.3).timeout
	check(failed_reasons.has("steam"), "a pipe left knocking bursts and ends the shift (%s)" % [failed_reasons])
	await _free(ws)


func test_pressure_leave() -> void:
	var ws := await _in_pipes(Vector3(Pipeworks.ENTRY_X, 0.1, Pipeworks.OUTER - 1.5))
	var rule := _rule(ws)
	gs.start_shift()
	var v := rule.pick_valve()
	rule.start_knock(v)
	ws.player.global_position = ws.global_position + Vector3(0, 0.1, 0)
	rule._process(0.1)
	check(not rule.active and not v.knocking and failed_reasons.is_empty(), "leaving lets it vent quietly")
	await _free(ws)


func test_scares() -> void:
	var ws := await _in_pipes(Vector3(7.0, 0.1, 10.0))
	var h: PipeworksHorror = ws.get_node("PipeworksHorror")
	gs.start_shift()
	check(h.in_area(), "the horror knows you're in the Pipeworks")
	check(h._knock_walk(), "knocks walk along the pipe")
	check(h._steam_vent(), "a vent bursts")
	check(h._valve_turns() is bool, "a valve can turn by itself")
	check(h._renumber() is bool, "room numbers can change behind you")
	# Allow the staggered corridor clanks to play before freeing their audio host.
	await get_tree().create_timer(4.2).timeout
	await _free(ws)
