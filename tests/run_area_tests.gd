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
		entrance = Transform3D(Basis(), Vector3(0, 0, -15.0))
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
			&"test_gofer_interface", &"test_save_roundtrip", &"test_overtime_uses_workshop_clock", &"test_blackout_stays_local",
			&"test_hallway_look_blends"]:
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
		var old: Passage = ws.passages.get(&"wash_bay")
		if old:
			Workshop._passage_list.erase(old)
			old.get_parent().remove_child(old)
			_detached.append(old)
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
	var ws := await _workshop()
	for id in ws.passages:
		var p: Passage = ws.passages[id]
		check(ws.area_at(p.near_xf * Vector3(0, 1, -2)) == &"passage" and ws.area_at(p.far_xf * Vector3(0, 1, -2)) == &"passage",
			"both ends of the %s hallway count as hallway" % id)
		check(ws.area_at(p.near_xf * Vector3(0, 1, 1.5)) == &"workshop", "in front of the %s door is the Workshop" % id)
		check(ws.area_at(p.far_xf * Vector3(0, 1, 1.5)) == id, "past the %s door is the area" % id)
	check(ws.passages.size() == 7, "a hallway each to all seven areas (got %d)" % ws.passages.size())
	# No two hallways (near copies) come within a hallway's width of each other, and none
	# reaches into the Workshop. Checked on every slot, so new areas' slots are covered too.
	var lines := {}
	for id in Workshop.DOOR_SLOTS:
		var slot: Dictionary = Workshop.DOOR_SLOTS[id]
		lines[id] = _centerline(Transform3D(Basis(Vector3.UP, slot.yaw), slot.pos), slot.turn, slot.leg)
	var ids := lines.keys()
	for x in ids.size():
		var inside := 0
		for q in lines[ids[x]].slice(1):
			if absf(q.x) < 10.0 and absf(q.z) < 8.0:
				inside += 1
		check(inside == 0, "the %s hallway stays outside the Workshop" % ids[x])
		for y in range(x + 1, ids.size()):
			var closest := INF
			for a in lines[ids[x]]:
				for b in lines[ids[y]]:
					closest = minf(closest, Vector2(a.x - b.x, a.z - b.z).length())
			check(closest > Passage.WIDTH + 2 * Passage.WALL + 0.1, "the %s and %s hallways keep apart (%.2f m)" % [ids[x], ids[y], closest])
	await _free(ws)


func test_area_build_and_travel() -> void:
	var ws := await _workshop()
	var a := _with_area(ws)
	check(ws.get_area(&"wash_bay") == a, "the area is registered")
	check(a.cars.size() == 2 and a.cars[0] is Car and a.cars[1] is Car, "a car in each bay")
	check(get_tree().get_nodes_in_group(&"time_clock").size() == 1, "the Workshop's is the only time clock")
	check(a.find_children("*", "Chute", true, false).is_empty() and a.find_children("*", "ShopTerminal", true, false).is_empty(), "no Chute or catalogue in the area")
	var p: Passage = ws.passages.get(&"wash_bay")
	check(p != null and p.far_copy != null, "the area has a hallway from the Workshop")
	await walk_through(ws, p, true)
	check(ws.player_area() == &"wash_bay", "the player walked into the area")
	check(a.player_inside, "the area knows the player is inside")
	check(ws.world_environment().environment == a.env, "the sky is the area's")
	await walk_through(ws, p, false)
	check(ws.player_area() == &"workshop", "and walked back")
	check(not a.player_inside and ws.world_environment().environment != a.env, "back in the Workshop with its own sky")
	await _free(ws)


func walk_through(ws: Workshop, p: Passage, inward: bool) -> void:
	await TestWalk.through(get_tree(), ws, p, inward)


## Points every 0.25 m along a hallway copy's middle: leg, run, and the stub past the far bend.
func _centerline(xf: Transform3D, turn: float, leg: float) -> Array[Vector3]:
	var corners := [Vector3(0, 0, 0), Vector3(0, 0, -leg), Vector3(turn * 2 * Passage.RUN, 0, -leg),
		Vector3(turn * 2 * Passage.RUN, 0, -leg - Passage.WIDTH / 2 - Passage.STUB)]
	var out: Array[Vector3] = []
	for k in corners.size() - 1:
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[k + 1]
		var n := int(ceil(a.distance_to(b) / 0.25))
		for j in n + 1:
			out.append(xf * a.lerp(b, float(j) / n))
	return out


