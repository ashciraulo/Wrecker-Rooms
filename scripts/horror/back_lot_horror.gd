class_name BackLotHorror
extends Node3D
## The Back Lot's horror, on top of the Workshop's (one director, one blackout, one
## Overtime for the whole game; see WorkshopHorror). Adds:
##   - the yard's rule, SirenRule: get under a roof when the siren sounds
##   - the Overtime in the yard: if the shift ends while you're out here, the figure comes
##     out of the fog in the yard, the floodlights die and the white sky goes dark
##   - yard scares: the first Auditor glimpse between the far stacks, the crane turning on
##     its own, a horn from a wreck past the fence, footsteps in the fence lane
## Added by Workshop after WorkshopHorror.

## Where the Overtime comes from when you're in the yard (Back Lot space): the gap in the
## containers, the far end of the west fence, and the south fence.
const YARD_ENTRIES := [Vector3(BackLot.GATE_X, 0, BackLot.WALL_Z + 2.0), Vector3(-21.0, 0, -15.5), Vector3(0, 0, 16.5)]
## The yard's sky, as dark as the blackout takes it.
const DUSK_BG := Color(0.12, 0.12, 0.13)
const DUSK_AMBIENT := 0.08

var workshop: Node3D
var back_lot: BackLot
var director: HorrorDirector
var overtime: OvertimeThreat
var siren: SirenRule
var _workshop_entries: Array[Vector3] = []
var _yard_entries: Array[Vector3] = []
var _sky := {}
var _sky_tween: Tween
var _rng := RandomNumberGenerator.new()


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "BackLotHorror"


func _ready() -> void:
	_rng.randomize()
	if workshop == null:
		workshop = get_parent()
	back_lot = workshop.back_lot
	var wh := workshop.get_node_or_null("Horror")
	director = wh.director if wh else HorrorDirector.find(get_tree())
	overtime = wh.overtime if wh else null

	siren = SirenRule.new()
	add_child(siren)
	siren.setup(back_lot, workshop.player)

	if overtime:
		_workshop_entries = overtime.entries.duplicate()
		for e in YARD_ENTRIES:
			_yard_entries.append(back_lot.to_global(e))
		overtime.started.connect(_on_overtime_started)
		overtime.ended.connect(_on_overtime_ended)

	var env := back_lot.env
	_sky = {"bg": env.background_color, "ambient": env.ambient_light_energy, "fog": env.fog_light_color, "sun": back_lot.sun.light_energy}

	if director:
		for m in get_tree().get_nodes_in_group(&"glimpse_spots"):
			if back_lot.is_ancestor_of(m):
				director.register_spot(&"yard_glimpse", m.global_position)
		director.register_event(&"yard_glimpse", _yard_glimpse, 1.2, 1, 240.0)
		director.register_event(&"crane_turns", _crane_turns, 0.8, 1)
		director.register_event(&"far_horn", _far_horn, 0.8, 2)
		director.register_event(&"floodlight_flicker", _floodlight_flicker, 0.8, 1)
		director.register_event(&"lane_footsteps", _lane_footsteps, 1.0, 1)
		AreaHorror.add_lurker_scares(self, wh, &"back_lot", director, _in_yard)


func _process(_delta: float) -> void:
	# The Overtime comes out of the fog in whichever area you're in.
	if overtime and overtime.active and overtime.figure == null:
		var in_yard := _in_yard()
		overtime.entries.assign(_yard_entries if in_yard else _workshop_entries)


func _in_yard() -> bool:
	var p: Node3D = workshop.player
	return p != null and BackLot.is_back_lot_point(p.global_position)


# --- The Overtime in the yard -------------------------------------------------------------

func _on_overtime_started() -> void:
	# The white sky goes dark over the same time the Workshop's lights take to die.
	_kill_sky()
	_sky_tween = create_tween().set_parallel(true)
	var env := back_lot.env
	var t := OvertimeThreat.BLACKOUT_TIME
	_sky_tween.tween_property(env, "background_color", DUSK_BG, t).set_delay(OvertimeThreat.CALL_DELAY)
	_sky_tween.tween_property(env, "fog_light_color", DUSK_BG, t).set_delay(OvertimeThreat.CALL_DELAY)
	_sky_tween.tween_property(env, "ambient_light_energy", DUSK_AMBIENT, t).set_delay(OvertimeThreat.CALL_DELAY)
	_sky_tween.tween_property(back_lot.sun, "light_energy", 0.0, t).set_delay(OvertimeThreat.CALL_DELAY)


func _on_overtime_ended() -> void:
	_kill_sky()
	_sky_tween = create_tween().set_parallel(true)
	var env := back_lot.env
	_sky_tween.tween_property(env, "background_color", _sky.bg, 1.5)
	_sky_tween.tween_property(env, "fog_light_color", _sky.fog, 1.5)
	_sky_tween.tween_property(env, "ambient_light_energy", _sky.ambient, 1.5)
	_sky_tween.tween_property(back_lot.sun, "light_energy", _sky.sun, 1.5)


