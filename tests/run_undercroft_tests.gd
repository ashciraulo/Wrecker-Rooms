extends Node
## Headless tests for the Undercroft (area 4). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_undercroft_tests.tscn

const CARS := ["res://data/cars/old_saloon.tres", "res://data/cars/old_ute.tres"]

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
	for t in [&"test_car_data", &"test_bolts_reachable", &"test_quota_sets", &"test_shop_gating",
			&"test_area_built", &"test_door_and_travel", &"test_light_map", &"test_sections_fail_and_return",
			&"test_torch_drains_and_charges", &"test_torch_dies_in_dark", &"test_torch_rescued",
			&"test_rule_fails_a_section", &"test_payslip", &"test_ramp_loops", &"test_gofer_routes",
			&"test_strip_and_deliver", &"test_lift_line", &"test_save_roundtrip", &"test_overtime_below",
			&"test_scares", &"test_story_blackout"]:
		current = t
		gs.reset()
		failed_reasons.clear()
		await call(t)
	print("\n%d undercroft checks, %d failed" % [checks, failures])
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
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	return ws


## A Workshop with the player standing at a point in Undercroft space.
func _below(local_pos: Vector3) -> Workshop:
	var ws := await _workshop()
	var u := _u(ws)
	ws.player.global_position = u.to_global(local_pos)
	ws.sync_areas()
	await get_tree().physics_frame
	return ws


func _u(ws: Workshop) -> Undercroft:
	return ws.get_area(&"undercroft") as Undercroft


func _free(ws: Node) -> void:
	gs.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


func _unbolt(p: Part) -> void:
	for b in p.remaining_bolts():
		b.work(1.0)


# --- Data ------------------------------------------------------------------------------------

func test_car_data() -> void:
	for path in CARS:
		var car: CarDef = load(path)
		check(car != null and not car.body.is_empty(), "%s loads with body dimensions" % path)
		check(car.total_value() >= 30000, "%s is an Undercroft-priced car (got $%d)" % [car.id, car.total_value()])
		var ids := {}
		for p in car.parts:
			check(not ids.has(p.id), "%s: part id %s is unique" % [car.id, p.id])
			ids[p.id] = true
			check(p.bolts.size() > 0 and p.value > 0, "%s: %s has bolts and a value" % [car.id, p.id])
		check(ids.has(&"belongings"), "%s has someone's belongings inside" % car.id)
		check(car.get_part(&"belongings").category == &"belongings", "belongings count as their own category")
		var left := car.parts.duplicate()
		var gone := {}
		for _i in 30:
			for p in left.duplicate():
				if Array(p.requires).all(func(r): return gone.has(StringName(r))):
					gone[p.id] = true
					left.erase(p)
		check(left.is_empty(), "%s: every part can be removed in some order" % car.id)


func test_bolts_reachable() -> void:
	var ws := await _workshop()
	for path in CARS:
		var def: CarDef = load(path)
		var car := Car.new()
		ws.add_child(car)
		car.global_position = Vector3(0, 0, 40)
		car.build(def)
		await get_tree().physics_frame
		var left := def.parts.duplicate()
		var guard := 0
		while not left.is_empty() and guard < 20:
			guard += 1
			var round: Array = []
			for p in left.duplicate():
				if Array(p.requires).all(func(r): return not car.has_part(StringName(r))):
					round.append(p.id)
					left.erase(p)
			for id in round:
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


func test_quota_sets() -> void:
	var first := -1
	var n := 0
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].area == "undercroft":
			n += 1
			if first < 0:
				first = i
	check(n == 5, "5 Undercroft quota sets (got %d)" % n)
	check(first > 0 and gs.quota_sets[first - 1].area != "undercroft", "they come after the area before")
	check(first + n == gs.quota_sets.size() or gs.quota_sets[first + n].area != "undercroft", "and they're in one run")
	for i in range(first, first + n):
		for t in gs.quota_sets[i].tasks:
			var s := String(t.stat)
			check(s.begins_with("under") or s.begins_with("owned."), "set %d task %s uses Undercroft stats" % [i, s])
			if s.begins_with("owned."):
				check(gs.get_item(StringName(s.substr(6))) != null, "set %d: %s is a real item" % [i, s])
	check(gs.quota_sets[first].tasks[0].stat == "owned.undercroft_key", "the first set starts with the key")


