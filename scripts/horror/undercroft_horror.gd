class_name UndercroftHorror
extends Node3D
## The Undercroft's horror, on top of the shared director, blackout and Overtime. Adds:
##   - the area's rule, TorchRule: never let your torch die in an unlit section
##   - the Overtime down here: it comes up the ramp or out of the dark rows
##   - car park scares: the Auditor at the edge of the torch beam, a sodium bank stuttering,
##     headlights flashing in an empty car, footsteps that stop a beat after you do, a loose
##     part dragged off into the dark (Prop charges you for it on the payslip), a knock in
##     the pipes
##   - the story scare when the third quota set is done: every light goes, Prop talks
## Added by the Workshop after the other areas' horror.

## Where the Overtime comes from down here (Undercroft space).
const ENTRIES := [Vector3(29.0, 0, 0), Vector3(27.0, 0, -12.0), Vector3(27.0, 0, 12.0), Vector3(-22.5, 0, -13.5)]
const BLACKOUT_SET := 2  # index within the Undercroft's quota sets (the third set)
const BLACKOUT_TIME := 14.0

var workshop: Node3D
var undercroft: Node3D
var director: HorrorDirector
var overtime: OvertimeThreat
var rule: TorchRule
## Parts dragged off this shift (Prop deducts for them).
var scattered := 0
var _rng := RandomNumberGenerator.new()
var _follow_steps := 0.0
var _follow_left := 0
var _was_moving := false
var _blackout_running := false


func _init(p_workshop: Node3D = null, p_undercroft: Node3D = null) -> void:
	workshop = p_workshop
	undercroft = p_undercroft
	name = "UndercroftHorror"


func _ready() -> void:
	_rng.randomize()
	if workshop == null:
		workshop = get_parent()
	var wh := workshop.get_node_or_null("Horror")
	director = wh.director if wh else HorrorDirector.find(get_tree())
	overtime = wh.overtime if wh else null

	rule = TorchRule.new()
	add_child(rule)
	rule.setup(undercroft, undercroft.torch, workshop.player)

	GameState.shift_started.connect(func(_d): scattered = 0)
	GameState.quota_set_completed.connect(_on_quota_set_completed)

	if director:
		for m in get_tree().get_nodes_in_group(&"glimpse_spots"):
			if undercroft.is_ancestor_of(m):
				director.register_spot(&"under_glimpse", m.global_position)
		director.register_event(&"under_glimpse", _beam_glimpse, 1.2, 1, 200.0)
		director.register_event(&"sodium_stutter", _sodium_stutter, 0.9, 1)
		director.register_event(&"headlights", _headlights, 0.8, 1)
		director.register_event(&"follow_steps", _start_follow_steps, 1.0, 1)
		director.register_event(&"part_dragged", _part_dragged, 0.8, 1, 120.0)
		director.register_event(&"pipe_knock", _pipe_knock, 0.7, 1)


## Overtime entries for when the player is down here.
func overtime_entries() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for e in ENTRIES:
		out.append(undercroft.to_global(e))
	return out


func _player() -> Node3D:
	return workshop.player


func _in_area() -> bool:
	var p := _player()
	return p != null and undercroft.owns_point(p.global_position)


func _view_dot(pos: Vector3) -> float:
	var p := _player()
	if p == null or not ("camera" in p) or p.camera == null:
		return 0.0
	var cam: Camera3D = p.camera
	return (-cam.global_basis.z).dot((pos - cam.global_position).normalized())


func _process(delta: float) -> void:
	_tick_follow_steps(delta)


# --- Scares ----------------------------------------------------------------------------------

