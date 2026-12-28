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
	for t in [&"test_wrecker_backlog", &"test_fleet", &"test_car_data", &"test_tools", &"test_economy", &"test_quotas",
			&"test_strip_and_deliver", &"test_dual_tool", &"test_blocked_parts", &"test_chute_catches_parts", &"test_carry_rules", &"test_hold_to_scrap", &"test_repeatable_upgrades", &"test_trolley", &"test_gofer_delivers", &"test_old_save_format", &"test_parts_pop_clear", &"test_shift_cycle", &"test_off_the_clock", &"test_powerups", &"test_failure_reload", &"test_car_shells", &"test_easy_pickups", &"test_no_wobble", &"test_save_roundtrip", &"test_catalogue_tabs", &"test_summary", &"test_prop_waits_for_catalogue", &"test_prop_area_lines"]:
		current = t
		gs.reset()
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
	gs.add_cash(290)
	check(gs.buy(&"dual_spanners"), "can buy dual spanners with $390")
	check(gs.cash == 250, "cash is $250 after buying (got %d)" % gs.cash)
	check(gs.equipped == &"dual_spanners", "new tool is equipped")
	check(not gs.buy(&"dual_spanners"), "can't buy the same tool twice")
	check(gs.get_stat(&"earned") == 390, "earned counts income only")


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
	check(gs.level(&"gofer") == 2 and gs.is_maxed(&"gofer"), "Gofers max out at 2")
	check(not gs.buy(&"gofer"), "can't buy past the max")
	check(gs.get_stat(&"owned.gofer") == 2, "owned stat counts levels")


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


## A loose part from the hatchback, frozen in mid-air well above the room so nothing else is near.
func _floating_part(ws: Node, id: StringName, at: Vector3) -> Part:
	var cd: CarDef = load("res://data/cars/hatchback.tres")
	var p := Part.create(cd.get_part(id), Color(0.5, 0.2, 0.2), &"hatchback")
	ws.add_child(p)
	p.make_loose()
	p.freeze = true
	p.global_position = at
	return p


## Points the player's camera from `from` at `target` and refreshes what it is aiming at.
func _aim(pl: Player, from: Vector3, target: Vector3) -> Object:
	pl.camera.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(target, Vector3.UP if absf((target - from).normalized().y) < 0.99 else Vector3.FORWARD)
	pl._update_target()
	return pl.get_target()


func test_easy_pickups() -> void:
	var ws = await _workshop()
	var pl: Player = ws.player
	var door := _floating_part(ws, &"front_door_l", Vector3(0, 20, 0))
	var hatch := _floating_part(ws, &"boot_lid", Vector3(0, 20, 6))
	var battery := _floating_part(ws, &"battery", Vector3(6, 20, 0))
	var exhaust := _floating_part(ws, &"exhaust", Vector3(6, 20, 6))
	await get_tree().physics_frame
	await get_tree().physics_frame
	for p in [door, hatch]:
		var glass: MeshInstance3D = null
		for c in p.get_children():
			if c is MeshInstance3D and c.material_override == PartLook.glass():
				glass = c
		check(glass != null, "%s has glass" % p.def.id)
		if glass:
			var centre := glass.global_transform * glass.get_aabb().get_center()
			# Aim at the glass from the side the glass faces, well away from the metal panel.
			var normal: Vector3 = (p.global_basis * (Vector3(0, 0, 1) if p == door else Vector3(-1, 0, 0))).normalized()
			check(_aim(pl, centre + normal * 1.5, centre) == p, "aiming at the %s glass targets it" % p.def.id)
			check(pl._prompt_for(p).begins_with("[E] Pick up"), "and offers to pick it up")
	# A near miss on a small part still finds it.
	var side := Vector3(0, 0, 0.1 + battery.def.size.z * 0.5)
	check(_aim(pl, battery.global_position + Vector3(-1.5, 0, 0) + side, battery.global_position + side) == battery, "a near miss on the battery still targets it")
	check(_aim(pl, battery.global_position + Vector3(-1.5, 0, 0) + Vector3(0, 0, 0.6), battery.global_position + Vector3(0, 0, 0.6)) == null, "a clear miss targets nothing")
	# The exhaust carries a muffler with collision, about twice the pipe's height.
	var tallest := 0.0
	for c in exhaust.get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D:
			tallest = maxf(tallest, c.shape.size.y)
	check(tallest > exhaust.def.size.y * 1.5, "the exhaust has a muffler you can grab")
	var muffler_top := Vector3(exhaust.def.size.x * 0.12, 0, 0)
	check(_aim(pl, exhaust.to_global(muffler_top) + Vector3(0, 1.5, 0), exhaust.to_global(muffler_top)) == exhaust, "aiming at the muffler targets the exhaust")
	await _free(ws)


