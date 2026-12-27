extends Node
## Headless checks for the horror director, the Workshop's radio rule, the Overtime
## (clock-out threat) and failure. Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_horror_tests.tscn

const Takeover := preload("res://scripts/world/takeover.gd")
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
	for t in [&"test_setup", &"test_ambient_scares_by_day", &"test_every_scare_runs",
			&"test_radio_rule_resolved", &"test_radio_rule_fails", &"test_radio_rule_waits_for_day_2",
			&"test_blackout_restores", &"test_overtime_clock_out_in_time", &"test_overtime_catches_player", &"test_person_clocks_you_out",
			&"test_generated_sounds", &"test_radio_rule_spacing", &"test_overtime_peek_ducks_or_vanishes",
			&"test_overtime_stand_and_cross", &"test_overtime_charge_is_harmless", &"test_lurker_gives_way_to_rule",
			&"test_lurker_cues", &"test_sighting_every_shift", &"test_rule_waits_for_powerup"]:
		current = t
		GameState.reset()
		failed_reasons.clear()
		await call(t)
	print("\n%d horror checks, %d failed" % [checks, failures])
	# Let the last sighting and its audio tail finish before tearing down the mixer.
	await get_tree().create_timer(3.5, true, false, true).timeout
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
	var h: WorkshopHorror = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0  # no reload in tests
	return ws


func _free(ws: Node) -> void:
	if GameState.shift_active:
		GameState.shift_active = false
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


# --- Tests -------------------------------------------------------------------------------

func test_setup() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	check(HorrorDirector.find(get_tree()) == h.director, "director is findable")
	check(h.blackout.lights.size() >= 6, "blackout found the ceiling lights (%d)" % h.blackout.lights.size())
	var tubes := 0
	for l in h.blackout.lights:
		tubes += l.get_meta(&"fixture_meshes", []).size()
	check(tubes >= 6, "each ceiling light knows its tube (%d)" % tubes)
	check(h.radio_rule != null and h.radio_rule.radio != null, "radio rule is wired to the radio")
	check(get_tree().get_first_node_in_group(&"time_clock") != null, "time clock is tagged")
	check(h.director.events.size() >= 10, "Workshop registered its scares (%d)" % h.director.events.size())
	await _free(ws)


func test_ambient_scares_by_day() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 1
	GameState.start_shift()
	var seen := {}
	for i in 30:
		var id: StringName = h.director.play_random()
		if id != &"":
			seen[id] = true
	for id in seen:
		check(h.director.events[id].min_day <= 1, "day 1 only plays day-1 scares (got %s)" % id)
	check(not seen.is_empty(), "day 1 has scares to play")
	await _free(ws)


func test_every_scare_runs() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 5
	GameState.start_shift()
	# Put a loose part far away and behind the player so "part_moved" has something to move.
	var car: Car = ws.cars[0]
	var bumper: Part = car.parts[&"front_bumper"]
	for b in bumper.remaining_bolts():
		b.work(1.0)
	await get_tree().physics_frame
	ws.player.global_position = Vector3(6, 0.05, 6)
	ws.player.rotation.y = 0.0  # looking towards -Z
	bumper.global_position = Vector3(-8, 0.5, 6)
	for id in [&"radio_skip", &"lights_stutter", &"door_bang", &"car_horn", &"footsteps_behind",
			&"part_moved"]:
		if id == &"car_horn":
			# The horn only sounds from a car with no battery.
			for p in [&"front_bumper", &"bonnet", &"battery"]:
				if car.parts.has(p):
					for b in car.parts[p].remaining_bolts():
						b.work(1.0)
			await get_tree().physics_frame
		check(h.director.play(id), "scare %s runs" % id)
	check(bumper.global_position.z > 0.5 and bumper.global_position.z < 1.8, "part was moved into the aisle")
	# Wall clock: only when you're not looking at it.
	ws.player.rotation.y = PI
	check(h.director.play(&"wall_clock"), "wall clock moves")
	check(ws.get_node("WallClock").text != "7:58", "wall clock shows another time")
	# Glimpse: look across the room so a window sits at the edge of view.
	ws.player.global_position = Vector3(0, 0.05, 0)
	ws.player.rotation.y = 0.0  # looking towards -Z, windows at the edge of view
	ws.player.camera.rotation.x = 0.35
	await get_tree().process_frame
	check(h.director.play(&"window_glimpse"), "window glimpse runs")
	check(ws.get_node_or_null("Glimpse") != null, "a figure stands at a window")
	await _free(ws)