func test_door_lock() -> void:
	var ws := await _workshop()
	var door := AreaDoor.new()
	door.key_id = &"wash_bay_key_test"
	ws.add_child(door)
	door.position = Vector3(0, 0, 3)
	check(door.is_locked() and door.get_prompt(ws.player) == door.locked_text, "locked without the key")
	door.interact(ws.player)
	check(not door.is_open, "a locked door stays shut")
	gs.owned[&"wash_bay_key_test"] = 1
	check(not door.is_locked(), "the key unlocks it")
	ws.player.global_position = Vector3(0, 0.05, 4.5)
	door.interact(ws.player)
	await get_tree().create_timer(AreaDoor.SWING_TIME + 0.2).timeout
	check(door.is_open and absf(door.hinge.rotation.y) > 1.5, "it swings open")
	check(door.to_local(door.leaf.global_transform * Vector3(0.6, 1, 0)).z < -0.5, "away from the player")
	check(door.get_prompt(ws.player) == door.close_text, "and offers to close")
	door.interact(ws.player)
	await get_tree().create_timer(AreaDoor.SWING_TIME + 0.2).timeout
	check(not door.is_open and absf(door.hinge.rotation.y) < 0.01, "and shuts again")
	# A door that only opens once something else allows it.
	var held := [true]
	door.lock_check = func(): return held[0]
	check(door.is_locked(), "the extra lock holds it")
	held[0] = false
	check(not door.is_locked(), "until it lets go")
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
	gs.owned[&"gofer_speed"] = 3
	ws.sync_gofers()
	var mine := ws.gofers.filter(func(g): return g.home_area == &"wash_bay")
	check(mine.size() == 2, "a Gofer per level, working the area first")
	var g: Gofer = mine[0]
	check(ws.owns_point(g.home), "every Gofer parks in the Workshop")
	var car: Car = a.cars[0]
	check(a.is_inside_car_footprint(car.global_position), "a car's middle is in its footprint")
	check(not a.is_inside_car_footprint(car.global_position + car.global_basis * Vector3(0, 0, 2.0)), "beside the car isn't")
	var under := car.global_position + Vector3(0, 0.3, 0)
	check(not a.is_inside_car_footprint(a.clear_of_cars(under)), "clear_of_cars moves a part out from under")
	check(ws.gofer_net.reachable(a.to_global(Vector3(0, 0, 2))), "an unlocked area is in reach")
	var r := ws.gofer_net.route(g.global_position, a.to_global(Vector3(0, 0, 2)))
	check(r.filter(func(w): return w.warp).size() == 1, "the route crosses the hallway seam once")
	check(r.filter(func(w): return w.door != null).size() == 2, "and opens both doors")
	# A loose part in the area: a Gofer drives down the hallway, fetches it, and brings it
	# back to the Workshop Chute, which credits the area.
	gs.start_shift()
	var p: Part = car.parts[&"front_bumper"]
	check(p.get_meta(&"area", &"") == &"wash_bay", "parts know which area they came off")
	for b in p.remaining_bolts():
		b.work(1.0)
	var earned: int = gs.get_stat(&"test_earned")
	await get_tree().create_timer(1.0).timeout
	# Physics can leave a thin part jittering on the floor; this tests the Gofer, so settle it.
	p.global_position = a.to_global(Vector3(0, 0.2, 2.0))
	p.linear_velocity = Vector3.ZERO
	p.angular_velocity = Vector3.ZERO
	var went_in := false
	for i in 6000:
		await get_tree().physics_frame
		if ws.area_at(g.global_position) == &"wash_bay" or ws.area_at(mine[1].global_position) == &"wash_bay":
			went_in = true
		if gs.get_stat(&"test_earned") > earned:
			break
	check(went_in, "a Gofer went into the area")
	check(gs.get_stat(&"test_earned") > earned, "a Gofer delivered the bumper to the Workshop Chute")
	check(gs.get_stat(&"test.panels") >= 1, "area category stats count")
	check(p.global_position.distance_to(ws.chute.global_position) < 4.0 or not is_instance_valid(p) or p.consumed, "it went down the Workshop's Chute")
	# With the warp upgrade, the next part goes straight down the Chute from the area.
	gs.owned[&"gofer_warp"] = 1
	var q: Part = car.parts[&"rear_bumper"] if car.parts.has(&"rear_bumper") else car.parts[&"bonnet"]
	for b in q.remaining_bolts():
		b.work(1.0)
	await get_tree().create_timer(1.0).timeout
	q.global_position = a.to_global(Vector3(2, 0.2, 2.0))
	q.linear_velocity = Vector3.ZERO
	var before: int = gs.get_stat(&"gofer_warps")
	for i in 6000:
		await get_tree().physics_frame
		if gs.get_stat(&"gofer_warps") > before and (q.consumed or not is_instance_valid(q)):
			break
	check(gs.get_stat(&"gofer_warps") > before, "a Gofer warped a part")
	check(not is_instance_valid(q) or q.consumed, "and it went down the Chute")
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


