class_name AssemblyHorror
extends Node
## The Assembly's horror: the keep-the-line-moving rule, the reveal set piece, and the
## area's scares. Scares only run while the player is in the Assembly.
##
##   day 1+ in the Assembly  the line stops dead and everything goes quiet; a horn in the
##                           fog at the entry; Prop reads a roll call off the name tags
##   after a few days        the wrecker arms stop and turn to watch you; the next car's
##                           tag reads YOU; the Auditor stands by the old clock spot
##
## The reveal plays when the second-to-last Assembly set is done: the line stops, the
## lights drop to red, and Prop says what the cars are.

## The Assembly. Duck-typed: line (AssemblyLine), player, is_player_inside(),
## glimpse_spots() -> Array[Vector3] (global), env (Environment, optional).
var area: Node3D
var director: HorrorDirector
var rule: LineRule
var _rng := RandomNumberGenerator.new()


func _init(p_area: Node3D = null) -> void:
	area = p_area
	name = "AssemblyHorror"


func _ready() -> void:
	_rng.randomize()
	if area == null:
		area = get_parent()
	director = HorrorDirector.find(get_tree())
	rule = LineRule.new()
	add_child(rule)
	rule.setup(area.line, area.player)
	rule.backlog_changed.connect(area.line.set_backlog)
	if director:
		director.register_event(&"line_stops", _line_stops, 1.0, 1, 180.0)
		director.register_event(&"entry_horn", _entry_horn, 0.8, 1)
		director.register_event(&"roll_call", _roll_call, 0.6, 1, 600.0)
		director.register_event(&"arms_watch", _arms_watch, 1.0, 1, 300.0)
		director.register_event(&"tag_reads_you", _tag_reads_you, 0.7, 1, 600.0)
		director.register_event(&"auditor_by_clock", _auditor_glimpse, 0.9, 1, 300.0)
	GameState.quota_set_completed.connect(_on_set_completed)
	GameState.clocked_out.connect(func(_d, _s): _count_day())


func _inside() -> bool:
	return area != null and area.is_player_inside()


## Days the player has worked in the Assembly (the rule escalates on these, not the day count).
func _count_day() -> void:
	if GameState.get_stat(&"line_shipped") > 0 or _inside():
		GameState.bump_stat(&"line_days")


func _days_here() -> int:
	return GameState.get_stat(&"line_days")


# --- The reveal ------------------------------------------------------------------------------

func _on_set_completed(index: int) -> void:
	if index == Finale.final_index() - 1:
		reveal()


func reveal() -> void:
	if GameState.flags.get("assembly.revealed", false):
		return
	GameState.flags["assembly.revealed"] = true
	var line: AssemblyLine = area.line
	line.set_process(false)
	for arm in line.arms:
		arm.watch_target = area.player
	var env: Environment = area.env if "env" in area else null
	var old := {}
	if env:
		old = {"ambient": env.ambient_light_color, "fog": env.fog_light_color}
		var tw := create_tween().set_parallel(true)
		tw.tween_property(env, "ambient_light_color", Color(0.5, 0.08, 0.05), 3.0)
		tw.tween_property(env, "fog_light_color", Color(0.25, 0.03, 0.02), 3.0)
	HorrorSounds.play_2d(&"dread_swell", -10.0)
	Prop.clear()
	Prop.event("as_reveal")
	if Prop.is_speaking():
		await Prop.queue_finished
	else:
		await get_tree().create_timer(3.0).timeout
	for arm in line.arms:
		arm.watch_target = null
	line.set_process(true)
	if env and not old.is_empty():
		var tw2 := create_tween().set_parallel(true)
		tw2.tween_property(env, "ambient_light_color", old.ambient, 4.0)
		tw2.tween_property(env, "fog_light_color", old.fog, 4.0)


# --- Scares ---------------------------------------------------------------------------------

## The line stops. The hum cuts out. Nothing moves for a few seconds. Then it carries on.
func _line_stops() -> bool:
	if not _inside() or area.line._moving > 0:
		return false
	var line: AssemblyLine = area.line
	var hum: AudioStreamPlayer3D = line.get_node_or_null("BeltHum")
	Sfx.play_3d(&"clunk", line.to_global(Vector3(0, 1, 0)), 2.0, 0.5, 0.0)
	if hum:
		hum.stream_paused = true
	for arm in line.arms:
		arm.set_physics_process(false)
	var tw := create_tween()
	tw.tween_interval(_rng.randf_range(4.0, 7.0))
	tw.tween_callback(func():
		Sfx.play_3d(&"clunk", line.to_global(Vector3(0, 1, 0)), 0.0, 0.7, 0.0)
		if hum and is_instance_valid(hum):
			hum.stream_paused = false
		for arm in line.arms:
			if is_instance_valid(arm):
				arm.set_physics_process(true))
	return true


## A horn from out in the fog where the cars come from.
func _entry_horn() -> bool:
	if not _inside():
		return false
	var at: Vector3 = area.line.to_global(Vector3(AssemblyLine.ENTRY_X - 8.0, 1.0, _rng.randf_range(-6.0, 6.0)))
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
	for c in area.line.cars:
		if c != null and is_instance_valid(c) and c.has_meta(&"name_tag"):
			names.append(String(c.get_meta(&"name_tag")).capitalize())
	if names.is_empty():
		return false
	Prop.say("Roll call. %s." % ". ".join(names))
	Prop.say("And you. Present." if _days_here() >= 2 else "Everyone's here. Lovely.")
	return true


## The wrecker arms stop work and turn, slowly, to look at you.
func _arms_watch() -> bool:
	if not _inside() or _days_here() < 2 or area.line.arms.is_empty():
		return false
	for arm in area.line.arms:
		arm.watch_target = area.player
	Sfx.play_3d(&"building_creak", area.player.global_position + Vector3(0, 2, 3), 0.0, 1.4, 0.1)
	var tw := create_tween()
	tw.tween_interval(_rng.randf_range(4.0, 6.0))
	tw.tween_callback(func():
		for arm in area.line.arms:
			if is_instance_valid(arm):
				arm.watch_target = null)
	return true


## The next car out of the fog has your name on its tag.
func _tag_reads_you() -> bool:
	if not _inside() or _days_here() < 3:
		return false
	area.line.set_meta(&"next_name", "YOU")
	return true


## The Auditor, standing in the fog near the exit spot, looking at you. Gone when you look.
func _auditor_glimpse() -> bool:
	if not _inside() or _days_here() < 2:
		return false
	var p: Node3D = area.player
	var options: Array = []
	for s in area.glimpse_spots():
		var d := _view_dot(s + Vector3.UP)
		var dist: float = s.distance_to(p.global_position)
		if d > 0.3 and d < 0.9 and dist > 12.0 and dist < 45.0:
			options.append(s)
	if options.is_empty():
		return false
	var at: Vector3 = options.pick_random()
	var fig := Node3D.new()
	fig.name = "AuditorGlimpse"
	area.add_child(fig)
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
		if _view_dot(fig.global_position + Vector3.UP * 1.4) > 0.97:
			seen[0] += 0.1
		if seen[0] >= 0.4 or p.global_position.distance_to(start) > 3.0 or seen[1] > 9.0:
			fig.queue_free())
	return true


func _view_dot(pos: Vector3) -> float:
	var p: Node3D = area.player
	if p == null or not ("camera" in p) or p.camera == null:
		return 0.0
	var cam: Camera3D = p.camera
	return (-cam.global_basis.z).dot((pos - cam.global_position).normalized())
