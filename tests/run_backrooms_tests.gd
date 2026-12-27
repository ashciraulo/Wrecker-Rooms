extends Node
## Headless checks for the backrooms layer (scripts/backrooms/): the exit hallway loop,
## levitating parts, the oddities, the backrooms pockets in the areas and passage detours.
## Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_backrooms_tests.tscn

var failures := 0
var checks := 0
var current := ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Prop.muted = true
	GameState.autosave_enabled = false
	for t in [&"test_setup", &"test_exit_hallway_opens_and_loops", &"test_exit_hallway_booking",
			&"test_hallway_repeats", &"test_levitation_seen", &"test_levitation_behind",
			&"test_levitation_all", &"test_oddities", &"test_pockets", &"test_detour_layout",
			&"test_detour_through_passage", &"test_detour_respects_clock_out", &"test_scares_registered"]:
		current = t
		GameState.reset()
		await call(t)
	print("\n%d backrooms checks, %d failed" % [checks, failures])
	# Let pending audio playback and SceneTree timers finish before teardown.
	await get_tree().create_timer(2.0, true, false, true).timeout
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func _workshop() -> Node:
	var ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	return ws


func _free(ws: Node) -> void:
	if GameState.shift_active:
		GameState.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await _frames()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Waits until every node has had its _process at least once.
func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


func _br(ws: Node) -> Backrooms:
	return ws.get_node("Backrooms")


## Unbolts a part off a Workshop car and waits for it to land. Returns it.
func _loose_part(ws: Node, car_index: int, part_id: StringName) -> Part:
	var car: Car = ws.cars[car_index]
	var part: Part = car.parts[part_id]
	for b in part.remaining_bolts():
		b.work(1.0)
	await _wait(1.6)
	part.linear_velocity = Vector3.ZERO
	return part


func test_setup() -> void:
	var ws = await _workshop()
	var br := _br(ws)
	check(br != null, "Backrooms is added to the Workshop")
	check(br.exit_hallway and not br.exit_hallway.is_open, "the exit hallway starts shut")
	check(not br.exit_hallway.hall.visible, "the hallway is hidden while shut")
	# The roller door blocks the way while it's shut.
	var space: PhysicsDirectSpaceState3D = ws.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-6, 1.2, -6), Vector3(-6, 1.2, -12), Greybox.LAYER_WORLD))
	check(not hit.is_empty() and hit.position.z > -8.3, "the shut roller door is solid")
	await _free(ws)


