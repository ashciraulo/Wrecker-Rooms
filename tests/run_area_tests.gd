extends Node
## Headless tests for the shared area framework (WreckArea, AreaDoor, WreckerArm, area
## switching, per-area time clocks). Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_area_tests.tscn

var gs: Node
var failures := 0
var checks := 0
var current := ""


## A two-bay area out where the Wash Bay goes, built from plain boxes.
class TestArea extends WreckArea:
	func _init() -> void:
		area_id = &"wash_bay"
		stat_prefix = "test"
		origin = Vector3(0, 0, -300)
		extent = Vector2(15, 15)
		car_mix = {&"saloon": 1.0}
		respawn_delay_base = 0.5
		gofer_upgrade = &"test_gofer"
		arm_upgrade = &"test_arm"
		arrive_pos = Vector3(0, 0.1, 8)
		bays = [{"pos": Vector3(-4, 0, -4), "yaw": PI / 2}, {"pos": Vector3(4, 0, -4), "yaw": PI / 2}]

	func _make_environment() -> Environment:
		var e := super()
		e.background_color = Color(0.1, 0.4, 0.4)
		return e

	func _build() -> void:
		Art.solid(self, Vector3(0, -0.1, 0), Vector3(30, 0.2, 30), Art.surface("concrete"))
		add_hub(Vector3(0, 0, 10), PI)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	gs = GameState
	Prop.muted = true
	for t in [&"test_area_lookup", &"test_area_build_and_travel", &"test_door_lock", &"test_arm_strips_and_crushes",
			&"test_gofer_interface", &"test_save_roundtrip", &"test_overtime_uses_area_clock", &"test_blackout_stays_local"]:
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


func _workshop() -> Workshop:
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	return ws


## Takes the real Wash Bay (and its horror) out of the tree, so the test area can stand in
## its place. They are freed with the Workshop in _free().
var _detached: Array[Node] = []


func _with_area(ws: Workshop) -> TestArea:
	var real := ws.get_area(&"wash_bay")
	if real:
		ws.areas.erase(real)
		for n in ws.find_children("*", "AreaHorror", true, false):
			if (n as AreaHorror).area == real:
				n.get_parent().remove_child(n)
				_detached.append(n)
		real.get_parent().remove_child(real)
		_detached.append(real)
	var a := TestArea.new()
	ws.add_area(a)
	a.restore({})
	return a


func _free(ws: Node) -> void:
	gs.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame
	for n in _detached:
		if is_instance_valid(n):
			n.free()
	_detached.clear()


func test_area_lookup() -> void:
	check(Workshop.area_id_at(Vector3(0, 0, 0)) == &"workshop", "the Workshop is at the origin")
	check(Workshop.area_id_at(BackLot.ORIGIN) == &"back_lot", "the Back Lot is out west")
	check(Workshop.area_id_at(Vector3(0, 0, -300)) == &"wash_bay", "the Wash Bay is north")
	check(Workshop.area_id_at(Vector3(300, 0, 0)) == &"undercroft", "the Undercroft is east")
	check(Workshop.area_id_at(Vector3(0, 0, 300)) == &"assembly", "the Assembly is south")
	check(BackLot.is_back_lot_point(BackLot.ORIGIN + Vector3(0, 0, -24)), "the fence lane is still the Back Lot")


func test_area_build_and_travel() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	check(ws.get_area(&"wash_bay") == a, "the area is registered")
	check(a.cars.size() == 2 and a.cars[0] is Car and a.cars[1] is Car, "a car in each bay")
	check(a.chute != null and a.clock != null and a.board != null and a.shop_terminal != null, "the hub has a Chute, clock, board and catalogue")
	check(a.clock.is_in_group(&"time_clock"), "the area clock is a time clock")
	ws.travel(a.to_global(a.arrive_pos), 0.0)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() == &"wash_bay", "the player is in the area")
	check(a.player_inside, "the area knows the player is inside")
	check(ws.world_environment().environment == a.env, "the sky is the area's")
	check(ws.player.input_enabled, "control comes back after travelling")
	ws.travel(Vector3(0, 0.05, 5), 0.0)
	await get_tree().create_timer(1.3).timeout
	check(not a.player_inside and ws.world_environment().environment != a.env, "back in the Workshop with its own sky")
	await _free(ws)


func test_door_lock() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	var door := AreaDoor.new()
	door.workshop = ws
	door.key_id = &"wash_bay_key_test"
	door.target_pos = a.to_global(a.arrive_pos)
	ws.add_child(door)
	check(not door.is_open() and door.get_prompt(ws.player) == door.locked_text, "locked without the key")
	door.interact(ws.player)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() == &"workshop", "a locked door goes nowhere")
	gs.owned[&"wash_bay_key_test"] = 1
	check(door.is_open(), "the key opens it")
	door.interact(ws.player)
	await get_tree().create_timer(1.3).timeout
	check(ws.player_area() == &"wash_bay", "through the door into the area")
	await _free(ws)