func test_no_wobble() -> void:
	var src := FileAccess.get_file_as_string("res://shaders/ps1_surface.gdshader")
	check(not src.contains("ps1_snap") and not src.contains("POSITION"), "the surface shader no longer snaps vertices")
	check(not ProjectSettings.has_setting("shader_globals/ps1_snap"), "the ps1_snap global is gone")
	await get_tree().process_frame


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
	gs.play_time += gs.shift_length() + 1.0
	check(clock.get_hold_time() == 0.0 and clock.get_prompt(ws.player) == "[E] Clock out", "once time is up it's a tap")
	clock.interact(ws.player)
	check(not gs.shift_active and gs.day == 2, "the time clock ends the shift")
	clock.interact(ws.player)
	check(not gs.shift_active, "double tap cannot restart the shift")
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


## Every body closes its sides, has open wheel cutouts with arch lips, a B-pillar down to the
## sill and a closed rear, so stripping parts never shows holes that aren't meant to be there.
## Casts rays at the visible shell meshes (glass excluded). tools/capture_cars.tscn renders
## the same bodies for a visual check.
func test_car_shells() -> void:
	var dir := DirAccess.open("res://data/cars")
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var def: CarDef = load("res://data/cars/" + f)
		check(not def.body.is_empty(), "%s has body dimensions" % def.id)
		if def.body.is_empty():
			continue
		var car := Car.new()
		get_tree().root.add_child(car)
		car.build(def, [], def.body_color)
		var tris := PackedVector3Array()
		_collect_tris(car.shell, tris)
		var d := CarBody.dims(def)
		var name := String(def.id)
		var sz := d.side_z
		# First visible hit of a ray along `dir` from `from`, or null. Back faces are skipped the
		# way the renderer culls them (Godot front faces are clockwise), so a panel wound
		# inside-out counts as a hole instead of passing.
		var hit := func(from: Vector3, dir: Vector3) -> Variant:
			var best: Variant = null
			var best_t := INF
			for i in range(0, tris.size(), 3):
				var front := (tris[i + 2] - tris[i]).cross(tris[i + 1] - tris[i])
				if front.dot(dir) >= 0.0:
					continue
				var h = Geometry3D.ray_intersects_triangle(from, dir, tris[i], tris[i + 1], tris[i + 2])
				if h != null and (h - from).length() < best_t:
					best_t = (h - from).length()
					best = h
			return best
		# Side at (x, y) on `side` is closed if a ray from outside hits within the body band.
		var side_closed := func(x: float, y: float, side: float, depth: float) -> bool:
			var h = hit.call(Vector3(x, y, side * 4.0), Vector3(0, 0, -side))
			return h != null and absf(h.z) >= sz - depth
		# Sides: everything that isn't a door or a wheel cutout is body panel.
		var holes := 0
		for side in [-1.0, 1.0]:
			var x := d.tail + 0.05
			while x < d.nose - 0.05:
				var skip := false
				for dr in d.doors:
					if x > dr.x - 0.03 and x < dr.y + 0.03:
						skip = true
				for wx in [d.wb, -d.wb]:
					if absf(x - wx) < d.arch_r + 0.08:
						skip = true
				if not skip:
					var y := d.sill_y + 0.04
					var top := d.belt - (0.15 if d.style == "ute" else 0.04)
					while y < top:
						if not side_closed.call(x, y, side, 0.02):
							holes += 1
						y += 0.08
				x += 0.08
		check(holes == 0, "%s: no holes in the side panels (%d open points)" % [name, holes])
		# Quarter panels sit flush with the doors, not set back behind them.
		for p in def.parts:
			if p.category == &"doors":
				var face := absf(p.position.z) + p.size.z / 2
				check(absf(face - sz) < 0.015, "%s: %s face %.3f is flush with the quarter panels %.3f" % [name, p.id, face, sz])
		# Wheel cutouts: open at the body side around the tyre, with a lip proud of the panel above.
		var shut := 0
		var lips := 0
		for wx in [d.wb, -d.wb]:
			for side in [-1.0, 1.0]:
				# Points inside the cutout above the floor pan (the floor's edge runs through the hubs).
				var fy := d.floor_top + 0.04
				for p in [Vector2(wx, maxf(d.wr * 1.4, fy)), Vector2(wx - d.wr * 0.75, fy), Vector2(wx + d.wr * 0.75, fy), Vector2(wx, d.wr * 1.9)]:
					if side_closed.call(p.x, p.y, side, 0.12):
						shut += 1
				var h = hit.call(Vector3(wx, d.wr + d.arch_r + 0.02, side * 4.0), Vector3(0, 0, -side))
				if h != null and absf(h.z) > sz + 0.01:
					lips += 1
		check(shut == 0, "%s: wheel cutouts are open, no panel over the tyres (%d closed points)" % [name, shut])
		check(lips == 4, "%s: an arch lip over every wheel (%d of 4)" % [name, lips])
		# B-pillar from the sill to the roof between two doors.
		if d.doors.size() >= 2:
			var seam: float = (d.doors[0].x + d.doors[1].y) / 2
			for side in [-1.0, 1.0]:
				check(side_closed.call(seam, d.floor_top + 0.1, side, 0.1) and side_closed.call(seam, d.belt + 0.2, side, 0.1),
					"%s: B-pillar runs from the sill to the roof" % name)
		# Rear: closed from the floor up, below any hatch or tailgate opening.
		var rear_holes := 0
		var z := -sz + 0.2
		while z < sz - 0.2:
			var y := d.sill_y + 0.04
			while y < minf(d.belt - 0.05, d.rear_open_y - 0.02):
				var h = hit.call(Vector3(d.tail - 3.0, y, z), Vector3.RIGHT)
				if h == null or h.x > d.tail + 0.3:
					rear_holes += 1
				y += 0.06
			z += 0.2
		check(rear_holes == 0, "%s: rear panel is closed above the floor (%d open points)" % [name, rear_holes])
		car.free()