func test_shop_gating() -> void:
	var key: UpgradeDef = gs.get_item(&"undercroft_key")
	var first := 0
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].area == "undercroft":
			first = i
			break
	check(key.min_area == "undercroft", "the key shows up once the board reaches the Undercroft's first set")
	gs.quota_index = first - 1
	check(not gs.shop_items().has(key), "not offered before then")
	gs.quota_index = first
	check(gs.shop_items().has(key), "offered from then")
	for id in [&"torch_battery", &"under_gofer", &"lift_line"]:
		check(not gs.shop_items().any(func(i): return i.id == id), "%s needs the key first" % id)
	gs.owned[&"undercroft_key"] = 1
	for id in [&"torch_battery", &"under_gofer", &"lift_line"]:
		check(gs.shop_items().any(func(i): return i.id == id), "%s is offered once you have the key" % id)


# --- The area --------------------------------------------------------------------------------

func test_area_built() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	check(u != null and Workshop.area_id_at(u.global_position) == &"undercroft", "the Undercroft is built out east")
	check(u.bays.size() == 12 and u.cars.size() == 12, "twelve bays")
	var ok := true
	for c in u.cars:
		ok = ok and c is Car and c.def.id in [&"old_saloon", &"old_ute"]
	check(ok, "every bay holds an old car")
	check(u.chute != null and u.clock != null and u.board != null and u.shop_terminal != null, "the hub has its Chute, clock, board and catalogue")
	check(u.layout.chargers.size() == UndercroftLayout.CHARGERS.size(), "the chargers are on the pillars")
	check(u.torch != null and u.torch.beam != null, "the torch is on the player's camera")
	check(u.get_node_or_null("AuditorClue_undercroft") is AuditorClue, "the Auditor left a time card down here")
	if ws.get_area(&"assembly"):
		check(u.has_node("AssemblyDoor"), "the way on to the Assembly is at the end of the Deep")
	for id in [&"under_gofer", &"lift_line"]:
		check(gs.get_item(id).automation, "%s counts as automation" % id)
	await _free(ws)


func test_door_and_travel() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	var door := u.entry_door
	check(door != null and door.is_inside_tree(), "there's a door down to the Undercroft")
	check(not door.is_open(), "it's locked without the key")
	if ws.get_area(&"wash_bay"):
		check(ws.area_at(door.global_position) == &"wash_bay", "the door down is in the Wash Bay")
	gs.owned[&"undercroft_key"] = 1
	door.interact(ws.player)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() == &"undercroft" and u.player_inside, "through the door and down the stairs")
	check(ws.world_environment().environment == u.env, "the car park's darkness is swapped in")
	check(not u.is_dark_point(ws.player.global_position), "you arrive under the lights")
	var up: AreaDoor = u.get_node("StairsUp")
	up.interact(ws.player)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() != &"undercroft", "and back up the stairs")
	await _free(ws)


func test_light_map() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	var at := func(x, z): return u.to_global(Vector3(x, 0.5, z))
	check(not u.is_dark_point(at.call(-20.0, 0.0)), "the hub is lit")
	check(not u.is_dark_point(at.call(-4.0, 10.0)), "section A is lit")
	check(u.is_dark_point(at.call(8.0, 12.0)), "section B's bays are dark")
	check(not u.is_dark_point(at.call(11.25, -5.5)), "the lit pillar in B is an island of light")
	check(u.is_dark_point(at.call(25.0, 0.0)), "the Deep is dark")
	check(u.is_dark_point(at.call(40.0, 0.0) + Vector3(0, -1.25, 0)), "the ramp is dark")
	check(not u.is_dark_point(Vector3(0, 0.5, 0)), "the Workshop isn't the Undercroft's dark")
	check(u.section_at(at.call(11.25, 7.0)) == "pillar_bs", "the pillar island wins over its section")
	check(u.charger_near(at.call(11.25, 6.0)), "the charger on a lit pillar works")
	check(not u.charger_near(at.call(15.0, 6.0)), "out of reach of the charger")
	await _free(ws)


func test_sections_fail_and_return() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	var p := u.to_global(Vector3(-4.0, 0.5, 10.0))
	check(u.failable_sections() == ["a"], "only section A's bank can fail")
	u.fail_section("a", 0.3)
	check(not u.is_dark_point(p), "still lit while it stutters")
	await get_tree().create_timer(0.8).timeout
	check(u.is_dark_point(p), "section A is dark once its bank goes")
	check(u.failable_sections().is_empty(), "a dead bank can't fail again")
	check(u.layout.section_nodes["a"].lamps[0].material_override == u.layout.mat("lamp_dead"), "the tubes go dark too")
	u.restore_section("a")
	await get_tree().create_timer(2.0).timeout
	check(not u.is_dark_point(p), "and it comes back")
	await _free(ws)