func test_arm_strips_and_crushes() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	var cleared := []
	a.car_cleared.connect(func(b): cleared.append(b))
	gs.owned[&"engine_hoist"] = 1
	gs.owned[&"test_arm"] = 1
	a.sync_arms()
	check(a.arms.size() == 1 and a.arms[0].bay == 0, "one arm at bay 0")
	gs.start_shift()
	var arm: WreckerArm = a.arms[0]
	var car: Car = a.cars[0]
	var bolts := car.def.total_bolts()
	var guard := 0
	while not car.parts.is_empty() and guard < bolts * 3:
		arm._physics_process(WreckerArm.bolt_time() + 0.01)
		guard += 1
	check(car.parts.is_empty(), "the arm took every part off (%d left after %d steps)" % [car.parts.size(), guard])
	check(gs.get_stat(&"arm_bolts") == bolts, "it counted %d bolts (got %d)" % [bolts, gs.get_stat(&"arm_bolts")])
	arm._physics_process(WreckerArm.CRUSH_DELAY + 0.1)
	check(car.is_crushed, "then it crushed the shell")
	await get_tree().create_timer(1.6).timeout
	check(cleared == [0], "the bay reported cleared")
	check(gs.get_stat(&"test_crushed") == 1, "the area counted the crush")
	await get_tree().create_timer(a.respawn_delay() + 0.3).timeout
	check(a.cars[0] is Car and a.cars[0] != car, "a new car arrived in the bay")
	gs.shift_active = false
	arm._physics_process(100.0)
	check(a.cars[0].parts.size() == a.cars[0].def.parts.size(), "arms rest off the clock")
	await _free(ws)


func test_gofer_interface() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	gs.owned[&"test_gofer"] = 2
	a.sync_gofers()
	check(a.gofers.size() == 2, "a Gofer per level")
	var g: Gofer = a.gofers[0]
	check(a.owns_point(g.home) and not ws.owns_point(g.home), "area Gofers live in the area")
	var car: Car = a.cars[0]
	check(a.is_inside_car_footprint(car.global_position), "a car's middle is in its footprint")
	check(not a.is_inside_car_footprint(car.global_position + car.global_basis * Vector3(0, 0, 2.0)), "beside the car isn't")
	var under := car.global_position + Vector3(0, 0.3, 0)
	check(not a.is_inside_car_footprint(a.clear_of_cars(under)), "clear_of_cars moves a part out from under")
	# A loose part beside the car: a Gofer fetches it to the area Chute.
	gs.start_shift()
	var p: Part = car.parts[&"front_bumper"]
	for b in p.remaining_bolts():
		b.work(1.0)
	var earned: int = gs.get_stat(&"test_earned")
	await get_tree().create_timer(1.0).timeout
	# Physics can leave a thin part jittering on the floor; this tests the Gofer, so settle it.
	p.global_position = a.to_global(Vector3(0, 0.2, 2.0))
	p.linear_velocity = Vector3.ZERO
	p.angular_velocity = Vector3.ZERO
	for i in 1800:
		await get_tree().physics_frame
		if gs.get_stat(&"test_earned") > earned:
			break
	check(gs.get_stat(&"test_earned") > earned, "a Gofer delivered the bumper to the area Chute")
	check(gs.get_stat(&"test.panels") >= 1, "area category stats count")
	await _free(ws)


func test_save_roundtrip() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	var car: Car = a.cars[1]
	var color := car.body_color
	gs.start_shift()
	for b in car.parts[&"wheel_fl"].remaining_bolts():
		b.work(1.0)
	gs.shift_active = false
	var d := ws.get_save_state()
	check(d.has("wash_bay") and d.wash_bay.bays.size() == 2, "the area saves its bays")
	await _free(ws)
	var ws2 := await _workshop()
	var a2 := TestArea.new()
	ws2.add_area(a2)
	a2.restore(d.wash_bay)
	check(not a2.cars[1].has_part(&"wheel_fl"), "a removed part stays removed")
	check(a2.cars[1].body_color.to_html(false) == color.to_html(false), "the colour comes back")
	await _free(ws2)


func test_overtime_uses_area_clock() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	var entry := Marker3D.new()
	entry.position = Vector3(10, 0, -10)
	entry.add_to_group(&"overtime_entries")
	a.add_child(entry)
	ws.player.global_position = a.to_global(Vector3(0, 0.1, 4))
	var h: WorkshopHorror = ws.get_node("Horror")
	gs.start_shift()
	gs.shift_time_left = 0.01
	await get_tree().create_timer(0.2).timeout
	check(h.overtime.active, "the Overtime starts in the area")
	check(h.overtime.clock == a.clock, "it rings the area's own clock (%s at %s, player %s)" % [h.overtime.clock.name, h.overtime.clock.global_position, ws.player.global_position])
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and fig.global_position.distance_to(entry.global_position) < 1.5, "the figure comes in at the area's entry")
	a.clock.interact(ws.player)
	await get_tree().process_frame
	check(not h.overtime.active and not gs.shift_active, "punching the area clock ends it")
	await _free(ws)


func test_blackout_stays_local() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	var lamp := OmniLight3D.new()
	lamp.add_to_group(&"area_lights")
	a.add_child(lamp)
	var h: WorkshopHorror = ws.get_node("Horror")
	h.blackout.collect(ws)
	h.blackout.sequence(0.5, a.to_global(Vector3.ZERO))
	await get_tree().create_timer(1.6).timeout
	check(not lamp.visible, "the area's light went out")
	var ws_lights := h.blackout.lights.filter(func(l): return Workshop.area_id_at(l.global_position) == &"workshop")
	check(not ws_lights.is_empty() and ws_lights.all(func(l): return l.visible), "the Workshop's lights stay on")
	h.blackout.restore(0.1)
	await _free(ws)
