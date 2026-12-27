class_name QuartersHorror
extends AreaHorror
## The Staff Quarters' horror, on top of the Workshop's. Adds:
##   - the Quarters' rule, RollCallRule: on the whistle, stand on a number and keep still
##   - the Overtime in the Quarters: it walks out of the dorms and the endless corridor
##   - the head-count board always counts one more than there are of you
##   - scares: a locker door bangs somewhere down a row; the showers come on by themselves;
##     a shape under a blanket that's gone when you look back; your locker rattles; a
##     whistle, very far off, with no count after it

var quarters: Quarters
var rule: RollCallRule
var _sleeper: Node3D


func _init(p_workshop: Workshop = null, p_quarters: Quarters = null) -> void:
	super(p_workshop, p_quarters)
	quarters = p_quarters
	name = "QuartersHorror"
	dusk_bg = Color(0.01, 0.02, 0.015)


func _setup() -> void:
	rule = RollCallRule.new()
	add_child(rule)
	rule.setup(quarters, workshop.player)
	for p in [Vector3(-12.0, 0, -9.0), Vector3(12.0, 0, -9.0), Vector3(0, 0, -45.0)]:
		add_entry(p)
	GameState.shift_started.connect(func(day): quarters.set_headcount(2 + GameState.active_fleet_size(), 1 + day % 3))
	if director == null:
		return
	for m in get_tree().get_nodes_in_group(&"glimpse_spots"):
		if quarters.is_ancestor_of(m):
			director.register_spot(&"quarters_glimpse", m.global_position)
	register(&"locker_bang", _locker_bang, 1.1, 1)
	register(&"showers_on", _showers_on, 0.9, 1, 240.0)
	register(&"sleeper", _sleeper_scare, 1.0, 1, 300.0)
	register(&"your_locker", _your_locker, 0.7, 2, 300.0)
	register(&"far_whistle", _far_whistle, 0.6, 2, 400.0)


func _locker_bang() -> bool:
	var p := player()
	var at := p.global_position - p.global_basis.z * -7.0 + p.global_basis.x * 2.0
	Sfx.play_3d(&"clang", at + Vector3.UP, -6.0, 1.3, 0.1)
	later(0.3, func(): Sfx.play_3d(&"door_rattle", at + Vector3.UP, -10.0, 1.5, 0.1))
	return true


func _showers_on() -> bool:
	var c := quarters.to_global(Vector3(-ROOM_CENTRE_X, 0, -27.0))
	if c.distance_to(player().global_position) > 30.0:
		return false
	var hiss := HorrorSounds.play(&"dread_swell", c + Vector3.UP * 2.0, -8.0, 2.4)
	if hiss:
		later(6.0, func():
			if is_instance_valid(hiss):
				hiss.queue_free())
	return hiss != null


const ROOM_CENTRE_X := 12.0


## Someone asleep in a top bunk in the dorm you're in. Look away and look back: nobody.
func _sleeper_scare() -> bool:
	if _sleeper and is_instance_valid(_sleeper):
		return false
	var l := quarters.to_local(player().global_position)
	if l.z > 0.0 or l.z < -18.0 or absf(l.x) < Quarters.CORR:
		return false
	var side := signf(l.x)
	var at := quarters.to_global(Vector3(side * (Quarters.ROOM_X - 0.6), 1.66, -18.0 + 1.4 + 2.2 * 4))
	if view_dot(at) > 0.4:
		return false
	_sleeper = Node3D.new()
	quarters.add_child(_sleeper)
	_sleeper.global_position = at
	Art.box(_sleeper, Vector3.ZERO, Vector3(0.4, 0.2, 1.1), quarters._mat("blanket"))
	Art.box(_sleeper, Vector3(0, 0.02, -0.6), Vector3(0.22, 0.2, 0.22), Greybox.mat(Color(0.7, 0.6, 0.5), 0.0, false))
	var watch := Timer.new()
	watch.wait_time = 0.2
	watch.autostart = true
	_sleeper.add_child(watch)
	var seen := [false]
	watch.timeout.connect(func():
		var d := view_dot(_sleeper.global_position)
		if d > 0.9:
			seen[0] = true
		elif seen[0] and d < 0.3:
			_sleeper.queue_free())
	later(180.0, func():
		if is_instance_valid(_sleeper):
			_sleeper.queue_free())
	return true


func _your_locker() -> bool:
	var at := quarters.your_locker.global_position + Vector3.UP
	if at.distance_to(player().global_position) > 20.0:
		return false
	for i in 3:
		later(i * 0.25, func(): Sfx.play_3d(&"door_rattle", at, -6.0, 1.2 + i * 0.1, 0.05))
	return true


func _far_whistle() -> bool:
	if rule.active:
		return false
	HorrorSounds.play(&"whistle", quarters.to_global(Vector3(0, 1.5, Quarters.LOOP_END)), 2.0, 0.85)
	return true
