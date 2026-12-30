class_name RollCallRule
extends AreaRule
## The Staff Quarters' rule: ON THE WHISTLE, STAND ON A NUMBER AND DON'T MOVE.
##
## Once or twice a shift (while the player is in the Quarters) a whistle blows and a voice
## counts down from COUNT. Painted numbered squares are all over the floor (Quarters.spots);
## by the end of the count the player must be standing on one. Then the head count: HOLD
## seconds of footsteps walking the rows, and the player must keep still (looking around is
## fine). Not on a number, or moving during the count, and you are counted missing.
## Leaving the Quarters during the countdown ends it quietly.

const COUNT := 10.0
## The very first roll call gives more time, while the player learns the rule.
const FIRST_COUNT := 16.0
const HOLD := 5.0
## How close to a spot's centre counts as on it, and how far you may drift while counted.
const SPOT_R := Quarters.SPOT_SIZE * 0.5 + 0.12
const STILL_R := 0.3
const SETTLE_TIME := 15.0

enum Phase { NONE, COUNTDOWN, HOLDING }

var quarters: Quarters
var player: Node3D
var phase := Phase.NONE
var time_left := 0.0
var count := COUNT
var _anchor := Vector3.ZERO
var _on_number := false
var _last_said := -1
var _step_t := 0.0
var _inside_time := 0.0


func _init() -> void:
	name = "RollCallRule"
	reason_id = &"roll_call"
	fail_text = "Stay still on a numbered square until the whistle stops."
	first_day = 1
	min_delay = 50.0
	end_margin = 40.0
	rearm_gap = 90.0


func setup(p_quarters: Quarters, p_player: Node3D) -> void:
	quarters = p_quarters
	player = p_player


func _count_for_day(day: int) -> int:
	return 2 if day >= 3 and _rng.randf() < 0.6 else 1


func _in_quarters() -> bool:
	return player != null and quarters.owns_point(player.global_position)


func _can_trigger() -> bool:
	return quarters != null and _in_quarters() and _inside_time >= SETTLE_TIME


func _trigger() -> void:
	start_roll_call()


## Blows the whistle (tests call this directly).
func start_roll_call() -> void:
	var first: bool = not GameState.flags.get("roll_call.seen", false)
	GameState.flags["roll_call.seen"] = true
	count = FIRST_COUNT if first else COUNT
	time_left = count
	phase = Phase.COUNTDOWN
	_last_said = -1
	warn()
	HorrorSounds.play_2d(&"whistle", -2.0)
	if first:
		Prop.event("roll_call_intro")


func on_spot() -> bool:
	var local := quarters.to_local(player.global_position)
	for mark in quarters.spots:
		if absf(mark.pos.x - local.x) <= SPOT_R and absf(mark.pos.z - local.z) <= SPOT_R:
			return true
	return false


func _process(delta: float) -> void:
	_inside_time = _inside_time + delta if _in_quarters() else 0.0
	super(delta)
	if not active:
		return
	match phase:
		Phase.COUNTDOWN:
			if not _in_quarters():
				_finish()
				resolve()
				return
			time_left -= delta
			var n := int(ceil(time_left))
			var safe := on_spot()
			if (n != _last_said or safe != _on_number) and n >= 0:
				_on_number = safe
				_last_said = n
				_caption(("ON NUMBER   /   Stay here   %d" if safe else "OFF NUMBER   /   Find a square   %d") % n, 1.1)
				Sfx.play_2d(&"terminal_beep", -10.0 if n > 3 else -4.0)
			Sfx.tension = maxf(Sfx.tension, clampf((1.0 - time_left / count) * 0.8, 0.0, 0.8))
			if time_left <= 0.0:
				if on_spot():
					phase = Phase.HOLDING
					time_left = HOLD
					_anchor = player.global_position
					_caption("Hold still. Counting.", HOLD)
				else:
					_missing()
		Phase.HOLDING:
			time_left -= delta
			var drift := Vector2(player.global_position.x - _anchor.x, player.global_position.z - _anchor.z).length()
			if drift > STILL_R:
				_missing()
				return
			_step_t -= delta
			if _step_t <= 0.0:
				_step_t = 0.45
				var side := player.global_basis.x * (1.6 if int(time_left * 2.0) % 2 == 0 else -1.6)
				Sfx.play_3d(&"step", player.global_position + side - player.global_basis.z * (time_left - 2.5), -12.0, 0.85, 0.1)
			if time_left <= 0.0:
				_finish()
				GameState.bump_stat(&"roll_calls")
				_caption("All present.", 2.0)
				resolve()


func _caption(text: String, seconds: float) -> void:
	if director and director.failure_screen:
		director.failure_screen.caption(text, seconds)


func _missing() -> void:
	_finish()
	Sfx.play_2d(&"gullet_bite", -2.0, 1.0, &"SFX")
	if player and player.has_method(&"add_shake"):
		player.add_shake(0.6)
	break_rule()


func _finish() -> void:
	phase = Phase.NONE
	Sfx.tension = 0.0


func _cancel() -> void:
	_finish()
	super()
