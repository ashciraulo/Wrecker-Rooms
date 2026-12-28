class_name HorrorDirector
extends Node
## Spaces out scares and owns failure.
##
## One per area, added by the area scene. Ambient scares are registered by the area
## (see WorkshopScares) and picked by tension, not on a fixed timer: tension climbs while
## the player works calmly through a shift and resets after each scare, and the same event
## never plays twice in a row. The director goes quiet while a rule threat (AreaRule) or
## the Overtime is live, between shifts, and while Prop is talking.
##
## Failure: anything that ends a shift calls fail(reason, text). That shows the failure
## screen and hands over to GameState.fail_shift(), which reloads the end-of-last-shift
## save and adds a day.

signal scare_played(id: StringName)
signal failed(reason: StringName)

## Seconds of calm shift time between ambient scares, before jitter.
@export var scare_gap := Vector2(42.0, 74.0)
## After a rule threat is dealt with, how far tension drops below zero: a longer breather
## before the next ambient scare (0.5 = about half a gap more).
@export var calm_after_threat := 0.5
## How long the failure screen stays up before the reload.
@export var failure_hold := 5.5

var events: Dictionary = {}
var spots: Dictionary = {}
var tension := 0.0
var threats: Dictionary = {}
var failure_screen: FailureScreen
var has_failed := false
## Set false in tests to stop ambient scares picking themselves.
var auto_scares := true

var _gap := 60.0
var _ambient_since_figure := 1
var _recent: Array[StringName] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"horror_director")
	_rng.randomize()
	_gap = _rng.randf_range(scare_gap.x, scare_gap.y)
	failure_screen = FailureScreen.new()
	failure_screen.name = "FailureScreen"
	add_child(failure_screen)
	GameState.shift_failed.connect(_on_shift_failed)
	GameState.shift_started.connect(func(_d): tension = 0.0)


static func find(tree: SceneTree) -> HorrorDirector:
	return tree.get_first_node_in_group(&"horror_director") as HorrorDirector


# --- Registration ---------------------------------------------------------------------

## Adds an ambient scare. fn() returns false if it couldn't run right now (another is picked).
func register_event(id: StringName, fn: Callable, weight := 1.0, min_day := 1, cooldown := 0.0) -> void:
	events[id] = {"fn": fn, "weight": weight, "min_day": min_day, "cooldown": cooldown, "last": -INF}


## A place where scares can happen: &"noise", &"glimpse", &"footsteps"...
func register_spot(kind: StringName, pos: Vector3) -> void:
	if not spots.has(kind):
		spots[kind] = []
	spots[kind].append(pos)


func spots_of(kind: StringName) -> Array:
	return spots.get(kind, [])


# --- Threats ----------------------------------------------------------------------------

func begin_threat(id: StringName) -> void:
	threats[id] = true


func end_threat(id: StringName) -> void:
	threats.erase(id)


## A breather after a threat ends: the next ambient scare comes later than usual.
func calm_down() -> void:
	tension = -calm_after_threat


func is_quiet() -> bool:
	return not threats.is_empty() or has_failed or not GameState.shift_active or GameState.shift_time_left <= 0.0


# --- Ambient scares -----------------------------------------------------------------------

func _process(delta: float) -> void:
	if not auto_scares or is_quiet() or Prop.is_speaking():
		return
	tension += delta / _gap
	Sfx.tension = move_toward(Sfx.tension, clampf((tension - 0.6) * 0.5, 0.0, 0.2), delta * 0.05)
	if tension >= 1.0 and play_random() != &"":
		tension = 0.0
		_gap = _rng.randf_range(scare_gap.x, scare_gap.y)


## Runs one eligible ambient scare at random. Returns its id, or &"" if none ran.
func play_random() -> StringName:
	var pool: Array[StringName] = []
	var total := 0.0
	var now := Time.get_ticks_msec() / 1000.0
	for id in events:
		var e: Dictionary = events[id]
		if GameState.day < e.min_day or id in _recent or now - e.last < e.cooldown:
			continue
		pool.append(id)
		total += e.weight
	# Every second ambient opportunity tries a figure first. Keep the usual
	# day, recent-event, threat, dialogue and spatial eligibility checks.
	if _ambient_since_figure >= 1:
		var choices := pool.filter(func(id): return String(id).contains("overtime_"))
		choices.shuffle()
		for id in choices:
			if play(id):
				_ambient_since_figure = 0
				return id
			total -= events[id].weight
			pool.erase(id)
	while not pool.is_empty():
		var r := _rng.randf() * total
		var pick: StringName = pool[0]
		for id in pool:
			r -= events[id].weight
			if r <= 0.0:
				pick = id
				break
		if play(pick):
			if String(pick).contains("overtime_"):
				_ambient_since_figure = 0
			else:
				_ambient_since_figure += 1
			return pick
		pool.erase(pick)
		total -= events[pick].weight
	return &""


## Runs a named scare now. Returns false if it couldn't run.
func play(id: StringName) -> bool:
	if not events.has(id):
		return false
	var ok: bool = events[id].fn.call()
	if ok:
		events[id].last = Time.get_ticks_msec() / 1000.0
		_recent.append(id)
		if _recent.size() > 2:
			_recent.pop_front()
		scare_played.emit(id)
	return ok


# --- Jumpscare -----------------------------------------------------------------------------

## The Overtime, right in front of the player, with a hit and a red flash. Awaitable.
## Pass a figure that is already on the floor to reuse it.
func jumpscare(player: Node3D, figure: OvertimeFigure = null) -> void:
	if player == null:
		return
	if "input_enabled" in player:
		player.input_enabled = false
	if figure == null or not is_instance_valid(figure):
		figure = OvertimeFigure.new()
		figure.name = "OvertimeJumpscare"
		player.get_parent().add_child(figure)
	figure.hunting = false
	var cam: Node3D = player.camera if "camera" in player and player.camera else player
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	figure.appear(player.global_position + fwd * 1.1, player.global_position)
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.25, 0.12)
	flash.light_energy = 3.0
	flash.omni_range = 4.0
	figure.add_child(flash)
	flash.position = Vector3(0, 2.0, -0.8)
	Sfx.play_2d(&"gullet_bite", 3.0, 1.0, &"SFX")
	if player.has_method(&"add_shake"):
		player.add_shake(1.0)
	var tw := flash.create_tween()
	tw.tween_property(flash, "light_energy", 0.4, 0.8)
	await get_tree().create_timer(0.9).timeout


# --- Failure -----------------------------------------------------------------------------

## Ends the shift in failure. text is the line under "SHIFT LOST".
func fail(reason: StringName, text: String) -> void:
	if has_failed:
		return
	has_failed = true
	failure_screen.reason_text = text
	GameState.failure_reload_delay = failure_hold
	failed.emit(reason)
	GameState.fail_shift(String(reason))


func _on_shift_failed(day: int, reason: String) -> void:
	has_failed = true
	threats.clear()
	Sfx.tension = 0.0
	var world := get_tree().get_first_node_in_group(&"world")
	if world and "player" in world and world.player:
		world.player.input_enabled = false
	failure_screen.show_failure(day, reason)