func test_overtime_uses_workshop_clock() -> void:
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
	var clock: Node3D = ws.get_node("TimeClock")
	check(h.overtime.clock == clock, "it rings the Workshop's clock, the only one")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and fig.global_position.distance_to(entry.global_position) < 1.5, "the figure comes in at the area's entry")
	clock.interact(ws.player)
	await get_tree().process_frame
	check(not h.overtime.active and not gs.shift_active, "punching the clock ends it")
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


## Down a hallway the sky, fog, grade and lights blend from the Workshop's to the area's,
## with no jump anywhere (not at either door, not at the seam).
func test_hallway_look_blends() -> void:
	var ws := await _workshop()
	var a := ws.get_area(&"wash_bay")
	var p: Passage = ws.passages[&"wash_bay"]
	var looks := ws.looks
	check(looks != null and looks.looks.has(&"wash_bay") and looks.looks.has(&"back_lot"), "every area has a look")
	# (The headless renderer can't report the shader's defaults, so this may be unknown.)
	var base_sat: Variant = looks._base_grade.get("saturation")
	# Progress along the hallway: 0 at the Workshop door, 1 at the area's, same both sides of the seam.
	check(p.progress(p.near_xf * Vector3(0, 0.5, -0.05)) < 0.01, "hallway progress starts at 0 by the Workshop door")
	check(absf(p.progress(p.far_xf * Vector3(0, 0.5, -0.05)) - 1.0) < 0.01, "and ends at 1 by the area's door")
	var s_near := p.progress(p.seam_frame(true) * Vector3(0, 0.5, 0.05))
	var s_far := p.progress(p.seam_frame(false) * Vector3(0, 0.5, -0.05))
	check(absf(s_near - s_far) < 0.02, "the same on both sides of the seam (%.3f, %.3f)" % [s_near, s_far])
	# Walk in, sampling the blend every physics frame.
	var mixes: Array[float] = []
	var seen := {"blended": false, "ambient_between": true}  # (lambdas can't assign locals)
	var on_frame := func():
		var m := 0.0
		if looks.from_id == &"wash_bay":
			m = 1.0
		elif looks.to_id == &"wash_bay":
			m = looks.t
		mixes.append(m)
		if looks.t > 0.0:
			seen.blended = true
			var lo := minf(looks.env_of(&"workshop").ambient_light_energy, a.env.ambient_light_energy) - 0.001
			var hi := maxf(looks.env_of(&"workshop").ambient_light_energy, a.env.ambient_light_energy) + 0.001
			var e := ws.world_environment().environment
			seen.ambient_between = seen.ambient_between and e == looks.blend_env and e.ambient_light_energy >= lo and e.ambient_light_energy <= hi
	get_tree().physics_frame.connect(on_frame)
	await walk_through(ws, p, true)
	get_tree().physics_frame.disconnect(on_frame)
	var biggest := 0.0
	for i in range(1, mixes.size()):
		biggest = maxf(biggest, absf(mixes[i] - mixes[i - 1]))
	check(seen.blended, "the hallway shows a blend of the two skies")
	check(seen.ambient_between, "the blend's ambient light sits between the two")
	check(mixes.size() > 10 and mixes[0] == 0.0 and mixes[-1] == 1.0, "Workshop look at the start, the area's at the end")
	check(biggest < 0.08, "no sudden change on the way (biggest step %.3f)" % biggest)
	check(ws.world_environment().environment == a.env, "in the area its own sky is in use")
	var post := ws.post_material()
	check(is_equal_approx(float(post.get_shader_parameter(&"saturation")), float(a.grade.saturation)), "and its grade")
	await walk_through(ws, p, false)
	check(ws.world_environment().environment == looks.env_of(&"workshop"), "back in the Workshop with its own sky")
	if base_sat != null:
		check(is_equal_approx(float(post.get_shader_parameter(&"saturation")), float(base_sat)), "and its own grade again")
	# The Back Lot's sun only shines in (and on the way to) the yard.
	check(not ws.back_lot.sun.visible, "no yard sun in the Workshop")
	await _free(ws)