func test_exit_hallway_opens_and_loops() -> void:
	var ws = await _workshop()
	var eh := _br(ws).exit_hallway
	GameState.day = 2
	GameState.start_shift()
	var opened := [false]
	eh.opened.connect(func(): opened[0] = true)
	eh.open(200.0)
	check(eh.hall.visible, "the hallway shows as the door rolls up")
	await _wait(3.6)
	check(opened[0] and not eh.moving, "the door finishes rolling up")
	var space: PhysicsDirectSpaceState3D = ws.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-6, 1.2, -6), Vector3(-6, 1.2, -30), Greybox.LAYER_WORLD))
	check(hit.is_empty(), "nothing blocks the open doorway and the first 22 m of hallway")
	var p: Player = ws.player
	# Walk in, looking down the hallway.
	p.rotation.y = 0.0
	p.global_position = Vector3(-6, 0.05, -8 - 20)
	await _frames()
	check(eh.player_inside(), "player counts as inside")
	var start_end := eh._door_depth
	check(start_end >= 20.0 + ExitHallway.DOOR_LEAD - 0.01, "the far doors are at least DOOR_LEAD ahead")
	# Past the loop point: sent back one period, invisibly.
	p.global_position = Vector3(-6, 0.05, -8 - (ExitHallway.LOOP_AT + 1.0))
	await _frames()
	await _frames()
	var d := eh.depth_of(p.global_position)
	check(absf(d - (ExitHallway.LOOP_AT + 1.0 - ExitHallway.PERIOD)) < 0.05, "looped back one period (depth %.2f)" % d)
	check(eh.loops == 1, "counted the loop")
	check(eh._door_depth > d + 30.0, "the far doors still keep their distance")
	# Looking back the way they came: no loop, even past LOOP_AT.
	p.rotation.y = PI
	p.global_position = Vector3(-6, 0.05, -8 - (ExitHallway.LOOP_AT + 2.0))
	await _frames()
	check(absf(eh.depth_of(p.global_position) - (ExitHallway.LOOP_AT + 2.0)) < 0.05, "no loop while facing back")
	# ...but always past LOOP_FORCE.
	p.global_position = Vector3(-6, 0.05, -8 - (ExitHallway.LOOP_FORCE + 0.5))
	await _frames()
	check(eh.depth_of(p.global_position) < ExitHallway.LOOP_FORCE, "forced loop past LOOP_FORCE")
	# The door won't close with the player inside, even out of time.
	eh._close_at = 0.0
	await _frames()
	check(eh.is_open and not eh.moving, "stays open while the player is inside")
	p.global_position = Vector3(-6, 0.05, 0)
	await _frames()
	check(eh.moving, "rolls down once the player is back in the Workshop")
	await _wait(3.0)
	check(not eh.is_open and not eh.hall.visible, "shut and hidden again")
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-6, 1.2, -6), Vector3(-6, 1.2, -12), Greybox.LAYER_WORLD))
	check(not hit.is_empty(), "solid again once shut")
	await _free(ws)


func test_exit_hallway_booking() -> void:
	var ws = await _workshop()
	var eh := _br(ws).exit_hallway
	var booked := 0
	for i in 60:
		GameState.day = 1
		eh._on_shift_started(1)
		check(eh.open_due == INF, "never on day 1")
		eh._on_shift_started(3)
		if eh.open_due != INF:
			booked += 1
			var f := eh.open_due / GameState.shift_length()
			check(f >= ExitHallway.OPEN_WINDOW.x - 0.001 and f <= ExitHallway.OPEN_WINDOW.y + 0.001, "booked inside the window")
	check(booked > 15 and booked < 55, "booked on some shifts, not all (%d/60)" % booked)
	# A due opening happens with the player in the Workshop.
	GameState.day = 3
	GameState.start_shift()
	eh.open_due = 0.0
	await _frames()
	await _frames()
	check(eh.is_open, "opens when it's due")
	await _free(ws)


func test_hallway_repeats() -> void:
	# The loop is invisible only if everything repeats every PERIOD.
	check(fmod(ExitHallway.PERIOD, ExitHallway.CELL * 2.0) == 0.0, "period covers whole light pairs")
	check(fmod(ExitHallway.PERIOD, 2.0) == 0.0, "period is a whole number of texture repeats")
	check(ExitHallway.LOOP_FORCE + ExitHallway.DOOR_LEAD < ExitHallway.LENGTH - 6.0, "hallway is long enough for the far doors")
	check(ExitHallway.LOOP_AT - ExitHallway.PERIOD >= ExitHallway.SIGN_START + ExitHallway.PERIOD, "loop starts inside the repeating part")
	var ws = await _workshop()
	var eh := _br(ws).exit_hallway
	var signs := 0
	var lights := 0
	for c in eh.hall.find_children("*", "Node3D", true, false):
		if c.has_meta(&"exit_sign") and c.get_parent() == eh.hall:
			signs += 1
			check(fmod(-c.position.z - ExitHallway.SIGN_START, ExitHallway.PERIOD) < 0.01, "sign on the period grid")
	for l in eh.lights:
		lights += 1
		var depth: float = -(l.get_parent().position.z + l.position.z)
		check(fmod(depth - 3.0, ExitHallway.PERIOD) < 0.01, "light on the period grid (%.1f)" % depth)
	check(signs >= 8 and lights >= 8, "signs and lights all down the hall")
	await _free(ws)


