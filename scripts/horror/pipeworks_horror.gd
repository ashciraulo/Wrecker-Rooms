class_name PipeworksHorror
extends AreaHorror
## The Pipeworks' horror, on top of the Workshop's. Adds:
##   - the Pipeworks' rule, PressureRule: if a pipe knocks, turn its valve before it bursts
##   - the Overtime in the corridors: it comes out of the long way and the far corners
##   - the gaslighting: room numbers change every shift (and sometimes mid-shift, behind you);
##     the long way gets longer each visit and Prop says it never has
##   - scares: knocks walking along the pipe towards you; a steam vent bursting next to you
##     (it never hurts); a valve wheel turning by itself; a room number changing as you pass

var pipeworks: Pipeworks
var rule: PressureRule
var _long_said := 0


func _init(p_workshop: Workshop = null, p_pipeworks: Pipeworks = null) -> void:
	super(p_workshop, p_pipeworks)
	pipeworks = p_pipeworks
	name = "PipeworksHorror"
	dusk_bg = Color(0.02, 0.01, 0.01)


func _setup() -> void:
	rule = PressureRule.new()
	add_child(rule)
	rule.setup(pipeworks, workshop.player)
	for p in [Vector3(-21.0, 0, -21.0), Vector3(21.0, 0, -21.0), Vector3(Pipeworks.LONG_X, 0, Pipeworks.LONG_START - 8.0)]:
		add_entry(p)
	GameState.shift_started.connect(func(day): pipeworks.renumber_rooms(day))
	if director == null:
		return
	register(&"knock_walk", _knock_walk, 1.1, 1)
	register(&"steam_vent", _steam_vent, 1.0, 1, 120.0)
	register(&"valve_turns", _valve_turns, 0.8, 1, 240.0)
	register(&"renumber", _renumber, 0.7, 2, 300.0)


func _process(_delta: float) -> void:
	# Prop on the long way: it has always been this long.
	if pipeworks.long_visits >= 2 and pipeworks.long_visits != _long_said and pipeworks._in_long:
		_long_said = pipeworks.long_visits
		if not Prop.is_speaking():
			Prop.event_random("long_way_denial")


## Knocks along the overhead pipe, from far down the corridor to right above you.
func _knock_walk() -> bool:
	var p := player()
	var fwd := -p.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	for i in 6:
		var at := p.global_position + fwd * (14.0 - i * 2.5) + Vector3.UP * 2.6
		later(i * 0.5, func(): Sfx.play_3d(&"clang", at, -8.0 + i, 0.6, 0.05))
	return true


func _steam_vent() -> bool:
	var p := player()
	var at := p.global_position + p.global_basis.x * 1.4 + Vector3.UP * 2.6
	HorrorSounds.play(&"dread_swell", at, -2.0, 3.5)
	if p.has_method(&"add_shake"):
		p.add_shake(0.25)
	var s := CPUParticles3D.new()
	s.amount = 30
	s.lifetime = 1.5
	s.one_shot = true
	s.explosiveness = 0.8
	s.direction = Vector3.DOWN
	s.spread = 30.0
	s.initial_velocity_min = 2.0
	s.initial_velocity_max = 4.0
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.6)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.9, 0.9, 0.9, 0.25)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = sm
	s.mesh = q
	pipeworks.add_child(s)
	s.global_position = at
	s.emitting = true
	later(3.0, s.queue_free)
	return true


func _valve_turns() -> bool:
	var p := player()
	for v in pipeworks.valves:
		var d: float = v.global_position.distance_to(p.global_position)
		if d > 4.0 and d < 14.0 and view_dot(v.global_position) > 0.6 and not v.knocking:
			var w: Node3D = v._wheel
			var tw: Tween = v.create_tween()
			tw.tween_property(w, "rotation:z", w.rotation.z + TAU, 2.5)
			Sfx.play_3d(&"spanner_turn", v.global_position, -10.0, 0.5)
			return true
	return false


func _renumber() -> bool:
	var p := player()
	var changed := false
	for lab in pipeworks.room_signs:
		if lab.global_position.distance_to(p.global_position) < 18.0 and view_dot(lab.global_position) < 0.1:
			lab.text = "%d" % (_rng.randi_range(1, 9) * 100 + _rng.randi_range(0, 30))
			changed = true
	return changed
