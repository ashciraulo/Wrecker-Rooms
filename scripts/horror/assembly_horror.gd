class_name AssemblyHorror
extends AreaHorror
## The Assembly's horror: the keep-the-line-moving rule (LineRule), the reveal set piece,
## the Overtime's ways in, and the area's scares (only while the player is in the Assembly).
##
##   from the first day here  the line stops dead and everything goes quiet; a horn in the
##                            fog at the entry; Prop reads a roll call off the name tags
##   after a couple of days   the wrecker arms stop and turn to watch you; the Auditor
##                            stands out in the fog by the old clock's walkway
##   after three              the next car's tag reads YOU
##
## The reveal plays when the second-to-last Assembly set is done: the line stops, the light
## goes red, and Prop says what the cars are.

var rule: LineRule
var assembly: Assembly


func _init(p_workshop: Workshop = null, p_area: WreckArea = null) -> void:
	super(p_workshop, p_area)
	name = "AssemblyHorror"


func _setup() -> void:
	assembly = area as Assembly
	rule = LineRule.new()
	add_child(rule)
	rule.setup(assembly, workshop.player)
	rule.backlog_changed.connect(assembly.set_backlog)
	for e in Assembly.OVERTIME_ENTRIES:
		add_entry(e)
	register(&"line_stops", _line_stops, 1.0, 1, 180.0)
	register(&"entry_horn", _entry_horn, 0.8, 1)
	register(&"roll_call", _roll_call, 0.6, 1, 600.0)
	register(&"arms_watch", _arms_watch, 1.0, 1, 300.0)
	register(&"tag_reads_you", _tag_reads_you, 0.7, 1, 600.0)
	register(&"auditor_by_clock", _auditor_glimpse, 0.9, 1, 300.0)
	GameState.quota_set_completed.connect(_on_set_completed)
	GameState.clocked_out.connect(func(_d, _s): _count_day())
	_rule_sign()


func _inside() -> bool:
	return in_area()


## Days the player has worked in the Assembly (the rule and scares escalate on these).
func _count_day() -> void:
	if _inside() or GameState.get_stat(&"line_shipped") > 0 and GameState.area_reached("assembly"):
		GameState.bump_stat(&"line_days")


func _days_here() -> int:
	return GameState.get_stat(&"line_days")


## The rule, posted on the island's back panel beside the board.
func _rule_sign() -> void:
	var base := Vector3(-5.6, 2.3, Assembly.ISLAND_Z + 1.5)
	var paper := Greybox.mat(Color(0.9, 0.88, 0.8), 0.0, false)
	Art.box(assembly, base, Vector3(1.3, 0.9, 0.01), paper)
	var lines := ["RULE OF THE LINE", "KEEP THE LINE MOVING.", "When the backlog passes", "the red mark, SHIP A CAR.", "Strip it, or SEND it."]
	for k in lines.size():
		var l := Greybox.label(assembly, lines[k], base + Vector3(0, 0.3 - k * 0.15, -0.01), 0.0028 if k > 0 else 0.0035,
			Color(0.6, 0.08, 0.05) if k <= 1 else Color(0.15, 0.15, 0.15), 32)
		l.rotation.y = PI


# --- The reveal ------------------------------------------------------------------------------

func _on_set_completed(index: int) -> void:
	if index == Finale.final_index() - 1:
		reveal()


func reveal() -> void:
	if GameState.flags.get("assembly.revealed", false):
		return
	GameState.flags["assembly.revealed"] = true
	var line: AssemblyLine = assembly.line
	line.set_process(false)
	_arms_look(true)
	var env: Environment = assembly.env
	var old := {}
	if env:
		old = {"ambient": env.ambient_light_color, "fog": env.fog_light_color}
		var tw := create_tween().set_parallel(true)
		tw.tween_property(env, "ambient_light_color", Color(0.5, 0.08, 0.05), 3.0)
		tw.tween_property(env, "fog_light_color", Color(0.25, 0.03, 0.02), 3.0)
	var swell := HorrorSounds.play_2d(&"dread_swell", -10.0)
	Prop.event("as_reveal")
	if Prop.is_speaking():
		await Prop.queue_finished
	else:
		await get_tree().create_timer(3.0).timeout
	_arms_look(false)
	line.set_process(true)
	if swell and is_instance_valid(swell):
		swell.queue_free()
	if env and not old.is_empty():
		var tw2 := create_tween().set_parallel(true)
		tw2.tween_property(env, "ambient_light_color", old.ambient, 4.0)
		tw2.tween_property(env, "fog_light_color", old.fog, 4.0)


# --- Scares ---------------------------------------------------------------------------------

## The line stops. The hum cuts out. Nothing moves for a few seconds. Then it carries on.
func _line_stops() -> bool:
	if not _inside() or assembly.line.moving > 0:
		return false
	var line: AssemblyLine = assembly.line
	var hum: AudioStreamPlayer3D = line.get_node_or_null("BeltHum")
	Sfx.play_3d(&"clunk", line.to_global(Vector3(0, 1, 0)), 2.0, 0.5, 0.0)
	if hum:
		hum.stream_paused = true
	for arm in assembly.arms:
		arm.set_physics_process(false)
	var tw := create_tween()
	tw.tween_interval(_rng.randf_range(4.0, 7.0))
	tw.tween_callback(func():
		Sfx.play_3d(&"clunk", line.to_global(Vector3(0, 1, 0)), 0.0, 0.7, 0.0)
		if hum and is_instance_valid(hum):
			hum.stream_paused = false
		for arm in assembly.arms:
			if is_instance_valid(arm):
				arm.set_physics_process(true))
	return true


