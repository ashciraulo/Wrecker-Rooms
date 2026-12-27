extends Node
var checks := 0
var failures := 0

func _ready() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 10:
			printerr("FAIL ",label)

func run() -> void:
	GameState.reset()
	GameState.autosave_enabled = false
	Prop.muted = true
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	GameState.start_shift()
	var room := ws.get_area(&"pipeworks") as Pipeworks
	var rule := ws.get_node("PipeworksHorror").rule as PressureRule
	check(rule._schedule.size() == 3, "three standard-shift opportunities")
	GameState.owned[&"longer_shifts"] = 1
	rule._on_shift_started(1)
	check(rule._schedule.size() == 4, "four extended-shift opportunities")
	for i in range(1,4):
		check(rule._schedule[i]-rule._schedule[i-1] > 55, "distributed over shift")
	ws.player.global_position = room.to_global(Vector3(-7,0,-63))
	ws.sync_areas()
	rule._inside_time = 50
	check(not rule._can_trigger(),"no warning when exploring long hall")
	ws.player.global_position = room.to_global(Vector3(7,0,21))
	for i in 260:
		GameState.shift_time_left = 300-i
		rule._process(1)
		if rule.active and rule.window-rule.time_left >= 12:
			rule._on_bled(rule.valve)
	check(GameState.get_stat(&"valves_bled") == 4, "can finish four valves during one extended shift")
	# Follow the perceived sound in half-metre increments from every junction.
	for v in room.valves:
		rule.valve = v
		rule._map_junctions()
		for origin in rule._junctions:
			var here: Vector3 = origin
			for i in 210:
				ws.player.global_position = room.to_global(here)
				rule._locate()
				var next := room.to_local(rule._guide)
				if here.distance_to(v.position) < 1.4:
					break
				here = here.move_toward(next,.5)
			check(here.distance_to(v.position) < 1.4,"guide from %s to %s stopped at %s" % [origin,v.position,here])
	rule.valve = null
	rule._cancel()
	GameState.shift_time_left = 160
	Prop.clear()
	Prop.muted = false
	for key in ["idle","wrong_channel","bought_gofer","clocked_out","time_up","pressure_bled","phone_answered"]:
		check(not Prop.event_random(key),"quiet: " + key)
	check(Prop.event("siren_intro"),"first warning")
	Prop._process(15)
	check(not Prop.event("siren_intro"),"no repeat")
	check(not Prop.is_speaking(),"no queued chatter")
	Prop.muted = true
	await get_tree().create_timer(2).timeout
	ws.queue_free()
	await get_tree().create_timer(3).timeout
	print(checks," checks, ",failures," failed")
	get_tree().quit(int(failures>0))