func _collect_tris(n: Node, out: PackedVector3Array) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and c.mesh != null and not (c.material_override is StandardMaterial3D):
			var xf: Transform3D = c.global_transform
			for v in c.mesh.get_faces():
				out.append(xf * v)
		_collect_tris(c, out)


func test_catalogue_tabs() -> void:
	for u in gs.upgrades:
		check(Catalogue.TABS.has(u.shop_tab), "%s has a catalogue tab" % u.id)
		check(Catalogue.GROUPS.get(u.shop_tab, []).has(u.shop_group), "%s has a group in its tab (%s)" % [u.id, u.shop_group])
	var ws = await _workshop(false)
	var hud: Hud = ws.hud
	gs.quota_index = 3
	gs.add_cash(100000)
	hud.open_shop()
	hud.show_shop_tab(&"items")
	var ids: Array = hud.shop_rows().map(func(r): return r.get_meta(&"item"))
	check(ids.has(&"dual_spanners") and ids.has(&"gofer") and ids.has(&"coffee"), "tools, Gofers and powerups are under Items")
	check(not ids.has(&"longer_shifts") and not ids.has(&"spanner"), "no upgrades or owned tools under Items: %s" % [ids])
	var heads: Array = hud.shop_list.get_children().filter(func(c): return c.has_meta(&"heading")).map(func(c): return c.text)
	check(heads.find("TOOLS") == 0 and heads.find("HELPERS") > heads.find("CARRYING"), "Items groups in order: %s" % [heads])
	hud.show_shop_tab(&"skills")
	ids = hud.shop_rows().map(func(r): return r.get_meta(&"item"))
	check(ids.has(&"longer_shifts") and ids.has(&"coffee_strength") == false, "Skills has shift upgrades; coffee upgrades wait for coffee: %s" % [ids])
	check(gs.buy(&"coffee"), "buy coffee")
	hud.show_shop_tab(&"skills")
	ids = hud.shop_rows().map(func(r): return r.get_meta(&"item"))
	check(ids.has(&"coffee_strength") and ids.has(&"coffee_duration"), "coffee upgrades show under Skills once you own it")
	hud.show_shop_tab(&"items")
	ids = hud.shop_rows().map(func(r): return r.get_meta(&"item"))
	check(not ids.has(&"coffee"), "owned items are hidden by default")
	hud.shop_show_owned = true
	hud.show_shop_tab(&"items")
	ids = hud.shop_rows().map(func(r): return r.get_meta(&"item"))
	check(ids.has(&"coffee") and ids.has(&"spanner") == false, "Show owned lists bought items (the free spanner is never sold)")
	check(hud.shop_tab_buttons[&"skills"].text.contains("("), "tab shows how many things you can afford")
	check(not hud.quota_label.visible and not hud.cash_label.visible, "no duplicate HUD over menus")
	hud.show_shop_tab(&"fleet")
	check(not hud._owned_filter.visible, "no inventory toggle on Fleet")
	gs.owned[&"gofer"] = 3
	hud.show_shop_tab(&"fleet")
	check(hud.shop_list.get_child_count() == 2, "Fleet shows one row per unit without instructions")
	var unit := hud.shop_list.get_child(0)
	check(unit.get_child(2).button_pressed and unit.get_child(3).disabled, "assigned role marked and locked role unavailable")
	hud.close_shop()
	check(hud.cash_label.visible and hud.quota_label.visible, "gameplay HUD restored")
	hud.toggle_pause()
	check(not hud.boosts.visible, "boost icons hidden during pause")
	hud._show_controls(true)
	check(hud.controls.visible and not hud.settings.visible, "controls have their own pause page")
	hud._show_controls(false)
	hud.toggle_pause()
	await _free(ws)