func test_torch_drains_and_charges() -> void:
	var ws := await _below(Vector3(-20.0, 0.05, 3.0))
	var u := _u(ws)
	var t := u.torch
	check(is_equal_approx(t.capacity(), UndercroftTorch.BASE_CAPACITY), "the torch starts with %d s of light" % int(UndercroftTorch.BASE_CAPACITY))
	t.tick(10.0, true)
	check(is_equal_approx(t.battery, t.capacity()), "no drain between shifts")
	gs.start_shift()
	t.tick(1.0, false)
	check(not t.is_on and is_equal_approx(t.battery, t.capacity()), "off and not draining in the light")
	t.tick(10.0, true)
	check(t.is_on and is_equal_approx(t.battery, t.capacity() - 10.0), "on and draining in the dark")
	gs.owned[&"torch_battery"] = 1
	check(is_equal_approx(t.capacity(), UndercroftTorch.BASE_CAPACITY + UndercroftTorch.PER_LEVEL), "a battery level adds light")
	# Stand at a charger.
	ws.player.global_position = u.to_global(Vector3(-18.75, 0.05, -6.0))
	var before := t.battery
	for i in 30:
		await get_tree().process_frame
	check(t.charging and t.battery > before, "it charges at a lit pillar")
	check(t.break_time > 0.0, "and the charging time is logged as a break")
	await _free(ws)


func test_torch_dies_in_dark() -> void:
	var ws := await _below(Vector3(25.0, 0.05, 0.0))
	var u := _u(ws)
	gs.start_shift()
	var rule: TorchRule = ws.get_node("UndercroftHorror/TorchRule")
	u.torch.battery = 0.2
	await get_tree().create_timer(0.5).timeout
	check(u.torch.is_dead and not u.torch.beam.visible, "the torch dies at 0 in the dark")
	check(rule.grace_left > 0.0 and gs.shift_active, "a moment's grace before anything happens")
	await get_tree().create_timer(TorchRule.GRACE + 0.5).timeout
	check(failed_reasons == ["dark"], "the dark takes you: shift failed with reason dark (got %s)" % [failed_reasons])
	await _free(ws)


func test_torch_rescued() -> void:
	var ws := await _below(Vector3(25.0, 0.05, 0.0))
	var u := _u(ws)
	gs.start_shift()
	var rule: TorchRule = ws.get_node("UndercroftHorror/TorchRule")
	u.torch.battery = 0.1
	await get_tree().create_timer(0.4).timeout
	check(rule.grace_left > 0.0, "the torch died")
	ws.player.global_position = u.to_global(Vector3(11.25, 0.05, 5.6))  # the lit pillar
	await get_tree().create_timer(TorchRule.GRACE + 0.5).timeout
	check(failed_reasons.is_empty() and gs.shift_active, "reaching light in time saves you")
	check(not u.torch.is_dead and not rule.active, "the torch works again and the rule stands down")
	await _free(ws)


func test_rule_fails_a_section() -> void:
	var ws := await _below(Vector3(-4.0, 0.05, 9.0))
	var u := _u(ws)
	gs.start_shift()
	var rule: TorchRule = ws.get_node("UndercroftHorror/TorchRule")
	rule._area_time = TorchRule.SETTLE_TIME + 1.0
	rule.schedule_in(0.0)
	await get_tree().create_timer(0.3).timeout
	check(rule.active and rule.dark_section == "a", "the bank over you is the one that fails")
	await get_tree().create_timer(TorchRule.STUTTER + 0.5).timeout
	check(u.is_dark_point(ws.player.global_position), "now you're in the dark")
	check(u.torch.is_on, "and the torch comes on")
	rule.section_time_left = 0.05
	await get_tree().create_timer(2.0).timeout
	check(not rule.active and not u.is_dark_point(ws.player.global_position), "the lights come back and the rule stands down")
	# Clocking out puts a dead bank back on.
	rule.schedule_in(0.0)
	await get_tree().create_timer(0.3).timeout
	gs.clock_out()
	await get_tree().create_timer(2.0).timeout
	check(u.is_section_on("a"), "clocking out turns the bank back on")
	await _free(ws)