## A horn from out in the fog where the cars come from.
func _entry_horn() -> bool:
	if not _inside():
		return false
	var at: Vector3 = assembly.to_global(Vector3(AssemblyLine.ENTRY_X - 8.0, 1.0, _rng.randf_range(-6.0, 6.0)))
	var h := HorrorSounds.play(&"car_horn", at, -1.0, _rng.randf_range(0.8, 0.92))
	if h:
		h.max_distance = 90.0
		var tw := create_tween()
		tw.tween_interval(_rng.randf_range(0.6, 1.4))
		tw.tween_callback(func(): if is_instance_valid(h): h.stop())
	return true


## Prop reads the names off the tags on the line, one by one. The last one is yours.
func _roll_call() -> bool:
	if not _inside() or Prop.is_speaking():
		return false
	var names: Array[String] = []
	for c in assembly.cars:
		if c != null and is_instance_valid(c) and c.has_meta(&"name_tag"):
			names.append(String(c.get_meta(&"name_tag")).capitalize())
	if names.is_empty():
		return false
	Prop.say("Roll call. %s." % ". ".join(names))
	Prop.say("And you. Present." if _days_here() >= 2 else "Everyone's here. Lovely.")
	return true


## The wrecker arms stop work and turn, slowly, to look at you.
func _arms_watch() -> bool:
	if not _inside() or _days_here() < 2 or assembly.arms.is_empty():
		return false
	_arms_look(true)
	Sfx.play_3d(&"building_creak", player().global_position + Vector3(0, 2, 3), 0.0, 1.4, 0.1)
	later(_rng.randf_range(4.0, 6.0), func(): _arms_look(false))
	return true


## Stops the arms and turns them to face the player, or lets them get back to work.
func _arms_look(on: bool) -> void:
	for arm in assembly.arms:
		if not is_instance_valid(arm):
			continue
		arm.set_physics_process(not on)
		if on:
			var tw := arm.create_tween()
			tw.tween_method(func(_t): if is_instance_valid(arm) and player(): arm._aim_at(player().camera.global_position, 0.03), 0.0, 1.0, 2.0)


## The next car out of the fog has your name on its tag.
func _tag_reads_you() -> bool:
	if not _inside() or _days_here() < 3:
		return false
	assembly.line.set_meta(&"next_name", "YOU")
	return true


## The Auditor, standing in the fog near the exit spot, looking at you. Gone when you look.
func _auditor_glimpse() -> bool:
	if not _inside() or _days_here() < 2:
		return false
	var p: Node3D = player()
	var options: Array = []
	var near = ScareSpot.near_view(p, &"assembly", 12.0, 26.0, 0.3, 0.9, _rng)
	if near != null:
		options.append(near)
	else:
		for s in assembly.glimpse_spots():
			var d := view_dot(s + Vector3.UP)
			var dist: float = s.distance_to(p.global_position)
			if d > 0.3 and d < 0.9 and dist > 12.0 and dist < 45.0:
				options.append(s)
	if options.is_empty():
		return false
	var at: Vector3 = options.pick_random()
	var fig := Node3D.new()
	fig.name = "AuditorGlimpse"
	assembly.add_child(fig)
	fig.global_position = at
	var flat := Vector3(p.global_position.x, at.y, p.global_position.z)
	if flat.distance_to(at) > 0.1:
		fig.look_at(flat, Vector3.UP)
	var black := Greybox.mat(Color(0.03, 0.03, 0.035), 0.0, false)
	Art.box(fig, Vector3(0, 1.05, 0), Vector3(0.5, 1.1, 0.25), black)
	Art.box(fig, Vector3(0, 1.85, 0), Vector3(0.26, 0.32, 0.24), black)
	Art.box(fig, Vector3(0, 1.4, 0.13), Vector3(0.08, 0.3, 0.01), Greybox.mat(Color(0.12, 0.25, 0.6), 0.0, false))  # a lanyard
	for sx in [-0.14, 0.14]:
		Art.box(fig, Vector3(sx, 0.25, 0), Vector3(0.12, 0.5, 0.12), black)
		Art.box(fig, Vector3(sx * 2.2, 0.95, 0), Vector3(0.1, 1.0, 0.1), black)
	var start := p.global_position
	var seen := [0.0, 0.0]
	var watch := Timer.new()
	watch.wait_time = 0.1
	watch.autostart = true
	fig.add_child(watch)
	watch.timeout.connect(func():
		if not is_instance_valid(p):
			fig.queue_free()
			return
		seen[1] += 0.1
		if view_dot(fig.global_position + Vector3.UP * 1.4) > 0.97:
			seen[0] += 0.1
		if seen[0] >= 0.4 or p.global_position.distance_to(start) > 3.0 or seen[1] > 9.0:
			fig.queue_free())
	return true