func test_prop_waits_for_catalogue() -> void:
	var ws = await _workshop(false)
	var hud: Hud = ws.hud
	Prop.clear()
	Prop.muted = false
	Prop.say("First line.")
	check(Prop._speaking, "Prop talks")
	hud.open_shop()
	check(Prop._speaking and hud.subtitle_panel.visible, "Prop stays visible under catalogue")
	Prop.event("bought_gofer", false)
	check(Prop._queue.is_empty(), "purchase chatter cannot form a backlog")
	hud.close_shop()
	check(Prop._current == "First line." and not Prop.shopping, "no replay on close")
	Prop.clear()
	Prop.muted = true
	await _free(ws)


func test_prop_area_lines() -> void:
	for q in gs.quota_sets:
		check(q.area == "workshop", "each lot belongs to the workshop")
	var all := JSON.stringify(Prop.lines)
	for stale in ["south fence", "drain grate", "ramp down under the far lanes", "The Assembly comes next"]:
		check(not all.contains(stale), "no stale directions: %s" % stale)
	for u in gs.upgrades:
		for stale in ["drain grate", "gate in the yard", "near the back. Prop says the building"]:
			check(not u.description.contains(stale), "%s description isn't stale" % u.id)


## The end-of-shift summary stays up until it's closed, and holds the player meanwhile.
func test_summary() -> void:
	var ws = await _workshop(true)
	var hud: Hud = ws.hud
	gs.quota_index = 3
	gs.add_cash(1234)
	gs.clock_out()
	check(hud.summary_panel.visible and not ws.player.input_enabled and Prop.shopping, "clocking out opens the summary")
	for i in 12:
		hud._process(1.0)
	check(hud.summary_panel.visible, "the summary doesn't time out")
	var text := func(): return " ".join(hud.summary_rows.find_children("*", "Label", true, false).map(func(l): return l.text))
	check("$1,234" in text.call() and "Buy the crowbar" in text.call(), "it shows the pay and the goals: %s" % text.call())
	for action in [&"interact", &"pause"]:
		var press := InputEventAction.new()
		press.action = action
		press.pressed = true
		hud._unhandled_input(press)
		check(not hud.summary_panel.visible and ws.player.input_enabled and not Prop.shopping, "%s closes the summary" % action)
		check(not get_tree().paused, "closing it doesn't pause")
		gs.start_shift()
		gs.clock_out()
		check(hud.summary_panel.visible, "it opens after the next shift")
	hud.summary_panel.find_children("*", "Button", true, false)[0].pressed.emit()
	check(not hud.summary_panel.visible, "the button closes it")
	check(gs.is_wanted(&"crowbar") and not gs.is_wanted(&"ratchet"), "the shop marks what the board asks for")
	gs.buy(&"crowbar")
	check(not gs.is_wanted(&"crowbar"), "and stops once it's bought")
	await _free(ws)