func test_payslip() -> void:
	var ws := await _below(Vector3(-20.0, 0.05, 3.0))
	var u := _u(ws)
	check(u.payslip(30.0, 0, 1000000) == int(30 * Undercroft.BREAK_RATE), "breaks are docked by the second")
	check(u.payslip(30.0, 2, 1000000) == int(30 * Undercroft.BREAK_RATE + 2 * Undercroft.SCATTER_FINE), "scattered parts are docked too")
	check(u.payslip(10000.0, 5, 10000) == int(10000 * Undercroft.PAYSLIP_CAP), "never more than the cap")
	gs.owned[&"undercroft_key"] = 1
	gs.start_shift()
	gs.bump_stat(&"under_earned", 400000)
	gs.add_cash(400000)
	u.torch.break_time = 20.0
	gs.clock_out()
	var docked := int(20 * Undercroft.BREAK_RATE)
	check(gs.cash == 400000 - docked, "clocking out docks the payslip (cash %d)" % gs.cash)
	check(gs.get_stat(&"under_docked") == docked, "the deduction is recorded")
	await _free(ws)


func test_ramp_loops() -> void:
	var ws := await _below(Vector3(-20.0, 0.05, 3.0))
	var u := _u(ws)
	var x := UndercroftLayout.RAMP_X0 + UndercroftLayout.LOOP_AT + 0.5
	ws.player.global_position = u.to_global(Vector3(x, -(x - UndercroftLayout.RAMP_X0) * UndercroftLayout.RAMP_SLOPE + 0.1, 0))
	ws.sync_areas()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var l := u.to_local(ws.player.global_position)
	check(l.x < UndercroftLayout.RAMP_X0 + UndercroftLayout.LOOP_AT - 10.0, "past the loop point you're moved back up the ramp (x=%.1f)" % l.x)
	check(u.ramp_loops == 1 and gs.get_stat(&"ramp_loops") == 1, "the loop is counted")
	check(u.layout.ramp_signs[0].text == "P%d" % (2 + int(UndercroftLayout.LOOP_SHIFT / UndercroftLayout.RAMP_PERIOD)), "the level signs count further down")
	ws.player.global_position = u.to_global(Vector3(10, 0.05, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(u.layout.ramp_signs[0].text == "P2", "back on P1 the ramp reads P2 again")
	await _free(ws)


func test_gofer_routes() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	var drop := u.gofer_drop_point()
	for b in u.bays:
		for side in [-1.6, 1.6, 2.4]:
			var from := u.to_global(b.pos + Vector3(side, 0, -signf(b.pos.z) * 3.2))
			var pts := u.gofer_route(drop, from)
			pts.push_front(drop)
			var ok := true
			for i in pts.size() - 1:
				ok = ok and _clear_of_pillars(u, u.to_local(pts[i]), u.to_local(pts[i + 1]))
			check(ok, "a Gofer's route to bay %s (offset %.1f) misses every pillar" % [b.pos, side])
	await _free(ws)


func _clear_of_pillars(u: Undercroft, a: Vector3, b: Vector3) -> bool:
	for px in UndercroftLayout.PILLAR_X:
		for pz in UndercroftLayout.PILLAR_Z:
			var p := Vector2(px, pz)
			var s := Geometry2D.get_closest_point_to_segment(p, Vector2(a.x, a.z), Vector2(b.x, b.z))
			if s.distance_to(p) < UndercroftLayout.PILLAR / 2 + 0.3:
				return false
	return true


func test_strip_and_deliver() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	gs.start_shift()
	var car: Car = u.cars[0]
	for _i in 30:
		for id in car.parts.keys():
			var p: Part = car.parts[id]
			if p.blocked_by().is_empty():
				_unbolt(p)
	check(car.is_stripped(), "an old car strips completely")
	var box := u.get_node_or_null("belongings") as Part
	check(box != null, "the box of belongings comes out")
	if box:
		await get_tree().physics_frame
		u.chute.consume(box)
		check(gs.get_stat(&"under.belongings") == 1, "the Chute counts it")
		check(gs.get_stat(&"under_earned") == box.def.value, "and it pays into Undercroft earnings")
	await _free(ws)


func test_lift_line() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	var base := u.respawn_delay()
	gs.owned[&"lift_line"] = 1
	check(is_equal_approx(u.respawn_delay(), base / 2.0), "the lift line halves the wait for a new car")
	await _free(ws)


func test_save_roundtrip() -> void:
	var ws := await _workshop()
	var u := _u(ws)
	var car: Car = u.cars[4]
	var kind := car.def.id
	gs.start_shift()
	_unbolt(car.parts[&"wheel_fl"])
	gs.shift_active = false
	var d := ws.get_save_state()
	check(d.has("undercroft") and d.undercroft.bays.size() == 12, "the Undercroft saves its bays")
	await _free(ws)
	var ws2 := await _workshop()
	var u2 := _u(ws2)
	u2.restore(d.undercroft)
	check(u2.cars[4].def.id == kind and not u2.cars[4].has_part(&"wheel_fl"), "the car and its missing wheel come back")
	await _free(ws2)


# --- Horror ----------------------------------------------------------------------------------

func test_overtime_below() -> void:
	var ws := await _below(Vector3(0.0, 0.05, 3.0))
	var u := _u(ws)
	var h: WorkshopHorror = ws.get_node("Horror")
	var amb := u.env.ambient_light_energy
	gs.start_shift()
	gs.shift_time_left = 0.01
	await get_tree().create_timer(0.2).timeout
	check(h.overtime.active and h.overtime.clock == u.clock, "the Overtime rings the Undercroft's clock")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and u.owns_point(fig.global_position), "it comes for you from inside the car park")
	await get_tree().create_timer(OvertimeThreat.CALL_DELAY + 2.0).timeout
	check(u.env.ambient_light_energy < amb, "the car park goes darker")
	u.clock.interact(ws.player)
	await get_tree().process_frame
	check(not h.overtime.active, "punching the clock down here ends it")
	await _free(ws)


func test_scares() -> void:
	var ws := await _below(Vector3(14.0, 0.05, -4.0))
	var u := _u(ws)
	var h: WorkshopHorror = ws.get_node("Horror")
	var uh: UndercroftHorror = ws.get_node("UndercroftHorror")
	gs.start_shift()
	for id in [&"under_glimpse", &"sodium_stutter", &"headlights", &"follow_steps", &"part_dragged", &"pipe_knock"]:
		check(h.director.events.has(id), "%s is registered" % id)
	check(h.director.play(&"pipe_knock"), "a knock in the pipes plays down here")
	check(h.director.play(&"sodium_stutter"), "a sodium bank stutters")
	check(h.director.play(&"follow_steps"), "footsteps start following")
	# A loose part in the dark gets dragged off, and Prop notes it for the payslip.
	var part := Part.create(load("res://data/cars/old_saloon.tres").get_part(&"battery"), Color.GRAY, &"old_saloon")
	u.add_child(part)
	part.global_position = u.to_global(Vector3(22.0, 0.3, -4.0))
	part.make_loose()
	await get_tree().physics_frame
	ws.player.rotation.y = PI / 2  # face west, away from it
	check(h.director.play(&"part_dragged") and uh.scattered == 1, "a part in the dark is dragged away")
	# Upstairs, the Undercroft's scares stay quiet.
	ws.player.global_position = Vector3(0, 0.05, 4)
	ws.sync_areas()
	check(not h.director.play(&"pipe_knock"), "no Undercroft scares in the Workshop")
	await _free(ws)


func test_story_blackout() -> void:
	var ws := await _below(Vector3(-20.0, 0.05, 3.0))
	var u := _u(ws)
	var h: WorkshopHorror = ws.get_node("Horror")
	var uh: UndercroftHorror = ws.get_node("UndercroftHorror")
	gs.start_shift()
	u.torch.battery = 5.0
	gs.quota_set_completed.emit(u.first_quota_index() + UndercroftHorror.BLACKOUT_SET)
	await get_tree().create_timer(3.0).timeout
	check(h.blackout.is_dark and u.is_dark_point(ws.player.global_position), "every light in the car park goes out")
	check(is_equal_approx(u.torch.battery, u.torch.capacity()) or u.torch.battery > 5.0, "the torch was topped up first: it's a scare, not a trap")
	check(h.director.is_quiet(), "the director stays quiet through it")
	await get_tree().create_timer(UndercroftHorror.BLACKOUT_TIME + 2.0).timeout
	check(not h.blackout.is_dark and not u.is_dark_point(ws.player.global_position), "the lights come back")
	check(failed_reasons.is_empty(), "nobody failed")
	await _free(ws)