func _kill_sky() -> void:
	if _sky_tween and _sky_tween.is_valid():
		_sky_tween.kill()


# --- Yard scares ---------------------------------------------------------------------------

func _view_dot(pos: Vector3) -> float:
	var p: Node3D = workshop.player
	if p == null or not ("camera" in p) or p.camera == null:
		return 0.0
	var cam: Camera3D = p.camera
	return (-cam.global_basis.z).dot((pos - cam.global_position).normalized())


## The Auditor, standing between the far stacks at the edge of the fog. Gone when you
## look straight at it, or walk towards it.
func _yard_glimpse() -> bool:
	if not _in_yard():
		return false
	var p: Node3D = workshop.player
	var options: Array = []
	# Near the player first, at the edge of their view; the far stacks only if nowhere's free.
	var near = ScareSpot.near_view(p, &"back_lot", 11.0, 24.0, 0.4, 0.88, _rng)
	if near != null:
		options.append(near)
	else:
		for s in director.spots_of(&"yard_glimpse"):
			var d := _view_dot(s + Vector3.UP)
			var dist: float = s.distance_to(p.global_position)
			if d > 0.35 and d < 0.9 and dist > 14.0 and dist < 30.0:
				options.append(s)
	if options.is_empty():
		return false
	var at: Vector3 = options.pick_random()
	var fig := Node3D.new()
	fig.name = "YardGlimpse"
	back_lot.add_child(fig)
	fig.global_position = at
	var flat := Vector3(p.global_position.x, at.y, p.global_position.z)
	if flat.distance_to(at) > 0.1:
		fig.look_at(flat, Vector3.UP)
	var black := Greybox.mat(Color(0.03, 0.03, 0.035), 0.0, false)
	Art.box(fig, Vector3(0, 1.05, 0), Vector3(0.5, 1.1, 0.25), black)   # body, too thin
	Art.box(fig, Vector3(0, 1.85, 0), Vector3(0.26, 0.32, 0.24), black)  # head
	for sx in [-0.14, 0.14]:
		Art.box(fig, Vector3(sx, 0.25, 0), Vector3(0.12, 0.5, 0.12), black)  # legs
		Art.box(fig, Vector3(sx * 2.2, 0.95, 0), Vector3(0.1, 1.0, 0.1), black)  # arms, too long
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
		if _view_dot(fig.global_position + Vector3.UP * 1.4) > 0.97:
			seen[0] += 0.1
		if seen[0] >= 0.4 or p.global_position.distance_to(start) > 3.0 or seen[1] > 9.0:
			fig.queue_free())
	return true


## The crane turns a little on its own, creaking, then stops.
func _crane_turns() -> bool:
	if not _in_yard() or back_lot.crane_locked or back_lot.is_dropping():
		return false
	var jib := back_lot.jib
	var tw := create_tween()
	tw.tween_property(jib, "rotation:y", jib.rotation.y + _rng.randf_range(0.5, 1.2) * (1 if _rng.randf() < 0.5 else -1), 4.0).set_trans(Tween.TRANS_SINE)
	Sfx.play_3d(&"building_creak", jib.global_position, 4.0, 0.55, 0.1)
	return true


## A car horn from somewhere past the fence, where nothing has a battery.
func _far_horn() -> bool:
	if not _in_yard():
		return false
	var spots := director.spots_of(&"yard_glimpse")
	if spots.is_empty():
		return false
	var h := HorrorSounds.play(&"car_horn", spots.pick_random() + Vector3.UP, -2.0, _rng.randf_range(0.85, 0.95))
	if h:
		h.max_distance = 80.0
		var tw := create_tween()
		tw.tween_interval(_rng.randf_range(0.8, 1.6))
		tw.tween_callback(func(): if is_instance_valid(h): h.stop())
	return true


func _floodlight_flicker() -> bool:
	if not _in_yard():
		return false
	var wh := workshop.get_node_or_null("Horror")
	if wh == null or wh.blackout == null or wh.blackout.is_dark:
		return false
	wh.blackout.stutter(_rng.randf_range(0.8, 1.6))
	return true


## Out in the fence lane: footsteps keeping pace on the other side of the containers.
func _lane_footsteps() -> bool:
	if not _in_yard():
		return false
	var p: Node3D = workshop.player
	var l := back_lot.to_local(p.global_position)
	if l.z > BackLot.WALL_Z or l.z < BackLot.LANE_OUTER_Z - 0.5:
		return false
	for i in _rng.randi_range(4, 7):
		var tw := create_tween()
		tw.tween_interval(0.6 * i)
		tw.tween_callback(func():
			if not is_instance_valid(p):
				return
			var pl := back_lot.to_local(p.global_position)
			Sfx.play_3d(&"step", back_lot.to_global(Vector3(pl.x - 2.0, 0, BackLot.WALL_Z + 2.0)), 2.0, 0.7, 0.06))
	return true
