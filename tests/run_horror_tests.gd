extends Node
## Headless checks for the horror director, the Workshop's radio rule, the Overtime
## (clock-out threat) and failure. Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_horror_tests.tscn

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
			&"test_blackout_restores", &"test_overtime_clock_out_in_time", &"test_overtime_catches_player",
			&"test_generated_sounds"]:
		current = t
		GameState.reset()
		failed_reasons.clear()
		await call(t)
	print("\n%d horror checks, %d failed" % [checks, failures])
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
			&"part_moved", &"prop_wrong_channel"]:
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
	# Second outage uses the normal window.
	rule.schedule_in(0.0)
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
