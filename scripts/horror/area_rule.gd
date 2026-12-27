class_name AreaRule
extends Node
## Base for an area's own failure rule: something the player must do (or avoid) when it
## comes up, with a clear warning and a window to act. Breaking it ends the shift.
##
## Subclasses override _can_trigger() and _trigger(), then call resolve() when the player
## deals with it or break_rule(text) when they don't. This base schedules triggers within
## each shift, keeps the director quiet while the rule is live, and stops at overtime.
##
## Workshop: RadioRule. Back Lot: the crane siren.

signal warned
signal resolved
signal broken

## Passed to GameState.fail_shift().
@export var reason_id := &"rule"
## Shown on the failure screen.
@export var fail_text := "You broke the rule."
## How many times the rule comes up per shift, before day scaling.
@export var triggers_per_shift := 1
## The rule doesn't come up on days before this.
@export var first_day := 2
## Keep the first trigger at least this far into a shift, and this far from the end.
@export var min_delay := 45.0
@export var end_margin := 40.0
## After the rule is dealt with, it can't come up again for at least this long. Stops a
## second trigger landing seconds after the player has just fixed the first one.
@export var rearm_gap := 0.0
## After a powerup runs out, the rule waits this long before it can come up. Rules never
## start while a powerup is running: Coffee or Overdrive spent hiding from the siren or
## waiting out a wash cycle is a wasted powerup.
@export var powerup_grace := 6.0

var active := false
var director: HorrorDirector
var _schedule: Array[float] = []
var _shift_time := 0.0
var _last_end := -INF
var _since_powerup := INF
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	director = HorrorDirector.find(get_tree())
	GameState.shift_started.connect(_on_shift_started)
	GameState.shift_time_up.connect(func(_d): _cancel())
	GameState.clocked_out.connect(func(_d, _s): _cancel())
	GameState.shift_failed.connect(func(_d, _r): active = false)


## How many triggers this shift. Override for escalation by day.
func _count_for_day(_day: int) -> int:
	return triggers_per_shift


## Whether the rule can come up right now (e.g. the player isn't mid-cutscene).
func _can_trigger() -> bool:
	return true


## Start the warning and the window. Call warn() from here.
func _trigger() -> void:
	pass


func _on_shift_started(day: int) -> void:
	_schedule.clear()
	_shift_time = 0.0
	_last_end = -INF
	_since_powerup = INF
	if day < first_day:
		return
	var length: float = GameState.shift_length()
	var lo := minf(min_delay, length * 0.3)
	var hi := maxf(lo + 1.0, length - end_margin)
	for i in _count_for_day(day):
		_schedule.append(_rng.randf_range(lo, hi))
	_schedule.sort()


## Pushes a trigger to fire after `seconds` of this shift (tests and debugging).
func schedule_in(seconds: float) -> void:
	_schedule.append(_shift_time + seconds)
	_schedule.sort()


func _process(delta: float) -> void:
	if not GameState.shift_active or GameState.shift_time_left <= 0.0 or (director and director.has_failed):
		return
	_shift_time += delta
	_since_powerup = 0.0 if GameState.any_powerup_active() else _since_powerup + delta
	if active or _schedule.is_empty() or _shift_time < _schedule[0]:
		return
	if _shift_time - _last_end < rearm_gap:
		return
	if _since_powerup < powerup_grace:
		return
	# Held back so long (by a powerup, or Prop talking) that it would now land in the last
	# stretch of the shift: let it go rather than pin the player down as they head to clock out.
	if GameState.shift_time_left < end_margin * 0.5:
		_schedule.clear()
		return
	if director and director.threats.has(&"floor_drop"):
		return
	if Prop.is_speaking() or not _can_trigger():
		return
	_schedule.pop_front()
	_trigger()


func warn() -> void:
	active = true
	if director:
		director.begin_threat(name)
	warned.emit()


func resolve() -> void:
	if not active:
		return
	active = false
	_last_end = _shift_time
	if director:
		director.end_threat(name)
		director.calm_down()
	resolved.emit()


func break_rule(text := "") -> void:
	if not active:
		return
	active = false
	broken.emit()
	if director:
		director.end_threat(name)
		director.fail(reason_id, text if text != "" else fail_text)


## Seconds of shift time since the rule was last dealt with (INF if not this shift).
func since_resolved() -> float:
	return _shift_time - _last_end


## Stops a live warning quietly (shift ended normally or hit overtime).
func _cancel() -> void:
	_schedule.clear()
	if active:
		resolve()