## The Auditor, standing in the dark right at the edge of where the torch reaches. It's gone
## when you put the beam on it, or step towards it.
func _beam_glimpse() -> bool:
	if not _in_area() or not undercroft.torch.is_on:
		return false
	var p := _player()
	var options: Array = []
	for s in director.spots_of(&"under_glimpse"):
		var d := _view_dot(s + Vector3.UP)
		var dist: float = s.distance_to(p.global_position)
		if d > 0.5 and d < 0.93 and dist > 8.0 and dist < 22.0 and undercroft.is_dark_point(s):
			options.append(s)
	if options.is_empty():
		return false
	var at: Vector3 = options.pick_random()
	var fig := _silhouette(at)
	var start := p.global_position
	var watch := Timer.new()
	watch.wait_time = 0.1
	watch.autostart = true
	fig.add_child(watch)
	var seen := [0.0, 0.0]
	watch.timeout.connect(func():
		if not is_instance_valid(p):
			fig.queue_free()
			return
		seen[1] += 0.1
		if _view_dot(fig.global_position + Vector3.UP * 1.3) > 0.97:
			seen[0] += 0.1
		if seen[0] >= 0.3 or p.global_position.distance_to(start) > 2.5 or seen[1] > 8.0:
			Sfx.play_3d(&"step", fig.global_position, -6.0, 0.6, 0.05)
			fig.queue_free())
	return true


func _silhouette(at: Vector3) -> Node3D:
	var p := _player()
	var fig := Node3D.new()
	fig.name = "UnderGlimpse"
	undercroft.add_child(fig)
	fig.global_position = at
	var flat := Vector3(p.global_position.x, at.y, p.global_position.z)
	if flat.distance_to(at) > 0.1:
		fig.look_at(flat, Vector3.UP)
	var black := Greybox.mat(Color(0.02, 0.02, 0.022), 0.0, false)
	Art.box(fig, Vector3(0, 1.05, 0), Vector3(0.46, 1.1, 0.24), black)
	Art.box(fig, Vector3(0, 1.82, 0), Vector3(0.25, 0.3, 0.23), black)
	for sx in [-0.13, 0.13]:
		Art.box(fig, Vector3(sx, 0.25, 0), Vector3(0.11, 0.5, 0.11), black)
		Art.box(fig, Vector3(sx * 2.2, 0.9, 0), Vector3(0.09, 1.05, 0.09), black)
	# A lanyard: the same one you wear.
	Art.box(fig, Vector3(0, 1.3, -0.13), Vector3(0.08, 0.11, 0.01), Greybox.mat(Color(0.85, 0.82, 0.7), 0.3, false))
	return fig


## A lit section's lamps stutter, as if thinking about going out.
func _sodium_stutter() -> bool:
	if not _in_area():
		return false
	var sec: String = undercroft.section_at(_player().global_position)
	if sec == "" or not undercroft.is_section_on(sec):
		sec = "hub"
	undercroft.stutter_section(sec, _rng.randf_range(0.8, 1.8))
	return true


## Headlights flash on a car in the dark, with a chirp, and nobody in it.
func _headlights() -> bool:
	if not _in_area():
		return false
	var best: Node3D = null
	var p := _player()
	for c in undercroft.cars:
		if c == null or not is_instance_valid(c) or c.is_crushed or not c.visible:
			continue
		var d: float = c.global_position.distance_to(p.global_position)
		if d > 6.0 and d < 24.0 and undercroft.is_dark_point(c.global_position) and _view_dot(c.global_position) > 0.2:
			if best == null or _rng.randf() < 0.5:
				best = c
	if best == null:
		return false
	var lights: Array[OmniLight3D] = []
	for sz in [-0.55, 0.55]:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.95, 0.75)
		l.light_energy = 0.0
		l.omni_range = 5.0
		best.add_child(l)
		l.position = Vector3(2.6, 0.75, sz)
		lights.append(l)
	var tw := create_tween()
	for i in 2:
		tw.tween_callback(func():
			for l in lights:
				l.light_energy = 2.4
			HorrorSounds.play(&"car_horn", best.global_position + Vector3.UP, -14.0, 1.6))
		tw.tween_interval(0.18)
		tw.tween_callback(func():
			for l in lights:
				l.light_energy = 0.0)
		tw.tween_interval(0.25)
	tw.tween_callback(func():
		for l in lights:
			if is_instance_valid(l):
				l.queue_free())
	return true


## Footsteps follow you while you walk, and stop a beat after you stop.
func _start_follow_steps() -> bool:
	if not _in_area():
		return false
	_follow_left = _rng.randi_range(6, 10)
	_follow_steps = 0.0
	return true