func test_fleet() -> void:
	gs.from_dict({"owned":{"gofer":1},"fleet":["Warp"]})
	check(gs.fleet == ["Courier"] and gs.refit_price(0) == 0,"retired Warp keeps its paid refit")
	gs.from_dict({"owned":{"gofer":2,"yard_gofer":1,"line_arm":1,"wash_arm":1,"gofer_warp":1}})
	check(gs.fleet == ["Courier","Courier","Courier","Wreck","Wreck"], "legacy hires and arms converted")
	gs.from_dict(JSON.parse_string(JSON.stringify(gs.to_dict())))
	check(gs.fleet.size() == 5 and gs.refit_price(4) == 0 and gs.get_stat(&"sockets") == 5, "conversion survives save")
	check(gs.active_fleet_size() == 2, "old hires above capacity stay in reserve")
	gs.quota_index = 4
	check(gs.active_fleet_size() == 4 and gs.fleet[3] == "Wreck", "unlocks reactivate paid hires")
	gs.reset()
	var ws = await _workshop(false)
	gs.cash = 10000
	gs.buy(&"gofer")
	check(gs.fleet_limit() == 2 and not gs.fit(0,"Heavy"), "start locked")
	var servos := func(): return gs.shop_items().any(func(item): return item.id == &"arm_speed")
	for lot in gs.quota_sets.size():
		gs.quota_index = lot
		check(servos.call() == gs.can_fit("Wreck"), "servos are sold only once Wreckers can be fitted (lot %d)" % (lot + 1))
	gs.quota_index = 9
	check(gs.can_fit("Wreck") and not gs.can_fit("Warp"), "wreckers available and warp retired")
	gs.quota_index = 12
	check(gs.fleet_limit() == 8, "workshop capacity")
	var price_before: int = gs.cash
	check(gs.fit(0,"Wreck") and gs.cash == price_before - 1200, "one fitting fee")
	var bot: Gofer = ws.gofers[0]
	var car: CarDef = load("res://data/cars/hatchback.tres")
	var engine := Part.create(car.get_part(&"engine"), Color.GRAY, car.id)
	ws.add_child(engine)
	engine.global_position = Vector3(-3,0.4,2)
	engine.make_loose()
	check(not bot.can_fetch(engine), "wreckers do not transport engines")
	check(gs.fit(0,"Heavy") and gs.cash == price_before - 1200 and bot.can_fetch(engine), "free reassignment to Heavy")
	gs.start_shift()
	check(not gs.fit(0,"Wreck"), "role locked on shift")
	bot.set_physics_process(false)
	bot._find_work()
	check(bot.target == engine and bot._latest() == &"workshop","heavy collects workshop cargo")
	for i in 2000:
		bot._physics_process(0.06)
		if gs.get_stat(&"gofer_deliveries") > 0:
			break
	await get_tree().create_timer(0.6).timeout
	check(gs.get_stat(&"delivered.engines") == 1, "heavy engine credited once")
	await _free(ws)

func test_wrecker_backlog() -> void:
	gs.from_dict({"owned":{"gofer":2,"crowbar":1,"angle_grinder":1},"fleet":["Wreck","Wreck"],"quota_index":10})
	var ws = await _workshop()
	ws.get_node("Horror").director.auto_scares = false
	var shell: Car = ws.cars[0]
	for i in 34:
		var engine := Part.create(shell.def.get_part(&"engine"),Color.GRAY,shell.def.id)
		ws.add_child(engine)
		engine.global_position = Vector3(i%9-4, .4, 2+i/9)
		engine.make_loose()
	check(get_tree().get_node_count_in_group("loose_parts") >= 32,"recreate congested floor")
	for bot in ws.gofers:
		bot.set_physics_process(false)
		bot._find_work()
		check(bot._car == shell,"claim work with loose engines")
	for step in 3000:
		for bot in ws.gofers:
			bot._physics_process(.1)
		if shell.is_crushed:
			break
	check(shell.is_crushed and shell.parts.is_empty(),"wreckers finish a shared car despite backlog")
	check(gs.get_stat(&"crushed")==1,"shared shell is only credited once")
	for step in 120:
		for bot in ws.gofers:
			bot._physics_process(.1)
	for bot in ws.gofers:
		check(bot._car == ws.cars[1] and is_instance_valid(bot._bolt),"starts stripping the next car")
	await _free(ws)