func test_levitation_seen() -> void:
	var ws = await _workshop()
	var lev := _br(ws).levitation
	GameState.day = 2
	GameState.start_shift()
	var part := await _loose_part(ws, 1, &"front_bumper")
	var p: Player = ws.player
	p.global_position = part.global_position + Vector3(0, 0, 5)
	p.global_position.y = 0.05
	p.rotation.y = 0.0
	p.camera.rotation.x = -0.2
	await get_tree().physics_frame
	check(lev.candidates(true).has(part), "a part in view is a candidate")
	var y0 := part.global_position.y
	check(lev.float_seen(), "parts float")
	check(lev.is_floating(part), "the part in view floats")
	check(part.has_meta(&"claimed_by"), "Gofers leave it alone")
	await _wait(2.0)
	check(part.global_position.y > y0 + 0.4, "it rose (%.2f -> %.2f)" % [y0, part.global_position.y])
	# Grab it mid-air: it's the player's.
	check(p.pick_up(part), "can pick a floating part out of the air")
	await _frames()
	check(not lev.is_floating(part), "picking it up ends the float")
	check(not part.has_meta(&"claimed_by"), "claim released")
	p.drop_one(false)
	await _free(ws)


func test_levitation_behind() -> void:
	var ws = await _workshop()
	var lev := _br(ws).levitation
	GameState.day = 3
	GameState.start_shift()
	var part := await _loose_part(ws, 1, &"front_bumper")
	var p: Player = ws.player
	p.global_position = part.global_position + Vector3(0, 0, 5)
	p.global_position.y = 0.05
	p.rotation.y = PI  # back to the part
	await get_tree().physics_frame
	check(lev.float_behind(), "a part behind floats")
	await _wait(3.0)
	check(lev.is_floating(part), "still hanging there, waiting to be seen")
	var high := part.global_position.y
	p.rotation.y = 0.0
	p.camera.rotation.x = 0.1
	await _wait(1.4)
	check(not lev.is_floating(part), "dropped soon after it was seen")
	check(not part.freeze, "back to physics")
	await _wait(1.5)
	check(part.global_position.y < high - 0.5, "it fell")
	await _free(ws)


func test_levitation_all() -> void:
	var ws = await _workshop()
	var lev := _br(ws).levitation
	GameState.day = 4
	GameState.start_shift()
	var parts: Array = []
	parts.append(await _loose_part(ws, 0, &"front_bumper"))
	parts.append(await _loose_part(ws, 1, &"front_bumper"))
	parts.append(await _loose_part(ws, 2, &"front_bumper"))
	ws.player.global_position = Vector3(0, 0.05, 3)
	# Let them settle (a bumper can still be rocking).
	for i in 20:
		for part in parts:
			part.linear_velocity = Vector3.ZERO
			part.angular_velocity = Vector3.ZERO
		await get_tree().physics_frame
	check(lev.float_all(), "everything floats (candidates %d)" % lev.candidates(null, 20.0).size())
	for part in parts:
		check(lev.is_floating(part), "%s floats" % part.name)
	await _wait(9.5)
	check(lev.floating.is_empty(), "all came down")
	await _free(ws)