func _tick_follow_steps(delta: float) -> void:
	if _follow_left <= 0:
		return
	var p := _player()
	if p == null or not _in_area():
		_follow_left = 0
		return
	var moving := Vector2(p.velocity.x, p.velocity.z).length() > 1.0 if "velocity" in p else false
	_follow_steps -= delta
	if moving:
		if _follow_steps <= 0.0:
			_follow_steps = 0.52
			var back: Vector3 = p.camera.global_basis.z if "camera" in p and p.camera else Vector3.BACK
			back.y = 0.0
			Sfx.play_3d(&"step", p.global_position + back.normalized() * 5.0, 0.0, 0.75, 0.05)
			_follow_left -= 1
	elif _was_moving:
		# One more step after you stop. Then nothing.
		_follow_steps = 0.0
		var back: Vector3 = p.camera.global_basis.z if "camera" in p and p.camera else Vector3.BACK
		back.y = 0.0
		var pos: Vector3 = p.global_position + back.normalized() * 4.5
		var tw := create_tween()
		tw.tween_interval(0.45)
		tw.tween_callback(func(): Sfx.play_3d(&"step", pos, 1.0, 0.72, 0.0))
		_follow_left = 0
	_was_moving = moving


## A loose part on the floor in the dark slides away out of sight. Prop charges for it.
func _part_dragged() -> bool:
	if not _in_area():
		return false
	var p := _player()
	for n in get_tree().get_nodes_in_group(&"loose_parts"):
		if not (n is Part) or not is_instance_valid(n) or not undercroft.owns_point(n.global_position):
			continue
		var part := n as Part
		if part.freeze or part.held:
			continue
		var d := part.global_position.distance_to(p.global_position)
		if d < 4.0 or d > 16.0 or not undercroft.is_dark_point(part.global_position) or _view_dot(part.global_position) > 0.7:
			continue
		var away := (part.global_position - p.global_position)
		away.y = 0.0
		Sfx.play_3d(&"thump", part.global_position, -2.0, 0.6, 0.1)
		Sfx.play_3d(&"building_creak", part.global_position, -6.0, 1.4, 0.1)
		part.apply_central_impulse(away.normalized() * part.mass * 6.0 + Vector3.UP * part.mass)
		scattered += 1
		GameState.bump_stat(&"under_scattered")
		return true
	return false


func _pipe_knock() -> bool:
	if not _in_area():
		return false
	var p := _player()
	var along := _rng.randf_range(-6.0, 6.0)
	for i in _rng.randi_range(3, 5):
		var tw := create_tween()
		tw.tween_interval(0.35 * i)
		tw.tween_callback(func():
			if is_instance_valid(p):
				Sfx.play_3d(&"distant_knock", undercroft.to_global(Vector3(undercroft.to_local(p.global_position).x + along + i * 1.5, 2.85, -3.2)), -2.0, 0.8, 0.05))
	return true


# --- The story scare -------------------------------------------------------------------------

func _on_quota_set_completed(index: int) -> void:
	if index != undercroft.first_quota_index() + BLACKOUT_SET or not _in_area():
		return
	var wh := workshop.get_node_or_null("Horror")
	if wh == null or wh.blackout == null:
		return
	run_blackout(wh.blackout)


## Every light in the car park goes at once. The torch is topped up first: this one is a
## scare, not a failure.
func run_blackout(blackout: Blackout) -> void:
	if _blackout_running:
		return
	_blackout_running = true
	if director:
		director.begin_threat(&"uc_blackout")
	undercroft.torch.refill()
	var tw := create_tween()
	tw.tween_interval(2.5)
	tw.tween_callback(func():
		blackout.all_off()
		Prop.clear()
		Prop.event("uc_blackout"))
	tw.tween_interval(BLACKOUT_TIME)
	tw.tween_callback(func():
		blackout.restore()
		_blackout_running = false
		if director:
			director.end_threat(&"uc_blackout")
		Prop.event("uc_blackout_over"))
