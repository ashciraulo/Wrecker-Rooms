class_name WashBayHorror
extends AreaHorror
## The Wash Bay's horror, on top of the Workshop's. Adds:
##   - the Wash Bay's rule, WashRule: stay out of the wash lanes while the cycle runs
##   - the Overtime in the wash hall: it comes in through a lane's roller door
##   - scares: the Auditor at the far end of a walkway (and, for the first time, walking
##     away from you down it), a parked gantry's brushes turning by themselves, a lane's
##     lamps flashing with no cycle behind them, something moving in the flooded lane, an
##     echo of your own footsteps a beat late

var wash: WashBay
var rule: WashRule


func _init(p_workshop: Workshop = null, p_wash: WashBay = null) -> void:
	super(p_workshop, p_wash)
	wash = p_wash
	name = "WashBayHorror"
	dusk_bg = Color(0.01, 0.02, 0.02)


func _setup() -> void:
	rule = WashRule.new()
	add_child(rule)
	rule.setup(wash, workshop.player)
	for x in WashBay.LANES:
		add_entry(Vector3(x, 0, -WashBay.HALL.y + 1.0))
	if director == null:
		return
	for m in get_tree().get_nodes_in_group(&"glimpse_spots"):
		if wash.is_ancestor_of(m):
			director.register_spot(&"wash_glimpse", m.global_position)
	register(&"wash_glimpse", _glimpse, 1.2, 1, 240.0)
	register(&"brushes_turn", _brushes_turn, 0.9, 1)
	register(&"false_alarm", _false_alarm, 0.7, 2, 300.0)
	register(&"pool_ripple", _pool_ripple, 0.9, 1)
	register(&"echo_steps", _echo_steps, 0.9, 2)


# --- Scares ----------------------------------------------------------------------------------

## The Auditor at the far (north) end of a walkway, at the edge of the fog. Gone when you look
## straight at it or walk towards it. It never comes closer.
func _glimpse() -> bool:
	var p := player()
	var options: Array = []
	# Near the player first, at the edge of their view (never in a lane: it stands on the
	# walkways); the far ends of the walkways only if nowhere's free.
	var near = ScareSpot.near_view(p, &"wash_bay", 10.0, 22.0, 0.35, 0.9, _rng, func(q: Vector3) -> bool: return wash.lane_at(q) < 0)
	if near != null:
		options.append(near)
	else:
		for s in director.spots_of(&"wash_glimpse"):
			var d := view_dot(s + Vector3.UP)
			var dist: float = s.distance_to(p.global_position)
			if d > 0.3 and d < 0.92 and dist > 12.0 and dist < 30.0:
				options.append(s)
	if options.is_empty():
		return false
	var at: Vector3 = options.pick_random()
	var fig := Node3D.new()
	fig.name = "WashGlimpse"
	wash.add_child(fig)
	fig.global_position = at
	var flat := Vector3(p.global_position.x, at.y, p.global_position.z)
	if flat.distance_to(at) > 0.1:
		fig.look_at(flat, Vector3.UP)
	var black := Greybox.mat(Color(0.02, 0.03, 0.03), 0.0, false)
	Art.box(fig, Vector3(0, 1.05, 0), Vector3(0.5, 1.1, 0.25), black)
	Art.box(fig, Vector3(0, 1.85, 0), Vector3(0.26, 0.32, 0.24), black)
	for sx in [-0.14, 0.14]:
		Art.box(fig, Vector3(sx, 0.25, 0), Vector3(0.12, 0.5, 0.12), black)
		Art.box(fig, Vector3(sx * 2.2, 0.95, 0), Vector3(0.1, 1.0, 0.1), black)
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
		if view_dot(fig.global_position + Vector3.UP * 1.4) > 0.97:
			seen[0] += 0.1
		if seen[0] >= 0.4 or p.global_position.distance_to(start) > 3.0 or seen[1] > 9.0:
			fig.queue_free())
	return true


## A parked gantry's brushes give a slow turn on their own, with a wet slap.
func _brushes_turn() -> bool:
	if rule.lane >= 0:
		return false
	var li := _rng.randi() % wash.gantries.size()
	var brushes := wash.gantries[li].get_node("Brushes") as Node3D
	var tw := create_tween().set_parallel(true)
	for b in brushes.get_children():
		if b.position.y > 2.0:
			tw.tween_property(b, "rotation:x", b.rotation.x + _rng.randf_range(2.0, 4.0), 2.5).set_trans(Tween.TRANS_SINE)
		else:
			tw.tween_property(b, "rotation:y", b.rotation.y + _rng.randf_range(2.0, 4.0), 2.5).set_trans(Tween.TRANS_SINE)
	Sfx.play_3d(&"thump", wash.gantries[li].global_position + Vector3.UP * 1.5, -2.0, 0.6, 0.1)
	return true


## A lane's amber lamps flash three times. No bell, no cycle. Nothing comes.
func _false_alarm() -> bool:
	if rule.lane >= 0 or rule.active:
		return false
	var li := _rng.randi() % WashBay.LANES.size()
	var tw := create_tween()
	for i in 3:
		tw.tween_callback(func(): wash.set_lane_warning(li, true, 0.6))
		tw.tween_interval(0.3)
		tw.tween_callback(func(): if rule.lane != li: wash.set_lane_warning(li, false))
		tw.tween_interval(0.4)
	return true


## Something heavy turns over in the flooded lane.
func _pool_ripple() -> bool:
	var c := Vector3(WashBay.POOL.position.x + WashBay.POOL.size.x / 2, WashBay.WATER_Y, WashBay.POOL.position.y + _rng.randf_range(2.0, WashBay.POOL.size.y - 2.0))
	var pos := wash.to_global(c)
	if pos.distance_to(player().global_position) > 22.0:
		return false
	Sfx.play_3d(&"thump", pos, 0.0, 0.45, 0.05)
	var ring := Art.cylinder(wash, c + Vector3(0, 0.015, 0), 0.3, 0.01, Greybox.mat(Color(0.5, 0.65, 0.65), 0.2, false), 16)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(7, 1, 7), 2.5).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "transparency", 1.0, 2.5)
	tw.chain().tween_callback(ring.queue_free)
	return true


## Your footsteps, echoing back off the tiles a beat after you stop.
func _echo_steps() -> bool:
	var p := player()
	if Vector2(p.velocity.x, p.velocity.z).length() > 0.5:
		return false
	var back := p.global_position - p.global_basis.z * -6.0
	for i in _rng.randi_range(3, 5):
		later(0.3 + i * 0.55, func():
			if is_instance_valid(p):
				Sfx.play_3d(&"step", back + Vector3(0, 0, i * 0.4), -2.0, 0.9, 0.05))
	return true