func test_oddities() -> void:
	var ws = await _workshop()
	var odd := _br(ws).oddities
	GameState.day = 3
	GameState.start_shift()
	var p: Player = ws.player
	p.global_position = Vector3(0, 0.05, 2)
	p.rotation.y = -PI / 2  # facing the right wall
	await get_tree().physics_frame
	check(odd.phantom_door(), "a door that isn't there appears")
	check(odd.door != null, "phantom door built")
	check(odd.view_dot(odd.door.global_position + Vector3.UP) <= 0.0, "it appeared out of view")
	check(not odd.phantom_door(), "only one at a time")
	# Seen, then looked away from: gone.
	var dir: Vector3 = odd.door.global_position - p.global_position
	p.rotation.y = atan2(-dir.x, -dir.z)
	await _frames()
	check(odd._door_seen, "seen")
	p.rotation.y += PI
	await _frames()
	await _frames()
	check(odd.door == null, "gone once you look away")
	# The room stretches and comes back.
	var fov := p.camera.fov
	check(odd.stretch(), "stretch runs")
	await _wait(4.2)
	check(p.camera.fov > fov + 15.0, "view widened")
	await _wait(5.0)
	check(absf(p.camera.fov - fov) < 0.5, "view back to normal")
	# Silence: ambience bus dips and comes back.
	check(odd.silence(), "silence runs")
	await _wait(0.5)
	check(odd._amp.volume_db < -40.0, "ambience dropped out")
	await _wait(9.0)
	check(odd._amp.volume_db > -1.0, "ambience back")
	check(odd.echo_steps() and odd.echo_left > 0.0, "echoing steps armed")
	var idx := AudioServer.get_bus_index(&"Ambience")
	var before := AudioServer.get_bus_effect_count(idx)
	await _free(ws)
	check(AudioServer.get_bus_effect_count(idx) == before - 1, "silence effect removed with the world")


func test_pockets() -> void:
	var ws = await _workshop()
	var look := _br(ws).look
	await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = ws.get_world_3d().direct_space_state
	for a in ws.areas:
		var mine: Array = look.pockets.filter(func(pk): return pk.area == a.area_id)
		check(mine.size() >= 1, "%s has a backrooms pocket" % a.area_id)
		for pk in mine:
			var door: Vector3 = pk.door
			var node: Node3D = pk.node
			var out := -node.global_basis.z
			var from := door - out * 2.0 + Vector3.UP * 1.2
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, door + out * 2.0 + Vector3.UP * 1.2, Greybox.LAYER_WORLD))
			check(hit.is_empty(), "%s pocket doorway is open (hit %s)" % [a.area_id, hit.get("collider")])
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(door + out * 1.5 + Vector3.UP, door + out * 1.5 + Vector3.DOWN, Greybox.LAYER_WORLD))
			check(not down.is_empty(), "%s pocket has a floor" % a.area_id)
			check(Workshop.area_id_at(door + out * 4.0) == a.area_id, "%s pocket counts as part of the area" % a.area_id)
	# Same pockets every time (seeded by area).
	var first: Array = look.pockets.map(func(pk): return pk.door)
	await _free(ws)
	var ws2 = await _workshop()
	await get_tree().physics_frame
	var second: Array = _br(ws2).look.pockets.map(func(pk): return pk.door)
	check(first == second, "pockets are the same every load")
	await _free(ws2)


func test_detour_layout() -> void:
	var rng := RandomNumberGenerator.new()
	for seed in 40:
		rng.seed = seed
		var l := Detours.layout(rng, 20)
		var cells: Array = l.cells
		check(cells.size() >= 14, "long enough (%d)" % cells.size())
		check(cells[0] == Vector2i(0, 0), "starts at the origin")
		# All connected.
		var has := {}
		for c in cells:
			has[c] = true
		var seen := {Vector2i(0, 0): true}
		var todo := [Vector2i(0, 0)]
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if has.has(c + n) and not seen.has(c + n):
					seen[c + n] = true
					todo.append(c + n)
		check(seen.size() == cells.size(), "every cell reachable")
		var tip: Vector2i = cells[cells.size() - 1]
		check(not has.has(tip + l.exit_dir), "the exit doors are in a wall")
		check(not has.has(Vector2i(0, 1)), "nothing behind the start")


## Stands in for the hub thread's Passage.
class FakePassage extends RefCounted:
	var detour_provider: Callable
	var seam := Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 20))
	var finished := 0

	func seam_transform(_toward_area: bool) -> Transform3D:
		return seam

	func finish_detour(player: Node3D, _toward_area: bool) -> void:
		finished += 1
		player.global_position = seam.origin + Vector3(0, 0, -0.5)