func test_radio_rule_resolved() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	var rule := h.radio_rule
	GameState.day = 2
	GameState.start_shift()
	rule.schedule_in(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	check(rule.active, "radio rule triggered")
	check(not h.radio.is_on, "radio is off")
	check(h.director.is_quiet(), "director goes quiet during the threat")
	check(h.director.failure_screen.caption_label.text.contains("radio"), "a caption says the radio went quiet")
	check(rule._swell != null and rule._swell.playing, "the dread swell plays")
	var quiet_db: float = rule._swell.volume_db
	rule.time_left = rule.window * 0.3
	await get_tree().process_frame
	check(rule._swell.volume_db > quiet_db + 10.0, "the swell rises as time runs out")
	check(rule.get_prompt(null).contains("back on"), "radio prompts to switch it back on")
	check(rule.window == RadioRule.FIRST_WINDOW, "first outage gives the longer window")
	# The player can target it.
	check(h.radio.get_node("RadioSwitch").get_meta(&"interact_target") == rule, "radio has an interact target")
	rule.interact(null)
	check(not rule.active and h.radio.is_on, "switching it on resolves the rule")
	check(rule._swell == null, "the swell stops")
	check(not h.director.is_quiet(), "director resumes")
	await _wait(0.2)
	check(failed_reasons.is_empty(), "no failure")
	# Not straight back off: the next outage waits out the re-arm gap.
	check(h.director.tension < 0.0, "a breather before the next ambient scare")
	rule.schedule_in(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	check(not rule.active and h.radio.is_on, "radio can't cut out again right after being switched on")
	check(not h.director.play(&"radio_skip"), "no radio skips right after the rule")
	rule._shift_time += RadioRule.REARM_GAP
	await get_tree().process_frame
	await get_tree().process_frame
	check(rule.active and rule.window == RadioRule.WINDOW, "later outages use the normal window")
	rule.interact(null)
	await _free(ws)


func test_radio_rule_fails() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	var rule := h.radio_rule
	GameState.day = 3
	GameState.start_shift()
	rule.schedule_in(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	check(rule.active, "radio rule triggered")
	rule.time_left = 0.05
	await _wait(0.3)
	check(h.blackout.is_dark, "lights die")
	check(ws.get_node_or_null("OvertimeJumpscare") != null, "something is in front of the player")
	check(not ws.player.input_enabled, "player is frozen for the scare")
	await _wait(1.0)
	check(failed_reasons == ["radio"], "shift failed with reason radio (got %s)" % [failed_reasons])
	check(h.director.failure_screen.is_showing, "failure screen shows")
	check(h.director.failure_screen.reason.text.contains("radio"), "failure screen says why")
	await _free(ws)


func test_radio_rule_waits_for_day_2() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 1
	GameState.start_shift()
	check(h.radio_rule._schedule.is_empty(), "no outage scheduled on day 1")
	GameState.shift_active = false
	GameState.day = 2
	GameState.start_shift()
	check(h.radio_rule._schedule.size() == 1, "one outage scheduled on day 2")
	var s: float = h.radio_rule._schedule[0]
	check(s >= 30.0 and s <= GameState.shift_length() - 30.0, "outage lands inside the shift (%.0f s)" % s)
	await _free(ws)


func test_blackout_restores() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	var l: Light3D = h.blackout.lights[0]
	var tube: MeshInstance3D = l.get_meta(&"fixture_meshes")[0]
	var lit := tube.material_override
	var ambient: float = h.blackout.env.ambient_light_energy
	h.blackout.all_off()
	check(not l.visible and tube.material_override != lit, "light and tube go dark")
	check(h.blackout.env.ambient_light_energy < ambient * 0.2, "ambient light drops")
	h.blackout.restore(0.1)
	await _wait(0.3)
	check(l.visible and tube.material_override == lit, "light and tube come back")
	check(is_equal_approx(h.blackout.env.ambient_light_energy, ambient), "ambient light comes back")
	await _free(ws)


## Before the change is obvious, nobody hunts: a tall person strolls to the clock.
func test_person_clocks_you_out() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.start_shift()
	GameState.shift_time_left = 0.01
	await _wait(0.1)
	ws.player.global_position = Vector3(6, 0.05, 5)
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and not fig.hunting and not fig.charges(), "the person doesn't hunt")
	var probe := OvertimeLurker.new()
	ws.add_child(probe)
	for entry in h.overtime.entries:
		var way := h.overtime._way_to_clock(entry)
		var last := entry
		for p in way:
			check(probe._path_free(last, p), "clear floor from %s to %s" % [last, p])
			last = p
		check(last.distance_to(h.overtime.clock.global_position) < 2.0, "the way ends at the clock")
	probe.free()
	var from := fig.global_position
	await _wait(1.0)
	var moved := from.distance_to(fig.global_position)
	check(moved > 0.6 and moved < 1.6, "they walk calmly (%.2f m in a second)" % moved)
	fig.route = [fig.route.back()]
	fig.global_position = fig.route[0] + Vector3(0, 0, -0.5)
	await _wait(1.0)
	check(failed_reasons.is_empty(), "there is a moment after the punch")
	await _wait(1.2)
	check(failed_reasons == ["overtime"], "the shift is lost once they clock out (got %s)" % [failed_reasons])
	check(ws.player.global_position.distance_to(fig.global_position) > 2.0, "without going near the player")
	await _free(ws)


func test_overtime_clock_out_in_time() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.start_shift()
	GameState.shift_time_left = 0.01
	await _wait(0.1)
	check(h.overtime.active, "overtime starts when the timer hits zero")
	check(h.director.is_quiet(), "no ambient scares in overtime")
	h.overtime.advance_to(OvertimeThreat.CALL_DELAY + 0.1)
	await get_tree().process_frame
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	check(h.overtime.figure != null, "the Overtime arrives")
	var fig := h.overtime.figure
	ws.player.global_position = Vector3(1.8, 0.05, 6.5)
	check(fig.global_position.distance_to(ws.player.global_position) > 10.0, "it comes in from far away")
	GameState.clock_out()
	await get_tree().process_frame
	check(not h.overtime.active, "clocking out ends overtime")
	check(not is_instance_valid(fig) or fig.is_queued_for_deletion(), "the Overtime is gone")
	await _wait(2.0)
	check(not h.blackout.is_dark and h.blackout.lights[0].visible, "lights come back on")
	check(failed_reasons.is_empty(), "no failure")
	await _free(ws)


func test_overtime_catches_player() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.start_shift()
	GameState.shift_time_left = 0.01
	await _wait(0.1)
	Takeover.reached = OvertimeFigure.CHARGE_STAGE
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig := h.overtime.figure
	check(fig != null and fig.hunting, "the Overtime hunts")
	var start_d := fig.global_position.distance_to(ws.player.global_position)
	await _wait(0.5)
	check(fig.global_position.distance_to(ws.player.global_position) < start_d, "it walks towards the player")
	check(fig.current_speed() < ws.player.WALK, "it starts slower than walking pace")
	fig.age = 100.0
	check(fig.current_speed() < ws.player.SPRINT, "even at full speed you can outrun it")
	# Let it reach the player.
	fig.global_position = ws.player.global_position + Vector3(0, 0, -1.2)
	await _wait(1.5)
	check(failed_reasons == ["overtime"], "shift failed with reason overtime (got %s)" % [failed_reasons])
	check(h.director.failure_screen.is_showing, "failure screen shows")
	await _free(ws)


func test_generated_sounds() -> void:
	for id in [&"car_horn", &"stinger", &"overtime_bell", &"dread_swell"]:
		var s := HorrorSounds.stream(id)
		check(s != null and s.get_length() > 0.5, "%s is generated" % id)


func test_radio_rule_spacing() -> void:
	# Two outages a shift (day 4+) still keep the re-arm gap between them.
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	var rule := h.radio_rule
	GameState.day = 5
	GameState.start_shift()
	rule._schedule.clear()
	rule.schedule_in(0.0)
	rule.schedule_in(5.0)
	await get_tree().process_frame
	await get_tree().process_frame
	check(rule.active, "first outage")
	rule.interact(null)
	rule._shift_time += 10.0
	await get_tree().process_frame
	check(not rule.active, "second outage held back by the gap")
	rule._shift_time += RadioRule.REARM_GAP
	await get_tree().process_frame
	await get_tree().process_frame
	check(rule.active, "second outage comes once the gap has passed")
	rule.interact(null)
	await _free(ws)


## Stands the player at pos and turns them to look at target.
func _look(ws: Node, pos: Vector3, target: Vector3) -> void:
	var p = ws.player
	p.global_position = pos
	var cam: Camera3D = p.camera
	var v := target - pos
	p.rotation.y = atan2(-v.x, -v.z)
	await get_tree().physics_frame
	var c := cam.global_position
	var flat := Vector2(target.x - c.x, target.z - c.z).length()
	cam.rotation.x = atan2(target.y - c.y, flat)
	await get_tree().physics_frame


## Tries a few standing spots and directions until the lurker finds somewhere to be.
func _spawn_lurker(ws: Node, h: WorkshopHorror, mode: OvertimeLurker.Mode) -> OvertimeLurker:
	var views := [[Vector3(0, 0.05, 5), Vector3(0, 1.6, -7)], [Vector3(0, 0.05, 5), Vector3(-7, 1.6, -2)],
		[Vector3(0, 0.05, 5), Vector3(7, 1.6, -2)], [Vector3(-3, 0.05, 4), Vector3(4, 1.6, -6)],
		[Vector3(3, 0.05, 4), Vector3(-4, 1.6, -6)], [Vector3(0, 0.05, -5.5), Vector3(0, 1.6, 7)],
		[Vector3(-7, 0.05, 4), Vector3(7, 1.6, 4)], [Vector3(7, 0.05, 0), Vector3(-7, 1.6, 0)]]
	for v in views:
		await _look(ws, v[0], v[1])
		if h._lurk(mode):
			return h.lurker
	return null


func test_overtime_peek_ducks_or_vanishes() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 2
	GameState.start_shift()
	check(h.director.events.has(&"overtime_peek"), "peek is a Workshop scare")
	check(h.director.events[&"overtime_peek"].min_day == 2, "peeking starts on day 2")
	var outcomes := {}
	for i in 6:
		var l := await _spawn_lurker(ws, h, OvertimeLurker.Mode.PEEK)
		check(l != null, "found somewhere to peek from (try %d)" % i)
		if l == null:
			break
		check(not l.allow_charge, "no charging on day 2")
		var cam: Vector3 = ws.player.camera.global_position
		check(not l._clear(cam, l.figure.global_position + Vector3.UP * 1.3), "its body is hidden behind something")
		check(l._clear(cam, l.look_point()), "its head shows")
		check(not l.is_seen(), "it turns up where the player isn't looking")
		var result := [&""]
		l.finished.connect(func(how): result[0] = how)
		await _look(ws, ws.player.global_position, l.look_point())
		check(l.is_seen(), "looking at it counts as seeing it")
		await _wait(1.5)
		check(result[0] == &"ducked" or result[0] == &"vanished", "seen, it ducks or vanishes (got %s)" % result[0])
		check(not is_instance_valid(l), "and it's gone")
		outcomes[result[0]] = true
	check(failed_reasons.is_empty(), "a sighting never fails the shift")
	check(GameState.shift_active, "the shift carries on")
	await _free(ws)


func test_overtime_stand_and_cross() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 2
	GameState.start_shift()
	var l := await _spawn_lurker(ws, h, OvertimeLurker.Mode.STAND)
	check(l != null, "found somewhere to stand in the open")
	if l:
		var result := [&""]
		l.finished.connect(func(how): result[0] = how)
		check(not l.is_seen(), "standing at the edge of view, not dead ahead")
		await _wait(0.5)
		check(is_instance_valid(l) and l.figure.visible, "it waits to be noticed")
		await _look(ws, ws.player.global_position, l.look_point())
		await _wait(2.6)
		check(result[0] == &"vanished", "noticed, it holds still a moment then vanishes (got %s)" % result[0])
	var c := await _spawn_lurker(ws, h, OvertimeLurker.Mode.CROSS)
	check(c != null, "found two bits of cover to walk between")
	if c:
		var result := [&""]
		c.finished.connect(func(how): result[0] = how)
		var start := c.figure.global_position
		await _wait(1.0)
		check(is_instance_valid(c) and c.figure.global_position.distance_to(start) > 0.6, "it walks across")
		c.figure.global_position = c.cross_to
		await _wait(0.2)
		check(result[0] == &"unseen" or result[0] == &"vanished", "at the far side it's gone (got %s)" % result[0])
	# Unnoticed for too long, it slips away on its own.
	var u := await _spawn_lurker(ws, h, OvertimeLurker.Mode.STAND)
	if u:
		var result := [&""]
		u.finished.connect(func(how): result[0] = how)
		u.life = 0.1
		await _wait(0.3)
		check(result[0] == &"unseen", "unnoticed, it slips away (got %s)" % result[0])
	check(failed_reasons.is_empty(), "no failure")
	await _free(ws)


func test_overtime_charge_is_harmless() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 3
	GameState.start_shift()
	check(h.director.events[&"overtime_charge"].min_day == 3, "charging starts on day 3")
	Takeover.reached = OvertimeFigure.CHARGE_STAGE - 1
	check(not h.director.events[&"overtime_charge"].fn.call(), "no charging while it passes for a person")
	var early := await _spawn_lurker(ws, h, OvertimeLurker.Mode.STAND)
	if early:
		check(not early.allow_charge, "a sighting of the person never ends in a charge")
		early.free()
	Takeover.reached = OvertimeFigure.CHARGE_STAGE
	var l := await _spawn_lurker(ws, h, OvertimeLurker.Mode.CHARGE)
	check(l != null, "found somewhere behind the player")
	if l:
		var cam: Vector3 = ws.player.camera.global_position
		var fwd: Vector3 = -ws.player.camera.global_basis.z
		check(l.allow_charge, "the changed figure may charge")
		check(fwd.dot((l.figure.global_position - cam).normalized()) < 0.0, "it starts behind the player")
		var result := [&""]
		l.finished.connect(func(how): result[0] = how)
		await _wait(0.3)
		check(l.state == &"waiting", "it waits until the player turns round")
		var player_pos: Vector3 = ws.player.global_position
		await _look(ws, player_pos, l.look_point())
		var closest := [100.0]
		for i in 80:
			await _wait(0.05)
			if is_instance_valid(l) and l.figure and l.figure.visible:
				closest[0] = minf(closest[0], l._player_dist())
			if result[0] != &"":
				break
		check(result[0] == &"charged", "it runs at the player (got %s)" % result[0])
		check(closest[0] < 3.0, "it gets right up close (%.1f m)" % closest[0])
		await _wait(0.8)
	check(failed_reasons.is_empty(), "the charge never fails the shift")
	check(ws.player.input_enabled, "the player keeps control")
	check(GameState.shift_active, "the shift carries on")
	await _free(ws)


func test_lurker_gives_way_to_rule() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 2
	GameState.start_shift()
	var l := await _spawn_lurker(ws, h, OvertimeLurker.Mode.STAND)
	check(l != null, "lurker is out")
	check(not h._lurk(OvertimeLurker.Mode.PEEK), "only one at a time")
	h.radio_rule.schedule_in(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	check(h.radio_rule.active, "radio rule triggered")
	check(not is_instance_valid(l), "the lurker leaves when the radio cuts out")
	h.radio_rule.interact(null)
	await _free(ws)


func test_lurker_cues() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 2
	GameState.start_shift()
	var l := await _spawn_lurker(ws, h, OvertimeLurker.Mode.STAND)
	check(l != null, "lurker is out")
	if l == null:
		await _free(ws)
		return
	check(l.life >= 25.0, "it waits long enough to be noticed (%.0f s)" % l.life)
	check(l._cue_timer <= OvertimeLurker.FIRST_CUE.y, "the first cue comes within a couple of seconds")
	l._cue_timer = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	check(l.cues_played.size() == 1, "unnoticed, it gives a cue (%s)" % [l.cues_played])
	# The light nearest it flickers, then comes back to full.
	var near: Light3D = null
	var best := 7.0
	for li in get_tree().get_nodes_in_group(&"area_lights"):
		var d: float = (li.global_position - l.figure.global_position).length()
		if li.visible and d < best:
			near = li
			best = d
	check(near != null, "there's a ceiling light near it")
	# The first cue may itself have been a flicker that's still dimming this light: put it back
	# to full before measuring, or `full` can be read mid-dip.
	l._restore_light()
	var full := near.light_energy if near else 0.0
	check(l.play_cue(&"flicker") == &"flicker", "the nearest light can flicker")
	var dipped := false
	for i in 40:
		await get_tree().process_frame
		if near and near.light_energy < full * 0.5:
			dipped = true
			break
	check(dipped, "the light dips")
	for id in [&"knock", &"drop", &"tap", &"spanner", &"creak"]:
		check(l.play_cue(id) == id, "cue %s plays" % id)
	var g := l.play_cue(&"gofers")
	check(g == &"gofers" or (g != &"gofers" and get_tree().get_nodes_in_group(&"gofers").is_empty()), "with no Gofers it plays another cue")
	check(not h.director.play(&"door_bang"), "no other scares while it's out")
	# Cues never repeat back to back.
	var last: StringName = l.cues_played[-1]
	for i in 8:
		var c := l.play_cue()
		check(c != last, "no cue twice running (%s after %s)" % [c, last])
		last = c
	l.queue_free()
	await get_tree().process_frame
	check(near == null or is_equal_approx(near.light_energy, full), "the light is back to normal when it goes")
	check(failed_reasons.is_empty(), "no failure")
	await _free(ws)


func test_sighting_every_shift() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	GameState.day = 1
	GameState.start_shift()
	check(h.sighting_due == INF, "no booked sighting on day 1")
	GameState.shift_active = false
	GameState.day = 2
	GameState.start_shift()
	var len: float = GameState.shift_length()
	check(h.sighting_due >= len * 0.2 - 0.01 and h.sighting_due <= len * 0.65 + 0.01, "a sighting is booked mid-shift (%.0f s)" % h.sighting_due)
	await _look(ws, Vector3(0, 0.05, 5), Vector3(-7, 1.6, -2))
	h._shift_clock = h.sighting_due
	await get_tree().process_frame
	await get_tree().process_frame
	check(h.sightings_this_shift == 1, "it plays when due")
	check(h.lurker != null and is_instance_valid(h.lurker), "the Overtime is on the floor")
	check(h.sighting_due == INF, "only one booked per shift")
	if h.lurker and is_instance_valid(h.lurker):
		h.lurker.queue_free()
	# A sighting the director already picked this shift counts.
	GameState.shift_active = false
	GameState.start_shift()
	await get_tree().process_frame
	check(h.sightings_this_shift == 0, "count resets each shift")
	check(h.director.play(&"overtime_peek") or h.director.play(&"overtime_stand"), "director plays one")
	check(h.sightings_this_shift == 1, "and it counts")
	if h.lurker and is_instance_valid(h.lurker):
		h.lurker.queue_free()
	h._shift_clock = h.sighting_due
	await get_tree().process_frame
	check(h.sightings_this_shift == 1 and h.sighting_due == INF, "no second one booked on top")
	await _free(ws)


## A rule never starts while Coffee or Overdrive is running, waits a little after it ends,
## and is dropped if it's been held into the last stretch of the shift.
func test_rule_waits_for_powerup() -> void:
	var ws = await _workshop()
	var h: WorkshopHorror = ws.get_node("Horror")
	var rule := h.radio_rule
	GameState.day = 3
	GameState.start_shift()
	GameState.powerup_time[&"coffee"] = 5.0
	rule.schedule_in(0.0)
	await _wait(0.3)
	check(not rule.active and h.radio.is_on, "no outage while a powerup is running")
	GameState.powerup_time.clear()
	await _wait(0.3)
	check(not rule.active, "still waits just after the powerup ends")
	rule._since_powerup = rule.powerup_grace
	await get_tree().process_frame
	await get_tree().process_frame
	check(rule.active, "comes up once the grace is over")
	rule.interact(null)
	# Held into the end of the shift: dropped rather than landing on the clock-out.
	rule._last_end = -INF
	GameState.powerup_time[&"coffee"] = 5.0
	rule.schedule_in(0.0)
	await get_tree().process_frame
	GameState.powerup_time.clear()
	rule._since_powerup = INF
	GameState.shift_time_left = rule.end_margin * 0.4
	await get_tree().process_frame
	await get_tree().process_frame
	check(not rule.active and rule._schedule.is_empty(), "a rule held to the last stretch is dropped")
	await _free(ws)
