extends Node
## Headless test runner. Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_tests.tscn
## (Run as a scene, not with -s, so the autoloads exist when the game scripts compile.)

var gs: Node
var failures := 0
var checks := 0
var current := ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	gs = GameState
	Prop.muted = true
	gs.autosave_enabled = false
	for t in [&"test_car_data", &"test_tools", &"test_economy", &"test_quotas",
			&"test_strip_and_deliver", &"test_dual_tool", &"test_blocked_parts", &"test_chute_catches_parts", &"test_carry_rules", &"test_hold_to_scrap", &"test_repeatable_upgrades", &"test_trolley", &"test_gofer_delivers", &"test_old_save_format", &"test_parts_pop_clear", &"test_shift_cycle", &"test_off_the_clock", &"test_powerups", &"test_failure_reload", &"test_car_shells", &"test_save_roundtrip"]:
		current = t
		gs.reset()
		await call(t)
	print("\n%d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


## A fresh Workshop with no save, already clocked in unless on_shift is false.
func _workshop(on_shift := true) -> Node:
	var ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	if on_shift:
		gs.start_shift()
	return ws


func _free(ws: Node) -> void:
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


## Unbolts every part it can, in a valid order. Returns parts detached.
func _strip(car: Car, skip_upgrade_parts := true) -> Array[Part]:
	var out: Array[Part] = []
	var guard := 0
	while guard < 50:
		guard += 1
		var did := false
		for id in car.parts.keys():
			var p: Part = car.parts[id]
			if skip_upgrade_parts and p.def.needs_upgrade != &"":
				continue
			if not p.blocked_by().is_empty():
				continue
			for b in p.remaining_bolts():
				b.work(1.0)
			out.append(p)
			did = true
		if not did:
			break
	return out


# --- Tests -------------------------------------------------------------------------

func test_car_data() -> void:
	var car: CarDef = load("res://data/cars/hatchback.tres")
	check(car.parts.size() == 18, "hatchback has 18 parts (got %d)" % car.parts.size())
	var ids := {}
	for p in car.parts:
		check(not ids.has(p.id), "part id %s is unique" % p.id)
		ids[p.id] = true
		check(p.bolts.size() > 0, "%s has bolts" % p.id)
		check(p.value > 0, "%s has a value" % p.id)
	for p in car.parts:
		for r in p.requires:
			check(ids.has(StringName(r)), "%s requires a real part (%s)" % [p.id, r])
	# No cycles: repeatedly remove parts whose requirements are met.
	var left := car.parts.duplicate()
	var gone := {}
	for _i in 20:
		for p in left.duplicate():
			if Array(p.requires).all(func(r): return gone.has(StringName(r))):
				gone[p.id] = true
				left.erase(p)
	check(left.is_empty(), "every part can be removed in some order")


func test_tools() -> void:
	check(is_equal_approx(gs.bolt_time(gs.get_tool(&"spanner")), 2.0), "spanner takes 2s a bolt")
	check(is_equal_approx(gs.bolt_time(gs.get_tool(&"ratchet")), 0.8), "ratchet takes 0.8s a bolt")
	check(gs.get_tool(&"dual_spanners").bolts_at_once == 2, "dual spanners work 2 bolts")
	check(gs.equipped == &"spanner", "start with the spanner")


func test_economy() -> void:
	gs.add_cash(100)
	check(not gs.buy(&"dual_spanners"), "can't buy dual spanners with $100")
	gs.add_cash(50)
	check(gs.buy(&"dual_spanners"), "can buy dual spanners with $150")
	check(gs.cash == 30, "cash is $30 after buying (got %d)" % gs.cash)
	check(gs.equipped == &"dual_spanners", "new tool is equipped")
	check(not gs.buy(&"dual_spanners"), "can't buy the same tool twice")
	check(gs.get_stat(&"earned") == 150, "earned counts income only")


func test_quotas() -> void:
	check(gs.quota_index == 0, "start on quota set 0")
	gs.bump_stat(&"removed.wheels", 4)
	gs.bump_stat(&"removed.doors", 1)
	check(gs.quota_index == 0, "set not done until cash goal met")
	gs.add_cash(60)
	check(gs.quota_index == 1, "set 1 completes")


func test_strip_and_deliver() -> void:
	var ws = await _workshop()
	var car: Car = ws.cars[0]
	var parts := _strip(car)
	check(parts.size() == 17, "17 parts come off without the hoist (got %d)" % parts.size())
	check(car.is_stripped(), "car counts as stripped with the engine still in")
	check(car.has_part(&"engine"), "engine stays without the hoist")
	await get_tree().physics_frame
	var value := 0
	for p in parts:
		check(not p.attached, "%s is loose" % p.def.id)
		value += p.def.value
		ws.chute.consume(p)
	check(gs.cash == value, "Chute pays part values ($%d, got $%d)" % [value, gs.cash])
	check(gs.get_stat(&"delivered.wheels") == 4, "4 wheels delivered")
	car.interact(ws.player)
	check(gs.cash == value + car.def.shell_value, "crushing pays the shell value")
	await get_tree().create_timer(Workshop.RESPAWN_DELAY + 1.6).timeout
	check(ws.cars[0] != null and ws.cars[0] != car, "a new car arrives in the bay")
	await _free(ws)


func test_dual_tool() -> void:
	var ws = await _workshop()
	gs.add_cash(500)
	gs.buy(&"dual_spanners")
	var wheel: Part = ws.cars[1].parts[&"wheel_fl"]
	var work: Array[Bolt] = ws.player.bolts_to_work(wheel.bolts[0])
	check(work.size() == 2, "dual spanners work two bolts")
	check(work[1].part == wheel, "second bolt is on the same part")
	gs.equip(&"spanner")
	check(ws.player.bolts_to_work(wheel.bolts[0]).size() == 1, "single spanner works one bolt")
	await _free(ws)


func test_blocked_parts() -> void:
	var ws = await _workshop()
	var car: Car = ws.cars[2]
	var battery: Part = car.parts[&"battery"]
	check(not battery.bolts[0].is_workable(), "battery is blocked by the bonnet")
	check(battery.blocked_by() == ["Bonnet"], "blocked_by names the bonnet")
	for b in car.parts[&"bonnet"].remaining_bolts():
		b.work(1.0)
	check(battery.bolts[0].is_workable(), "battery opens up once the bonnet is off")
	# Partial progress is kept.
	var lug: Bolt = car.parts[&"wheel_rl"].bolts[0]
	lug.work(0.4)
	lug.work(0.3)
	check(is_equal_approx(lug.progress, 0.7) and not lug.removed, "bolt progress accumulates")
	await _free(ws)


func test_save_roundtrip() -> void:
	var path := "user://test_save.json"
	var ws = await _workshop()
	var car: Car = ws.cars[1]
	for id in [&"wheel_fl", &"front_bumper", &"bonnet"]:
		for b in car.parts[id].remaining_bolts():
			b.work(1.0)
	gs.add_cash(123)
	gs.owned[&"ratchet"] = 1
	await get_tree().physics_frame
	check(gs.save_game(path), "save writes")
	await _free(ws)
	gs.reset()
	var ws2 = load("res://scenes/main.tscn").instantiate()
	ws2.save_path = path
	get_tree().root.add_child(ws2)
	get_tree().current_scene = ws2
	await get_tree().physics_frame
	check(gs.cash == 123, "cash restored (got %d)" % gs.cash)
	check(gs.owns(&"ratchet"), "owned tools restored")
	var car2: Car = ws2.cars[1]
	check(not car2.has_part(&"wheel_fl") and not car2.has_part(&"bonnet"), "removed parts stay removed")
	check(car2.has_part(&"wheel_fr"), "other parts are still on")
	check(get_tree().get_nodes_in_group(&"loose_parts").size() == 3, "3 loose parts restored (got %d)" % get_tree().get_nodes_in_group(&"loose_parts").size())
	await _free(ws2)
	gs.delete_save(path)


func test_chute_catches_parts() -> void:
	var ws = await _workshop()
	var car: CarDef = load("res://data/cars/hatchback.tres")
	var p := Part.create(car.get_part(&"front_bumper"), Color.GRAY, car.id)
	ws.add_child(p)
	p.global_position = ws.chute.mouth.global_position + Vector3.UP * 1.0
	p.make_loose()
	await get_tree().create_timer(1.5).timeout
	check(not is_instance_valid(p) or p.consumed, "a part dropped into the hopper is eaten")
	check(gs.cash == 5, "dropping a bumper in pays $5 (got %d)" % gs.cash)
	await _free(ws)


func test_carry_rules() -> void:
	var ws = await _workshop()
	var car: Car = ws.cars[0]
	_strip(car)
	await get_tree().physics_frame
	var pl: Player = ws.player
	var bumpers: Array = [car.get_parent().get_node_or_null("front_bumper"), car.get_parent().get_node_or_null("rear_bumper")]
	var wheel = car.get_parent().get_node_or_null("wheel_fl")
	check(bumpers[0] != null and wheel != null, "detached parts live in the world")
	check(pl.pick_up(bumpers[0]) and pl.pick_up(bumpers[1]), "two light parts fit in two hands")
	check(not pl.pick_up(wheel), "no room for a wheel with both hands full")
	pl.drop_one(false)
	pl.drop_one(true)
	check(pl.held.is_empty(), "drop and throw empty the hands")
	check(pl.pick_up(wheel), "a wheel takes both hands")
	pl.deposit_all(ws.chute)
	await get_tree().create_timer(0.6).timeout
	check(gs.get_stat(&"delivered.wheels") == 1, "feeding the Chute from your hands delivers")
	await _free(ws)


func test_hold_to_scrap() -> void:
	var ws = await _workshop()
	var car: Car = ws.cars[0]
	check(car.get_hold_time() == 0.0, "a full car can't be scrapped")
	_strip(car)
	check(car.get_hold_time() >= 1.0, "scrapping a stripped car needs a 1s hold")
	var pl: Player = ws.player
	pl._target = car
	pl._interact()
	check(not car.is_crushed, "a tap on E doesn't scrap the car")
	Input.action_press(&"interact")
	pl._hold_t = 0.0
	for i in 30:
		pl._target = car
		pl._update_hold(1.0 / 60.0)
	check(not car.is_crushed, "half a second isn't enough")
	Input.action_release(&"interact")
	pl._target = car
	pl._update_hold(1.0 / 60.0)
	check(pl._hold_target == null, "letting go cancels the hold")
	pl._interact()
	Input.action_press(&"interact")
	for i in 70:
		pl._target = car
		pl._update_hold(1.0 / 60.0)
	Input.action_release(&"interact")
	check(car.is_crushed, "holding for a second scraps it")
	await get_tree().create_timer(1.6).timeout
	await _free(ws)


func test_repeatable_upgrades() -> void:
	var ids: Array = gs.shop_items().map(func(i): return i.id)
	check(not ids.has(&"gofer"), "Gofers aren't in the shop at the start")
	check(not ids.has(&"engine_hoist"), "the hoist unlocks after the first quota")
	gs.quota_index = 3
	ids = gs.shop_items().map(func(i): return i.id)
	check(ids.has(&"gofer") and ids.has(&"sack_trolley"), "Gofers and the trolley unlock at quota set 4")
	check(not ids.has(&"gofer_speed"), "Gofer motors need a Gofer first")
	gs.add_cash(100000)
	var p1: int = gs.price_of(&"gofer")
	check(gs.buy(&"gofer"), "buy a Gofer")
	var p2: int = gs.price_of(&"gofer")
	check(p2 > p1, "the second Gofer costs more ($%d > $%d)" % [p2, p1])
	check(gs.level(&"gofer") == 1 and gs.shop_items().map(func(i): return i.id).has(&"gofer_speed"), "motors unlock once you own a Gofer")
	gs.buy(&"gofer")
	gs.buy(&"gofer")
	check(gs.level(&"gofer") == 3 and gs.is_maxed(&"gofer"), "Gofers max out at 3")
	check(not gs.buy(&"gofer"), "can't buy past the max")
	check(gs.get_stat(&"owned.gofer") == 3, "owned stat counts levels")


func test_trolley() -> void:
	check(gs.carry_slots() == 2, "two hands to start")
	gs.owned[&"sack_trolley"] = 1
	check(gs.carry_slots() == 4, "the trolley carries four")
	var ws = await _workshop()
	var car: Car = ws.cars[0]
	_strip(car)
	await get_tree().physics_frame
	var w := ws.get_node("wheel_fl") as Part
	var d := ws.get_node("front_door_l") as Part
	check(ws.player.pick_up(w) and ws.player.pick_up(d), "a wheel and a door fit on the trolley")
	check(ws.player.carry_speed_factor() == 1.0, "medium parts don't slow you with the trolley")
	check(ws.player.slots_free() == 0, "trolley is full")
	await _free(ws)


func test_gofer_delivers() -> void:
	var ws = await _workshop()
	gs.owned[&"gofer"] = 1
	gs.owned[&"gofer_speed"] = 3
	ws.sync_gofers()
	check(ws.gofers.size() == 1, "one Gofer per level")
	var car: CarDef = load("res://data/cars/hatchback.tres")
	var p := Part.create(car.get_part(&"rear_bumper"), Color.GRAY, car.id)
	ws.add_child(p)
	p.global_position = Vector3(3.0, 0.3, -2.0)  # between bays
	p.make_loose()
	var engine := Part.create(car.get_part(&"engine"), Color.GRAY, car.id)
	ws.add_child(engine)
	engine.global_position = Vector3(-3.0, 0.4, 2.0)
	engine.make_loose()
	await get_tree().create_timer(14.0).timeout
	check(gs.get_stat(&"gofer_deliveries") == 1, "the Gofer delivered the bumper (got %d)" % gs.get_stat(&"gofer_deliveries"))
	check(gs.cash == 5, "bumper paid $5 (got %d)" % gs.cash)
	check(is_instance_valid(engine) and not engine.consumed, "Gofers leave engines alone")
	await get_tree().create_timer(6.0).timeout
	var g: Gofer = ws.gofers[0]
	check(g.state == Gofer.State.IDLE and Vector2(g.global_position.x - g.home.x, g.global_position.z - g.home.z).length() < 0.6,
		"the Gofer drives home after a drop (%.2fm away)" % g.global_position.distance_to(g.home))
	await _free(ws)


func test_old_save_format() -> void:
	gs.from_dict({"version": 1, "cash": 50, "owned": ["spanner", "ratchet"], "equipped": "ratchet"})
	check(gs.level(&"ratchet") == 1 and gs.cash == 50, "version 1 saves (owned as a list) still load")
	var d: Dictionary = gs.to_dict()
	check(d.owned is Dictionary and d.owned.get("ratchet") == 1, "new saves store levels")


func test_parts_pop_clear() -> void:
	var ws = await _workshop()
	var car: Car = ws.cars[1]
	var parts := _strip(car)
	await get_tree().create_timer(3.0).timeout
	for p in parts:
		var pos := p.global_position
		check(pos.y > -0.01 and pos.y < 0.8, "%s rests on the floor (y=%.2f)" % [p.def.id, pos.y])
		check(not ws.is_inside_car_footprint(pos), "%s lands clear of the car where Gofers can reach it" % p.def.id)
	# A part that ends up under a car gets moved out beside it once it stops.
	var stray: Part
	for p in parts:
		if p.def.id == &"battery":
			stray = p
	stray.global_position = car.global_position + Vector3(0, 0.12, 0)
	stray.linear_velocity = Vector3.ZERO
	await get_tree().create_timer(2.5).timeout
	check(not ws.is_inside_car_footprint(stray.global_position), "a part stuck under a car is moved out beside it")
	await _free(ws)


func test_shift_cycle() -> void:
	var started := []
	var time_up := []
	var out := []
	var c1 := func(d): started.append(d)
	var c2 := func(d): time_up.append(d)
	var c3 := func(d, summary): out.append([d, summary])
	gs.shift_started.connect(c1)
	gs.shift_time_up.connect(c2)
	gs.clocked_out.connect(c3)
	check(gs.day == 1 and not gs.shift_active, "start on day 1, off the clock")
	check(is_equal_approx(gs.shift_length(), 240.0), "a shift is 4 minutes to start")
	gs.start_shift()
	check(gs.shift_active and started == [1], "clocking in starts day 1")
	gs.add_cash(40)
	gs.tick_shift(239.0)
	check(time_up.is_empty() and not gs.is_time_up(), "time isn't up before the shift ends")
	gs.tick_shift(2.0)
	gs.tick_shift(3.0)
	check(time_up == [1], "shift_time_up fires once")
	check(gs.shift_active and gs.overtime > 2.9, "the shift stays active in overtime")
	var summary: Dictionary = gs.clock_out()
	check(not gs.shift_active and gs.day == 2, "clocking out ends the day and moves to day 2")
	check(summary.earned == 40 and summary.day == 1, "summary counts the shift's earnings")
	check(out.size() == 1 and out[0][0] == 1, "clocked_out fires with the finished day")
	gs.owned[&"longer_shifts"] = 2
	check(is_equal_approx(gs.shift_length(), 360.0), "Longer shifts adds a minute a level")
	gs.shift_started.disconnect(c1)
	gs.shift_time_up.disconnect(c2)
	gs.clocked_out.disconnect(c3)


func test_off_the_clock() -> void:
	var ws = await _workshop(false)
	var car: Car = ws.cars[0]
	var bolt: Bolt = car.parts[&"wheel_fl"].bolts[0]
	ws.player._target = bolt
	check(ws.player._prompt_for(bolt).begins_with("Off the clock"), "bolts say you're off the clock")
	var clock = ws.get_node("TimeClock")
	check(clock.get_prompt(ws.player).begins_with("[E] Clock in"), "the time clock offers clock-in")
	check(ws.shop_terminal.get_prompt(ws.player).begins_with("[E]"), "the catalogue is open between shifts")
	clock.interact(ws.player)
	check(gs.shift_active, "the time clock starts the shift")
	check(not ws.shop_terminal.get_prompt(ws.player).begins_with("[E]"), "the catalogue is closed during a shift")
	check(clock.get_hold_time() > 0.0, "clocking out early needs a hold")
	gs.tick_shift(gs.shift_length() + 1.0)
	check(clock.get_hold_time() == 0.0 and clock.get_prompt(ws.player) == "[E] Clock out", "once time is up it's a tap")
	clock.interact(ws.player)
	check(not gs.shift_active and gs.day == 2, "the time clock ends the shift")
	await _free(ws)


func test_powerups() -> void:
	check(not gs.use_powerup(&"coffee"), "can't use Coffee you don't own")
	gs.owned[&"coffee"] = 1
	check(not gs.use_powerup(&"coffee"), "can't use powerups off the clock")
	gs.start_shift()
	var base: float = gs.bolt_time(gs.get_tool(&"spanner"))
	check(gs.use_powerup(&"coffee"), "use Coffee once")
	check(is_equal_approx(gs.bolt_time(gs.get_tool(&"spanner")), base / 1.5), "Coffee makes bolts 50% faster")
	check(not gs.use_powerup(&"coffee"), "only once per shift")
	gs.tick_shift(31.0)
	check(is_equal_approx(gs.bolt_time(gs.get_tool(&"spanner")), base), "Coffee wears off after 30s")
	gs.clock_out()
	gs.owned[&"coffee_duration"] = 2
	gs.owned[&"coffee_strength"] = 2
	check(is_equal_approx(gs.powerup_duration(&"coffee"), 60.0), "bigger mug lasts longer")
	check(is_equal_approx(gs.powerup_strength(&"coffee"), 2.0), "stronger brew is stronger")
	gs.start_shift()
	check(gs.use_powerup(&"coffee"), "usable again next shift")
	gs.clock_out()


func test_failure_reload() -> void:
	var path := "user://test_fail_save.json"
	gs.day = 3
	gs.cash = 100
	check(gs.save_game(path), "end-of-shift save")
	gs.start_shift()
	gs.add_cash(500)
	gs.failure_reload_delay = -1.0
	var failed := []
	var cb := func(d, r): failed.append([d, r])
	gs.shift_failed.connect(cb)
	gs.fail_shift("Caught in overtime")
	check(failed == [[3, "Caught in overtime"]], "shift_failed fires with the day and reason")
	check(not gs.shift_active, "the shift ends on failure")
	gs.reload_after_failure(path)
	var d: Dictionary = gs.load_game(path)
	check(d.day == 4 and gs.cash == 100, "reload keeps the old save's cash and adds a day (day %d, $%d)" % [d.day, gs.cash])
	gs.shift_failed.disconnect(cb)
	gs.failure_reload_delay = 3.0
	gs.delete_save(path)


## Every body's shell (with its visual dressing) closes the sides, arches, B-pillar and rear,
## so stripping parts never leaves holes that aren't meant to be there. Checks mesh bounds,
## not pixels. tools/capture_cars.tscn renders the same bodies for a visual check.
func test_car_shells() -> void:
	var dir := DirAccess.open("res://data/cars")
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var def: CarDef = load("res://data/cars/" + f)
		var car := Car.new()
		get_tree().root.add_child(car)
		car.build(def, [], def.body_color)
		var boxes: Array[AABB] = []
		_collect_aabbs(car.shell, boxes)
		var floor_top := def.shell_boxes[0].y + def.shell_boxes[1].y / 2.0
		var hw := def.shell_boxes[1].z / 2.0
		var x_min := INF
		var x_max := -INF
		for b in boxes:
			x_min = minf(x_min, b.position.x)
			x_max = maxf(x_max, b.end.x)
		var belt := INF
		var doors: Array[Vector2] = []
		var wheels: Array = []
		var has_tailgate := false
		for pd in def.parts:
			if pd.category == &"doors":
				belt = minf(belt, pd.position.y + pd.size.y / 2.0)
				doors.append(Vector2(pd.position.x - pd.size.x / 2.0, pd.position.x + pd.size.x / 2.0))
			elif pd.shape == "wheel":
				wheels.append([pd.position.x, pd.size.x / 2.0, signf(pd.position.z)])
			elif pd.id == &"tailgate":
				has_tailgate = true
		var name := String(def.id)
		var cov := func(p: Vector3, zlo: float, zhi: float) -> bool:
			for b in boxes:
				if p.x >= b.position.x - 0.01 and p.x <= b.end.x + 0.01 and p.y >= b.position.y - 0.01 and p.y <= b.end.y + 0.01 \
						and b.end.z >= zlo and b.position.z <= zhi:
					return true
			return false
		# Sides: everything that isn't a door or a wheel is body panel.
		var holes := 0
		for side in [-1.0, 1.0]:
			var zlo: float = (hw - 0.12) if side > 0 else -(hw + 0.06)
			var zhi: float = (hw + 0.06) if side > 0 else -(hw - 0.12)
			var x := x_min + 0.2
			while x < x_max - 0.2:
				var skip := false
				for d in doors:
					if x > d.x - 0.03 and x < d.y + 0.03:
						skip = true
				for w in wheels:
					if absf(x - w[0]) < w[1] + 0.12:
						skip = true
				if not skip:
					var y := floor_top + 0.06
					while y < belt - 0.2:
						if not cov.call(Vector3(x, y, 0), zlo, zhi):
							holes += 1
						y += 0.1
				x += 0.1
		check(holes == 0, "%s: no holes in the side panels (%d open points)" % [name, holes])
		# Arches: something over every wheel, at the side.
		var arches := 0
		for w in wheels:
			# Must stand proud of the body side, where it reads as an arch over the tyre.
			var z0: float = w[2] * (hw + 0.03)
			var z1: float = w[2] * (hw + 0.1)
			if cov.call(Vector3(w[0], 2.0 * w[1] + 0.04, 0), minf(z0, z1), maxf(z0, z1)):
				arches += 1
		check(arches == wheels.size(), "%s: an arch over every wheel (%d of %d)" % [name, arches, wheels.size()])
		# B-pillar: runs from the sill to the roof between front and rear doors.
		if doors.size() >= 4:
			var seam := INF
			for a in doors:
				for b in doors:
					if a.x > b.y - 0.1 and a.x < b.y + 0.1 and a != b:
						seam = (a.x + b.y) / 2.0
			for side in [-1.0, 1.0]:
				var z: float = side * (hw - 0.04)
				check(cov.call(Vector3(seam, floor_top + 0.15, 0), z - 0.05, z + 0.05) and cov.call(Vector3(seam, belt - 0.1, 0), z - 0.05, z + 0.05),
					"%s: B-pillar reaches down to the sill" % name)
		# Rear: closed between the floor and the boot once the bumper is off (a ute's tray is open).
		if not has_tailgate:
			var rear_holes := 0
			var z := -hw + 0.25
			while z < hw - 0.25:
				var y := floor_top + 0.03
				while y < belt - 0.1:
					var hit := false
					for b in boxes:
						if b.position.x <= x_min + 0.3 and b.position.y <= y and b.end.y >= y and b.position.z <= z and b.end.z >= z:
							hit = true
					if not hit:
						rear_holes += 1
					y += 0.05
				z += 0.2
			check(rear_holes == 0, "%s: rear panel closes the gap above the floor (%d open points)" % [name, rear_holes])
		car.free()


func _collect_aabbs(n: Node, out: Array[AABB]) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and c.mesh != null and not (c.material_override is StandardMaterial3D):
			out.append(c.global_transform * c.get_aabb())
		_collect_aabbs(c, out)