func test_detour_through_passage() -> void:
	var ws = await _workshop()
	var det := _br(ws).detours
	var fake := FakePassage.new()
	GameState.day = 1
	GameState.start_shift()
	check(not det.provide(fake, ws.player, true), "no detours on day 1")
	GameState.day = 2
	check(not det.provide(fake, ws.player, true), "not until the passage has been used normally")
	var p: Player = ws.player
	p.global_position = fake.seam.origin
	check(det.provide(fake, p, true), "first eligible crossing detours")
	check(det.active and p.global_position.y < -100.0, "player is in the winding hallway")
	check(not det.provide(fake, p, true), "only one at a time")
	await get_tree().physics_frame
	var down: Dictionary = ws.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP, p.global_position + Vector3.DOWN * 2, Greybox.LAYER_WORLD))
	check(not down.is_empty(), "standing on the hallway floor")
	p.global_position = det.exit_pos
	await _frames()
	check(not det.active and fake.finished == 1, "through the far doors: back on the passage's far side")
	check(det.hallway == null, "hallway cleared away")
	# Cooldown.
	check(not det.should_detour(10), "cooldown after a detour")
	await _free(ws)


## A detour must never cost the clock-out, or eat a running powerup.
func test_detour_respects_clock_out() -> void:
	var ws = await _workshop()
	var det := _br(ws).detours
	var real: Passage = ws.passages.values()[0]
	GameState.day = 3
	GameState.start_shift()
	var need := det.time_needed(real)
	var walk_back := det.return_time(real)
	check(walk_back > 5.0 and walk_back < 40.0, "walk from the seam to the clock is sensible (%.1fs)" % walk_back)
	check(need >= Detours.PATH_CELLS.y * Detours.CELL / Detours.SAFE_SPEED + walk_back + Detours.LATE_MARGIN - 0.01, "budget covers the hallway, the walk back and a margin")
	check(need >= GameState.shift_length() * Detours.LATE_FRACTION, "never in the late part of a shift")
	GameState.shift_time_left = need - 1.0
	check(not det.should_detour(10, real), "no detour without time to get back and clock out")
	GameState.shift_time_left = need + 1.0
	GameState.powerup_time[&"overdrive"] = 10.0
	check(not det.should_detour(10, real), "no detour while a powerup is running")
	GameState.powerup_time.clear()
	check(det.should_detour(10, real), "detours when there's plenty of time")
	# In a detour when the clock runs down: let go while the clock is still in reach.
	var fake := FakePassage.new()
	var p: Player = ws.player
	det.start(fake, p, true)
	await _frames()
	check(det.active, "in the hallway")
	GameState.shift_time_left = det.return_time(fake) + Detours.RELEASE_SLACK + 5.0
	await _frames()
	check(det.active, "stays while there's time to spare")
	GameState.shift_time_left = det.return_time(fake) + Detours.RELEASE_SLACK - 1.0
	await _frames()
	check(not det.active and fake.finished == 1, "lets go with time left to walk to the clock")
	check(GameState.shift_time_left > 0.0, "released before the shift runs out")
	await _free(ws)


func test_scares_registered() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	for id in [&"parts_float", &"parts_float_behind", &"parts_float_all", &"room_stretch", &"phantom_door", &"steps_linger", &"silence"]:
		check(h.director.events.has(id), "%s registered" % id)
	# Nothing from the backrooms while the player's in the exit hallway.
	GameState.day = 5
	GameState.start_shift()
	var br := _br(ws)
	br.exit_hallway.open(100.0)
	await _wait(3.5)
	ws.player.global_position = Vector3(-6, 0.05, -20)
	await _frames()
	check(not h.director.play(&"silence"), "quiet while in the exit hallway")
	await _free(ws)
